import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import 'long_image_capture_scope.dart';
import 'long_image_media_settler.dart';
import 'tiled_boundary_capture.dart';

export 'tiled_boundary_capture.dart' show LongImageCaptureCancelledException;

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
  Map<String, Size?> pinnedImageDimensions = const <String, Size?>{},
  bool Function()? isCancelled,
}) async {
  if (!logicalWidth.isFinite || logicalWidth <= 0) {
    throw ArgumentError.value(logicalWidth, 'logicalWidth');
  }
  bool cancelled() => !context.mounted || (isCancelled?.call() ?? false);
  if (cancelled()) {
    throw const LongImageCaptureCancelledException();
  }
  final overlay = Overlay.of(context, rootOverlay: true);
  final sourceMediaQuery = MediaQuery.of(context);
  final textDirection = Directionality.of(context);
  final capturedThemes = InheritedTheme.capture(
    from: context,
    to: overlay.context,
  );
  final opaqueBackground = background.withValues(alpha: 1);
  final controller = LongImageCaptureController(
    pinnedImageDimensions: pinnedImageDimensions,
  );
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
    var boundary = await _waitForStableLayout(
      controller,
      settler: settler,
      timeout: mediaTimeout,
      isCancelled: cancelled,
    );
    var layout = resolveLongImageOutputLayout(
      boundary.size,
      requestedPixelRatio: pixelRatio,
      maxOutputHeight: maxOutputHeight,
      maxOutputPixels: maxOutputPixels,
    );
    if ((layout.pixelRatio - dprNotifier.value).abs() > 1e-3) {
      dprNotifier.value = layout.pixelRatio;
      boundary = await _waitForStableLayout(
        controller,
        settler: settler,
        timeout: mediaTimeout,
        isCancelled: cancelled,
      );
      // 按降采样重排后的最终尺寸再次求解，若需进一步收紧则同步回 dprNotifier，
      // 再将最终 layout 直接传给光栅化器，确保 MediaQuery.devicePixelRatio 与
      // 光栅化矩阵比例严格一致（包括极端超长图 < 0.5 场景）。
      final updated = resolveLongImageOutputLayout(
        boundary.size,
        requestedPixelRatio: dprNotifier.value,
        maxOutputHeight: maxOutputHeight,
        maxOutputPixels: maxOutputPixels,
      );
      if ((updated.pixelRatio - dprNotifier.value).abs() > 1e-3) {
        dprNotifier.value = updated.pixelRatio;
        boundary = await _waitForStableLayout(
          controller,
          settler: settler,
          timeout: mediaTimeout,
          isCancelled: cancelled,
        );
      }
      layout = resolveLongImageOutputLayout(
        boundary.size,
        requestedPixelRatio: dprNotifier.value,
        maxOutputHeight: maxOutputHeight,
        maxOutputPixels: maxOutputPixels,
      );
    }
    return await rasterizeBoundaryInBands(
      boundary,
      pixelRatio: layout.pixelRatio,
      resolvedLayout: layout,
      background: opaqueBackground,
      bandPixelHeight: bandPixelHeight,
      maxOutputHeight: maxOutputHeight,
      maxOutputPixels: maxOutputPixels,
      isCancelled: cancelled,
      onBeforeBand: (LongImageCaptureBand band) async {
        if (cancelled()) {
          throw const LongImageCaptureCancelledException();
        }
        controller.setBand(band);
        await _settleBand(
          controller,
          boundary: boundary,
          settler: settler,
          timeout: mediaTimeout,
          isCancelled: cancelled,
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

/// 安排并等待下一帧绘制完成。直接调 `ensureVisualUpdate`，在任意调度相位
/// （含非 idle 相位且尚未标脏时）都能保证下一帧如期触发，避免 `endOfFrame` 干等。
Future<void> _nextFrame() async {
  SchedulerBinding.instance.ensureVisualUpdate();
  await WidgetsBinding.instance.endOfFrame;
}

/// 捕获根子树中是否存在尚未重建的脏 [Element]（例如帧后回调里调用 `setState`
/// 的 `LongImageScrollRange`、矢量图解码完成后的 `VectorGraphic` 等）。
///
/// 宿主 `ActionLoadingOverlay` 的加载动画会让 `SchedulerBinding.hasScheduledFrame`
/// 持续为 true，不能据此判停；而 `RenderObject.debugNeedsLayout/Paint` 在
/// release 模式下恒为 false，因此必须直接检查捕获子树自身的 `Element.dirty`。
bool _hasDirtyElement(BuildContext rootContext) {
  final root = rootContext as Element;
  if (root.dirty) {
    return true;
  }
  var found = false;
  void visit(Element element) {
    if (found) {
      return;
    }
    if (element.dirty) {
      found = true;
      return;
    }
    element.visitChildren(visit);
  }

  root.visitChildren(visit);
  return found;
}

/// 预布局收敛：等待离屏树完成首次完整布局（含 `DiaryInlinePageBuilder` 帧后
/// 回传正文自然高度、链接卡片异步查询与预布局阶段就已挂载的图片 / SVG）。
Future<RenderTiledCaptureBoundary> _waitForStableLayout(
  LongImageCaptureController controller, {
  required LongImageMediaSettler settler,
  required Duration timeout,
  required bool Function() isCancelled,
}) async {
  Size? previousSize;
  var stableFrames = 0;
  var structuralRounds = 0;
  final mediaDeadline = DateTime.now().add(timeout);
  for (var round = 0; round < 600; round++) {
    if (isCancelled()) {
      throw const LongImageCaptureCancelledException();
    }
    await _nextFrame();
    if (isCancelled()) {
      throw const LongImageCaptureCancelledException();
    }
    final renderObject = controller.boundaryKey.currentContext
        ?.findRenderObject();
    if (renderObject is! RenderTiledCaptureBoundary ||
        !renderObject.attached ||
        !renderObject.hasSize) {
      structuralRounds++;
      if (structuralRounds >= 20) {
        break;
      }
      continue;
    }
    final remaining = mediaDeadline.difference(DateTime.now());
    final effectiveTimeout = remaining > Duration.zero
        ? remaining
        : Duration.zero;
    final waitedTasks = await controller.waitForPendingTasks(
      timeout: effectiveTimeout,
    );
    if (isCancelled()) {
      throw const LongImageCaptureCancelledException();
    }
    final ctx = controller.boundaryKey.currentContext;
    if (ctx == null || !ctx.mounted) {
      throw StateError('Offscreen capture boundary unmounted during layout');
    }
    final waitedMedia = await settler.settle(ctx, timeout: effectiveTimeout);
    if (isCancelled()) {
      throw const LongImageCaptureCancelledException();
    }
    final hasDirty = ctx.mounted && _hasDirtyElement(ctx);
    final size = renderObject.size;
    final sameSize =
        previousSize != null &&
        (size.width - previousSize.width).abs() < 0.05 &&
        (size.height - previousSize.height).abs() < 0.05;
    previousSize = size;
    if (!waitedTasks &&
        !waitedMedia &&
        !hasDirty &&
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
      if (!waitedTasks && !waitedMedia) {
        structuralRounds++;
        if (structuralRounds >= 20) {
          break;
        }
      }
    }
  }
  if (isCancelled()) {
    throw const LongImageCaptureCancelledException();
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

/// 单带收敛：等待当前带内所有新激活的异步任务、帧后回调重建、SVG 与图片全部
/// 解码并绘制进 `OffsetLayer`。
///
/// 媒体等待（异步图片、含内嵌位图的 SVG 解码、视频封面任务）按 [timeout]
/// 真实时间预算收敛，不消耗 12 轮结构稳定上限，避免在 120Hz 高刷屏上 90ms
/// 即耗尽轮次而截出占位图。
Future<void> _settleBand(
  LongImageCaptureController controller, {
  required RenderTiledCaptureBoundary boundary,
  required LongImageMediaSettler settler,
  required Duration timeout,
  required bool Function() isCancelled,
}) async {
  final mediaDeadline = DateTime.now().add(timeout);
  var structuralRounds = 0;
  for (var round = 0; round < 600; round++) {
    if (isCancelled()) {
      throw const LongImageCaptureCancelledException();
    }
    await _nextFrame();
    if (isCancelled()) {
      throw const LongImageCaptureCancelledException();
    }
    if (!boundary.attached) {
      return;
    }
    final remaining = mediaDeadline.difference(DateTime.now());
    final effectiveTimeout = remaining > Duration.zero
        ? remaining
        : Duration.zero;
    final waitedTasks = await controller.waitForPendingTasks(
      timeout: effectiveTimeout,
    );
    if (isCancelled()) {
      throw const LongImageCaptureCancelledException();
    }
    final ctx = controller.boundaryKey.currentContext;
    if (ctx == null || !ctx.mounted || !boundary.attached) {
      return;
    }
    final waitedMedia = await settler.settle(ctx, timeout: effectiveTimeout);
    if (isCancelled()) {
      throw const LongImageCaptureCancelledException();
    }
    final hasDirty = ctx.mounted && _hasDirtyElement(ctx);
    if (!waitedTasks &&
        !waitedMedia &&
        !hasDirty &&
        !boundary.debugNeedsLayout &&
        !boundary.debugNeedsPaint) {
      return;
    }
    if (!waitedTasks && !waitedMedia) {
      structuralRounds++;
      if (structuralRounds >= 12) {
        return;
      }
    }
  }
}
