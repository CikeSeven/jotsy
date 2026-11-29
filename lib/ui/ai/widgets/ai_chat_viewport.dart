// 反向顶对齐视口（[TopAlignedReverseViewport]）与对话滚动容器（[AiChatScrollView]）。
//
// 为什么不直接用普通的 `ListView(reverse: false)` 或 `ListView(reverse: true)`：
// - 正向列表打开数千条消息的对话时，必须先从顶部一路量到末尾才能定位到底部，
//   流式期间每次增高还会触发第二次排版把位置拉回底部，加载更早历史更是会整屏跳动。
// - 标准反向列表（`AxisDirection.up`）天然把 `pixels = 0` 锚定在最新消息，
//   打开 5,000 条消息也是 O(1) 只排版底部一屏、加载更早消息零跳动、键盘升起零跳动；
//   但它的默认缺点是消息不足一屏时内容贴在底栏上方，不符合视觉预期。
//
// 本组件在 `RenderViewport.performLayout()` 结束后，仅当 `axisDirection == up`
// 且全部 sliver 总高度小于视口高度时，统一把每个子 sliver 的
// `SliverPhysicalParentData.paintOffset` 向上平移 `size.height - totalScrollExtent`。
// Flutter 的绘制（`paintOffsetOf`）、命中测试（`hitTestChildren`）、变换
// （`applyPaintTransform`）与无障碍语义全部读取该 `paintOffset`，因此短对话从顶部
// 自然排起，长到超过一屏时 C0/C1 连续无缝过渡到贴底锚定，无二次排版、无闪烁。
//
// 同时支持流式锚点冻结：当用户向上翻看历史（`freezeAnchor == true`）而底部进行中的
// 回答 sliver 高度变化时，把高度增量补偿到 `offset.correctBy`，正在读的历史消息
// 像素级纹丝不动。

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// 用于 AI 消息流的反向顶对齐滚动视图。
class AiChatScrollView extends CustomScrollView {
  const AiChatScrollView({
    super.key,
    super.controller,
    super.physics,
    super.scrollBehavior,
    super.scrollCacheExtent,
    super.clipBehavior,
    super.slivers,
    this.freezeAnchorSliverIndex,
    this.freezeAnchorToken,
    this.freezeAnchor = false,
  }) : super(reverse: true);

  /// 需要监控高度变化以冻结历史阅读位置的 sliver 索引（通常为进行中回答）。
  final int? freezeAnchorSliverIndex;

  /// 当前进行中回答的唯一标识；为空或变化（回答落库接管位置）时不补偿减量。
  final String? freezeAnchorToken;

  /// 是否冻结历史阅读位置（用户已离开底部时为 true）。
  final bool freezeAnchor;

  @override
  Widget buildViewport(
    BuildContext context,
    ViewportOffset offset,
    AxisDirection axisDirection,
    List<Widget> slivers,
  ) {
    return TopAlignedReverseViewport(
      axisDirection: axisDirection,
      offset: offset,
      scrollCacheExtent: scrollCacheExtent,
      center: center,
      anchor: anchor,
      paintOrder: paintOrder,
      clipBehavior: clipBehavior,
      freezeAnchorSliverIndex: freezeAnchorSliverIndex,
      freezeAnchorToken: freezeAnchorToken,
      freezeAnchor: freezeAnchor,
      slivers: slivers,
    );
  }
}

/// 反向（`AxisDirection.up`）但在内容不足一屏时顶对齐的 [Viewport]。
class TopAlignedReverseViewport extends Viewport {
  TopAlignedReverseViewport({
    super.key,
    super.axisDirection = AxisDirection.up,
    super.crossAxisDirection,
    super.anchor = 0.0,
    required super.offset,
    super.center,
    super.scrollCacheExtent,
    super.paintOrder = SliverPaintOrder.firstIsTop,
    super.clipBehavior = Clip.hardEdge,
    super.slivers = const <Widget>[],
    this.freezeAnchorSliverIndex,
    this.freezeAnchorToken,
    this.freezeAnchor = false,
  });

  final int? freezeAnchorSliverIndex;
  final String? freezeAnchorToken;
  final bool freezeAnchor;

  @override
  RenderViewport createRenderObject(BuildContext context) {
    return RenderTopAlignedReverseViewport(
      axisDirection: axisDirection,
      crossAxisDirection:
          crossAxisDirection ??
          Viewport.getDefaultCrossAxisDirection(context, axisDirection),
      anchor: anchor,
      offset: offset,
      scrollCacheExtent: scrollCacheExtent,
      paintOrder: paintOrder,
      clipBehavior: clipBehavior,
      freezeAnchorSliverIndex: freezeAnchorSliverIndex,
      freezeAnchorToken: freezeAnchorToken,
      freezeAnchor: freezeAnchor,
    );
  }

  @override
  void updateRenderObject(
    BuildContext context,
    covariant RenderTopAlignedReverseViewport renderObject,
  ) {
    super.updateRenderObject(context, renderObject);
    renderObject
      ..freezeAnchorSliverIndex = freezeAnchorSliverIndex
      ..freezeAnchorToken = freezeAnchorToken
      ..freezeAnchor = freezeAnchor;
  }
}

class RenderTopAlignedReverseViewport extends RenderViewport {
  RenderTopAlignedReverseViewport({
    super.axisDirection,
    required super.crossAxisDirection,
    required super.offset,
    super.anchor,
    super.scrollCacheExtent,
    super.paintOrder,
    super.clipBehavior,
    this.freezeAnchorSliverIndex,
    this.freezeAnchorToken,
    this.freezeAnchor = false,
  });

  int? freezeAnchorSliverIndex;
  String? freezeAnchorToken;
  bool freezeAnchor;

  int? _lastFreezeSliverIndex;
  String? _lastFreezeToken;
  double _lastFreezeExtent = 0;

  double? _measureFreezeAnchorExtent() {
    final targetIndex = freezeAnchorSliverIndex;
    if (targetIndex == null || targetIndex < 0) return null;
    var index = 0;
    RenderSliver? child = firstChild;
    while (child != null) {
      if (index == targetIndex) {
        final extent = child.geometry?.scrollExtent;
        return extent != null && extent.isFinite ? extent : null;
      }
      child = childAfter(child);
      index++;
    }
    return null;
  }

  @override
  void performLayout() {
    super.performLayout();

    // 1. 流式锚点冻结：用户正在翻看历史时，如果底部进行中回答的 sliver 变高/变矮，
    // 把差值补偿进滚动偏移再按新偏移排版一次，避免历史内容上下滑动。
    final targetIndex = freezeAnchorSliverIndex;
    final token = freezeAnchorToken;
    final currentExtent = token == null ? null : _measureFreezeAnchorExtent();
    if (token != null && currentExtent != null) {
      if (targetIndex == _lastFreezeSliverIndex &&
          token == _lastFreezeToken &&
          freezeAnchor &&
          offset.hasPixels &&
          offset.pixels > 0) {
        final delta = currentExtent - _lastFreezeExtent;
        if (delta.abs() >= 0.5) {
          final next = offset.pixels + delta;
          // 减量超出当前偏移时夹逼到 0，避免残留细小偏移。
          final applied = next >= 0 ? delta : -offset.pixels;
          _lastFreezeExtent = currentExtent;
          if (applied.abs() >= 0.5) {
            offset.correctBy(applied);
            super.performLayout();
          }
        }
      } else {
        _lastFreezeSliverIndex = targetIndex;
        _lastFreezeToken = token;
        _lastFreezeExtent = currentExtent;
      }
    } else {
      _lastFreezeSliverIndex = null;
      _lastFreezeToken = null;
      _lastFreezeExtent = 0;
    }

    // 2. 短内容顶对齐：仅在竖向反向视口、anchor == 0 且总内容不足一屏时向上平移。
    if (axisDirection != AxisDirection.up || anchor != 0.0) return;

    var totalScrollExtent = 0.0;
    RenderSliver? child = firstChild;
    while (child != null) {
      final geometry = child.geometry;
      if (geometry == null || !geometry.scrollExtent.isFinite) return;
      totalScrollExtent += geometry.scrollExtent;
      if (totalScrollExtent >= size.height) return;
      child = childAfter(child);
    }

    final shift = size.height - totalScrollExtent;
    if (shift <= 0.0) return;

    child = firstChild;
    while (child != null) {
      final parentData = child.parentData! as SliverPhysicalParentData;
      final current = parentData.paintOffset;
      parentData.paintOffset = Offset(current.dx, current.dy - shift);
      child = childAfter(child);
    }
  }
}
