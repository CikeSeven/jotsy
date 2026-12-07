import 'dart:math' as math;

import 'package:appflowy_editor/appflowy_editor.dart' as af;
import 'package:flutter/foundation.dart';

import '../../../core/database/diary_blocks/diary_blocks_schema.dart';
import '../controllers/diary_find_replace.dart';
import 'diary_find_query.dart';
import 'diary_toc.dart';

/// 正文查找命中在标题目录与全文比例刻度条上的聚合快照（#504）。
///
/// 职责边界：
/// - 纯数据与纯查询，不依赖 Flutter 布局或渲染树；
/// - 描述查找是否激活、各标题章节的命中数与首处匹配下标、首个标题之前的文首
///   命中，以及每处匹配在全文中的归一化位置 `0.0..1.0`（单调非递减）。
@immutable
class DiaryTocFindSummary {
  const DiaryTocFindSummary({
    required this.active,
    required this.totalMatches,
    required this.truncated,
    required this.currentMatchIndex,
    required this.leadingMatchCount,
    required this.leadingFirstMatchIndex,
    required this.sectionMatchCounts,
    required this.sectionFirstMatchIndices,
    required this.currentSectionIndex,
    required this.matchFractions,
  });

  static const DiaryTocFindSummary empty = DiaryTocFindSummary(
    active: false,
    totalMatches: 0,
    truncated: false,
    currentMatchIndex: -1,
    leadingMatchCount: 0,
    leadingFirstMatchIndex: -1,
    sectionMatchCounts: <int>[],
    sectionFirstMatchIndices: <int>[],
    currentSectionIndex: null,
    matchFractions: <double>[],
  );

  /// 查找打开且至少存在 1 处匹配。
  final bool active;
  final int totalMatches;

  /// 匹配数达到上限（[kDiaryFindMaxMatches]）时为 true，供刻度气泡拼出 `N+`。
  final bool truncated;

  /// 当前匹配在 `find.matches` 中的下标；无当前匹配时为 -1。
  final int currentMatchIndex;

  /// 落在第一个标题之前的匹配数与首处匹配下标（无标题或无命中时为 0 / -1）。
  final int leadingMatchCount;
  final int leadingFirstMatchIndex;

  /// 与 `headings` 等长：每个标题章节（含该标题本身，至下一标题前）的匹配数。
  final List<int> sectionMatchCounts;

  /// 与 `headings` 等长：每个标题章节首处匹配在 `find.matches` 中的下标（无命中 -1）。
  final List<int> sectionFirstMatchIndices;

  /// 当前匹配所属章节：
  /// - `null`：无当前匹配或文档无标题；
  /// - `-1`：当前匹配位于第一个标题之前（文首）；
  /// - `0..headings.length - 1`：对应标题章节下标。
  final int? currentSectionIndex;

  /// 与 `find.matches` 等长：每处匹配在全文加权长度中的归一化位置 `0.0..1.0`，
  /// 严格单调非递减（支持 O(log M) 二分查找最近匹配）。
  final List<double> matchFractions;

  bool get hasLeadingMatches => active && leadingMatchCount > 0;
  bool get isCurrentLeading => active && currentSectionIndex == -1;

  /// 当前匹配的归一化位置 `0.0..1.0`；无当前匹配时为 null。
  double? get currentMatchFraction {
    if (!active ||
        currentMatchIndex < 0 ||
        currentMatchIndex >= matchFractions.length) {
      return null;
    }
    return matchFractions[currentMatchIndex];
  }

  /// 第 [headingIndex] 个标题章节内的匹配数。
  int matchCountForHeading(int headingIndex) {
    if (!active ||
        headingIndex < 0 ||
        headingIndex >= sectionMatchCounts.length) {
      return 0;
    }
    return sectionMatchCounts[headingIndex];
  }

  /// 第 [headingIndex] 个标题章节首处匹配下标；无命中时返回 -1。
  int firstMatchForHeading(int headingIndex) {
    if (!active ||
        headingIndex < 0 ||
        headingIndex >= sectionFirstMatchIndices.length) {
      return -1;
    }
    return sectionFirstMatchIndices[headingIndex];
  }

  bool isCurrentHeading(int headingIndex) =>
      active && currentSectionIndex == headingIndex;

  /// 细条刻度覆盖的标题区间 `[startHeading, endHeading)` 内是否含匹配 / 含当前匹配。
  /// 细条按层级过滤或抽样压缩后，归并到该刻度下的深层标题命中也不会遗漏。
  ({bool hasMatch, bool isCurrent}) tickHighlightForRange(
    int startHeading,
    int endHeading,
  ) {
    if (!active || sectionMatchCounts.isEmpty) {
      return (hasMatch: false, isCurrent: false);
    }
    final lo = startHeading.clamp(0, sectionMatchCounts.length);
    final hi = endHeading.clamp(lo, sectionMatchCounts.length);
    var hasMatch = false;
    for (var i = lo; i < hi; i += 1) {
      if (sectionMatchCounts[i] > 0) {
        hasMatch = true;
        break;
      }
    }
    final curr = currentSectionIndex;
    final isCurrent = curr != null && curr >= lo && curr < hi;
    return (hasMatch: hasMatch, isCurrent: isCurrent);
  }

  /// O(log M) 二分查找归一化位置最接近 [fraction] 的匹配下标；无匹配时返回 -1。
  int nearestMatchIndexForFraction(double fraction) {
    final n = matchFractions.length;
    if (!active || n == 0) return -1;
    final target = fraction.clamp(0.0, 1.0);
    var lo = 0;
    var hi = n - 1;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (matchFractions[mid] < target) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    if (lo == 0) return 0;
    final prevDist = (target - matchFractions[lo - 1]).abs();
    final currDist = (matchFractions[lo] - target).abs();
    return prevDist <= currDist ? lo - 1 : lo;
  }

  DiaryTocFindSummary copyWithCurrent({
    required int currentMatchIndex,
    required int? currentSectionIndex,
  }) {
    return DiaryTocFindSummary(
      active: active,
      totalMatches: totalMatches,
      truncated: truncated,
      currentMatchIndex: currentMatchIndex,
      leadingMatchCount: leadingMatchCount,
      leadingFirstMatchIndex: leadingFirstMatchIndex,
      sectionMatchCounts: sectionMatchCounts,
      sectionFirstMatchIndices: sectionFirstMatchIndices,
      currentSectionIndex: currentSectionIndex,
      matchFractions: matchFractions,
    );
  }
}

/// 缓存最近一次扫描结果的查找位置追踪器：
/// - 仅切换当前匹配（上一个 / 下一个 / 点拖跳转）时，匹配列表实例不变，O(1) 更新；
/// - 匹配列表或标题列表变化时，单趟先序遍历文档计算各章节命中与加权位置，
///   时间复杂度 O(N + H + M)，零 `node.path` / `toPlainText()` 分配。
class DiaryTocFindTracker {
  af.Node? _cachedRoot;
  List<DiaryTocHeading>? _cachedHeadings;
  List<DiaryFindMatch>? _cachedMatches;
  bool _cachedTruncated = false;
  List<int> _cachedMatchSections = const <int>[];
  DiaryTocFindSummary _cachedSummary = DiaryTocFindSummary.empty;

  DiaryTocFindSummary update({
    required af.Node root,
    required List<DiaryTocHeading> headings,
    required DiaryFindReplace find,
  }) {
    if (!find.isOpen || find.matches.isEmpty) {
      reset();
      return DiaryTocFindSummary.empty;
    }
    return compute(
      root: root,
      headings: headings,
      matches: find.matches,
      currentIndex: find.currentIndex,
      truncated: find.truncated,
    );
  }

  /// 纯计算入口（供测试与无 `DiaryFindReplace` 场景直接调用）。
  DiaryTocFindSummary compute({
    required af.Node root,
    required List<DiaryTocHeading> headings,
    required List<DiaryFindMatch> matches,
    required int currentIndex,
    bool truncated = false,
  }) {
    if (matches.isEmpty) {
      reset();
      return DiaryTocFindSummary.empty;
    }

    final safeCurrent = currentIndex >= 0 && currentIndex < matches.length
        ? currentIndex
        : -1;

    if (identical(_cachedRoot, root) &&
        identical(_cachedHeadings, headings) &&
        identical(_cachedMatches, matches) &&
        _cachedTruncated == truncated) {
      if (_cachedSummary.currentMatchIndex == safeCurrent) {
        return _cachedSummary;
      }
      final currentSection = headings.isEmpty || safeCurrent < 0
          ? null
          : _cachedMatchSections[safeCurrent];
      _cachedSummary = _cachedSummary.copyWithCurrent(
        currentMatchIndex: safeCurrent,
        currentSectionIndex: currentSection,
      );
      return _cachedSummary;
    }

    final hasHeadings = headings.isNotEmpty;
    final headingIndexByNode = hasHeadings
        ? (Map<af.Node, int>.identity()..addEntries(
            List<MapEntry<af.Node, int>>.generate(
              headings.length,
              (i) => MapEntry<af.Node, int>(headings[i].node, i),
              growable: false,
            ),
          ))
        : null;

    final sectionCounts = hasHeadings
        ? List<int>.filled(headings.length, 0)
        : const <int>[];
    final sectionFirst = hasHeadings
        ? List<int>.filled(headings.length, -1)
        : const <int>[];
    final matchSections = List<int>.filled(matches.length, -1);
    final rawPositions = List<double>.filled(matches.length, 0.0);

    var leadingCount = 0;
    var leadingFirst = -1;
    var activeSection = -1;
    var matchCursor = 0;
    var cumWeight = 0.0;

    void recordMatch(int mIndex, double positionWeight, int section) {
      rawPositions[mIndex] = positionWeight;
      matchSections[mIndex] = section;
      if (!hasHeadings) return;
      if (section < 0) {
        if (leadingCount == 0) leadingFirst = mIndex;
        leadingCount += 1;
      } else if (section < sectionCounts.length) {
        if (sectionCounts[section] == 0) sectionFirst[section] = mIndex;
        sectionCounts[section] += 1;
      }
    }

    void visit(af.Node node) {
      if (headingIndexByNode != null) {
        final hIdx = headingIndexByNode[node];
        if (hIdx != null) {
          activeSection = hIdx;
        }
      }

      final textLen = node.delta?.length ?? 0;
      final weight = _estimatedNodeWeight(node, textLen);

      while (matchCursor < matches.length &&
          identical(matches[matchCursor].node, node)) {
        final match = matches[matchCursor];
        final rel = textLen > 0
            ? (((match.start + match.end) * 0.5) / textLen).clamp(0.0, 1.0)
            : 0.5;
        recordMatch(matchCursor, cumWeight + weight * rel, activeSection);
        matchCursor += 1;
      }

      cumWeight += weight;
      final children = node.children;
      for (var i = 0; i < children.length; i += 1) {
        visit(children[i]);
      }
    }

    final topBlocks = root.children;
    for (var i = 0; i < topBlocks.length; i += 1) {
      visit(topBlocks[i]);
    }

    // 兜底：若文档刚被异步修改导致个别旧匹配节点已摘除，归到文尾保证数组完整。
    while (matchCursor < matches.length) {
      recordMatch(matchCursor, cumWeight, activeSection);
      matchCursor += 1;
    }

    final totalWeight = math.max(1.0, cumWeight);
    final fractions = List<double>.filled(matches.length, 0.0);
    var prevFraction = 0.0;
    for (var i = 0; i < matches.length; i += 1) {
      final f = (rawPositions[i] / totalWeight).clamp(0.0, 1.0);
      final mono = f < prevFraction ? prevFraction : f;
      fractions[i] = mono;
      prevFraction = mono;
    }

    final currentSection = !hasHeadings || safeCurrent < 0
        ? null
        : matchSections[safeCurrent];

    _cachedRoot = root;
    _cachedHeadings = headings;
    _cachedMatches = matches;
    _cachedTruncated = truncated;
    _cachedMatchSections = matchSections;
    _cachedSummary = DiaryTocFindSummary(
      active: true,
      totalMatches: matches.length,
      truncated: truncated,
      currentMatchIndex: safeCurrent,
      leadingMatchCount: leadingCount,
      leadingFirstMatchIndex: leadingFirst,
      sectionMatchCounts: List<int>.unmodifiable(sectionCounts),
      sectionFirstMatchIndices: List<int>.unmodifiable(sectionFirst),
      currentSectionIndex: currentSection,
      matchFractions: List<double>.unmodifiable(fractions),
    );
    return _cachedSummary;
  }

  void reset() {
    _cachedRoot = null;
    _cachedHeadings = null;
    _cachedMatches = null;
    _cachedTruncated = false;
    _cachedMatchSections = const <int>[];
    _cachedSummary = DiaryTocFindSummary.empty;
  }
}

/// 估算单个正文块在页面中的相对视觉高度权重（纯 O(1)，不触发字符串拼接或排版）。
double _estimatedNodeWeight(af.Node node, int textLen) {
  switch (node.type) {
    case kDiaryBlockHeading:
      return 1.8 + textLen / 20.0;
    case kDiaryBlockImage:
    case kDiaryBlockVideo:
    case kDiaryBlockMindMap:
      return 6.0;
    case kDiaryBlockAudio:
    case kDiaryBlockAttachment:
    case kDiaryBlockLinkCard:
      return 2.5;
    case kDiaryBlockTable:
      return 2.0;
    case kDiaryBlockDivider:
      return 1.0;
    default:
      return 1.0 + textLen / 30.0;
  }
}

/// 右侧全文比例定位条上的一条聚合刻度（合并 [minStep] 像素桶内的密集命中，
/// 避免数千处匹配重复叠加导致过绘或糊成一整块）。
@immutable
class DiaryFindRailBand {
  const DiaryFindRailBand({required this.centerY, required this.count});

  /// 相对轨道顶部的纵坐标（`0..trackHeight`）。
  final double centerY;

  /// 落入该像素桶的匹配数（驱动刻度宽度，直观反映关键词密集热区）。
  final int count;
}

/// 将 [matchFractions] 聚合成轨道高 [trackHeight] 内的可视化刻度带。
/// 跳过 [excludeMatchIndex]（当前匹配由上层单独以主色加粗绘制，绝不被遮挡）。
List<DiaryFindRailBand> computeFindRailBands({
  required List<double> matchFractions,
  required double trackHeight,
  int excludeMatchIndex = -1,
  double minStep = 3.0,
}) {
  if (matchFractions.isEmpty || trackHeight <= 0 || minStep <= 0) {
    return const <DiaryFindRailBand>[];
  }
  final bucketCount = math.max(1, (trackHeight / minStep).floor());
  final bands = <DiaryFindRailBand>[];
  var currentBucket = -1;
  var bucketSumY = 0.0;
  var bucketHits = 0;

  void flush() {
    if (bucketHits <= 0) return;
    bands.add(
      DiaryFindRailBand(
        centerY: (bucketSumY / bucketHits).clamp(0.0, trackHeight),
        count: bucketHits,
      ),
    );
  }

  for (var i = 0; i < matchFractions.length; i += 1) {
    if (i == excludeMatchIndex) continue;
    final y = (matchFractions[i].clamp(0.0, 1.0)) * trackHeight;
    final bucket = ((y / trackHeight) * bucketCount).floor().clamp(
      0,
      bucketCount - 1,
    );
    if (bucket != currentBucket) {
      flush();
      currentBucket = bucket;
      bucketSumY = y;
      bucketHits = 1;
    } else {
      bucketSumY += y;
      bucketHits += 1;
    }
  }
  flush();
  return bands;
}
