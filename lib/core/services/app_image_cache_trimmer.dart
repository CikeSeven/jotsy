import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/services.dart' show AssetBundle, rootBundle;
import 'package:flutter/widgets.dart';

import 'app_memory_manager.dart';

/// 按 [AppMemoryTrimLevel] 回收 Flutter 全局 [ImageCache]。
///
/// 职责边界：
/// - 输入：全局 [ImageCache] 与回收档位 [AppMemoryTrimLevel]；
/// - 副作用：释放非活跃缓存，并在必要时清理已失去监听者的孤儿 live 条目；
/// - 绝不触发任何新的图片解码或 IO。
///
/// 为什么不能在 `pressure` 时无条件 `clearLiveImages()`，也不能完全不管 `_liveImages`：
/// - Android 退后台时 `onTrimMemory(TRIM_MEMORY_UI_HIDDEN)` 会经引擎触发 `pressure`。
///   直接 `clearLiveImages()` 不会释放已挂载组件仍持有的纹理，反而会让切回后打开/
///   关闭日记翻转 `TickerMode` 时所有列表 `Image` 缓存未命中、瞬间置空闪白并重复解码；
/// - 反过来，在系统开启「减少动画」等暂停场景下，Flutter 暂停中的裸 `Image` 若因
///   反色/主题等依赖变更重解析并命中 `_cache`，`ImageCache.putIfAbsent` 会将其重新
///   登记到 `_liveImages`，但暂停中的 `Image` 不会重新挂监听，卸载时因而不会触发
///   `onLastListenerRemoved`，形成 0 监听者的孤儿 live 驻留。
///
/// 因此在 `background` / `pressure` 时先收集当前已挂载元素树中仍在 `_liveImages`
/// 的既有 `ImageStreamCompleter`，整体清空 `_cache` 与 `_liveImages` 释放孤儿条目，
/// 再仅把仍挂载且确实仍有活跃监听者的 `completer` 无解码地写回 `_liveImages` 并清掉
/// 顺带写入的 `_cache` 副本；`relocation`（切换数据目录重启容器）则无条件全清。
void trimAppImageCache(ImageCache cache, AppMemoryTrimLevel level) {
  cache.clear();
  if (level == AppMemoryTrimLevel.relocation) {
    cache.clearLiveImages();
    return;
  }
  if (cache.liveImageCount == 0) {
    return;
  }

  final retained = _collectMountedLiveCompleters(cache);
  // Step 2 中命中 `_liveImages` 的 `putIfAbsent` 会顺带把条目写回 `_cache`，
  // 这里一并清掉后再清空 `_liveImages`，确保下一步只恢复仍挂载且仍有活跃监听者
  // 的既有 `completer`（0 监听孤儿条目在 `putIfAbsent` 内部移除临时监听时会立刻
  // 触发 `onLastListenerRemoved` 自动退出 `_liveImages`）。
  cache
    ..clear()
    ..clearLiveImages();

  if (retained.isEmpty) {
    return;
  }
  for (final MapEntry<Object, ImageStreamCompleter> entry in retained.entries) {
    cache.putIfAbsent(entry.key, () => entry.value);
  }
  cache.clear();
}

Map<Object, ImageStreamCompleter> _collectMountedLiveCompleters(
  ImageCache cache,
) {
  final root = WidgetsBinding.instance.rootElement;
  if (root == null) {
    return const <Object, ImageStreamCompleter>{};
  }
  final retained = <Object, ImageStreamCompleter>{};

  void collect(ImageProvider<Object> provider, ImageConfiguration config) {
    final Future<Object> keyFuture;
    try {
      keyFuture = provider.obtainKey(config);
    } catch (_) {
      return;
    }
    // 仅同步采集 SynchronousFuture（FileImage / NetworkImage / MemoryImage /
    // BoundedCoverImage / ResizeImage / _DataUriImageProvider 等）；异步 key
    // （如 AssetImage）不能在同步清理结束后回写。
    var syncPhase = true;
    keyFuture.then<void>((Object key) {
      if (!syncPhase || retained.containsKey(key)) {
        return;
      }
      if (!cache.statusForKey(key).live) {
        return;
      }
      final completer = cache.putIfAbsent(
        key,
        () => throw StateError('Expected live ImageCache entry for $key'),
      );
      if (completer != null) {
        retained[key] = completer;
      }
    }, onError: (Object _, StackTrace _) {});
    syncPhase = false;
  }

  void visit(
    Element element,
    AssetBundle bundle,
    double devicePixelRatio,
    Locale? locale,
    TextDirection? textDirection,
  ) {
    if (!element.mounted) {
      return;
    }
    final widget = element.widget;
    if (widget is DefaultAssetBundle) {
      bundle = widget.bundle;
    } else if (widget is MediaQuery) {
      devicePixelRatio = widget.data.devicePixelRatio;
    } else if (widget is Localizations) {
      locale = widget.locale;
    } else if (widget is Directionality) {
      textDirection = widget.textDirection;
    } else if (widget is Image) {
      final size = widget.width != null && widget.height != null
          ? Size(widget.width!, widget.height!)
          : null;
      collect(
        widget.image,
        ImageConfiguration(
          bundle: bundle,
          devicePixelRatio: devicePixelRatio,
          locale: locale,
          textDirection: textDirection,
          size: size,
          platform: defaultTargetPlatform,
        ),
      );
    } else if (widget is DecoratedBox) {
      final decoration = widget.decoration;
      if (decoration is BoxDecoration && decoration.image != null) {
        collect(
          decoration.image!.image,
          ImageConfiguration(
            bundle: bundle,
            devicePixelRatio: devicePixelRatio,
            locale: locale,
            textDirection: textDirection,
            platform: defaultTargetPlatform,
          ),
        );
      }
    }
    element.visitChildren((Element child) {
      visit(child, bundle, devicePixelRatio, locale, textDirection);
    });
  }

  visit(root, rootBundle, 1.0, null, null);
  return retained;
}
