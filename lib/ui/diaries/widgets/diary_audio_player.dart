import 'dart:async';

import 'package:flutter/material.dart';
import 'package:node_diary/app/theme/app_effects.dart';
import 'package:node_diary/app/theme/app_radii.dart';
import 'package:node_diary/app/theme/expressive_motion.dart';
import 'package:node_diary/app/theme/expressive_surfaces.dart';
import 'package:node_diary/core/database/audio_embed_codec.dart';
import 'package:node_diary/core/services/audio_playback_service.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/diaries/controllers/diary_audio_playback_session.dart';
import 'package:node_diary/ui/diaries/controllers/diary_audio_player_controller.dart';
import 'package:node_diary/ui/diaries/models/diary_audio_waveform.dart';
import 'package:node_diary/ui/diaries/widgets/diary_audio_player_controls.dart';
import 'package:node_diary/ui/diaries/widgets/diary_recording_rename_dialog.dart';
import 'package:node_diary/ui/diaries/widgets/diary_waveform_visualizer.dart';
import 'package:node_diary/ui/widgets/expressive_state_blend.dart';

/// Redesigned Material 3 Expressive audio player for diary notes.
///
/// Features interactive audio waveform seeking, audio renaming,
/// refined surface aesthetics, and lifecycle-safe playback teardown.
class DiaryAudioPlayer extends StatefulWidget {
  const DiaryAudioPlayer({
    super.key,
    required this.recording,
    this.onRename,
    this.player,
    this.session,
    this.sessionKey,
  });

  final DiaryAudioAttachment recording;
  final ValueChanged<String>? onRename;
  final AudioPlaybackService? player;

  /// 页面级录音播放会话：传入时正在播放的控制器由会话托管，滚出虚拟列表缓存区
  /// 后不销毁；未传入时（如独立测试渲染）由组件自身管理生命周期。
  final DiaryAudioPlaybackSession? session;

  /// 在 [session] 内的唯一键（通常为 `nodeId:path`）；省略时回落到文件路径。
  final String? sessionKey;

  @override
  State<DiaryAudioPlayer> createState() => _DiaryAudioPlayerState();
}

class _DiaryAudioPlayerState extends State<DiaryAudioPlayer>
    with WidgetsBindingObserver {
  late DiaryAudioPlayerController _controller;
  late List<double> _displayWaveform;
  bool _ownsController = true;
  String? _boundSessionKey;
  bool _observingLifecycle = false;
  bool _everPlayed = false;

  @override
  void initState() {
    super.initState();
    _bindController();
    _displayWaveform = _buildWaveform();
  }

  void _bindController() {
    final session = widget.session;
    if (session != null) {
      _ownsController = false;
      _boundSessionKey = widget.sessionKey ?? widget.recording.path;
      _controller = session.acquire(
        key: _boundSessionKey!,
        recording: widget.recording,
        player: widget.player,
      );
    } else {
      _ownsController = true;
      _boundSessionKey = null;
      _controller = DiaryAudioPlayerController(
        recording: widget.recording,
        player: widget.player,
      );
    }
    _controller.addListener(_syncPlaybackLifecycle);
    _everPlayed =
        _controller.isPlaying ||
        _controller.isLoading ||
        _controller.position > Duration.zero;
    _syncPlaybackLifecycle();
  }

  void _unbindController(DiaryAudioPlaybackSession? oldSession) {
    if (_observingLifecycle) {
      WidgetsBinding.instance.removeObserver(this);
      _observingLifecycle = false;
    }
    if (!_controller.isDisposed) {
      _controller.removeListener(_syncPlaybackLifecycle);
    }
    if (_ownsController) {
      if (!_controller.isDisposed) {
        _controller.dispose();
      }
    } else if (_boundSessionKey != null) {
      oldSession?.release(_boundSessionKey!, _controller);
    }
  }

  void _syncPlaybackLifecycle() {
    final playing = _controller.isPlaying;
    if (playing) _everPlayed = true;
    // 会话托管模式下由 DiaryAudioPlaybackSession 统一监听应用切后台，
    // 保证录音块滚出缓存区卸载后切后台仍能暂停。
    if (!_ownsController) return;
    if (playing == _observingLifecycle) return;
    _observingLifecycle = playing;
    if (playing) {
      WidgetsBinding.instance.addObserver(this);
    } else {
      WidgetsBinding.instance.removeObserver(this);
    }
  }

  List<double> _buildWaveform() => generateEffectiveWaveform(
    samples: widget.recording.waveform,
    seedKey: widget.recording.path,
    duration: widget.recording.duration,
  );

  @override
  void didUpdateWidget(DiaryAudioPlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.recording.path != oldWidget.recording.path ||
        widget.player != oldWidget.player ||
        !identical(widget.session, oldWidget.session) ||
        widget.sessionKey != oldWidget.sessionKey) {
      _unbindController(oldWidget.session);
      _bindController();
      _displayWaveform = _buildWaveform();
    } else if (widget.recording.waveform != oldWidget.recording.waveform ||
        widget.recording.duration != oldWidget.recording.duration) {
      _displayWaveform = _buildWaveform();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) unawaited(_controller.pause());
  }

  @override
  void dispose() {
    _unbindController(widget.session);
    super.dispose();
  }

  Future<void> _rename() async {
    final chosen = await showDiaryRecordingRenameDialog(
      context,
      initialName: widget.recording.name ?? context.l10n.recordingAttachment,
    );
    if (mounted && chosen != null) widget.onRename?.call(chosen);
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _controller,
    builder: (context, child) {
      final colors = Theme.of(context).colorScheme;
      final l10n = context.l10n;
      final totalMs = _controller.duration.inMilliseconds.toDouble();
      final currentMs = _controller.position.inMilliseconds.toDouble();
      final progress = totalMs > 0
          ? (currentMs / totalMs).clamp(0.0, 1.0)
          : 0.0;
      final failed = _controller.hasFailed;
      final playing = _controller.isPlaying;
      final cardColor = ExpressiveSurfaces.cardColor(colors);

      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppRadii.card),
            boxShadow: AppEffects.restingCardShadow(colors),
          ),
          // 未播放过的静止录音卡直接渲染静态 Material，不预先分配动画 Ticker；
          // 一旦播放过再经 ExpressiveStateBlend 平滑染色。
          child: _everPlayed || playing
              ? ExpressiveStateBlend(
                  active: playing,
                  duration: ExpressiveMotion.medium,
                  builder: (context, t, child) => Material(
                    color: Color.lerp(
                      cardColor,
                      Color.lerp(cardColor, colors.primaryContainer, 0.28),
                      t,
                    ),
                    shape: ExpressiveSurfaces.cardShape(colors),
                    clipBehavior: Clip.antiAlias,
                    child: child,
                  ),
                  child: _buildCardContent(
                    context: context,
                    colors: colors,
                    l10n: l10n,
                    failed: failed,
                    playing: playing,
                    progress: progress,
                    totalMs: totalMs,
                  ),
                )
              : Material(
                  color: cardColor,
                  shape: ExpressiveSurfaces.cardShape(colors),
                  clipBehavior: Clip.antiAlias,
                  child: _buildCardContent(
                    context: context,
                    colors: colors,
                    l10n: l10n,
                    failed: failed,
                    playing: playing,
                    progress: progress,
                    totalMs: totalMs,
                  ),
                ),
        ),
      );
    },
  );

  Widget _buildCardContent({
    required BuildContext context,
    required ColorScheme colors,
    required AppLocalizations l10n,
    required bool failed,
    required bool playing,
    required double progress,
    required double totalMs,
  }) => Padding(
    padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        DiaryAudioPlayerHeader(
          title: failed
              ? l10n.recordingPlaybackFailed
              : widget.recording.name ?? l10n.recordingAttachment,
          failed: failed,
          position: _controller.position,
          duration: _controller.duration,
          onRename: widget.onRename != null && !failed ? _rename : null,
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            DiaryAudioPlayButton(
              playing: playing,
              loading: _controller.isLoading,
              failed: failed,
              onPressed: () => unawaited(_controller.toggle()),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: failed
                  ? Text(
                      l10n.recordingPlaybackFailed,
                      style: Theme.of(
                        context,
                      ).textTheme.bodySmall?.copyWith(color: colors.error),
                    )
                  : DiaryWaveformBarVisualizer(
                      waveform: _displayWaveform,
                      progress: progress,
                      height: 36,
                      onSeek: totalMs <= 0
                          ? null
                          : (p) => unawaited(
                              _controller.seek(
                                Duration(milliseconds: (p * totalMs).toInt()),
                              ),
                            ),
                    ),
            ),
          ],
        ),
      ],
    ),
  );
}
