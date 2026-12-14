import 'dart:math' as math;

import '../widgets/diary_editor/diary_editor.dart';

/// 阅读式编辑页虚拟列表（`ScrollablePositionedList`）此刻的滚动概况：
/// 标题目录（当前章节、进度百分比、是否显示细条）、页面顶端的阅读进度线
/// 与“回到顶部”按钮共用同一份口径（#539）。
///
/// - [first] / [last]：与视口相交的第一项与最后一项；
/// - [atTop] / [atBottom]：已贴着页头顶端 / 页尾底端；
/// - [progress]：阅读进度 0..1（不可滚动时为 1，与预览页进度线口径一致）；
/// - [scrolledScreens]：离顶端约几屏，读不出时（列表在远处重新锚定、上方
///   还没排布）为 [double.infinity]——那时一定已离开顶端很远；
/// - [longerThanOneAndHalfScreens]：整页超过 1.5 屏（目录细条的门槛）。
typedef DiaryEditorScrollMetrics = ({
  DiaryEditorVisibleItem first,
  DiaryEditorVisibleItem last,
  bool atTop,
  bool atBottom,
  double progress,
  double scrolledScreens,
  bool longerThanOneAndHalfScreens,
});

/// 读 [handle] 此刻的滚动概况；列表没挂上或还没有可见项时为 null（调用方
/// 保留上一次的值，避免旋转 / 缩放窗口时闪动）。纯读取，无副作用。
///
/// 为什么不能直接用像素：虚拟列表的滚动位置相对锚定的那一项，远距离跳转
/// 后上方的项还没排布，`minScrollExtent` / `maxScrollExtent` 可能是无穷大；
/// 两端都有限时才按像素精确计算，否则按可见项的下标与露出的比例估算。
DiaryEditorScrollMetrics? readDiaryEditorScrollMetrics(
  DiaryEditorScrollHandle handle,
) {
  if (!handle.isAttached) return null;
  final items = handle.visibleItems;
  final totalItems = handle.itemCount;
  if (items.isEmpty || totalItems <= 0) return null;

  DiaryEditorVisibleItem? firstVis;
  DiaryEditorVisibleItem? lastVis;
  for (final item in items) {
    if (item.trailingEdge > 0 &&
        (firstVis == null || item.index < firstVis.index)) {
      firstVis = item;
    }
    if (item.leadingEdge < 1 &&
        (lastVis == null || item.index > lastVis.index)) {
      lastVis = item;
    }
  }
  firstVis ??= items.first;
  lastVis ??= items.last;

  final pos = handle.scrollPosition;
  final atTop = firstVis.index == 0 && firstVis.leadingEdge >= -0.005;
  final atBottom =
      lastVis.index == totalItems - 1 &&
      lastVis.trailingEdge <= 1.005 &&
      !atTop;
  final exact =
      pos != null &&
      pos.hasPixels &&
      pos.hasContentDimensions &&
      pos.viewportDimension > 0 &&
      pos.minScrollExtent.isFinite &&
      pos.maxScrollExtent.isFinite;

  // 正文是否超过 1.5 屏：两端边界都落定时按像素算；任一端在缓存区外（边界
  // 为无限）时必超 1.5 屏。
  final bool longEnough;
  if (exact) {
    longEnough =
        (pos.maxScrollExtent - pos.minScrollExtent) >
        pos.viewportDimension * 0.5;
  } else if (firstVis.index == 0 && lastVis.index == totalItems - 1) {
    longEnough = (lastVis.trailingEdge - firstVis.leadingEdge) > 1.5;
  } else {
    longEnough = true;
  }

  final double progress;
  // 整篇日记一屏就能放下（滚动范围为零）时进度应为满格 1.0，与预览页
  // DiaryReadingScrollSource.controller 保持一致；须在 atTop 之前判断，
  // 否则不可滚动日记会因位于顶端而始终返回 0。
  final nonScrollable = exact
      ? (pos.maxScrollExtent - pos.minScrollExtent) <= 0
      : atTop && lastVis.index == totalItems - 1 && lastVis.trailingEdge <= 1.0;
  if (nonScrollable) {
    progress = 1.0;
  } else if (atTop) {
    progress = 0.0;
  } else if (atBottom) {
    progress = 1.0;
  } else if (exact) {
    final span = pos.maxScrollExtent - pos.minScrollExtent;
    progress = ((pos.pixels - pos.minScrollExtent) / span).clamp(0.0, 1.0);
  } else {
    final firstSpan = math.max(
      0.001,
      firstVis.trailingEdge - firstVis.leadingEdge,
    );
    final topFrac =
        firstVis.index + (-firstVis.leadingEdge / firstSpan).clamp(0.0, 1.0);
    final lastSpan = math.max(
      0.001,
      lastVis.trailingEdge - lastVis.leadingEdge,
    );
    final bottomFrac =
        lastVis.index +
        ((1.0 - lastVis.leadingEdge) / lastSpan).clamp(0.0, 1.0);
    final visibleSpan = math.max(1.0, bottomFrac - topFrac);
    final denom = math.max(1.0, totalItems - visibleSpan);
    progress = (topFrac / denom).clamp(0.0, 1.0);
  }

  // 离顶端几屏：像素可信时精确计算；页头（第 0 项）还在视口里时按它露出
  // 的比例；否则远离顶端。
  final double scrolledScreens;
  if (atTop) {
    scrolledScreens = 0;
  } else if (exact) {
    scrolledScreens =
        (pos.pixels - pos.minScrollExtent) / pos.viewportDimension;
  } else if (firstVis.index == 0) {
    scrolledScreens = math.max(0.0, -firstVis.leadingEdge);
  } else {
    scrolledScreens = double.infinity;
  }

  return (
    first: firstVis,
    last: lastVis,
    atTop: atTop,
    atBottom: atBottom,
    progress: progress,
    scrolledScreens: scrolledScreens,
    longerThanOneAndHalfScreens: longEnough,
  );
}
