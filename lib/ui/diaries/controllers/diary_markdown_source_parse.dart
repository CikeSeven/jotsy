// Markdown 源码编辑器的块级行扫描器（配合 `diary_markdown_source.dart` 使用）。
//
// 输入：已规范化为 LF 的源码行列表、已知媒体占位标记集合与单行特殊读法；
// 输出：带原始行范围 `[start, end)` 的 [AiMarkdownBlockEntry] 列表。纯函数，无 IO。
//
// 为什么在源码模式单独做块级扫描、而不直接整段交给 `aiMarkdownBlockEntries`：
// 1. 未闭合代码围栏：在已有媒体/嵌入标记前刚敲下开围栏尚未闭合时，遇到已知
//    媒体标记行立即提前结束该未闭合代码块，防止自动保存或切回富文本把原有媒体
//    块吞成代码块里的纯文字；
// 2. 表体超出表头列数：保留每行实际写出的全部超出单元格（`col >= headerCols`），
//    交给 `normalizeDiaryTable` 按无效表格展开为段落，避免静默截丢用户文字；
// 3. 表格单元格内的普通 `![...]` 图片语法：在行内解析前做反引号外转义，防止
//    模板行内解析器把表格格子里手写的 `![alt](file.jpg)` 整个吞掉。

import 'dart:math' as math;

import '../../../core/database/code_block_codec.dart';
import '../../../core/database/diary_blocks/diary_blocks_schema.dart';
import '../../ai/tools/ai_template_markdown.dart';
import '../../ai/tools/ai_template_markdown_inline_parse.dart';
import '../../ai/tools/ai_template_markdown_parse.dart';

/// 行内代码，或未转义的 `![`：用于把普通段落与表格单元格里手写的 `![alt](...)`
/// 转为 `!\` 原样留作文字，避免 `aiTemplateInlineDelta` 吞掉它。
final RegExp _codeSpanOrBangBracket = RegExp(r'(`+)[^\n]*?\1|!\[');

/// 转义反引号之外未转义的 `![`，保持行内代码原样不动。
String escapeDiarySourceInlineImages(String content) {
  if (!content.contains('![')) return content;
  return content.replaceAllMapped(_codeSpanOrBangBracket, (match) {
    if (match.group(1) != null) return match.group(0)!;
    return _escapedBefore(content, match.start) ? '![' : r'!\[';
  });
}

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
}) {
  final entries = <AiMarkdownBlockEntry>[];
  var i = 0;
  while (i < lines.length) {
    final start = i;
    final (:spaces, :content) = _indentOf(lines[i]);
    final depth = spaces ~/ 2;
    final fence = _fenceOpen.firstMatch(content);
    if (fence != null) {
      final (node, next) = _parseCode(
        lines,
        i,
        spaces,
        fence,
        knownMarks: knownMarks,
        existingCodeBlocks: existingCodeBlocks,
      );
      entries.add((depth: depth, node: node, start: start, end: next));
      i = next;
      continue;
    }
    final noHeader = content.trim() == aiTemplateNoHeaderMarker;
    final tableAt = noHeader ? i + 1 : i;
    if (_isTableStart(lines, tableAt)) {
      final (node, next) = _parseTable(lines, tableAt, headerRow: !noHeader);
      entries.add((depth: depth, node: node, start: start, end: next));
      i = next;
      continue;
    }
    i++;
    if (_comment.hasMatch(content) || _closingTag.hasMatch(content)) continue;
    final special = lineReader(content);
    for (final node
        in special ?? <Map<String, Object?>>[aiMarkdownLineBlock(content)]) {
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
final RegExp _closingTag = RegExp(r'^</(?:callout|toggle)>$');
final RegExp _fenceOpen = RegExp(r'^(`{3,}|~{3,})[ \t]*([^`\s]*)[ \t]*$');

/// 解析代码块：先向前找匹配的闭合围栏；若该段不是原文档已有代码块（包括
/// 未闭合或刚输入开围栏错配到后方已有代码块的关围栏），遇到原文档已知媒体占位
/// 标记行时立即在它之前截断，保留后续已有媒体块与后方代码块配对。
(Map<String, Object?>, int) _parseCode(
  List<String> lines,
  int start,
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
  for (var j = start + 1; j < lines.length; j++) {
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
    final limit = closeIndex ?? lines.length;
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

bool _isTableStart(List<String> lines, int index) {
  if (index + 1 >= lines.length) return false;
  final header = lines[index].trim();
  final separator = lines[index + 1].trim();
  return header.startsWith('|') &&
      separator.contains('|') &&
      _separator.hasMatch(separator);
}

(Map<String, Object?>, int) _parseTable(
  List<String> lines,
  int start, {
  required bool headerRow,
}) {
  final rows = <List<String>>[_splitTableCells(lines[start])];
  var i = start + 2;
  while (i < lines.length &&
      lines[i].trim().startsWith('|') &&
      !_isTableStart(lines, i)) {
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
            kDiaryBlockDeltaKey: aiTemplateInlineDelta(
              escapeDiarySourceInlineImages(text),
            ),
            kDiaryBlockAlignKey: ?align,
          },
        };
      }(),
  ];
}
