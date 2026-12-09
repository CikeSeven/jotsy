import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;

import 'package:appflowy_editor/appflowy_editor.dart' as af;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../models/diary_thumbnail_rows.dart';
import '../diary_media_viewport_gate.dart';
import 'diary_desktop_selection_guard.dart';
import 'diary_text_hit_test.dart';
import 'diary_thumbnail_row.dart';

/// 按 [ScrollController] 索引已挂载的虚拟 sliver 页面桥接。
///
/// 预览页的目录（[DiaryPreviewTocScrollTarget]）、滚动记忆
/// （`diary_scroll_position_capture.dart`）与引用跳回正文（`diary_quote_navigation.dart`）
/// 仅持有外部 `ScrollController`；经此映射可在 O(1) 读取当前已挂载块下标范围、
/// 估算未挂载块的文档纵坐标或迭代滚至目标块，无需把全篇块提前挂载到树里。
final Expando<DiarySliverPageBridge> _bridgeByScrollController =
    Expando<DiarySliverPageBridge>('diary_sliver_page_bridge');

/// 取出绑在 [controller] 上的虚拟正文桥接；非虚拟滚动页（如离屏长图、旧内联页）
/// 或尚未挂载时返回 null。
DiarySliverPageBridge? diarySliverPageBridgeOf(ScrollController controller) =>
    _bridgeByScrollController[controller];

/// 虚拟 sliver 正文与外部控制器（TOC、滚动记忆、正文查找、引用跳转）之间的桥接。
class DiarySliverPageBridge {
  DiarySliverPageBridge({
    required this.scrollController,
    required af.Node initialRoot,
    required this._bodyEndSliverKey,
    required void Function(int anchorIndex, double desiredPixels) onReanchor,
  }) : _rootNode = initialRoot,
       _reanchor = onReanchor;

  /// 距离当前已挂载块区间超过此块数时改走 `CustomScrollView(center:)` O(1) 重锚，
  /// 避免 Flutter 标准 `SliverList.builder` 线性构建并丢弃中间数千上万个块；
  /// 中短日记（<= 120 块）继续保持标准正向坐标与顺滑动画。
  static const int reanchorThresholdBlocks = 120;

  /// 重锚到文档末尾附近时向前保留的块数，确保正向 sliver 高度大于一屏、
  /// 页尾紧贴视口底缘不留空白。
  static const int _tailAnchorBuffer = 24;

  final ScrollController scrollController;
  final GlobalKey _bodyEndSliverKey;
  final void Function(int anchorIndex, double desiredPixels) _reanchor;
  af.Node _rootNode;

  /// 当前 `CustomScrollView` 中心锚定块下标；0 表示标准从顶到底布局（`center: null`）。
  int _anchorIndex = 0;

  /// 当前仍挂载在 `SliverList.builder` 内的顶层块（或小图排首块）下标，按升序维护。
  final SplayTreeSet<int> _mountedLeaders = SplayTreeSet<int>();

  /// 每个已挂载下标的引用计数，防止重锚切换列表 key 时新旧同下标卸载顺序错位。
  final Map<int, int> _mountedCounts = <int, int>{};

  /// 若某项代表一排小图，记录该排末块下标（含），用于把可见范围补齐到行尾小图。
  final Map<int, int> _leaderRowEnd = <int, int>{};

  /// 已实测到的正文起点（第 0 块的文档纵坐标），用于首块滚出视口后向前插值。
  double? _measuredBodyStart;

  /// 滚动容器是否仍挂载。
  bool _attached = true;

  af.Node get rootNode => _rootNode;
  bool get isAttached => _attached;
  int get totalBlocks => _rootNode.children.length;
  int get anchorIndex => _anchorIndex;
  bool get isAnchored => _anchorIndex > 0;

  /// 已挂载顶层块首下标；无已挂载块时返回 null。
  int? get minMountedBlock =>
      _mountedLeaders.isEmpty ? null : _mountedLeaders.first;

  /// 已挂载顶层块末下标（含同排末张小图）；无已挂载块时返回 null。
  int? get maxMountedBlock {
    if (_mountedLeaders.isEmpty) return null;
    final lastLeader = _mountedLeaders.last;
    return _leaderRowEnd[lastLeader] ?? lastLeader;
  }

  /// 当前所有已挂载的顶层块 / 小图排首块下标（升序，通常仅 ~15–25 项）。
  Iterable<int> get mountedLeaderIndices => _mountedLeaders;

  /// 目标顶层块是否远离当前已挂载区间（适合直接 O(1) 中心重锚）。
  bool shouldReanchorFor(int blockIndex) {
    final children = _rootNode.children;
    if (children.isEmpty) return false;
    final leader = diaryThumbnailRowLeader(
      _rootNode,
      blockIndex.clamp(0, children.length - 1),
    );
    if (_nodeRenderBox(children[leader]) != null) return false;
    final minM = minMountedBlock;
    final maxM = maxMountedBlock;
    if (minM == null || maxM == null) {
      return leader >= reanchorThresholdBlocks;
    }
    return leader < minM - reanchorThresholdBlocks ||
        leader > maxM + reanchorThresholdBlocks;
  }

  void _updateRoot(af.Node root) {
    _rootNode = root;
  }

  void _markMounted(int leaderIndex, int endInclusive) {
    final count = (_mountedCounts[leaderIndex] ?? 0) + 1;
    _mountedCounts[leaderIndex] = count;
    _mountedLeaders.add(leaderIndex);
    if (endInclusive > leaderIndex) {
      _leaderRowEnd[leaderIndex] = endInclusive;
    } else {
      _leaderRowEnd.remove(leaderIndex);
    }
  }

  void _markUnmounted(int leaderIndex) {
    final count = (_mountedCounts[leaderIndex] ?? 0) - 1;
    if (count > 0) {
      _mountedCounts[leaderIndex] = count;
      return;
    }
    _mountedCounts.remove(leaderIndex);
    _mountedLeaders.remove(leaderIndex);
    _leaderRowEnd.remove(leaderIndex);
  }

  void _detach() {
    _attached = false;
    _mountedCounts.clear();
    _mountedLeaders.clear();
    _leaderRowEnd.clear();
  }

  RenderBox? _viewportRenderBox(ScrollPosition pos) {
    final render = pos.context.storageContext.findRenderObject();
    return render is RenderBox && render.attached && render.hasSize
        ? render
        : null;
  }

  static RenderBox? _nodeRenderBox(af.Node node) {
    final render = node.key.currentContext?.findRenderObject();
    return render is RenderBox && render.attached && render.hasSize
        ? render
        : null;
  }

  /// 估算顶层第 [blockIndex] 块（或其小图排首块）在文档坐标系下的顶缘纵坐标。
  /// 若目标块已挂载则返回精确值；否则结合已挂载块的实测范围与 `maxScrollExtent`
  /// 做单调插值，确保 1–3 次步进即可命中目标块。
  double? estimateDocTopForBlock(int blockIndex) {
    if (!scrollController.hasClients ||
        scrollController.positions.length != 1) {
      return null;
    }
    final pos = scrollController.position;
    if (!pos.hasPixels || !pos.hasContentDimensions) return null;
    final viewportBox = _viewportRenderBox(pos);
    if (viewportBox == null) return null;

    final children = _rootNode.children;
    if (children.isEmpty) return 0.0;
    final clamped = blockIndex.clamp(0, children.length - 1);
    final leader = diaryThumbnailRowLeader(_rootNode, clamped);

    final directBox = _nodeRenderBox(children[leader]);
    if (directBox != null) {
      final docTop =
          directBox.localToGlobal(Offset.zero, ancestor: viewportBox).dy +
          pos.pixels;
      if (leader == 0) _measuredBodyStart = docTop;
      return docTop;
    }

    int? firstIdx;
    double? firstDocTop;
    int? lastIdx;
    double? lastDocBottom;
    for (final idx in _mountedLeaders) {
      if (idx < 0 || idx >= children.length) continue;
      final box = _nodeRenderBox(children[idx]);
      if (box == null) continue;
      final top =
          box.localToGlobal(Offset.zero, ancestor: viewportBox).dy + pos.pixels;
      if (idx == 0) _measuredBodyStart = top;
      if (firstIdx == null) {
        firstIdx = idx;
        firstDocTop = top;
      }
      lastIdx = _leaderRowEnd[idx] ?? idx;
      lastDocBottom = top + box.size.height;
    }

    final totalExtent = pos.maxScrollExtent + pos.viewportDimension;
    final bodyStart = _anchorIndex > 0
        ? pos.minScrollExtent
        : (_measuredBodyStart ?? pos.minScrollExtent);

    if (firstIdx != null && lastIdx != null) {
      if (leader < firstIdx) {
        final fraction = leader / math.max(1, firstIdx);
        return bodyStart + fraction * math.max(0.0, firstDocTop! - bodyStart);
      }
      if (leader > lastIdx) {
        final remainingBlocks = math.max(1, children.length - lastIdx);
        final fraction = (leader - lastIdx) / remainingBlocks;
        final remainingExtent = math.max(0.0, totalExtent - lastDocBottom!);
        return lastDocBottom + fraction * remainingExtent;
      }
      // 位于已挂载首尾之间但自身尚未建出（极少见）：在线性区间内插值。
      final span = math.max(1, lastIdx - firstIdx);
      final fraction = (leader - firstIdx) / span;
      return firstDocTop! + fraction * (lastDocBottom! - firstDocTop);
    }

    // 当前完全在页头或页尾区（正文块均未挂载）：按比例估算。
    final fraction = leader / math.max(1, children.length);
    return bodyStart +
        fraction * math.max(0.0, pos.maxScrollExtent - bodyStart);
  }

  /// 经 `CustomScrollView(center:)` 在 O(1) 时间内直接重锚至目标顶层块 [blockIndex]，
  /// 跳过中间全部未挂载块的构建与排版；[leadingOffset] 为期望目标块顶缘在视口内
  /// 的纵坐标（例如顶栏下方 12dp；负数表示该块向上滚过视口顶缘的偏移）。
  Future<bool> reanchorTo(
    int blockIndex, {
    double leadingOffset = 0.0,
    bool Function()? isCancelled,
  }) async {
    if (!_attached ||
        isCancelled?.call() == true ||
        !scrollController.hasClients ||
        scrollController.positions.length != 1) {
      return false;
    }
    final children = _rootNode.children;
    if (children.isEmpty) {
      _anchorIndex = 0;
      _reanchor(0, 0.0);
      await WidgetsBinding.instance.endOfFrame;
      return _attached && isCancelled?.call() != true;
    }
    final clamped = blockIndex.clamp(0, children.length - 1);
    final leader = diaryThumbnailRowLeader(_rootNode, clamped);
    final int nextAnchor;
    if (leader < reanchorThresholdBlocks) {
      nextAnchor = 0;
    } else if (children.length - leader < _tailAnchorBuffer) {
      nextAnchor = diaryThumbnailRowLeader(
        _rootNode,
        math.max(0, children.length - _tailAnchorBuffer),
      );
    } else {
      nextAnchor = leader;
    }

    // 直接锚定到目标块时把初始 pixels 设为 -leadingOffset，使目标块首帧即落在
    // y = +leadingOffset；若目标位于首部/尾部缓冲内，首帧落在锚点后下一拍精调。
    final desiredPixels = nextAnchor == 0
        ? 0.0
        : (nextAnchor == leader ? -leadingOffset : 0.0);
    _anchorIndex = nextAnchor;
    _reanchor(nextAnchor, desiredPixels);
    await WidgetsBinding.instance.endOfFrame;
    if (!_attached ||
        isCancelled?.call() == true ||
        !scrollController.hasClients ||
        scrollController.positions.length != 1) {
      return false;
    }

    final liveChildren = _rootNode.children;
    if (leader >= liveChildren.length) return false;
    var box = _nodeRenderBox(liveChildren[leader]);
    var pos = scrollController.position;

    // 若目标落在尾部缓冲或首部阈值内，首帧从 nextAnchor 排版时目标块可能刚好在
    // 首屏缓存区之外：按估算坐标（尾部直接跳至 maxScrollExtent）最多步进 3 帧挂载。
    for (var step = 0; box == null && step < 3; step++) {
      if (!pos.hasPixels || !pos.hasContentDimensions) break;
      final double target;
      if (nextAnchor > 0 && leader > nextAnchor) {
        target = pos.maxScrollExtent;
      } else {
        final estimated = estimateDocTopForBlock(leader);
        if (estimated == null) break;
        target = (estimated - leadingOffset).clamp(
          pos.minScrollExtent,
          pos.maxScrollExtent,
        );
      }
      if ((target - pos.pixels).abs() <= 1.0) break;
      pos.jumpTo(target);
      await WidgetsBinding.instance.endOfFrame;
      if (!_attached ||
          isCancelled?.call() == true ||
          !scrollController.hasClients ||
          scrollController.positions.length != 1 ||
          leader >= _rootNode.children.length) {
        return false;
      }
      pos = scrollController.position;
      box = _nodeRenderBox(_rootNode.children[leader]);
    }

    if (box != null && pos.hasPixels && pos.hasContentDimensions) {
      final viewportBox = _viewportRenderBox(pos);
      if (viewportBox != null) {
        final topInViewport = box
            .localToGlobal(Offset.zero, ancestor: viewportBox)
            .dy;
        final delta = topInViewport - leadingOffset;
        if (delta.abs() > 1.0) {
          final target = (pos.pixels + delta).clamp(
            pos.minScrollExtent,
            pos.maxScrollExtent,
          );
          if ((target - pos.pixels).abs() > 1.0) {
            pos.jumpTo(target);
            await WidgetsBinding.instance.endOfFrame;
          }
        }
      }
      return _attached &&
          isCancelled?.call() != true &&
          leader < _rootNode.children.length &&
          _nodeRenderBox(_rootNode.children[leader]) != null;
    }
    return false;
  }

  /// 正文末尾（紧接在最后一块正文之后、页尾之前）在当前滚动坐标系下的文档纵坐标。
  /// 该锚点为直接挂载在视口中的 `SliverToBoxAdapter`，不依赖末尾正文块是否仍在缓存区。
  double? bodyEndDocOffset() {
    final render = _bodyEndSliverKey.currentContext?.findRenderObject();
    if (render is! RenderSliver ||
        !render.attached ||
        render.geometry == null) {
      return null;
    }
    return render.constraints.precedingScrollExtent;
  }

  /// 当前是否已经接近或位于正文末尾（含中心已重锚至尾部窗口、或近尾块仍挂载）。
  bool isNearBodyEnd() {
    final total = _rootNode.children.length;
    if (total <= reanchorThresholdBlocks) return true;
    return _anchorIndex >= total - reanchorThresholdBlocks ||
        (maxMountedBlock ?? -1) >= total - reanchorThresholdBlocks;
  }

  /// O(1) 瞬移挂载页尾（供留言区、滚动记忆恢复页尾与引用跳留言使用）。
  Future<bool> revealFooter({bool Function()? isCancelled}) async {
    if (!_attached ||
        isCancelled?.call() == true ||
        !scrollController.hasClients ||
        scrollController.positions.length != 1) {
      return false;
    }
    final total = _rootNode.children.length;
    if (total > reanchorThresholdBlocks && !isNearBodyEnd()) {
      final ok = await reanchorTo(total - 1, isCancelled: isCancelled);
      if (!ok || !_attached || isCancelled?.call() == true) return false;
    }
    if (!scrollController.hasClients ||
        scrollController.positions.length != 1) {
      return false;
    }
    final pos = scrollController.position;
    if (pos.hasPixels && pos.hasContentDimensions) {
      pos.jumpTo(pos.maxScrollExtent);
      await WidgetsBinding.instance.endOfFrame;
    }
    return _attached && isCancelled?.call() != true;
  }

  /// O(1) 回到页面顶端：若当前已重锚或远离文首，先单帧重锚回第 0 块，
  /// 避免在百万字长文里倒序遍历上万个块卡顿；保留非零时长下的最后一段顺滑收尾动画。
  Future<void> revealTop({
    Duration duration = Duration.zero,
    Curve curve = Curves.linear,
  }) async {
    if (!_attached ||
        !scrollController.hasClients ||
        scrollController.positions.length != 1) {
      return;
    }
    final needsReset =
        _anchorIndex > 0 || (minMountedBlock ?? 0) > reanchorThresholdBlocks;
    if (!needsReset) {
      final pos = scrollController.position;
      if (!pos.hasPixels || !pos.hasContentDimensions) return;
      if (duration == Duration.zero) {
        pos.jumpTo(pos.minScrollExtent);
      } else {
        await pos.animateTo(
          pos.minScrollExtent,
          duration: duration,
          curve: curve,
        );
      }
      return;
    }
    _anchorIndex = 0;
    _reanchor(0, 0.0);
    await WidgetsBinding.instance.endOfFrame;
    if (!_attached ||
        !scrollController.hasClients ||
        scrollController.positions.length != 1) {
      return;
    }
    final pos = scrollController.position;
    if (!pos.hasPixels || !pos.hasContentDimensions) return;
    if (duration == Duration.zero || pos.maxScrollExtent <= 1.0) {
      pos.jumpTo(pos.minScrollExtent);
      return;
    }
    final glideFrom = math.min(
      pos.maxScrollExtent,
      pos.viewportDimension * 0.85,
    );
    if (glideFrom > 1.0) {
      pos.jumpTo(glideFrom);
      await pos.animateTo(
        pos.minScrollExtent,
        duration: duration,
        curve: curve,
      );
    } else {
      pos.jumpTo(pos.minScrollExtent);
    }
  }

  /// 同步跳向 [path] 所在顶层块（供 `DiaryFindRevealer` 逐帧校正用）。
  void revealPathSync(af.Path path) {
    if (path.isEmpty ||
        !scrollController.hasClients ||
        scrollController.positions.length != 1) {
      return;
    }
    final pos = scrollController.position;
    if (!pos.hasPixels || !pos.hasContentDimensions) return;
    if (shouldReanchorFor(path.first)) {
      unawaited(
        reanchorTo(path.first, leadingOffset: pos.viewportDimension * 0.25),
      );
      return;
    }
    final estimated = estimateDocTopForBlock(path.first);
    if (estimated == null) return;
    final target = (estimated - pos.viewportDimension * 0.25).clamp(
      pos.minScrollExtent,
      pos.maxScrollExtent,
    );
    if ((target - pos.pixels).abs() > 1.0) {
      pos.jumpTo(target);
    }
  }

  /// 滚动或 O(1) 重锚至顶层第 [blockIndex] 块使其在 `SliverList.builder` 中挂载；
  /// 返回 true 表示目标块（或其小图排首块）已经完成布局并可读取几何。
  Future<bool> revealBlockIndex(
    int blockIndex, {
    double alignment = 0.25,
    bool Function()? isCancelled,
    int maxSteps = 8,
  }) async {
    final children = _rootNode.children;
    if (children.isEmpty) return false;
    final leader = diaryThumbnailRowLeader(
      _rootNode,
      blockIndex.clamp(0, children.length - 1),
    );
    if (_nodeRenderBox(children[leader]) != null) return true;

    if (shouldReanchorFor(leader) &&
        scrollController.hasClients &&
        scrollController.positions.length == 1 &&
        scrollController.position.hasViewportDimension) {
      final leadingOffset =
          scrollController.position.viewportDimension * alignment;
      final anchored = await reanchorTo(
        leader,
        leadingOffset: leadingOffset,
        isCancelled: isCancelled,
      );
      if (anchored || !_attached || isCancelled?.call() == true) {
        return anchored;
      }
    }

    for (var step = 0; step < maxSteps; step++) {
      if (!_attached ||
          isCancelled?.call() == true ||
          !scrollController.hasClients ||
          scrollController.positions.length != 1) {
        return false;
      }
      final pos = scrollController.position;
      if (!pos.hasPixels || !pos.hasContentDimensions) return false;

      final estimated = estimateDocTopForBlock(leader);
      if (estimated == null) return false;
      var target = (estimated - pos.viewportDimension * alignment).clamp(
        pos.minScrollExtent,
        pos.maxScrollExtent,
      );
      if ((target - pos.pixels).abs() < 1.0) {
        // 估算恰巧贴近当前位置但目标仍未挂载：沿目标方向再推大半屏打破僵局。
        final minM = minMountedBlock;
        final maxM = maxMountedBlock;
        final direction = (maxM != null && leader > maxM)
            ? 1.0
            : (minM != null && leader < minM)
            ? -1.0
            : 0.0;
        if (direction == 0.0) break;
        final nudged = (pos.pixels + direction * pos.viewportDimension * 0.75)
            .clamp(pos.minScrollExtent, pos.maxScrollExtent);
        if ((nudged - pos.pixels).abs() < 1.0) break;
        target = nudged;
      }
      pos.jumpTo(target);
      await WidgetsBinding.instance.endOfFrame;
      if (!_attached || isCancelled?.call() == true) return false;
      if (_nodeRenderBox(_rootNode.children[leader]) != null) return true;
    }
    return _attached &&
        leader < _rootNode.children.length &&
        _nodeRenderBox(_rootNode.children[leader]) != null;
  }
}

/// 传给 [DiaryEditor.sliverPage] 的虚拟化 sliver 页面布局配置。
///
/// 由 `DiaryEditor` 经独立 `ValueNotifier` 槽传给内部的 `CustomScrollView`：
/// 评论流到达、AI 回应刷新或发布页底部面板拖拽改变留白时，只更新页头/页尾
/// sliver，不重建上游 `AppFlowyEditor` 实例，也不失效已缓存的正文块。
class DiarySliverPageConfig {
  const DiarySliverPageConfig({
    this.headerSlivers = const <Widget>[],
    this.footerSlivers = const <Widget>[],
    this.physics,
    this.keyboardDismissBehavior = ScrollViewKeyboardDismissBehavior.manual,
    this.cacheExtent,
    this.bodyHorizontalPadding = 0,
    this.bodyMaxWidth,
    this.bodyTopPadding = 0,
    this.bodyBottomPadding = 0,
  });

  final List<Widget> headerSlivers;
  final List<Widget> footerSlivers;
  final ScrollPhysics? physics;
  final ScrollViewKeyboardDismissBehavior keyboardDismissBehavior;
  final double? cacheExtent;
  final double bodyHorizontalPadding;
  final double? bodyMaxWidth;
  final double bodyTopPadding;
  final double bodyBottomPadding;
}

/// 基于单层 [CustomScrollView] + [SliverList.builder] 的真虚拟化页面块。
///
/// 用于预览页与发布页：外部 [scrollController] 直接驱动 `CustomScrollView`，
/// 页头（含头图 `SliverPersistentHeader`、标题、信息栏）与页尾（留言、反链、
/// AI 回应、上下篇卡片）作为前后 slivers，正文顶层块经 `SliverList.builder`
/// 按视口按需构建与回收——无论正文有几万字、几千段还是上百张媒体，同屏始终只
/// 挂载 ~15–25 块，且每块自带 `RepaintBoundary` 隔离重绘。
class DiarySliverPageBuilder extends af.BlockComponentBuilder {
  DiarySliverPageBuilder({
    required this.state,
    required this.scroll,
    required this.scrollController,
    required this.configListenable,
    this.onScrollable,
  });

  final af.EditorState state;
  final af.EditorScrollController scroll;
  final ScrollController scrollController;
  final ValueListenable<DiarySliverPageConfig> configListenable;
  final ValueChanged<ScrollableState>? onScrollable;

  @override
  af.BlockComponentWidget build(af.BlockComponentContext context) =>
      _DiarySliverPage(
        key: context.node.key,
        node: context.node,
        state: state,
        scroll: scroll,
        scrollController: scrollController,
        configListenable: configListenable,
        onScrollable: onScrollable,
        wrapper: context.wrapper,
      );
}

class _DiarySliverPage extends af.BlockComponentStatefulWidget {
  const _DiarySliverPage({
    super.key,
    required super.node,
    required this.state,
    required this.scroll,
    required this.scrollController,
    required this.configListenable,
    required this.onScrollable,
    this.wrapper,
  }) : super(configuration: const af.BlockComponentConfiguration());

  final af.EditorState state;
  final af.EditorScrollController scroll;
  final ScrollController scrollController;
  final ValueListenable<DiarySliverPageConfig> configListenable;
  final ValueChanged<ScrollableState>? onScrollable;
  final af.BlockComponentWrapper? wrapper;

  @override
  State<_DiarySliverPage> createState() => _DiarySliverPageState();
}

class _CachedSliverItem {
  const _CachedSliverItem({
    required this.nodeType,
    required this.inGrid,
    required this.align,
    required this.offsetInRun,
    required this.runLength,
    required this.rowNodes,
    required this.widget,
  });

  final String nodeType;
  final bool inGrid;
  final Object? align;
  final int offsetInRun;
  final int runLength;
  final List<af.Node> rowNodes;
  final Widget widget;

  bool matches({
    required String nodeType,
    required bool inGrid,
    required Object? align,
    required int offsetInRun,
    required int runLength,
    required List<af.Node> rowNodes,
  }) {
    if (this.nodeType != nodeType ||
        this.inGrid != inGrid ||
        this.align != align ||
        this.offsetInRun != offsetInRun ||
        this.runLength != runLength ||
        this.rowNodes.length != rowNodes.length) {
      return false;
    }
    for (var i = 0; i < rowNodes.length; i++) {
      if (!identical(this.rowNodes[i], rowNodes[i])) return false;
    }
    return true;
  }
}

class _DiarySliverPageState extends State<_DiarySliverPage> {
  final Map<af.Node, _CachedSliverItem> _itemCache =
      <af.Node, _CachedSliverItem>{};
  final GlobalKey _bodyEndSliverKey = GlobalKey();
  late DiarySliverPageBridge _bridge;
  Object? _lastGlobalSignature;
  int _lastItemsLength = 0;
  bool _visibleRangeSyncScheduled = false;
  int _anchorIndex = 0;
  int _listGeneration = 0;

  @override
  void initState() {
    super.initState();
    _bridge = DiarySliverPageBridge(
      scrollController: widget.scrollController,
      initialRoot: widget.node,
      bodyEndSliverKey: _bodyEndSliverKey,
      onReanchor: _handleReanchor,
    );
    _bridgeByScrollController[widget.scrollController] = _bridge;
  }

  @override
  void didUpdateWidget(_DiarySliverPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.scrollController, widget.scrollController)) {
      if (identical(
        _bridgeByScrollController[oldWidget.scrollController],
        _bridge,
      )) {
        _bridgeByScrollController[oldWidget.scrollController] = null;
      }
      _bridge._detach();
      _anchorIndex = 0;
      _listGeneration = 0;
      _bridge = DiarySliverPageBridge(
        scrollController: widget.scrollController,
        initialRoot: widget.node,
        bodyEndSliverKey: _bodyEndSliverKey,
        onReanchor: _handleReanchor,
      );
      _bridgeByScrollController[widget.scrollController] = _bridge;
    } else {
      _bridge._updateRoot(widget.node);
    }
  }

  void _handleReanchor(int anchorIndex, double desiredPixels) {
    if (!mounted) return;
    final controller = widget.scrollController;
    if (controller.hasClients && controller.positions.length == 1) {
      final pos = controller.position;
      // 先终止可能正在进行的惯性/动画活动，再在布局前静默修正像素，使新 center
      // 首帧即精准落在 desiredPixels、零多余块排版。
      pos.hold(() {}).cancel();
      if (pos.hasPixels) {
        pos.correctPixels(desiredPixels);
      }
    }
    setState(() {
      _anchorIndex = anchorIndex;
      _listGeneration += 1;
    });
  }

  @override
  void dispose() {
    if (identical(
      _bridgeByScrollController[widget.scrollController],
      _bridge,
    )) {
      _bridgeByScrollController[widget.scrollController] = null;
    }
    _bridge._detach();
    super.dispose();
  }

  void _onBlockMounted(int leaderIndex, int endInclusive) {
    _bridge._markMounted(leaderIndex, endInclusive);
    _scheduleVisibleRangeSync();
  }

  void _onBlockUnmounted(int leaderIndex) {
    _bridge._markUnmounted(leaderIndex);
    _scheduleVisibleRangeSync();
  }

  /// 在帧尾合并同步 `visibleRangeNotifier`，避免在 `SliverList.builder` 布局期间
  /// 同步通知监听者，同时确保 `SelectionService.getVisibleNodes()` 始终命中已挂载块。
  void _scheduleVisibleRangeSync() {
    if (_visibleRangeSyncScheduled || !mounted) return;
    _visibleRangeSyncScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _visibleRangeSyncScheduled = false;
      if (!mounted) return;
      final minIdx = _bridge.minMountedBlock;
      final maxIdx = _bridge.maxMountedBlock;
      if (minIdx == null || maxIdx == null) return;
      final range = (minIdx, maxIdx);
      if (widget.scroll.visibleRangeNotifier.value != range) {
        widget.scroll.visibleRangeNotifier.value = range;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return DiaryThumbnailRowsBuilder(
      state: widget.state,
      root: widget.node,
      builder: (BuildContext context) =>
          ValueListenableBuilder<DiarySliverPageConfig>(
            valueListenable: widget.configListenable,
            builder: (BuildContext context, DiarySliverPageConfig config, _) =>
                _buildScrollView(context, config),
          ),
    );
  }

  Widget _buildScrollView(BuildContext context, DiarySliverPageConfig config) {
    final state = widget.state;
    final items = widget.node.children;
    final wrapper = widget.wrapper;

    final globalSignature = (
      state,
      state.renderer,
      config.bodyHorizontalPadding,
      config.bodyMaxWidth,
      wrapper,
      items.length == 1,
    );
    if (_lastGlobalSignature != globalSignature) {
      _lastGlobalSignature = globalSignature;
      _itemCache.clear();
    } else if (_itemCache.length > items.length ||
        items.length < _lastItemsLength) {
      _itemCache.removeWhere((node, _) => node.parent != widget.node);
    }
    _lastItemsLength = items.length;

    Widget buildBlock(BuildContext context, af.Node node) {
      final child = state.renderer.build(context, node);
      return wrapper == null
          ? child
          : wrapper(context, node: node, child: child);
    }

    Widget buildItem(BuildContext context, int position) {
      final scrollable = Scrollable.maybeOf(context);
      if (scrollable != null) {
        state.updateAutoScroller(scrollable);
        widget.onScrollable?.call(scrollable);
      }

      final node = items[position];
      final row = diaryThumbnailRowAt(items, position);
      if (row.start != position) {
        return const SizedBox.shrink();
      }

      final siblingDependent =
          node.type == af.NumberedListBlockKeys.type ||
          node.type == af.BulletedListBlockKeys.type ||
          node.type == af.QuoteBlockKeys.type;
      final inGrid = diaryThumbnailRowInGrid(items, row);
      final List<af.Node> rowNodes;
      final Object? align;
      final int offsetInRun;
      final int runLength;
      if (inGrid) {
        rowNodes = <af.Node>[
          for (var i = row.start; i < row.end; i++) items[i],
        ];
        align = node.attributes['align'];
        final run = diaryThumbnailRunAt(items, position);
        offsetInRun = run == null ? -1 : row.start - run.start;
        runLength = run == null ? -1 : run.end - run.start;
      } else {
        rowNodes = const <af.Node>[];
        align = null;
        offsetInRun = -1;
        runLength = -1;
      }

      Widget content;
      if (!siblingDependent) {
        final cached = _itemCache[node];
        if (cached != null &&
            cached.matches(
              nodeType: node.type,
              inGrid: inGrid,
              align: align,
              offsetInRun: offsetInRun,
              runLength: runLength,
              rowNodes: rowNodes,
            )) {
          content = cached.widget;
        } else {
          content = _wrapColumnWidth(
            config,
            inGrid
                ? DiaryThumbnailRowView(
                    align: align,
                    nodes: rowNodes,
                    children: <Widget>[
                      for (final item in rowNodes) buildBlock(context, item),
                    ],
                  )
                : buildBlock(context, node),
          );
          _itemCache[node] = _CachedSliverItem(
            nodeType: node.type,
            inGrid: inGrid,
            align: align,
            offsetInRun: offsetInRun,
            runLength: runLength,
            rowNodes: rowNodes,
            widget: content,
          );
        }
      } else {
        content = _wrapColumnWidth(config, buildBlock(context, node));
      }

      return _SliverBlockMountTracker(
        key: ValueKey<int>(position),
        leaderIndex: position,
        endInclusive: row.end - 1,
        onMount: _onBlockMounted,
        onUnmount: _onBlockUnmounted,
        child: content,
      );
    }

    final tickerEnabled = TickerMode.valuesOf(context).enabled;
    final effectiveAnchor = _anchorIndex.clamp(
      0,
      items.isEmpty ? 0 : items.length - 1,
    );
    if (effectiveAnchor != _anchorIndex) {
      _anchorIndex = effectiveAnchor;
      _bridge._anchorIndex = effectiveAnchor;
    }

    final Key? centerKey = effectiveAnchor > 0
        ? ValueKey<String>(
            'diary-sliver-center-$_listGeneration-$effectiveAnchor',
          )
        : null;
    final bodyEndAnchor = SliverToBoxAdapter(
      key: _bodyEndSliverKey,
      child: const SizedBox.shrink(),
    );
    final List<Widget> slivers;
    if (effectiveAnchor == 0) {
      slivers = <Widget>[
        ...config.headerSlivers,
        if (config.bodyTopPadding > 0)
          SliverToBoxAdapter(child: SizedBox(height: config.bodyTopPadding)),
        SliverList.builder(
          key: ValueKey<String>('diary-sliver-body-$_listGeneration'),
          itemCount: items.length,
          addAutomaticKeepAlives: false,
          addRepaintBoundaries: true,
          itemBuilder: buildItem,
        ),
        bodyEndAnchor,
        if (config.bodyBottomPadding > 0)
          SliverToBoxAdapter(child: SizedBox(height: config.bodyBottomPadding)),
        ...config.footerSlivers,
      ];
    } else {
      // 中心锚定模式：center 之前为反向增长区（页头 + 上方块倒序展开），
      // center 为从 effectiveAnchor 起的正向正文列表，之后为正文结束锚点、底部留白与页尾。
      // 百万字日记远距离跳转只需单帧挂载视口附近 ~15 块，零中间块排版开销。
      slivers = <Widget>[
        ...config.headerSlivers,
        if (config.bodyTopPadding > 0)
          SliverToBoxAdapter(child: SizedBox(height: config.bodyTopPadding)),
        SliverList.builder(
          key: ValueKey<String>(
            'diary-sliver-before-$_listGeneration-$effectiveAnchor',
          ),
          itemCount: effectiveAnchor,
          addAutomaticKeepAlives: false,
          addRepaintBoundaries: true,
          itemBuilder: (BuildContext context, int pos) =>
              buildItem(context, effectiveAnchor - 1 - pos),
        ),
        SliverList.builder(
          key: centerKey,
          itemCount: items.length - effectiveAnchor,
          addAutomaticKeepAlives: false,
          addRepaintBoundaries: true,
          itemBuilder: (BuildContext context, int pos) =>
              buildItem(context, effectiveAnchor + pos),
        ),
        bodyEndAnchor,
        if (config.bodyBottomPadding > 0)
          SliverToBoxAdapter(child: SizedBox(height: config.bodyBottomPadding)),
        ...config.footerSlivers,
      ];
    }

    final readOnly = !widget.state.editable;
    final scrollView = DiarySelectionGestureGuard(
      editorState: widget.state,
      selectionServiceKey: widget.state.service.selectionServiceKey,
      pruneMobilePan: readOnly,
      restrictDesktopDragDevices: readOnly,
      isOffsetInBody: readOnly ? _isOffsetInBody : null,
      isOffsetOnDoubleTapText: readOnly ? _isOffsetOnDoubleTapText : null,
      isOffsetOnTripleTapText: readOnly ? _isOffsetOnTripleTapText : null,
      child: CustomScrollView(
        controller: widget.scrollController,
        center: centerKey,
        physics: config.physics,
        keyboardDismissBehavior: config.keyboardDismissBehavior,
        // 离屏翻页邻页与被上层路由遮挡的页面关闭预取缓存区，只保留首屏可见块，
        // 避免长日记作为邻页或底层路由时在后台额外挂载几十个离屏文本/媒体块。
        scrollCacheExtent: ScrollCacheExtent.pixels(
          tickerEnabled ? (config.cacheExtent ?? 480.0) : 0.0,
        ),
        slivers: slivers,
      ),
    );

    return DiaryMediaViewportScope(child: scrollView);
  }

  Iterable<af.Node> _mountedBodyNodes() sync* {
    final children = widget.node.children;
    for (final leader in _bridge.mountedLeaderIndices) {
      if (leader < 0 || leader >= children.length) continue;
      yield children[leader];
    }
  }

  /// 判断全局坐标 [global] 是否落在已挂载正文块的纵向区间内：排除页头（头图、
  /// 标题、元信息）与页尾（最后编辑于、反链、留言、AI 回应、上下篇卡片），
  /// 防止在这些区域点击、双击或拖选时被上游 `getNodeInOffset` 夹取并误选正文
  /// 首段或末段，同时把指针原样让给内层 `AppSelectionArea`（如标题）与按钮。
  bool _isOffsetInBody(Offset global) {
    final children = widget.node.children;
    if (children.isEmpty || _bridge.mountedLeaderIndices.isEmpty) {
      return false;
    }
    var minTop = double.infinity;
    var maxBottom = double.negativeInfinity;
    var measuredAny = false;
    for (final leader in _bridge.mountedLeaderIndices) {
      if (leader < 0 || leader >= children.length) continue;
      final box = children[leader].key.currentContext?.findRenderObject();
      if (box is! RenderBox || !box.attached || !box.hasSize) continue;
      measuredAny = true;
      final top = box.localToGlobal(Offset.zero).dy;
      final bottom = top + box.size.height;
      if (top < minTop) minTop = top;
      if (bottom > maxBottom) maxBottom = bottom;
    }
    if (!measuredAny) return true;
    // 首末块各留 4dp 贴边容差（小于标题与正文最小间距及页尾间距），贴着首行上缘
    // 或末行下缘起手拖选仍顺手，同时绝不波及页头标题与页尾区域。
    return global.dy >= minTop - 4 && global.dy <= maxBottom + 4;
  }

  bool _isOffsetOnDoubleTapText(Offset global) => diaryHasTextHitAt(
    widget.state,
    global,
    roots: _mountedBodyNodes(),
    requireLineHorizontal: true,
  );

  bool _isOffsetOnTripleTapText(Offset global) =>
      diaryHasTextHitAt(widget.state, global, roots: _mountedBodyNodes());

  /// 与 `DiaryPreviewColumn` 逐像素对齐：开启“限制正文宽度”时用固定宽度的居中盒，
  /// 左右留白画在列内，与标题、信息栏左缘完全对齐。
  Widget _wrapColumnWidth(DiarySliverPageConfig config, Widget child) {
    final padded = config.bodyHorizontalPadding == 0
        ? child
        : Padding(
            padding: EdgeInsets.symmetric(
              horizontal: config.bodyHorizontalPadding,
            ),
            child: child,
          );
    final maxWidth = config.bodyMaxWidth;
    if (maxWidth == null) return padded;
    return Align(
      alignment: Alignment.topCenter,
      child: SizedBox(width: maxWidth, child: padded),
    );
  }
}

/// 轻量生命周期探针：在 `SliverList.builder` 挂载/回收顶层块时零轮询汇报下标。
class _SliverBlockMountTracker extends StatefulWidget {
  const _SliverBlockMountTracker({
    super.key,
    required this.leaderIndex,
    required this.endInclusive,
    required this.onMount,
    required this.onUnmount,
    required this.child,
  });

  final int leaderIndex;
  final int endInclusive;
  final void Function(int leaderIndex, int endInclusive) onMount;
  final void Function(int leaderIndex) onUnmount;
  final Widget child;

  @override
  State<_SliverBlockMountTracker> createState() =>
      _SliverBlockMountTrackerState();
}

class _SliverBlockMountTrackerState extends State<_SliverBlockMountTracker> {
  @override
  void initState() {
    super.initState();
    widget.onMount(widget.leaderIndex, widget.endInclusive);
  }

  @override
  void didUpdateWidget(_SliverBlockMountTracker oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.leaderIndex != widget.leaderIndex ||
        oldWidget.endInclusive != widget.endInclusive) {
      if (oldWidget.leaderIndex != widget.leaderIndex) {
        oldWidget.onUnmount(oldWidget.leaderIndex);
      }
      widget.onMount(widget.leaderIndex, widget.endInclusive);
    }
  }

  @override
  void dispose() {
    widget.onUnmount(widget.leaderIndex);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
