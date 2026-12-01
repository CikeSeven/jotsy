// Markdown 源码编辑器的块级行扫描器（配合 `diary_markdown_source.dart` 使用）。
//
// 输入：已规范化为 LF 的源码行列表、已知媒体占位标记集合、已有代码块集合、
// 已有空提示块行集合与单行特殊读法；
// 输出：带原始行范围 `[start, end)` 的 [AiMarkdownBlockEntry] 列表。纯函数，无 IO。
//
// 核心能力与保护：
// 1. 未闭合代码围栏遇已知媒体标记提前截断，避免吞掉原文档媒体；
// 2. 表体超出表头列数保留全部单元格，交 `normalizeDiaryTable` 展开不丢内容；
// 3. 表格格内 `<br>` 拆分感知反引号代码 span，且反引号内 `\|` 还原为 `|`；
// 4. 提示块支持 GitHub / Obsidian Alerts（单行与多行）、导出风格 `> 💡 文字`
//    与旧 `<callout>` 标签；
// 5. 折叠块支持 `▾ 标题`（展开）/ `▸ 标题`（收起）、HTML `<details>`/`<summary>`
//    （单行、多行与嵌套）及旧 `<toggle>` 标签。

import 'dart:math' as math;

import '../../../core/database/code_block_codec.dart';
import '../../../core/database/diary_blocks/diary_blocks_schema.dart';
import '../../../core/database/diary_blocks/diary_list_style.dart';
import '../../ai/tools/ai_template_markdown.dart';
import '../../ai/tools/ai_template_markdown_parse.dart';
import 'diary_markdown_source_format.dart';
import 'diary_markdown_source_inline_parse.dart';

/// 逐行扫描源码为块条目列表（未挂树、未清洗）。
///
/// [existingCodeBlocks] 为原文档已有代码块写出后的完整文本集合：原有代码块
/// 若恰好包含形如媒体占位的示例文字，可完整保留；新输入或配对错位的围栏在遇到
/// [knownMarks] 时提前截断，避免吞掉原文档媒体块。
/// [existingEmptyCalloutLines] 为原文档已有的无正文提示块整行文本，防止它与
/// 紧邻的普通引用在编辑别处时被合并成多行 GitHub Alert。
List<AiMarkdownBlockEntry> parseDiarySourceBlockEntries(
  List<String> lines, {
  required Set<String> knownMarks,
  required Set<String> existingCodeBlocks,
  Set<String> existingEmptyCalloutLines = const <String>{},
  required AiMarkdownLineReader lineReader,
}) => _scanLines(
  lines,
  rangeStart: 0,
  rangeEnd: lines.length,
  baseDepthOffset: 0,
  minIndentStrip: 0,
  knownMarks: knownMarks,
  existingCodeBlocks: existingCodeBlocks,
  existingEmptyCalloutLines: existingEmptyCalloutLines,
  lineReader: lineReader,
);

List<AiMarkdownBlockEntry> _scanLines(
  List<String> lines, {
  required int rangeStart,
  required int rangeEnd,
  required int baseDepthOffset,
  required int minIndentStrip,
  required Set<String> knownMarks,
  required Set<String> existingCodeBlocks,
  required Set<String> existingEmptyCalloutLines,
  required AiMarkdownLineReader lineReader,
}) {
  final entries = <AiMarkdownBlockEntry>[];
  var i = rangeStart;
  while (i < rangeEnd) {
    final start = i;
    final (:spaces, :content) = _indentOf(lines[i]);
    final rawDepth = spaces ~/ 2;
    final int depth =
        baseDepthOffset + math.max<int>(0, rawDepth - minIndentStrip);

    // 1. 围栏代码块
    final fence = _fenceOpen.firstMatch(content);
    if (fence != null) {
      final (node, next) = _parseCode(
        lines,
        i,
        rangeEnd,
        spaces,
        fence,
        knownMarks: knownMarks,
        existingCodeBlocks: existingCodeBlocks,
      );
      entries.add((depth: depth, node: node, start: start, end: next));
      i = next;
      continue;
    }

    // 2. HTML <details> 折叠块（单行 / 多行 / 嵌套）
    final details = _detailsOpen.firstMatch(content);
    if (details != null) {
      final parsed = _tryParseDetails(
        lines,
        i,
        rangeEnd,
        depth: depth,
        match: details,
        knownMarks: knownMarks,
        existingCodeBlocks: existingCodeBlocks,
        existingEmptyCalloutLines: existingEmptyCalloutLines,
        lineReader: lineReader,
      );
      if (parsed != null) {
        entries.addAll(parsed.entries);
        i = parsed.next;
        continue;
      }
    }

    // 3. GFM 管道表格（可选上方 `<!-- no header row -->`）
    final noHeader = content.trim() == aiTemplateNoHeaderMarker;
    final tableAt = noHeader ? i + 1 : i;
    if (tableAt < rangeEnd && _isTableStart(lines, tableAt, rangeEnd)) {
      final (node, next) = _parseTable(
        lines,
        tableAt,
        rangeEnd,
        headerRow: !noHeader,
      );
      entries.add((depth: depth, node: node, start: start, end: next));
      i = next;
      continue;
    }

    // 4. 多行 GitHub / Obsidian Alert（`> [!NOTE]\n> 正文`）
    final multiAlert = _tryParseMultiLineAlert(
      lines,
      i,
      rangeEnd,
      rawDepth: rawDepth,
      depth: depth,
      content: content,
      existingEmptyCalloutLines: existingEmptyCalloutLines,
    );
    if (multiAlert != null) {
      entries.addAll(multiAlert.entries);
      i = multiAlert.next;
      continue;
    }

    i++;
    if (_comment.hasMatch(content) || _closingTag.hasMatch(content)) continue;
    final special = lineReader(content);
    for (final node
        in special ??
            <Map<String, Object?>>[parseDiarySourceLineBlock(content)]) {
      entries.add((depth: depth, node: node, start: start, end: i));
    }
  }
  return entries;
}

({int spaces, String content}) _indentOf(String line) {
  var spaces = 0;
  var index = 0;
  while (index < line.length) {
    final char = line[index];
    if (char == ' ') {
      spaces++;
    } else if (char == '\t') {
      spaces += 2;
    } else {
      break;
    }
    index++;
  }
  return (spaces: spaces, content: _trimRightUnescaped(line.substring(index)));
}

String _trimRightUnescaped(String text) {
  var end = text.length;
  while (end > 0 && (text[end - 1] == ' ' || text[end - 1] == '\t')) {
    if (_escapedBefore(text, end - 1)) break;
    end--;
  }
  return text.substring(0, end);
}

bool _escapedBefore(String text, int index) {
  var slashes = 0;
  for (var i = index - 1; i >= 0 && text[i] == r'\'; i--) {
    slashes++;
  }
  return slashes.isOdd;
}

final RegExp _comment = RegExp(r'^<!--.*-->$');
final RegExp _closingTag = RegExp(
  r'^</(?:callout|toggle|details|summary)>$',
  caseSensitive: false,
);
final RegExp _fenceOpen = RegExp(r'^(`{3,}|~{3,})[ \t]*([^`\s]*)[ \t]*$');
final RegExp _divider = RegExp(r'^(?:-{3,}|\*{3,}|_{3,})$');
final RegExp _heading = RegExp(r'^(#{1,6})(?:[ \t]+(.*))?$');
final RegExp _todo = RegExp(r'^[-*+][ \t]+\[([ xX])\](?:[ \t]+(.*))?$');
final RegExp _bullet = RegExp(r'^[-*+](?:[ \t]+(.*))?$');
final RegExp _numbered = RegExp(r'^\d{1,9}[.)](?:[ \t]+(.*))?$');
final RegExp _togglePrefix = RegExp(r'^([▸▾▶▼])(?:[ \t]+(.*))?$');
final RegExp _quote = RegExp(r'^>[ \t]*(.*)$');
final RegExp _alertLine = RegExp(
  r'^>[ \t]*\[!([A-Za-z][A-Za-z0-9_-]*)\]([+-])?(?:[ \t]+(.*))?$',
);
final RegExp _calloutTag = RegExp(r'^<callout\b([^>]*)>(.*?)(?:</callout>)?$');
final RegExp _toggleTag = RegExp(r'^<toggle\b([^>]*)>(.*?)(?:</toggle>)?$');
final RegExp _detailsOpen = RegExp(
  r'^<details\b([^>]*)>(.*)$',
  caseSensitive: false,
);
final RegExp _detailsClose = RegExp(r'</details\s*>', caseSensitive: false);
final RegExp _summaryTag = RegExp(
  r'<summary\b[^>]*>(.*?)</summary\s*>',
  caseSensitive: false,
);
final RegExp _attribute = RegExp(
  r'''([a-zA-Z-]+)(?:\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'>]+)))?''',
);

/// 单行内容（已去缩进与未转义尾随空白）解析为块节点（不含子块）。
Map<String, Object?> parseDiarySourceLineBlock(String content) {
  if (_divider.hasMatch(content)) {
    return <String, Object?>{kDiaryBlockTypeKey: kDiaryBlockDivider};
  }
  final (:line, :options) = _extractBlockSuffix(content);

  String type = kDiaryBlockParagraph;
  var text = line;
  final data = <String, Object?>{};

  if (_heading.firstMatch(line) case final match?) {
    type = kDiaryBlockHeading;
    data[kDiaryBlockLevelKey] = match.group(1)!.length;
    text = match.group(2) ?? '';
  } else if (_todo.firstMatch(line) case final match?) {
    type = kDiaryBlockTodoList;
    data[kDiaryBlockCheckedKey] = match.group(1) != ' ';
    text = match.group(2) ?? '';
  } else if (_bullet.firstMatch(line) case final match?) {
    type = kDiaryBlockBulletedList;
    text = match.group(1) ?? '';
  } else if (_numbered.firstMatch(line) case final match?) {
    type = kDiaryBlockNumberedList;
    text = match.group(1) ?? '';
  } else if (_togglePrefix.firstMatch(line) case final match?) {
    type = kDiaryBlockToggleList;
    final symbol = match.group(1)!;
    if (symbol == kDiarySourceToggleCollapsedPrefix || symbol == '▶') {
      data[kDiaryToggleCollapsedKey] = true;
    }
    text = match.group(2) ?? '';
  } else if (_alertLine.firstMatch(line) case final match?) {
    type = kDiaryBlockCallout;
    final rawType = match.group(1)!;
    final tone = diarySourceToneForAlertType(rawType).tone;
    if (tone != null) data[kDiaryCalloutToneKey] = tone;
    final rest = (match.group(3) ?? '').trimLeft();
    final iconSplit = splitDiarySourceLeadingIcon(rest);
    if (iconSplit != null) {
      data[kDiaryCalloutIconKey] = iconSplit.icon;
      text = iconSplit.rest;
    } else {
      text = rest;
    }
  } else if (_quote.firstMatch(line) case final match?) {
    final quoted = match.group(1)!;
    final iconSplit = splitDiarySourceLeadingIcon(quoted);
    if (iconSplit != null) {
      // 兼容 Markdown 导出风格：`> 💡 文字` 读回为提示块（普通引用含 emoji 时
      // 写出端已用 `\` 转义首字形，不会落入这里）。
      type = kDiaryBlockCallout;
      data[kDiaryCalloutIconKey] = iconSplit.icon;
      text = iconSplit.rest;
    } else {
      type = kDiaryBlockQuote;
      text = quoted;
    }
  } else if (_calloutTag.firstMatch(line) case final match?) {
    // 向后兼容旧 `<callout icon="..." tone="...">...</callout>` 写法。
    type = kDiaryBlockCallout;
    final attributes = _attributes(match.group(1)!);
    if (attributes['icon'] case final icon? when icon.isNotEmpty) {
      data[kDiaryCalloutIconKey] = icon;
    }
    if (attributes['tone'] case final tone? when tone.isNotEmpty) {
      data[kDiaryCalloutToneKey] = tone.toLowerCase();
    }
    text = match.group(2)!.trimLeft();
  } else if (_toggleTag.firstMatch(line) case final match?) {
    // 向后兼容旧 `<toggle ...>...</toggle>` 写法。
    type = kDiaryBlockToggleList;
    final attributes = _attributes(match.group(1)!);
    if (attributes.containsKey('collapsed')) {
      data[kDiaryToggleCollapsedKey] = true;
    } else if (attributes.containsKey('open')) {
      data[kDiaryToggleCollapsedKey] = false;
    }
    text = match.group(2)!.trimLeft();
  }

  data[kDiaryBlockDeltaKey] = parseDiarySourceInlineDelta(text);
  _applyBlockOptions(type, data, options);
  return <String, Object?>{
    kDiaryBlockTypeKey: type,
    kDiaryBlockChildrenKey: <Map<String, Object?>>[],
    kDiaryBlockDataKey: data,
  };
}

({String line, Map<String, String> options}) _extractBlockSuffix(
  String content,
) {
  final options = <String, String>{};
  final suffix = aiTemplateSuffixPattern.firstMatch(content);
  if (suffix == null) return (line: content, options: options);
  for (final part in suffix.group(1)!.split(RegExp(r'[ \t]+'))) {
    final equals = part.indexOf('=');
    options[part.substring(0, equals)] = part.substring(equals + 1);
  }
  return (
    line: _trimRightUnescaped(content.substring(0, suffix.start)),
    options: options,
  );
}

void _applyBlockOptions(
  String type,
  Map<String, Object?> data,
  Map<String, String> options,
) {
  final align = options['align'];
  if (align == kDiaryAlignCenter ||
      align == kDiaryAlignRight ||
      align == kDiaryAlignJustify) {
    data[kDiaryBlockAlignKey] = align;
  }
  if (type == kDiaryBlockParagraph) {
    switch (options['indent']) {
      case 'on':
        data[kDiaryParagraphIndentKey] = true;
      case 'off':
        data[kDiaryParagraphIndentKey] = false;
    }
  }
  if (options['list'] case final style?) data[kDiaryListStyleKey] = style;
}

Map<String, String> _attributes(String raw) => <String, String>{
  for (final match in _attribute.allMatches(raw))
    match.group(1)!.toLowerCase():
        match.group(2) ?? match.group(3) ?? match.group(4) ?? '',
};

// ---- 多行 GitHub / Obsidian Alert ----

({List<AiMarkdownBlockEntry> entries, int next})? _tryParseMultiLineAlert(
  List<String> lines,
  int start,
  int rangeEnd, {
  required int rawDepth,
  required int depth,
  required String content,
  required Set<String> existingEmptyCalloutLines,
}) {
  final (:line, :options) = _extractBlockSuffix(content);
  final match = _alertLine.firstMatch(line);
  if (match == null) return null;
  final firstRest = (match.group(3) ?? '').trim();
  if (firstRest.isNotEmpty) return null;
  if (existingEmptyCalloutLines.contains(lines[start])) return null;

  // 收集紧跟在后面的同缩进普通 `> ...` 续行；遇新的 `> [!TYPE]` 或独立的
  // 导出风格图标提示块（如 `> 💡 ...`）立即停止。
  final continuations = <({int lineIndex, String text})>[];
  var next = start + 1;
  while (next < rangeEnd) {
    final nextIndent = _indentOf(lines[next]);
    if (nextIndent.spaces ~/ 2 != rawDepth) break;
    if (_alertLine.hasMatch(nextIndent.content)) break;
    final quoteMatch = _quote.firstMatch(nextIndent.content);
    if (quoteMatch == null) break;
    final quoted = quoteMatch.group(1)!;
    if (splitDiarySourceLeadingIcon(quoted) != null) break;
    continuations.add((lineIndex: next, text: quoted));
    next++;
  }
  if (continuations.isEmpty) return null;

  final tone = diarySourceToneForAlertType(match.group(1)!).tone;
  final nonEmpty = continuations
      .where((item) => item.text.trim().isNotEmpty)
      .toList(growable: false);
  if (nonEmpty.isEmpty) {
    final data = <String, Object?>{
      if (tone != null) kDiaryCalloutToneKey: tone,
      kDiaryBlockDeltaKey: <Map<String, Object?>>[],
    };
    _applyBlockOptions(kDiaryBlockCallout, data, options);
    return (
      entries: <AiMarkdownBlockEntry>[
        (
          depth: depth,
          node: <String, Object?>{
            kDiaryBlockTypeKey: kDiaryBlockCallout,
            kDiaryBlockChildrenKey: <Map<String, Object?>>[],
            kDiaryBlockDataKey: data,
          },
          start: start,
          end: next,
        ),
      ],
      next: next,
    );
  }

  final out = <AiMarkdownBlockEntry>[];
  for (var idx = 0; idx < nonEmpty.length; idx++) {
    final item = nonEmpty[idx];
    final (line: bodyLine, options: lineOptions) = _extractBlockSuffix(
      item.text,
    );
    final data = <String, Object?>{
      if (tone != null) kDiaryCalloutToneKey: tone,
      kDiaryBlockDeltaKey: parseDiarySourceInlineDelta(bodyLine),
    };
    _applyBlockOptions(
      kDiaryBlockCallout,
      data,
      lineOptions.isNotEmpty ? lineOptions : options,
    );
    out.add((
      depth: depth,
      node: <String, Object?>{
        kDiaryBlockTypeKey: kDiaryBlockCallout,
        kDiaryBlockChildrenKey: <Map<String, Object?>>[],
        kDiaryBlockDataKey: data,
      },
      start: idx == 0 ? start : item.lineIndex,
      end: idx == nonEmpty.length - 1 ? next : item.lineIndex + 1,
    ));
  }
  return (entries: out, next: next);
}

// ---- HTML <details> 折叠块 ----

({List<AiMarkdownBlockEntry> entries, int next})? _tryParseDetails(
  List<String> lines,
  int start,
  int rangeEnd, {
  required int depth,
  required RegExpMatch match,
  required Set<String> knownMarks,
  required Set<String> existingCodeBlocks,
  required Set<String> existingEmptyCalloutLines,
  required AiMarkdownLineReader lineReader,
}) {
  final attrs = _attributes(match.group(1)!);
  final collapsed = !attrs.containsKey('open');
  final tail = match.group(2)!;

  // 情况 1：单行 `<details ...><summary>标题</summary>正文</details>`
  final inlineClose = _detailsClose.firstMatch(tail);
  if (inlineClose != null) {
    final inner = tail.substring(0, inlineClose.start);
    final summary = _summaryTag.firstMatch(inner);
    final title = summary?.group(1)?.trim() ?? '';
    final body = summary == null
        ? inner.trim()
        : (inner.substring(0, summary.start) + inner.substring(summary.end))
              .trim();
    final toggleNode = _buildToggleNode(title, collapsed: collapsed);
    final out = <AiMarkdownBlockEntry>[
      (depth: depth, node: toggleNode, start: start, end: start + 1),
    ];
    if (body.isNotEmpty) {
      final special = lineReader(body);
      for (final child
          in special ??
              <Map<String, Object?>>[parseDiarySourceLineBlock(body)]) {
        out.add((depth: depth + 1, node: child, start: start, end: start + 1));
      }
    }
    return (entries: out, next: start + 1);
  }

  // 情况 2：多行 `<details>...</details>`，查找匹配的闭合标签（跳过代码围栏与嵌套）。
  final closeIndex = _findDetailsClose(lines, start + 1, rangeEnd);
  if (closeIndex == null) return null;

  var title = '';
  var bodyStart = start + 1;
  String? inlineAfterSummary;
  final tailSummary = _summaryTag.firstMatch(tail);
  if (tailSummary != null) {
    title = tailSummary.group(1)!.trim();
    final rest = tail.substring(tailSummary.end).trim();
    if (rest.isNotEmpty) inlineAfterSummary = rest;
  } else {
    var probe = start + 1;
    while (probe < closeIndex && lines[probe].trim().isEmpty) {
      probe++;
    }
    if (probe < closeIndex) {
      final probeTrimmed = lines[probe].trim();
      final sum = _summaryTag.firstMatch(probeTrimmed);
      if (sum != null && sum.start == 0) {
        title = sum.group(1)!.trim();
        final rest = probeTrimmed.substring(sum.end).trim();
        if (rest.isNotEmpty) inlineAfterSummary = rest;
        bodyStart = probe + 1;
      }
    }
  }

  // 跳过紧贴 <summary> 后与 </details> 前的单个空行（GitHub 标准写法常见空行）。
  var bodyEnd = closeIndex;
  if (bodyStart < bodyEnd && lines[bodyStart].trim().isEmpty) {
    bodyStart++;
  }
  if (bodyEnd > bodyStart && lines[bodyEnd - 1].trim().isEmpty) {
    bodyEnd--;
  }

  // 计算内部非空行的公共最小缩进，兼容“零额外缩进”与“已缩进 2 格”两种写法。
  int? minChildDepth;
  for (var j = bodyStart; j < bodyEnd; j++) {
    if (lines[j].trim().isEmpty) continue;
    final d = _indentOf(lines[j]).spaces ~/ 2;
    minChildDepth = minChildDepth == null ? d : math.min(minChildDepth, d);
  }

  final out = <AiMarkdownBlockEntry>[
    (
      depth: depth,
      node: _buildToggleNode(title, collapsed: collapsed),
      start: start,
      end: bodyStart > start ? bodyStart : start + 1,
    ),
  ];
  if (inlineAfterSummary != null) {
    final special = lineReader(inlineAfterSummary);
    for (final child
        in special ??
            <Map<String, Object?>>[
              parseDiarySourceLineBlock(inlineAfterSummary),
            ]) {
      out.add((depth: depth + 1, node: child, start: start, end: start + 1));
    }
  }
  if (bodyStart < bodyEnd) {
    out.addAll(
      _scanLines(
        lines,
        rangeStart: bodyStart,
        rangeEnd: bodyEnd,
        baseDepthOffset: depth + 1,
        minIndentStrip: minChildDepth ?? 0,
        knownMarks: knownMarks,
        existingCodeBlocks: existingCodeBlocks,
        existingEmptyCalloutLines: existingEmptyCalloutLines,
        lineReader: lineReader,
      ),
    );
  }
  return (entries: out, next: closeIndex + 1);
}

Map<String, Object?> _buildToggleNode(String title, {required bool collapsed}) {
  return <String, Object?>{
    kDiaryBlockTypeKey: kDiaryBlockToggleList,
    kDiaryBlockChildrenKey: <Map<String, Object?>>[],
    kDiaryBlockDataKey: <String, Object?>{
      if (collapsed) kDiaryToggleCollapsedKey: true,
      kDiaryBlockDeltaKey: parseDiarySourceInlineDelta(title),
    },
  };
}

int? _findDetailsClose(List<String> lines, int from, int rangeEnd) {
  var nesting = 1;
  String? fenceChar;
  var fenceLen = 0;
  for (var j = from; j < rangeEnd; j++) {
    final trimmed = lines[j].trim();
    if (fenceChar != null) {
      if (trimmed.length >= fenceLen &&
          trimmed.split('').every((ch) => ch == fenceChar)) {
        fenceChar = null;
        fenceLen = 0;
      }
      continue;
    }
    final openFence = _fenceOpen.firstMatch(trimmed);
    if (openFence != null) {
      final marker = openFence.group(1)!;
      fenceChar = marker[0];
      fenceLen = marker.length;
      continue;
    }
    final opens = _detailsOpen.hasMatch(trimmed);
    final closes = _detailsClose.hasMatch(trimmed);
    if (opens && !closes) {
      nesting++;
    } else if (closes && !opens) {
      nesting--;
      if (nesting == 0) return j;
    }
  }
  return null;
}

// ---- 代码块 ----

/// 解析代码块：先向前找匹配的闭合围栏；若该段不是原文档已有代码块（包括
/// 未闭合或刚输入开围栏错配到后方已有代码块的关围栏），遇到原文档已知媒体占位
/// 标记行时立即在它之前截断，保留后续已有媒体块与后方代码块配对。
(Map<String, Object?>, int) _parseCode(
  List<String> lines,
  int start,
  int rangeEnd,
  int indent,
  RegExpMatch fence, {
  required Set<String> knownMarks,
  required Set<String> existingCodeBlocks,
}) {
  final marker = fence.group(1)!;
  final info = fence.group(2)!.trim();
  final close = RegExp(
    '^${RegExp.escape(marker[0])}{${marker.length},}[ \t]*\$',
  );

  int? closeIndex;
  for (var j = start + 1; j < rangeEnd; j++) {
    if (close.hasMatch(lines[j].trim())) {
      closeIndex = j;
      break;
    }
  }

  final isUntouchedExisting =
      closeIndex != null &&
      existingCodeBlocks.contains(
        lines.sublist(start, closeIndex + 1).join('\n'),
      );

  final code = <String>[];
  var i = start + 1;
  if (closeIndex != null && isUntouchedExisting) {
    for (; i < closeIndex; i++) {
      code.add(_stripIndent(lines[i], indent));
    }
    i = closeIndex + 1;
  } else {
    final limit = closeIndex ?? rangeEnd;
    var truncated = false;
    while (i < limit) {
      final line = lines[i];
      if (knownMarks.isNotEmpty && knownMarks.contains(line.trim())) {
        truncated = true;
        break;
      }
      code.add(_stripIndent(line, indent));
      i++;
    }
    if (!truncated && closeIndex != null) {
      i = closeIndex + 1;
    }
  }

  final text = code.join('\n');
  final language = info.isEmpty ? null : normalizeCodeLanguageTag(info) ?? info;
  return (
    <String, Object?>{
      kDiaryBlockTypeKey: kDiaryBlockCode,
      kDiaryBlockDataKey: <String, Object?>{
        kDiaryBlockDeltaKey: <Map<String, Object?>>[
          if (text.isNotEmpty) <String, Object?>{'insert': text},
        ],
        kDiaryBlockLanguageKey: ?language,
      },
    },
    i,
  );
}

String _stripIndent(String line, int indent) {
  var cut = 0;
  while (cut < indent && cut < line.length && line[cut] == ' ') {
    cut++;
  }
  return line.substring(cut);
}

// ---- 表格 ----

final RegExp _separator = RegExp(
  r'^\|?[ \t]*:?-+:?[ \t]*(?:\|[ \t]*:?-+:?[ \t]*)*\|?$',
);

bool _isTableStart(List<String> lines, int index, int rangeEnd) {
  if (index + 1 >= rangeEnd) return false;
  final header = lines[index].trim();
  final separator = lines[index + 1].trim();
  return header.startsWith('|') &&
      separator.contains('|') &&
      _separator.hasMatch(separator);
}

(Map<String, Object?>, int) _parseTable(
  List<String> lines,
  int start,
  int rangeEnd, {
  required bool headerRow,
}) {
  final rows = <List<String>>[_splitTableCells(lines[start])];
  var i = start + 2;
  while (i < rangeEnd &&
      lines[i].trim().startsWith('|') &&
      !_isTableStart(lines, i, rangeEnd)) {
    rows.add(_splitTableCells(lines[i]));
    i++;
  }
  final headerCols = rows.first.length;
  final cellNodes = <Map<String, Object?>>[];
  for (final (row, cells) in rows.indexed) {
    // 保留表体超出表头列数的单元格：当某行多出列时，`col >= headerCols` 会让
    // `normalizeDiaryTable` 将其判定为结构无效并按行优先展开为段落，不丢内容。
    final rowCols = math.max(headerCols, cells.length);
    for (var col = 0; col < rowCols; col++) {
      cellNodes.add(<String, Object?>{
        kDiaryBlockTypeKey: kDiaryBlockTableCell,
        kDiaryBlockChildrenKey: _cellParagraphs(
          col < cells.length ? cells[col] : '',
        ),
        kDiaryBlockDataKey: <String, Object?>{
          kDiaryTableRowPositionKey: row,
          kDiaryTableColPositionKey: col,
        },
      });
    }
  }
  return (
    <String, Object?>{
      kDiaryBlockTypeKey: kDiaryBlockTable,
      kDiaryBlockChildrenKey: cellNodes,
      kDiaryBlockDataKey: <String, Object?>{
        kDiaryTableColsLenKey: headerCols,
        kDiaryTableRowsLenKey: rows.length,
        if (headerRow) kDiaryTableHeaderRowKey: true,
      },
    },
    i,
  );
}

List<String> _splitTableCells(String line) {
  var row = _trimRightUnescaped(line.trim());
  if (row.startsWith('|')) row = row.substring(1);
  if (row.endsWith('|') && !_escapedBefore(row, row.length - 1)) {
    row = row.substring(0, row.length - 1);
  }
  final cells = <String>[];
  final cell = StringBuffer();
  for (var i = 0; i < row.length; i++) {
    final char = row[i];
    if (char == r'\' && i + 1 < row.length) {
      cell
        ..write(char)
        ..write(row[i + 1]);
      i++;
    } else if (char == '|') {
      cells.add(_trimRightUnescaped(cell.toString().trimLeft()));
      cell.clear();
    } else {
      cell.write(char);
    }
  }
  cells.add(_trimRightUnescaped(cell.toString().trimLeft()));
  return cells;
}

final RegExp _br = RegExp(r'<br\s*/?>', caseSensitive: false);

/// 按反引号之外、未转义的 `<br>` 将单元格拆成多段；闭合反引号代码 span 内的
/// `<br>` 保持原样不拆段。
List<Map<String, Object?>> _cellParagraphs(String cell) {
  final parts = <String>[];
  final part = StringBuffer();
  var i = 0;
  while (i < cell.length) {
    final char = cell[i];
    if (char == r'\' && i + 1 < cell.length) {
      part
        ..write(char)
        ..write(cell[i + 1]);
      i += 2;
      continue;
    }
    if (char == '`') {
      final run = _backtickRun(cell, i);
      final close = _findBacktickRun(cell, i + run, run);
      if (close >= 0) {
        part.write(cell.substring(i, close + run));
        i = close + run;
        continue;
      }
      part.write(cell.substring(i, i + run));
      i += run;
      continue;
    }
    final br = char == '<' ? _br.matchAsPrefix(cell, i) : null;
    if (br != null) {
      parts.add(part.toString());
      part.clear();
      i = br.end;
      continue;
    }
    part.write(char);
    i++;
  }
  parts.add(part.toString());
  return <Map<String, Object?>>[
    for (final raw in parts)
      () {
        var text = _trimRightUnescaped(raw.trimLeft());
        String? align;
        final suffix = aiTemplateSuffixPattern.firstMatch(text);
        if (suffix != null) {
          final value = RegExp(r'align=([A-Za-z-]+)').firstMatch(suffix[1]!);
          align = value?.group(1);
          text = _trimRightUnescaped(text.substring(0, suffix.start));
        }
        return <String, Object?>{
          kDiaryBlockTypeKey: kDiaryBlockParagraph,
          kDiaryBlockDataKey: <String, Object?>{
            kDiaryBlockDeltaKey: parseDiarySourceInlineDelta(text, cell: true),
            kDiaryBlockAlignKey: ?align,
          },
        };
      }(),
  ];
}

int _backtickRun(String text, int start) {
  var end = start;
  while (end < text.length && text[end] == '`') {
    end++;
  }
  return end - start;
}

int _findBacktickRun(String text, int from, int length) {
  var i = from;
  while (i < text.length) {
    if (text[i] != '`') {
      i++;
      continue;
    }
    final run = _backtickRun(text, i);
    if (run == length) return i;
    i += run;
  }
  return -1;
}
