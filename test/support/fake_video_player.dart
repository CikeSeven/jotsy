import 'dart:async';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

/// 模拟原生播放器事件，验证生命周期及控件交互，不启动设备解码器。
class FakeVideoPlayer extends VideoPlayerController {
  FakeVideoPlayer({this.disposeGate, this.onDisposeStarted})
    : super.networkUrl(Uri.parse('https://example.invalid/video.mp4'));

  Completer<void>? initializationGate;
  Completer<void>? disposeGate;
  VoidCallback? onDisposeStarted;
  bool failInitialization = false;
  bool failPlayback = false;
  int playCount = 0;
  int pauseCount = 0;
  bool wasDisposed = false;

  @override
  Future<void> initialize() async {
    await initializationGate?.future;
    if (failInitialization) throw StateError('unsupported video');
    if (wasDisposed) return;
    value = const VideoPlayerValue(
      duration: Duration(seconds: 12),
      size: Size(320, 180),
      isInitialized: true,
    );
  }

  @override
  Future<void> play() async {
    if (failPlayback) throw StateError('decoder failed');
    playCount++;
    value = value.copyWith(isPlaying: true);
  }

  @override
  Future<void> pause() async {
    pauseCount++;
    value = value.copyWith(isPlaying: false);
  }

  @override
  Future<void> seekTo(Duration position) async {
    value = value.copyWith(position: position);
  }

  @override
  Future<void> setLooping(bool looping) async {
    value = value.copyWith(isLooping: looping);
  }

  @override
  Future<void> setVolume(double volume) async {
    value = value.copyWith(volume: volume);
  }

  /// 测试辅助：模拟播放到达末尾并自然停止。
  void simulateComplete() {
    value = value.copyWith(
      position: value.duration,
      isPlaying: false,
      isCompleted: true,
    );
  }

  @override
  Future<void> dispose() async {
    onDisposeStarted?.call();
    await disposeGate?.future;
    wasDisposed = true;
    await super.dispose();
  }
}
