import 'dart:async';
import 'dart:collection';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import '../../../core/database/mind_map/mind_map_document.dart';
import '../../../core/database/mind_map/mind_map_image.dart';
import '../../diaries/models/diary_image_embed_data.dart';
import '../../widgets/long_image/long_image_policy.dart';

/// 导图画布与缩略图使用的有界 `ui.Image` 纹理缓存。
///
/// 画布在同步 `CustomPainter.paint` 中绘节点图片，无法直接挂载 `Image` 组件：
/// 命中缓存时同步交出 `ui.Image`，未命中时经 [boundedImageProvider] 异步受限
/// 解码，解完后 `notifyListeners()` 触发画布重绘一帧。持有固定上限（LRU），
/// 淘汰与 [dispose] 时安全释放不再使用的纹理（经 [ImageInfo.dispose]）。
class MindMapImageCache extends ChangeNotifier {
  MindMapImageCache({this.maxEntries = 48, this.maxExtent = 640});

  final int maxEntries;
  final int maxExtent;

  final LinkedHashMap<String, ImageInfo> _loaded =
      LinkedHashMap<String, ImageInfo>();
  final Map<String, ({ImageStream stream, ImageStreamListener listener})>
  _pending = <String, ({ImageStream stream, ImageStreamListener listener})>{};
  final Set<String> _failed = <String>{};
  bool _disposed = false;

  /// 同步获取 [url] 已解码的 `ui.Image`；尚未解码时自动发起异步解码并返回 null。
  ui.Image? resolve(String url) {
    final key = url.trim();
    if (_disposed || key.isEmpty) return null;
    final hit = _loaded.remove(key);
    if (hit != null) {
      // 刷新 LRU 顺序。
      _loaded[key] = hit;
      return hit.image;
    }
    if (!_pending.containsKey(key) && !_failed.contains(key)) {
      _load(key);
    }
    return null;
  }

  void _load(String key) {
    final provider = boundedImageProvider(
      resolveDiaryImageProvider(key),
      width: maxExtent,
      height: maxExtent,
    );
    final stream = provider.resolve(ImageConfiguration.empty);
    late final ImageStreamListener listener;
    listener = ImageStreamListener(
      (ImageInfo info, bool synchronousCall) {
        final entry = _pending.remove(key);
        entry?.stream.removeListener(entry.listener);
        if (_disposed) {
          info.dispose();
          return;
        }
        _store(key, info);
        // 同步命中时可能正处于 paint 阶段，放进微任务再通知重绘。
        if (synchronousCall) {
          scheduleMicrotask(() {
            if (!_disposed) notifyListeners();
          });
        } else {
          notifyListeners();
        }
      },
      onError: (Object error, StackTrace? stackTrace) {
        final entry = _pending.remove(key);
        entry?.stream.removeListener(entry.listener);
        if (!_disposed) _failed.add(key);
      },
    );
    _pending[key] = (stream: stream, listener: listener);
    stream.addListener(listener);
  }

  void _store(String key, ImageInfo info) {
    final previous = _loaded.remove(key);
    previous?.dispose();
    _loaded[key] = info;
    while (_loaded.length > maxEntries) {
      final oldestKey = _loaded.keys.first;
      _loaded.remove(oldestKey)?.dispose();
    }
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
    super.dispose();
  }
}

/// 离屏导出 PNG / PDF 前异步预解码导图内所有节点图片。
///
/// 返回的 [ImageInfo] 由调用方在绘制完成后经 [disposePreloadedMindMapImages]
/// 统一释放，避免离屏导图中的图片为空白或泄露 GPU 纹理。
Future<Map<String, ImageInfo>> preloadMindMapImages(
  MindMapDocument document, {
  int maxExtent = 1024,
}) async {
  final urls = <String>{...mindMapImagePaths(document)};
  if (urls.isEmpty) return const <String, ImageInfo>{};
  final result = <String, ImageInfo>{};
  for (final url in urls) {
    final info = await _decodeSingle(url, maxExtent: maxExtent);
    if (info != null) result[url] = info;
  }
  return result;
}

void disposePreloadedMindMapImages(Map<String, ImageInfo> images) {
  for (final info in images.values) {
    info.dispose();
  }
}

Future<ImageInfo?> _decodeSingle(String url, {required int maxExtent}) {
  final completer = Completer<ImageInfo?>();
  final provider = boundedImageProvider(
    resolveDiaryImageProvider(url),
    width: maxExtent,
    height: maxExtent,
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
