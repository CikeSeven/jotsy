import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../../app/theme/expressive_motion.dart';
import '../../../../core/database/audio_embed_codec.dart';
import '../../../../core/database/file_embed_codec.dart';
import '../../../../core/services/app_platform.dart';
import '../../../../core/services/file_open_service.dart';
import '../../../../core/services/video_poster_cache.dart';
import '../../../widgets/expressive_image_frame.dart';
import '../../../widgets/long_image/long_image_cover_alignment.dart';
import '../../../widgets/long_image/long_image_policy.dart';
import '../../controllers/diary_audio_player_controller.dart';
import '../../controllers/diary_file_open_controller.dart';
import '../../controllers/diary_link_open_flow.dart';
import '../../pages/diary_video_fullscreen_page.dart';
import '../../viewmodels/diary_timeline_post_content.dart';
import '../diary_link/diary_link_card.dart';
import '../diary_video_poster_card.dart';
import '../diary_waveform_visualizer.dart';

/// 时间线卡片内的 16:9 视频封面卡：绝不自动播放，支持点击全屏/外部播放。
class TimelineVideoCard extends StatefulWidget {
  const TimelineVideoCard({
    super.key,
    required this.videoPath,
    required this.mediaPlay,
    required this.onFallbackOpenDiary,
  });

  final String videoPath;
  final bool mediaPlay;
  final VoidCallback onFallbackOpenDiary;

  @override
  State<TimelineVideoCard> createState() => _TimelineVideoCardState();
}

class _TimelineVideoCardState extends State<TimelineVideoCard> {
  String? _posterPath;
  Duration? _duration;
  late final DiaryFileOpenController _opener = DiaryFileOpenController(
    service: const FileOpenService(),
  );

  @override
  void initState() {
    super.initState();
    _loadMetadata();
  }

  @override
  void didUpdateWidget(TimelineVideoCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.videoPath != widget.videoPath) {
      _posterPath = null;
      _duration = null;
      _loadMetadata();
    }
  }

  void _loadMetadata() {
    final posters = VideoPosterCache.shared;
    _posterPath = posters.peekPoster(widget.videoPath);
    final info = posters.peekInfo(widget.videoPath);
    if (info?.durationMs case final ms? when ms > 0) {
      _duration = Duration(milliseconds: ms);
    }
    if (!posters.isSupported) return;
    if (_posterPath == null) {
      unawaited(
        posters.posterOf(widget.videoPath).then((String? path) {
          if (mounted && path != null) {
            setState(() => _posterPath = path);
          }
        }),
      );
    }
    if (_duration == null) {
      unawaited(
        posters.infoOf(widget.videoPath).then((info) {
          final ms = info?.durationMs;
          if (mounted && ms != null && ms > 0) {
            setState(() => _duration = Duration(milliseconds: ms));
          }
        }),
      );
    }
  }

  Future<void> _handleTap() async {
    if (!widget.mediaPlay) {
      widget.onFallbackOpenDiary();
      return;
    }
    final attachment = DiaryFileAttachment(path: widget.videoPath);
    if (!AppPlatform.supportsInlineVideo) {
      await openDiaryVideoExternally(
        context,
        opener: _opener,
        video: attachment,
      );
      return;
    }
    await openDiaryVideoFullscreen(context, video: attachment);
  }

  @override
  void dispose() {
    _opener.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final poster = _posterPath;
    final durationLabel = _duration == null
        ? null
        : _formatDuration(_duration!);

    return GestureDetector(
      onTap: _handleTap,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: AspectRatio(
          aspectRatio: 16 / 9,
          child: Stack(
            fit: StackFit.expand,
            children: <Widget>[
              ColoredBox(color: colorScheme.surfaceContainerHighest),
              if (poster != null && poster.isNotEmpty)
                CoverCroppedImage(
                  image: boundedImageProvider(
                    FileImage(File(poster)),
                    width: 720,
                    height: 405,
                    cover: true,
                  ),
                  frameBuilder: expressiveImageFrameBuilder,
                ),
              if (widget.mediaPlay)
                Center(
                  child: Container(
                    width: 44,
                    height: 44,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: colorScheme.scrim.withValues(alpha: 0.48),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.only(left: 2),
                      child: FaIcon(
                        FontAwesomeIcons.play,
                        size: 16,
                        color: colorScheme.onInverseSurface,
                      ),
                    ),
                  ),
                ),
              if (durationLabel != null)
                PositionedDirectional(
                  end: 8,
                  bottom: 8,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 2.5,
                    ),
                    decoration: BoxDecoration(
                      color: colorScheme.scrim.withValues(alpha: 0.56),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        if (!widget.mediaPlay) ...<Widget>[
                          FaIcon(
                            FontAwesomeIcons.video,
                            size: 10,
                            color: colorScheme.onInverseSurface,
                          ),
                          const SizedBox(width: 4),
                        ],
                        Text(
                          durationLabel,
                          style: Theme.of(context).textTheme.labelSmall
                              ?.copyWith(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: colorScheme.onInverseSurface,
                                fontFeatures: const <FontFeature>[
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 时间线卡片内的录音条：单段为 48dp 波形胶囊（支持直接播放/拖动进度），
/// 多段默认折成叠放胶囊（`N 段 · 共 M:SS`），点击就地展开。
class TimelineAudioSection extends StatefulWidget {
  const TimelineAudioSection({
    super.key,
    required this.audios,
    required this.mediaPlay,
    required this.onFallbackOpenDiary,
  });

  final List<DiaryAudioAttachment> audios;
  final bool mediaPlay;
  final VoidCallback onFallbackOpenDiary;

  @override
  State<TimelineAudioSection> createState() => _TimelineAudioSectionState();
}

class _TimelineAudioSectionState extends State<TimelineAudioSection> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    if (widget.audios.isEmpty) return const SizedBox.shrink();
    if (widget.audios.length == 1) {
      return _TimelineSingleAudioPill(
        audio: widget.audios.first,
        mediaPlay: widget.mediaPlay,
        onFallbackOpenDiary: widget.onFallbackOpenDiary,
      );
    }

    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final totalDuration = widget.audios.fold<Duration>(
      Duration.zero,
      (Duration acc, DiaryAudioAttachment item) => acc + item.duration,
    );

    return AnimatedSize(
      duration: ExpressiveMotion.durationNonZero(
        context,
        ExpressiveMotion.medium,
      ),
      curve: ExpressiveMotion.timelineExpandCurve,
      alignment: Alignment.topLeft,
      child: _expanded
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                for (var i = 0; i < widget.audios.length; i += 1) ...<Widget>[
                  if (i > 0) const SizedBox(height: 6),
                  _TimelineSingleAudioPill(
                    audio: widget.audios[i],
                    mediaPlay: widget.mediaPlay,
                    onFallbackOpenDiary: widget.onFallbackOpenDiary,
                  ),
                ],
                const SizedBox(height: 4),
                TextButton(
                  onPressed: () => setState(() => _expanded = false),
                  style: TextButton.styleFrom(
                    textStyle: theme.textTheme.labelMedium,
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                  ),
                  child: Text(context.l10n.timelineCollapseInline),
                ),
              ],
            )
          : ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 260),
              child: Stack(
                clipBehavior: Clip.none,
                children: <Widget>[
                  Positioned(
                    left: 10,
                    right: 10,
                    bottom: -4,
                    height: 12,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: colorScheme.secondaryContainer.withValues(
                          alpha: 0.55,
                        ),
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                  Material(
                    color: colorScheme.secondaryContainer,
                    borderRadius: BorderRadius.circular(24),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => setState(() => _expanded = true),
                      child: SizedBox(
                        height: 48,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          child: Row(
                            children: <Widget>[
                              Container(
                                width: 32,
                                height: 32,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: colorScheme.primary,
                                ),
                                child: FaIcon(
                                  FontAwesomeIcons.microphoneLines,
                                  size: 13,
                                  color: colorScheme.onPrimary,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  context.l10n.timelineMultiAudioSummary(
                                    widget.audios.length,
                                    _formatDuration(totalDuration),
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.labelLarge?.copyWith(
                                    fontWeight: FontWeight.w600,
                                    color: colorScheme.onSecondaryContainer,
                                  ),
                                ),
                              ),
                              FaIcon(
                                FontAwesomeIcons.angleDown,
                                size: 12,
                                color: colorScheme.onSecondaryContainer,
                              ),
                              const SizedBox(width: 4),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}

class _TimelineSingleAudioPill extends StatefulWidget {
  const _TimelineSingleAudioPill({
    required this.audio,
    required this.mediaPlay,
    required this.onFallbackOpenDiary,
  });

  final DiaryAudioAttachment audio;
  final bool mediaPlay;
  final VoidCallback onFallbackOpenDiary;

  @override
  State<_TimelineSingleAudioPill> createState() =>
      _TimelineSingleAudioPillState();
}

class _TimelineSingleAudioPillState extends State<_TimelineSingleAudioPill> {
  DiaryAudioPlayerController? _controller;

  DiaryAudioPlayerController _ensureController() {
    return _controller ??= DiaryAudioPlayerController(recording: widget.audio);
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final ctrl = _controller;

    Widget buildBody(bool playing, Duration position, Duration total) {
      final progress = total.inMilliseconds > 0
          ? (position.inMilliseconds / total.inMilliseconds).clamp(0.0, 1.0)
          : 0.0;
      final bars = widget.audio.waveform.isNotEmpty
          ? widget.audio.waveform
          : const <double>[
              0.3,
              0.55,
              0.85,
              0.45,
              0.72,
              0.95,
              0.6,
              0.4,
              0.78,
              0.5,
              0.68,
              0.35,
              0.6,
              0.8,
              0.42,
              0.52,
            ];
      final shownTime = playing && position > Duration.zero ? position : total;

      return ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 250),
        child: Material(
          color: colorScheme.secondaryContainer,
          borderRadius: BorderRadius.circular(24),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: widget.mediaPlay
                ? () {
                    final c = _ensureController();
                    setState(() {});
                    unawaited(c.toggle());
                  }
                : widget.onFallbackOpenDiary,
            child: SizedBox(
              height: 48,
              child: Padding(
                padding: const EdgeInsets.only(left: 6, right: 12),
                child: Row(
                  children: <Widget>[
                    Container(
                      width: 36,
                      height: 36,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: colorScheme.primary,
                      ),
                      child: FaIcon(
                        !widget.mediaPlay
                            ? FontAwesomeIcons.microphone
                            : (playing
                                  ? FontAwesomeIcons.pause
                                  : FontAwesomeIcons.play),
                        size: 13,
                        color: colorScheme.onPrimary,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: DiaryWaveformBarVisualizer(
                        waveform: bars,
                        progress: progress,
                        height: 26,
                        activeColor: colorScheme.primary,
                        inactiveColor: colorScheme.onSecondaryContainer
                            .withValues(alpha: 0.28),
                        onSeek: widget.mediaPlay
                            ? (double ratio) {
                                final c = _ensureController();
                                setState(() {});
                                unawaited(
                                  c.seek(
                                    Duration(
                                      milliseconds:
                                          (c.duration.inMilliseconds * ratio)
                                              .round(),
                                    ),
                                  ),
                                );
                              }
                            : null,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      _formatDuration(shownTime),
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: colorScheme.onSecondaryContainer,
                        fontFeatures: const <FontFeature>[
                          FontFeature.tabularFigures(),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    if (ctrl == null) {
      return buildBody(false, Duration.zero, widget.audio.duration);
    }
    return ListenableBuilder(
      listenable: ctrl,
      builder: (BuildContext _, Widget? _) =>
          buildBody(ctrl.isPlaying, ctrl.position, ctrl.duration),
    );
  }
}

/// 时间线卡片内的思维导图 132dp 缩略图（中心节点 + 曲线连接至多 4 个一级分支）。
class TimelineMindMapCard extends StatelessWidget {
  const TimelineMindMapCard({
    super.key,
    required this.summary,
    required this.onTap,
  });

  final TimelineMindMapSummary summary;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final l10n = context.l10n;
    final branches = summary.branches.take(4).toList(growable: false);

    return Material(
      color: colorScheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: 132,
          child: Stack(
            children: <Widget>[
              Positioned.fill(
                child: CustomPaint(
                  painter: _MindMapLinesPainter(
                    branchCount: math.max(1, branches.length),
                    lineColor: colorScheme.outlineVariant,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
                child: Row(
                  children: <Widget>[
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 116),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: colorScheme.primary,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          summary.rootText.isNotEmpty
                              ? summary.rootText
                              : l10n.mindMapRootPlaceholder,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: colorScheme.onPrimary,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 28),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          for (final branch in branches)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 3.5,
                              ),
                              decoration: BoxDecoration(
                                color: colorScheme.surfaceContainerHighest,
                                borderRadius: BorderRadius.circular(9),
                              ),
                              child: Text(
                                branch,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.labelSmall?.copyWith(
                                  fontSize: 11.5,
                                  color: colorScheme.onSurface,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              PositionedDirectional(
                end: 8,
                bottom: 8,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: colorScheme.secondaryContainer,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    l10n.timelineMindMapNodeCount(summary.totalNodes),
                    style: theme.textTheme.labelSmall?.copyWith(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                      color: colorScheme.onSecondaryContainer,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MindMapLinesPainter extends CustomPainter {
  const _MindMapLinesPainter({
    required this.branchCount,
    required this.lineColor,
  });

  final int branchCount;
  final Color lineColor;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = lineColor
      ..strokeWidth = 1.4
      ..style = PaintingStyle.stroke;
    final start = Offset(math.min(126, size.width * 0.36), size.height / 2);
    final endX = start.dx + 28;
    for (var i = 0; i < branchCount; i += 1) {
      final frac = (i + 1) / (branchCount + 1);
      final endY = 12 + (size.height - 24) * frac;
      final path = Path()
        ..moveTo(start.dx, start.dy)
        ..cubicTo(start.dx + 14, start.dy, endX - 14, endY, endX, endY);
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(_MindMapLinesPainter oldDelegate) =>
      oldDelegate.branchCount != branchCount ||
      oldDelegate.lineColor != lineColor;
}

/// 时间线卡片内的日记链接卡片封装（直接复用 `DiaryLinkCard` 与 `openDiaryLinkTarget`）。
class TimelineLinkCardEmbed extends ConsumerWidget {
  const TimelineLinkCardEmbed({super.key, required this.item});

  final TimelineLinkCardItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return DiaryLinkCard(
      target: item.target,
      snapshot: item.titleSnapshot,
      onTap: () => openDiaryLinkTarget(context, ref, item.target),
    );
  }
}

/// 时间线卡片内联待办勾选区（最多显示 3 条 + “还有 N 项”，支持就地勾选）。
class TimelineChecklistSection extends StatelessWidget {
  const TimelineChecklistSection({
    super.key,
    required this.items,
    this.onToggle,
  });

  final List<TimelineChecklistItem> items;
  final void Function(List<int> path, bool checked)? onToggle;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final shown = items.take(3).toList(growable: false);
    final rest = items.length - shown.length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        for (final item in shown)
          InkWell(
            onTap: onToggle == null
                ? null
                : () => onToggle!(item.path, !item.checked),
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 3.5),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: <Widget>[
                  AnimatedContainer(
                    duration: ExpressiveMotion.duration(
                      context,
                      ExpressiveMotion.fast,
                    ),
                    width: 17,
                    height: 17,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: item.checked
                          ? colorScheme.primary
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(5),
                      border: Border.all(
                        color: item.checked
                            ? colorScheme.primary
                            : colorScheme.outline,
                        width: 1.5,
                      ),
                    ),
                    child: item.checked
                        ? FaIcon(
                            FontAwesomeIcons.check,
                            size: 10,
                            color: colorScheme.onPrimary,
                          )
                        : null,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      item.text,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontSize: 13.5,
                        color: item.checked
                            ? colorScheme.onSurfaceVariant
                            : colorScheme.onSurface,
                        decoration: item.checked
                            ? TextDecoration.lineThrough
                            : null,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        if (rest > 0)
          Padding(
            padding: const EdgeInsets.only(top: 2, left: 25),
            child: Text(
              context.l10n.timelineChecklistRemaining(rest),
              style: theme.textTheme.labelSmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ),
      ],
    );
  }
}

String _formatDuration(Duration duration) {
  final secs = math.max(0, duration.inSeconds);
  final m = secs ~/ 60;
  final s = secs % 60;
  return '$m:${s.toString().padLeft(2, '0')}';
}
