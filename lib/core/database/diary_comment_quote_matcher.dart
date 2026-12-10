/// 日记引用评论的正文平铺文本锚点重定位纯算法。
///
/// - 输入：按文档先序排列的文字块平铺视图（[DiaryQuoteFlatText]）与一条
///   [DiaryCommentQuote]；
/// - 输出：引用在平铺文本中的 UTF-16 半开区间 `(start, end)`，无法定位时
///   返回 null；
/// - 无副作用，不依赖 Flutter / 编辑器包，供编辑器正文渲染
///   （`diary_comment_quote_anchor.dart`）与多格式导出标注
///   （`diary_export_quotes.dart`）共用，确保应用内与导出文件定位口径一致。
library;

import 'dart:math' as math;

import 'package:meta/meta.dart';

import 'diary_comment_quote.dart';

/// 单个文字块在平铺文本中的切片。
@immutable
class DiaryQuoteFlatBlock {
  const DiaryQuoteFlatBlock({
    required this.index,
    required this.text,
    required this.flatStart,
    required this.flatEnd,
  });

  final int index;
  final String text;
  final int flatStart;
  final int flatEnd;
}

/// 文档全部文字块的先序平铺视图（块间以单个 `\n` 连接）。
@immutable
class DiaryQuoteFlatText {
  const DiaryQuoteFlatText({required this.blocks, required this.fullText});

  /// 从先序文字块纯文本序列构造平铺视图（块间以单个 `\n` 连接）。
  factory DiaryQuoteFlatText.fromTexts(Iterable<String> texts) {
    final blocks = <DiaryQuoteFlatBlock>[];
    final buffer = StringBuffer();
    var offset = 0;
    for (final plain in texts) {
      if (blocks.isNotEmpty) {
        buffer.write('\n');
        offset += 1;
      }
      final start = offset;
      final end = start + plain.length;
      blocks.add(
        DiaryQuoteFlatBlock(
          index: blocks.length,
          text: plain,
          flatStart: start,
          flatEnd: end,
        ),
      );
      buffer.write(plain);
      offset = end;
    }
    return DiaryQuoteFlatText(
      blocks: List<DiaryQuoteFlatBlock>.unmodifiable(blocks),
      fullText: buffer.toString(),
    );
  }

  final List<DiaryQuoteFlatBlock> blocks;
  final String fullText;

  /// 查询平铺偏移 [flatOffset] 所在的文字块序号与块内偏移。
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
}

/// 空白折叠后的平铺文本与其到原文 UTF-16 偏移的映射，用于正文中增删空格或
/// 拆合换行后的兜底匹配。
class DiaryQuoteNormalizedText {
  const DiaryQuoteNormalizedText({
    required this.text,
    required this.origStart,
    required this.origEnd,
  });

  final String text;
  final List<int> origStart;
  final List<int> origEnd;

  factory DiaryQuoteNormalizedText.from(String source) {
    final buf = StringBuffer();
    final starts = <int>[];
    final ends = <int>[];
    var i = 0;
    while (i < source.length) {
      if (isDiaryQuoteWhitespaceCodeUnit(source.codeUnitAt(i))) {
        final runStart = i;
        while (i < source.length &&
            isDiaryQuoteWhitespaceCodeUnit(source.codeUnitAt(i))) {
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
    return DiaryQuoteNormalizedText(
      text: buf.toString(),
      origStart: starts,
      origEnd: ends,
    );
  }
}

/// 空白码元判定（空格、制表符、换行、不间断空格与全角空格）。
bool isDiaryQuoteWhitespaceCodeUnit(int codeUnit) =>
    codeUnit == 0x20 ||
    codeUnit == 0x09 ||
    codeUnit == 0x0A ||
    codeUnit == 0x0D ||
    codeUnit == 0x00A0 ||
    codeUnit == 0x3000;

const int _kExactMatchBonus = 18;
const int _kLongDistinctiveQuoteMinNonWs = 16;

/// 将一条 [quote] 在平铺文本 [flat] 中重定位为 UTF-16 半开区间 `(start, end)`。
///
/// 匹配顺序：
/// 0. 原位 O(1) 快速校验（位置提示与可选的 [previousFlatStart]）；
/// 1. 精确全文匹配 + 前后上下文与位置提示打分（带充分佐证门槛与 ASCII 词边界
///    防护，避免原句被删后误锚进无关短词或单词子串）；
/// 2. 空白折叠兜底（容忍拆合段落或调整空白）。
(int, int)? resolveDiaryQuoteFlatRange(
  DiaryQuoteFlatText flat,
  DiaryCommentQuote quote, {
  int? previousFlatStart,
  required DiaryQuoteNormalizedText Function() readNormalized,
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
  DiaryQuoteFlatText flat,
  DiaryCommentQuote quote,
  DiaryQuoteNormalizedText norm,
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
  DiaryQuoteFlatText flat,
  DiaryCommentQuote quote,
  DiaryQuoteNormalizedText norm,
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
    if (!isDiaryQuoteWhitespaceCodeUnit(text.codeUnitAt(text.length - 1 - i))) {
      return true;
    }
  }
  return false;
}

bool _hasNonWhitespaceInHead(String text, int matchedLength) {
  for (var i = 0; i < matchedLength; i++) {
    if (!isDiaryQuoteWhitespaceCodeUnit(text.codeUnitAt(i))) {
      return true;
    }
  }
  return false;
}

int _nonWhitespaceLength(String text) {
  var count = 0;
  for (var i = 0; i < text.length; i++) {
    if (!isDiaryQuoteWhitespaceCodeUnit(text.codeUnitAt(i))) count++;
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

int? _hintFlatStartOf(DiaryQuoteFlatText flat, DiaryCommentQuote quote) {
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
