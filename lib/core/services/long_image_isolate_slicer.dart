import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;

/// 非 Android 平台（Linux / Windows / macOS / iOS）的后台 Isolate 长图切片。
///
/// 为什么需要：没有 Android 的 `BitmapRegionDecoder` 时，超过 8192 像素高的超长
/// 截图若退回整张解码，会被 `boundedImageProvider` 按长边 8192 等比压成三四百
/// 像素宽的糊图，且一次性吃掉十几 MB 纹理。在独立 Isolate 中切一次并缓存到
/// `diary_image_tiles/`，桌面与 iOS 完整展示长图也能保持原图清晰度并按视口
/// 分片懒解码。
///
/// - 串行队列：同一时刻至多运行一个切片 Isolate，避免多张长图并发吃满内存；
/// - 像素上限：超过 [_maxTotalPixels]（64MP）的大图放弃 Isolate 全图解码并
///   返回 null，由调用方安全回退单段，防止 OOM；
/// - 动图不切、自动按 EXIF 方向摆正；不透明图用 JPEG（q=92）高速编码，带真实
///   透明通道的图用 PNG（level 1 快速压缩）；
/// - 写出至临时目录并先落 `manifest.json` 再原子重命名，与 Android 端同一缓存
///   格式，复用同一套媒体回收（`sweepDiaryMediaFiles`）。
abstract final class LongImageIsolateSlicer {
  /// 单张图允许在 Dart Isolate 全图解码的总像素上限（桌面 64MP；iOS 受 Jetsam
  /// 紧约束降至 24MP，避免单张长图解码触发系统强杀）。
  static const int maxTotalPixels = 64 * 1024 * 1024;
  static const int maxTotalPixelsIOS = 24 * 1024 * 1024;
  static const int _overlap = 2;
  static const int _jpegQuality = 92;
  static const int _manifestVersion = 2;

  static Future<void> _serialTail = Future<void>.value();

  /// 在后台 Isolate 切分 [sourcePath] 并原子落盘至 [outDir]，返回与 Android
  /// 通道同构的清单 Map；不适用（单段即可、动图、超像素上限或解码失败）返回 null。
  static Future<Map<Object?, Object?>?> slice({
    required String sourcePath,
    required String outDir,
    required int tileHeight,
  }) {
    final completer = Completer<Map<Object?, Object?>?>();
    final previous = _serialTail;
    _serialTail = completer.future.then((_) {}, onError: (_, _) {});
    unawaited(
      previous.then((_) async {
        try {
          final result = await _runSliceIsolate(sourcePath, outDir, tileHeight);
          completer.complete(result);
        } catch (_) {
          completer.complete(null);
        }
      }),
    );
    return completer.future;
  }

  /// 独立作用域启动 Isolate，避免闭包捕获外层的 `Completer` / `Future`。
  static Future<Map<String, Object>?> _runSliceIsolate(
    String sourcePath,
    String outDir,
    int tileHeight,
  ) => Isolate.run(
    () => _sliceSync(
      sourcePath: sourcePath,
      outDir: outDir,
      requestedTileHeight: tileHeight,
    ),
  );

  static img.Image? _decodeOrientedImage({
    required String sourcePath,
    required int requestedTileHeight,
  }) {
    final source = File(sourcePath);
    if (!source.existsSync()) return null;
    final bytes = source.readAsBytesSync();
    if (bytes.isEmpty) return null;

    final decoder = img.findDecoderForData(bytes);
    if (decoder == null) return null;
    final info = decoder.startDecode(bytes);
    if (info == null || info.width <= 0 || info.height <= 0) return null;
    // 动图不切片，留给引擎按原图播放。
    if (info.numFrames > 1) return null;

    final maxSide = math.max(info.width, info.height);
    final effectiveTileHeight = math.max(
      requestedTileHeight,
      math.min(info.width, 2048),
    );
    // 已经能装进单片且在安全纹理边长内：直接用原图，不做无谓磁盘复制。
    if (maxSide <= effectiveTileHeight && maxSide <= 8192) {
      return null;
    }
    if (info.width * info.height > maxTotalPixels) {
      return null;
    }

    var decoded = decoder.decodeFrame(0);
    if (decoded == null) return null;
    if (decoded.exif.imageIfd.hasOrientation) {
      decoded = img.bakeOrientation(decoded);
    }
    // iOS 受 Jetsam 紧约束：超过 24MP 但仍在硬上限内的长截图不直接放弃分片
    // （放弃分片会退回 8192 单片上限把 1440×18000 压成约 655px 宽的糊图），
    // 而是等比微缩到 24MP 预算后再继续分片，兼顾清晰度与切片阶段及渲染峰值。
    if (Platform.isIOS) {
      final total = decoded.width * decoded.height;
      if (total > maxTotalPixelsIOS) {
        final scale = math.sqrt(maxTotalPixelsIOS / total);
        decoded = img.copyResize(
          decoded,
          width: math.max(1, (decoded.width * scale).round()),
          height: math.max(1, (decoded.height * scale).round()),
          interpolation: img.Interpolation.linear,
        );
      }
    }
    return decoded;
  }

  static Map<String, Object>? _sliceSync({
    required String sourcePath,
    required String outDir,
    required int requestedTileHeight,
  }) {
    if (requestedTileHeight <= 0) return null;
    // 把压缩原文件 bytes 与 decoder 隔离在独立栈帧中：解码返回后即可立即参与
    // GC，不再与后续全部切片循环同时驻留内存。
    final decoded = _decodeOrientedImage(
      sourcePath: sourcePath,
      requestedTileHeight: requestedTileHeight,
    );
    if (decoded == null) return null;

    final width = decoded.width;
    final height = decoded.height;
    final tileH = math.max(requestedTileHeight, math.min(width, 2048));
    if (height <= tileH && width <= 8192) {
      return null;
    }

    final usePng = _hasTransparency(decoded);
    final ext = usePng ? 'png' : 'jpg';

    final outDirectory = Directory(outDir);
    final parent = outDirectory.parent;
    parent.createSync(recursive: true);
    final staging = Directory(
      p.join(
        parent.path,
        '${p.basename(outDir)}.tmp-${DateTime.now().microsecondsSinceEpoch}',
      ),
    );
    staging.createSync(recursive: true);

    final tiles = <Map<String, Object>>[];
    try {
      var top = 0;
      var index = 0;
      while (top < height) {
        final bottom = math.min(height, top + tileH + _overlap);
        final sliceHeight = bottom - top;
        final tileImage = img.copyCrop(
          decoded,
          x: 0,
          y: top,
          width: width,
          height: sliceHeight,
        );
        final Uint8List encoded = usePng
            ? img.encodePng(tileImage, level: 1)
            : img.encodeJpg(tileImage, quality: _jpegQuality);
        final name = '$index.$ext';
        File(
          p.join(staging.path, name),
        ).writeAsBytesSync(encoded, flush: false);
        tiles.add(<String, Object>{
          'file': name,
          'top': top,
          'height': sliceHeight,
        });
        top += tileH;
        index += 1;
      }

      final manifest = <String, Object>{
        'version': _manifestVersion,
        'source': sourcePath,
        'width': width,
        'height': height,
        'tiles': tiles,
      };
      File(
        p.join(staging.path, 'manifest.json'),
      ).writeAsStringSync(jsonEncode(manifest));
      if (outDirectory.existsSync()) {
        outDirectory.deleteSync(recursive: true);
      }
      staging.renameSync(outDir);
      return <String, Object>{'width': width, 'height': height, 'tiles': tiles};
    } catch (_) {
      if (staging.existsSync()) {
        try {
          staging.deleteSync(recursive: true);
        } catch (_) {}
      }
      return null;
    }
  }

  /// 只有存在真实半透明/全透明像素时才退回 PNG；不透明 RGBA / 索引色截图走高速 JPEG。
  static bool _hasTransparency(img.Image image) {
    if (!image.hasAlpha) return false;
    final data = image.data;
    final palette = image.palette;
    if (palette != null) {
      // 索引色图片底层字节是调色板下标而非 RGBA 通道（即使 palette.numChannels == 4）；
      // 8 位单通道索引图先建 256 项透明查表再扫索引字节，其他位深走像素 API。
      if (data != null &&
          image.format == img.Format.uint8 &&
          data.numChannels == 1 &&
          palette.numChannels == 4) {
        final maxA = palette.maxChannelValue;
        final transparent = Uint8List(256);
        var anyTransparentInRange = false;
        for (var c = 0; c < 256; c += 1) {
          if (palette.getAlpha(c) < maxA) {
            transparent[c] = 1;
            if (c < palette.numColors) {
              anyTransparentInRange = true;
            }
          }
        }
        if (!anyTransparentInRange && palette.numColors >= 256) {
          return false;
        }
        final indices = data.toUint8List();
        for (var i = 0; i < indices.length; i += 1) {
          if (transparent[indices[i]] != 0) return true;
        }
        return false;
      }
      final maxA = image.maxChannelValue;
      for (final pixel in image) {
        if (pixel.a < maxA) return true;
      }
      return false;
    }
    if (data != null && image.format == img.Format.uint8) {
      if (data.numChannels == 4) {
        final bytes = data.toUint8List();
        for (var i = 3; i < bytes.length; i += 4) {
          if (bytes[i] < 255) return true;
        }
        return false;
      }
      if (data.numChannels == 2) {
        final bytes = data.toUint8List();
        for (var i = 1; i < bytes.length; i += 2) {
          if (bytes[i] < 255) return true;
        }
        return false;
      }
    }
    final maxA = image.maxChannelValue;
    for (final pixel in image) {
      if (pixel.a < maxA) return true;
    }
    return false;
  }
}
