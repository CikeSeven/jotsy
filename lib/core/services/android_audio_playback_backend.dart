// Android 原生 `DiaryAudioPlayerChannel` 后端适配器。
//
// 输入：播放控制指令（play / pause / resume / seek / dispose）与本地文件路径。
// 输出：按 `playerId` 过滤后的状态、进度与时长广播流。
// 副作用：通过 `com.jotsy.diary/diary_audio_player` MethodChannel 驱动原生
// `MediaPlayer`，并共享单条 `com.jotsy.diary/diary_audio_player/events`
// EventChannel 分发各活跃播放器实例的事件。

import 'dart:async';

import 'package:audioplayers/audioplayers.dart' show PlayerState;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:node_diary/core/services/audio_playback_service.dart';

/// Android 原生 `DiaryAudioPlayerChannel` 后端（见 `DiaryAudioPlayerChannel.kt`）。
class AndroidNativeAudioPlaybackBackend implements AudioPlaybackService {
  AndroidNativeAudioPlaybackBackend({
    MethodChannel? methodChannel,
    EventChannel? eventChannel,
    String? playerId,
  }) : _methodChannel = methodChannel ?? _defaultMethodChannel,
       _eventChannel = eventChannel ?? _defaultEventChannel,
       playerId =
           playerId ??
           'diary_audio_${DateTime.now().microsecondsSinceEpoch}_${++_nextPlayerSeq}';

  @visibleForTesting
  static const String methodChannelName = 'com.jotsy.diary/diary_audio_player';
  @visibleForTesting
  static const String eventChannelName =
      'com.jotsy.diary/diary_audio_player/events';

  static const MethodChannel _defaultMethodChannel = MethodChannel(
    methodChannelName,
  );
  static const EventChannel _defaultEventChannel = EventChannel(
    eventChannelName,
  );
  static int _nextPlayerSeq = 0;

  final MethodChannel _methodChannel;
  final EventChannel _eventChannel;
  final String playerId;

  final StreamController<PlayerState> _stateController =
      StreamController<PlayerState>.broadcast();
  final StreamController<Duration> _positionController =
      StreamController<Duration>.broadcast();
  final StreamController<Duration> _durationController =
      StreamController<Duration>.broadcast();
  StreamSubscription<dynamic>? _eventSubscription;
  bool _disposed = false;

  @override
  Stream<PlayerState> get states {
    _ensureEventListening();
    return _stateController.stream;
  }

  @override
  Stream<Duration> get positions {
    _ensureEventListening();
    return _positionController.stream;
  }

  @override
  Stream<Duration> get durations {
    _ensureEventListening();
    return _durationController.stream;
  }

  void _ensureEventListening() {
    if (_disposed || _eventSubscription != null) return;
    _eventSubscription = _sharedEventsFor(_eventChannel).listen(
      _onNativeEvent,
      onError: (Object error, StackTrace stackTrace) {
        if (!_disposed && !_durationController.isClosed) {
          _durationController.addError(error, stackTrace);
        }
      },
    );
  }

  void _onNativeEvent(dynamic raw) {
    if (_disposed || raw is! Map) return;
    if (raw['playerId'] != playerId) return;
    switch (raw['type']) {
      case 'state':
        final state = _parseState(raw['state']);
        if (state != null && !_stateController.isClosed) {
          _stateController.add(state);
        }
      case 'position':
        final ms = raw['positionMs'];
        if (ms is int && ms >= 0 && !_positionController.isClosed) {
          _positionController.add(Duration(milliseconds: ms));
        }
      case 'duration':
        final ms = raw['durationMs'];
        if (ms is int && ms > 0 && !_durationController.isClosed) {
          _durationController.add(Duration(milliseconds: ms));
        }
      case 'error':
        final code = raw['code'] as String? ?? 'ANDROID_AUDIO_ERROR';
        final message = raw['message'] as String? ?? 'Playback failed';
        if (!_durationController.isClosed) {
          _durationController.addError(
            PlatformException(code: code, message: message),
          );
        }
    }
  }

  static PlayerState? _parseState(Object? raw) => switch (raw) {
    'playing' => PlayerState.playing,
    'paused' => PlayerState.paused,
    'completed' => PlayerState.completed,
    'stopped' => PlayerState.stopped,
    _ => null,
  };

  @override
  Future<void> play(String path) async {
    if (_disposed) return;
    _ensureEventListening();
    await _methodChannel.invokeMethod<void>('play', <String, Object>{
      'playerId': playerId,
      'path': path,
    });
  }

  @override
  Future<void> pause() async {
    if (_disposed) return;
    await _methodChannel.invokeMethod<void>('pause', <String, Object>{
      'playerId': playerId,
    });
  }

  @override
  Future<void> resume() async {
    if (_disposed) return;
    _ensureEventListening();
    await _methodChannel.invokeMethod<void>('resume', <String, Object>{
      'playerId': playerId,
    });
  }

  @override
  Future<void> seek(Duration position) async {
    if (_disposed) return;
    await _methodChannel.invokeMethod<void>('seek', <String, Object>{
      'playerId': playerId,
      'positionMs': position.inMilliseconds,
    });
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    final subscription = _eventSubscription;
    _eventSubscription = null;
    await subscription?.cancel();
    try {
      await _methodChannel.invokeMethod<void>('dispose', <String, Object>{
        'playerId': playerId,
      });
    } catch (_) {
      // 宿主已销毁或测试未注册通道时忽略释放报错。
    }
    await _stateController.close();
    await _positionController.close();
    await _durationController.close();
  }

  // 每个 EventChannel 仅建立一条原生订阅，由广播流按 playerId 分发给所有活跃实例。
  static final Expando<Stream<dynamic>> _sharedEventStreams =
      Expando<Stream<dynamic>>();

  static Stream<dynamic> _sharedEventsFor(EventChannel channel) {
    final existing = _sharedEventStreams[channel];
    if (existing != null) return existing;
    final stream = channel.receiveBroadcastStream();
    _sharedEventStreams[channel] = stream;
    return stream;
  }
}
