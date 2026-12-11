import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import '../../diaries/models/diary_image_embed_data.dart';
import '../../widgets/long_image/long_image_policy.dart';
import 'mind_map_scene.dart';

/// 离屏 PNG / PDF 导出时预解码图片的总像素上限（1600 万像素 ≈ 64 MiB RGBA），
/// 与最终画布光栅化的像素上限同档，避免大量高分辨率节点图同时驻留纹理引发 OOM。
const int kMindMapExportMaxImagePixels = 16 * 1024 * 1024;

/// 导图画布与缩略图使用的有界 `ui.Image` 纹理缓存。
///
/// 画布在同步 `CustomPainter.paint` 中绘节点图片，无法直接挂载 `Image` 组件：
/// 命中缓存时同步交出 `ui.Image`，未命中时经 [boundedImageProvider] 异步受限
/// 解码，解完后 `notifyListeners()` 触发画布重绘一帧。持有固定上限（LRU），
/// 淘汰与 [dispose] 时安全释放不再使用的纹理（经 [ImageInfo.dispose]）。
///
/// 单帧同时可见的图片数超过 [maxEntries] 时，按本帧先见顺序最多准入
/// [maxEntries] 张并保护它们不被同帧或陈旧后台解码挤出，超额图片保留占位
/// 而不触发无休止的“淘汰 → 重载 → 重绘”循环。
class MindMapImageCache extends ChangeNotifier {
  MindMapImageCache({
    this.maxEntries = 48,
    this.maxExtent = 640,
    ImageProvider<Object> Function(String url)? imageProviderFor,
  }) : _imageProviderFor = imageProviderFor ?? resolveDiaryImageProvider;

  final int maxEntries;
  final int maxExtent;
  final ImageProvider<Object> Function(String url) _imageProviderFor;

  final LinkedHashMap<String, ImageInfo> _loaded =
      LinkedHashMap<String, ImageInfo>();
  final Map<String, ({ImageStream stream, ImageStreamListener listener})>
  _pending = <String, ({ImageStream stream, ImageStreamListener listener})>{};
  final Set<String> _failed = <String>{};

  /// 最近一次绘制周期内准入的图片键（至多 [maxEntries] 个），避免同帧
  /// 超额图片互相淘汰导致持续重绘，也避免旧视口的延迟解码挤掉当前可见图。
  final Set<String> _frameKeys = <String>{};
  bool _frameOpen = false;
  bool _skippedInFrame = false;
  bool _notifyScheduled = false;
  bool _disposed = false;

  /// 标记新一帧绘制开始，重置本帧准入集合。
  ///
  /// 绘制器在每次 `paint` 开始前调用；若调用方未显式调用（如直接单测
  /// [resolve]），首次进入同一微任务轮次时也会自动开启新周期。
  void beginFrame() {
    if (_disposed) return;
    _frameKeys.clear();
    _skippedInFrame = false;
    if (!_frameOpen) {
      _frameOpen = true;
      scheduleMicrotask(() => _frameOpen = false);
    }
  }

  /// 同步获取 [url] 已解码的 `ui.Image`；尚未解码且本帧尚有缓存配额时发起
  /// 异步解码并返回 null（若命中引擎内存缓存则同步返回）。
  ui.Image? resolve(String url) {
    final key = url.trim();
    if (_disposed || key.isEmpty || maxEntries <= 0) return null;
    if (!_frameOpen) beginFrame();

    final hit = _loaded[key];
    if (hit != null) {
      // 仅在仍在当前帧配额内时刷新 LRU 并记入本帧保护集合；超额的既有缓存
      // 仍先画出来，但不保护它以免反过来挤掉前面新加载的可见图。
      if (_frameKeys.contains(key) || _frameKeys.length < maxEntries) {
        _frameKeys.add(key);
        _loaded.remove(key);
        _loaded[key] = hit;
      }
      return hit.image;
    }

    if (_failed.contains(key)) return null;

    if (_pending.containsKey(key)) {
      if (_frameKeys.length < maxEntries) {
        _frameKeys.add(key);
      } else if (!_frameKeys.contains(key)) {
        _skippedInFrame = true;
      }
      return null;
    }

    if (_frameKeys.length >= maxEntries) {
      _skippedInFrame = true;
      return null;
    }

    _frameKeys.add(key);
    _load(key);
    return _loaded[key]?.image;
  }

  void _load(String key) {
    final provider = boundedImageProvider(
      _imageProviderFor(key),
      width: maxExtent,
      height: maxExtent,
    );
    final stream = provider.resolve(ImageConfiguration.empty);
    var syncLoading = true;
    late final ImageStreamListener listener;
    listener = ImageStreamListener(
      (ImageInfo info, bool synchronousCall) {
        final entry = _pending.remove(key);
        entry?.stream.removeListener(entry.listener);
        if (_disposed) {
          info.dispose();
          return;
        }
        final stored = _store(key, info);
        // 同步完成时 resolve 会立即返回这张图，无需再触发一次冗余重绘；
        // 异步完成且仍属于当前可见帧时合并通知重绘一帧。
        if (stored && !syncLoading && _frameKeys.contains(key)) {
          _scheduleNotify();
        }
      },
      onError: (Object error, StackTrace? stackTrace) {
        final entry = _pending.remove(key);
        entry?.stream.removeListener(entry.listener);
        if (_disposed) return;
        _failed.add(key);
        final freed = _frameKeys.remove(key);
        // 坏图空出配额时，若本帧有被跳过的图片，通知重绘一次让后续有效图顶上。
        if (freed && _skippedInFrame && !syncLoading) {
          _scheduleNotify();
        }
      },
    );
    _pending[key] = (stream: stream, listener: listener);
    stream.addListener(listener);
    syncLoading = false;
  }

  void _scheduleNotify() {
    if (_disposed || _notifyScheduled) return;
    _notifyScheduled = true;
    scheduleMicrotask(() {
      _notifyScheduled = false;
      if (!_disposed) notifyListeners();
    });
  }

  bool _store(String key, ImageInfo info) {
    if (_loaded.containsKey(key)) {
      _loaded.remove(key)?.dispose();
      _loaded[key] = info;
      return true;
    }
    while (_loaded.length >= maxEntries) {
      String? victim;
      for (final candidate in _loaded.keys) {
        if (!_frameKeys.contains(candidate)) {
          victim = candidate;
          break;
        }
      }
      if (victim == null) {
        // 缓存已全被当前帧可见图占满：拒绝让已离开视口的陈旧解码结果挤掉可见图。
        if (!_frameKeys.contains(key)) {
          info.dispose();
          return false;
        }
        victim = _loaded.keys.first;
      }
      _loaded.remove(victim)?.dispose();
    }
    _loaded[key] = info;
    return true;
  }

  @override
  void dispose() {
    _disposed = true;
    for (final entry in _pending.values) {
      entry.stream.removeListener(entry.listener);
    }
    _pending.clear();
    for (final info in _loaded.values) {
      info.dispose();
    }
    _loaded.clear();
    _failed.clear();
    _frameKeys.clear();
    super.dispose();
  }
}

/// 一张待预解码的导出节点图目标尺寸（像素）。
@immutable
final class MindMapExportImageRequest {
  const MindMapExportImageRequest({
    required this.url,
    required this.width,
    required this.height,
  });

  final String url;
  final int width;
  final int height;

  int get pixels => width * height;
}

/// 按已完成的布局结果 [scene] 与输出缩放 [scale] 计算本次导出实际要画的图片及其
/// 目标解码尺寸：
/// - 只扫描 [scene.nodes]，收起分支中的图片不参与解码；
/// - 同一张图出现多次时取最大输出框；
/// - 全部图片目标像素总和超过 [maxTotalPixels] 时按面积等比收紧每张图的解码边界。
List<MindMapExportImageRequest> planMindMapExportImages(
  MindMapScene scene, {
  required double scale,
  int maxExtent = 1024,
  int maxTotalPixels = kMindMapExportMaxImagePixels,
}) {
  if (scale <= 0 || maxExtent <= 0 || maxTotalPixels <= 0) {
    return const <MindMapExportImageRequest>[];
  }
  final merged = <String, ({int width, int height})>{};
  for (final node in scene.nodes) {
    final item = node.content.image;
    if (item == null) continue;
    final url = item.image.url.trim();
    if (url.isEmpty) continue;
    final targetW = (item.rect.width * scale).ceil().clamp(1, maxExtent);
    final targetH = (item.rect.height * scale).ceil().clamp(1, maxExtent);
    final int desiredW;
    final int desiredH;
    if (item.image.isLongImage) {
      // 长图按顶部 cover 绘制：宽贴齐输出宽，高按原图纵横比向上取至 maxExtent。
      final ratio = item.image.aspectRatio!;
      desiredW = targetW;
      desiredH = (targetW / ratio).ceil().clamp(targetH, maxExtent);
    } else if (item.image.aspectRatio == null) {
      final side = math.max(targetW, targetH);
      desiredW = side;
      desiredH = side;
    } else {
      desiredW = targetW;
      desiredH = targetH;
    }
    final previous = merged[url];
    merged[url] = previous == null
        ? (width: desiredW, height: desiredH)
        : (
            width: math.max(previous.width, desiredW),
            height: math.max(previous.height, desiredH),
          );
  }
  if (merged.isEmpty) return const <MindMapExportImageRequest>[];

  var totalPixels = 0;
  for (final size in merged.values) {
    totalPixels += size.width * size.height;
  }
  final budgetScale = totalPixels > maxTotalPixels
      ? math.sqrt(maxTotalPixels / totalPixels)
      : 1.0;

  return <MindMapExportImageRequest>[
    for (final entry in merged.entries)
      MindMapExportImageRequest(
        url: entry.key,
        width: (entry.value.width * budgetScale).floor().clamp(1, maxExtent),
        height: (entry.value.height * budgetScale).floor().clamp(1, maxExtent),
      ),
  ];
}

/// 离屏导出 PNG / PDF 前按布局结果 [scene] 与输出缩放 [scale] 预解码可见节点图片，
/// 并受 [maxTotalPixels] 总像素预算约束。
///
/// 返回的 [ImageInfo] 由调用方在绘制完成后经 [disposePreloadedMindMapImages]
/// 统一释放，避免离屏导图中的图片为空白或泄露 GPU 纹理。
Future<Map<String, ImageInfo>> preloadMindMapImages(
  MindMapScene scene, {
  required double scale,
  int maxExtent = 1024,
  int maxTotalPixels = kMindMapExportMaxImagePixels,
  ImageProvider<Object> Function(String url)? imageProviderFor,
}) async {
  final plan = planMindMapExportImages(
    scene,
    scale: scale,
    maxExtent: maxExtent,
    maxTotalPixels: maxTotalPixels,
  );
  if (plan.isEmpty) return const <String, ImageInfo>{};
  final result = <String, ImageInfo>{};
  var usedPixels = 0;
  for (final request in plan) {
    final remaining = maxTotalPixels - usedPixels;
    if (remaining <= 0) break;
    var decodeW = request.width;
    var decodeH = request.height;
    if (decodeW * decodeH > remaining) {
      final ratio = math.sqrt(remaining / (decodeW * decodeH));
      decodeW = (decodeW * ratio).floor().clamp(1, decodeW);
      decodeH = (decodeH * ratio).floor().clamp(1, decodeH);
      if (decodeW * decodeH > remaining) break;
    }
    final info = await _decodeSingle(
      request.url,
      maxWidth: decodeW,
      maxHeight: decodeH,
      imageProviderFor: imageProviderFor,
    );
    if (info == null) continue;
    final pixels = info.image.width * info.image.height;
    if (usedPixels + pixels > maxTotalPixels && usedPixels > 0) {
      info.dispose();
      break;
    }
    result[request.url] = info;
    usedPixels += pixels;
  }
  return result;
}

void disposePreloadedMindMapImages(Map<String, ImageInfo> images) {
  for (final info in images.values) {
    info.dispose();
  }
}

Future<ImageInfo?> _decodeSingle(
  String url, {
  required int maxWidth,
  required int maxHeight,
  ImageProvider<Object> Function(String url)? imageProviderFor,
}) {
  final completer = Completer<ImageInfo?>();
  final provider = boundedImageProvider(
    (imageProviderFor ?? resolveDiaryImageProvider)(url),
    width: maxWidth,
    height: maxHeight,
  );
  final stream = provider.resolve(ImageConfiguration.empty);
  late final ImageStreamListener listener;
  listener = ImageStreamListener(
    (ImageInfo info, bool _) {
      stream.removeListener(listener);
      if (!completer.isCompleted) {
        completer.complete(info);
      } else {
        info.dispose();
      }
    },
    onError: (Object _, StackTrace? _) {
      stream.removeListener(listener);
      if (!completer.isCompleted) completer.complete(null);
    },
  );
  stream.addListener(listener);
  return completer.future.timeout(
    const Duration(seconds: 10),
    onTimeout: () {
      stream.removeListener(listener);
      return null;
    },
  );
}
