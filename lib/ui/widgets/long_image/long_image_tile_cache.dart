import 'dart:async';
import 'dart:collection';

import 'package:flutter/painting.dart';

/// 长图分片纹理的全局有界 LRU 账本。
///
/// 为什么要单独控长图分片的预算：
/// 完整展开的十几屏长截图或多张连续长图滚过一遍会产生几十个 3–5 MB 的解码
/// 纹理，全部留在 Flutter 默认 100 MB 的全局 `ImageCache` 里，既会把应用其余
/// 封面、缩略图与背景图全部挤出去，又容易在低内存机型上推高原生纹理峰值。
/// 反过来若分片一离开屏幕就立即驱逐，用户轻微往回滑就会缓存未命中而闪一下。
///
/// 这里按 LRU 跟踪长图分片的 [ImageProvider]：
/// - 正在屏幕/预取窗口中挂载的分片引用计数 > 0，绝不驱逐；
/// - 离开视口的分片先留在热缓存里，方便回滚 0ms 同步命中；
/// - 当长图分片总估算字节数或片数超过上限（默认 48 MB / 20 片）时，从最久
///   未使用的非活跃分片起经 `provider.obtainKey()` 取得 Flutter 实际的缓存键
///   （如 `ResizeImageKey`），再调用 `imageCache.evict(cacheKey, includeLive: false)`
///   释放，既保回滚流畅又真正锁死内存天花板。
class LongImageTileCache {
  LongImageTileCache({
    this.maxBytes = defaultMaxBytes,
    this.maxEntries = defaultMaxEntries,
    bool Function(Object key)? evict,
  }) : _customEvict = evict;

  /// 长图分片允许占用全局 ImageCache 的默认字节预算（24 MB，RGBA 估算）。
  static const int defaultMaxBytes = 24 * 1024 * 1024;

  /// 长图分片默认最大保留片数。
  static const int defaultMaxEntries = 12;

  static LongImageTileCache instance = LongImageTileCache();

  final int maxBytes;
  final int maxEntries;
  final bool Function(Object key)? _customEvict;

  final LinkedHashMap<Object, _TileCacheEntry> _entries =
      LinkedHashMap<Object, _TileCacheEntry>();
  int _trackedBytes = 0;
  int _generation = 0;

  int get trackedCount => _entries.length;
  int get trackedBytes => _trackedBytes;
  int get activeCount =>
      _entries.values.where((entry) => entry.activeRefs > 0).length;

  /// 标记分片进入活跃挂载态并刷新其 LRU 热度。
  void markActive(
    Object provider, {
    required int estimatedBytes,
    ImageConfiguration configuration = ImageConfiguration.empty,
  }) {
    final safeBytes = estimatedBytes < 0 ? 0 : estimatedBytes;
    final existing = _entries.remove(provider);
    if (existing != null) {
      _trackedBytes -= existing.bytes;
      existing.bytes = safeBytes;
      existing.activeRefs += 1;
      existing.configuration = configuration;
      _entries[provider] = existing;
      _trackedBytes += safeBytes;
    } else {
      _entries[provider] = _TileCacheEntry(
        bytes: safeBytes,
        activeRefs: 1,
        configuration: configuration,
      );
      _trackedBytes += safeBytes;
    }
    _trim();
  }

  /// 标记分片卸载离开挂载态；若超出预算则从最旧的非活跃分片开始回收。
  void markInactive(Object provider) {
    final existing = _entries[provider];
    if (existing == null) return;
    if (existing.activeRefs > 0) {
      existing.activeRefs -= 1;
    }
    _trim();
  }

  /// 主动移除并驱逐指定分片（例如系统清理临时目录导致解码失败时）。
  void evict(
    Object provider, {
    ImageConfiguration configuration = ImageConfiguration.empty,
    bool includeLive = true,
  }) {
    final removed = _entries.remove(provider);
    if (removed != null) {
      _trackedBytes -= removed.bytes;
    }
    _evictKey(
      provider,
      configuration: removed?.configuration ?? configuration,
      includeLive: includeLive,
    );
  }

  /// 驱逐全部非活跃分片（切后台或内存压力时释放已离屏但仍留在热缓存里的纹理，
  /// 正在视口中挂载的活跃分片保持不动）。
  void evictAllInactive() {
    final toRemove = <Object>[
      for (final entry in _entries.entries)
        if (entry.value.activeRefs <= 0) entry.key,
    ];
    for (final key in toRemove) {
      final removed = _entries.remove(key);
      if (removed != null) {
        _trackedBytes -= removed.bytes;
      }
      _evictKey(
        key,
        configuration: removed?.configuration ?? ImageConfiguration.empty,
        includeLive: false,
      );
    }
  }

  /// 清空整份分片账本并驱逐已追踪条目（数据目录迁移时调用）。
  void clear() {
    final snapshot = _entries.entries.toList(growable: false);
    _generation += 1;
    _entries.clear();
    _trackedBytes = 0;
    for (final entry in snapshot) {
      _evictKey(
        entry.key,
        configuration: entry.value.configuration,
        includeLive: true,
      );
    }
  }

  /// 测试用：重置账本（不触发驱逐回调）。
  void debugReset() {
    _generation += 1;
    _entries.clear();
    _trackedBytes = 0;
  }

  void _trim() {
    if (_trackedBytes <= maxBytes && _entries.length <= maxEntries) {
      return;
    }
    final toRemove = <Object>[];
    var bytes = _trackedBytes;
    var count = _entries.length;
    for (final entry in _entries.entries) {
      if (bytes <= maxBytes && count <= maxEntries) {
        break;
      }
      if (entry.value.activeRefs > 0) {
        continue;
      }
      toRemove.add(entry.key);
      bytes -= entry.value.bytes;
      count -= 1;
    }
    for (final key in toRemove) {
      final removed = _entries.remove(key);
      if (removed != null) {
        _trackedBytes -= removed.bytes;
      }
      _evictKey(
        key,
        configuration: removed?.configuration ?? ImageConfiguration.empty,
        includeLive: false,
      );
    }
  }

  void _evictKey(
    Object key, {
    required ImageConfiguration configuration,
    required bool includeLive,
  }) {
    final custom = _customEvict;
    if (custom != null) {
      custom(key);
      return;
    }
    if (key is! ImageProvider) {
      PaintingBinding.instance.imageCache.evict(key, includeLive: includeLive);
      return;
    }
    final generation = _generation;
    final Future<Object> keyFuture;
    try {
      keyFuture = key.obtainKey(configuration);
    } catch (_) {
      return;
    }
    // ResizeImage 包装的 FileImage / MemoryImage / NetworkImage 均返回
    // SynchronousFuture<ResizeImageKey>，.then 会在此同步完成淘汰。
    unawaited(
      keyFuture.then<void>((Object cacheKey) {
        if (generation != _generation) {
          return;
        }
        // 异步 obtainKey 期间分片若被重新激活，跳过陈旧的预算淘汰。
        if (!includeLive && _entries.containsKey(key)) {
          return;
        }
        PaintingBinding.instance.imageCache.evict(
          cacheKey,
          includeLive: includeLive,
        );
      }, onError: (Object _, StackTrace _) {}),
    );
  }
}

class _TileCacheEntry {
  _TileCacheEntry({
    required this.bytes,
    required this.activeRefs,
    required this.configuration,
  });

  int bytes;
  int activeRefs;
  ImageConfiguration configuration;
}

/// 估算单张分片按 [decodeWidth] 解码后的 RGBA 像素字节数。
int estimateLongImageTileBytes({
  required int sourceWidth,
  required int sourceHeight,
  required int decodeWidth,
}) {
  if (sourceWidth <= 0 || sourceHeight <= 0 || decodeWidth <= 0) {
    return 0;
  }
  final scale = decodeWidth < sourceWidth ? decodeWidth / sourceWidth : 1.0;
  final w = (sourceWidth * scale).ceil().clamp(1, sourceWidth);
  final h = (sourceHeight * scale).ceil().clamp(1, sourceHeight);
  return w * h * 4;
}
