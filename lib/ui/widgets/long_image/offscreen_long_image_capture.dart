import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import 'long_image_capture_scope.dart';
import 'long_image_media_settler.dart';
import 'tiled_boundary_capture.dart';

/// 在根 [Overlay] 里挂出一棵屏幕不可见的完整无滚动子树，等待布局稳定后按带
/// 激活媒体并分带光栅化导出 PNG 长图。
///
/// - 输入：宿主 [context]、目标逻辑宽度 [logicalWidth]、期望像素比、不透明底色
///   [background] 与无滚动内容构建器 [builder]；
/// - 输出：标准 RGB PNG 字节；
/// - 副作用：捕获期间在根 Overlay 插入零可视面积的离屏入口，结束后立即移除。
///
/// 宿主页面不受任何影响（不滚动、不隐藏顶栏、不改变现有页面状态）。通过
/// [LongImageCaptureScope] 门控正文图片与长图分片：预布局阶段仅以已探测的
/// 精确尺寸占位，分带渲染时只解码当前带相交的媒体并经 [LongImageMediaSettler]
/// 精确等待解码落定，彻底避免空白占位、半透明淡入、错位与多图 OOM。
Future<Uint8List> captureOffscreenLongImage({
  required BuildContext context,
  required double logicalWidth,
  required double pixelRatio,
  required Color background,
  required WidgetBuilder builder,
  int bandPixelHeight = kLongImageBandPixelHeight,
  int maxOutputHeight = kLongImageMaxOutputHeight,
  int maxOutputPixels = kLongImageMaxOutputPixels,
  Duration mediaTimeout = const Duration(seconds: 10),
}) async {
  if (!logicalWidth.isFinite || logicalWidth <= 0) {
    throw ArgumentError.value(logicalWidth, 'logicalWidth');
  }
  final overlay = Overlay.of(context, rootOverlay: true);
  final sourceMediaQuery = MediaQuery.of(context);
  final textDirection = Directionality.of(context);
  final capturedThemes = InheritedTheme.capture(
    from: context,
    to: overlay.context,
  );
  final opaqueBackground = background.withValues(alpha: 1);
  final controller = LongImageCaptureController();
  final dprNotifier = ValueNotifier<double>(pixelRatio);
  final settler = LongImageMediaSettler();

  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (BuildContext overlayContext) {
      return IgnorePointer(
        child: ExcludeSemantics(
          child: ExcludeFocus(
            child: HeroMode(
              enabled: false,
              child: Align(
                alignment: Alignment.topLeft,
                child: SizedBox.shrink(
                  child: ClipRect(
                    child: OverflowBox(
                      alignment: Alignment.topLeft,
                      minWidth: logicalWidth,
                      maxWidth: logicalWidth,
                      minHeight: 0,
                      maxHeight: double.infinity,
                      child: Directionality(
                        textDirection: textDirection,
                        child: capturedThemes.wrap(
                          ValueListenableBuilder<double>(
                            valueListenable: dprNotifier,
                            builder: (BuildContext context, double dpr, _) {
                              final mediaData = sourceMediaQuery.copyWith(
                                size: Size(
                                  logicalWidth,
                                  sourceMediaQuery.size.height,
                                ),
                                devicePixelRatio: dpr,
                                padding: EdgeInsets.zero,
                                viewPadding: EdgeInsets.zero,
                                viewInsets: EdgeInsets.zero,
                                disableAnimations: true,
                              );
                              return MediaQuery(
                                data: mediaData,
                                child: LongImageCaptureScope(
                                  controller: controller,
                                  child: TiledCaptureBoundary(
                                    key: controller.boundaryKey,
                                    child: ColoredBox(
                                      color: opaqueBackground,
                                      child: Builder(builder: builder),
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    },
  );

  overlay.insert(entry);
  try {
    final boundary = await _waitForStableLayout(
      controller,
      settler: settler,
      timeout: mediaTimeout,
    );
    final layout = resolveLongImageOutputLayout(
      boundary.size,
      requestedPixelRatio: pixelRatio,
      maxOutputHeight: maxOutputHeight,
      maxOutputPixels: maxOutputPixels,
    );
    if ((layout.pixelRatio - dprNotifier.value).abs() > 1e-3) {
      dprNotifier.value = layout.pixelRatio;
      await _waitForStableLayout(
        controller,
        settler: settler,
        timeout: mediaTimeout,
      );
    }
    return await rasterizeBoundaryInBands(
      boundary,
      pixelRatio: layout.pixelRatio,
      background: opaqueBackground,
      bandPixelHeight: bandPixelHeight,
      maxOutputHeight: maxOutputHeight,
      maxOutputPixels: maxOutputPixels,
      onBeforeBand: (LongImageCaptureBand band) async {
        controller.setBand(band);
        await _settleBand(
          controller,
          boundary: boundary,
          settler: settler,
          timeout: mediaTimeout,
        );
      },
    );
  } finally {
    entry.remove();
    entry.dispose();
    dprNotifier.dispose();
    controller.dispose();
  }
}

/// 安排并等待下一帧绘制完成（在 idle 态主动调 `scheduleFrame`，避免无人标脏时
/// `endOfFrame` 干等）。
Future<void> _nextFrame() async {
  final binding = SchedulerBinding.instance;
  if (binding.schedulerPhase == SchedulerPhase.idle &&
      !binding.hasScheduledFrame) {
    binding.scheduleFrame();
  }
  await WidgetsBinding.instance.endOfFrame;
}

/// 预布局收敛：等待离屏树完成首次完整布局（含 `DiaryInlinePageBuilder` 帧后
/// 回传正文自然高度、链接卡片异步查询与预布局阶段就已挂载的图片 / SVG）。
Future<RenderTiledCaptureBoundary> _waitForStableLayout(
  LongImageCaptureController controller, {
  required LongImageMediaSettler settler,
  required Duration timeout,
}) async {
  Size? previousSize;
  var stableFrames = 0;
  for (var round = 0; round < 20; round++) {
    await _nextFrame();
    final renderObject = controller.boundaryKey.currentContext
        ?.findRenderObject();
    if (renderObject is! RenderTiledCaptureBoundary ||
        !renderObject.attached ||
        !renderObject.hasSize) {
      continue;
    }
    final waitedTasks = await controller.waitForPendingTasks(timeout: timeout);
    final ctx = controller.boundaryKey.currentContext;
    if (ctx == null || !ctx.mounted) {
      throw StateError('Offscreen capture boundary unmounted during layout');
    }
    final waitedMedia = await settler.settle(ctx, timeout: timeout);
    final size = renderObject.size;
    final sameSize =
        previousSize != null &&
        (size.width - previousSize.width).abs() < 0.05 &&
        (size.height - previousSize.height).abs() < 0.05;
    previousSize = size;
    if (!waitedTasks &&
        !waitedMedia &&
        !renderObject.debugNeedsLayout &&
        !renderObject.debugNeedsPaint &&
        sameSize &&
        !size.isEmpty) {
      stableFrames++;
      if (stableFrames >= 2) {
        return renderObject;
      }
    } else {
      stableFrames = 0;
    }
  }
  final renderObject = controller.boundaryKey.currentContext
      ?.findRenderObject();
  if (renderObject is! RenderTiledCaptureBoundary ||
      !renderObject.attached ||
      !renderObject.hasSize ||
      renderObject.size.isEmpty) {
    throw StateError('Offscreen capture boundary failed to lay out');
  }
  return renderObject;
}

/// 单带收敛：等待当前带内所有新激活的异步任务、SVG 与图片全部解码并绘制进
/// `OffsetLayer`。
Future<void> _settleBand(
  LongImageCaptureController controller, {
  required RenderTiledCaptureBoundary boundary,
  required LongImageMediaSettler settler,
  required Duration timeout,
}) async {
  for (var round = 0; round < 10; round++) {
    await _nextFrame();
    if (!boundary.attached) {
      return;
    }
    final waitedTasks = await controller.waitForPendingTasks(timeout: timeout);
    final ctx = controller.boundaryKey.currentContext;
    if (ctx == null || !ctx.mounted || !boundary.attached) {
      return;
    }
    final waitedMedia = await settler.settle(ctx, timeout: timeout);
    if (!waitedTasks &&
        !waitedMedia &&
        !boundary.debugNeedsLayout &&
        !boundary.debugNeedsPaint) {
      return;
    }
  }
}
