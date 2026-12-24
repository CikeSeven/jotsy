// 本地录音文件播放器封装：隔离 `audioplayers` 插件实例的懒创建、流转发与
// 故障自愈，避免渲染正文时提前打开平台音频会话或因底层播放器进入异常态卡死。
//
// 输入：本地音频文件路径与播放控制指令（播放、暂停、恢复、跳转、销毁）。
// 输出：稳定的播放状态、进度与时长广播流。
// 副作用：首次 `play` 时创建原生播放器；发生调用异常或底层流错误时立即释放
// 受损的原生实例，保证下次 `play` 在全新实例上干净重建。

import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:node_diary/core/services/app_platform.dart';

abstract interface class AudioPlaybackService {
  Stream<PlayerState> get states;
  Stream<Duration> get positions;
  Stream<Duration> get durations;
  Future<void> play(String path);
  Future<void> pause();
  Future<void> resume();
  Future<void> seek(Duration position);
  Future<void> dispose();
}

/// 构造 `audioplayers` 使用的本地文件源。
///
/// Android 端 `audioplayers_android_exo` 将源字符串直接交给 `MediaItem.fromUri`
/// （底层 `Uri.parse`），若裸路径含 `#`、`%` 等 URI 保留字符会被截断或误解码；
/// 转成标准 `file://` URI 后 `android.net.Uri.getPath()` 能无损还原真实路径。
/// 其他平台后端按文件系统路径读取，继续原样传递。
DeviceFileSource localAudioDeviceFileSource(String path, {bool? useFileUri}) {
  final encodeAsUri = useFileUri ?? AppPlatform.isAndroid;
  if (!encodeAsUri || path.startsWith('file://')) {
    return DeviceFileSource(path);
  }
  return DeviceFileSource(Uri.file(path).toString());
}

/// Plays a recorded local file. The player is created only on first use so
/// rendering a document neither starts playback nor opens a platform session.
///
/// 当底层原生播放器报错（调用抛异常或事件流报错）时立即销毁受损实例，下一次
/// `play` 会创建全新实例并继续桥接到同一组对外流，避免原生端错误态残留导致
/// 后续播放静默失效（如 `audioplayers_android_exo` 0.1.4 的 STATE_IDLE 残留）。
class LocalAudioPlaybackService implements AudioPlaybackService {
  LocalAudioPlaybackService({
    @visibleForTesting AudioPlaybackService Function()? backendFactory,
  }) : _backendFactory = backendFactory ?? _AudioPlayersBackend.new;

  final AudioPlaybackService Function() _backendFactory;
  final StreamController<PlayerState> _stateController =
      StreamController<PlayerState>.broadcast();
  final StreamController<Duration> _positionController =
      StreamController<Duration>.broadcast();
  final StreamController<Duration> _durationController =
      StreamController<Duration>.broadcast();
  final List<StreamSubscription<dynamic>> _backendSubscriptions = [];

  AudioPlaybackService? _backend;
  bool _disposed = false;

  @override
  Stream<PlayerState> get states => _stateController.stream;

  @override
  Stream<Duration> get positions => _positionController.stream;

  @override
  Stream<Duration> get durations => _durationController.stream;

  AudioPlaybackService _ensureBackend() {
    final existing = _backend;
    if (existing != null) return existing;
    final created = _backendFactory();
    _backend = created;
    _backendSubscriptions.addAll([
      created.states.listen(
        (state) {
          if (identical(_backend, created) &&
              !_disposed &&
              !_stateController.isClosed) {
            _stateController.add(state);
          }
        },
        onError: (Object error, StackTrace stackTrace) {
          _handleBackendStreamError(
            created,
            _stateController,
            error,
            stackTrace,
          );
        },
      ),
      created.positions.listen(
        (position) {
          if (identical(_backend, created) &&
              !_disposed &&
              !_positionController.isClosed) {
            _positionController.add(position);
          }
        },
        onError: (Object error, StackTrace stackTrace) {
          _handleBackendStreamError(
            created,
            _positionController,
            error,
            stackTrace,
          );
        },
      ),
      created.durations.listen(
        (duration) {
          if (identical(_backend, created) &&
              !_disposed &&
              !_durationController.isClosed) {
            _durationController.add(duration);
          }
        },
        onError: (Object error, StackTrace stackTrace) {
          _handleBackendStreamError(
            created,
            _durationController,
            error,
            stackTrace,
          );
        },
      ),
    ]);
    return created;
  }

  void _handleBackendStreamError(
    AudioPlaybackService backend,
    StreamController<dynamic> target,
    Object error,
    StackTrace stackTrace,
  ) {
    if (!identical(_backend, backend) || _disposed) return;
    // 先释放受损底层实例，再向上游报告错误，避免后续重试复用卡死的原生播放器。
    unawaited(_discardBackend(backend));
    if (!target.isClosed) {
      target.addError(error, stackTrace);
    }
  }

  Future<void> _discardBackend(AudioPlaybackService backend) async {
    if (!identical(_backend, backend)) return;
    _backend = null;
    final subscriptions = List<StreamSubscription<dynamic>>.of(
      _backendSubscriptions,
    );
    _backendSubscriptions.clear();
    for (final subscription in subscriptions) {
      unawaited(subscription.cancel());
    }
    try {
      await backend.dispose();
    } catch (_) {
      // 受损实例的释放失败不应遮盖原始错误或阻塞后续重建。
    }
  }

  @override
  Future<void> play(String path) async {
    if (_disposed) return;
    final backend = _ensureBackend();
    try {
      await backend.play(path);
    } catch (_) {
      await _discardBackend(backend);
      rethrow;
    }
  }

  @override
  Future<void> pause() async {
    final backend = _backend;
    if (_disposed || backend == null) return;
    try {
      await backend.pause();
    } catch (_) {
      await _discardBackend(backend);
      rethrow;
    }
  }

  @override
  Future<void> resume() async {
    if (_disposed) return;
    final backend = _backend;
    if (backend == null) {
      throw StateError('Audio player is not ready to resume');
    }
    try {
      await backend.resume();
    } catch (_) {
      await _discardBackend(backend);
      rethrow;
    }
  }

  @override
  Future<void> seek(Duration position) async {
    final backend = _backend;
    if (_disposed || backend == null) return;
    try {
      await backend.seek(position);
    } catch (_) {
      await _discardBackend(backend);
      rethrow;
    }
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    final backend = _backend;
    if (backend != null) {
      await _discardBackend(backend);
    }
    await _stateController.close();
    await _positionController.close();
    await _durationController.close();
  }
}

class _AudioPlayersBackend implements AudioPlaybackService {
  final AudioPlayer _player = AudioPlayer();

  @override
  Stream<PlayerState> get states => _player.onPlayerStateChanged;

  @override
  Stream<Duration> get positions => _player.onPositionChanged;

  @override
  Stream<Duration> get durations => _player.onDurationChanged;

  @override
  Future<void> play(String path) =>
      _player.play(localAudioDeviceFileSource(path));

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> resume() => _player.resume();

  @override
  Future<void> seek(Duration position) => _player.seek(position);

  @override
  Future<void> dispose() => _player.dispose();
}
