// 日记预览页与阅读式编辑页共用的滚动位置模型与 LRU 编解码（纯 Dart）。
//
// 输入：每篇日记在视口顶缘的语义锚点（页头偏移 / 顶层块下标与块内偏移 /
// 页尾偏移）及持久化的 JSON 原文。
// 输出：不可变的锚点与有界映射表，编码为空时返回 null 以便设置层删键。
// 无副作用。
//
// 为什么不存原始像素 `ScrollPosition.pixels`：
// - 预览页是整页 `CustomScrollView`，编辑页是虚拟列表 `ScrollablePositionedList`，
//   后者的 `pixels` 相对锚定项而非文档顶端；
// - 两种视图的页头高度（如已解封胶囊提示卡、隐藏标题时编辑页仍保留标题输入框）
//   与页尾高度（上一篇/下一篇卡片、悬浮工具栏占位）可能不同。
// 以顶层块下标 + 块内偏移表达位置，可在这两种滚动容器之间逐像素对齐，也兼容
// 跨启动、字号变化与窗口缩放。

import 'dart:convert';

import 'package:flutter/foundation.dart';

/// 滚动锚点落在文档的哪一段。
enum DiaryScrollAnchorKind {
  /// 仍在页头区域内（首块尚未到达视口顶缘）。
  header('h'),

  /// 停在正文某个顶层块处（最常见）。
  block('b'),

  /// 所有正文块都已滚过视口顶缘，停在页尾（留言、反向链接等）。
  footer('f');

  const DiaryScrollAnchorKind(this.wire);

  final String wire;

  static DiaryScrollAnchorKind? fromWire(Object? raw) {
    if (raw is! String) return null;
    for (final kind in values) {
      if (kind.wire == raw) return kind;
    }
    return null;
  }
}

/// 单篇日记在视口顶缘处的滚动锚点。不可变。
@immutable
class DiaryScrollPosition {
  const DiaryScrollPosition._({
    required this.kind,
    required this.blockIndex,
    required this.offset,
    this.blockFraction,
  });

  /// 停在页头区域内，已从顶端向下滚动 [offset] 逻辑像素。
  factory DiaryScrollPosition.header({required double offset}) {
    final normalized = _quantizeOffset(offset < 0 ? 0.0 : offset);
    return DiaryScrollPosition._(
      kind: DiaryScrollAnchorKind.header,
      blockIndex: 0,
      offset: normalized,
    );
  }

  /// 停在第 [blockIndex] 个顶层正文块处（并排小图归一为该排首张的下标）：
  /// [offset] = `-blockTopInViewport`（正数表示该块顶端已滚出视口上方多少像素，
  /// 少量负数表示因段间距该块顶端位于视口顶缘下方）。[blockFraction] 为该块内
  /// 滚动比例（0..1），仅在旋转或缩放导致该块变矮、原像素偏移超出块高时兜底。
  factory DiaryScrollPosition.block({
    required int blockIndex,
    required double offset,
    double? blockFraction,
  }) {
    final safeIndex = blockIndex < 0 ? 0 : blockIndex;
    final normalizedOffset = _quantizeOffset(offset);
    return DiaryScrollPosition._(
      kind: DiaryScrollAnchorKind.block,
      blockIndex: safeIndex,
      offset: normalizedOffset,
      blockFraction: normalizedOffset > 0
          ? _quantizeFraction(blockFraction)
          : null,
    );
  }

  /// 停在正文之后的页尾区域，已滚过正文末块底缘 [offset] 逻辑像素。
  factory DiaryScrollPosition.footer({required double offset}) {
    final normalized = _quantizeOffset(offset < 0 ? 0.0 : offset);
    return DiaryScrollPosition._(
      kind: DiaryScrollAnchorKind.footer,
      blockIndex: 0,
      offset: normalized,
    );
  }

  /// 滚动偏移允许的最大绝对值（逻辑像素）：避免极端脏数据（如 `1e308`）在量化
  /// 乘以 2 时溢出为无穷大并导致 `round()` 抛异常。
  static const double maxSupportedOffset = 1e9;

  final DiaryScrollAnchorKind kind;
  final int blockIndex;
  final double offset;
  final double? blockFraction;

  /// 是否实质上停在最顶端（不需持久化）。
  bool get isAtTop => kind == DiaryScrollAnchorKind.header && offset <= 1.0;

  /// 在恢复块内偏移时结合当前实测块高计算最终偏移：正常情况按像素精确恢复，
  /// 若窗口变宽或字号缩小使该块高度小于原偏移，按比例回落，避免跨进下一块。
  double resolveBlockOffset(double measuredBlockHeight) {
    if (offset <= 0 || measuredBlockHeight <= 1.0) {
      return offset;
    }
    if (offset <= measuredBlockHeight) {
      return offset;
    }
    final fraction = blockFraction;
    if (fraction != null) {
      return (fraction * measuredBlockHeight).clamp(0.0, measuredBlockHeight);
    }
    return measuredBlockHeight;
  }

  /// 两个锚点是否实质上指向同一处（忽略 1dp 以内的舍入抖动）。
  bool isEquivalentTo(DiaryScrollPosition other) =>
      kind == other.kind &&
      blockIndex == other.blockIndex &&
      (offset - other.offset).abs() <= 1.0;

  Map<String, Object> toJson() => <String, Object>{
    'k': kind.wire,
    if (kind == DiaryScrollAnchorKind.block) 'i': blockIndex,
    'o': offset,
    if (kind == DiaryScrollAnchorKind.block && blockFraction != null)
      'p': blockFraction!,
  };

  /// 逐字段容错解码；结构或数值非法时返回 null。
  static DiaryScrollPosition? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final kind = DiaryScrollAnchorKind.fromWire(raw['k']);
    if (kind == null) return null;
    final offset = _validOffset(raw['o']);
    if (offset == null) return null;
    switch (kind) {
      case DiaryScrollAnchorKind.header:
        if (offset <= 1.0) return null;
        return DiaryScrollPosition.header(offset: offset);
      case DiaryScrollAnchorKind.block:
        final indexRaw = raw['i'];
        if (indexRaw is! int || indexRaw < 0) return null;
        final rawFraction = _finiteDouble(raw['p']);
        final fraction =
            rawFraction != null && rawFraction >= 0.0 && rawFraction <= 1.0
            ? rawFraction
            : null;
        return DiaryScrollPosition.block(
          blockIndex: indexRaw,
          offset: offset,
          blockFraction: fraction,
        );
      case DiaryScrollAnchorKind.footer:
        if (offset < 0) return null;
        return DiaryScrollPosition.footer(offset: offset);
    }
  }

  @override
  bool operator ==(Object other) =>
      other is DiaryScrollPosition &&
      other.kind == kind &&
      other.blockIndex == blockIndex &&
      other.offset == offset &&
      other.blockFraction == blockFraction;

  @override
  int get hashCode => Object.hash(kind, blockIndex, offset, blockFraction);

  @override
  String toString() =>
      'DiaryScrollPosition(${kind.name}, block=$blockIndex, offset=$offset, fraction=$blockFraction)';
}

/// 多篇日记的滚动位置集合（按访问新旧排序的 LRU 映射，最多保留 [maxEntries] 篇）。
@immutable
class DiaryScrollPositions {
  DiaryScrollPositions._(Map<String, DiaryScrollPosition> entries)
    : _entries = Map<String, DiaryScrollPosition>.unmodifiable(entries);

  static const int schemaVersion = 1;

  /// 最多保留最近阅读的日记篇数，控制偏好存储体积。
  static const int maxEntries = 200;

  static final DiaryScrollPositions empty = DiaryScrollPositions._(
    const <String, DiaryScrollPosition>{},
  );

  final Map<String, DiaryScrollPosition> _entries;

  bool get isEmpty => _entries.isEmpty;
  int get length => _entries.length;
  Iterable<String> get diaryIds => _entries.keys;

  DiaryScrollPosition? operator [](String diaryId) => _entries[diaryId];

  /// 写入或更新一篇日记的滚动位置，并将其移到最近使用的末尾；超过 [maxEntries]
  /// 时淘汰最久未更新的条目。位置在顶端时改为移除。
  DiaryScrollPositions put(String diaryId, DiaryScrollPosition position) {
    if (diaryId.isEmpty) return this;
    if (position.isAtTop) return remove(diaryId);
    final next = <String, DiaryScrollPosition>{};
    for (final entry in _entries.entries) {
      if (entry.key != diaryId) {
        next[entry.key] = entry.value;
      }
    }
    next[diaryId] = position;
    while (next.length > maxEntries) {
      next.remove(next.keys.first);
    }
    return DiaryScrollPositions._(next);
  }

  DiaryScrollPositions remove(String diaryId) {
    if (!_entries.containsKey(diaryId)) return this;
    final next = <String, DiaryScrollPosition>{..._entries}..remove(diaryId);
    return next.isEmpty ? empty : DiaryScrollPositions._(next);
  }

  /// 编码为单键 JSON；为空时返回 null，由设置层删键。
  String? encode() {
    if (_entries.isEmpty) return null;
    final items = <String, Object>{
      for (final entry in _entries.entries) entry.key: entry.value.toJson(),
    };
    return jsonEncode(<String, Object>{'v': schemaVersion, 'items': items});
  }

  /// 容错解码；损坏或非法条目仅丢弃自身，不阻断其他篇的恢复。
  static DiaryScrollPositions decode(String? raw) {
    if (raw == null || raw.trim().isEmpty) return empty;
    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } catch (_) {
      return empty;
    }
    if (decoded is! Map) return empty;
    final items = decoded['items'];
    if (items is! Map) return empty;
    final parsed = <String, DiaryScrollPosition>{};
    for (final entry in items.entries) {
      final key = entry.key;
      if (key is! String || key.isEmpty) continue;
      final value = DiaryScrollPosition.fromJson(entry.value);
      if (value != null) {
        parsed[key] = value;
      }
    }
    while (parsed.length > maxEntries) {
      parsed.remove(parsed.keys.first);
    }
    return parsed.isEmpty ? empty : DiaryScrollPositions._(parsed);
  }
}

double _quantizeOffset(double value) {
  if (!value.isFinite) return 0.0;
  final clamped = value.clamp(
    -DiaryScrollPosition.maxSupportedOffset,
    DiaryScrollPosition.maxSupportedOffset,
  );
  return (clamped * 2.0).round() / 2.0;
}

double? _quantizeFraction(double? value) {
  if (value == null || !value.isFinite) return null;
  return (value.clamp(0.0, 1.0) * 1000.0).round() / 1000.0;
}

double? _validOffset(Object? raw) {
  final value = _finiteDouble(raw);
  if (value == null || value.abs() > DiaryScrollPosition.maxSupportedOffset) {
    return null;
  }
  return value;
}

double? _finiteDouble(Object? raw) {
  if (raw is num) {
    final value = raw.toDouble();
    return value.isFinite ? value : null;
  }
  return null;
}
