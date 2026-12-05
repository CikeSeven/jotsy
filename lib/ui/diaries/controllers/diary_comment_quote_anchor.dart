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

    final flat = _FlatTextDocument.from(document);
    if (flat.blocks.isEmpty || flat.fullText.isEmpty) return empty;

    _NormalizedFlatText? normalizedCache;
    final byCommentId = <String, ResolvedDiaryQuote>{};
    final byNodeMutable = <af.Node, List<DiaryQuoteNodeSpan>>{};

    for (final item in quoted) {
      final range = _resolveRange(
        flat,
        item.quote,
        previousFlatStart: previous?[item.commentId]?.flatStart,
        readNormalized: () =>
            normalizedCache ??= _NormalizedFlatText.from(flat.fullText),
      );
      if (range == null) continue;
      final spans = flat.spansForRange(item.commentId, range.$1, range.$2);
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

  final flat = _FlatTextDocument.from(controller.document);
  if (flat.blocks.isEmpty || flat.fullText.isEmpty) return null;

  final bounds = flat.flatRangeForSelection(controller.document, selection);
  if (bounds == null) return null;

  var start = bounds.$1;
  var end = bounds.$2;
  final text = flat.fullText;

  // 去掉选区首尾的空白与换行，但同步移动偏移，确保 text 与正文位置严丝合缝。
  while (start < end && _isWhitespaceCodeUnit(text.codeUnitAt(start))) {
    start++;
  }
  while (end > start && _isWhitespaceCodeUnit(text.codeUnitAt(end - 1))) {
    end--;
  }
  if (end <= start) return null;

  var selected = text.substring(start, end);
  final chars = selected.characters;
  if (chars.length > kDiaryCommentQuoteMaxLength) {
    selected = chars.take(kDiaryCommentQuoteMaxLength).toString();
    end = start + selected.length;
    while (end > start && _isWhitespaceCodeUnit(text.codeUnitAt(end - 1))) {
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

  final startPos = flat.blockPositionAt(start);
  final endPos = flat.blockPositionAt(end, preferEnd: true);

  return DiaryCommentQuote(
    text: selected,
    prefix: text.substring(prefixStart, start),
    suffix: text.substring(end, suffixEnd),
    blockIndex: startPos?.blockIndex,
    startOffset: startPos?.offset,
    endOffset: endPos?.offset,
  );
}

/// 单个文字块在平铺文本中的切片。
class _FlatTextBlock {
  const _FlatTextBlock({
    required this.index,
    required this.node,
    required this.text,
    required this.flatStart,
    required this.flatEnd,
  });

  final int index;
  final af.Node node;
  final String text;
  final int flatStart;
  final int flatEnd;
}

/// 文档全部文字块的先序平铺视图（块间以单个 `\n` 连接）。
class _FlatTextDocument {
  const _FlatTextDocument({required this.blocks, required this.fullText});

  final List<_FlatTextBlock> blocks;
  final String fullText;

  factory _FlatTextDocument.from(af.Document document) {
    final blocks = <_FlatTextBlock>[];
    final buffer = StringBuffer();
    var offset = 0;
    for (final node in walkDiaryEditorNodes(document)) {
      final delta = node.delta;
      if (delta == null) continue;
      if (blocks.isNotEmpty) {
        buffer.write('\n');
        offset += 1;
      }
      final plain = delta.toPlainText();
      final start = offset;
      final end = start + plain.length;
      blocks.add(
        _FlatTextBlock(
          index: blocks.length,
          node: node,
          text: plain,
          flatStart: start,
          flatEnd: end,
        ),
      );
      buffer.write(plain);
      offset = end;
    }
    return _FlatTextDocument(blocks: blocks, fullText: buffer.toString());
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
    for (final block in blocks) {
      final order = nodeOrder[block.node];
      if (order == null) continue;
      if (order < startOrder || order > endOrder) continue;
      final localStart = identical(block.node, startNode)
          ? selection.start.offset.clamp(0, block.text.length)
          : 0;
      final localEnd = identical(block.node, endNode)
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

  ({int blockIndex, int offset})? blockPositionAt(
    int flatOffset, {
    bool preferEnd = false,
  }) {
    for (final block in blocks) {
      if (preferEnd) {
        if (flatOffset >= block.flatStart && flatOffset <= block.flatEnd) {
          return (
            blockIndex: block.index,
            offset: flatOffset - block.flatStart,
          );
        }
      } else {
        if (flatOffset >= block.flatStart && flatOffset < block.flatEnd) {
          return (
            blockIndex: block.index,
            offset: flatOffset - block.flatStart,
          );
        }
      }
    }
    return null;
  }

  /// 把 `[flatStart, flatEnd)` 拆回所触及的各个文字块片段，标记末段为
  /// `isEndOfQuote = true`。
  List<DiaryQuoteNodeSpan> spansForRange(
    String commentId,
    int flatStart,
    int flatEnd,
  ) {
    final pieces = <({af.Node node, int start, int end})>[];
    for (final block in blocks) {
      if (block.flatEnd <= flatStart) continue;
      if (block.flatStart >= flatEnd) break;
      final localStart = math.max(0, flatStart - block.flatStart);
      final localEnd = math.min(block.text.length, flatEnd - block.flatStart);
      if (localEnd > localStart) {
        pieces.add((node: block.node, start: localStart, end: localEnd));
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

/// 空白折叠后的平铺文本与其到原文 UTF-16 偏移的映射，用于正文中增删空格或
/// 拆合换行后的兜底匹配。
class _NormalizedFlatText {
  const _NormalizedFlatText({
    required this.text,
    required this.origStart,
    required this.origEnd,
  });

  final String text;
  final List<int> origStart;
  final List<int> origEnd;

  factory _NormalizedFlatText.from(String source) {
    final buf = StringBuffer();
    final starts = <int>[];
    final ends = <int>[];
    var i = 0;
    while (i < source.length) {
      if (_isWhitespaceCodeUnit(source.codeUnitAt(i))) {
        final runStart = i;
        while (i < source.length &&
            _isWhitespaceCodeUnit(source.codeUnitAt(i))) {
          i++;
        }
        buf.write(' ');
        starts.add(runStart);
        ends.add(i);
      } else {
        buf.writeCharCode(source.codeUnitAt(i));
        starts.add(i);
        ends.add(i + 1);
        i++;
      }
    }
    return _NormalizedFlatText(
      text: buf.toString(),
      origStart: starts,
      origEnd: ends,
    );
  }
}

const int _kExactMatchBonus = 18;
const int _kLongDistinctiveQuoteMinNonWs = 16;

(int, int)? _resolveRange(
  _FlatTextDocument flat,
  DiaryCommentQuote quote, {
  int? previousFlatStart,
  required _NormalizedFlatText Function() readNormalized,
}) {
  final fullText = flat.fullText;
  final needle = quote.text;
  if (needle.isEmpty || needle.length > fullText.length) {
    // 原文长度更长时仍可能因空白折叠后匹配（如引号内多出几个连续空格）。
    return _resolveNormalizedRange(flat, quote, readNormalized());
  }

  final hintFlatStart = _hintFlatStartOf(flat, quote);

  // 0. 原位 O(1) 快速校验：全文搜索前先核对原始提示位置（及上次锚定位置），
  // 常见编辑文末场景无需执行任何全文 indexOf 扫描。
  if (hintFlatStart != null &&
      _matchesVerifiedAt(
        fullText,
        start: hintFlatStart,
        needle: needle,
        quote: quote,
        hintFlatStart: hintFlatStart,
      )) {
    return (hintFlatStart, hintFlatStart + needle.length);
  }
  if (previousFlatStart != null &&
      previousFlatStart != hintFlatStart &&
      (quote.prefix.isNotEmpty || quote.suffix.isNotEmpty) &&
      _matchesVerifiedAt(
        fullText,
        start: previousFlatStart,
        needle: needle,
        quote: quote,
        hintFlatStart: hintFlatStart,
      )) {
    return (previousFlatStart, previousFlatStart + needle.length);
  }

  // 1. 精确全文匹配 + 前后上下文与位置提示打分（带充分佐证门槛，防止已删除引用
  // 误锚到无关短词或单词子串）。
  final exactMatches = <int>[];
  var searchFrom = 0;
  while (searchFrom <= fullText.length - needle.length) {
    final hit = fullText.indexOf(needle, searchFrom);
    if (hit < 0) break;
    exactMatches.add(hit);
    searchFrom = hit + 1;
  }

  if (exactMatches.isNotEmpty) {
    int? bestVerifiedStart;
    var bestVerifiedScore = -1;
    final candidates = <(int, int), int>{};
    final exactSet = <(int, int)>{};
    for (final start in exactMatches) {
      final end = start + needle.length;
      final range = (start, end);
      exactSet.add(range);
      if (!_hasSufficientEvidence(
        fullText,
        start: start,
        end: end,
        prefix: quote.prefix,
        suffix: quote.suffix,
        quote: quote,
        hintFlatStart: hintFlatStart,
        fullText: fullText,
        origStart: start,
        origEnd: end,
      )) {
        continue;
      }
      final score = _scoreCandidate(
        fullText,
        start: start,
        end: end,
        prefix: quote.prefix,
        suffix: quote.suffix,
        hintFlatStart: hintFlatStart,
      );
      candidates[range] = score + _kExactMatchBonus;
      if (_isExactMatchVerified(
            fullText,
            start: start,
            end: end,
            quote: quote,
            hintFlatStart: hintFlatStart,
          ) &&
          score > bestVerifiedScore) {
        bestVerifiedScore = score;
        bestVerifiedStart = start;
      }
    }
    // 只有前后文（无前后文时为精确位置提示）充分佐证精确命中时才直接返回；
    // 否则把空白折叠候选一并纳入比较，避免原段仅改空白而另一段成为唯一精确匹配时误锚。
    if (bestVerifiedStart != null) {
      return (bestVerifiedStart, bestVerifiedStart + needle.length);
    }

    final norm = readNormalized();
    for (final candidate in _normalizedCandidates(flat, quote, norm)) {
      final range = (candidate.origStart, candidate.origEnd);
      final score =
          candidate.score + (exactSet.contains(range) ? _kExactMatchBonus : 0);
      final prev = candidates[range];
      if (prev == null || score > prev) {
        candidates[range] = score;
      }
    }
    if (candidates.isEmpty) return null;
    (int, int)? bestRange;
    var bestScore = -1;
    for (final entry in candidates.entries) {
      if (entry.value > bestScore) {
        bestScore = entry.value;
        bestRange = entry.key;
      }
    }
    return bestRange;
  }

  // 2. 空白折叠兜底（容忍拆合段落或调整空格）。
  return _resolveNormalizedRange(flat, quote, readNormalized());
}

bool _matchesVerifiedAt(
  String fullText, {
  required int start,
  required String needle,
  required DiaryCommentQuote quote,
  required int? hintFlatStart,
}) {
  if (start < 0 || start + needle.length > fullText.length) return false;
  if (!fullText.startsWith(needle, start)) return false;
  return _isExactMatchVerified(
    fullText,
    start: start,
    end: start + needle.length,
    quote: quote,
    hintFlatStart: hintFlatStart,
  );
}

(int, int)? _resolveNormalizedRange(
  _FlatTextDocument flat,
  DiaryCommentQuote quote,
  _NormalizedFlatText norm,
) {
  final candidates = _normalizedCandidates(flat, quote, norm);
  if (candidates.isEmpty) return null;
  var best = candidates.first;
  for (var i = 1; i < candidates.length; i++) {
    if (candidates[i].score > best.score) {
      best = candidates[i];
    }
  }
  return best.origEnd > best.origStart ? (best.origStart, best.origEnd) : null;
}

List<({int origStart, int origEnd, int score})> _normalizedCandidates(
  _FlatTextDocument flat,
  DiaryCommentQuote quote,
  _NormalizedFlatText norm,
) {
  final needle = _collapseWhitespace(quote.text);
  if (needle.isEmpty || norm.text.isEmpty) return const [];
  final normPrefix = _collapseWhitespace(quote.prefix, keepTrailingSpace: true);
  final normSuffix = _collapseWhitespace(quote.suffix, keepLeadingSpace: true);
  final hintFlatStart = _hintFlatStartOf(flat, quote);

  final results = <({int origStart, int origEnd, int score})>[];
  var from = 0;
  while (from <= norm.text.length - needle.length) {
    final hit = norm.text.indexOf(needle, from);
    if (hit < 0) break;
    final origStart = norm.origStart[hit];
    final origEnd = norm.origEnd[hit + needle.length - 1];
    if (origEnd > origStart &&
        _hasSufficientEvidence(
          norm.text,
          start: hit,
          end: hit + needle.length,
          prefix: normPrefix,
          suffix: normSuffix,
          quote: quote,
          hintFlatStart: hintFlatStart,
          fullText: flat.fullText,
          origStart: origStart,
          origEnd: origEnd,
        )) {
      final score = _scoreCandidate(
        norm.text,
        start: hit,
        end: hit + needle.length,
        prefix: normPrefix,
        suffix: normSuffix,
        hintFlatStart: hintFlatStart,
        candidateOrigStart: origStart,
      );
      results.add((origStart: origStart, origEnd: origEnd, score: score));
    }
    from = hit + 1;
  }
  return results;
}

/// 判定候选命中是否具备足够上下文或位置佐证：防止原句删除后，短词被误锚到
/// 另一段无关句子或某个单词的内部子串（如把已删的 `red!` 误锚进 `hundred`）。
bool _hasSufficientEvidence(
  String haystack, {
  required int start,
  required int end,
  required String prefix,
  required String suffix,
  required DiaryCommentQuote quote,
  required int? hintFlatStart,
  required String fullText,
  required int origStart,
  required int origEnd,
}) {
  final hasContext = quote.prefix.isNotEmpty || quote.suffix.isNotEmpty;
  final hasHintMeta = quote.blockIndex != null && quote.startOffset != null;
  if (!hasContext && !hasHintMeta) return true;

  if (_breaksAsciiWordBoundary(
    fullText,
    origStart: origStart,
    origEnd: origEnd,
    quote: quote,
  )) {
    return false;
  }

  final prefixMatched = prefix.isEmpty
      ? 0
      : _prefixMatchLength(haystack, start, prefix);
  final suffixMatched = suffix.isEmpty
      ? 0
      : _suffixMatchLength(haystack, end, suffix);
  if (_hasNonWhitespaceInTail(prefix, prefixMatched) ||
      _hasNonWhitespaceInHead(suffix, suffixMatched)) {
    return true;
  }

  if (hintFlatStart != null && origStart == hintFlatStart) {
    return true;
  }

  if (_nonWhitespaceLength(quote.text) >= _kLongDistinctiveQuoteMinNonWs) {
    return true;
  }

  return false;
}

bool _breaksAsciiWordBoundary(
  String fullText, {
  required int origStart,
  required int origEnd,
  required DiaryCommentQuote quote,
}) {
  if (quote.text.isEmpty) return false;
  final startsWord = _isAsciiWordCodeUnit(quote.text.codeUnitAt(0));
  final endsWord = _isAsciiWordCodeUnit(
    quote.text.codeUnitAt(quote.text.length - 1),
  );
  final hadLeftWord =
      quote.prefix.isNotEmpty &&
      _isAsciiWordCodeUnit(quote.prefix.codeUnitAt(quote.prefix.length - 1));
  final hadRightWord =
      quote.suffix.isNotEmpty &&
      _isAsciiWordCodeUnit(quote.suffix.codeUnitAt(0));
  if (startsWord &&
      !hadLeftWord &&
      origStart > 0 &&
      _isAsciiWordCodeUnit(fullText.codeUnitAt(origStart - 1))) {
    return true;
  }
  if (endsWord &&
      !hadRightWord &&
      origEnd < fullText.length &&
      _isAsciiWordCodeUnit(fullText.codeUnitAt(origEnd))) {
    return true;
  }
  return false;
}

bool _isAsciiWordCodeUnit(int codeUnit) =>
    (codeUnit >= 0x30 && codeUnit <= 0x39) ||
    (codeUnit >= 0x41 && codeUnit <= 0x5A) ||
    (codeUnit >= 0x61 && codeUnit <= 0x7A);

bool _hasNonWhitespaceInTail(String text, int matchedLength) {
  for (var i = 0; i < matchedLength; i++) {
    if (!_isWhitespaceCodeUnit(text.codeUnitAt(text.length - 1 - i))) {
      return true;
    }
  }
  return false;
}

bool _hasNonWhitespaceInHead(String text, int matchedLength) {
  for (var i = 0; i < matchedLength; i++) {
    if (!_isWhitespaceCodeUnit(text.codeUnitAt(i))) {
      return true;
    }
  }
  return false;
}

int _nonWhitespaceLength(String text) {
  var count = 0;
  for (var i = 0; i < text.length; i++) {
    if (!_isWhitespaceCodeUnit(text.codeUnitAt(i))) count++;
  }
  return count;
}

bool _isExactMatchVerified(
  String fullText, {
  required int start,
  required int end,
  required DiaryCommentQuote quote,
  required int? hintFlatStart,
}) {
  final hasPrefix = quote.prefix.isNotEmpty;
  final hasSuffix = quote.suffix.isNotEmpty;
  if (!hasPrefix && !hasSuffix) {
    return hintFlatStart == null || start == hintFlatStart;
  }
  final prefixOk =
      !hasPrefix ||
      _prefixMatchLength(fullText, start, quote.prefix) == quote.prefix.length;
  final suffixOk =
      !hasSuffix ||
      _suffixMatchLength(fullText, end, quote.suffix) == quote.suffix.length;
  return prefixOk && suffixOk;
}

int _prefixMatchLength(String haystack, int start, String prefix) {
  final maxLen = math.min(prefix.length, start);
  var matched = 0;
  while (matched < maxLen &&
      haystack.codeUnitAt(start - 1 - matched) ==
          prefix.codeUnitAt(prefix.length - 1 - matched)) {
    matched++;
  }
  return matched;
}

int _suffixMatchLength(String haystack, int end, String suffix) {
  final maxLen = math.min(suffix.length, haystack.length - end);
  var matched = 0;
  while (matched < maxLen &&
      haystack.codeUnitAt(end + matched) == suffix.codeUnitAt(matched)) {
    matched++;
  }
  return matched;
}

int? _hintFlatStartOf(_FlatTextDocument flat, DiaryCommentQuote quote) {
  final blockIndex = quote.blockIndex;
  final startOffset = quote.startOffset;
  if (blockIndex == null ||
      startOffset == null ||
      blockIndex < 0 ||
      blockIndex >= flat.blocks.length) {
    return null;
  }
  final block = flat.blocks[blockIndex];
  return block.flatStart + startOffset.clamp(0, block.text.length);
}

int _scoreCandidate(
  String haystack, {
  required int start,
  required int end,
  required String prefix,
  required String suffix,
  required int? hintFlatStart,
  int? candidateOrigStart,
}) {
  var score = 0;
  if (prefix.isNotEmpty) {
    final matched = _prefixMatchLength(haystack, start, prefix);
    score += matched * 12;
    if (matched == prefix.length) score += 30;
  }
  if (suffix.isNotEmpty) {
    final matched = _suffixMatchLength(haystack, end, suffix);
    score += matched * 12;
    if (matched == suffix.length) score += 30;
  }
  if (hintFlatStart != null) {
    final pos = candidateOrigStart ?? start;
    final distance = (pos - hintFlatStart).abs();
    if (distance == 0) {
      score += 80;
    } else {
      score += math.max(0, 50 - distance ~/ 10);
    }
  }
  return score;
}

String _collapseWhitespace(
  String raw, {
  bool keepLeadingSpace = false,
  bool keepTrailingSpace = false,
}) {
  final collapsed = raw.replaceAll(RegExp(r'\s+'), ' ');
  var result = collapsed;
  if (!keepLeadingSpace) result = result.trimLeft();
  if (!keepTrailingSpace) result = result.trimRight();
  return result;
}

bool _isWhitespaceCodeUnit(int codeUnit) =>
    codeUnit == 0x20 ||
    codeUnit == 0x09 ||
    codeUnit == 0x0A ||
    codeUnit == 0x0D ||
    codeUnit == 0x00A0 ||
    codeUnit == 0x3000;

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
