// 日记正文编辑器的“Markdown 源码”双向转换器：块文档 ↔ 对称 Markdown 源码。
//
// 输入：编辑器的块文档 Map（`Document.toJson()`）、当前界面语言（用于媒体占位
// 标记，如 `[图片 1]`、`[录音 1: 名称]`），以及用户在源码模式里编辑后的文本；
// 输出：[DiaryMarkdownSourceSession] 与 [DiaryMarkdownSourceResult]（新的块文档
// 与是否发生实质变化）。纯函数，无 IO、无 Flutter UI 依赖。
//
// 为什么复用 `ai_diary_markdown.dart` 与 `ai_template_markdown_parse.dart` 的写法：
// - 日记正文包含标题、列表、待办、引用、分隔线、代码块、表格、提示块、折叠块、
//   缩进子块、对齐、首行缩进、列表样式与行内颜色/字号/上下标/下划线，通用
//   CommonMark 无法对称往返；对称写法让“切到源码看一眼再切回”100% 零损耗；
// - 与 AI 工具（`ai_diary_markdown_edit.dart`）不同，这里是人类直接自由输入：
//   绝不因未闭合标记、未知方括号或普通 `![...]` 抛错或吞字——原文档已有的媒体
//   标记按精确匹配保留/移动/删除；独占一行的 `![alt](https://…)` 转为网络图片块；
//   其余未知 `[…]` 或无法转图片的 `![…]` 作为普通文字原样保留；超限表格经
//   `liftHiddenDiaryBlockChildren`（即 `normalizeDiaryTable`）自动展开、不丢内容。

import 'dart:collection';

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

/// 源码回写结果：新的块文档与相对进入源码前是否发生了实质改动。
class DiaryMarkdownSourceResult {
  const DiaryMarkdownSourceResult({
    required this.document,
    required this.changed,
  });

  final Map<String, Object?> document;
  final bool changed;
}

/// 一次 Markdown 源码编辑会话的基线：记录进入源码前的原始块文档、逐行写出结果
/// 与媒体占位标记集合，使编辑后的源码可按行比对并无损保留未改动的块。
class DiaryMarkdownSourceSession {
  DiaryMarkdownSourceSession._({
    required this.initialDocument,
    required this.source,
    required this.marks,
  });

  factory DiaryMarkdownSourceSession.fromDocument(
    Map<String, Object?> document,
    AppLocalizations l10n,
  ) {
    final source = aiDiaryMarkdown(document, l10n);
    final marks = <String>{
      for (final row in source.rows)
        if (row.mark case final mark?) mark,
    };
    return DiaryMarkdownSourceSession._(
      initialDocument: document,
      source: source,
      marks: Set<String>.unmodifiable(marks),
    );
  }

  /// 进入源码模式时的原始块文档快照。
  final Map<String, Object?> initialDocument;

  /// 逐行写出的基线（含每行对应的原块节点与缩进层级）。
  final AiDiaryMarkdown source;

  /// 原文档里出现过的媒体/嵌入占位标记（供语法高亮与回写识别）。
  final Set<String> marks;

  /// 进入源码模式时的初始源码文字。
  String get initialText => source.text;

  /// 将用户编辑后的 [markdown] 解析并合并回块文档。
  ///
  /// 文本未变（或块树结构完全等价，如仅改动有序列表的自动编号）时返回
  /// `changed: false` 与原文档，避免触发不必要的保存与撤销记录。
  DiaryMarkdownSourceResult apply(String markdown) {
    final normalized = _normalizeLineEndings(markdown);
    if (normalized == initialText) {
      return DiaryMarkdownSourceResult(
        document: initialDocument,
        changed: false,
      );
    }

    final reader = _SourceLineReader(source, initialDocument);
    final lines = normalized.split('\n');
    final entries = aiMarkdownBlockEntries(normalized, line: reader.read);
    final newTexts = <String>[
      for (final entry in entries)
        lines.sublist(entry.start, entry.end).join('\n'),
    ];

    final oldRows = source.rows;
    final ids = <String, int>{};
    int idOf(String text) => ids.putIfAbsent(text, () => ids.length);
    final pairs = longestCommonSubsequence(
      <int>[for (final row in oldRows) idOf(row.text)],
      <int>[for (final text in newTexts) idOf(text)],
    );

    final items = <({int depth, Map<String, Object?> node})>[];
    var oldAt = 0;
    var newAt = 0;

    void processGap(int oldEnd, int newEnd) {
      final oneToOne = oldEnd - oldAt == newEnd - newAt;
      for (var j = newAt; j < newEnd; j++) {
        final partner = oneToOne ? oldRows[oldAt + j - newAt].node : null;
        items.add(reader.fresh(entries[j], partner));
      }
      oldAt = oldEnd;
      newAt = newEnd;
    }

    for (final (oldIndex, newIndex) in pairs) {
      processGap(oldIndex, newIndex);
      items.add(reader.keep(oldRows[oldIndex]));
      oldAt = oldIndex + 1;
      newAt = newIndex + 1;
    }
    processGap(oldRows.length, entries.length);

    final roots = _pruned(aiNestMarkdownBlocks(items));
    final rawDoc = roots.isEmpty
        ? diaryBlocksFromPlainText('')
        : <String, Object?>{
            kDiaryBlocksDocumentKey: <String, Object?>{
              kDiaryBlockTypeKey: kDiaryBlockPage,
              kDiaryBlockChildrenKey: roots,
            },
          };
    // 经统一整理入口处理不可挂子块的节点与超限/异常表格（不丢内容）。
    final result = liftHiddenDiaryBlockChildren(rawDoc);
    final changed = !_sameJson(result, initialDocument);
    return DiaryMarkdownSourceResult(
      document: changed ? result : initialDocument,
      changed: changed,
    );
  }
}

String _normalizeLineEndings(String text) =>
    text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');

/// 独占一行的远程图片语法：`![可选说明](https://…)`。
final RegExp _standaloneRemoteImage = RegExp(
  r'^!\[[^\]\n]*\]\(\s*<?(https?://[^\s)>]+)>?(?:\s+(?:"[^"]*"|'
  r"'[^']*'))?\s*\)$",
  caseSensitive: false,
);

/// 行内代码，或未转义的 `![`（用于避免 `aiTemplateInlineDelta` 吞掉用户手打的
/// `![alt](...)` 文本）。
final RegExp _codeSpanOrBangBracket = RegExp(
  r'(`+)[^\n]*?\1|!\[',
  dotAll: false,
);

String _escapeInlineImages(String content) {
  if (!content.contains('![')) return content;
  return content.replaceAllMapped(_codeSpanOrBangBracket, (match) {
    if (match.group(1) != null) return match.group(0)!;
    // 前面已有奇数个反斜杠时说明已转义，不再重复转义。
    var slashes = 0;
    for (var i = match.start - 1; i >= 0 && content[i] == r'\'; i--) {
      slashes++;
    }
    return slashes.isOdd ? '![' : r'!\[';
  });
}

class _SourceLineReader {
  _SourceLineReader(this.source, Map<String, Object?> document)
    : _jotsyLinks = _diaryLinksIn(document) {
    for (final row in source.rows) {
      final mark = row.mark;
      if (mark == null) continue;
      (_rowsByMark[mark] ??= <AiDiaryMarkdownRow>[]).add(row);
    }
  }

  final AiDiaryMarkdown source;
  final Set<String> _jotsyLinks;
  final Map<String, List<AiDiaryMarkdownRow>> _rowsByMark =
      <String, List<AiDiaryMarkdownRow>>{};
  final Map<String, int> _handedOut = <String, int>{};
  final Set<Map<String, Object?>> _reusedNodes =
      LinkedHashSet<Map<String, Object?>>.identity();

  List<Map<String, Object?>>? read(String content) {
    final rows = _rowsByMark[content];
    if (rows != null) {
      final index = _handedOut[content] ?? 0;
      _handedOut[content] = index + 1;
      final node = _withoutChildren(
        rows[index < rows.length ? index : rows.length - 1].node,
      );
      _reusedNodes.add(node);
      return <Map<String, Object?>>[node];
    }
    final imageMatch = _standaloneRemoteImage.firstMatch(content);
    if (imageMatch != null) {
      final url = imageMatch.group(1)!;
      return <Map<String, Object?>>[
        <String, Object?>{
          kDiaryBlockTypeKey: kDiaryBlockImage,
          kDiaryBlockDataKey: <String, Object?>{kDiaryBlockUrlKey: url},
        },
      ];
    }
    if (content.contains('![')) {
      return <Map<String, Object?>>[
        aiMarkdownLineBlock(_escapeInlineImages(content)),
      ];
    }
    return null;
  }

  ({int depth, Map<String, Object?> node}) keep(AiDiaryMarkdownRow row) =>
      (depth: row.depth, node: _withoutChildren(row.node));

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
