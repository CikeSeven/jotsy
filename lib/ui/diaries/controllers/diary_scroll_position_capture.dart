// 预览页（CustomScrollView）与阅读式编辑页（ScrollablePositionedList）的滚动
// 位置捕获与目标换算（纯坐标几何计算，不持有定时器或订阅）。
//
// 输入：滚动容器（ScrollController / DiaryEditorScrollHandle）与当前正文文档。
// 输出：语义滚动锚点 [DiaryScrollPosition] 或恢复目标像素 / 虚拟列表项下标。
// 无副作用。

import 'dart:math' as math;

import 'package:appflowy_editor/appflowy_editor.dart' as af;
import 'package:flutter/widgets.dart';

import '../models/diary_scroll_position.dart';
import '../models/diary_thumbnail_rows.dart';
import '../widgets/diary_editor/diary_editor.dart';
import '../widgets/diary_editor/diary_sliver_page.dart';

/// 捕获结果：区分“尚未布局不可测”（不覆盖旧记录）与“停在最顶端”（清除旧记录）。
typedef DiaryScrollCaptureResult = ({
  bool measurable,
  DiaryScrollPosition? position,
});

/// 预览页恢复换算结果：[waitingForInlineLayout] 为真表示内联正文首帧尚未展开
/// 到真实高度，应等布局高度回填后再落位；[needsRefinement] 为真表示虚拟化列表
/// 尚未挂载目标块，需先跳至估算位置让 `SliverList.builder` 挂载邻近块，再于下帧校正。
typedef DiaryPreviewScrollResolve = ({
  double? targetPixels,
  bool waitingForInlineLayout,
  bool needsRefinement,
});

/// 编辑页虚拟列表单步恢复结果。
typedef DiaryEditorScrollResolve = ({
  bool itemMounted,
  int targetItemIndex,
  double? targetPixels,
});

/// 从预览页的 `CustomScrollView` 捕获当前视口顶缘的语义锚点。
DiaryScrollCaptureResult capturePreviewScrollPosition(
  ScrollController scrollController,
  af.Document document,
) {
  if (!scrollController.hasClients || scrollController.positions.length != 1) {
    return (measurable: false, position: null);
  }
  final pos = scrollController.position;
  if (!pos.hasPixels || !pos.hasContentDimensions) {
    return (measurable: false, position: null);
  }
  if (pos.pixels - pos.minScrollExtent <= 1.0) {
    return (measurable: true, position: null);
  }
  final viewportBox = _viewportRenderBox(pos);
  if (viewportBox == null) {
    return (measurable: false, position: null);
  }
  final children = document.root.children;
  if (children.isEmpty) {
    return (
      measurable: true,
      position: DiaryScrollPosition.header(offset: pos.pixels),
    );
  }
  final bridge = diarySliverPageBridgeOf(scrollController);
  if (bridge != null && bridge.isAttached) {
    return _captureVirtualizedPreviewScrollPosition(
      pos,
      viewportBox,
      children,
      bridge,
    );
  }
  final leaders = _leaderBlockIndices(children);
  final firstBox = _nodeRenderBox(children[leaders.first]);
  if (firstBox == null) {
    // 空正文在预览页渲染提示文案而非 DiaryEditor，退回页头像素偏移。
    return (
      measurable: true,
      position: DiaryScrollPosition.header(offset: pos.pixels),
    );
  }
  // 以 viewportBox 为祖先换算本地坐标：路由转场（缩放 / 容器展开）期间外层带缩放，
  // 用屏幕全局坐标相减会引入缩放误差，而相对视口本地坐标始终精确。
  final firstTop = _topInViewport(firstBox, viewportBox);
  if (firstTop > 0.5) {
    return (
      measurable: true,
      position: DiaryScrollPosition.header(offset: pos.pixels),
    );
  }

  // 顶层块在 DiaryInlinePage 的 Column 中自上而下严格有序，O(log N) 二分定位
  // 第一个底缘仍在视口顶缘之下的块。
  var lo = 0;
  var hi = leaders.length;
  var fellBack = false;
  while (lo < hi) {
    final mid = (lo + hi) >> 1;
    final box = _nodeRenderBox(children[leaders[mid]]);
    if (box == null) {
      fellBack = true;
      break;
    }
    final bottom = _topInViewport(box, viewportBox) + box.size.height;
    if (bottom <= 0.5) {
      lo = mid + 1;
    } else {
      hi = mid;
    }
  }
  if (fellBack) {
    lo = leaders.length;
    for (var i = 0; i < leaders.length; i += 1) {
      final box = _nodeRenderBox(children[leaders[i]]);
      if (box == null) continue;
      final bottom = _topInViewport(box, viewportBox) + box.size.height;
      if (bottom > 0.5) {
        lo = i;
        break;
      }
    }
  }

  if (lo < leaders.length) {
    final blockIndex = leaders[lo];
    final box = _nodeRenderBox(children[blockIndex]);
    if (box != null) {
      final top = _topInViewport(box, viewportBox);
      final height = box.size.height;
      final offset = -top;
      final fraction = height > 1.0 && offset > 0
          ? (offset / height).clamp(0.0, 1.0)
          : null;
      return (
        measurable: true,
        position: DiaryScrollPosition.block(
          blockIndex: blockIndex,
          offset: offset,
          blockFraction: fraction,
        ),
      );
    }
  }

  // 所有正文块均已滚出视口上方：落入页尾区域，记录相对正文末块底缘的距离。
  for (var i = leaders.length - 1; i >= 0; i -= 1) {
    final box = _nodeRenderBox(children[leaders[i]]);
    if (box == null) continue;
    final lastBottom = _topInViewport(box, viewportBox) + box.size.height;
    return (
      measurable: true,
      position: DiaryScrollPosition.footer(offset: math.max(0.0, -lastBottom)),
    );
  }
  return (
    measurable: true,
    position: DiaryScrollPosition.header(offset: pos.pixels),
  );
}

/// 虚拟化预览页（`DiarySliverPageBuilder`）的 O(可见块数) 锚点捕获：
/// 只检查 `SliverList.builder` 当前挂载的 ~15–25 块，不在超长日记里拷贝或扫描全表。
DiaryScrollCaptureResult _captureVirtualizedPreviewScrollPosition(
  ScrollPosition pos,
  RenderBox viewportBox,
  List<af.Node> children,
  DiarySliverPageBridge bridge,
) {
  final firstBox = _nodeRenderBox(children.first);
  if (firstBox != null) {
    final firstTop = _topInViewport(firstBox, viewportBox);
    if (firstTop > 0.5) {
      return (
        measurable: true,
        position: DiaryScrollPosition.header(
          offset: math.max(0.0, pos.pixels - pos.minScrollExtent),
        ),
      );
    }
  }

  RenderBox? lastMountedBox;
  for (final blockIndex in bridge.mountedLeaderIndices) {
    if (blockIndex < 0 || blockIndex >= children.length) continue;
    final box = _nodeRenderBox(children[blockIndex]);
    if (box == null) continue;
    lastMountedBox = box;
    final top = _topInViewport(box, viewportBox);
    final height = box.size.height;
    if (top + height > 0.5) {
      final offset = -top;
      final fraction = height > 1.0 && offset > 0
          ? (offset / height).clamp(0.0, 1.0)
          : null;
      return (
        measurable: true,
        position: DiaryScrollPosition.block(
          blockIndex: blockIndex,
          offset: offset,
          blockFraction: fraction,
        ),
      );
    }
  }

  // 所有已挂载正文块都已滚出视口上方，或正文末排（如末尾并排小图行）已卸载：
  // 直接以不依赖末块挂载的正文结束锚点计算页尾偏移，避免回退为 0 导致恢复时跳底。
  final bodyEndDocY = bridge.bodyEndDocOffset();
  if (bodyEndDocY != null) {
    if (pos.pixels >= bodyEndDocY - 0.5) {
      return (
        measurable: true,
        position: DiaryScrollPosition.footer(
          offset: math.max(0.0, pos.pixels - bodyEndDocY),
        ),
      );
    }
    return (
      measurable: true,
      position: DiaryScrollPosition.header(
        offset: math.max(0.0, pos.pixels - pos.minScrollExtent),
      ),
    );
  }

  if (lastMountedBox != null) {
    final lastBottom =
        _topInViewport(lastMountedBox, viewportBox) +
        lastMountedBox.size.height;
    return (
      measurable: true,
      position: DiaryScrollPosition.footer(offset: math.max(0.0, -lastBottom)),
    );
  }

  return (
    measurable: true,
    position: DiaryScrollPosition.header(
      offset: math.max(0.0, pos.pixels - pos.minScrollExtent),
    ),
  );
}

/// 将语义锚点 [target] 换算为预览页 `CustomScrollView` 的目标像素位置。
DiaryPreviewScrollResolve resolvePreviewScrollPixels(
  ScrollController scrollController,
  af.Document document,
  DiaryScrollPosition target,
) {
  if (!scrollController.hasClients || scrollController.positions.length != 1) {
    return (
      targetPixels: null,
      waitingForInlineLayout: true,
      needsRefinement: false,
    );
  }
  final pos = scrollController.position;
  if (!pos.hasPixels || !pos.hasContentDimensions) {
    return (
      targetPixels: null,
      waitingForInlineLayout: true,
      needsRefinement: false,
    );
  }
  if (target.isAtTop) {
    return (
      targetPixels: pos.minScrollExtent,
      waitingForInlineLayout: false,
      needsRefinement: false,
    );
  }
  final viewportBox = _viewportRenderBox(pos);
  if (viewportBox == null) {
    return (
      targetPixels: null,
      waitingForInlineLayout: true,
      needsRefinement: false,
    );
  }
  final children = document.root.children;
  final bridge = diarySliverPageBridgeOf(scrollController);
  if (bridge != null && bridge.isAttached) {
    return _resolveVirtualizedPreviewScrollPixels(
      pos,
      viewportBox,
      document,
      children,
      bridge,
      target,
    );
  }
  final leaders = _leaderBlockIndices(children);

  // 内联正文首帧高度暂为 1px，其内部块实际底缘会远大于外层滚动视图已上报的总高。
  RenderBox? lastBox;
  for (var i = leaders.length - 1; i >= 0; i -= 1) {
    final box = _nodeRenderBox(children[leaders[i]]);
    if (box != null) {
      lastBox = box;
      break;
    }
  }
  final double? lastDocBottom = lastBox == null
      ? null
      : _topInViewport(lastBox, viewportBox) + lastBox.size.height + pos.pixels;
  final inlineStillExpanding =
      lastDocBottom != null &&
      lastDocBottom > pos.maxScrollExtent + pos.viewportDimension + 2.0;

  double rawTarget;
  switch (target.kind) {
    case DiaryScrollAnchorKind.header:
      rawTarget = target.offset;
    case DiaryScrollAnchorKind.block:
      if (children.isEmpty) {
        rawTarget = pos.minScrollExtent;
      } else {
        final clampedIndex = target.blockIndex.clamp(0, children.length - 1);
        final leader = diaryThumbnailRowLeader(document.root, clampedIndex);
        final box = _nodeRenderBox(children[leader]);
        if (box == null) {
          // 空正文在预览页不挂载 DiaryEditor：回退到页头偏移或顶缘。
          return (
            targetPixels: target.offset.clamp(
              pos.minScrollExtent,
              pos.maxScrollExtent,
            ),
            waitingForInlineLayout: false,
            needsRefinement: false,
          );
        }
        final docTop = _topInViewport(box, viewportBox) + pos.pixels;
        rawTarget = docTop + target.resolveBlockOffset(box.size.height);
      }
    case DiaryScrollAnchorKind.footer:
      if (lastDocBottom == null) {
        rawTarget = pos.maxScrollExtent;
      } else {
        rawTarget = lastDocBottom + target.offset;
      }
  }

  final clamped = rawTarget.clamp(pos.minScrollExtent, pos.maxScrollExtent);
  return (
    targetPixels: clamped,
    waitingForInlineLayout: inlineStillExpanding,
    needsRefinement: false,
  );
}

DiaryPreviewScrollResolve _resolveVirtualizedPreviewScrollPixels(
  ScrollPosition pos,
  RenderBox viewportBox,
  af.Document document,
  List<af.Node> children,
  DiarySliverPageBridge bridge,
  DiaryScrollPosition target,
) {
  switch (target.kind) {
    case DiaryScrollAnchorKind.header:
      return (
        targetPixels: (pos.minScrollExtent + target.offset).clamp(
          pos.minScrollExtent,
          pos.maxScrollExtent,
        ),
        waitingForInlineLayout: false,
        needsRefinement: false,
      );
    case DiaryScrollAnchorKind.block:
      if (children.isEmpty) {
        return (
          targetPixels: pos.minScrollExtent,
          waitingForInlineLayout: false,
          needsRefinement: false,
        );
      }
      final clampedIndex = target.blockIndex.clamp(0, children.length - 1);
      final leader = diaryThumbnailRowLeader(document.root, clampedIndex);
      final box = _nodeRenderBox(children[leader]);
      if (box != null) {
        final docTop = _topInViewport(box, viewportBox) + pos.pixels;
        final rawTarget = docTop + target.resolveBlockOffset(box.size.height);
        return (
          targetPixels: rawTarget.clamp(
            pos.minScrollExtent,
            pos.maxScrollExtent,
          ),
          waitingForInlineLayout: false,
          needsRefinement: false,
        );
      }
      final estimated = bridge.estimateDocTopForBlock(leader);
      if (estimated == null) {
        return (
          targetPixels: null,
          waitingForInlineLayout: true,
          needsRefinement: false,
        );
      }
      return (
        targetPixels: estimated.clamp(pos.minScrollExtent, pos.maxScrollExtent),
        waitingForInlineLayout: false,
        needsRefinement: true,
      );
    case DiaryScrollAnchorKind.footer:
      if (children.isEmpty) {
        return (
          targetPixels: pos.maxScrollExtent,
          waitingForInlineLayout: false,
          needsRefinement: false,
        );
      }
      final bodyEndDocY = bridge.bodyEndDocOffset();
      if (bodyEndDocY != null) {
        final targetPixels = (bodyEndDocY + target.offset).clamp(
          pos.minScrollExtent,
          pos.maxScrollExtent,
        );
        // 视口尚未接近正文末尾时，SliverList.builder 的累计高度仍含估算成分；
        // 先跳至目标位置让正文布局实测，下一帧再以实测正文结束锚点复核。
        final nearEnd =
            bridge.isNearBodyEnd() &&
            pos.pixels >= bodyEndDocY - pos.viewportDimension - 1.0;
        return (
          targetPixels: targetPixels,
          waitingForInlineLayout: false,
          needsRefinement: !nearEnd,
        );
      }
      final lastLeader = diaryThumbnailRowLeader(
        document.root,
        children.length - 1,
      );
      final lastBox = _nodeRenderBox(children[lastLeader]);
      if (lastBox != null) {
        final lastBottom =
            _topInViewport(lastBox, viewportBox) +
            lastBox.size.height +
            pos.pixels;
        return (
          targetPixels: (lastBottom + target.offset).clamp(
            pos.minScrollExtent,
            pos.maxScrollExtent,
          ),
          waitingForInlineLayout: false,
          needsRefinement: false,
        );
      }
      // 末块尚未挂载：先跳至末尾，下一帧再校正。
      return (
        targetPixels: pos.maxScrollExtent,
        waitingForInlineLayout: false,
        needsRefinement: true,
      );
  }
}

/// 从编辑页的 `ScrollablePositionedList` 捕获当前视口顶缘的语义锚点。
DiaryScrollCaptureResult captureEditorScrollPosition(
  DiaryEditorScrollHandle scrollHandle,
  af.Document document,
) {
  if (!scrollHandle.isAttached) {
    return (measurable: false, position: null);
  }
  final items = scrollHandle.visibleItems;
  final totalItems = scrollHandle.itemCount;
  final pos = scrollHandle.scrollPosition;
  final vh =
      pos?.viewportDimension ?? scrollHandle.viewportBox?.size.height ?? 0.0;
  if (items.isEmpty || totalItems <= 0 || vh <= 0) {
    return (measurable: false, position: null);
  }
  final sorted = List<DiaryEditorVisibleItem>.of(items)
    ..sort((a, b) => a.index.compareTo(b.index));
  final hasHeader = scrollHandle.hasHeader;
  final blockStart = hasHeader ? 1 : 0;
  final blockCount = document.root.children.length;
  final footerIndex = blockStart + blockCount;

  DiaryEditorVisibleItem? topItem;
  for (final item in sorted) {
    if (item.trailingEdge <= 0.0005) continue;
    // 并排小图的非首张在虚拟列表中为空占位（高度 0），跳过以免把锚点落在空项上。
    if (item.index >= blockStart &&
        item.index < footerIndex &&
        (item.trailingEdge - item.leadingEdge).abs() < 0.0005) {
      final rawBlock = item.index - blockStart;
      if (rawBlock < blockCount &&
          diaryThumbnailRowLeader(document.root, rawBlock) != rawBlock) {
        continue;
      }
    }
    topItem = item;
    break;
  }
  topItem ??= sorted.last;

  if (hasHeader && topItem.index == 0) {
    final headerOffset = -topItem.leadingEdge * vh;
    if (headerOffset <= 1.0) {
      return (measurable: true, position: null);
    }
    return (
      measurable: true,
      position: DiaryScrollPosition.header(offset: headerOffset),
    );
  }

  if (topItem.index >= blockStart &&
      topItem.index < footerIndex &&
      blockCount > 0) {
    final rawBlock = (topItem.index - blockStart).clamp(0, blockCount - 1);
    final blockIndex = diaryThumbnailRowLeader(document.root, rawBlock);
    final offset = -topItem.leadingEdge * vh;
    final blockHeight = (topItem.trailingEdge - topItem.leadingEdge) * vh;
    final fraction = blockHeight > 1.0 && offset > 0
        ? (offset / blockHeight).clamp(0.0, 1.0)
        : null;
    return (
      measurable: true,
      position: DiaryScrollPosition.block(
        blockIndex: blockIndex,
        offset: offset,
        blockFraction: fraction,
      ),
    );
  }

  final footerOffset = math.max(0.0, -topItem.leadingEdge * vh);
  return (
    measurable: true,
    position: DiaryScrollPosition.footer(offset: footerOffset),
  );
}

/// 计算编辑页首帧挂载 `ScrollablePositionedList` 时的初始项下标。
int resolveEditorInitialScrollIndex(
  af.Document document,
  DiaryScrollPosition? target, {
  bool hasHeader = true,
}) {
  if (target == null || target.isAtTop) return 0;
  final blockStart = hasHeader ? 1 : 0;
  final blockCount = document.root.children.length;
  final footerIndex = blockStart + blockCount;
  switch (target.kind) {
    case DiaryScrollAnchorKind.header:
      return 0;
    case DiaryScrollAnchorKind.block:
      if (blockCount == 0) return 0;
      final clamped = target.blockIndex.clamp(0, blockCount - 1);
      final leader = diaryThumbnailRowLeader(document.root, clamped);
      return blockStart + leader;
    case DiaryScrollAnchorKind.footer:
      return footerIndex;
  }
}

/// 将语义锚点 [target] 换算为编辑页虚拟列表的跳转项与细调像素位置。
DiaryEditorScrollResolve resolveEditorScrollStep(
  DiaryEditorScrollHandle scrollHandle,
  af.Document document,
  DiaryScrollPosition target,
) {
  final targetItemIndex = resolveEditorInitialScrollIndex(
    document,
    target,
    hasHeader: scrollHandle.hasHeader,
  );
  DiaryEditorVisibleItem? mounted;
  for (final item in scrollHandle.visibleItems) {
    if (item.index == targetItemIndex) {
      mounted = item;
      break;
    }
  }
  if (mounted == null) {
    return (
      itemMounted: false,
      targetItemIndex: targetItemIndex,
      targetPixels: null,
    );
  }
  final pos = scrollHandle.scrollPosition;
  if (pos == null ||
      !pos.hasPixels ||
      !pos.hasContentDimensions ||
      pos.viewportDimension <= 0) {
    return (
      itemMounted: true,
      targetItemIndex: targetItemIndex,
      targetPixels: null,
    );
  }
  final vh = pos.viewportDimension;
  final actualTop = mounted.leadingEdge * vh;
  final itemHeight = (mounted.trailingEdge - mounted.leadingEdge) * vh;
  final desiredOffset = target.kind == DiaryScrollAnchorKind.block
      ? target.resolveBlockOffset(itemHeight)
      : target.offset;
  final delta = actualTop + desiredOffset;
  final clamped = (pos.pixels + delta).clamp(
    pos.minScrollExtent,
    pos.maxScrollExtent,
  );
  return (
    itemMounted: true,
    targetItemIndex: targetItemIndex,
    targetPixels: clamped,
  );
}

List<int> _leaderBlockIndices(List<af.Node> children) {
  if (children.isEmpty) return const <int>[];
  final rows = diaryThumbnailRows(children);
  return <int>[
    for (var i = 0; i < children.length; i += 1)
      if (rows[i].start == i) i,
  ];
}

RenderBox? _nodeRenderBox(af.Node node) {
  final render = node.key.currentContext?.findRenderObject();
  if (render is RenderBox && render.attached && render.hasSize) {
    return render;
  }
  return null;
}

RenderBox? _viewportRenderBox(ScrollPosition pos) {
  final render = pos.context.storageContext.findRenderObject();
  if (render is RenderBox && render.attached && render.hasSize) {
    return render;
  }
  return null;
}

/// 块 [box] 顶边在视口 [viewportBox] 自身坐标系下的纵坐标，不受外层路由缩放影响。
double _topInViewport(RenderBox box, RenderBox viewportBox) =>
    box.localToGlobal(Offset.zero, ancestor: viewportBox).dy;
