import 'dart:convert';

import 'package:flutter/foundation.dart' show visibleForTesting;

import 'backup_constants.dart';

/// 托管媒体相对 documents 的定位键，形如 `diary_images/media_x/a.jpg`。
///
/// 数据库存的是写入时的绝对路径，但 iOS 容器路径会随应用更新变化、备份恢复
/// 也会换根目录，所以引用与磁盘文件统一按“最后一个托管目录名及之后的部分”
/// 比对，与备份恢复重绑路径的定位规则一致。不含托管目录或带 `..` 时返回 null。
String? diaryMediaKeyOf(String path) {
  final segments = path
      .replaceAll('\\', '/')
      .split('/')
      .where((segment) => segment.isNotEmpty && segment != '.')
      .toList(growable: false);
  var index = -1;
  for (final name in backupMediaDirectories) {
    final candidate = segments.lastIndexOf(name);
    if (candidate > index) index = candidate;
  }
  if (index < 0 || index + 1 >= segments.length) return null;
  final rest = segments.sublist(index);
  if (rest.contains('..')) return null;
  return rest.join('/');
}

/// 汇总日记正文、封面、metadata 与草稿里出现过的托管媒体引用。
///
/// 不按具体 embed 类型解析，而是遍历 JSON 里的每个字符串（包括附件 metadata
/// 这类嵌套 JSON 字符串），只要提到托管目录就记为引用：历史 AppFlowy 正文、
/// 旧版附件格式以及以后新增的 embed 都不会因为解析遗漏而被误删。
/// 精确键查不到时，再按“原文包含该键”兜底，宁可多留文件也不误删。
class DiaryMediaReferences {
  DiaryMediaReferences(Iterable<String?> sources) {
    for (final source in sources) {
      if (source != null) _visitString(source);
    }
  }

  final Set<String> _keys = <String>{};
  final List<String> _mentions = <String>[];

  /// 精确识别出的托管媒体键，不含只能靠“原文包含”兜底的提及；导出日记包时
  /// 据此复制被引用的文件。
  Set<String> get keys => Set.unmodifiable(_keys);

  /// 退回子串兜底的复合提及条数（测试用）。
  @visibleForTesting
  int get debugMentionCount => _mentions.length;

  bool contains(String key) =>
      _keys.contains(key) || _mentions.any((mention) => mention.contains(key));

  void _visitString(String value) {
    if (!backupMediaDirectories.any(value.contains)) return;
    final trimmed = value.trim();
    if (trimmed.startsWith('{') || trimmed.startsWith('[')) {
      try {
        _visitJson(jsonDecode(trimmed));
        return;
      } on FormatException {
        // 不是合法 JSON，按普通文本兜底。
      }
    }
    final normalized = trimmed.replaceAll('\\', '/');
    _record(normalized);
    if (normalized.startsWith('file:')) {
      try {
        _record(Uri.decodeComponent(Uri.parse(normalized).path));
      } on FormatException {
        // 编码损坏的 URI 只保留原文匹配。
      }
    }
  }

  void _record(String mention) {
    final key = diaryMediaKeyOf(mention);
    if (key != null) {
      _keys.add(key);
      // 单纯一条干净的文件路径已由 _keys 精确覆盖，不再重复塞进 _mentions，
      // 避免内存翻倍且让 contains() 在常规路径保持 O(1)。只要字符串带有空白、
      // URI 片段/查询（#、?）、括号、逗号、引号或额外托管目录名，就保留到
      // _mentions 做子串兜底，绝不因无法精确解析而误删仍被引用的媒体。
      final prefixEnd = mention.length - key.length;
      if (prefixEnd >= 0 &&
          mention.endsWith(key) &&
          (prefixEnd == 0 || mention.codeUnitAt(prefixEnd - 1) == 0x2F) &&
          !_hasConservativeMentionChar(mention) &&
          !backupMediaDirectories.any((dir) {
            final idx = mention.indexOf(dir);
            return idx >= 0 && idx < prefixEnd;
          })) {
        return;
      }
    }
    _mentions.add(mention);
  }

  /// 只要路径字符串出现空白、URI 片段/查询或常见包装/分隔标点，就按保守策略
  /// 留进 `_mentions` 做子串匹配（例如 `photo.jpg#preview`、`photo.jpg?v=1`、
  /// `[img](diary_images/a.jpg)` 或含说明文字的旧字段）。
  static bool _hasConservativeMentionChar(String value) {
    for (var i = 0; i < value.length; i++) {
      final c = value.codeUnitAt(i);
      if (c <= 0x20 || // 空白与控制字符
          c == 0x22 || // "
          c == 0x23 || // #
          c == 0x27 || // '
          c == 0x28 || // (
          c == 0x29 || // )
          c == 0x2C || // ,
          c == 0x3B || // ;
          c == 0x3C || // <
          c == 0x3E || // >
          c == 0x3F || // ?
          c == 0x5B || // [
          c == 0x5D || // ]
          c == 0x7B || // {
          c == 0x7C || // |
          c == 0x7D) {
        return true;
      }
    }
    return false;
  }

  void _visitJson(Object? node) {
    if (node is String) {
      _visitString(node);
    } else if (node is List) {
      node.forEach(_visitJson);
    } else if (node is Map) {
      for (final entry in node.entries) {
        _visitJson(entry.key);
        _visitJson(entry.value);
      }
    }
  }
}
