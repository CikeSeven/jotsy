import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:meta/meta.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'live_photo_packer.dart';
import 'live_photo_parse_worker.dart';
import 'live_photo_parser.dart';

/// 实况照片探测与视频提取缓存服务。
///
/// 职责边界：
/// - 探测（[resolve] / [peek] / [isResolved]）：判断本地图片是否为实况照片并
///   缓存其内嵌视频区间（[LivePhotoMetadata]）。网络 URL、`data:` 与 `asset:`
///   来源直接返回 null，不发起网络下载。探测结果存入内存 LRU，正文里看过的图
///   进看图页时首帧同步命中、不闪烁；并发数受限，避免多图正文触发 I/O 尖峰。
/// - 提取（[extractVideo]）：按需将内嵌视频流式提取到应用临时目录的
///   [cacheDirectoryName]（登记在 `StorageCacheCatalog`，受存储管理清理缓存
///   统一回收），同文件并发请求去重。
abstract final class LivePhotoService {
  /// 临时目录下存放已提取实况视频的缓存目录名。
  static const String cacheDirectoryName = 'live_photo_cache';

  /// 临时目录下存放导入期封装中转文件（如 iOS Live Photo 合成）的目录名。
  static const String importCacheDirectoryName = 'live_photo_import';

  static const int _capacity = 512;
  static const int _maxConcurrent = 4;

  static final LinkedHashMap<String, LivePhotoMetadata?> _cache =
      LinkedHashMap<String, LivePhotoMetadata?>();
  static final Map<
    String,
    Future<({bool completed, LivePhotoMetadata? metadata})>
  >
  _pendingOutcome =
      <String, Future<({bool completed, LivePhotoMetadata? metadata})>>{};
  static final Map<String, Future<LivePhotoMetadata?>> _pendingResolve =
      <String, Future<LivePhotoMetadata?>>{};
  static final Map<String, _LivePhotoDemand> _pendingDemands =
      <String, _LivePhotoDemand>{};
  static final Map<String, Future<String?>> _pendingExtract =
      <String, Future<String?>>{};
  static final Queue<Completer<void>> _waiters = Queue<Completer<void>>();
  static final LivePhotoParseWorker _worker = LivePhotoParseWorker();
  static int _running = 0;
  static int _epoch = 0;

  static Future<Directory> Function()? _debugTemporaryDirectory;

  /// 测试用：替换临时目录位置；为 null 时恢复默认 [getTemporaryDirectory]。
  @visibleForTesting
  static set debugTemporaryDirectory(Future<Directory> Function()? value) {
    _debugTemporaryDirectory = value;
  }

  /// 清空内存探测缓存（内存压力或数据目录迁移时调用）。
  static void clearCache() {
    _epoch++;
    _cache.clear();
    _pendingOutcome.clear();
    _pendingResolve.clear();
    _pendingDemands.clear();
    _pendingExtract.clear();
    _worker.shutdownIfIdle();
  }

  /// 测试用：清空内存缓存、进行中的映射并回收后台探测 worker。
  @visibleForTesting
  static void debugReset() {
    clearCache();
    _debugTemporaryDirectory = null;
    _worker.shutdown();
  }

  /// 是否已有探测结果（含非实况的 null 结果）。
  static bool isResolved(String source) {
    if (_localPathOf(source) == null) return true;
    return _cache.containsKey(source);
  }

  /// 已缓存的实况元信息；未探测或非实况都返回 null，用 [isResolved] 区分。
  static LivePhotoMetadata? peek(String source) => _cache[source];

  /// 探测 [source] 是否为实况照片；已缓存时同步返回，同一来源并发请求合并。
  ///
  /// [isStillNeeded] 给出时，排队等待并发许可期间若所有调用方均已离开视口，
  /// 则跳过本次磁盘探测且不把 null 写入缓存，避免快速滑动多图时后台任务堆积。
  static Future<LivePhotoMetadata?> resolve(
    String source, {
    bool Function()? isStillNeeded,
  }) {
    final path = _localPathOf(source);
    if (path == null) return Future<LivePhotoMetadata?>.value();
    if (_cache.containsKey(source)) {
      return Future<LivePhotoMetadata?>.value(_cache[source]);
    }
    if (isStillNeeded != null && !isStillNeeded()) {
      return Future<LivePhotoMetadata?>.value();
    }
    final outcome = resolveOutcome(source, isStillNeeded: isStillNeeded);
    return _pendingResolve[source] ??= outcome.then(
      (result) => result.metadata,
    );
  }

  /// 探测 [source] 是否为实况照片并返回是否真正完成探测（区分“排队期间离屏
  /// 取消”与“探测完成但中途内存压力清空缓存”）。
  static Future<({bool completed, LivePhotoMetadata? metadata})> resolveOutcome(
    String source, {
    bool Function()? isStillNeeded,
  }) {
    final path = _localPathOf(source);
    if (path == null) {
      return Future<({bool completed, LivePhotoMetadata? metadata})>.value((
        completed: true,
        metadata: null,
      ));
    }
    if (_cache.containsKey(source)) {
      return Future<({bool completed, LivePhotoMetadata? metadata})>.value((
        completed: true,
        metadata: _cache[source],
      ));
    }
    if (isStillNeeded != null && !isStillNeeded()) {
      return Future<({bool completed, LivePhotoMetadata? metadata})>.value((
        completed: false,
        metadata: null,
      ));
    }
    final epoch = _epoch;
    final demand = _pendingDemands.putIfAbsent(source, _LivePhotoDemand.new)
      ..add(isStillNeeded);
    return _pendingOutcome[source] ??= Zone.root
        .run(() => _resolveOnWorker(path, demand: demand))
        .then((result) {
          if (_epoch == epoch) {
            _pendingOutcome.remove(source);
            _pendingResolve.remove(source);
            _pendingDemands.remove(source);
            if (result.completed) {
              _remember(source, result.metadata);
            }
          }
          return result;
        });
  }

  static Future<({bool completed, LivePhotoMetadata? metadata})>
  _resolveOnWorker(String path, {required _LivePhotoDemand demand}) async {
    final result = await _withPermit<({LivePhotoMetadata? metadata})>(
      () async => (metadata: await _worker.parse(path)),
      isStillNeeded: () => demand.isStillNeeded,
    );
    if (result == null) {
      return (completed: false, metadata: null);
    }
    return (completed: true, metadata: result.metadata);
  }

  /// 提取 [source] 内嵌的实况视频到临时缓存并返回本地路径；非实况或失败为 null。
  static Future<String?> extractVideo(String source) {
    final path = _localPathOf(source);
    if (path == null) return Future<String?>.value();
    // 磁盘统计、缓存探测与流式提取不依赖调用方 Zone；放到 root Zone 执行，
    // 保证即使调用方处于测试 FakeAsync 子 Zone，真实文件 I/O 也不会卡住。
    return Zone.root.run(() => _extractLocalVideo(source, path));
  }

  static Future<String?> _extractLocalVideo(String source, String path) async {
    final metadata = await resolve(source);
    if (metadata == null) return null;

    final FileStat stat;
    try {
      stat = await File(path).stat();
      if (stat.type != FileSystemEntityType.file) return null;
    } on FileSystemException {
      return null;
    }

    final hash = sha1
        .convert(
          utf8.encode(
            '$path|${stat.size}|${stat.modified.millisecondsSinceEpoch}|'
            '${metadata.videoOffset}|${metadata.videoLength}',
          ),
        )
        .toString();
    final key = '$hash${metadata.fileExtension}';
    final epoch = _epoch;

    return _pendingExtract[key] ??= () async {
      try {
        final temp =
            await (_debugTemporaryDirectory ?? getTemporaryDirectory)();
        final targetPath = p.join(temp.path, cacheDirectoryName, key);
        final targetFile = File(targetPath);
        if (await targetFile.exists()) {
          final existingSize = await targetFile.length();
          if (existingSize == metadata.videoLength) {
            // 刷新访问时间，避免近期播放中的缓存被存储清理误删。
            try {
              await targetFile.setLastModified(DateTime.now());
            } on FileSystemException {
              // 忽略刷新失败。
            }
            return targetPath;
          }
        }
        final ok = await _withPermit(
          () => extractLivePhotoVideoToFile(
            sourcePath: path,
            metadata: metadata,
            targetPath: targetPath,
          ),
        );
        return ok == true ? targetPath : null;
      } catch (_) {
        return null;
      } finally {
        if (_epoch == epoch) {
          _pendingExtract.remove(key);
        }
      }
    }();
  }

  /// 仅允许本地文件路径（普通路径或 `file:` URI）；网络、data 与 asset 返回 null。
  static String? _localPathOf(String source) {
    final trimmed = source.trim();
    if (trimmed.isEmpty) return null;
    if (trimmed.startsWith('data:') || trimmed.startsWith('asset:')) {
      return null;
    }
    final uri = Uri.tryParse(trimmed);
    if (uri != null &&
        (uri.scheme == 'http' ||
            uri.scheme == 'https' ||
            uri.scheme == 'content')) {
      return null;
    }
    if (uri != null && uri.scheme == 'file') {
      try {
        return File.fromUri(uri).path;
      } catch (_) {
        return null;
      }
    }
    return trimmed;
  }

  static void _remember(String source, LivePhotoMetadata? metadata) {
    _cache.remove(source);
    _cache[source] = metadata;
    while (_cache.length > _capacity) {
      _cache.remove(_cache.keys.first);
    }
  }

  static Future<T?> _withPermit<T>(
    Future<T> Function() action, {
    bool Function()? isStillNeeded,
  }) async {
    while (_running >= _maxConcurrent) {
      if (isStillNeeded != null && !isStillNeeded()) return null;
      final waiter = Completer<void>();
      _waiters.addLast(waiter);
      await waiter.future;
    }
    if (isStillNeeded != null && !isStillNeeded()) {
      _wakeNextWaiter();
      return null;
    }
    _running++;
    try {
      return await action();
    } finally {
      _running--;
      _wakeNextWaiter();
    }
  }

  static void _wakeNextWaiter() {
    if (_running < _maxConcurrent && _waiters.isNotEmpty) {
      // 后进先出：快速滑过多图后优先探测当前停留在视口内的图片。
      _waiters.removeLast().complete();
    }
  }
}

class _LivePhotoDemand {
  bool _hasUnconditional = false;
  final List<bool Function()> _checks = <bool Function()>[];

  void add(bool Function()? check) {
    if (check == null) {
      _hasUnconditional = true;
    } else {
      _checks.add(check);
    }
  }

  bool get isStillNeeded =>
      _hasUnconditional || _checks.any((check) => check());
}
