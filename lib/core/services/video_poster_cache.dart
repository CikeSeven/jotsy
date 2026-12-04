import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'storage/media_compressor.dart';
import 'storage/storage_usage_models.dart';

/// 视频的封面帧（一帧 JPEG）与元信息（尺寸、时长）：正文视频卡片 / 小图与
/// 存储管理的缩略图共用这一份生成与缓存（#252）。
///
/// - 输入：视频的绝对路径；调用方已经知道字节数与修改时间时一并传入（存储
///   管理扫描时就有），省一次 stat。
/// - 输出：临时目录 [directoryName] 下的 JPEG 路径，或 [StorageVideoInfo]。
///   平台取不到帧（只有 Android 有原生实现，见 [MediaCompressor.supportsVideoInfo]）、
///   文件不存在或解码失败时为 null，调用方画占位。
/// - 副作用：写缓存文件。缓存键含路径、大小、修改时间与最长边：同一路径的
///   文件被替换后自然换一帧；旧帧由存储管理的“清理缓存”回收（目录登记在
///   `StorageCacheCatalog`）。
///
/// 同一键的并发请求只生成一次；失败不记住（文件可能刚复制完），下次再试。
/// 原生取帧与元信息探测限制最大并发数，按后进先出调度并在等待期间跳过已离屏
/// 的请求，避免快速滚动时旧的离屏视频阻塞当前视口。
class VideoPosterCache {
  VideoPosterCache({
    MediaCompressor? compressor,
    Future<Directory> Function()? temporaryDirectory,
  }) : compressor = compressor ?? createPlatformMediaCompressor(),
       _temporaryDirectory = temporaryDirectory ?? getTemporaryDirectory;

  /// 应用内共用的实例（正文视频卡片与小图）；存储管理带着自己的压缩器另建一个，
  /// 磁盘缓存仍是同一个目录。
  static final VideoPosterCache shared = VideoPosterCache();

  /// 缓存目录名。沿用存储管理最早用的名字：已有的缓存仍在“清理缓存”的清单里。
  static const String directoryName = 'storage_video_thumbs';

  /// 存储管理列表 / 网格缩略图的最长边（像素）。
  static const int listMaxSide = 320;

  static const int _infoCapacity = 256;
  static const int _posterCapacity = 256;
  static const int _maxConcurrentNativeOps = 2;
  static final Object _stillNeededZoneKey = Object();

  /// 在 [body] 内发起的 [posterOf] / [infoOf] 请求在排队等待原生并发许可前会
  /// 核对 [isStillNeeded]：若调用方已滚出视口或销毁且无其他需要该结果的请求，
  /// 则跳过本次原生调用并提前返回 null，把原生通道留给当前可见视频。
  static Future<T> withCancellation<T>(
    bool Function() isStillNeeded,
    Future<T> Function() body,
  ) => runZoned(
    body,
    zoneValues: <Object, Object?>{_stillNeededZoneKey: isStillNeeded},
  );

  final MediaCompressor compressor;
  final Future<Directory> Function() _temporaryDirectory;
  final Map<String, Future<String?>> _pending = <String, Future<String?>>{};
  final Map<String, _PendingDemand> _pendingPosterDemands =
      <String, _PendingDemand>{};
  final LinkedHashMap<String, String> _posters =
      LinkedHashMap<String, String>();
  final LinkedHashMap<String, StorageVideoInfo> _infos =
      LinkedHashMap<String, StorageVideoInfo>();
  final Map<String, Future<StorageVideoInfo?>> _pendingInfo =
      <String, Future<StorageVideoInfo?>>{};
  final Map<String, _PendingDemand> _pendingInfoDemands =
      <String, _PendingDemand>{};
  final Queue<Completer<void>> _waiters = Queue<Completer<void>>();
  int _runningNativeOps = 0;
  int _epoch = 0;

  /// 本平台能不能取帧与元信息；不能时一律返回 null，调用方可以直接画占位。
  bool get isSupported => compressor.supportsVideoInfo;

  /// 已缓存的视频元信息（未探测或失败时为 null）。
  StorageVideoInfo? peekInfo(String path) {
    final normalized = _localPathOf(path);
    if (normalized.isEmpty) return null;
    return _infos[normalized];
  }

  /// 已缓存的视频封面帧路径（未加载或已失效时为 null）；用于重建或滚回视口时
  /// 首帧同步上屏，避免在异步 `stat` 完成前闪一下空白底色。
  String? peekPoster(String path, {int maxSide = listMaxSide}) {
    if (!isSupported) return null;
    final normalized = _localPathOf(path);
    if (normalized.isEmpty) return null;
    return _posters[_posterMemoryKey(normalized, maxSide)];
  }

  /// 使指定视频的封面缓存失效（例如系统后台清理了临时目录或缓存 JPEG 解码
  /// 失败），删除已损坏的缓存文件，供调用方重新取帧恢复。
  Future<void> invalidatePoster(
    String path, {
    int maxSide = listMaxSide,
    String? brokenPath,
  }) async {
    final normalized = _localPathOf(path);
    final remembered = normalized.isEmpty
        ? null
        : _posters.remove(_posterMemoryKey(normalized, maxSide));
    final toDelete = <String>{
      if (remembered != null && remembered.isNotEmpty) remembered,
      if (brokenPath != null && brokenPath.isNotEmpty) brokenPath,
    };
    for (final target in toDelete) {
      try {
        final file = File(target);
        if (await file.exists()) {
          await file.delete();
        }
      } on FileSystemException {
        // 已被系统清理或无法删除，忽略即可。
      }
    }
  }

  /// 探测 [path] 的宽高与时长（只走轻量元信息读取，不创建播放器）；已缓存时
  /// 直接返回，同一路径的并发请求合并，失败不缓存。
  Future<StorageVideoInfo?> infoOf(String path) {
    final normalized = _localPathOf(path);
    if (!isSupported || normalized.isEmpty) {
      return Future<StorageVideoInfo?>.value();
    }
    final cached = _infos[normalized];
    if (cached != null) return Future<StorageVideoInfo?>.value(cached);
    final demand = _pendingInfoDemands.putIfAbsent(
      normalized,
      _PendingDemand.new,
    )..add(_currentStillNeeded());
    return _pendingInfo[normalized] ??= _probeInfo(
      normalized,
      demand: demand,
      epoch: _epoch,
    );
  }

  Future<StorageVideoInfo?> _probeInfo(
    String path, {
    required _PendingDemand demand,
    required int epoch,
  }) async {
    try {
      final result = await _withPermit(
        () => compressor.probeVideos([path]),
        isStillNeeded: () => demand.isStillNeeded,
      );
      if (result == null) return null;
      final info = result[path];
      if (info != null && _epoch == epoch) {
        _rememberInfo(path, info);
      }
      return info;
    } finally {
      if (_epoch == epoch) {
        _pendingInfo.remove(path);
        _pendingInfoDemands.remove(path);
      }
    }
  }

  void _rememberInfo(String path, StorageVideoInfo info) {
    _infos.remove(path);
    _infos[path] = info;
    while (_infos.length > _infoCapacity) {
      _infos.remove(_infos.keys.first);
    }
  }

  void _rememberPoster(String path, int maxSide, String target) {
    final key = _posterMemoryKey(path, maxSide);
    _posters.remove(key);
    _posters[key] = target;
    while (_posters.length > _posterCapacity) {
      _posters.remove(_posters.keys.first);
    }
  }

  /// 清空内存元信息、封面路径与进行中缓存（内存压力或数据目录迁移时调用）。
  void clearCache() {
    _epoch++;
    _infos.clear();
    _posters.clear();
    _pending.clear();
    _pendingPosterDemands.clear();
    _pendingInfo.clear();
    _pendingInfoDemands.clear();
  }

  /// [path] 的封面帧路径，最长边不超过 [maxSide] 像素；见类型说明。
  Future<String?> posterOf(
    String path, {
    int maxSide = listMaxSide,
    int? bytes,
    DateTime? modifiedAt,
  }) async {
    final normalized = _localPathOf(path);
    if (!isSupported || normalized.isEmpty) return null;
    final stillNeeded = _currentStillNeeded();
    if (stillNeeded != null && !stillNeeded()) return null;
    final memoryKey = _posterMemoryKey(normalized, maxSide);
    var size = bytes;
    var modified = modifiedAt;
    if (size == null || modified == null) {
      try {
        final stat = await File(normalized).stat();
        if (stat.type != FileSystemEntityType.file) {
          _posters.remove(memoryKey);
          return null;
        }
        size ??= stat.size;
        modified ??= stat.modified;
      } on FileSystemException {
        _posters.remove(memoryKey);
        return null;
      }
    }
    if (stillNeeded != null && !stillNeeded()) return null;
    final name = sha1
        .convert(
          utf8.encode(
            '$normalized|$size|${modified.millisecondsSinceEpoch}|$maxSide',
          ),
        )
        .toString();
    final demand = _pendingPosterDemands.putIfAbsent(name, _PendingDemand.new)
      ..add(stillNeeded);
    final epoch = _epoch;
    return _pending[name] ??= () async {
      try {
        final target = p.join(
          (await _temporaryDirectory()).path,
          directoryName,
          '$name.jpg',
        );
        final targetFile = File(target);
        final existingStat = await targetFile.stat();
        if (existingStat.type == FileSystemEntityType.file) {
          if (existingStat.size > 0) {
            if (_epoch == epoch) {
              _rememberPoster(normalized, maxSide, target);
            }
            return target;
          }
          // 清理历史上因压缩失败或异常中断留下的 0 字节损坏缓存，避免永久白屏。
          try {
            await targetFile.delete();
          } on FileSystemException {
            // 忽略删除失败，交由原生取帧覆写。
          }
        }
        final ok = await _withPermit(
          () => compressor.videoThumbnail(
            normalized,
            target: target,
            maxSide: maxSide,
          ),
          isStillNeeded: () => demand.isStillNeeded,
        );
        if (ok != true) {
          // 源文件版本已变但新版本取帧失败时清掉旧版本内存封面，避免继续展示旧画面。
          if (_epoch == epoch &&
              _posters[memoryKey] != null &&
              _posters[memoryKey] != target) {
            _posters.remove(memoryKey);
          }
          return null;
        }
        final writtenStat = await targetFile.stat();
        if (writtenStat.type != FileSystemEntityType.file ||
            writtenStat.size <= 0) {
          try {
            if (writtenStat.type == FileSystemEntityType.file) {
              await targetFile.delete();
            }
          } on FileSystemException {
            // 忽略清理失败。
          }
          if (_epoch == epoch &&
              _posters[memoryKey] != null &&
              _posters[memoryKey] != target) {
            _posters.remove(memoryKey);
          }
          return null;
        }
        if (_epoch == epoch) {
          _rememberPoster(normalized, maxSide, target);
        }
        return target;
      } finally {
        // 完成后立即移除进行中 Future，避免长期堆积闭包，也防止磁盘清理缓存后
        // 永远返回已被删掉的旧路径。
        if (_epoch == epoch) {
          _pending.remove(name);
          _pendingPosterDemands.remove(name);
        }
      }
    }();
  }

  Future<T?> _withPermit<T>(
    Future<T?> Function() action, {
    bool Function()? isStillNeeded,
  }) async {
    while (_runningNativeOps >= _maxConcurrentNativeOps) {
      if (isStillNeeded != null && !isStillNeeded()) return null;
      final waiter = Completer<void>();
      _waiters.addLast(waiter);
      await waiter.future;
    }
    if (isStillNeeded != null && !isStillNeeded()) {
      _wakeNextWaiter();
      return null;
    }
    _runningNativeOps++;
    try {
      return await action();
    } finally {
      _runningNativeOps--;
      _wakeNextWaiter();
    }
  }

  void _wakeNextWaiter() {
    if (_runningNativeOps < _maxConcurrentNativeOps && _waiters.isNotEmpty) {
      // 后进先出：用户快速滑过很多视频后停下时，当前可见视频优先拿到原生通道。
      _waiters.removeLast().complete();
    }
  }

  static bool Function()? _currentStillNeeded() {
    final value = Zone.current[_stillNeededZoneKey];
    return value is bool Function() ? value : null;
  }

  static String _posterMemoryKey(String normalizedPath, int maxSide) =>
      '$normalizedPath|$maxSide';

  static String _localPathOf(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    final uri = Uri.tryParse(trimmed);
    if (uri != null && uri.scheme == 'file') {
      try {
        return File.fromUri(uri).path;
      } catch (_) {
        return trimmed;
      }
    }
    return trimmed;
  }
}

/// 合并同一键的并发请求时，追踪是否仍有任一调用方需要该结果。
class _PendingDemand {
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
