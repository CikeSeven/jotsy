import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../app/theme/expressive_motion.dart';
import '../../../l10n/app_localizations.dart';

/// 经典的实况同心虚线圆图标（外虚线环 + 内实心环 + 中心点）。
///
/// [playing] 为 true 且未开启系统“减少动态效果”时，外圈虚线缓慢旋转，提示
/// 正在播放实况内容；静止时零动画开销。
class LivePhotoIcon extends StatefulWidget {
  const LivePhotoIcon({
    super.key,
    required this.color,
    this.size = 14,
    this.playing = false,
  });

  final Color color;
  final double size;
  final bool playing;

  @override
  State<LivePhotoIcon> createState() => _LivePhotoIconState();
}

class _LivePhotoIconState extends State<LivePhotoIcon>
    with SingleTickerProviderStateMixin {
  AnimationController? _spin;

  void _syncAnimation() {
    final shouldSpin =
        widget.playing && !ExpressiveMotion.reduceMotion(context);
    if (shouldSpin) {
      final controller = _spin ??= AnimationController(
        vsync: this,
        duration: ExpressiveMotion.flowLoop,
      );
      if (!controller.isAnimating) {
        controller.repeat();
      }
    } else {
      _spin?.stop();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncAnimation();
  }

  @override
  void didUpdateWidget(LivePhotoIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.playing != widget.playing) {
      _syncAnimation();
    }
  }

  @override
  void dispose() {
    _spin?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final spin = _spin;
    if (spin == null) {
      return CustomPaint(
        size: Size.square(widget.size),
        painter: _LivePhotoIconPainter(color: widget.color, angle: 0),
      );
    }
    return AnimatedBuilder(
      animation: spin,
      builder: (BuildContext context, Widget? _) => CustomPaint(
        size: Size.square(widget.size),
        painter: _LivePhotoIconPainter(
          color: widget.color,
          angle: spin.value * math.pi * 2,
        ),
      ),
    );
  }
}

class _LivePhotoIconPainter extends CustomPainter {
  const _LivePhotoIconPainter({required this.color, required this.angle});

  final Color color;
  final double angle;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2;
    final stroke = math.max(1.0, size.shortestSide * 0.085);

    // 外圈：12 段均匀虚线环，播放时绕中心旋转。
    final dashPaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    final outerRadius = radius - stroke / 2;
    final outerRect = Rect.fromCircle(center: center, radius: outerRadius);
    const segments = 12;
    const step = (math.pi * 2) / segments;
    const sweep = step * 0.42;
    for (var i = 0; i < segments; i++) {
      canvas.drawArc(outerRect, angle + i * step, sweep, false, dashPaint);
    }

    // 中圈：实心圆环。
    final innerPaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;
    canvas.drawCircle(center, radius * 0.56, innerPaint);

    // 中心点。
    final dotPaint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;
    canvas.drawCircle(center, radius * 0.2, dotPaint);
  }

  @override
  bool shouldRepaint(_LivePhotoIconPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.angle != angle;
}

/// 实况照片角标胶囊：表面色半透明底（与长图 / 照片时间胶囊同一视觉语法），
/// 播放态切换为主色容器底。
///
/// - [compact] 为 false（默认）：`[实况图标] 实况`，用于看图页与正文大图；
/// - [compact] 为 true：仅小圆底实况图标，用于正文小图、相册格子等紧凑区域；
/// - [onTap] 非 null 时可点按触发实况播放（兼顾桌面鼠标与无障碍操作）。
class LivePhotoBadge extends StatelessWidget {
  const LivePhotoBadge({
    super.key,
    this.playing = false,
    this.compact = false,
    this.onTap,
  });

  final bool playing;
  final bool compact;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final l10n = context.l10n;
    final background = playing
        ? scheme.primaryContainer.withValues(alpha: 0.94)
        : scheme.surface.withValues(alpha: 0.82);
    final foreground = playing ? scheme.onPrimaryContainer : scheme.onSurface;
    final radius = BorderRadius.circular(compact ? 11 : 8);
    final duration = ExpressiveMotion.duration(context, ExpressiveMotion.fast);

    final inner = AnimatedContainer(
      duration: duration,
      curve: ExpressiveMotion.effects,
      decoration: BoxDecoration(color: background, borderRadius: radius),
      padding: compact
          ? const EdgeInsets.all(4)
          : const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      child: compact
          ? LivePhotoIcon(color: foreground, size: 13, playing: playing)
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                LivePhotoIcon(color: foreground, size: 13, playing: playing),
                const SizedBox(width: 4),
                Text(
                  l10n.livePhotoBadge,
                  maxLines: 1,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: foreground,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
    );

    if (onTap == null) {
      return Semantics(
        label: playing ? l10n.livePhotoPlaying : l10n.livePhotoBadge,
        child: inner,
      );
    }
    return Tooltip(
      message: l10n.livePhotoLongPressHint,
      child: Semantics(
        button: true,
        label: playing ? l10n.livePhotoPlaying : l10n.livePhotoLongPressHint,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(borderRadius: radius, onTap: onTap, child: inner),
        ),
      ),
    );
  }
}

/// 看图页实况胶囊旁的声音开关按钮。
class LivePhotoMuteButton extends StatelessWidget {
  const LivePhotoMuteButton({
    super.key,
    required this.muted,
    required this.onTap,
  });

  final bool muted;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final l10n = context.l10n;
    final tooltip = muted ? l10n.livePhotoUnmute : l10n.livePhotoMute;
    final radius = BorderRadius.circular(8);
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        label: tooltip,
        child: Material(
          color: scheme.surface.withValues(alpha: 0.82),
          borderRadius: radius,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
              child: FaIcon(
                muted
                    ? FontAwesomeIcons.volumeXmark
                    : FontAwesomeIcons.volumeHigh,
                size: 11,
                color: scheme.onSurface,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
