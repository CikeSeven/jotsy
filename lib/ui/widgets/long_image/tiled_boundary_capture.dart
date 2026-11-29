import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import 'long_image_capture_scope.dart';
import 'streaming_png_encoder.dart';

/// 单次 GPU 光栅化的最大物理像素带高：远低于各类移动 / 桌面 GPU 4096 纹理
/// 上限，同时单带仅占约 4–8 MiB 临时内存。
const int kLongImageBandPixelHeight = 1536;

/// 分带光栅化上下各多渲染的护边像素（Overscan Bleed）：避免 `BoxShadow`
/// 模糊核、圆角贝塞尔曲线与抗锯齿笔画在像素带边界被视口裁切产生接缝色差；
/// 光栅化后丢弃护边，仅取中间精确的 `[0, slicePxH)` 行送入 PNG 编码器。
const int kLongImageBandBleedPixels = 64;

/// 导出长图的单边最大物理像素高度：覆盖 25+ 屏超长内容，同时避开部分系统相册
/// 16 位像素高度上限（65535）；超出时平滑降低像素比而不是截断正文。
const int kLongImageMaxOutputHeight = 48000;

/// 导出长图的总像素预算：兼顾高清晰度、编码速度与社交平台分享体积。
const int kLongImageMaxOutputPixels = 48000000;

/// 将设备像素比规范化为二进制精确的 0.25 步长（1.0–2.25）：在 GPU float32
/// 变换矩阵中无循环尾数误差，杜绝分带光栅化时文本基线在整像素边界发生
/// 1px 抖动。
double normalizeLongImagePixelRatio(double devicePixelRatio) {
  final clamped = devicePixelRatio.clamp(1.0, 2.25);
  return (clamped * 4).round() / 4.0;
}

/// 支持按整数物理像素带精确光栅化的重绘边界组件。
///
/// 底层为 [RenderTiledCaptureBoundary]（继承自 [RenderRepaintBoundary]），
/// 直接以整数像素平移 `-yOffsetPx` 构造场景并调用 `scene.toImage`，消除逻辑
/// 高度与物理像素换算的亚像素误差与分带拼接线。
class TiledCaptureBoundary extends SingleChildRenderObjectWidget {
  const TiledCaptureBoundary({super.key, super.child});

  @override
  RenderTiledCaptureBoundary createRenderObject(BuildContext context) =>
      RenderTiledCaptureBoundary();
}

/// [TiledCaptureBoundary] 对应的渲染对象：合法访问受保护的 [layer] 并在
/// 整数物理像素坐标系下光栅化任意水平像素带。
class RenderTiledCaptureBoundary extends RenderRepaintBoundary {
  /// 将 `[yOffsetPx, yOffsetPx + heightPx)` 这一物理像素带按 [pixelRatio]
  /// 光栅化为 `widthPx × heightPx` 的 [ui.Image]。
  Future<ui.Image> rasterizeBand({
    required int widthPx,
    required int heightPx,
    required int yOffsetPx,
    required double pixelRatio,
  }) async {
    final currentLayer = layer;
    if (currentLayer is! OffsetLayer) {
      throw StateError('Capture boundary has no OffsetLayer');
    }
    final builder = ui.SceneBuilder();
    final transform = Matrix4.diagonal3Values(pixelRatio, pixelRatio, 1)
      ..setTranslationRaw(
        -currentLayer.offset.dx * pixelRatio,
        -currentLayer.offset.dy * pixelRatio - yOffsetPx.toDouble(),
        0,
      );
    builder.pushTransform(transform.storage);
    final scene = currentLayer.buildScene(builder);
    try {
      return await scene.toImage(widthPx, heightPx);
    } finally {
      scene.dispose();
    }
  }
}

/// 导出长图在宿主页面退出或主动取消时抛出的中止异常。
///
/// 触发后离屏捕获引擎会立即在 `finally` 中移除 OverlayEntry、调用
/// `StreamingPngEncoder.abort()` 并释放所有临时资源，调用方可将其视为正常取消
/// 静默忽略，而不当作失败弹窗提示。
class LongImageCaptureCancelledException implements Exception {
  const LongImageCaptureCancelledException();

  @override
  String toString() => 'LongImageCaptureCancelledException';
}

/// 导出长图经过高度与总像素预算换算后的最终输出尺寸与像素比。
@immutable
class LongImageOutputLayout {
  const LongImageOutputLayout({
    required this.pixelRatio,
    required this.outputWidth,
    required this.outputHeight,
  });

  final double pixelRatio;
  final int outputWidth;
  final int outputHeight;
}

/// 根据逻辑尺寸与期望像素比计算最终输出像素尺寸。
///
/// 永远不会截断内容：当按 [requestedPixelRatio] 计算的高度超过
/// [maxOutputHeight] 或总像素超过 [maxOutputPixels] 时，等比平滑缩小像素比
/// 并向下对齐到 1/16 二进有理步长以保持 float32 矩阵精度。
LongImageOutputLayout resolveLongImageOutputLayout(
  Size logicalSize, {
  required double requestedPixelRatio,
  int maxOutputHeight = kLongImageMaxOutputHeight,
  int maxOutputPixels = kLongImageMaxOutputPixels,
  int maxOutputWidth = 16384,
}) {
  if (logicalSize.isEmpty ||
      !logicalSize.width.isFinite ||
      !logicalSize.height.isFinite) {
    throw StateError('Capture boundary has an invalid size: $logicalSize');
  }
  if (!requestedPixelRatio.isFinite || requestedPixelRatio <= 0) {
    throw ArgumentError.value(
      requestedPixelRatio,
      'requestedPixelRatio',
      'Pixel ratio must be finite and positive',
    );
  }
  final width = logicalSize.width;
  final height = logicalSize.height;
  var ratio = requestedPixelRatio.clamp(0.0625, 4.0);
  var scaledDown = false;
  if (width * ratio > maxOutputWidth) {
    ratio = math.min(ratio, maxOutputWidth / width);
    scaledDown = true;
  }
  if (height * ratio > maxOutputHeight) {
    ratio = math.min(ratio, maxOutputHeight / height);
    scaledDown = true;
  }
  final areaAtRatio = width * height * ratio * ratio;
  if (areaAtRatio > maxOutputPixels) {
    ratio = math.min(ratio, math.sqrt(maxOutputPixels / (width * height)));
    scaledDown = true;
  }
  if (scaledDown) {
    final quantized = (ratio * 16).floor() / 16.0;
    if (quantized >= 0.5) {
      ratio = quantized;
    }
  }
  final outWidth = math.max(
    1,
    math.min(maxOutputWidth, (width * ratio).ceil()),
  );
  final outHeight = math.max(
    1,
    math.min(maxOutputHeight, (height * ratio).ceil()),
  );
  return LongImageOutputLayout(
    pixelRatio: ratio,
    outputWidth: outWidth,
    outputHeight: outHeight,
  );
}

/// 将已布局绘制完成的 [boundary] 按整数物理像素带逐带光栅化，并流式编码为 PNG。
///
/// - 输入：已经完成布局与绘制的完整无滚动 [RenderTiledCaptureBoundary]、期望
///   像素比、不透明底色 [background]，以及每带光栅化前的准备回调 [onBeforeBand]；
/// - 输出：标准 RGB PNG 字节；
/// - 副作用：无页面滚动或可见界面改动；每次只持有一张带护边的临时 [ui.Image]
///   并在拷贝字节后立即释放。
Future<Uint8List> rasterizeBoundaryInBands(
  RenderTiledCaptureBoundary boundary, {
  required double pixelRatio,
  required Color background,
  LongImageOutputLayout? resolvedLayout,
  int bandPixelHeight = kLongImageBandPixelHeight,
  int maxOutputHeight = kLongImageMaxOutputHeight,
  int maxOutputPixels = kLongImageMaxOutputPixels,
  double bandMarginLogical = 48,
  Future<void> Function(LongImageCaptureBand band)? onBeforeBand,
  bool Function()? isCancelled,
}) async {
  assert(bandPixelHeight > 0);
  void checkCancelled() {
    if (isCancelled?.call() ?? false) {
      throw const LongImageCaptureCancelledException();
    }
  }

  checkCancelled();
  final layout =
      resolvedLayout ??
      resolveLongImageOutputLayout(
        boundary.size,
        requestedPixelRatio: pixelRatio,
        maxOutputHeight: maxOutputHeight,
        maxOutputPixels: maxOutputPixels,
      );
  final encoder = StreamingPngEncoder(
    width: layout.outputWidth,
    height: layout.outputHeight,
    backgroundRed: _channelByte(background.r),
    backgroundGreen: _channelByte(background.g),
    backgroundBlue: _channelByte(background.b),
  );

  var finished = false;
  try {
    final rowStride = layout.outputWidth * 4;
    for (var yPx = 0; yPx < layout.outputHeight; yPx += bandPixelHeight) {
      checkCancelled();
      final slicePxH = math.min(bandPixelHeight, layout.outputHeight - yPx);
      final bleedTop = math.min(kLongImageBandBleedPixels, yPx);
      final bleedBottom = math.min(
        kLongImageBandBleedPixels,
        layout.outputHeight - (yPx + slicePxH),
      );
      final renderYOffsetPx = yPx - bleedTop;
      final renderHeightPx = slicePxH + bleedTop + bleedBottom;
      if (onBeforeBand != null) {
        await onBeforeBand(
          LongImageCaptureBand(
            top: renderYOffsetPx / layout.pixelRatio,
            bottom: (renderYOffsetPx + renderHeightPx) / layout.pixelRatio,
            margin: bandMarginLogical,
          ),
        );
      }
      checkCancelled();
      final bandImage = await boundary.rasterizeBand(
        widthPx: layout.outputWidth,
        heightPx: renderHeightPx,
        yOffsetPx: renderYOffsetPx,
        pixelRatio: layout.pixelRatio,
      );
      final ByteData? rgba;
      try {
        checkCancelled();
        rgba = await bandImage.toByteData(format: ui.ImageByteFormat.rawRgba);
      } finally {
        bandImage.dispose();
      }
      checkCancelled();
      if (rgba == null) {
        throw StateError('Band rasterization returned no pixel bytes');
      }
      final fullBytes = rgba.buffer.asUint8List(
        rgba.offsetInBytes,
        rgba.lengthInBytes,
      );
      final sliceStart = bleedTop * rowStride;
      encoder.addRgbaBand(
        Uint8List.sublistView(
          fullBytes,
          sliceStart,
          sliceStart + slicePxH * rowStride,
        ),
        rowCount: slicePxH,
        rowStrideBytes: rowStride,
      );
    }
    checkCancelled();
    final bytes = encoder.finish();
    finished = true;
    return bytes;
  } finally {
    if (!finished) {
      encoder.abort();
    }
  }
}

int _channelByte(double channel) => (channel * 255.0).round().clamp(0, 255);
