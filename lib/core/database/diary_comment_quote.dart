import 'dart:convert';

import 'package:meta/meta.dart';

/// 写引用评论时在界面侧截取引用原文的上限（按字形簇计）。数据库与备份层
/// 不截断，保证旧数据与备份原样恢复。
const int kDiaryCommentQuoteMaxLength = 500;

/// 引用锚点前后上下文的截取长度（UTF-16 码元上限），用于正文被编辑后在
/// 出现重复词句时精准重定位。
const int kDiaryCommentQuoteContextLength = 32;

/// 日记留言引用的正文片段与锚点（`diary_comments.quote`，schema v27）。
///
/// 设计要点（纯 Dart，不依赖编辑器包，可在后台 isolate 中直接编解码）：
/// - 独立于日记正文存储，写 / 改 / 删引用评论不改写日记 `content` 与
///   `updatedAt`；
/// - [text] 为被引用的正文纯文本（跨块时以 `\n` 分隔），必须含非空白字符；
/// - [prefix] / [suffix] 保留紧邻前后上下文，不裁剪首尾空白（空白本身参与
///   上下文匹配）；
/// - [blockIndex] / [startOffset] / [endOffset] 为创建时的位置提示（加速精确
///   命中与消歧），正文增删段落后仍可凭 [text] + [prefix] + [suffix] 重新定位。
@immutable
class DiaryCommentQuote {
  const DiaryCommentQuote({
    required this.text,
    this.prefix = '',
    this.suffix = '',
    this.blockIndex,
    this.startOffset,
    this.endOffset,
  });

  /// 被引用的正文原文（跨块时以 `\n` 分隔）。
  final String text;

  /// 引用起点前的上下文（紧挨 [text] 之前）。
  final String prefix;

  /// 引用终点后的上下文（紧挨 [text] 之后）。
  final String suffix;

  /// 引用起始文字块在文档先序文字块列表中的序号提示（0 起）。
  final int? blockIndex;

  /// 引用在起始文字块内的 UTF-16 起点偏移提示（0 起）。
  final int? startOffset;

  /// 单块引用时为起始块内的终点偏移；跨块引用时为终点块内的终点偏移。
  final int? endOffset;

  /// 折叠换行与连续空白后的单行摘录（用于卡片与选择列表展示）。
  String get singleLineExcerpt => text.replaceAll(RegExp(r'\s+'), ' ').trim();

  /// 转为紧凑、键序固定的 JSON 对象（供写库与局域网同步规范化共用）。
  Map<String, Object?> toJson() => <String, Object?>{
    'text': text,
    if (prefix.isNotEmpty) 'prefix': prefix,
    if (suffix.isNotEmpty) 'suffix': suffix,
    if (blockIndex != null) 'blockIndex': blockIndex,
    if (startOffset != null) 'startOffset': startOffset,
    if (endOffset != null) 'endOffset': endOffset,
  };

  /// 从已解析的 JSON 对象构造；非法或 [text] 为空白时返回 null。
  static DiaryCommentQuote? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final rawText = raw['text'];
    if (rawText is! String) return null;
    final text = _normalizeLineBreaks(rawText);
    if (text.trim().isEmpty) return null;
    final rawPrefix = raw['prefix'];
    final rawSuffix = raw['suffix'];
    return DiaryCommentQuote(
      text: text,
      prefix: rawPrefix is String ? _normalizeLineBreaks(rawPrefix) : '',
      suffix: rawSuffix is String ? _normalizeLineBreaks(rawSuffix) : '',
      blockIndex: _nonNegativeInt(raw['blockIndex']),
      startOffset: _nonNegativeInt(raw['startOffset']),
      endOffset: _nonNegativeInt(raw['endOffset']),
    );
  }

  /// 规范化一份引用对象；[text] 为空白时返回 null。
  DiaryCommentQuote? normalized() {
    final normalizedText = _normalizeLineBreaks(text);
    if (normalizedText.trim().isEmpty) return null;
    return DiaryCommentQuote(
      text: normalizedText,
      prefix: _normalizeLineBreaks(prefix),
      suffix: _normalizeLineBreaks(suffix),
      blockIndex: _nonNegativeInt(blockIndex),
      startOffset: _nonNegativeInt(startOffset),
      endOffset: _nonNegativeInt(endOffset),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is DiaryCommentQuote &&
      other.text == text &&
      other.prefix == prefix &&
      other.suffix == suffix &&
      other.blockIndex == blockIndex &&
      other.startOffset == startOffset &&
      other.endOffset == endOffset;

  @override
  int get hashCode =>
      Object.hash(text, prefix, suffix, blockIndex, startOffset, endOffset);
}

/// 把引用编码为 `diary_comments.quote` 列值；无引用或内容为空白时返回 null。
String? encodeDiaryCommentQuote(DiaryCommentQuote? quote) {
  final normalized = quote?.normalized();
  if (normalized == null) return null;
  return jsonEncode(normalized.toJson());
}

/// 解码 `diary_comments.quote` 列值；空值或坏数据返回 null，不抛异常。
DiaryCommentQuote? decodeDiaryCommentQuote(String? raw) {
  if (raw == null || raw.isEmpty) return null;
  final Object? decoded;
  try {
    decoded = jsonDecode(raw);
  } on FormatException {
    return null;
  }
  return DiaryCommentQuote.fromJson(decoded);
}

/// 规整 `diary_comments.quote` 列值（备份、写库、同步规范化共用）：
/// 坏数据或空引用归为 null，合法引用统一为固定键序的紧凑 JSON。
String? normalizeDiaryCommentQuote(String? raw) =>
    encodeDiaryCommentQuote(decodeDiaryCommentQuote(raw));

String _normalizeLineBreaks(String value) =>
    value.replaceAll('\r\n', '\n').replaceAll('\r', '\n');

int? _nonNegativeInt(Object? raw) {
  if (raw is int && raw >= 0) return raw;
  return null;
}
