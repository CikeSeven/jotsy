import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../core/services/app_memory_manager.dart';
import '../../../core/services/audio_playback_service.dart';
import 'todo_focus_audio_synth.dart';

/// 专注页声音播放接口（测试可覆盖此 provider 拦截验证音效调用）。
abstract interface class TodoFocusSoundEngine {
  Future<void> setAmbienceVolume(double volume);
  Future<void> setChimeVolume(double volume);
  Future<void> setTickVolume(double volume);
  Future<void> setAmbience(String id);
  Future<void> stopAmbience();
  Future<void> playChime({required bool isBreak});
  Future<void> playTick({required bool high});
  Future<void> playClick({required bool major});
  Future<void> dispose();
}

/// 专注页音频引擎：把纯 Dart 合成的 WAV 缓存到系统临时目录，经 `audioplayers`
/// 的 `DeviceFileSource` 在 Android / iOS / Linux / Windows / macOS 统一播放。
///
/// 播放器延迟创建（直到真正需要发声），且所有平台/插件异常一律静默捕获，
/// 保证在无音频硬件或测试环境中不影响专注计时与界面交互。
class LocalTodoFocusSoundEngine implements TodoFocusSoundEngine {
  // 合成算法调整时递增版本号，确保覆盖安装后不会复用旧缓存 WAV。
  static const String _cachePrefix = 'jotsy_focus_snd_v2_';

  /// 环境音播放器上下文：保留媒体焦点以便来电时自动暂停，同时允许 iOS 与其他音频混音。
  @visibleForTesting
  static final AudioContext ambienceAudioContext = AudioContext(
    android: const AudioContextAndroid(
      contentType: AndroidContentType.music,
      usageType: AndroidUsageType.media,
      audioFocus: AndroidAudioFocus.gain,
    ),
    iOS: AudioContextIOS(
      category: AVAudioSessionCategory.playback,
      options: const <AVAudioSessionOptions>{
        AVAudioSessionOptions.mixWithOthers,
      },
    ),
  );

  /// 短音效（秒针滴答、拨盘轻嗒、结束提示音）播放器上下文：
  /// Android 必须使用 `AndroidAudioFocus.none`，否则每次播放短音效都会申请
  /// `AUDIOFOCUS_GAIN`，触发环境音播放器的 `AUDIOFOCUS_LOSS` 而把环境音停掉；
  /// 同时使用 `AndroidUsageType.media` 与环境音共享媒体音量通道。
  @visibleForTesting
  static final AudioContext sfxAudioContext = AudioContext(
    android: const AudioContextAndroid(
      contentType: AndroidContentType.sonification,
      usageType: AndroidUsageType.media,
      audioFocus: AndroidAudioFocus.none,
    ),
    iOS: AudioContextIOS(
      category: AVAudioSessionCategory.playback,
      options: const <AVAudioSessionOptions>{
        AVAudioSessionOptions.mixWithOthers,
      },
    ),
  );

  static int _playerSeq = 0;

  AudioPlayer? _ambiencePlayer;
  // 滴答/轻嗒（~30ms）与提示音（~2.3s）分通道播放，避免试听提示音时被下一秒滴答截断。
  AudioPlayer? _tickPlayer;
  AudioPlayer? _chimePlayer;
  StreamSubscription<void>? _chimeCompleteSub;
  bool _chimeActive = false;
  bool _releaseChimeOnComplete = false;
  final Map<String, String> _fileCache = <String, String>{};
  String _currentAmbience = 'none';
  double _ambienceVolume = 0.6;
  double _chimeVolume = 0.7;
  double _tickVolume = 0.5;
  bool _disposed = false;

  Future<String?> _ensureFile(
    String key,
    Future<Uint8List> Function() build,
  ) async {
    final cached = _fileCache[key];
    if (cached != null && await File(cached).exists()) return cached;
    try {
      final dir = await getTemporaryDirectory();
      final path = p.join(dir.path, '$_cachePrefix$key.wav');
      final file = File(path);
      if (!await file.exists()) {
        final bytes = await build();
        await file.writeAsBytes(bytes, flush: true);
      }
      _fileCache[key] = path;
      return path;
    } on MissingPluginException {
      return null;
    } catch (_) {
      return null;
    }
  }

  AudioPlayer? _ensureAmbiencePlayer() {
    if (_disposed) return null;
    // 每次新建分配唯一 playerId：Android audioplayers 插件按 playerId 路由，
    // 快速关闭再开启环境音时，避免尚未完成异步 dispose 的旧实例停掉或销毁新实例。
    return _ambiencePlayer ??= AudioPlayer(
      playerId: 'jotsy_focus_ambience_${++_playerSeq}',
    );
  }

  AudioPlayer? _ensureTickPlayer() {
    if (_disposed) return null;
    return _tickPlayer ??= AudioPlayer(
      playerId: 'jotsy_focus_tick_${++_playerSeq}',
    );
  }

  AudioPlayer? _ensureChimePlayer() {
    if (_disposed) return null;
    final existing = _chimePlayer;
    if (existing != null) return existing;
    final created = AudioPlayer(playerId: 'jotsy_focus_chime_${++_playerSeq}');
    _chimePlayer = created;
    _chimeCompleteSub?.cancel();
    _chimeCompleteSub = created.onPlayerComplete.listen((_) {
      if (!identical(_chimePlayer, created)) return;
      _chimeActive = false;
      if (_releaseChimeOnComplete) {
        _releaseChimeOnComplete = false;
        unawaited(_disposeChimePlayer(created));
      }
    });
    return created;
  }

  Future<void> _disposeChimePlayer(AudioPlayer player) async {
    if (identical(_chimePlayer, player)) {
      _chimePlayer = null;
      _chimeActive = false;
      _releaseChimeOnComplete = false;
      final sub = _chimeCompleteSub;
      _chimeCompleteSub = null;
      await sub?.cancel();
    }
    try {
      await player.dispose();
    } catch (_) {}
  }

  @override
  Future<void> setAmbienceVolume(double volume) async {
    final clamped = volume.clamp(0.0, 1.0);
    _ambienceVolume = clamped;
    try {
      await _ambiencePlayer?.setVolume(clamped);
    } catch (_) {
      // 忽略无音频后端错误。
    }
  }

  @override
  Future<void> setChimeVolume(double volume) async {
    final clamped = volume.clamp(0.0, 1.0);
    _chimeVolume = clamped;
    try {
      await _chimePlayer?.setVolume(clamped);
    } catch (_) {
      // 忽略无音频后端错误。
    }
  }

  @override
  Future<void> setTickVolume(double volume) async {
    final clamped = volume.clamp(0.0, 1.0);
    _tickVolume = clamped;
    try {
      await _tickPlayer?.setVolume(clamped);
    } catch (_) {
      // 忽略无音频后端错误。
    }
  }

  @override
  Future<void> setAmbience(String id) async {
    if (id == _currentAmbience) return;
    if (id == 'none') {
      await stopAmbience();
      return;
    }
    _currentAmbience = id;
    // 雨声等长循环环境音合成峰值 ~9 MiB，移到后台 Isolate 避免膨胀主 Isolate 堆与卡顿。
    final path = await _ensureFile(
      'amb_$id',
      () => _buildAmbienceWavInIsolate(id),
    );
    if (path == null || _disposed || _currentAmbience != id) return;
    final player = _ensureAmbiencePlayer();
    if (player == null) return;
    try {
      await player.setReleaseMode(ReleaseMode.loop);
      await player.play(
        localAudioDeviceFileSource(path),
        volume: _ambienceVolume,
        ctx: ambienceAudioContext,
      );
    } catch (error) {
      debugPrint('todo focus sound ambience failed: $error');
    }
  }

  @override
  Future<void> stopAmbience() async {
    _currentAmbience = 'none';
    final player = _ambiencePlayer;
    _ambiencePlayer = null;
    if (player == null) return;
    try {
      await player.stop();
    } catch (_) {
      // 忽略。
    }
    try {
      await player.dispose();
    } catch (_) {
      // 忽略。
    }
  }

  /// 内存压力或退到后台时释放空闲的短音效原生播放器（正在循环播放的环境音保留）。
  Future<void> releaseIdlePlayers() async {
    if (_disposed) return;
    if (_currentAmbience == 'none') {
      final amb = _ambiencePlayer;
      _ambiencePlayer = null;
      if (amb != null) {
        try {
          await amb.dispose();
        } catch (_) {}
      }
    }
    final tick = _tickPlayer;
    _tickPlayer = null;
    if (tick != null) {
      try {
        await tick.dispose();
      } catch (_) {}
    }
    final chime = _chimePlayer;
    if (chime != null) {
      // 若提示音正在启动或播放中，不中途截断，延后到 onPlayerComplete 自动释放。
      if (_chimeActive || chime.state == PlayerState.playing) {
        _releaseChimeOnComplete = true;
      } else {
        await _disposeChimePlayer(chime);
      }
    }
  }

  @override
  Future<void> playChime({required bool isBreak}) async {
    if (_disposed || _chimeVolume <= 0.001) return;
    _chimeActive = true;
    _releaseChimeOnComplete = false;
    final key = isBreak ? 'chime_break' : 'chime_focus';
    final path = await _ensureFile(key, () => _buildChimeWavInIsolate(isBreak));
    if (path == null || _disposed) {
      _chimeActive = false;
      return;
    }
    final player = _ensureChimePlayer();
    if (player == null) {
      _chimeActive = false;
      return;
    }
    try {
      await player.setReleaseMode(ReleaseMode.stop);
      await player.play(
        localAudioDeviceFileSource(path),
        volume: _chimeVolume,
        ctx: sfxAudioContext,
      );
    } catch (_) {
      _chimeActive = false;
      if (_releaseChimeOnComplete && identical(_chimePlayer, player)) {
        await _disposeChimePlayer(player);
      }
    }
  }

  @override
  Future<void> playTick({required bool high}) async {
    final key = high ? 'tick_hi' : 'tick_lo';
    final path = await _ensureFile(
      key,
      () async => TodoFocusAudioSynth.buildClickWav(
        freq: high ? 2300 : 1900,
        gain: 0.08,
        durationSeconds: 0.03,
      ),
    );
    await _playSfx(_ensureTickPlayer(), path, _tickVolume);
  }

  @override
  Future<void> playClick({required bool major}) async {
    final key = major ? 'click_major' : 'click_minor';
    final path = await _ensureFile(
      key,
      () async => TodoFocusAudioSynth.buildClickWav(
        freq: major ? 1700 : 2500,
        gain: 0.09,
        durationSeconds: 0.03,
      ),
    );
    await _playSfx(_ensureTickPlayer(), path, _tickVolume);
  }

  Future<void> _playSfx(
    AudioPlayer? player,
    String? path,
    double volume,
  ) async {
    if (player == null || path == null || _disposed || volume <= 0.001) {
      return;
    }
    try {
      await player.setReleaseMode(ReleaseMode.stop);
      await player.play(
        localAudioDeviceFileSource(path),
        volume: volume,
        ctx: sfxAudioContext,
      );
    } catch (_) {
      // 忽略。
    }
  }

  @override
  Future<void> dispose() async {
    _disposed = true;
    _currentAmbience = 'none';
    _chimeActive = false;
    _releaseChimeOnComplete = false;
    await _chimeCompleteSub?.cancel();
    _chimeCompleteSub = null;
    try {
      await _ambiencePlayer?.dispose();
    } catch (_) {}
    try {
      await _tickPlayer?.dispose();
    } catch (_) {}
    try {
      await _chimePlayer?.dispose();
    } catch (_) {}
    _ambiencePlayer = null;
    _tickPlayer = null;
    _chimePlayer = null;
  }
}

Future<Uint8List> _buildAmbienceWavInIsolate(String id) =>
    Isolate.run(() => TodoFocusAudioSynth.buildAmbienceWav(id));

Future<Uint8List> _buildChimeWavInIsolate(bool isBreak) =>
    Isolate.run(() => TodoFocusAudioSynth.buildChimeWav(isBreak: isBreak));

/// 专注页声音引擎 provider；测试可覆盖为无副作用的替身。
final todoFocusSoundEngineProvider = Provider<TodoFocusSoundEngine>((Ref ref) {
  final engine = LocalTodoFocusSoundEngine();
  final unregister = AppMemoryManager.instance.registerTrimmer(
    (_) => engine.releaseIdlePlayers(),
  );
  ref.onDispose(() {
    unregister();
    unawaited(engine.dispose());
  });
  return engine;
});
