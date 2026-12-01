// 日记正文编辑器的“Markdown 源码”双向转换器：块文档 ↔ 标准兼容 Markdown 源码。
//
// 输入：编辑器的块文档 Map（`Document.toJson()`）、当前界面语言（用于媒体标签，
// 如 `![图片 1](media/photo_1.jpg)`、`[录音 1: 名称](media/clip.m4a)`），以及用户在
// 源码模式里编辑后的文本；
// 输出：[DiaryMarkdownSourceSession] 与 [DiaryMarkdownSourceResult]（新的块文档
// 与是否发生实质变化）。纯函数，无 IO、无 Flutter UI 依赖。
//
// 关键保障：
// 1. 每个媒体/嵌入块（含引用同一文件的不同图片块）拥有全局唯一编号的标准
//    Markdown 图片/链接标记，重排、移动或删除时严格按原块一对一精确复用；
//    同时向后兼容读取旧的 `[图片 n]` / `[录音 n: 名称]` 占位行；
// 2. 写出基线与行比对统一规范化为 LF（同时原块 node 保留其原始 CRLF 文本），
//    使含 CRLF 的代码块在未编辑时零写回、未修改时连 CRLF 一并保留；
// 3. 写出与解析见 `diary_markdown_source_format.dart`、`diary_markdown_source_parse.dart`
//    与 `diary_markdown_source_inline_parse.dart`：提示块优先采用 GitHub / Obsidian
//    Alerts，折叠块采用 `▾`/`▸`（并兼容 `<details>` 与旧 `<toggle>`），行内代码
//    消除 `<code>` 标签，兼容 `==高亮==`、`__粗体__`、`_斜体_`；
// 4. 未闭合代码围栏在已知媒体标记前提前截断、表体超出列保留并交 `normalizeDiaryTable`
//    展开、普通与表格单元格内 `![...]` 原样留作文字；
// 5. 新输入的独占一行远程图片 `![alt](https://…)` 遵循编辑器“默认小图”设置。

import 'dart:collection';
import 'dart:math' as math;

import 'package:flutter/widgets.dart' show StringCharacters;

import '../../../core/database/diary_blocks/diary_blocks_codec.dart';
import '../../../core/database/diary_blocks/diary_blocks_schema.dart';
import '../../../core/database/diary_blocks/diary_blocks_table.dart';
import '../../../core/database/diary_blocks/diary_blocks_walk.dart';
import '../../../core/database/diary_blocks/diary_link_target.dart';
import '../../../core/database/diary_blocks/diary_list_style.dart';
import '../../../l10n/app_localizations.dart';
import '../../../utils/sequence_lcs.dart';
import '../../ai/tools/ai_diary_markdown.dart';
import '../../ai/tools/ai_template_markdown_parse.dart';
import 'diary_markdown_source_format.dart';
import 'diary_markdown_source_parse.dart';

/// 源码中一段连续字符区间（UTF-16 偏移，左闭右闭/起止点）。
typedef DiarySourceCharRange = ({int startOffset, int endOffset});

/// 源码字符偏移映射到的块文档位置：用于富文本与源码模式切换时保持滚动与光标对齐。
typedef DiarySourceOffsetLocation = ({
  int blockIndex,
  List<int> path,
  int inlineOffset,
  int blockStartOffset,
  int blockEndOffset,
  double blockFraction,
});

/// 源码回写结果：新的块文档与相对进入源码前是否发生了实质改动。
class DiaryMarkdownSourceResult {
  const DiaryMarkdownSourceResult({
    required this.document,
    required this.changed,
  });

  final Map<String, Object?> document;
  final bool changed;
}

class _SourceRow {
  const _SourceRow({
    required this.node,
    required this.depth,
    required this.topBlockIndex,
    required this.path,
    required this.text,
    this.mark,
    this.legacyMark,
  });

  final Map<String, Object?> node;
  final int depth;
  final int topBlockIndex;
  final List<int> path;

  /// 已统一规范化为 LF 的写出文字（含缩进）。
  final String text;

  /// 媒体/嵌入块的唯一标准 Markdown 标记（不含缩进）；普通文字/表格/分隔线块为 null。
  final String? mark;

  /// 向后兼容的旧方括号占位标记（如 `[图片 1]`）；仅用于解析回写与围栏截断保护。
  final String? legacyMark;
}

/// 一次 Markdown 源码编辑会话的基线：记录进入源码前的原始块文档、逐行写出结果
/// 与媒体标记集合，使编辑后的源码可按行比对并无损保留未改动的块。
class DiaryMarkdownSourceSession {
  DiaryMarkdownSourceSession._(
    this._rows,
    this._rowRanges,
    this._topBlockRanges,
    this._existingCodeBlocks,
    this._adjacentCalloutQuotePairs,
    this._allKnownMarks, {
    required this.initialDocument,
    required this.initialText,
    required this.marks,
  });

  factory DiaryMarkdownSourceSession.fromDocument(
    Map<String, Object?> document,
    AppLocalizations l10n,
  ) {
    final rows = _encodeSourceRows(document, l10n);
    final marks = <String>{
      for (final row in rows)
        if (row.mark case final mark?) mark,
    };
    final allKnownMarks = <String>{
      ...marks,
      for (final row in rows)
        if (row.legacyMark case final legacy?) legacy,
    };
    final existingCodeBlocks = <String>{
      for (final row in rows)
        if (row.node[kDiaryBlockTypeKey] == kDiaryBlockCode) row.text,
    };
    // 仅绑定原文档里原本同缩进紧邻的“提示块 + 普通引用”边界，避免在文档别处
    // 新粘贴同类型 Alert 时被误禁续行。
    final adjacentCalloutQuotePairs = <(String, String), int>{};
    for (var i = 0; i + 1 < rows.length; i++) {
      if (rows[i].node[kDiaryBlockTypeKey] == kDiaryBlockCallout &&
          rows[i + 1].node[kDiaryBlockTypeKey] == kDiaryBlockQuote &&
          rows[i].depth == rows[i + 1].depth) {
        final key = (rows[i].text, rows[i + 1].text);
        adjacentCalloutQuotePairs[key] =
            (adjacentCalloutQuotePairs[key] ?? 0) + 1;
      }
    }
    final rowRanges = <DiarySourceCharRange>[];
    final topBlockRanges = <int, DiarySourceCharRange>{};
    var cursor = 0;
    for (var i = 0; i < rows.length; i++) {
      if (i > 0) cursor += 1; // '\n'
      final start = cursor;
      final end = start + rows[i].text.length;
      rowRanges.add((startOffset: start, endOffset: end));
      final topIndex = rows[i].topBlockIndex;
      final prev = topBlockRanges[topIndex];
      topBlockRanges[topIndex] = (
        startOffset: prev?.startOffset ?? start,
        endOffset: end,
      );
      cursor = end;
    }
    final topCount = topBlockRanges.isEmpty
        ? 0
        : topBlockRanges.keys.reduce(math.max) + 1;
    final orderedTopRanges = <DiarySourceCharRange>[
      for (var i = 0; i < topCount; i++)
        topBlockRanges[i] ?? (startOffset: 0, endOffset: 0),
    ];
    final initialText = rows.map((row) => row.text).join('\n');
    return DiaryMarkdownSourceSession._(
      rows,
      List<DiarySourceCharRange>.unmodifiable(rowRanges),
      List<DiarySourceCharRange>.unmodifiable(orderedTopRanges),
      Set<String>.unmodifiable(existingCodeBlocks),
      Map<(String, String), int>.unmodifiable(adjacentCalloutQuotePairs),
      Set<String>.unmodifiable(allKnownMarks),
      initialDocument: document,
      initialText: initialText,
      marks: Set<String>.unmodifiable(marks),
    );
  }

  /// 进入源码模式时的原始块文档快照。
  final Map<String, Object?> initialDocument;
  final List<_SourceRow> _rows;
  final List<DiarySourceCharRange> _rowRanges;
  final List<DiarySourceCharRange> _topBlockRanges;
  final Set<String> _existingCodeBlocks;
  final Map<(String, String), int> _adjacentCalloutQuotePairs;
  final Set<String> _allKnownMarks;

  /// 原文档里出现过的媒体/嵌入规范标记（供语法高亮与测试断言）。
  final Set<String> marks;

  /// 进入源码模式时的初始源码文字（已规范化为 LF）。
  final String initialText;

  /// 第 [blockIndex] 个顶层块（含其缩进子块）在 [initialText] 中的字符区间。
  DiarySourceCharRange? topBlockRange(int blockIndex) {
    if (_topBlockRanges.isEmpty) return null;
    final clamped = blockIndex.clamp(0, _topBlockRanges.length - 1);
    return _topBlockRanges[clamped];
  }

  /// 将富文本中的节点 [path] 与块内纯文本偏移 [inlineOffset] 映射到 [initialText]
  /// 中的近似字符偏移，供切换进入源码模式时同步光标与视口锚点。
  int? sourceOffsetForPosition(List<int> path, int inlineOffset) {
    if (_rows.isEmpty || path.isEmpty) return null;
    var rowIndex = -1;
    for (var i = 0; i < _rows.length; i++) {
      if (_samePath(_rows[i].path, path)) {
        rowIndex = i;
        break;
      }
    }
    if (rowIndex < 0) {
      // 表格单元格等不在独立行上的深层路径，回退到所属顶层块首行。
      final topIndex = path.first;
      for (var i = 0; i < _rows.length; i++) {
        if (_rows[i].topBlockIndex == topIndex) {
          rowIndex = i;
          break;
        }
      }
    }
    if (rowIndex < 0) return null;
    final row = _rows[rowIndex];
    final range = _rowRanges[rowIndex];
    final lead = _markdownRowContentLead(row.node, row.text, row.depth);
    final safeInline = inlineOffset < 0 ? 0 : inlineOffset;
    return (range.startOffset + lead + safeInline).clamp(
      range.startOffset,
      range.endOffset,
    );
  }

  /// 将 [initialText] 中的 UTF-16 字符偏移 [charOffset] 映射回对应的块文档位置。
  DiarySourceOffsetLocation? locateSourceOffset(int charOffset) {
    if (_rows.isEmpty) return null;
    final clamped = charOffset.clamp(0, initialText.length);
    var lo = 0;
    var hi = _rowRanges.length - 1;
    var matched = 0;
    while (lo <= hi) {
      final mid = (lo + hi) >> 1;
      if (_rowRanges[mid].startOffset <= clamped) {
        matched = mid;
        lo = mid + 1;
      } else {
        hi = mid - 1;
      }
    }
    final row = _rows[matched];
    final rowRange = _rowRanges[matched];
    final blockRange = _topBlockRanges[row.topBlockIndex];
    final lead = _markdownRowContentLead(row.node, row.text, row.depth);
    final inlineOffset = math.max(0, clamped - rowRange.startOffset - lead);
    final blockLen = blockRange.endOffset - blockRange.startOffset;
    final fraction = blockLen <= 0
        ? 0.0
        : ((clamped - blockRange.startOffset) / blockLen).clamp(0.0, 1.0);
    return (
      blockIndex: row.topBlockIndex,
      path: row.path,
      inlineOffset: inlineOffset,
      blockStartOffset: blockRange.startOffset,
      blockEndOffset: blockRange.endOffset,
      blockFraction: fraction,
    );
  }

  /// 将用户编辑后的 [markdown] 解析并合并回块文档。
  ///
  /// 文本未变（或块树结构完全等价，如仅改动有序列表的自动编号）时返回
  /// `changed: false` 与原文档，避免触发不必要的保存与撤销记录。
  /// [defaultMediaThumbnail] 决定源码中新写的远程图片块是否默认设为小图。
  DiaryMarkdownSourceResult apply(
    String markdown, {
    bool defaultMediaThumbnail = false,
  }) {
    final normalized = _normalizeLineEndings(markdown);
    if (normalized == initialText) {
      return DiaryMarkdownSourceResult(
        document: initialDocument,
        changed: false,
      );
    }

    final reader = _SourceLineReader(
      _rows,
      initialDocument,
      defaultMediaThumbnail: defaultMediaThumbnail,
    );
    final lines = normalized.split('\n');
    final entries = parseDiarySourceBlockEntries(
      lines,
      knownMarks: _allKnownMarks,
      existingCodeBlocks: _existingCodeBlocks,
      adjacentCalloutQuotePairs: _adjacentCalloutQuotePairs,
      lineReader: reader.read,
    );
    final newTexts = <String>[
      for (final entry in entries)
        lines.sublist(entry.start, entry.end).join('\n'),
    ];

    final ids = <String, int>{};
    int idOf(String text) => ids.putIfAbsent(text, () => ids.length);
    final pairs = longestCommonSubsequence(
      <int>[for (final row in _rows) idOf(row.text)],
      <int>[for (final text in newTexts) idOf(text)],
    );

    final items = <({int depth, Map<String, Object?> node})>[];
    var oldAt = 0;
    var newAt = 0;

    void processGap(int oldEnd, int newEnd) {
      final oneToOne = oldEnd - oldAt == newEnd - newAt;
      for (var j = newAt; j < newEnd; j++) {
        final partner = oneToOne ? _rows[oldAt + j - newAt].node : null;
        items.add(reader.fresh(entries[j], partner));
      }
      oldAt = oldEnd;
      newAt = newEnd;
    }

    for (final (oldIndex, newIndex) in pairs) {
      processGap(oldIndex, newIndex);
      items.add(reader.keep(_rows[oldIndex]));
      oldAt = oldIndex + 1;
      newAt = newIndex + 1;
    }
    processGap(_rows.length, entries.length);

    final roots = _pruned(aiNestMarkdownBlocks(items));
    final rawDoc = roots.isEmpty
        ? diaryBlocksFromPlainText('')
        : <String, Object?>{
            kDiaryBlocksDocumentKey: <String, Object?>{
              kDiaryBlockTypeKey: kDiaryBlockPage,
              kDiaryBlockChildrenKey: roots,
            },
          };
    // 经统一整理入口处理不可挂子块的节点与异常/超限表格（不丢内容）。
    final result = liftHiddenDiaryBlockChildren(rawDoc);
    final changed = !_sameJson(result, initialDocument);
    return DiaryMarkdownSourceResult(
      document: changed ? result : initialDocument,
      changed: changed,
    );
  }
}

List<_SourceRow> _encodeSourceRows(
  Map<String, Object?> document,
  AppLocalizations l10n,
) {
  final marks = AiDiaryMarks(l10n);
  var photoCounter = 0;
  final counters = <String, int>{};

  int nextPhoto() => ++photoCounter;
  int nextEmbed(String kind) {
    final number = (counters[kind] ?? 0) + 1;
    counters[kind] = number;
    return number;
  }

  final rows = <_SourceRow>[];
  void visit(
    List<Map<String, Object?>> nodes,
    int depth, {
    required List<int> parentPath,
    int? topBlockIndex,
  }) {
    var number = 0;
    for (var i = 0; i < nodes.length; i++) {
      final node = nodes[i];
      final currentTop = topBlockIndex ?? i;
      final path = List<int>.unmodifiable(<int>[...parentPath, i]);
      final type = node[kDiaryBlockTypeKey];
      number = type == kDiaryBlockNumberedList ? number + 1 : 0;
      final embed = formatDiarySourceEmbedMark(
        node,
        marks: marks,
        nextPhotoNumber: nextPhoto,
        nextEmbedNumber: nextEmbed,
      );
      final rawText = embed != null
          ? '${'  ' * depth}${embed.mark}'
          : formatDiarySourceBlockLines(
              _renderable(node),
              depth: depth,
              number: number,
            ).join('\n');
      rows.add(
        _SourceRow(
          node: node,
          depth: depth,
          topBlockIndex: currentTop,
          path: path,
          text: _normalizeLineEndings(rawText),
          mark: embed?.mark,
          legacyMark: embed?.legacyMark,
        ),
      );
      if (type == kDiaryBlockTable) continue;
      visit(
        diaryBlockChildren(node),
        depth + 1,
        parentPath: path,
        topBlockIndex: currentTop,
      );
    }
  }

  final root = diaryBlocksRoot(document);
  if (root != null) {
    visit(diaryBlockChildren(root), 0, parentPath: const <int>[]);
  }
  if (rows.isEmpty) {
    rows.add(
      const _SourceRow(
        node: <String, Object?>{
          kDiaryBlockTypeKey: kDiaryBlockParagraph,
          kDiaryBlockDataKey: <String, Object?>{
            kDiaryBlockDeltaKey: <Object?>[],
          },
        },
        depth: 0,
        topBlockIndex: 0,
        path: <int>[0],
        text: '',
      ),
    );
  }
  return rows;
}

bool _samePath(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

final RegExp _alertPrefixPattern = RegExp(
  r'^>[ \t]*\[![A-Za-z][A-Za-z0-9_-]*\][+-]?[ \t]*',
);
final RegExp _toggleLeadPattern = RegExp(r'^[▸▾▶▼][ \t]*');

/// 估算一行规范 Markdown 源码里正文内容相对行首的起始偏移（跳过缩进与块级前缀）。
int _markdownRowContentLead(Map<String, Object?> node, String text, int depth) {
  final indent = math.min(depth * 2, text.length);
  final body = text.substring(indent);
  final type = node[kDiaryBlockTypeKey];
  if (type == kDiaryBlockCode) {
    final nl = text.indexOf('\n');
    return nl < 0 ? text.length : nl + 1;
  }
  if (type == kDiaryBlockCallout) {
    final nl = text.indexOf('\n');
    if (nl >= 0) {
      final secondLine = text.substring(nl + 1);
      final secondIndent = math.min(depth * 2, secondLine.length);
      final secondBody = secondLine.substring(secondIndent);
      final quoteLead = RegExp(r'^>[ \t]*').firstMatch(secondBody);
      return nl + 1 + secondIndent + (quoteLead?.end ?? 0);
    }
    final alertMatch = _alertPrefixPattern.firstMatch(body);
    if (alertMatch != null) {
      var pos = alertMatch.end;
      final afterAlert = body.substring(pos);
      final iconSplit = splitDiarySourceLeadingIcon(afterAlert);
      if (iconSplit != null) {
        pos = body.length - iconSplit.rest.length;
      }
      return indent + pos;
    }
    final gt = body.indexOf('>');
    return gt < 0 ? indent : indent + gt + 1;
  }
  if (type == kDiaryBlockToggleList) {
    final toggleMatch = _toggleLeadPattern.firstMatch(body);
    if (toggleMatch != null) return indent + toggleMatch.end;
    final gt = body.indexOf('>');
    return gt < 0 ? indent : indent + gt + 1;
  }
  final RegExp? prefix = switch (type) {
    kDiaryBlockHeading => RegExp(r'^#{1,6}\s+'),
    kDiaryBlockBulletedList => RegExp(r'^-\s+'),
    kDiaryBlockNumberedList => RegExp(r'^\d+\.\s+'),
    kDiaryBlockTodoList => RegExp(r'^-\s+\[[ xX]\]\s+'),
    kDiaryBlockQuote => RegExp(r'^>\s+'),
    _ => null,
  };
  final match = prefix?.firstMatch(body);
  return match == null ? indent : indent + match.end;
}

Map<String, Object?> _renderable(Map<String, Object?> node) {
  final type = node[kDiaryBlockTypeKey];
  if (type == kDiaryBlockTable) {
    final cells = diaryBlockChildren(node);
    final odd = cells.any(
      (cell) => diaryBlockChildren(
        cell,
      ).any((paragraph) => !identical(_renderable(paragraph), paragraph)),
    );
    if (!odd) return node;
    return <String, Object?>{
      ...node,
      kDiaryBlockChildrenKey: <Map<String, Object?>>[
        for (final cell in cells)
          <String, Object?>{
            ...cell,
            kDiaryBlockChildrenKey: <Map<String, Object?>>[
              for (final paragraph in diaryBlockChildren(cell))
                _renderable(paragraph),
            ],
          },
      ],
    };
  }
  if (type is! String || !kDiaryTextBlockTypes.contains(type)) return node;
  final data = diaryBlockData(node);
  final level = data[kDiaryBlockLevelKey];
  final badLevel = level != null && (level is! num || level < 1 || level > 6);
  final delta = diaryBlockDelta(node);
  bool odd(Map<String, Object?> op) =>
      (type != kDiaryBlockCode && (op['insert']! as String).contains('\n')) ||
      (op['attributes'] is Map &&
          (op['attributes']! as Map)[kDiaryInlineHref] != null &&
          (op['attributes']! as Map)[kDiaryInlineHref] is! String);
  if (!badLevel && !delta.any(odd)) return node;
  return <String, Object?>{
    ...node,
    kDiaryBlockDataKey: <String, Object?>{
      ...data,
      if (badLevel)
        kDiaryBlockLevelKey: level is num ? level.clamp(1, 6).toInt() : 1,
      kDiaryBlockDeltaKey: <Map<String, Object?>>[
        for (final op in delta)
          if (!odd(op))
            op
          else
            <String, Object?>{
              'insert': type == kDiaryBlockCode
                  ? op['insert']
                  : (op['insert']! as String).replaceAll('\n', ' '),
              if (op['attributes'] case final Map attributes)
                'attributes': <String, Object?>{
                  for (final entry in attributes.entries)
                    if (entry.key != kDiaryInlineHref || entry.value is String)
                      '${entry.key}': entry.value,
                },
            },
      ],
    },
  };
}

String _normalizeLineEndings(String text) =>
    text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');

/// 独占一行的远程图片语法：`![可选说明](https://…)`。
final RegExp _standaloneRemoteImage = RegExp(
  r'^!\[[^\]\n]*\]\(\s*<?(https?://[^\s)>]+)>?(?:\s+(?:"[^"]*"|'
  r"'[^']*'))?\s*\)$",
  caseSensitive: false,
);

class _SourceLineReader {
  _SourceLineReader(
    List<_SourceRow> rows,
    Map<String, Object?> document, {
    required this.defaultMediaThumbnail,
  }) : _jotsyLinks = _diaryLinksIn(document) {
    for (final row in rows) {
      if (row.mark case final mark?) _rowByMark[mark] = row;
      if (row.legacyMark case final legacy?) {
        _legacyRowByMark.putIfAbsent(legacy, () => row);
      }
    }
  }

  final bool defaultMediaThumbnail;
  final Set<String> _jotsyLinks;
  final Map<String, _SourceRow> _rowByMark = <String, _SourceRow>{};
  final Map<String, _SourceRow> _legacyRowByMark = <String, _SourceRow>{};
  final Set<Map<String, Object?>> _reusedNodes =
      LinkedHashSet<Map<String, Object?>>.identity();

  List<Map<String, Object?>>? read(String content) {
    final row = _rowByMark[content] ?? _legacyRowByMark[content];
    if (row != null) {
      final node = _withoutChildren(_deepCopyMap(row.node));
      _reusedNodes.add(node);
      return <Map<String, Object?>>[node];
    }
    final imageMatch = _standaloneRemoteImage.firstMatch(content);
    if (imageMatch != null) {
      final url = imageMatch.group(1)!;
      return <Map<String, Object?>>[
        <String, Object?>{
          kDiaryBlockTypeKey: kDiaryBlockImage,
          kDiaryBlockDataKey: <String, Object?>{
            kDiaryBlockUrlKey: url,
            if (defaultMediaThumbnail) kDiaryImageThumbnailKey: true,
          },
        },
      ];
    }
    return null;
  }

  ({int depth, Map<String, Object?> node}) keep(_SourceRow row) =>
      (depth: row.depth, node: _withoutChildren(_deepCopyMap(row.node)));

  ({int depth, Map<String, Object?> node}) fresh(
    AiMarkdownBlockEntry entry,
    Map<String, Object?>? partner,
  ) {
    final node = entry.node;
    if (_reusedNodes.contains(node) ||
        node[kDiaryBlockTypeKey] == kDiaryBlockImage) {
      return (depth: entry.depth, node: node);
    }
    var cleaned = _cleaned(node);
    if (partner != null) cleaned = _withPartnerData(cleaned, partner);
    return (depth: entry.depth, node: cleaned);
  }

  Map<String, Object?> _cleaned(Map<String, Object?> node) {
    final type = node[kDiaryBlockTypeKey];
    if (type == kDiaryBlockTable) {
      return <String, Object?>{
        ...node,
        kDiaryBlockChildrenKey: <Map<String, Object?>>[
          for (final cell in diaryBlockChildren(node))
            <String, Object?>{
              ...cell,
              kDiaryBlockChildrenKey: <Map<String, Object?>>[
                for (final paragraph in diaryBlockChildren(cell))
                  _withCleanText(paragraph),
              ],
            },
        ],
      };
    }
    final data = Map<String, Object?>.of(diaryBlockData(node));
    if (type == kDiaryBlockCallout) {
      final icon = data[kDiaryCalloutIconKey];
      if (icon is! String ||
          icon.length > 8 ||
          icon.trim().isEmpty ||
          icon.characters.length != 1) {
        data.remove(kDiaryCalloutIconKey);
      }
      if (!kDiaryCalloutTones.contains(data[kDiaryCalloutToneKey])) {
        data.remove(kDiaryCalloutToneKey);
      }
    }
    if (data.containsKey(kDiaryListStyleKey) &&
        sanitizeDiaryListStyleId(type, data[kDiaryListStyleKey]) == null) {
      data.remove(kDiaryListStyleKey);
    }
    return _withCleanText(<String, Object?>{...node, kDiaryBlockDataKey: data});
  }

  Map<String, Object?> _withCleanText(Map<String, Object?> node) {
    final data = diaryBlockData(node);
    final delta = data[kDiaryBlockDeltaKey];
    if (delta is! List) return node;
    return <String, Object?>{
      ...node,
      kDiaryBlockDataKey: <String, Object?>{
        ...data,
        kDiaryBlockDeltaKey: <Object?>[
          for (final op in delta)
            if (op is Map) _withAllowedLink(op.cast<String, Object?>()) else op,
        ],
      },
    };
  }

  Map<String, Object?> _withAllowedLink(Map<String, Object?> op) {
    final attributes = op['attributes'];
    if (attributes is! Map) return op;
    final href = attributes[kDiaryInlineHref];
    if (href == null || _allowedHref(href)) return op;
    final rest = <String, Object?>{
      for (final entry in attributes.entries)
        if (entry.key != kDiaryInlineHref) '${entry.key}': entry.value,
    };
    return <String, Object?>{
      'insert': op['insert'],
      if (rest.isNotEmpty) 'attributes': rest,
    };
  }

  bool _allowedHref(Object? href) {
    if (href is! String) return false;
    if (DiaryLinkTarget.isLink(href)) return _jotsyLinks.contains(href);
    return const <String>{
      'http',
      'https',
      'mailto',
      'tel',
    }.contains(Uri.tryParse(href)?.scheme.toLowerCase());
  }
}

Set<String> _diaryLinksIn(Map<String, Object?> document) => <String>{
  for (final (node, _) in walkDiaryBlocks(document))
    for (final op in diaryBlockDelta(node))
      if (op['attributes'] case final Map attributes)
        if (attributes[kDiaryInlineHref] case final String href
            when DiaryLinkTarget.isLink(href))
          href,
};

const Set<String> _expressedKeys = <String>{
  kDiaryBlockDeltaKey,
  kDiaryBlockLevelKey,
  kDiaryBlockCheckedKey,
  kDiaryBlockAlignKey,
  kDiaryParagraphIndentKey,
  kDiaryBlockLanguageKey,
  kDiaryListStyleKey,
  kDiaryCalloutIconKey,
  kDiaryCalloutToneKey,
  kDiaryToggleCollapsedKey,
  kDiaryTableColsLenKey,
  kDiaryTableRowsLenKey,
  kDiaryTableHeaderRowKey,
  kDiaryTableRowPositionKey,
  kDiaryTableColPositionKey,
};

Map<String, Object?> _withPartnerData(
  Map<String, Object?> node,
  Map<String, Object?> partner,
) {
  final type = node[kDiaryBlockTypeKey];
  if (type != partner[kDiaryBlockTypeKey]) return node;
  var result = node;
  final extra = _extraData(partner);
  if (extra.isNotEmpty) {
    result = <String, Object?>{
      ...result,
      kDiaryBlockDataKey: <String, Object?>{
        ...extra,
        ...diaryBlockData(result),
      },
    };
  }
  if (type == kDiaryBlockTable) {
    final oldGrid = DiaryTableGrid.of(partner);
    if (oldGrid == null) return result;
    result = <String, Object?>{
      ...result,
      kDiaryBlockChildrenKey: <Map<String, Object?>>[
        for (final cell in diaryBlockChildren(result))
          () {
            final data = diaryBlockData(cell);
            final row = data[kDiaryTableRowPositionKey];
            final col = data[kDiaryTableColPositionKey];
            if (row is! int ||
                col is! int ||
                row >= oldGrid.rows ||
                col >= oldGrid.cols) {
              return cell;
            }
            final cellExtra = _extraData(oldGrid.cells[row][col]);
            return cellExtra.isEmpty
                ? cell
                : <String, Object?>{
                    ...cell,
                    kDiaryBlockDataKey: <String, Object?>{
                      ...cellExtra,
                      ...data,
                    },
                  };
          }(),
      ],
    };
  }
  return result;
}

Map<String, Object?> _extraData(Map<String, Object?> node) => <String, Object?>{
  for (final entry in diaryBlockData(node).entries)
    if (!_expressedKeys.contains(entry.key)) entry.key: entry.value,
};

Map<String, Object?> _deepCopyMap(Map<String, Object?> map) =>
    <String, Object?>{
      for (final entry in map.entries) entry.key: _deepCopyValue(entry.value),
    };

Object? _deepCopyValue(Object? value) {
  if (value is Map) return _deepCopyMap(value.cast<String, Object?>());
  if (value is List) {
    return <Object?>[for (final item in value) _deepCopyValue(item)];
  }
  return value;
}

bool _sameJson(Object? a, Object? b) {
  if (a is Map && b is Map) {
    bool emptyChildren(Map map, Object? key) =>
        key == kDiaryBlockChildrenKey &&
        map[key] is List &&
        (map[key] as List).isEmpty;
    final keys = <Object?>{
      for (final key in a.keys)
        if (!emptyChildren(a, key)) key,
      for (final key in b.keys)
        if (!emptyChildren(b, key)) key,
    };
    return keys.every(
      (key) =>
          a.containsKey(key) && b.containsKey(key) && _sameJson(a[key], b[key]),
    );
  }
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!_sameJson(a[i], b[i])) return false;
    }
    return true;
  }
  return a == b;
}

Map<String, Object?> _withoutChildren(Map<String, Object?> node) {
  final type = node[kDiaryBlockTypeKey];
  if (type == kDiaryBlockTable) return <String, Object?>{...node};
  final copy = <String, Object?>{...node}..remove(kDiaryBlockChildrenKey);
  if (kDiaryContainerBlockTypes.contains(type)) {
    copy[kDiaryBlockChildrenKey] = <Map<String, Object?>>[];
  }
  return copy;
}

List<Object?> _pruned(List<Map<String, Object?>> nodes) => <Object?>[
  for (final node in nodes)
    if (node[kDiaryBlockTypeKey] == kDiaryBlockTable)
      node
    else if (node[kDiaryBlockChildrenKey] case final List children
        when children.isNotEmpty)
      <String, Object?>{
        ...node,
        kDiaryBlockChildrenKey: _pruned(<Map<String, Object?>>[
          for (final child in children)
            if (child is Map) child.cast<String, Object?>(),
        ]),
      }
    else
      <String, Object?>{...node}..remove(kDiaryBlockChildrenKey),
];
