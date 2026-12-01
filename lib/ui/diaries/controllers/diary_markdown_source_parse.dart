// Markdown 源码编辑器的块级行扫描器（配合 `diary_markdown_source.dart` 使用）。
//
// 输入：已规范化为 LF 的源码行列表、已知媒体占位标记集合、已有代码块集合
// 与单行特殊读法；
// 输出：带原始行范围 `[start, end)` 的 [AiMarkdownBlockEntry] 列表。纯函数，无 IO。
//
// 核心能力与保护：
// 1. 围栏代码块经线性函数 `parseDiarySourceFenceOpen` 判定（无正则回溯），
//    未闭合代码围栏遇已知媒体标记提前截断，避免吞掉原文档媒体；
// 2. 表体超出表头列数保留全部单元格，交 `normalizeDiaryTable` 展开不丢内容；
// 3. 表格格内 `<br>` 拆分感知反引号代码 span，反引号内 `\|` 还原为 `|`，单元格
//    仅提取 `{align=...}`，保留字面 `{icon=...}` 等文本；
// 4. 提示块支持标准多行 GitHub / Obsidian Alerts（续行开头 Emoji 保留在正文，
//    `<!-- -->` 作为不依赖正文的显式边界切开紧随的普通引用）、旧单行 Alert、
//    独立导出风格 `> 💡 文字` 与旧 `<callout>` 标签，且 `{icon=...}` 仅在提示块
//    上提取；
// 5. 折叠块支持 `▾ 标题`（展开）/ `▸ 标题`（收起）、HTML `<details>`/`<summary>`
//    （剥离外层标签后把全部内部行作为连续行流统一递归解析，兼容开标签同行正文、
//    闭合标签同行正文、跨行嵌套与单行嵌套）及旧 `<toggle>` 标签。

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
List<AiMarkdownBlockEntry> parseDiarySourceBlockEntries(
  List<String> lines, {
  required Set<String> knownMarks,
  required Set<String> existingCodeBlocks,
  required AiMarkdownLineReader lineReader,
}) => _scanLines(
  lines,
  rangeStart: 0,
  rangeEnd: lines.length,
  baseDepthOffset: 0,
  minIndentStrip: 0,
  knownMarks: knownMarks,
  existingCodeBlocks: existingCodeBlocks,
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

    // 1. 围栏代码块（线性判定，无正则回溯）
    final fence = parseDiarySourceFenceOpen(content);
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

    // 2. HTML <details> 折叠块（统一连续内部行流递归解析）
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

    // 4. 多行 GitHub / Obsidian Alert（`> [!NOTE]\n> 正文`，可选末尾 `<!-- -->` 边界）
    final multiAlert = _tryParseMultiLineAlert(
      lines,
      i,
      rangeEnd,
      rawDepth: rawDepth,
      depth: depth,
      content: content,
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
final RegExp _calloutBoundaryComment = RegExp(r'^<!--[ \t]*-->$');
final RegExp _closingTag = RegExp(
  r'^</(?:callout|toggle|details|summary)>$',
  caseSensitive: false,
);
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
final RegExp _detailsTagToken = RegExp(
  r'<(/?)details\b[^>]*>',
  caseSensitive: false,
);
final RegExp _detailsOpenAnywhere = RegExp(
  r'<details\b[^>]*>',
  caseSensitive: false,
);
final RegExp _summaryTag = RegExp(
  r'<summary\b[^>]*>(.*?)</summary\s*>',
  caseSensitive: false,
);
final RegExp _attribute = RegExp(
  r'''([a-zA-Z-]+)(?:\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'>]+)))?''',
);

/// 单行内容（已去缩进与未转义尾随空白）解析为块节点（不含子块）。
///
/// `{icon=...}` 后缀仅在提示块分支中提取；普通段落、列表、引用等仅提取标准块属性
/// （`align` / `indent` / `list`），保证普通正文里的字面 `{icon=x}` 原样保留。
Map<String, Object?> parseDiarySourceLineBlock(String content) {
  if (_divider.hasMatch(content)) {
    return <String, Object?>{kDiaryBlockTypeKey: kDiaryBlockDivider};
  }

  // 1. 优先判定提示块路径（仅在这些路径启用 `{icon=...}` 后缀）。
  if (_alertLine.hasMatch(content)) {
    final (:line, :options) = _extractSuffix(
      content,
      diarySourceCalloutSuffixPattern,
    );
    final match = _alertLine.firstMatch(line)!;
    final data = <String, Object?>{};
    final tone = diarySourceToneForAlertType(match.group(1)!).tone;
    if (tone != null) data[kDiaryCalloutToneKey] = tone;
    final rest = (match.group(3) ?? '').trimLeft();
    final iconSplit = splitDiarySourceLeadingIcon(rest);
    final String text;
    if (iconSplit != null) {
      data[kDiaryCalloutIconKey] = iconSplit.icon;
      text = iconSplit.rest;
    } else {
      text = rest;
    }
    data[kDiaryBlockDeltaKey] = parseDiarySourceInlineDelta(text);
    _applyBlockOptions(kDiaryBlockCallout, data, options);
    return <String, Object?>{
      kDiaryBlockTypeKey: kDiaryBlockCallout,
      kDiaryBlockChildrenKey: <Map<String, Object?>>[],
      kDiaryBlockDataKey: data,
    };
  }
  if (_calloutTag.hasMatch(content)) {
    final (:line, :options) = _extractSuffix(
      content,
      diarySourceCalloutSuffixPattern,
    );
    final match = _calloutTag.firstMatch(line)!;
    final data = <String, Object?>{};
    final attributes = _attributes(match.group(1)!);
    if (attributes['icon'] case final icon? when icon.isNotEmpty) {
      data[kDiaryCalloutIconKey] = icon;
    }
    if (attributes['tone'] case final tone? when tone.isNotEmpty) {
      data[kDiaryCalloutToneKey] = tone.toLowerCase();
    }
    data[kDiaryBlockDeltaKey] = parseDiarySourceInlineDelta(
      match.group(2)!.trimLeft(),
    );
    _applyBlockOptions(kDiaryBlockCallout, data, options);
    return <String, Object?>{
      kDiaryBlockTypeKey: kDiaryBlockCallout,
      kDiaryBlockChildrenKey: <Map<String, Object?>>[],
      kDiaryBlockDataKey: data,
    };
  }
  if (_quote.firstMatch(content) case final quoteMatch?) {
    final rawQuoted = quoteMatch.group(1)!;
    if (splitDiarySourceLeadingIcon(rawQuoted) != null) {
      // 兼容 Markdown 导出风格：`> 💡 文字` 读回为提示块（普通引用含 emoji 时
      // 写出端已用 `\` 转义首字形，不会落入这里）。
      final (:line, :options) = _extractSuffix(
        rawQuoted,
        diarySourceCalloutSuffixPattern,
      );
      final iconSplit = splitDiarySourceLeadingIcon(line)!;
      final data = <String, Object?>{
        kDiaryCalloutIconKey: iconSplit.icon,
        kDiaryBlockDeltaKey: parseDiarySourceInlineDelta(iconSplit.rest),
      };
      _applyBlockOptions(kDiaryBlockCallout, data, options);
      return <String, Object?>{
        kDiaryBlockTypeKey: kDiaryBlockCallout,
        kDiaryBlockChildrenKey: <Map<String, Object?>>[],
        kDiaryBlockDataKey: data,
      };
    }
  }

  // 2. 非提示块：仅剥离通用块属性 `{align=... indent=... list=...}`。
  final (:line, :options) = _extractSuffix(content, aiTemplateSuffixPattern);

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
  } else if (_quote.firstMatch(line) case final match?) {
    type = kDiaryBlockQuote;
    text = match.group(1)!;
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

({String line, Map<String, String> options}) _extractSuffix(
  String content,
  RegExp pattern,
) {
  final options = <String, String>{};
  final suffix = pattern.firstMatch(content);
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
  if (type == kDiaryBlockCallout) {
    if (options['icon'] case final icon? when icon.isNotEmpty) {
      data[kDiaryCalloutIconKey] = icon;
    }
  }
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
}) {
  final (:line, :options) = _extractSuffix(
    content,
    diarySourceCalloutSuffixPattern,
  );
  final match = _alertLine.firstMatch(line);
  if (match == null) return null;
  final firstRest = (match.group(3) ?? '').trim();
  if (firstRest.isNotEmpty) return null;

  // 收集紧跟在后面的同缩进普通 `> ...` 续行：
  // - 遇新的 `> [!TYPE]` 或任何非引用行（含 `<!-- -->` 边界注释）停止；
  // - 已进入显式 Alert 后，续行即使以 Emoji 开头（如 `> 💡 Remember this`）也
  //   完整保留为该 Alert 的正文，不因 Emoji 提前切块。
  final continuations = <({int lineIndex, String text})>[];
  var next = start + 1;
  while (next < rangeEnd) {
    final nextIndent = _indentOf(lines[next]);
    if (nextIndent.spaces ~/ 2 != rawDepth) break;
    if (_alertLine.hasMatch(nextIndent.content)) break;
    final quoteMatch = _quote.firstMatch(nextIndent.content);
    if (quoteMatch == null) break;
    continuations.add((lineIndex: next, text: quoteMatch.group(1)!));
    next++;
  }

  // 若末尾紧跟同缩进 `<!-- -->` 显式分隔注释，吸收它进本块范围（使 LCS 行比对
  // 与写出基线逐字一致，且将随后的普通引用彻底隔离）。
  var consumedBoundary = false;
  if (next < rangeEnd) {
    final afterIndent = _indentOf(lines[next]);
    if (afterIndent.spaces ~/ 2 == rawDepth &&
        _calloutBoundaryComment.hasMatch(afterIndent.content)) {
      next++;
      consumedBoundary = true;
    }
  }
  if (continuations.isEmpty && !consumedBoundary) return null;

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
    final (line: bodyLine, options: lineOptions) = _extractSuffix(
      item.text,
      diarySourceCalloutSuffixPattern,
    );
    final mergedOptions = <String, String>{...options, ...lineOptions};
    final data = <String, Object?>{
      if (tone != null) kDiaryCalloutToneKey: tone,
      kDiaryBlockDeltaKey: parseDiarySourceInlineDelta(bodyLine),
    };
    _applyBlockOptions(kDiaryBlockCallout, data, mergedOptions);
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

/// 扫描 [text] 中的 `<details>` 与 `</details>` 标签平衡（跳过反引号与转义），
/// 当嵌套深度首次降至 0 时返回该闭合标签的起止偏移，否则返回行末剩余深度。
({int nesting, int closeStart, int closeEnd}) _scanDetailsTagBalance(
  String text, {
  required int initialNesting,
}) {
  var nesting = initialNesting;
  var i = 0;
  while (i < text.length) {
    final ch = text[i];
    if (ch == r'\' && i + 1 < text.length) {
      i += 2;
      continue;
    }
    if (ch == '`') {
      final run = _backtickRun(text, i);
      final close = _findBacktickRun(text, i + run, run);
      i = close >= 0 ? close + run : i + run;
      continue;
    }
    if (ch == '<') {
      final match = _detailsTagToken.matchAsPrefix(text, i);
      if (match != null) {
        final isClosing = match.group(1) == '/';
        if (isClosing) {
          nesting--;
          if (nesting == 0) {
            return (nesting: 0, closeStart: match.start, closeEnd: match.end);
          }
        } else {
          nesting++;
        }
        i = match.end;
        continue;
      }
    }
    i++;
  }
  return (nesting: nesting, closeStart: -1, closeEnd: -1);
}

/// 仅提取出现在行首且位于任何内层 `<details>` 之前的外层 `<summary>...</summary>`。
RegExpMatch? _matchLeadingOuterSummary(String trimmed) {
  final summary = _summaryTag.firstMatch(trimmed);
  if (summary == null || summary.start != 0) return null;
  final nestedDetails = _detailsOpenAnywhere.firstMatch(trimmed);
  if (nestedDetails != null && nestedDetails.start < summary.start) return null;
  return summary;
}

({List<AiMarkdownBlockEntry> entries, int next})? _tryParseDetails(
  List<String> lines,
  int start,
  int rangeEnd, {
  required int depth,
  required RegExpMatch match,
  required Set<String> knownMarks,
  required Set<String> existingCodeBlocks,
  required AiMarkdownLineReader lineReader,
}) {
  final attrs = _attributes(match.group(1)!);
  final collapsed = !attrs.containsKey('open');
  final tail = match.group(2)!;

  // 先确定外层闭合 `</details>` 的位置，并把外层开/闭标签之间的所有行组装成连续行流：
  // 这样无论首行紧跟开标签无 `<summary>`、还是外层 `</summary>` 后同行紧接跨行
  // 嵌套的内层 `<details>`、还是闭合标签前同行有正文，都在同一次递归块扫描里正确处理。
  final tailBalance = _scanDetailsTagBalance(tail, initialNesting: 1);
  final rawInner = <({String text, int origLine})>[];
  final int closeLineIndex;
  final String afterClose;
  final bool closeTagOnOwnLine;

  if (tailBalance.closeStart >= 0) {
    closeLineIndex = start;
    closeTagOnOwnLine = false;
    final inner = tail.substring(0, tailBalance.closeStart);
    afterClose = tail.substring(tailBalance.closeEnd).trim();
    if (inner.trim().isNotEmpty) {
      rawInner.add((text: inner, origLine: start));
    }
  } else {
    final close = _findDetailsClose(
      lines,
      start + 1,
      rangeEnd,
      initialNesting: tailBalance.nesting,
    );
    if (close == null) return null;
    closeLineIndex = close.lineIndex;
    final closeLine = lines[closeLineIndex];
    final beforeClose = closeLine.substring(0, close.closeStart);
    closeTagOnOwnLine = beforeClose.trim().isEmpty;
    afterClose = closeLine.substring(close.closeEnd).trim();
    if (tail.trim().isNotEmpty) {
      rawInner.add((text: tail, origLine: start));
    }
    for (var j = start + 1; j < closeLineIndex; j++) {
      rawInner.add((text: lines[j], origLine: j));
    }
    if (!closeTagOnOwnLine) {
      rawInner.add((text: beforeClose, origLine: closeLineIndex));
    }
  }

  // 从连续内部行流头部提取外层 `<summary>...</summary>`（若存在）。
  var title = '';
  var headerEndLine = start + 1;
  final firstNonEmpty = rawInner.indexWhere(
    (row) => row.text.trim().isNotEmpty,
  );
  if (firstNonEmpty >= 0) {
    final first = rawInner[firstNonEmpty];
    final trimmed = first.text.trimLeft();
    final leadingSpaces = first.text.length - trimmed.length;
    final summary = _matchLeadingOuterSummary(trimmed);
    if (summary != null) {
      title = summary.group(1)!.trim();
      headerEndLine = first.origLine + 1;
      final rest = first.text.substring(leadingSpaces + summary.end);
      // 移除 `<summary>` 之前的前导纯空行。
      if (firstNonEmpty > 0) {
        rawInner.removeRange(0, firstNonEmpty);
      }
      if (rest.trim().isNotEmpty) {
        rawInner[0] = (text: rest, origLine: first.origLine);
      } else {
        rawInner.removeAt(0);
        // 跳过紧贴 `<summary>` 后的单个标准空行（GitHub 常见写法）。
        if (rawInner.isNotEmpty && rawInner.first.text.trim().isEmpty) {
          rawInner.removeAt(0);
        }
      }
    }
  }

  // 闭合标签独占一行时，跳过紧贴 `</details>` 前的单个标准空行。
  if (closeTagOnOwnLine &&
      rawInner.isNotEmpty &&
      rawInner.last.text.trim().isEmpty) {
    rawInner.removeLast();
  }

  final out = <AiMarkdownBlockEntry>[
    (
      depth: depth,
      node: _buildToggleNode(title, collapsed: collapsed),
      start: start,
      end: headerEndLine,
    ),
  ];

  if (rawInner.isNotEmpty) {
    int? minChildDepth;
    for (final row in rawInner) {
      if (row.text.trim().isEmpty) continue;
      final d = _indentOf(row.text).spaces ~/ 2;
      minChildDepth = minChildDepth == null ? d : math.min(minChildDepth, d);
    }
    final innerTexts = <String>[for (final row in rawInner) row.text];
    final innerEntries = _scanLines(
      innerTexts,
      rangeStart: 0,
      rangeEnd: innerTexts.length,
      baseDepthOffset: depth + 1,
      minIndentStrip: minChildDepth ?? 0,
      knownMarks: knownMarks,
      existingCodeBlocks: existingCodeBlocks,
      lineReader: lineReader,
    );
    for (final entry in innerEntries) {
      final mappedStart = rawInner[entry.start].origLine;
      final mappedEnd = rawInner[entry.end - 1].origLine + 1;
      out.add((
        depth: entry.depth,
        node: entry.node,
        start: mappedStart,
        end: mappedEnd,
      ));
    }
  }

  if (afterClose.isNotEmpty) {
    final trailingEntries = _scanLines(
      <String>[afterClose],
      rangeStart: 0,
      rangeEnd: 1,
      baseDepthOffset: depth,
      minIndentStrip: 0,
      knownMarks: knownMarks,
      existingCodeBlocks: existingCodeBlocks,
      lineReader: lineReader,
    );
    for (final entry in trailingEntries) {
      out.add((
        depth: entry.depth,
        node: entry.node,
        start: closeLineIndex,
        end: closeLineIndex + 1,
      ));
    }
  }

  return (entries: out, next: closeLineIndex + 1);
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

({int lineIndex, int closeStart, int closeEnd})? _findDetailsClose(
  List<String> lines,
  int from,
  int rangeEnd, {
  required int initialNesting,
}) {
  var nesting = initialNesting;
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
    final openFence = parseDiarySourceFenceOpen(trimmed);
    if (openFence != null) {
      fenceChar = openFence.marker[0];
      fenceLen = openFence.marker.length;
      continue;
    }
    final balance = _scanDetailsTagBalance(lines[j], initialNesting: nesting);
    if (balance.closeStart >= 0) {
      return (
        lineIndex: j,
        closeStart: balance.closeStart,
        closeEnd: balance.closeEnd,
      );
    }
    nesting = balance.nesting;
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
  ({int indent, String marker, String info}) fence, {
  required Set<String> knownMarks,
  required Set<String> existingCodeBlocks,
}) {
  final marker = fence.marker;
  final info = fence.info;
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
final RegExp _cellAlignSuffix = RegExp(
  r'(?:^|[ \t])\{align=([A-Za-z-]+)\}[ \t]*$',
);

/// 按反引号之外、未转义的 `<br>` 将单元格拆成多段；闭合反引号代码 span 内的
/// `<br>` 保持原样不拆段。单元格仅支持 `{align=...}`，保留 `{icon=...}` 等字面量。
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
        final suffix = _cellAlignSuffix.firstMatch(text);
        if (suffix != null) {
          align = suffix.group(1);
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
