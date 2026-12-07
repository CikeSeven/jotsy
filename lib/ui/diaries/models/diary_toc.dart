import 'dart:math' as math;

import 'package:appflowy_editor/appflowy_editor.dart' as af;
import 'package:flutter/widgets.dart';

import '../../../app/theme/app_breakpoints.dart';
import '../../../core/database/diary_blocks/diary_blocks_schema.dart';
import '../controllers/diary_editor_controller.dart';

/// 正文标题目录的一条目录项（#406）。
///
/// - [rawLevel] 是文档里原本的标题级别（1..6）；
/// - [level] 按文中实际出现的最高级归一到 0..2（最多三级，更深并入第三级）：
///   只用 H2 / H3 时，H2 为 0、H3 为 1。
@immutable
class DiaryTocHeading {
  const DiaryTocHeading({
    required this.node,
    required this.title,
    required this.rawLevel,
    required this.level,
    required this.index,
  });

  final af.Node node;
  final String title;
  final int rawLevel;
  final int level;
  final int index;
}

/// 从块文档前序提取所有非空标题（含收起的折叠块内部的标题），并按文中最高级
/// 归一到 0..2。空白标题直接跳过。
List<DiaryTocHeading> extractDiaryTocHeadings(af.Document document) {
  final rawNodes = <af.Node>[];
  final rawTitles = <String>[];
  final rawLevels = <int>[];
  var minLevel = 6;

  for (final node in walkDiaryEditorNodes(document)) {
    if (node.type != kDiaryBlockHeading) continue;
    final plain = node.delta?.toPlainText() ?? '';
    final normalizedTitle = _normalizeHeadingTitle(plain);
    if (normalizedTitle.isEmpty) continue;
    final raw = node.attributes[kDiaryBlockLevelKey];
    final level = (raw is num ? raw.toInt() : 1).clamp(1, 6);
    if (level < minLevel) minLevel = level;
    rawNodes.add(node);
    rawTitles.add(normalizedTitle);
    rawLevels.add(level);
  }

  if (rawNodes.isEmpty) return const <DiaryTocHeading>[];
  return List<DiaryTocHeading>.generate(rawNodes.length, (i) {
    return DiaryTocHeading(
      node: rawNodes[i],
      title: rawTitles[i],
      rawLevel: rawLevels[i],
      level: (rawLevels[i] - minLevel).clamp(0, 2),
      index: i,
    );
  }, growable: false);
}

final RegExp _whitespaceRun = RegExp(r'\s+');

String _normalizeHeadingTitle(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return '';
  if (!trimmed.contains('\n') &&
      !trimmed.contains('\r') &&
      !trimmed.contains('\t')) {
    return trimmed;
  }
  return trimmed.replaceAll(_whitespaceRun, ' ');
}

/// 标题目录在当前窗口尺寸下的形态（#406 §1）。
enum DiaryTocMode {
  /// 不显示（标题数 < 2，或非宽窗口常驻态下正文不足 1.5 屏）。
  hidden,

  /// 侧边刻度细条 + 点按 / 滑选 / 悬停弹出的浮动玻璃卡片。
  rail,

  /// 宽窗口右侧常驻透明目录栏（expanded ≥ 1024 且右侧留白 ≥ 232dp）。
  sidebar,
}

/// 细条上的一根刻度，指向完整目录里的 [headingIndex]。
@immutable
class DiaryTocTick {
  const DiaryTocTick({
    required this.headingIndex,
    required this.level,
    required this.centerY,
  });

  final int headingIndex;
  final int level;
  final double centerY;

  /// 非当前态长度（dp）：一级 9 · 二级 6 · 三级 4。
  double get restWidth => switch (level) {
    0 => 9.0,
    1 => 6.0,
    _ => 4.0,
  };
}

/// 浮动目录卡片在一次打开时的垂直位置、初始滚动偏移与形变原点。
@immutable
class DiaryTocCardPlacement {
  const DiaryTocCardPlacement({
    required this.top,
    required this.initialScrollOffset,
    required this.originLocalY,
  });

  final double top;
  final double initialScrollOffset;

  /// 相对卡片顶部的变换原点 Y（配合 X = cardWidth，从对应刻度长出与收回）。
  final double originLocalY;
}

/// 标题目录的完整纯几何计算结果（供细条、浮动卡片、常驻侧栏与测试共用）。
@immutable
class DiaryTocLayout {
  const DiaryTocLayout({
    required this.mode,
    required this.canPinSidebar,
    required this.placedOutsideColumn,
    required this.viewportSize,
    required this.topCover,
    required this.bottomAvoid,
    required this.bottomCardMargin,
    required this.columnRight,
    required this.rightSpace,
    required this.ticks,
    required this.pitch,
    required this.railTop,
    required this.railHeight,
    required this.railBoxLeft,
    required this.railRightEdge,
    required this.hitRect,
    required this.cardWidth,
    required this.cardLeft,
    required this.cardHeaderHeight,
    required this.cardExtraTopHeight,
    required this.cardRowHeight,
    required this.cardHeight,
    required this.cardMinTop,
    required this.cardMaxBottom,
    required this.cardScrollable,
    required this.sidebarLeft,
    required this.sidebarTop,
    required this.sidebarWidth,
    required this.sidebarMaxHeight,
    required this.sidebarHeaderHeight,
    required this.sidebarExtraTopHeight,
    required this.sidebarRowHeight,
    required this.headingCount,
  });

  /// 细条刻度基础常量（#406 §2）。
  static const double railBoxWidth = 16;
  static const double activeTickWidth = 13;
  static const double activeTickHeight = 2.5;
  static const double restTickHeight = 2.0;
  static const double tickRadius = 2.0;
  static const double defaultPitch = 10.0;
  static const double minPitch = 5.0;
  static const double maxRailHeightRatio = 0.42;
  static const double edgeRightInset = 3.0;
  static const double outsideColumnGap = 20.0;
  static const double minOutsideColumnSpace = 44.0;
  static const double minSidebarRightSpace = 232.0;
  static const double sidebarFixedWidth = 204.0;
  static const double cardBottomPadding = 8.0;
  static const double cardRadius = 22.0;

  final DiaryTocMode mode;
  final bool canPinSidebar;
  final bool placedOutsideColumn;
  final Size viewportSize;
  final double topCover;
  final double bottomAvoid;
  final double bottomCardMargin;
  final double columnRight;
  final double rightSpace;
  final List<DiaryTocTick> ticks;
  final double pitch;
  final double railTop;
  final double railHeight;
  final double railBoxLeft;
  final double railRightEdge;
  final Rect hitRect;
  final double cardWidth;
  final double cardLeft;
  final double cardHeaderHeight;
  final double cardExtraTopHeight;
  final double cardRowHeight;
  final double cardHeight;
  final double cardMinTop;
  final double cardMaxBottom;
  final bool cardScrollable;
  final double sidebarLeft;
  final double sidebarTop;
  final double sidebarWidth;
  final double sidebarMaxHeight;
  final double sidebarHeaderHeight;
  final double sidebarExtraTopHeight;
  final double sidebarRowHeight;
  final int headingCount;

  /// 根据视口尺寸、正文列宽、遮挡区与状态计算目录形态与全部几何。
  factory DiaryTocLayout.compute({
    required List<DiaryTocHeading> headings,
    required Size viewportSize,
    required double topCover,
    required double bottomAvoid,
    required double bottomCardMargin,
    required double? contentMaxWidth,
    double contentHorizontalPadding = 16,
    required bool embedded,
    required bool sidebarPinned,
    required bool longEnoughForRail,
    required bool editing,
    required double textScale,
    required bool isDesktop,
    bool hasLeadingFindMatches = false,
  }) {
    final w = viewportSize.width;
    final h = viewportSize.height;
    final scale = textScale.clamp(1.0, 2.2);
    final hasColumnGutter = contentMaxWidth != null && w > contentMaxWidth;
    final rightSpace = hasColumnGutter ? (w - contentMaxWidth) / 2 : 0.0;
    final columnRight = hasColumnGutter
        ? (w + contentMaxWidth) / 2
        : math.max(0.0, w - contentHorizontalPadding);

    final screenSize = AppBreakpoints.classOf(w);
    final isExpanded = screenSize == AppWindowClass.expanded;
    final canPinSidebar =
        isExpanded && !embedded && rightSpace >= minSidebarRightSpace;

    final DiaryTocMode mode;
    if (headings.length < 2) {
      mode = DiaryTocMode.hidden;
    } else if (canPinSidebar && sidebarPinned) {
      mode = DiaryTocMode.sidebar;
    } else if (longEnoughForRail || canPinSidebar) {
      // 宽窗口常驻态只看标题数；用户主动收起为细条后也保持可见，随时可再固定。
      mode = DiaryTocMode.rail;
    } else {
      mode = DiaryTocMode.hidden;
    }

    // ---- 细条水平位置 ----
    final placedOutsideColumn =
        screenSize != AppWindowClass.compact &&
        rightSpace >= minOutsideColumnSpace;
    final double railBoxLeft;
    final double railRightEdge;
    final double hitLeft;
    final double hitWidth;
    if (placedOutsideColumn) {
      railBoxLeft = math.min(
        columnRight + outsideColumnGap,
        math.max(0.0, w - railBoxWidth - 8.0),
      );
      railRightEdge = railBoxLeft + railBoxWidth;
      hitWidth = 36.0;
      hitLeft = (railBoxLeft - 10.0).clamp(0.0, math.max(0.0, w - hitWidth));
    } else {
      railRightEdge = math.max(railBoxWidth, w - edgeRightInset);
      railBoxLeft = railRightEdge - railBoxWidth;
      // 编辑页收窄触控区到 16dp 页边，避免抢行尾光标点按（#406 §5）。
      hitWidth = editing ? 16.0 : 26.0;
      hitLeft = math.max(0.0, w - hitWidth);
    }

    // ---- 细条纵向刻度（10→5dp → 仅前两级 → 极端超长抽样）----
    final availSpan = math.max(40.0, (h - bottomAvoid) - topCover);
    final maxRailHeight = math.max(24.0, availSpan * maxRailHeightRatio);
    final tickSource = _selectRailTicks(headings, maxRailHeight);
    final count = tickSource.length;
    final double pitch = count == 0
        ? defaultPitch
        : (count * defaultPitch <= maxRailHeight
              ? defaultPitch
              : (maxRailHeight / count).clamp(minPitch, defaultPitch));
    final railHeight = count * pitch;
    final railCenterY = (topCover + (h - bottomAvoid)) / 2;
    final minRailTop = topCover + 12.0;
    final maxRailTop = math.max(minRailTop, h - bottomAvoid - railHeight);
    final railTop = (railCenterY - railHeight / 2).clamp(
      minRailTop,
      maxRailTop,
    );
    final ticks = List<DiaryTocTick>.generate(count, (i) {
      final heading = tickSource[i];
      return DiaryTocTick(
        headingIndex: heading.index,
        level: heading.level,
        centerY: railTop + (i + 0.5) * pitch,
      );
    }, growable: false);

    final hitTop = (railTop - 18.0).clamp(topCover, h);
    final hitBottom = (railTop + railHeight + 18.0).clamp(hitTop, h);
    final hitRect = Rect.fromLTRB(
      hitLeft,
      hitTop,
      hitLeft + hitWidth,
      hitBottom,
    );

    // ---- 浮动目录卡片几何 ----
    final scaledWidth = (256.0 * (1.0 + (scale - 1.0) * 0.25)).clamp(
      240.0,
      288.0,
    );
    final maxAllowedWidth = math.max(180.0, w - 72.0);
    final cardWidth = math.min(scaledWidth, maxAllowedWidth);
    final cardHeaderHeight = (48.0 * scale).roundToDouble().clamp(48.0, 72.0);
    final cardExtraTopHeight = hasLeadingFindMatches
        ? (36.0 * scale).roundToDouble().clamp(36.0, 52.0)
        : 0.0;
    final cardRowHeight = (40.0 * scale).roundToDouble().clamp(40.0, 68.0);
    final cardContentHeight =
        cardHeaderHeight +
        cardExtraTopHeight +
        headings.length * cardRowHeight +
        cardBottomPadding;
    final cardMinTop = topCover + (isDesktop ? 12.0 : 8.0);
    final cardMaxBottom = h - math.max(16.0, bottomCardMargin);
    final minCardHeight =
        cardHeaderHeight +
        cardExtraTopHeight +
        cardRowHeight +
        cardBottomPadding;
    final maxCardHeight = math.max(minCardHeight, cardMaxBottom - cardMinTop);
    final cardHeight = math.min(cardContentHeight, maxCardHeight);
    final cardScrollable = cardContentHeight > maxCardHeight + 0.5;
    final double cardLeft = placedOutsideColumn
        ? (railRightEdge + 8.0 - cardWidth).clamp(
            8.0,
            math.max(8.0, w - 8.0 - cardWidth),
          )
        : (w - 8.0 - cardWidth).clamp(8.0, math.max(8.0, w - 8.0 - cardWidth));

    // ---- 宽窗口常驻目录栏几何 ----
    final sidebarLeft = math.min(
      columnRight + 40.0,
      math.max(12.0, w - sidebarFixedWidth - 12.0),
    );
    final sidebarTop = topCover + 36.0;
    final sidebarMaxHeight = math.max(120.0, h - sidebarTop - 24.0);
    final sidebarHeaderHeight = (36.0 * scale).roundToDouble().clamp(
      36.0,
      56.0,
    );
    final sidebarExtraTopHeight = hasLeadingFindMatches
        ? (34.0 * scale).roundToDouble().clamp(34.0, 50.0)
        : 0.0;
    final sidebarRowHeight = (36.0 * scale).roundToDouble().clamp(36.0, 60.0);

    return DiaryTocLayout(
      mode: mode,
      canPinSidebar: canPinSidebar,
      placedOutsideColumn: placedOutsideColumn,
      viewportSize: viewportSize,
      topCover: topCover,
      bottomAvoid: bottomAvoid,
      bottomCardMargin: bottomCardMargin,
      columnRight: columnRight,
      rightSpace: rightSpace,
      ticks: ticks,
      pitch: pitch,
      railTop: railTop,
      railHeight: railHeight,
      railBoxLeft: railBoxLeft,
      railRightEdge: railRightEdge,
      hitRect: hitRect,
      cardWidth: cardWidth,
      cardLeft: cardLeft,
      cardHeaderHeight: cardHeaderHeight,
      cardExtraTopHeight: cardExtraTopHeight,
      cardRowHeight: cardRowHeight,
      cardHeight: cardHeight,
      cardMinTop: cardMinTop,
      cardMaxBottom: cardMaxBottom,
      cardScrollable: cardScrollable,
      sidebarLeft: sidebarLeft,
      sidebarTop: sidebarTop,
      sidebarWidth: sidebarFixedWidth,
      sidebarMaxHeight: sidebarMaxHeight,
      sidebarHeaderHeight: sidebarHeaderHeight,
      sidebarExtraTopHeight: sidebarExtraTopHeight,
      sidebarRowHeight: sidebarRowHeight,
      headingCount: headings.length,
    );
  }

  /// 完整标题列表里第 [headingIndex] 项在细条上对应的刻度下标（过滤或抽样后
  /// 取最近的一根，保证当前段高亮与收回原点永不越界）。
  int tickIndexForHeading(int headingIndex) {
    if (ticks.isEmpty || headingIndex < 0) return -1;
    var lo = 0;
    var hi = ticks.length - 1;
    var best = 0;
    while (lo <= hi) {
      final mid = (lo + hi) >> 1;
      final idx = ticks[mid].headingIndex;
      if (idx == headingIndex) return mid;
      if (idx < headingIndex) {
        best = mid;
        lo = mid + 1;
      } else {
        hi = mid - 1;
      }
    }
    return best;
  }

  /// 第 [headingIndex] 项在细条上的中心纵坐标（相对覆盖层顶部）。
  double tickCenterYForHeading(int headingIndex) {
    if (ticks.isEmpty) return railTop + railHeight / 2;
    final tickIdx = tickIndexForHeading(headingIndex);
    if (tickIdx < 0) return ticks.first.centerY;
    return ticks[tickIdx].centerY;
  }

  /// 细条区域内纵向坐标 [localY] 对应的标题下标。
  int headingIndexForRailY(double localY) {
    if (ticks.isEmpty) return -1;
    final index = ((localY - railTop) / pitch).floor().clamp(
      0,
      ticks.length - 1,
    );
    return ticks[index].headingIndex;
  }

  /// 列表可视区高度（卡片总高减去表头、文首命中条与底部留白）。
  double get cardListViewportHeight => math.max(
    0.0,
    cardHeight - cardHeaderHeight - cardExtraTopHeight - cardBottomPadding,
  );

  /// 打开卡片时，非超高卡片把 [anchorHeadingIndex]（被按刻度）对准手指；
  /// 超高可滚动卡片优先把 [scrollToHeadingIndex]（常驻/悬停时为当前阅读行，
  /// 滑选时为被按行）滚进视野中部（#406 §3）。
  DiaryTocCardPlacement placementForHeading(
    int anchorHeadingIndex, {
    int? scrollToHeadingIndex,
  }) {
    final safeAnchor = headingCount == 0
        ? 0
        : anchorHeadingIndex.clamp(0, headingCount - 1);
    final safeScroll = headingCount == 0
        ? 0
        : (scrollToHeadingIndex ?? safeAnchor).clamp(0, headingCount - 1);
    final tickY = tickCenterYForHeading(safeAnchor);

    final double top;
    final double initialScrollOffset;
    if (!cardScrollable) {
      final ideal =
          tickY -
          (cardHeaderHeight +
              cardExtraTopHeight +
              (safeAnchor + 0.5) * cardRowHeight);
      final maxTop = math.max(cardMinTop, cardMaxBottom - cardHeight);
      top = ideal.clamp(cardMinTop, maxTop);
      initialScrollOffset = 0;
    } else {
      top = cardMinTop;
      final viewport = cardListViewportHeight;
      final maxScroll = math.max(0.0, headingCount * cardRowHeight - viewport);
      initialScrollOffset = ((safeScroll + 0.5) * cardRowHeight - viewport / 2)
          .clamp(0.0, maxScroll);
    }

    final originLocalY = (tickY - top)
        .clamp(16.0, math.max(16.0, cardHeight - 16.0))
        .toDouble();
    return DiaryTocCardPlacement(
      top: top,
      initialScrollOffset: initialScrollOffset,
      originLocalY: originLocalY,
    );
  }

  /// 收回卡片时朝目标标题 [targetHeadingIndex] 对应刻度的变换原点 Y。
  double originLocalYForTarget(int targetHeadingIndex, double cardTop) {
    final tickY = tickCenterYForHeading(targetHeadingIndex);
    return (tickY - cardTop).clamp(16.0, math.max(16.0, cardHeight - 16.0));
  }
}

/// 决定细条上绘制哪些标题刻度（#406 §2）：
/// 1. 优先全量；
/// 2. 压到 minPitch (5dp) 仍超过可用高度时，仅保留前两级（level <= 1）；
/// 3. 极端超长日记（例如上百个一级标题）仍超限时均匀抽样并保留首尾。
List<DiaryTocHeading> _selectRailTicks(
  List<DiaryTocHeading> headings,
  double maxRailHeight,
) {
  if (headings.isEmpty) return const <DiaryTocHeading>[];
  final maxTicks = math.max(
    2,
    (maxRailHeight / DiaryTocLayout.minPitch).floor(),
  );
  if (headings.length <= maxTicks) return headings;

  final topTwoLevels = <DiaryTocHeading>[
    for (final h in headings)
      if (h.level <= 1) h,
  ];
  final candidates = topTwoLevels.length >= 2 ? topTwoLevels : headings;
  if (candidates.length <= maxTicks) return candidates;

  // 均匀抽样到 maxTicks，确保首尾都在且严格递增。
  return List<DiaryTocHeading>.generate(maxTicks, (i) {
    final sourceIndex = ((i * (candidates.length - 1)) / (maxTicks - 1))
        .round()
        .clamp(0, candidates.length - 1);
    return candidates[sourceIndex];
  }, growable: false);
}

/// 二分查找当前所处的标题下标（O(log H)，零对象分配）：
/// - [offsets] 为各标题顶部在文档中的递增坐标；
/// - [thresholdY] 为判定线（当前滚动量 + 浮岛下缘 + 28dp）；
/// - [atBottom] 滚到底端时直接取最后一个标题；
/// - 尚未滚过第一个标题时返回 -1。
int activeHeadingIndexForOffsets(
  List<double> offsets,
  double thresholdY, {
  required bool atBottom,
}) {
  final n = offsets.length;
  if (n == 0) return -1;
  if (atBottom) return n - 1;
  if (offsets[0] > thresholdY) return -1;
  var lo = 0;
  var hi = n - 1;
  var ans = 0;
  while (lo <= hi) {
    final mid = (lo + hi) >> 1;
    if (offsets[mid] <= thresholdY) {
      ans = mid;
      lo = mid + 1;
    } else {
      hi = mid - 1;
    }
  }
  return ans;
}
