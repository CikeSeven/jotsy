import 'dart:async';

import 'package:audioplayers/audioplayers.dart' show PlayerState;
import 'package:flutter/foundation.dart';
import 'package:node_diary/core/database/audio_embed_codec.dart';
import 'package:node_diary/core/services/audio_playback_service.dart';

/// Owns one audio attachment's playback and pauses the previous attachment
/// before another starts. Rendering never initializes or plays audio.
class DiaryAudioPlayerController extends ChangeNotifier {
  DiaryAudioPlayerController({
    required this.recording,
    AudioPlaybackService? player,
  }) : _player = player ?? LocalAudioPlaybackService(),
       _duration = recording.duration;

  static DiaryAudioPlayerController? _active;
  final DiaryAudioAttachment recording;
  final AudioPlaybackService _player;
  final List<StreamSubscription<dynamic>> _subscriptions = [];
  bool _disposed = false;
  bool _playing = false;
  bool _loading = false;
  bool _failed = false;
  bool _ready = false;
  // 标记用户当前期望处于播放中，防止起播期间被 pause()/报错取消后，滞后的
  // PlayerState.playing 事件或起播 Future 返回把 UI 重新置回播放态。
  bool _wantPlaying = false;
  int _playbackGeneration = 0;
  Duration _position = Duration.zero;
  Duration _duration;

  bool get isPlaying => _playing;
  bool get isLoading => _loading;
  bool get hasFailed => _failed;
  bool get isDisposed => _disposed;
  Duration get position => _position;
  Duration get duration => _duration;

  static Future<void> pauseActive() async {
    await _active?.pause();
  }

  Future<void> toggle() async {
    if (_disposed || _loading) return;
    if (_playing) {
      await pause();
      return;
    }
    final generation = ++_playbackGeneration;
    _wantPlaying = true;
    _loading = true;
    _failed = false;
    _notify();
    try {
      final previous = _active;
      if (previous != null && previous != this) await previous.pause();
      if (_disposed || generation != _playbackGeneration) return;
      _active = this;
      _bindStreams();
      if (_ready) {
        await _player.resume();
      } else {
        await _player.play(recording.path);
        if (!_disposed && generation == _playbackGeneration) {
          _ready = true;
        }
      }
      if (_disposed || generation != _playbackGeneration) {
        // 起播挂起期间已被 pause() / dispose() 取消时补一次停音，不把状态
        // 写回播放中；若期间已因底层错误失败，则不再二次触发 pause。
        if (!_failed) {
          await _player.pause().catchError((Object _) {});
        }
        return;
      }
      _playing = true;
    } catch (error) {
      debugPrint(
        'DiaryAudioPlayerController play failed (${recording.path}): $error',
      );
      _markFailed();
    } finally {
      _loading = false;
      _notify();
    }
  }

  Future<void> pause() async {
    if (_disposed || (!_playing && !_loading)) return;
    ++_playbackGeneration;
    _wantPlaying = false;
    try {
      await _player.pause();
      _playing = false;
    } catch (error) {
      debugPrint(
        'DiaryAudioPlayerController pause failed (${recording.path}): $error',
      );
      _markFailed();
    }
    _notify();
  }

  Future<void> seek(Duration position) async {
    if (_disposed || !_ready || _loading) return;
    final milliseconds = position.inMilliseconds.clamp(
      0,
      _duration.inMilliseconds,
    );
    try {
      await _player.seek(Duration(milliseconds: milliseconds));
      _position = Duration(milliseconds: milliseconds);
    } catch (error) {
      debugPrint(
        'DiaryAudioPlayerController seek failed (${recording.path}): $error',
      );
      _markFailed();
    }
    _notify();
  }

  void _bindStreams() {
    if (_subscriptions.isNotEmpty) return;
    _subscriptions.addAll([
      _player.states.listen((state) {
        if (state == PlayerState.playing) {
          if (_wantPlaying && !_failed && !_disposed) {
            _playing = true;
          }
        } else {
          _playing = false;
          if (state == PlayerState.completed || state == PlayerState.stopped) {
            _wantPlaying = false;
            _position = Duration.zero;
            _ready = false;
          }
        }
        _notify();
      }, onError: _handleError),
      _player.positions.listen((position) {
        _position = position;
        _notify();
      }, onError: _handleError),
      _player.durations.listen((duration) {
        if (duration > Duration.zero) _duration = duration;
        _notify();
      }, onError: _handleError),
    ]);
  }

  void _handleError(Object error) {
    debugPrint(
      'DiaryAudioPlayerController stream error (${recording.path}): $error',
    );
    _markFailed();
    _notify();
  }

  void _markFailed() {
    ++_playbackGeneration;
    _wantPlaying = false;
    _failed = true;
    _playing = false;
    _ready = false;
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    ++_playbackGeneration;
    _wantPlaying = false;
    if (_active == this) _active = null;
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    unawaited(_player.dispose().catchError((Object _) {}));
    super.dispose();
  }
}
