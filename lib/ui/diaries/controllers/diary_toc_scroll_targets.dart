import 'dart:async';
import 'dart:math' as math;

import 'package:appflowy_editor/appflowy_editor.dart' as af;
import 'package:flutter/widgets.dart';

import '../../../app/theme/expressive_motion.dart';
import '../models/diary_toc.dart';
import '../widgets/diary_editor/diary_editor.dart';
import '../widgets/diary_editor/diary_node_path_cache.dart';
import '../widgets/diary_editor/diary_sliver_page.dart';
import 'diary_editor_controller.dart';
import 'diary_toggle_state.dart';

/// 目录滚动状态快照：当前段落下标、阅读进度百分比（0..100）、正文是否超过 1.5 屏。
typedef DiaryTocMetrics = ({
  int activeIndex,
  int progressPercent,
  bool longEnoughForRail,
});

/// 标题目录与底层滚动容器（预览页 `CustomScrollView` / 编辑页虚拟列表）的桥接接口。
///
/// 职责：
/// - 在滚动帧以 O(log H) 计算当前段落、阅读进度与是否超 1.5 屏；
/// - 响应目录跳转（自动展开收起的折叠块、远距离预跳 + 临界阻尼弹簧滚完最后一屏、
///   绝不移动编辑器光标或弹出键盘）。
abstract class DiaryTocScrollTarget {
  /// 滚动位置变化时发出通知的监听对象。
  Listenable get scrollListenable;

  /// 目录标题列表变化时重建内部索引缓存。
  void onHeadingsChanged(List<DiaryTocHeading> headings);

  /// 布局尺寸或折叠状态变化时标记测量缓存失效。
  void invalidateMeasurement();

  /// 计算此刻的当前标题、进度与篇幅阈值；滚动视图尚未完成布局或过渡中暂时不可读时
  /// 返回 null，保留上一次有效值避免旋转 / 缩放窗口时目录闪隐。
  DiaryTocMetrics? computeMetrics({required double topCoverInViewport});

  /// 滚动到目标标题 [heading]；返回 true 表示顺利到达（未被打断），可触发微光。
  Future<bool> scrollToHeading(
    DiaryTocHeading heading, {
    required double topCoverInViewport,
    required bool isDesktop,
    required bool reduced,
    required bool Function() isCancelled,
  });

  /// 用户手动拖动或滚轮时调用，用于阻止被打断的跳转误触发落点微光。
  void notifyUserInteraction();

  void dispose();
}

/// 预览页（`CustomScrollView` + `DiaryInlinePage`）的目录滚动桥接。
///
/// 性能策略：
/// - 标题文档坐标（[_visibleDocTops]）按 `maxScrollExtent` 与视口高度缓存；
/// - 滚动帧零 `findRenderObject` / `localToGlobal`，仅做 O(log H) 二分查找；
/// - 折叠块内尚未展开的标题不进入可见缓存，滚动经过时不会误判当前段；点按
///   该标题时先以 [expandDiaryToggleViewsAbove] 就地展开（只改本地显示，不写
///   文档），等一帧重测后再平滑落位。
class DiaryPreviewTocScrollTarget extends DiaryTocScrollTarget {
  DiaryPreviewTocScrollTarget({required this.scrollController});

  final ScrollController scrollController;

  List<DiaryTocHeading> _headings = const <DiaryTocHeading>[];
  List<int> _headingBlockIndices = const <int>[];
  List<double> _visibleDocTops = const <double>[];
  List<int> _visibleHeadingIndices = const <int>[];
  double _measuredMaxExtent = double.nan;
  double _measuredViewport = double.nan;
  bool _cacheDirty = true;
  bool _remeasureScheduled = false;
  bool _userInterrupted = false;
  bool _disposed = false;

  static const double _thresholdOffset = 28.0;

  @override
  Listenable get scrollListenable => scrollController;

  @override
  void onHeadingsChanged(List<DiaryTocHeading> headings) {
    _headings = headings;
    _headingBlockIndices = <int>[
      for (final h in headings) fastTopLevelIndex(h.node),
    ];
    _cacheDirty = true;
  }

  @override
  void invalidateMeasurement() {
    _cacheDirty = true;
  }

  @override
  void notifyUserInteraction() {
    _userInterrupted = true;
  }

  @override
  DiaryTocMetrics? computeMetrics({required double topCoverInViewport}) {
    if (!scrollController.hasClients ||
        scrollController.positions.length != 1) {
      return null;
    }
    final pos = scrollController.position;
    if (!pos.hasPixels || !pos.hasContentDimensions) {
      return null;
    }

    final maxExtent = pos.maxScrollExtent;
    final viewport = pos.viewportDimension;
    final bridge = diarySliverPageBridgeOf(scrollController);
    if (bridge != null && bridge.isAttached) {
      return _computeVirtualizedMetrics(
        pos,
        bridge,
        topCoverInViewport: topCoverInViewport,
      );
    }
    final extentChanged =
        !_measuredMaxExtent.isFinite ||
        !_measuredViewport.isFinite ||
        (maxExtent - _measuredMaxExtent).abs() > 1.0 ||
        (viewport - _measuredViewport).abs() > 1.0;

    if (_cacheDirty || extentChanged) {
      _measureNow(pos);
    }

    // 窗口跨 752dp 宽屏阈值时 DiaryInlinePage 可能重建，外层 SizedBox 首帧暂为
    // 1px（maxScrollExtent 瞬时为 0），而内部标题要么尚未完成挂载（_cacheDirty 为
    // true）要么实际坐标已远超视口底缘。仅在这类过渡帧跳过更新，避免细条闪烁或已打开
    // 的卡片被误关；若所有标题均因位于已收起的折叠块内而不可见（_cacheDirty 为
    // false），则正常回落更新指标。
    final maxDocTop = _visibleDocTops.isEmpty ? 0.0 : _visibleDocTops.last;
    if (viewport > 0 &&
        maxExtent <= 1.0 &&
        ((_cacheDirty && _visibleDocTops.isEmpty && _headings.isNotEmpty) ||
            maxDocTop > viewport + 50.0)) {
      return null;
    }

    final pixels = pos.pixels;
    final longEnough = viewport > 0 && maxExtent > viewport * 0.5;
    final progress = maxExtent <= 0
        ? (pixels > 0 ? 1.0 : 0.0)
        : (pixels / maxExtent).clamp(0.0, 1.0);
    final percent = (progress * 100).round().clamp(0, 100);
    final atBottom = maxExtent > 0 && pixels >= maxExtent - 2.0;

    final int activeIndex;
    if (_visibleDocTops.isEmpty) {
      activeIndex = -1;
    } else {
      final thresholdDocY = pixels + topCoverInViewport + _thresholdOffset;
      final visIdx = activeHeadingIndexForOffsets(
        _visibleDocTops,
        thresholdDocY,
        atBottom: atBottom,
      );
      activeIndex = visIdx < 0 ? -1 : _visibleHeadingIndices[visIdx];
    }

    return (
      activeIndex: activeIndex,
      progressPercent: percent,
      longEnoughForRail: longEnough,
    );
  }

  /// 虚拟化预览页（`DiarySliverPageBuilder`）的 O(log H + 可见标题数) 指标计算：
  /// 未挂载标题按其顶层块下标与当前已挂载块区间直接判定在视口上方/下方，仅对
  /// 落在已挂载区间内的少量标题做几何测量，零全量扫描、零未挂载重测循环。
  DiaryTocMetrics? _computeVirtualizedMetrics(
    ScrollPosition pos,
    DiarySliverPageBridge bridge, {
    required double topCoverInViewport,
  }) {
    final minExtent = pos.minScrollExtent;
    final maxExtent = pos.maxScrollExtent;
    final span = maxExtent - minExtent;
    final viewport = pos.viewportDimension;
    final pixels = pos.pixels;
    final scrolled = pixels - minExtent;
    final longEnough = viewport > 0 && span > viewport * 0.5;
    final progress = span <= 0
        ? (scrolled > 0 ? 1.0 : 0.0)
        : (scrolled / span).clamp(0.0, 1.0);
    final percent = (progress * 100).round().clamp(0, 100);
    final atBottom = span > 0 && pixels >= maxExtent - 2.0;

    if (_headings.isEmpty) {
      return (
        activeIndex: -1,
        progressPercent: percent,
        longEnoughForRail: longEnough,
      );
    }

    if (atBottom) {
      var lastVisible = -1;
      for (var i = _headings.length - 1; i >= 0; i--) {
        if (!_isHiddenByReadOnlyToggle(_headings[i].node)) {
          lastVisible = i;
          break;
        }
      }
      return (
        activeIndex: lastVisible,
        progressPercent: percent,
        longEnoughForRail: longEnough,
      );
    }

    final minMounted = bridge.minMountedBlock;
    final maxMounted = bridge.maxMountedBlock;
    final viewportBox = _viewportRenderBox(pos);
    if (minMounted == null || maxMounted == null || viewportBox == null) {
      // 正文块尚未挂载（在页头顶部或长页尾评论区）：高于中点视为页头，否则取末条可见标题。
      var fallbackActive = -1;
      if (span > 0 && scrolled > span * 0.5) {
        for (var i = _headings.length - 1; i >= 0; i--) {
          if (!_isHiddenByReadOnlyToggle(_headings[i].node)) {
            fallbackActive = i;
            break;
          }
        }
      }
      return (
        activeIndex: fallbackActive,
        progressPercent: percent,
        longEnoughForRail: longEnough,
      );
    }

    // 二分查找第一个顶层下标 >= minMounted 的标题。
    var lo = 0;
    var hi = _headingBlockIndices.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (_headingBlockIndices[mid] < minMounted) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    final firstInWindow = lo;

    // 落在视口上方已回收区间的标题：从 firstInWindow - 1 往前找首个未折叠者作为下界候选。
    var activeIndex = -1;
    for (var i = firstInWindow - 1; i >= 0; i--) {
      if (!_isHiddenByReadOnlyToggle(_headings[i].node)) {
        activeIndex = i;
        break;
      }
    }

    // 仅检测落在 [minMounted, maxMounted] 内的已挂载标题（通常 0–5 个）。
    final thresholdY = topCoverInViewport + _thresholdOffset;
    for (var i = firstInWindow; i < _headings.length; i++) {
      final blockIdx = _headingBlockIndices[i];
      if (blockIdx > maxMounted) break;
      final node = _headings[i].node;
      if (_isHiddenByReadOnlyToggle(node)) continue;
      final render = node.key.currentContext?.findRenderObject();
      if (render is! RenderBox || !render.attached || !render.hasSize) {
        continue;
      }
      final topInViewport = render
          .localToGlobal(Offset.zero, ancestor: viewportBox)
          .dy;
      if (topInViewport <= thresholdY + 0.5) {
        activeIndex = i;
      } else {
        break;
      }
    }

    return (
      activeIndex: activeIndex,
      progressPercent: percent,
      longEnoughForRail: longEnough,
    );
  }

  void _measureNow(ScrollPosition pos) {
    final viewportBox = _viewportRenderBox(pos);
    if (viewportBox == null) {
      _scheduleRemeasure();
      return;
    }
    final currentPixels = pos.pixels;
    final tops = <double>[];
    final indices = <int>[];
    var anyUnmounted = false;

    for (var i = 0; i < _headings.length; i += 1) {
      final node = _headings[i].node;
      final render = node.key.currentContext?.findRenderObject();
      if (render is! RenderBox || !render.attached || !render.hasSize) {
        if (!_isHiddenByReadOnlyToggle(node)) {
          anyUnmounted = true;
        }
        continue;
      }
      // 相对视口自身坐标系测量：免疫外层容器转场（ContainerTransformPageRoute）
      // 等祖先绘制缩放，防止入场期间把所有标题坐标按卡片比例永久缩水缓存。
      final docTop =
          render.localToGlobal(Offset.zero, ancestor: viewportBox).dy +
          currentPixels;
      tops.add(docTop);
      indices.add(i);
    }

    _visibleDocTops = tops;
    _visibleHeadingIndices = indices;
    _measuredMaxExtent = pos.maxScrollExtent;
    _measuredViewport = pos.viewportDimension;
    _cacheDirty = anyUnmounted;
    if (anyUnmounted) {
      _scheduleRemeasure();
    }
  }

  void _scheduleRemeasure() {
    if (_remeasureScheduled || _disposed) return;
    _remeasureScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _remeasureScheduled = false;
      if (_disposed ||
          !scrollController.hasClients ||
          scrollController.positions.length != 1) {
        return;
      }
      final pos = scrollController.position;
      if (pos.hasPixels && pos.hasContentDimensions) {
        _measureNow(pos);
      }
    });
  }

  bool _isHiddenByReadOnlyToggle(af.Node node) {
    for (var parent = node.parent; parent != null; parent = parent.parent) {
      if (diaryToggleViewCollapsed(parent)) return true;
    }
    return false;
  }

  RenderBox? _viewportRenderBox(ScrollPosition pos) {
    final ctx = pos.context.storageContext;
    final render = ctx.findRenderObject();
    if (render is RenderBox && render.attached && render.hasSize) {
      return render;
    }
    return null;
  }

  @override
  Future<bool> scrollToHeading(
    DiaryTocHeading heading, {
    required double topCoverInViewport,
    required bool isDesktop,
    required bool reduced,
    required bool Function() isCancelled,
  }) async {
    if (!scrollController.hasClients ||
        scrollController.positions.length != 1) {
      return false;
    }
    _userInterrupted = false;

    // 若标题位于只读收起的折叠块内，先就地展开（不写文档），等一帧布局完成。
    if (expandDiaryToggleViewsAbove(heading.node)) {
      _cacheDirty = true;
      await WidgetsBinding.instance.endOfFrame;
      if (_disposed || isCancelled()) return false;
    }

    if (!scrollController.hasClients ||
        scrollController.positions.length != 1) {
      return false;
    }
    final pos = scrollController.position;
    if (!pos.hasPixels || !pos.hasContentDimensions) return false;

    final landingY = topCoverInViewport + (isDesktop ? 16.0 : 12.0);
    final vh = math.max(1.0, pos.viewportDimension);

    // 虚拟化预览页中，目标标题在远端时可能尚未挂载：若距目标超过 3 屏，直接按块下标
    // 迭代挂载（保留最后一段供弹簧动画），或减少动画时直接落位。
    var nodeRender = heading.node.key.currentContext?.findRenderObject();
    final bridge = diarySliverPageBridgeOf(scrollController);
    if ((nodeRender is! RenderBox ||
            !nodeRender.attached ||
            !nodeRender.hasSize) &&
        bridge != null &&
        bridge.isAttached) {
      final topBlockIndex = fastTopLevelIndex(heading.node);
      if (topBlockIndex < 0) return false;
      final alignment = (landingY / vh).clamp(0.0, 0.8);
      final mounted = await bridge.revealBlockIndex(
        topBlockIndex,
        alignment: alignment,
        isCancelled: () => _disposed || isCancelled() || _userInterrupted,
      );
      if (!mounted || _disposed || isCancelled() || _userInterrupted) {
        return false;
      }
      if (!scrollController.hasClients ||
          scrollController.positions.length != 1) {
        return false;
      }
      nodeRender = heading.node.key.currentContext?.findRenderObject();
    }

    final livePos = scrollController.position;
    final viewportBox = _viewportRenderBox(livePos);
    if (viewportBox == null ||
        nodeRender is! RenderBox ||
        !nodeRender.attached ||
        !nodeRender.hasSize) {
      return false;
    }

    final docTop =
        nodeRender.localToGlobal(Offset.zero, ancestor: viewportBox).dy +
        livePos.pixels;
    final targetPixels = (docTop - landingY).clamp(
      livePos.minScrollExtent,
      livePos.maxScrollExtent,
    );
    final distance = (targetPixels - livePos.pixels).abs();

    if (reduced || distance < 1.0) {
      livePos.jumpTo(targetPixels);
      _cacheDirty = true;
      return !isCancelled() && !_userInterrupted;
    }

    // 远距离（> 3 屏）：先瞬移到目标前一屏，再用临界阻尼弹簧滚完最后一屏（#406 §4）。
    if (distance > vh * 3.0) {
      final dir = (targetPixels - livePos.pixels).sign;
      final prePixels = (targetPixels - dir * vh).clamp(
        livePos.minScrollExtent,
        livePos.maxScrollExtent,
      );
      livePos.jumpTo(prePixels);
      if (isCancelled() || _userInterrupted) return false;
    }

    final duration = distance > vh * 1.5
        ? ExpressiveMotion.long
        : ExpressiveMotion.standard;
    await livePos.animateTo(
      targetPixels,
      duration: duration,
      curve: ExpressiveMotion.containerSpring,
    );
    if (_disposed || isCancelled() || _userInterrupted) return false;
    return (livePos.pixels - targetPixels).abs() <= 4.0;
  }

  @override
  void dispose() {
    _disposed = true;
  }
}

/// 阅读式编辑页（`ScrollablePositionedList` 虚拟列表）的目录滚动桥接。
///
/// 关键约束：
/// - 只使用主列表的 [ScrollPosition] 与单列表 `jumpToItem`，永不调用会挂载双份
///   `PositionedList` 的 `ItemScrollController.scrollTo`，彻底杜绝超长日记里
///   的 `Duplicate GlobalKey` 崩溃；
/// - 绝不触碰编辑器选区或焦点，点击目录不会移动光标也不会拉起软键盘；
/// - 展开收起的折叠块走 [expandDiaryTogglesAbove]（`TransactionSource.none`，
///   不进撤销栈、不改选区）。
class DiaryEditorTocScrollTarget extends DiaryTocScrollTarget {
  DiaryEditorTocScrollTarget({
    required this.scrollHandle,
    required this.readEditorController,
  });

  final DiaryEditorScrollHandle scrollHandle;
  final DiaryEditorController Function() readEditorController;

  List<DiaryTocHeading> _headings = const <DiaryTocHeading>[];
  List<int> _headingItemIndices = const <int>[];
  bool _userInterrupted = false;
  bool _disposed = false;

  static const double _thresholdOffset = 28.0;

  @override
  Listenable get scrollListenable => scrollHandle.positionsListenable;

  @override
  void onHeadingsChanged(List<DiaryTocHeading> headings) {
    _headings = headings;
    _rebuildItemIndices();
  }

  @override
  void invalidateMeasurement() {
    _rebuildItemIndices();
  }

  void _rebuildItemIndices() {
    if (_headings.isEmpty) {
      _headingItemIndices = const <int>[];
      return;
    }
    _headingItemIndices = List<int>.generate(
      _headings.length,
      (i) => scrollHandle.itemIndexOfNode(_headings[i].node),
      growable: false,
    );
  }

  @override
  void notifyUserInteraction() {
    _userInterrupted = true;
  }

  @override
  DiaryTocMetrics? computeMetrics({required double topCoverInViewport}) {
    if (!scrollHandle.isAttached) {
      return null;
    }
    final items = scrollHandle.visibleItems;
    final totalItems = scrollHandle.itemCount;
    if (items.isEmpty || totalItems <= 0) {
      return null;
    }

    if (_headingItemIndices.length != _headings.length ||
        (_headings.isNotEmpty && _headingItemIndices.first < 0)) {
      _rebuildItemIndices();
    }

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

    final pos = scrollHandle.scrollPosition;
    final viewportHeight =
        pos?.viewportDimension ?? scrollHandle.viewportBox?.size.height ?? 0.0;

    final atTop = firstVis.index == 0 && firstVis.leadingEdge >= -0.005;
    final atBottom =
        lastVis.index == totalItems - 1 &&
        lastVis.trailingEdge <= 1.005 &&
        !atTop;

    // 判定正文是否超过 1.5 屏：若两端边界均已落定则按精确像素算；若任一端在
    // 缓存区外（边界为无限）则必超 1.5 屏。
    final bool longEnough;
    if (pos != null &&
        pos.hasContentDimensions &&
        pos.viewportDimension > 0 &&
        pos.minScrollExtent.isFinite &&
        pos.maxScrollExtent.isFinite) {
      longEnough =
          (pos.maxScrollExtent - pos.minScrollExtent) >
          pos.viewportDimension * 0.5;
    } else if (firstVis.index == 0 && lastVis.index == totalItems - 1) {
      longEnough = (lastVis.trailingEdge - firstVis.leadingEdge) > 1.5;
    } else {
      longEnough = true;
    }

    // 计算阅读进度（0..100）。
    final double progress;
    if (atTop) {
      progress = 0.0;
    } else if (atBottom) {
      progress = 1.0;
    } else if (pos != null &&
        pos.hasPixels &&
        pos.hasContentDimensions &&
        pos.minScrollExtent.isFinite &&
        pos.maxScrollExtent.isFinite) {
      final span = pos.maxScrollExtent - pos.minScrollExtent;
      progress = span <= 0
          ? 0.0
          : ((pos.pixels - pos.minScrollExtent) / span).clamp(0.0, 1.0);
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
    final percent = (progress * 100).round().clamp(0, 100);

    // O(log H) 确定当前标题：先二分找到已完全滚出视口顶部的最后一个标题，
    // 再仅检查落在 [firstVis.index, lastVis.index] 区间内的极少数标题。
    final activeIndex = _computeActiveHeading(
      items: items,
      minItemIndex: firstVis.index,
      maxItemIndex: lastVis.index,
      viewportHeight: viewportHeight,
      thresholdY: topCoverInViewport + _thresholdOffset,
      atBottom: atBottom,
    );

    return (
      activeIndex: activeIndex,
      progressPercent: percent,
      longEnoughForRail: longEnough,
    );
  }

  int _computeActiveHeading({
    required List<DiaryEditorVisibleItem> items,
    required int minItemIndex,
    required int maxItemIndex,
    required double viewportHeight,
    required double thresholdY,
    required bool atBottom,
  }) {
    final n = _headings.length;
    if (n == 0) return -1;
    if (atBottom) {
      for (var i = n - 1; i >= 0; i -= 1) {
        if (!isDiaryNodeHiddenByToggle(_headings[i].node)) return i;
      }
      return n - 1;
    }

    // 二分查找第一个 itemIndex >= minItemIndex 的标题位置。
    var lo = 0;
    var hi = n;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (_headingItemIndices[mid] < minItemIndex) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }

    // 在视口上方已滚过的标题里取最后一个非隐藏标题作为基准。
    var active = -1;
    for (var i = lo - 1; i >= 0; i -= 1) {
      if (!isDiaryNodeHiddenByToggle(_headings[i].node)) {
        active = i;
        break;
      }
    }

    // 只检查当前视口项范围内的标题（通常 0~5 个）。
    final viewportBox = scrollHandle.viewportBox;
    Map<int, DiaryEditorVisibleItem>? byIndex;

    for (var i = lo; i < n; i += 1) {
      final itemIdx = _headingItemIndices[i];
      if (itemIdx > maxItemIndex) break;
      final node = _headings[i].node;
      if (isDiaryNodeHiddenByToggle(node)) continue;

      double? topInViewport;
      final isTopLevel = node.path.length == 1;
      if (isTopLevel && viewportHeight > 0) {
        byIndex ??= <int, DiaryEditorVisibleItem>{
          for (final it in items) it.index: it,
        };
        final vis = byIndex[itemIdx];
        if (vis != null) {
          topInViewport = vis.leadingEdge * viewportHeight;
        }
      }
      if (topInViewport == null && viewportBox != null) {
        final render = node.key.currentContext?.findRenderObject();
        if (render is RenderBox && render.attached && render.hasSize) {
          topInViewport = render
              .localToGlobal(Offset.zero, ancestor: viewportBox)
              .dy;
        }
      }
      if (topInViewport != null && topInViewport <= thresholdY) {
        active = i;
      }
    }
    return active;
  }

  @override
  Future<bool> scrollToHeading(
    DiaryTocHeading heading, {
    required double topCoverInViewport,
    required bool isDesktop,
    required bool reduced,
    required bool Function() isCancelled,
  }) async {
    if (!scrollHandle.isAttached) return false;
    _userInterrupted = false;

    // 折叠块内收起的标题：静默展开（不进撤销栈、不动选区），等一帧挂载。
    if (expandDiaryTogglesAbove(readEditorController().state, heading.node)) {
      _rebuildItemIndices();
      await WidgetsBinding.instance.endOfFrame;
      if (_disposed || isCancelled()) return false;
    }

    final targetItem = scrollHandle.itemIndexOfNode(heading.node);
    if (targetItem < 0) return false;

    final landingY = topCoverInViewport + (isDesktop ? 16.0 : 12.0);
    final pos = scrollHandle.scrollPosition;
    final viewportBox = scrollHandle.viewportBox;
    final vh = math.max(
      1.0,
      pos?.viewportDimension ?? viewportBox?.size.height ?? 1.0,
    );

    // 情况 A：目标标题已挂载在主列表里，直接测距并用单列表位置驱动。
    final mountedTop = _nodeTopInViewport(heading.node, viewportBox);
    if (mountedTop != null && pos != null && pos.hasPixels) {
      return _animateWithinPrimary(
        pos: pos,
        delta: mountedTop - landingY,
        vh: vh,
        reduced: reduced,
        isCancelled: isCancelled,
      );
    }

    // 情况 B：目标在虚拟列表之外（远距离）：先单列表瞬移到邻近位置，再精调或
    // 用临界阻尼弹簧滚完最后一屏。
    if (reduced) {
      final align = (landingY / vh).clamp(0.0, 0.5);
      scrollHandle.jumpToItem(targetItem, alignment: align);
      await WidgetsBinding.instance.endOfFrame;
      if (_disposed || isCancelled() || _userInterrupted) return false;
      final refreshedPos = scrollHandle.scrollPosition;
      final refreshedTop = _nodeTopInViewport(
        heading.node,
        scrollHandle.viewportBox,
      );
      if (refreshedPos != null &&
          refreshedPos.hasPixels &&
          refreshedTop != null &&
          (refreshedTop - landingY).abs() > 2.0) {
        final target = (refreshedPos.pixels + refreshedTop - landingY).clamp(
          refreshedPos.minScrollExtent,
          refreshedPos.maxScrollExtent,
        );
        refreshedPos.jumpTo(target);
      }
      return !isCancelled() && !_userInterrupted;
    }

    final vis = scrollHandle.visibleItems;
    final currentMid = vis.isEmpty
        ? 0
        : (vis.first.index + vis.last.index) ~/ 2;
    final jumpingDown = targetItem >= currentMid;

    // 向下跳时将目标项瞬移到视口底缘（约 1 屏外）；向上跳先挂载在视口顶部，
    // 测出精确落点后再往回瞬移 0.7 屏，随后一气呵成滑入目标位。
    scrollHandle.jumpToItem(targetItem, alignment: jumpingDown ? 0.92 : 0.0);
    await WidgetsBinding.instance.endOfFrame;
    if (_disposed || isCancelled() || _userInterrupted) return false;

    final nextPos = scrollHandle.scrollPosition;
    final nextBox = scrollHandle.viewportBox;
    final nextTop = _nodeTopInViewport(heading.node, nextBox);
    if (nextPos == null || !nextPos.hasPixels || nextTop == null) {
      return !isCancelled() && !_userInterrupted;
    }

    final exactTarget = (nextPos.pixels + nextTop - landingY).clamp(
      nextPos.minScrollExtent,
      nextPos.maxScrollExtent,
    );

    if (!jumpingDown) {
      final prePixels = exactTarget + vh * 0.7;
      if (prePixels <= nextPos.maxScrollExtent) {
        nextPos.jumpTo(prePixels);
      }
    } else if ((exactTarget - nextPos.pixels) > vh * 1.2) {
      // 目标嵌套在很长的折叠块深处，再预跳到距离目标约 0.85 屏处。
      nextPos.jumpTo(
        (exactTarget - vh * 0.85).clamp(
          nextPos.minScrollExtent,
          nextPos.maxScrollExtent,
        ),
      );
    }

    if ((exactTarget - nextPos.pixels).abs() < 1.0) {
      return !isCancelled() && !_userInterrupted;
    }
    await nextPos.animateTo(
      exactTarget,
      duration: ExpressiveMotion.long,
      curve: ExpressiveMotion.containerSpring,
    );
    if (_disposed || isCancelled() || _userInterrupted) return false;
    return (nextPos.pixels - exactTarget).abs() <= 4.0;
  }

  Future<bool> _animateWithinPrimary({
    required ScrollPosition pos,
    required double delta,
    required double vh,
    required bool reduced,
    required bool Function() isCancelled,
  }) async {
    final targetPixels = (pos.pixels + delta).clamp(
      pos.minScrollExtent,
      pos.maxScrollExtent,
    );
    final distance = (targetPixels - pos.pixels).abs();
    if (reduced || distance < 1.0) {
      pos.jumpTo(targetPixels);
      return !isCancelled() && !_userInterrupted;
    }
    if (distance > vh * 3.0) {
      final dir = (targetPixels - pos.pixels).sign;
      final prePixels = (targetPixels - dir * vh).clamp(
        pos.minScrollExtent,
        pos.maxScrollExtent,
      );
      pos.jumpTo(prePixels);
      if (isCancelled() || _userInterrupted) return false;
    }
    final duration = distance > vh * 1.5
        ? ExpressiveMotion.long
        : ExpressiveMotion.standard;
    await pos.animateTo(
      targetPixels,
      duration: duration,
      curve: ExpressiveMotion.containerSpring,
    );
    if (_disposed || isCancelled() || _userInterrupted) return false;
    return (pos.pixels - targetPixels).abs() <= 4.0;
  }

  double? _nodeTopInViewport(af.Node node, RenderBox? viewportBox) {
    if (viewportBox == null || !viewportBox.attached || !viewportBox.hasSize) {
      return null;
    }
    final render = node.key.currentContext?.findRenderObject();
    if (render is! RenderBox || !render.attached || !render.hasSize) {
      return null;
    }
    return render.localToGlobal(Offset.zero, ancestor: viewportBox).dy;
  }

  @override
  void dispose() {
    _disposed = true;
  }
}
