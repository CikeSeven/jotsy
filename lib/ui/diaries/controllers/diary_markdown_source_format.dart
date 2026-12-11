// Markdown 源码编辑模式的块级、行内与媒体标记写出器。
//
// 输入：块文档节点（`Document.toJson()` 里的单个节点）、缩进层级、编号列表序号
// 与界面语言（媒体标签）；
// 输出：面向人类阅读与外部编辑器兼容的标准 Markdown 源码文本（与
// `diary_markdown_source_parse.dart` / `diary_markdown_source_inline_parse.dart`
// 严格对称）。纯函数，无 IO、无 Flutter UI 依赖。
//
// 与 AI 工具写出器（`ai_template_markdown.dart`）的区别：
// 1. 提示块写出为标准 GitHub / Obsidian Alerts（`> [!NOTE]` 独占首行，正文写在
//    下一行 `> 正文`；有显式自定义图标时写入行尾 `{icon=...}` 属性）；
// 2. 折叠块写出为 `▾ 标题`（展开）/ `▸ 标题`（收起）加缩进子块；
// 3. 表格内与含反引号的行内代码优先采用多反引号写法（消除 `<code>` 标签），并按
//    实际写出的可见格式合并相邻片段，避免相邻代码反引号粘连；
// 4. 图片、视频、录音、附件与日记链接卡片写出为标准 Markdown 图片/链接语法，
//    远程资源保留原 URL，本地托管文件名按 URL 路径段编码后写为 `media/<文件名>`，
//    不暴露设备私有路径。

import 'package:flutter/widgets.dart' show StringCharacters;

import '../../../core/database/audio_embed_codec.dart';
import '../../../core/database/diary_blocks/diary_blocks_media.dart';
import '../../../core/database/diary_blocks/diary_blocks_schema.dart';
import '../../../core/database/diary_blocks/diary_blocks_table.dart';
import '../../../core/database/diary_blocks/diary_blocks_walk.dart';
import '../../../core/database/diary_blocks/diary_list_style.dart';
import '../../../core/database/file_embed_codec.dart';
import '../../../core/database/mind_map/mind_map_blocks.dart';
import '../../../utils/text_truncate.dart';
import '../../ai/tools/ai_diary_markdown.dart';
import '../../ai/tools/ai_template_markdown.dart';
import '../../ai/tools/ai_template_markdown_inline.dart';
import '../models/diary_text_colors.dart';

/// 折叠块展开 / 收起的前缀符号（与 Markdown 导出的 `▸` 视觉一致，并区分展开态）。
const String kDiarySourceToggleOpenPrefix = '▾';
const String kDiarySourceToggleCollapsedPrefix = '▸';

/// 提示块专属的行尾属性写法（仅在提示块上提取 `align` / `icon`，避免误删普通段落
/// 或表格单元格里的字面 `{icon=...}`）。
final RegExp diarySourceCalloutSuffixPattern = RegExp(
  r'(?:^|[ \t])\{((?:align=[A-Za-z-]+|icon=[^\s{}]+)'
  r'(?:[ \t]+(?:align=[A-Za-z-]+|icon=[^\s{}]+))*)\}[ \t]*$',
);

/// 提示块与紧邻同缩进普通引用之间的显式分隔注释（不依赖正文内容，且在 CommonMark
/// / GitHub 中合法终止前一个 blockquote 而不产生多余空段落）。
const String kDiarySourceCalloutBoundaryComment = '<!-- -->';

/// 线性判定一行是否为围栏代码块开围栏（无正则回溯，严格 O(n)）：
/// 避免长串 `~` 后接多个空格分隔词在正则引擎里产生二次回溯，同时与高亮器共享
/// 同一判定逻辑，不把段首多反引号行内代码误判为围栏。
({int indent, String marker, String info})? parseDiarySourceFenceOpen(
  String line,
) {
  var i = 0;
  while (i < line.length && (line[i] == ' ' || line[i] == '\t')) {
    i++;
  }
  if (i >= line.length) return null;
  final fenceChar = line[i];
  if (fenceChar != '`' && fenceChar != '~') return null;
  final markerStart = i;
  while (i < line.length && line[i] == fenceChar) {
    i++;
  }
  final markerLen = i - markerStart;
  if (markerLen < 3) return null;
  while (i < line.length && (line[i] == ' ' || line[i] == '\t')) {
    i++;
  }
  final infoStart = i;
  while (i < line.length && line[i] != ' ' && line[i] != '\t') {
    if (line[i] == '`') return null;
    i++;
  }
  final infoEnd = i;
  while (i < line.length && (line[i] == ' ' || line[i] == '\t')) {
    i++;
  }
  if (i != line.length) return null;
  return (
    indent: markerStart,
    marker: line.substring(markerStart, markerStart + markerLen),
    info: line.substring(infoStart, infoEnd),
  );
}

/// 一条媒体/嵌入块在源码中的规范标记与向后兼容的旧占位标记。
typedef DiarySourceEmbedMarks = ({String mark, String legacyMark});

/// 提示块底色档位 → GitHub / Obsidian Alert 类型名（6 档一一对应，保证往返无损）。
String diarySourceAlertTypeForTone(Object? tone) => switch (tone) {
  kDiaryCalloutToneBlue => 'NOTE',
  kDiaryCalloutToneGreen => 'TIP',
  kDiaryCalloutTonePurple => 'IMPORTANT',
  kDiaryCalloutToneYellow => 'WARNING',
  kDiaryCalloutToneRed => 'CAUTION',
  _ => 'CALLOUT',
};

/// GitHub / Obsidian Alert 类型名（不区分大小写）→ 提示块底色档位；
/// 默认中性档返回 null（对应稀疏写入，不写 `tone` 键）；无法识别的类型返回
/// `(recognized: false, tone: null)`。
({bool recognized, String? tone}) diarySourceToneForAlertType(String rawType) {
  return switch (rawType.trim().toLowerCase()) {
    'callout' ||
    'default' ||
    'neutral' ||
    'quote' ||
    'cite' => (recognized: true, tone: null),
    'note' ||
    'info' ||
    'todo' ||
    'blue' => (recognized: true, tone: kDiaryCalloutToneBlue),
    'tip' ||
    'hint' ||
    'success' ||
    'check' ||
    'done' ||
    'green' => (recognized: true, tone: kDiaryCalloutToneGreen),
    'important' ||
    'abstract' ||
    'summary' ||
    'tldr' ||
    'example' ||
    'purple' => (recognized: true, tone: kDiaryCalloutTonePurple),
    'warning' ||
    'attention' ||
    'question' ||
    'help' ||
    'faq' ||
    'yellow' => (recognized: true, tone: kDiaryCalloutToneYellow),
    'caution' ||
    'danger' ||
    'error' ||
    'bug' ||
    'failure' ||
    'fail' ||
    'missing' ||
    'red' => (recognized: true, tone: kDiaryCalloutToneRed),
    _ => (recognized: false, tone: null),
  };
}

/// 判断一个单字形串是否为可识别的提示块图标（Emoji / 符号，不含普通文字与标点）。
bool isDiarySourceCalloutIcon(String grapheme) {
  if (grapheme.isEmpty || grapheme.length > 8) return false;
  if (grapheme.characters.length != 1) return false;
  final runes = grapheme.runes.toList(growable: false);
  if (runes.isEmpty) return false;
  final first = runes.first;
  // 键帽 emoji（如 1️⃣、#️⃣）或带 Emoji 变体选择符（FE0F）的符号。
  if (runes.contains(0x20E3) || runes.contains(0xFE0F)) {
    return first < 0x4E00 || first > 0x9FFF;
  }
  return _isSymbolOrEmojiCodePoint(first);
}

bool _isSymbolOrEmojiCodePoint(int cp) {
  if (cp >= 0x1F000 && cp <= 0x1FAFF) return true; // 现代 Emoji 与象形符号
  if (cp >= 0x2600 && cp <= 0x27BF) return true; // 杂项符号与印刷符号（⚠️✅❗❓等）
  if (cp >= 0x2300 && cp <= 0x23FF) return true; // 杂项技术符号（⏰⌛等）
  if (cp >= 0x2B00 && cp <= 0x2BFF) return true; // 杂项符号与箭头（⭐等）
  if (cp == 0x203C || cp == 0x2049) return true; // ‼ ⁉
  if (cp == 0x2139 || (cp >= 0x2194 && cp <= 0x21AA)) return true; // ℹ️ 箭头
  if (cp == 0x25AA ||
      cp == 0x25AB ||
      cp == 0x25B6 ||
      cp == 0x25C0 ||
      (cp >= 0x25FB && cp <= 0x25FE)) {
    return true;
  }
  if (cp == 0x3030 || cp == 0x303D || cp == 0x3297 || cp == 0x3299) {
    return true;
  }
  return false;
}

/// 若 [text] 以单个可识别的提示块图标开头且紧跟空白或到达行尾，拆出该图标与剩余正文。
({String icon, String rest})? splitDiarySourceLeadingIcon(String text) {
  if (text.isEmpty) return null;
  final first = text.characters.first;
  if (!isDiarySourceCalloutIcon(first)) return null;
  final after = first.length;
  if (after == text.length) return (icon: first, rest: '');
  final next = text[after];
  if (next != ' ' && next != '\t') return null;
  return (icon: first, rest: text.substring(after).trimLeft());
}

/// 将媒体/嵌入块编码为标准 Markdown 标记（含旧占位别名）；普通文字/表格/分隔线返回 null。
DiarySourceEmbedMarks? formatDiarySourceEmbedMark(
  Map<String, Object?> node, {
  required AiDiaryMarks marks,
  required int Function() nextPhotoNumber,
  required int Function(String kind) nextEmbedNumber,
}) {
  final type = node[kDiaryBlockTypeKey];
  if (type is String &&
      (kDiaryTextBlockTypes.contains(type) ||
          type == kDiaryBlockDivider ||
          type == kDiaryBlockTable)) {
    return null;
  }
  final data = diaryBlockData(node);
  // 思维导图块保留独立的导图标记，不因节点附带图片而被改写成图片块。
  if (type == kDiaryBlockMindMap) {
    final number = nextEmbedNumber('mindmap');
    final legacy = marks.embed('mindmap', number, _mindMapSummary(data));
    return (mark: legacy, legacyMark: legacy);
  }
  final images = <DiaryBlockMedia>[
    for (final media in diaryNodeMedia(node))
      if (media.kind == DiaryBlockMediaKind.image) media,
  ];
  if (images.isNotEmpty) {
    final markParts = <String>[];
    final legacyParts = <String>[];
    for (final image in images) {
      final number = nextPhotoNumber();
      final legacy = marks.photo(number);
      final label = _escapeBracketLabel(_stripOuterBrackets(legacy));
      final dest = _mediaDestination(image.path, fallbackIndex: number);
      markParts.add('![$label]($dest)');
      legacyParts.add(legacy);
    }
    return (mark: markParts.join(' '), legacyMark: legacyParts.join(' '));
  }

  DiarySourceEmbedMarks linkEmbed(
    String kind, {
    String? info,
    String? sourcePath,
    bool preserveRawScheme = false,
  }) {
    final number = nextEmbedNumber(kind);
    final legacy = marks.embed(kind, number, info);
    final label = _escapeBracketLabel(_stripOuterBrackets(legacy));
    if (preserveRawScheme) {
      final target = sourcePath?.trim();
      if (target != null && target.isNotEmpty) {
        return (
          mark: '[$label](${_encodeRemoteDestination(target)})',
          legacyMark: legacy,
        );
      }
      return (mark: legacy, legacyMark: legacy);
    }
    final raw = sourcePath?.trim();
    if (raw == null || raw.isEmpty) {
      return (mark: legacy, legacyMark: legacy);
    }
    final dest = _mediaDestination(raw, fallbackIndex: number);
    return (mark: '[$label]($dest)', legacyMark: legacy);
  }

  return switch (type) {
    kDiaryBlockVideo => linkEmbed(
      'video',
      sourcePath: DiaryFileAttachment.tryDecode(data)?.path,
    ),
    kDiaryBlockAudio => () {
      final audio = DiaryAudioAttachment.tryDecode(data);
      return linkEmbed('audio', info: audio?.name, sourcePath: audio?.path);
    }(),
    kDiaryBlockAttachment => () {
      final file = DiaryFileAttachment.tryDecode(data);
      return linkEmbed('file', info: file?.name, sourcePath: file?.path);
    }(),
    kDiaryBlockLinkCard => linkEmbed(
      'link',
      info: data[kDiaryLinkCardTitleKey] as String?,
      sourcePath: data[kDiaryLinkCardTargetKey] as String?,
      preserveRawScheme: true,
    ),
    _ => () {
      final number = nextEmbedNumber('other');
      final legacy = marks.embed('other', number);
      return (mark: legacy, legacyMark: legacy);
    }(),
  };
}

String _mindMapSummary(Map<String, Object?> data) {
  final text = mindMapBlockPlainText(
    data,
  ).split('\n').where((line) => line.trim().isNotEmpty).join(' / ');
  return truncateCodeUnitsWithEllipsis(text, 400);
}

String _stripOuterBrackets(String raw) {
  if (raw.length >= 2 && raw.startsWith('[') && raw.endsWith(']')) {
    return raw.substring(1, raw.length - 1);
  }
  return raw;
}

String _escapeBracketLabel(String label) =>
    label.replaceAll('[', r'\[').replaceAll(']', r'\]');

bool _isRemoteUrl(String path) {
  final lower = path.toLowerCase();
  return lower.startsWith('http://') || lower.startsWith('https://');
}

/// 将媒体来源路径转为源码里展示的 Markdown 目标地址：
/// - 远程 URL（http/https）只编码会截断 Markdown 目标的字符，不对既有 URL 重复编码；
/// - 本地托管文件只提取文件名并按 URL 路径段编码为 `media/<文件名>`（正确转义 `#`、`%`、`?` 等），
///   避免泄露设备私有路径或被外部渲染器误解为锚点；
/// - data URI 或空文件名退回 `media/<编号>`。
String _mediaDestination(String? rawPath, {required int fallbackIndex}) {
  final path = rawPath?.trim() ?? '';
  if (path.isEmpty) return 'media/$fallbackIndex';
  if (_isRemoteUrl(path)) return _encodeRemoteDestination(path);
  if (path.toLowerCase().startsWith('data:')) return 'media/$fallbackIndex';
  final segments = path.split(RegExp(r'[/\\]+'));
  var fileName = '';
  for (var i = segments.length - 1; i >= 0; i--) {
    final seg = segments[i].trim();
    if (seg.isNotEmpty && seg != '.' && seg != '..') {
      fileName = seg;
      break;
    }
  }
  if (fileName.isEmpty) return 'media/$fallbackIndex';
  return 'media/${_encodePathSegment(fileName)}';
}

/// 编码单个本地文件名路径段：遵循 RFC 3986 并额外编码括号以防截断 Markdown 链接。
String _encodePathSegment(String segment) =>
    Uri.encodeComponent(segment).replaceAll('(', '%28').replaceAll(')', '%29');

/// 远程 URL 与内部协议地址：保留原有查询参数、锚点与百分号编码，仅转义破坏目标边界的字符。
String _encodeRemoteDestination(String path) => path
    .replaceAll(' ', '%20')
    .replaceAll('(', '%28')
    .replaceAll(')', '%29')
    .replaceAll('<', '%3C')
    .replaceAll('>', '%3E');

/// 将一个非媒体块（不含子块）写出为源码模式的标准 Markdown 行列表。
///
/// [terminateCalloutBeforeQuote] 为 true 且该块为提示块时，在末尾附一行
/// [kDiarySourceCalloutBoundaryComment]，作为不依赖正文内容的显式块边界，
/// 防止编辑提示块或紧随其后的普通引用时两者粘连合并。
List<String> formatDiarySourceBlockLines(
  Map<String, Object?> node, {
  int depth = 0,
  int number = 1,
  bool terminateCalloutBeforeQuote = false,
}) {
  final indent = '  ' * depth;
  final lines = <String>[];
  switch (node[kDiaryBlockTypeKey]) {
    case kDiaryBlockDivider:
      lines.add('$indent---');
    case kDiaryBlockTable:
      _writeTable(node, indent, lines);
    case kDiaryBlockCode:
      _writeCode(node, indent, lines);
    case kDiaryBlockCallout:
      _writeCallout(
        node,
        indent,
        lines,
        terminateBeforeQuote: terminateCalloutBeforeQuote,
      );
    case final type:
      lines.add('$indent${_textLine(node, type, number)}');
  }
  return lines;
}

/// 提示块写出为标准 GitHub / Obsidian Alert：`> [!TYPE]` 始终独占首行，正文或
/// 块属性写在下一条 `> …` 引用行；有显式图标或对齐时通过行尾 `{align=... icon=...}`
/// 保留，不污染首行标签。
void _writeCallout(
  Map<String, Object?> node,
  String indent,
  List<String> lines, {
  required bool terminateBeforeQuote,
}) {
  final data = diaryBlockData(node);
  final icon = data[kDiaryCalloutIconKey];
  final tone = data[kDiaryCalloutToneKey];
  var text = formatDiarySourceInline(diaryBlockDelta(node));
  // 极端历史数据若含不可放入 `{icon=...}` 的空白或花括号图标，回退 `<callout>` 保真。
  if (icon is String && icon.isNotEmpty && RegExp(r'[\s{}]').hasMatch(icon)) {
    final suffix = _suffix(kDiaryBlockCallout, data, includeIcon: false);
    if (suffix.isEmpty) text = _escapeCalloutSuffix(text);
    final attrs = <String>[
      ' icon="$icon"',
      if (tone is String) ' tone="$tone"',
    ].join();
    final line = '<callout$attrs>$text</callout>';
    lines.add('$indent${suffix.isEmpty ? line : '$line $suffix'}');
    return;
  }

  final alert = diarySourceAlertTypeForTone(tone);
  final suffix = _suffix(kDiaryBlockCallout, data, includeIcon: true);
  if (suffix.isEmpty) text = _escapeCalloutSuffix(text);
  lines.add('$indent> [!$alert]');
  if (text.isNotEmpty || suffix.isNotEmpty) {
    final body = text.isEmpty
        ? '> $suffix'
        : suffix.isEmpty
        ? '> $text'
        : '> $text $suffix';
    lines.add('$indent$body');
  }
  if (terminateBeforeQuote) {
    lines.add('$indent$kDiarySourceCalloutBoundaryComment');
  }
}

String _textLine(Map<String, Object?> node, Object? type, int number) {
  final data = diaryBlockData(node);
  var text = formatDiarySourceInline(diaryBlockDelta(node));
  final suffix = _suffix(type, data, includeIcon: false);
  if (suffix.isEmpty) text = aiTemplateEscapeSuffix(text);
  final line = switch (type) {
    kDiaryBlockHeading =>
      '${'#' * ((data[kDiaryBlockLevelKey] as num?)?.toInt() ?? 1)} $text',
    kDiaryBlockBulletedList => '- $text',
    kDiaryBlockNumberedList => '$number. $text',
    kDiaryBlockTodoList =>
      '- [${data[kDiaryBlockCheckedKey] == true ? 'x' : ' '}] $text',
    kDiaryBlockQuote => '> ${_escapeQuoteStart(text)}',
    kDiaryBlockToggleList => _formatToggleLine(data, text),
    _ => _escapeParagraphStart(text),
  };
  final trimmed = text.isEmpty ? line.trimRight() : line;
  return suffix.isEmpty ? trimmed : '$trimmed $suffix'.trimLeft();
}

String _formatToggleLine(Map<String, Object?> data, String text) {
  final prefix = data[kDiaryToggleCollapsedKey] == true
      ? kDiarySourceToggleCollapsedPrefix
      : kDiarySourceToggleOpenPrefix;
  return text.isEmpty ? prefix : '$prefix $text';
}

String _escapeQuoteStart(String text) {
  // 若普通引用正文以“导出风格 callout 图标 + 空格/行尾”开头，转义首字形以免
  // 读回时误判为提示块；`[!TYPE]` 的 `[` 已被行内转义器转成 `\[`，天然无歧义。
  if (splitDiarySourceLeadingIcon(text) != null) return '\\$text';
  return text;
}

final RegExp _toggleStart = RegExp(r'^[▸▾▶▼](?:[ \t]|$)');

String _escapeParagraphStart(String text) {
  if (_toggleStart.hasMatch(text)) return '\\$text';
  return aiTemplateEscapeParagraphStart(text);
}

String _escapeCalloutSuffix(String text) {
  final match = diarySourceCalloutSuffixPattern.firstMatch(text);
  if (match == null) return text;
  final brace = text.indexOf('{', match.start);
  return '${text.substring(0, brace)}\\${text.substring(brace)}';
}

String _suffix(
  Object? type,
  Map<String, Object?> data, {
  required bool includeIcon,
}) {
  final parts = <String>[
    if (data[kDiaryBlockAlignKey] case final String align) 'align=$align',
    if (type == kDiaryBlockParagraph)
      if (data[kDiaryParagraphIndentKey] case final bool indent)
        'indent=${indent ? 'on' : 'off'}',
    if (sanitizeDiaryListStyleId(type, data[kDiaryListStyleKey])
        case final String style)
      'list=$style',
    if (includeIcon && type == kDiaryBlockCallout)
      if (data[kDiaryCalloutIconKey] case final String icon
          when icon.isNotEmpty)
        'icon=$icon',
  ];
  return parts.isEmpty ? '' : '{${parts.join(' ')}}';
}

void _writeCode(Map<String, Object?> node, String indent, List<String> lines) {
  final code = diaryBlockText(node);
  final language = diaryBlockData(node)[kDiaryBlockLanguageKey];
  final codeLines = code.split('\n');
  var fence = '```';
  while (codeLines.any((line) => line.trimLeft().startsWith(fence))) {
    fence += '`';
  }
  lines.add('$indent$fence${language is String ? language : ''}');
  for (final line in codeLines) {
    lines.add(line.isEmpty ? '' : '$indent$line');
  }
  lines.add('$indent$fence');
}

void _writeTable(Map<String, Object?> node, String indent, List<String> lines) {
  final grid = DiaryTableGrid.of(node);
  if (grid == null) return;
  if (!grid.headerRow) lines.add('$indent$aiTemplateNoHeaderMarker');
  for (var row = 0; row < grid.rows; row++) {
    final cells = <String>[
      for (var col = 0; col < grid.cols; col++)
        <String>[
          for (final block in grid.textBlocksAt(row, col))
            _cellParagraph(block),
        ].join('<br>'),
    ];
    lines.add('$indent| ${cells.join(' | ')} |');
    if (row == 0) {
      lines.add(
        '$indent|${List<String>.filled(grid.cols, ' --- ').join('|')}|',
      );
    }
  }
}

final RegExp _delimiterCell = RegExp(r'^:?-+:?$');

String _cellParagraph(Map<String, Object?> block) {
  var text = formatDiarySourceInline(diaryBlockDelta(block), cell: true);
  if (_delimiterCell.hasMatch(text)) text = '\\$text';
  final align = diaryBlockData(block)[kDiaryBlockAlignKey];
  if (align is String) return '$text {align=$align}'.trimLeft();
  return aiTemplateEscapeSuffix(text);
}

// ---- 行内写出 ----

enum _InlineGroup { link, span, underline, script, bold, italic, strike }

const List<_InlineGroup> _tags = <_InlineGroup>[
  _InlineGroup.link,
  _InlineGroup.span,
  _InlineGroup.underline,
  _InlineGroup.script,
];
const List<_InlineGroup> _toggles = <_InlineGroup>[
  _InlineGroup.bold,
  _InlineGroup.italic,
  _InlineGroup.strike,
];

String? _groupValue(_InlineGroup group, Map<String, Object?> attributes) =>
    switch (group) {
      _InlineGroup.link => attributes[kDiaryInlineHref] as String?,
      _InlineGroup.span => _spanStyle(attributes),
      _InlineGroup.underline =>
        attributes[kDiaryInlineUnderline] == true ? 'u' : null,
      _InlineGroup.script => switch (attributes[kDiaryInlineScript]) {
        kDiaryScriptSuper => 'sup',
        kDiaryScriptSub => 'sub',
        _ => null,
      },
      _InlineGroup.bold => attributes[kDiaryInlineBold] == true ? '**' : null,
      _InlineGroup.italic =>
        attributes[kDiaryInlineItalic] == true ? '*' : null,
      _InlineGroup.strike =>
        attributes[kDiaryInlineStrikethrough] == true ? '~~' : null,
    };

String _openGroup(_InlineGroup group, String value) => switch (group) {
  _InlineGroup.link => '[',
  _InlineGroup.span => '<span style="$value">',
  _InlineGroup.underline => '<u>',
  _InlineGroup.script => '<$value>',
  _ => value,
};

String _closeGroup(_InlineGroup group, String value) => switch (group) {
  _InlineGroup.link => '](${_escapeHref(value)})',
  _InlineGroup.span => '</span>',
  _InlineGroup.underline => '</u>',
  _InlineGroup.script => '</$value>',
  _ => value,
};

String _escapeHref(String href) =>
    href.replaceAll('(', r'\(').replaceAll(')', r'\)').replaceAll(' ', '%20');

String? _spanStyle(Map<String, Object?> attributes) {
  final parts = <String>[
    if (_cssColor(attributes[kDiaryInlineTextColor], DiaryColorTarget.text)
        case final color?)
      'color: $color',
    if (_cssColor(
          attributes[kDiaryInlineBackgroundColor],
          DiaryColorTarget.background,
        )
        case final color?)
      'background-color: $color',
    if (_cssSize(attributes[kDiaryInlineSize]) case final size?)
      'font-size: $size',
  ];
  return parts.isEmpty ? null : parts.join('; ');
}

String? _cssColor(Object? raw, DiaryColorTarget target) {
  final color = parseDiaryColorValue(raw is String ? raw : null);
  if (color == null) return null;
  final preset = DiaryColorPreset.match(color, target);
  if (preset != null) return preset.name;
  final argb = color.toARGB32();
  final rgb = (argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0');
  final alpha = argb >>> 24;
  final hex =
      '#$rgb${alpha == 0xFF ? '' : alpha.toRadixString(16).padLeft(2, '0')}';
  return hex.toUpperCase();
}

String? _cssSize(Object? raw) => switch (raw) {
  final String tier when aiTemplateSizeTiers.contains(tier) => tier,
  final num value when value.isFinite => '$value',
  _ => null,
};

const String _escapedChars = r'\*`[]<~';

/// 用于在检测串中代表“格式边界/行内代码”（既非空白、非 ASCII 字母数字，也非 `=` / `_`）。
const String _boundarySentinel = '\u0001';

/// 把行内 Delta 按实际可写出的可见属性归约并合并相邻同类片段，避免像
/// `{code: true}` 与 `{code: true, bold: false}` 这类仅差不可见属性的相邻代码片段
/// 写出粘连的反引号定界符。
List<({String text, Map<String, Object?> attributes})> _mergeExpressibleRuns(
  List<Map<String, Object?>> delta,
) {
  final runs = <({String text, Map<String, Object?> attributes})>[];
  for (final op in delta) {
    final text = op['insert'];
    if (text is! String || text.isEmpty) continue;
    final raw = op['attributes'];
    final attrs = raw is Map
        ? _normalizeExpressibleAttributes(raw)
        : const <String, Object?>{};
    if (runs.isNotEmpty &&
        aiTemplateSameAttributes(runs.last.attributes, attrs)) {
      final last = runs.removeLast();
      runs.add((text: last.text + text, attributes: last.attributes));
    } else {
      runs.add((text: text, attributes: attrs));
    }
  }
  return runs;
}

Map<String, Object?> _normalizeExpressibleAttributes(
  Map<Object?, Object?> raw,
) {
  final normalized = <String, Object?>{};
  if (raw[kDiaryInlineBold] == true) normalized[kDiaryInlineBold] = true;
  if (raw[kDiaryInlineItalic] == true) normalized[kDiaryInlineItalic] = true;
  if (raw[kDiaryInlineUnderline] == true) {
    normalized[kDiaryInlineUnderline] = true;
  }
  if (raw[kDiaryInlineStrikethrough] == true) {
    normalized[kDiaryInlineStrikethrough] = true;
  }
  if (raw[kDiaryInlineCode] == true) normalized[kDiaryInlineCode] = true;
  if (raw[kDiaryInlineHref] case final String href when href.isNotEmpty) {
    normalized[kDiaryInlineHref] = href;
  }
  final script = raw[kDiaryInlineScript];
  if (script == kDiaryScriptSuper || script == kDiaryScriptSub) {
    normalized[kDiaryInlineScript] = script;
  }
  if (parseDiaryColorValue(
        raw[kDiaryInlineTextColor] is String
            ? raw[kDiaryInlineTextColor] as String
            : null,
      )
      case final color?) {
    normalized[kDiaryInlineTextColor] = encodeDiaryColor(color);
  }
  if (parseDiaryColorValue(
        raw[kDiaryInlineBackgroundColor] is String
            ? raw[kDiaryInlineBackgroundColor] as String
            : null,
      )
      case final color?) {
    normalized[kDiaryInlineBackgroundColor] = encodeDiaryColor(color);
  }
  if (_cssSize(raw[kDiaryInlineSize]) != null) {
    normalized[kDiaryInlineSize] = raw[kDiaryInlineSize];
  }
  return normalized;
}

/// 把行内 Delta 写出为源码模式的标准 Markdown 文字。
///
/// - 先按实际写出的可见属性合并相邻片段，避免相邻行内代码定界符粘连；
/// - 行内代码优先使用 CommonMark 多反引号定界符（消除 `<code>` 标签），仅在
///   表格单元格内且代码本身含字面 `\|` 这一极罕见边界时回退 `<code>`；
/// - 检测 `==高亮==` 与词边界 `_斜体_`/`__粗体__` 时以格式边界哨兵分隔不同片段
///   （尤其是行内代码），避免跨行内代码的字面 `==` 或 `_` 被错误拼接漏转义。
String formatDiarySourceInline(
  List<Map<String, Object?>> delta, {
  bool cell = false,
}) {
  final out = StringBuffer();
  final open = <_InlineGroup, String>{};

  void switchTo(Map<String, Object?> attributes) {
    for (final group in _toggles.reversed) {
      final value = open[group];
      if (value != null && _groupValue(group, attributes) == null) {
        out.write(value);
        open.remove(group);
      }
    }
    final changed = _tags.where(
      (group) => _groupValue(group, attributes) != open[group],
    );
    if (changed.isNotEmpty) {
      final from = changed.first.index;
      for (final group in _tags.reversed) {
        if (group.index < from) break;
        final value = open.remove(group);
        if (value != null) out.write(_closeGroup(group, value));
      }
      for (final group in _tags.skip(from)) {
        final value = _groupValue(group, attributes);
        if (value == null) continue;
        open[group] = value;
        if (group == _InlineGroup.link) _escapeTrailingBang(out);
        out.write(_openGroup(group, value));
      }
    }
    for (final group in _toggles) {
      final value = _groupValue(group, attributes);
      if (value != null && open[group] == null) {
        open[group] = value;
        out.write(value);
      }
    }
  }

  final runs = _mergeExpressibleRuns(delta);
  // 构建带边界哨兵的检测串：每个格式切换/行内代码处都会产生非空白非字母标记，
  // 绝不能把跨代码的两侧普通文字直接拼成一个词或一串等号。
  final probeBuffer = StringBuffer();
  for (var idx = 0; idx < runs.length; idx++) {
    if (idx > 0) probeBuffer.write(_boundarySentinel);
    final run = runs[idx];
    if (run.attributes[kDiaryInlineCode] == true) {
      probeBuffer.write(_boundarySentinel);
    } else {
      probeBuffer.write(run.text);
    }
  }
  final probeAll = probeBuffer.toString();
  final escapeHighlights = _countPotentialHighlights(probeAll) >= 2;
  final escapeUnderscores = _countPotentialUnderscores(probeAll) >= 2;

  for (var idx = 0; idx < runs.length; idx++) {
    final run = runs[idx];
    final attributes = run.attributes;
    switchTo(attributes);
    if (attributes[kDiaryInlineCode] == true) {
      out.write(_formatInlineCode(run.text, cell: cell));
      continue;
    }
    var text = _escapePlainText(
      run.text,
      cell: cell,
      escapeHighlights: escapeHighlights,
      escapeUnderscores: escapeUnderscores,
      hasPrecedingSibling: idx > 0,
      hasFollowingSibling: idx + 1 < runs.length,
    );
    if (out.isEmpty && text.isNotEmpty && _isSpace(text[0])) text = '\\$text';
    out.write(text);
  }
  switchTo(const <String, Object?>{});

  final result = out.toString();
  final cut = result.length - 1;
  if (cut >= 0 && _isSpace(result[cut]) && !_escapedAt(result, cut)) {
    return '${result.substring(0, cut)}\\${result.substring(cut)}';
  }
  return result;
}

String _formatInlineCode(String code, {required bool cell}) {
  if (cell && code.contains(r'\|')) {
    return '<code>${_escapeBasic(code, cell: true)}</code>';
  }
  final payload = cell ? code.replaceAll('|', r'\|') : code;
  return _wrapCodeSpan(payload);
}

/// CommonMark 多反引号代码 span：定界符长度取内容中最长连续反引号数 + 1；
/// 首尾触及反引号，或首尾均为单个空格且不全为空格时，内侧各补一个空格。
String _wrapCodeSpan(String payload) {
  var longest = 0;
  for (final match in RegExp('`+').allMatches(payload)) {
    final len = match.end - match.start;
    if (len > longest) longest = len;
  }
  final fence = '`' * (longest + 1);
  final needsPadding =
      payload.startsWith('`') ||
      payload.endsWith('`') ||
      (payload.length >= 2 &&
          payload.startsWith(' ') &&
          payload.endsWith(' ') &&
          payload.trim().isNotEmpty);
  return needsPadding ? '$fence $payload $fence' : '$fence$payload$fence';
}

String _escapeBasic(String text, {required bool cell}) {
  final buffer = StringBuffer();
  for (final rune in text.runes) {
    final char = String.fromCharCode(rune);
    if (_escapedChars.contains(char) || (cell && char == '|')) {
      buffer.write(r'\');
    }
    buffer.write(char);
  }
  return buffer.toString();
}

int _countPotentialHighlights(String text) {
  var count = 0;
  var i = 0;
  while (i < text.length) {
    if (text[i] != '=') {
      i++;
      continue;
    }
    var end = i;
    while (end < text.length && text[end] == '=') {
      end++;
    }
    if (end - i == 2) {
      final beforeSpace = i == 0 || _isSpace(text[i - 1]);
      final afterSpace = end == text.length || _isSpace(text[end]);
      if (!(beforeSpace && afterSpace)) count++;
    }
    i = end;
  }
  return count;
}

int _countPotentialUnderscores(String text) {
  var count = 0;
  var i = 0;
  while (i < text.length) {
    if (text[i] != '_') {
      i++;
      continue;
    }
    var end = i;
    while (end < text.length && text[end] == '_') {
      end++;
    }
    if (end - i <= 3) {
      final prevAlnum = i > 0 && isAsciiAlnum(text.codeUnitAt(i - 1));
      final nextAlnum = end < text.length && isAsciiAlnum(text.codeUnitAt(end));
      final prevSpace = i == 0 || _isSpace(text[i - 1]);
      final nextSpace = end == text.length || _isSpace(text[end]);
      if ((!prevAlnum && !nextSpace) || (!prevSpace && !nextAlnum)) count++;
    }
    i = end;
  }
  return count;
}

/// 最小化转义普通文字：结合片段前后的实际邻居边界，仅在整段存在至少两处可能构成
/// `==高亮==` 或词边界 `_斜体_`/`__粗体__` 的字符序列时转义，避免污染常规下划线与等号。
String _escapePlainText(
  String text, {
  required bool cell,
  required bool escapeHighlights,
  required bool escapeUnderscores,
  required bool hasPrecedingSibling,
  required bool hasFollowingSibling,
}) {
  final buffer = StringBuffer();
  var i = 0;
  while (i < text.length) {
    final ch = text[i];
    if (ch == '=') {
      var end = i;
      while (end < text.length && text[end] == '=') {
        end++;
      }
      final len = end - i;
      final beforeSpace =
          (i == 0 && !hasPrecedingSibling) || (i > 0 && _isSpace(text[i - 1]));
      final afterSpace =
          (end == text.length && !hasFollowingSibling) ||
          (end < text.length && _isSpace(text[end]));
      // 仅长度恰好为 2 且非两侧均空白（即可能构成 ==高亮== 边界）的 `==` 才转义。
      if (escapeHighlights && len == 2 && !(beforeSpace && afterSpace)) {
        buffer.write(r'\==');
      } else {
        buffer.write(text.substring(i, end));
      }
      i = end;
      continue;
    }
    if (ch == '_') {
      var end = i;
      while (end < text.length && text[end] == '_') {
        end++;
      }
      final len = end - i;
      final prevAlnum = i > 0 && isAsciiAlnum(text.codeUnitAt(i - 1));
      final nextAlnum = end < text.length && isAsciiAlnum(text.codeUnitAt(end));
      final prevSpace =
          (i == 0 && !hasPrecedingSibling) || (i > 0 && _isSpace(text[i - 1]));
      final nextSpace =
          (end == text.length && !hasFollowingSibling) ||
          (end < text.length && _isSpace(text[end]));
      final canOpen = !prevAlnum && !nextSpace;
      final canClose = !prevSpace && !nextAlnum;
      // 连续 4 个及以上（____ 填空线）、词内下划线（foo_bar）与孤立空格下划线均不转义。
      if (escapeUnderscores && len <= 3 && (canOpen || canClose)) {
        for (var k = 0; k < len; k++) {
          buffer.write(r'\_');
        }
      } else {
        buffer.write(text.substring(i, end));
      }
      i = end;
      continue;
    }
    final unit = text.codeUnitAt(i);
    if (unit >= 0xD800 && unit <= 0xDBFF && i + 1 < text.length) {
      buffer.write(text.substring(i, i + 2));
      i += 2;
      continue;
    }
    if (_escapedChars.contains(ch) || (cell && ch == '|')) {
      buffer.write(r'\');
    }
    buffer.write(ch);
    i++;
  }
  return buffer.toString();
}

/// ASCII 字母或数字：用于 `_斜体_` / `__粗体__` 的词内保护（避免 `foo_bar` 误触发）。
bool isAsciiAlnum(int unit) =>
    (unit >= 0x30 && unit <= 0x39) ||
    (unit >= 0x41 && unit <= 0x5A) ||
    (unit >= 0x61 && unit <= 0x7A);

bool _isSpace(String char) => char == ' ' || char == '\t';

void _escapeTrailingBang(StringBuffer out) {
  final text = out.toString();
  final last = text.length - 1;
  if (last < 0 || text[last] != '!' || _escapedAt(text, last)) return;
  out
    ..clear()
    ..write(text.substring(0, last))
    ..write(r'\!');
}

bool _escapedAt(String text, int index) {
  var count = 0;
  for (var i = index - 1; i >= 0 && text[i] == r'\'; i--) {
    count++;
  }
  return count.isOdd;
}
