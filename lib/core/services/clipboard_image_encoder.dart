import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import 'storage/image_header_info.dart';

/// 剪贴板 / 输入法传入图片的规范化结果：落盘字节与对应格式的默认文件名。
///
/// 输入：系统剪贴板或软键盘插入的原始图片字节；输出：已规范格式与扩展名的
/// 字节与文件名；无副作用（纯函数 + 后台 isolate 编解码）。
class PreparedClipboardImage {
  const PreparedClipboardImage({required this.bytes, required this.fileName});

  final Uint8List bytes;
  final String fileName;
}

/// 不透明 PNG 触发后台 JPEG 重编码检查的默认体积下限（2 MiB）。
const int kClipboardPngToJpegMinBytes = 2 * 1024 * 1024;

/// 规范化剪贴板或输入法插入的图片字节，再交给托管媒体存储落盘（#522）。
///
/// 为什么需要：
/// - `pasteboard` 在 Windows 上通过 `CF_DIB` → `CreateHBitmapXRGB8888` →
///   `CreateBMPFile` 产出完全未压缩的 32 位 BMP（12–16 MP 照片约 45–65 MB），
///   过去未经转码直接以 `clipboard.png` 落盘，导致原图仅数 MB 却占用数十 MB；
/// - `pasteboard` 在 macOS / Linux / iOS 上会把剪贴板照片统一重编码为无损 PNG，
///   高像素照片同样会显著膨胀；
/// - 输入法插图（`ContentInsertionConfiguration`）可能传入 JPEG / WebP / GIF，
///   一律叫 `clipboard.png` 会让扩展名与实际格式不符。
///
/// 策略：
/// 1. 已有压缩格式（JPEG / GIF / WebP / HEIF）原样保留字节并匹配真实扩展名，
///    不破坏动图、实况照片与原有压缩；
/// 2. 未压缩 BMP 在后台 isolate 解码：
///    - 含真实透明像素 → 编为无损 PNG（`clipboard.png`）；
///    - 不透明 UI / 文字截图（相邻像素高度一致且 PNG 体积可控）→ 去 alpha 编为
///      纯 RGB 无损 PNG（`clipboard.png`），兼顾文字锐度与极小体积；
///    - 不透明高熵照片或大 PNG → 编为高画质 JPEG（`clipboard.jpg`，quality 92、
///      4:2:0），兼顾画质与体积；
/// 3. 仅当非动图 PNG 超过 [pngToJpegMinBytes] 且每像素字节数偏高（典型为平台
///    剪贴板把大照片重编成 PNG）时，在后台检查是否完全不透明，若 JPEG 可显著
///    省空间才改存 JPEG，常规截图与透明图原样直通；
/// 4. 任何解码或编码失败都回退原字节与对应扩展名，绝不因预处理丢图。
Future<PreparedClipboardImage> prepareClipboardImage(
  Uint8List bytes, {
  int pngToJpegMinBytes = kClipboardPngToJpegMinBytes,
}) async {
  if (bytes.isEmpty) {
    return PreparedClipboardImage(bytes: bytes, fileName: 'clipboard.png');
  }
  final header = parseImageHeader(bytes);
  return switch (header.format) {
    StorageImageFormat.jpeg => PreparedClipboardImage(
      bytes: bytes,
      fileName: 'clipboard.jpg',
    ),
    StorageImageFormat.gif => PreparedClipboardImage(
      bytes: bytes,
      fileName: 'clipboard.gif',
    ),
    StorageImageFormat.webp => PreparedClipboardImage(
      bytes: bytes,
      fileName: 'clipboard.webp',
    ),
    StorageImageFormat.heif => PreparedClipboardImage(
      bytes: bytes,
      fileName: 'clipboard.heic',
    ),
    StorageImageFormat.bmp => Isolate.run(
      () => _encodeBmp(bytes, headerHasAlpha: header.hasAlpha),
    ),
    StorageImageFormat.png =>
      _shouldConsiderPngToJpeg(
            bytes.length,
            header,
            minBytes: pngToJpegMinBytes,
          )
          ? Isolate.run(
              () => _optimizeOpaquePhotoPng(
                bytes,
                headerHasAlpha: header.hasAlpha,
              ),
            )
          : PreparedClipboardImage(bytes: bytes, fileName: 'clipboard.png'),
    StorageImageFormat.other => PreparedClipboardImage(
      bytes: bytes,
      fileName: 'clipboard.png',
    ),
  };
}

const int _pngEncodeLevel = 3;
const int _jpegQuality = 92;

/// 高于该像素数且相邻重复率很低的不透明 BMP 直接编 JPEG，跳过耗时的照片 PNG。
const int _directJpegMinPixels = 256 * 256;

/// 相邻水平像素完全一致的比例达到该值时，按 UI / 文字截图优先尝试无损 RGB PNG。
const double _screenshotFlatRatio = 0.30;

/// 尝试无损 RGB PNG 后，满足体积上限或单像素字节数上限即直接保留无损 PNG。
const int _maxLosslessPngBytes = 1536 * 1024;
const double _maxLosslessPngBytesPerPixel = 0.55;

/// BMP 已编 PNG 后仅当 JPEG 至少再省 35% 时才切换为 JPEG。
const double _bmpJpegSwitchRatio = 0.65;

/// 外部大 PNG 仅当每像素 ≥ 0.75 字节（说明压缩率接近照片）且 JPEG 至少省 40%
/// 才改存 JPEG。
const double _pngToJpegMinBytesPerPixel = 0.75;
const double _pngToJpegKeepRatio = 0.60;

bool _shouldConsiderPngToJpeg(
  int length,
  ImageHeaderInfo header, {
  required int minBytes,
}) {
  if (header.animated || length < minBytes) return false;
  final width = header.width;
  final height = header.height;
  if (width == null || height == null || width <= 0 || height <= 0) {
    return false;
  }
  return length / (width * height) >= _pngToJpegMinBytesPerPixel;
}

PreparedClipboardImage _encodeBmp(
  Uint8List bytes, {
  required bool headerHasAlpha,
}) {
  final fallback = PreparedClipboardImage(
    bytes: bytes,
    fileName: 'clipboard.bmp',
  );
  try {
    final decoded = img.decodeBmp(bytes);
    if (decoded == null || decoded.width <= 0 || decoded.height <= 0) {
      return fallback;
    }
    if (headerHasAlpha && _hasRealTransparency(decoded)) {
      final png = img.encodePng(decoded, level: _pngEncodeLevel);
      return png.isNotEmpty && png.length < bytes.length
          ? PreparedClipboardImage(bytes: png, fileName: 'clipboard.png')
          : fallback;
    }

    // 剥离无效 alpha 通道：PNG 写出纯 RGB（colorType = 2，不被存储管理误判带透明），
    // JPEG 跳过逐像素 alpha 混合并避免 alphaMask == 0 的 V4 BMP 被洗白。
    final rgb = decoded.numChannels == 3 && !decoded.hasPalette
        ? decoded
        : decoded.convert(numChannels: 3);
    final pixels = rgb.width * rgb.height;
    final flatRatio = _flatAdjacentRatio(rgb);

    if (pixels < _directJpegMinPixels || flatRatio >= _screenshotFlatRatio) {
      final png = img.encodePng(rgb, level: _pngEncodeLevel);
      if (png.isNotEmpty &&
          (png.length <= _maxLosslessPngBytes ||
              png.length / pixels <= _maxLosslessPngBytesPerPixel)) {
        return png.length < bytes.length
            ? PreparedClipboardImage(bytes: png, fileName: 'clipboard.png')
            : fallback;
      }
      final jpg = img.encodeJpg(
        rgb,
        quality: _jpegQuality,
        chroma: img.JpegChroma.yuv420,
      );
      if (jpg.isNotEmpty &&
          jpg.length < bytes.length &&
          (png.isEmpty || jpg.length < png.length * _bmpJpegSwitchRatio)) {
        return PreparedClipboardImage(bytes: jpg, fileName: 'clipboard.jpg');
      }
      if (png.isNotEmpty && png.length < bytes.length) {
        return PreparedClipboardImage(bytes: png, fileName: 'clipboard.png');
      }
      return fallback;
    }

    final jpg = img.encodeJpg(
      rgb,
      quality: _jpegQuality,
      chroma: img.JpegChroma.yuv420,
    );
    return jpg.isNotEmpty && jpg.length < bytes.length
        ? PreparedClipboardImage(bytes: jpg, fileName: 'clipboard.jpg')
        : fallback;
  } catch (_) {
    return fallback;
  }
}

PreparedClipboardImage _optimizeOpaquePhotoPng(
  Uint8List bytes, {
  required bool headerHasAlpha,
}) {
  final fallback = PreparedClipboardImage(
    bytes: bytes,
    fileName: 'clipboard.png',
  );
  try {
    final decoded = img.decodePng(bytes);
    if (decoded == null ||
        decoded.width <= 0 ||
        decoded.height <= 0 ||
        decoded.numFrames > 1) {
      return fallback;
    }
    if (headerHasAlpha && _hasRealTransparency(decoded)) {
      return fallback;
    }
    final rgb = decoded.numChannels == 3 && !decoded.hasPalette
        ? decoded
        : decoded.convert(numChannels: 3);
    final jpg = img.encodeJpg(
      rgb,
      quality: _jpegQuality,
      chroma: img.JpegChroma.yuv420,
    );
    if (jpg.isNotEmpty && jpg.length < bytes.length * _pngToJpegKeepRatio) {
      return PreparedClipboardImage(bytes: jpg, fileName: 'clipboard.jpg');
    }
    return fallback;
  } catch (_) {
    return fallback;
  }
}

/// 等距采样最多 64 × 64 组水平相邻像素，估算纯色 / UI 区域占比。
double _flatAdjacentRatio(img.Image image) {
  final width = image.width;
  final height = image.height;
  if (width < 2 || height < 1) return 1.0;
  final stepY = math.max(1, height ~/ 64);
  final stepX = math.max(1, (width - 1) ~/ 64);
  var total = 0;
  var same = 0;
  for (var y = 0; y < height; y += stepY) {
    for (var x = 1; x < width; x += stepX) {
      final left = image.getPixel(x - 1, y);
      final right = image.getPixel(x, y);
      total++;
      if (left.r == right.r && left.g == right.g && left.b == right.b) {
        same++;
      }
    }
  }
  return total == 0 ? 1.0 : same / total;
}

/// 扫描是否真正存在半透明 / 全透明像素；不透明 RGBA 仅表示容器带 alpha 位，不视为透明。
bool _hasRealTransparency(img.Image image) {
  if (!image.hasAlpha) return false;
  final data = image.data;
  if (image.palette == null &&
      data != null &&
      image.format == img.Format.uint8) {
    final channels = data.numChannels;
    if (channels == 4 || channels == 2) {
      final raw = data.toUint8List();
      final alphaOffset = channels - 1;
      for (var i = alphaOffset; i < raw.length; i += channels) {
        if (raw[i] < 255) return true;
      }
      return false;
    }
  }
  final maxAlpha = image.maxChannelValue;
  for (final pixel in image) {
    if (pixel.a < maxAlpha) return true;
  }
  return false;
}
