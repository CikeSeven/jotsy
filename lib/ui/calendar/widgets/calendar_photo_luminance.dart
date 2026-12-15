import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../widgets/long_image/long_image_policy.dart';

// 日历照片格的亮度采样、三档压暗换算、描影常量与路径缓存。
// 输入：已解码的缩略图 ui.Image 或预乘 RGBA 像素；输出：0..1 相对亮度、
// 黑色压暗层不透明度与描影列表。副作用：维护按路径索引的有界内存缓存。

/// 照片上数字、篇数与农历小字的双层文字描影（0 0 2dp 50%、0 1dp 3dp 35%）。
const List<Shadow> kCalendarPhotoTextShadows = <Shadow>[
  Shadow(color: Color(0x80000000), blurRadius: 2),
  Shadow(color: Color(0x59000000), offset: Offset(0, 1), blurRadius: 3),
];

/// 照片上角标图标与“休 / 班”文字的柔和投影（0 0 1.5dp 60%）。
const List<Shadow> kCalendarPhotoIconShadows = <Shadow>[
  Shadow(color: Color(0x99000000), blurRadius: 1.5),
];

/// 按过渡进度 [t]（0..1）插值描影不透明度；t <= 0 时返回 null。
List<Shadow>? lerpCalendarPhotoShadows(List<Shadow> target, double t) {
  if (t <= 0) {
    return null;
  }
  if (t >= 1) {
    return target;
  }
  return <Shadow>[
    for (final shadow in target)
      Shadow(
        color: shadow.color.withValues(alpha: shadow.color.a * t),
        offset: shadow.offset,
        blurRadius: shadow.blurRadius,
      ),
  ];
}

/// 照片格上半部亮度采样与三档压暗换算。
///
/// 压暗按缩略图上半部的平均相对亮度（WCAG sRGB 线性亮度）分三档：
/// - 高于 0.7：亮 34% / 暗 40%；
/// - 0.4–0.7：亮 20% / 暗 26%；
/// - 低于 0.4：亮 10% / 暗 16%。
/// 整格铺均匀一层黑色，不用渐变，也不用 BackdropFilter。
abstract final class CalendarPhotoLuminance {
  static const double highThreshold = 0.7;
  static const double lowThreshold = 0.4;
  static const double defaultLuminance = 0.5;

  /// 采样目标尺寸：16×8 仅 512 字节回读，足以代表数字与农历背后区域的亮度。
  static const int sampleWidth = 16;
  static const int sampleHeight = 8;

  /// 标准手机日期格（52×60）扣除两侧各 4.5dp 留白后的默认照片宽高比（43×51），
  /// 仅在调用方未提供实际照片区尺寸或尺寸非法时兜底。
  static const double defaultTileAspect = 43 / 51;

  static double _resolveAspect(double? targetAspect) {
    if (targetAspect == null || !targetAspect.isFinite || targetAspect <= 0) {
      return defaultTileAspect;
    }
    return targetAspect;
  }

  /// 按上半部平均亮度与当前主题明暗返回均匀黑色压暗层的不透明度。
  static double veilAlpha(double luminance, Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    if (luminance > highThreshold) {
      return isDark ? 0.40 : 0.34;
    }
    if (luminance >= lowThreshold) {
      return isDark ? 0.26 : 0.20;
    }
    return isDark ? 0.16 : 0.10;
  }

  /// 计算 [imageSize] 按 `CoverCroppedImage`（长图顶对齐、普通图居中）裁切到
  /// 实际照片区宽高比 [targetAspect] 后，可见区域上半部对应的源矩形。
  static Rect upperHalfCoverCrop(
    Size imageSize, {
    double targetAspect = defaultTileAspect,
  }) {
    final width = imageSize.width;
    final height = imageSize.height;
    if (width <= 0 || height <= 0) {
      return Rect.zero;
    }
    final aspect = _resolveAspect(targetAspect);
    if (isLongImageSize(imageSize)) {
      final visibleHeight = math.min(height, width / aspect);
      return Rect.fromLTWH(0, 0, width, visibleHeight / 2);
    }
    if (width / height > aspect) {
      final cropWidth = height * aspect;
      final left = (width - cropWidth) / 2;
      return Rect.fromLTWH(left, 0, cropWidth, height / 2);
    }
    final cropHeight = width / aspect;
    final top = (height - cropHeight) / 2;
    return Rect.fromLTWH(0, top, width, cropHeight / 2);
  }

  /// 对已解码缩略图在 [targetAspect] 裁切后的上半部做缩小采样，返回 0..1 平均亮度。
  static Future<double> computeUpperHalf(
    ui.Image image, {
    double targetAspect = defaultTileAspect,
  }) async {
    final src = upperHalfCoverCrop(
      Size(image.width.toDouble(), image.height.toDouble()),
      targetAspect: targetAspect,
    );
    if (src.isEmpty) {
      return defaultLuminance;
    }
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawImageRect(
      image,
      src,
      Rect.fromLTWH(0, 0, sampleWidth.toDouble(), sampleHeight.toDouble()),
      Paint()..filterQuality = FilterQuality.medium,
    );
    final picture = recorder.endRecording();
    final ui.Image sample;
    try {
      sample = await picture.toImage(sampleWidth, sampleHeight);
    } finally {
      picture.dispose();
    }
    final ByteData? data;
    try {
      data = await sample.toByteData(format: ui.ImageByteFormat.rawRgba);
    } finally {
      sample.dispose();
    }
    if (data == null) {
      return defaultLuminance;
    }
    return luminanceOfPremultipliedRgba(data.buffer.asUint8List());
  }

  /// 计算预乘 RGBA 像素数组的透明度加权平均相对亮度（0..1）；全透明时回退默认。
  static double luminanceOfPremultipliedRgba(Uint8List bytes) {
    final pixels = bytes.length ~/ 4;
    if (pixels == 0) {
      return defaultLuminance;
    }
    var sum = 0.0;
    var weight = 0.0;
    for (var i = 0; i < pixels * 4; i += 4) {
      final a = bytes[i + 3];
      if (a == 0) {
        continue;
      }
      final invA = 1.0 / a;
      final r = _linearize((bytes[i] * invA).clamp(0.0, 1.0));
      final g = _linearize((bytes[i + 1] * invA).clamp(0.0, 1.0));
      final b = _linearize((bytes[i + 2] * invA).clamp(0.0, 1.0));
      final y = 0.2126 * r + 0.7152 * g + 0.0722 * b;
      sum += y * a;
      weight += a;
    }
    if (weight <= 0) {
      return defaultLuminance;
    }
    return (sum / weight).clamp(0.0, 1.0);
  }

  static double _linearize(double c) =>
      c <= 0.04045 ? c / 12.92 : math.pow((c + 0.055) / 1.055, 2.4).toDouble();
}

/// 按图片路径缓存的缩略图上半部亮度（有界 LRU），同时记录采样时的裁切宽高比桶。
/// 切月、选中切换时命中即复用；窗口拉宽、切换农历或周数列导致实际照片裁切比例
/// 跨越量化桶（0.05 步进）时视为过期，重算后原地更新该路径对应的缓存项。
abstract final class CalendarPhotoLuminanceCache {
  static const int _capacity = 512;
  static final LinkedHashMap<String, ({int aspectBucket, double luminance})>
  _entries = LinkedHashMap<String, ({int aspectBucket, double luminance})>();

  /// 将照片区宽高比量化到 0.05 步进，既吸收亚像素抖动，又在格型明显变化时失效。
  static int aspectBucketOf(double targetAspect) =>
      (CalendarPhotoLuminance._resolveAspect(targetAspect) * 20).round();

  static double? get(String source, {double? targetAspect}) {
    final entry = _entries[source];
    if (entry == null) {
      return null;
    }
    if (targetAspect != null &&
        entry.aspectBucket != aspectBucketOf(targetAspect)) {
      return null;
    }
    _entries.remove(source);
    _entries[source] = entry;
    return entry.luminance;
  }

  static void put(
    String source,
    double luminance, {
    double targetAspect = CalendarPhotoLuminance.defaultTileAspect,
  }) {
    _entries.remove(source);
    _entries[source] = (
      aspectBucket: aspectBucketOf(targetAspect),
      luminance: luminance,
    );
    while (_entries.length > _capacity) {
      _entries.remove(_entries.keys.first);
    }
  }

  @visibleForTesting
  static void clear() => _entries.clear();
}
