/// 日记引用评论的选区提取与正文锚点重定位。
///
/// - 输入：编辑器的 [DiaryEditorController] / [af.Document] 与当前日记的
///   [DiaryCommentRow] 列表；
/// - 输出：
///   - [buildDiaryCommentQuoteFromSelection]：从当前非折叠选区提取精确引用
///     原文、前后上下文与位置提示；
///   - [DiaryQuoteAnchorIndex.resolve]：把全部带引用的留言映射回当前正文
///     节点与 UTF-16 偏移区间（支持单块与跨块，容忍正文增删段落与轻度空白
///     调整）；
/// - 无副作用：不读写数据库，也不改写文档内容或选区。
library;

import 'dart:math' as math;

import 'package:appflowy_editor/appflowy_editor.dart' as af;
import 'package:flutter/widgets.dart';

import '../../../core/database/app_database.dart';
import '../../../core/database/diary_comment_quote_matcher.dart';
import '../../../utils/text_truncate.dart';
import 'diary_editor_controller.dart';

/// 正文单个文字块上的一段引用映射（UTF-16 半开区间 `[start, end)`）。
@immutable
class DiaryQuoteNodeSpan {
  const DiaryQuoteNodeSpan({
    required this.commentId,
    required this.node,
    required this.start,
    required this.end,
    required this.isEndOfQuote,
  });

  final String commentId;
  final af.Node node;
  final int start;
  final int end;

  /// 是否是该条引用的最后一段（句尾批注角标挂在这一段的终点）。
  final bool isEndOfQuote;
}

/// 一条留言在当前正文文档中的完整锚定结果（单块时 1 段，跨块时多段）。
@immutable
class ResolvedDiaryQuote {
  const ResolvedDiaryQuote({
    required this.commentId,
    required this.quote,
    required this.flatStart,
    required this.flatEnd,
    required this.spans,
  });

  final String commentId;
  final DiaryCommentQuote quote;

  /// 在平铺文字视图中的起止偏移，用于排序与位置比较。
  final int flatStart;
  final int flatEnd;

  /// 按文档先序排列的各文字块片段，保证非空。
  final List<DiaryQuoteNodeSpan> spans;

  DiaryQuoteNodeSpan get firstSpan => spans.first;
  DiaryQuoteNodeSpan get lastSpan => spans.last;
}

/// 整篇日记全部引用评论的锚定索引：支持按留言 id 查定位、按文字块查需要绘制
/// 的全部引用片段。
@immutable
class DiaryQuoteAnchorIndex {
  const DiaryQuoteAnchorIndex._({
    required this.byCommentId,
    required this.byNode,
  });

  static const DiaryQuoteAnchorIndex empty = DiaryQuoteAnchorIndex._(
    byCommentId: <String, ResolvedDiaryQuote>{},
    byNode: <af.Node, List<DiaryQuoteNodeSpan>>{},
  );

  final Map<String, ResolvedDiaryQuote> byCommentId;
  final Map<af.Node, List<DiaryQuoteNodeSpan>> byNode;

  bool get isEmpty => byCommentId.isEmpty;

  bool isResolved(String commentId) => byCommentId.containsKey(commentId);

  ResolvedDiaryQuote? operator [](String commentId) => byCommentId[commentId];

  List<DiaryQuoteNodeSpan> spansForNode(af.Node node) =>
      byNode[node] ?? const <DiaryQuoteNodeSpan>[];

  /// 一次性遍历 [document] 并将 [comments] 中所有带引用的留言锚定回节点。
  ///
  /// 传入上次锚定索引 [previous] 时，对位置顺延但原文与前后文未变的引用也能
  /// 在原位 O(1) 校验命中，避免编辑长日记时每键触发全文扫描。
  static DiaryQuoteAnchorIndex resolve(
    af.Document document,
    List<DiaryCommentRow> comments, {
    DiaryQuoteAnchorIndex? previous,
  }) {
    final quoted = <({String commentId, DiaryCommentQuote quote})>[];
    for (final comment in comments) {
      final quote = comment.parsedQuote;
      if (quote != null) {
        quoted.add((commentId: comment.commentId, quote: quote));
      }
    }
    if (quoted.isEmpty) return empty;

    final flatDoc = _FlatNodeDocument.from(document);
    if (flatDoc.flat.blocks.isEmpty || flatDoc.flat.fullText.isEmpty) {
      return empty;
    }

    DiaryQuoteNormalizedText? normalizedCache;
    final byCommentId = <String, ResolvedDiaryQuote>{};
    final byNodeMutable = <af.Node, List<DiaryQuoteNodeSpan>>{};

    for (final item in quoted) {
      final range = resolveDiaryQuoteFlatRange(
        flatDoc.flat,
        item.quote,
        previousFlatStart: previous?[item.commentId]?.flatStart,
        readNormalized: () => normalizedCache ??= DiaryQuoteNormalizedText.from(
          flatDoc.flat.fullText,
        ),
      );
      if (range == null) continue;
      final spans = flatDoc.spansForRange(item.commentId, range.$1, range.$2);
      if (spans.isEmpty) continue;
      final resolved = ResolvedDiaryQuote(
        commentId: item.commentId,
        quote: item.quote,
        flatStart: range.$1,
        flatEnd: range.$2,
        spans: spans,
      );
      byCommentId[item.commentId] = resolved;
      for (final span in spans) {
        (byNodeMutable[span.node] ??= <DiaryQuoteNodeSpan>[]).add(span);
      }
    }

    if (byCommentId.isEmpty) return empty;
    return DiaryQuoteAnchorIndex._(
      byCommentId: Map<String, ResolvedDiaryQuote>.unmodifiable(byCommentId),
      byNode: Map<af.Node, List<DiaryQuoteNodeSpan>>.unmodifiable(
        <af.Node, List<DiaryQuoteNodeSpan>>{
          for (final entry in byNodeMutable.entries)
            entry.key: List<DiaryQuoteNodeSpan>.unmodifiable(entry.value),
        },
      ),
    );
  }
}

/// 从编辑器当前非折叠选区提取引用锚点；选区为空、折叠或全为空白时返回 null。
///
/// 超过 [kDiaryCommentQuoteMaxLength] 个字形簇时在字形簇边界截断，不追加
/// 省略号，保证存下的 [DiaryCommentQuote.text] 仍是正文精确子串且紧随其后的
/// [DiaryCommentQuote.suffix] 准确无误。
DiaryCommentQuote? buildDiaryCommentQuoteFromSelection(
  DiaryEditorController controller,
) {
  if (controller.isDisposed) return null;
  final rawSelection = controller.selection;
  if (rawSelection == null || rawSelection.isCollapsed) return null;
  final selection = rawSelection.normalized;

  final flatDoc = _FlatNodeDocument.from(controller.document);
  if (flatDoc.flat.blocks.isEmpty || flatDoc.flat.fullText.isEmpty) {
    return null;
  }

  final bounds = flatDoc.flatRangeForSelection(controller.document, selection);
  if (bounds == null) return null;

  var start = bounds.$1;
  var end = bounds.$2;
  final text = flatDoc.flat.fullText;

  // 去掉选区首尾的空白与换行，但同步移动偏移，确保 text 与正文位置严丝合缝。
  while (start < end &&
      isDiaryQuoteWhitespaceCodeUnit(text.codeUnitAt(start))) {
    start++;
  }
  while (end > start &&
      isDiaryQuoteWhitespaceCodeUnit(text.codeUnitAt(end - 1))) {
    end--;
  }
  if (end <= start) return null;

  var selected = text.substring(start, end);
  final chars = selected.characters;
  if (chars.length > kDiaryCommentQuoteMaxLength) {
    selected = chars.take(kDiaryCommentQuoteMaxLength).toString();
    end = start + selected.length;
    while (end > start &&
        isDiaryQuoteWhitespaceCodeUnit(text.codeUnitAt(end - 1))) {
      end--;
    }
    if (end <= start) return null;
    selected = text.substring(start, end);
  }

  final prefixStart = _safeStartBoundary(
    text,
    math.max(0, start - kDiaryCommentQuoteContextLength),
    start,
  );
  final suffixEnd = math.min(
    text.length,
    end +
        safeCodeUnitEnd(
          text.substring(end),
          math.min(kDiaryCommentQuoteContextLength, text.length - end),
        ),
  );

  final startPos = flatDoc.flat.blockPositionAt(start);
  final endPos = flatDoc.flat.blockPositionAt(end, preferEnd: true);

  return DiaryCommentQuote(
    text: selected,
    prefix: text.substring(prefixStart, start),
    suffix: text.substring(end, suffixEnd),
    blockIndex: startPos?.blockIndex,
    startOffset: startPos?.offset,
    endOffset: endPos?.offset,
  );
}

/// 编辑器节点与共享 [DiaryQuoteFlatText] 的一一映射。
class _FlatNodeDocument {
  const _FlatNodeDocument({required this.nodes, required this.flat});

  final List<af.Node> nodes;
  final DiaryQuoteFlatText flat;

  factory _FlatNodeDocument.from(af.Document document) {
    final nodes = <af.Node>[];
    final texts = <String>[];
    for (final node in walkDiaryEditorNodes(document)) {
      final delta = node.delta;
      if (delta == null) continue;
      nodes.add(node);
      texts.add(delta.toPlainText());
    }
    return _FlatNodeDocument(
      nodes: nodes,
      flat: DiaryQuoteFlatText.fromTexts(texts),
    );
  }

  /// 将任意选区（端点可能落在嵌入块上）映射为平铺文本内的半开区间。
  (int, int)? flatRangeForSelection(
    af.Document document,
    af.Selection selection,
  ) {
    final allNodes = walkDiaryEditorNodes(document).toList(growable: false);
    final nodeOrder = <af.Node, int>{
      for (var i = 0; i < allNodes.length; i++) allNodes[i]: i,
    };
    final startNode = document.nodeAtPath(selection.start.path);
    final endNode = document.nodeAtPath(selection.end.path);
    if (startNode == null || endNode == null) return null;
    final startOrder = nodeOrder[startNode];
    final endOrder = nodeOrder[endNode];
    if (startOrder == null || endOrder == null) return null;

    int? flatStart;
    int? flatEnd;
    for (var i = 0; i < flat.blocks.length; i++) {
      final block = flat.blocks[i];
      final node = nodes[i];
      final order = nodeOrder[node];
      if (order == null) continue;
      if (order < startOrder || order > endOrder) continue;
      final localStart = identical(node, startNode)
          ? selection.start.offset.clamp(0, block.text.length)
          : 0;
      final localEnd = identical(node, endNode)
          ? selection.end.offset.clamp(0, block.text.length)
          : block.text.length;
      final segStart = block.flatStart + localStart;
      final segEnd = block.flatStart + localEnd;
      if (segEnd <= segStart) continue;
      flatStart ??= segStart;
      flatEnd = segEnd;
    }
    if (flatStart == null || flatEnd == null || flatEnd <= flatStart) {
      return null;
    }
    return (flatStart, flatEnd);
  }

  /// 把 `[flatStart, flatEnd)` 拆回所触及的各个文字块片段，标记末段为
  /// `isEndOfQuote = true`。
  List<DiaryQuoteNodeSpan> spansForRange(
    String commentId,
    int flatStart,
    int flatEnd,
  ) {
    final pieces = <({af.Node node, int start, int end})>[];
    for (var i = 0; i < flat.blocks.length; i++) {
      final block = flat.blocks[i];
      if (block.flatEnd <= flatStart) continue;
      if (block.flatStart >= flatEnd) break;
      final localStart = math.max(0, flatStart - block.flatStart);
      final localEnd = math.min(block.text.length, flatEnd - block.flatStart);
      if (localEnd > localStart) {
        pieces.add((node: nodes[i], start: localStart, end: localEnd));
      }
    }
    if (pieces.isEmpty) return const <DiaryQuoteNodeSpan>[];
    return List<DiaryQuoteNodeSpan>.unmodifiable(<DiaryQuoteNodeSpan>[
      for (var i = 0; i < pieces.length; i++)
        DiaryQuoteNodeSpan(
          commentId: commentId,
          node: pieces[i].node,
          start: pieces[i].start,
          end: pieces[i].end,
          isEndOfQuote: i == pieces.length - 1,
        ),
    ]);
  }
}

/// 确保 [start] 不落在 UTF-16 低代理码元中间，避免前缀出现半个代理对。
int _safeStartBoundary(String text, int start, int limit) {
  var index = start.clamp(0, limit);
  if (index > 0 && index < limit) {
    final unit = text.codeUnitAt(index);
    if (unit >= 0xDC00 && unit <= 0xDFFF) {
      index++;
    }
  }
  return index;
}
