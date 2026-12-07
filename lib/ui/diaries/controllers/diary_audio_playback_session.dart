// 单篇日记页面会话内的录音播放器注册表：将正在播放的录音生命周期从单个
// Sliver 块组件提升到会话层，使录音块滚出虚拟列表缓存区或触发中心重锚后
// 仍继续播放，滚回时无缝恢复进度；静止 / 播完 / 暂停且已卸载的录音立即释放，
// 页面会话销毁时统一暂停并释放全部残留播放器。
//
// 输入：块唯一键（`node.id:path`）、录音元数据与可选测试播放器实例。
// 输出：对应的 [DiaryAudioPlayerController]。
// 副作用：仅在有录音播放或起播时注册单个 `WidgetsBindingObserver`（切后台自动
// 暂停），并在释放时销毁底层原生播放器。

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../../core/database/audio_embed_codec.dart';
import '../../../core/services/audio_playback_service.dart';
import 'diary_audio_player_controller.dart';

class DiaryAudioPlaybackSession with WidgetsBindingObserver {
  final Map<String, _SessionAudioEntry> _entries =
      <String, _SessionAudioEntry>{};
  bool _observingLifecycle = false;
  bool _disposed = false;

  /// 当前仍保留在会话中的控制器数量（含已挂载与离屏播放中的条目，供测试校验）。
  @visibleForTesting
  int get activeEntryCount => _entries.length;

  /// 取得或复用 [key] 对应的录音控制器，并登记一次 UI 附着。
  DiaryAudioPlayerController acquire({
    required String key,
    required DiaryAudioAttachment recording,
    AudioPlaybackService? player,
  }) {
    final existing = _entries[key];
    if (existing != null &&
        !existing.controller.isDisposed &&
        existing.controller.recording.path == recording.path &&
        identical(existing.player, player)) {
      existing.attachedCount += 1;
      return existing.controller;
    }
    if (existing != null) {
      _disposeEntry(existing);
    }
    final controller = DiaryAudioPlayerController(
      recording: recording,
      player: player,
    );
    if (_disposed) {
      return controller;
    }
    final entry = _SessionAudioEntry(
      key: key,
      controller: controller,
      player: player,
    )..attachedCount = 1;
    entry.listener = () => _handleEntryChanged(entry);
    controller.addListener(entry.listener);
    _entries[key] = entry;
    _syncLifecycleObserver();
    return controller;
  }

  /// 解除一次 UI 附着：若录音已停止且不再挂载则立即释放；正在播放或起播中则
  /// 留给会话继续播放，等待滚回复用或播完/切页/退出时回收。
  void release(String key, DiaryAudioPlayerController controller) {
    final entry = _entries[key];
    if (entry == null || !identical(entry.controller, controller)) {
      return;
    }
    entry.attachedCount = math.max(0, entry.attachedCount - 1);
    if (entry.attachedCount == 0 &&
        (_disposed || (!controller.isPlaying && !controller.isLoading))) {
      _disposeEntry(entry);
    }
  }

  /// 立刻暂停本会话里所有正在播放或起播中的录音（页面销毁前先停音，待子
  /// Widget 同步卸载结束后再统一 `dispose` 释放控制器，避免注销监听竞态）。
  void pauseAll() {
    for (final entry in _entries.values.toList(growable: false)) {
      if (entry.controller.isPlaying || entry.controller.isLoading) {
        unawaited(entry.controller.pause());
      }
    }
  }

  void _handleEntryChanged(_SessionAudioEntry entry) {
    if (_disposed || !identical(_entries[entry.key], entry)) {
      return;
    }
    _syncLifecycleObserver();
    if (entry.attachedCount == 0 &&
        !entry.controller.isPlaying &&
        !entry.controller.isLoading) {
      // 推迟到微任务释放，避免在 ChangeNotifier.notifyListeners 迭代期间 dispose。
      scheduleMicrotask(() {
        if (!identical(_entries[entry.key], entry)) return;
        if (entry.attachedCount == 0 &&
            !entry.controller.isPlaying &&
            !entry.controller.isLoading) {
          _disposeEntry(entry);
        }
      });
    }
  }

  void _disposeEntry(_SessionAudioEntry entry) {
    if (identical(_entries[entry.key], entry)) {
      _entries.remove(entry.key);
    }
    if (!entry.controller.isDisposed) {
      entry.controller.removeListener(entry.listener);
      entry.controller.dispose();
    }
    _syncLifecycleObserver();
  }

  void _syncLifecycleObserver() {
    final needsObserver =
        !_disposed &&
        _entries.values.any(
          (entry) => entry.controller.isPlaying || entry.controller.isLoading,
        );
    if (needsObserver == _observingLifecycle) return;
    _observingLifecycle = needsObserver;
    if (needsObserver) {
      WidgetsBinding.instance.addObserver(this);
    } else {
      WidgetsBinding.instance.removeObserver(this);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      pauseAll();
    }
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _syncLifecycleObserver();
    final entries = _entries.values.toList(growable: false);
    _entries.clear();
    for (final entry in entries) {
      if (!entry.controller.isDisposed) {
        entry.controller.removeListener(entry.listener);
        entry.controller.dispose();
      }
    }
  }
}

class _SessionAudioEntry {
  _SessionAudioEntry({
    required this.key,
    required this.controller,
    required this.player,
  });

  final String key;
  final DiaryAudioPlayerController controller;
  final AudioPlaybackService? player;
  int attachedCount = 0;
  late final VoidCallback listener;
}
