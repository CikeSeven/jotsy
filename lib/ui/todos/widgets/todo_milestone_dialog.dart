import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../app/theme/expressive_motion.dart';
import '../../widgets/app_modal/app_dialog.dart';
import '../viewmodels/todo_milestones.dart';
import 'todo_achievement_labels.dart';
import 'todo_focus_fx.dart';
import 'todo_focus_shapes.dart';
import 'todo_habit_motion.dart';
import 'todo_milestone_badge.dart';

/// 解锁里程碑的弹窗（只经 `TodoMilestoneCelebrationHost` 弹出，每个里程碑
/// 一次）。点“查看成就”时返回 true，由调用方打开成就页。
Future<bool> showTodoMilestoneDialog(
  BuildContext context, {
  required TodoMilestone milestone,
  required TodoMilestone? next,
}) async {
  final view = await showAppDialog<bool>(
    context: context,
    builder: (BuildContext context) =>
        TodoMilestoneDialog(milestone: milestone, next: next),
  );
  return view ?? false;
}

/// 弹窗本体：
/// - 徽章：外层容器色的有机形状按弹簧从无长出、顺势拧过来，稍后内层强调色
///   形状跟着长出，图标淡入；同时从徽章中心放一圈冲击环与彩屑（专注走完
///   同一套 [TodoFocusFxController]）、一次中等触感；
/// - 下面依次是“解锁里程碑”、名字、哪个打卡做到了什么；有下一个时写它的
///   进度（波浪进度条）；
/// - 左“好的”、右“查看成就”。
///
/// 减少动画时徽章直接画好、不放彩屑。
class TodoMilestoneDialog extends StatefulWidget {
  const TodoMilestoneDialog({
    super.key,
    required this.milestone,
    required this.next,
  });

  final TodoMilestone milestone;
  final TodoMilestone? next;

  @override
  State<TodoMilestoneDialog> createState() => _TodoMilestoneDialogState();
}

class _TodoMilestoneDialogState extends State<TodoMilestoneDialog>
    with TickerProviderStateMixin {
  static const double _badge = 176;

  late final AnimationController _intro = AnimationController(vsync: this);
  final TodoFocusFxController _fx = TodoFocusFxController();
  Ticker? _ticker;
  Duration _last = Duration.zero;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final duration = ExpressiveMotion.duration(context, ExpressiveMotion.long);
    if (duration == Duration.zero) {
      _intro.value = 1;
      return;
    }
    _intro
      ..duration = duration * 2.4
      ..forward();
    unawaited(HapticFeedback.mediumImpact());
    WidgetsBinding.instance.addPostFrameCallback((_) => _burst());
  }

  void _burst() {
    if (!mounted) return;
    final scheme = Theme.of(context).colorScheme;
    final colors = TodoMilestoneStyle.colorsOf(
      widget.milestone.id.metric,
      scheme,
    );
    _fx.celebrate(
      center: const Offset(_badge / 2, _badge / 2),
      ringRadius: _badge * 0.42,
      ringColor: colors.accent,
      confettiColors: <Color>[
        colors.accent,
        colors.container,
        scheme.primary,
        scheme.tertiary,
        scheme.secondary,
      ],
      count: 30,
    );
    _ticker = createTicker((Duration elapsed) {
      final dt = _last == Duration.zero
          ? 1 / 60
          : ((elapsed - _last).inMicroseconds / 1e6).clamp(0.0, 0.05);
      _last = elapsed;
      _fx.step(dt);
      if (!_fx.isActive) _ticker?.stop();
    });
    unawaited(_ticker!.start());
  }

  @override
  void dispose() {
    _ticker?.dispose();
    _fx.dispose();
    _intro.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final milestone = widget.milestone;
    final next = widget.next;
    final colors = TodoMilestoneStyle.colorsOf(milestone.id.metric, scheme);
    final name = TodoAchievementLabels.milestoneName(l10n, milestone.id);
    return AlertDialog(
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Semantics(
            label: '${l10n.todoMilestoneUnlocked}: $name',
            child: SizedBox.square(
              dimension: _badge,
              child: CustomPaint(
                painter: _BadgeIntroPainter(
                  intro: _intro,
                  metric: milestone.id.metric,
                  outer: colors.container,
                  inner: colors.accent,
                ),
                foregroundPainter: TodoFocusFxPainter(controller: _fx),
                child: Center(
                  child: FadeTransition(
                    opacity: CurvedAnimation(
                      parent: _intro,
                      curve: const Interval(0.3, 0.5),
                    ),
                    child: FaIcon(
                      TodoMilestoneStyle.iconOf(milestone.id.metric),
                      size: 44,
                      color: colors.onAccent,
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 14),
          Text(
            l10n.todoMilestoneUnlocked,
            style: theme.textTheme.labelLarge?.copyWith(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: colors.accent,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            name,
            textAlign: TextAlign.center,
            style: habitDigitsStyle(
              theme.textTheme.headlineLarge,
              fontSize: 34,
              fontWeight: FontWeight.w800,
              height: 1.15,
              color: scheme.onSurface,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            TodoAchievementLabels.milestoneDescription(l10n, milestone),
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontSize: 14,
              height: 1.45,
              color: scheme.onSurfaceVariant,
            ),
          ),
          if (next != null) ...<Widget>[
            const SizedBox(height: 18),
            _NextCard(next: next),
          ],
        ],
      ),
      actions: <Widget>[
        TextButton(
          style: TextButton.styleFrom(foregroundColor: scheme.onSurfaceVariant),
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(l10n.todoMilestoneDismiss),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(l10n.todoMilestoneView),
        ),
      ],
    );
  }
}

/// 徽章入场：外层按 spatial 从 0 长到满并拧过来，内层晚一拍长出。
class _BadgeIntroPainter extends CustomPainter {
  _BadgeIntroPainter({
    required this.intro,
    required this.metric,
    required this.outer,
    required this.inner,
  }) : super(repaint: intro);

  final Animation<double> intro;
  final TodoMilestoneMetric metric;
  final Color outer;
  final Color inner;

  @override
  void paint(Canvas canvas, Size size) {
    final t = intro.value;
    final m = ExpressiveMotion.spatial.transform((t / 0.45).clamp(0.0, 1.0));
    final mi = ExpressiveMotion.spatial.transform(
      ((t - 0.12) / 0.45).clamp(0.0, 1.0),
    );
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2;
    final radii = TodoFocusShapes.radiiOf(TodoMilestoneStyle.shapeOf(metric));
    final rotation = (1 - m) * -1.2;
    if (m > 0) {
      canvas.drawPath(
        TodoFocusShapes.buildPath(
          radii,
          cx: center.dx,
          cy: center.dy,
          radius: radius * 0.86 * math.max(0, m),
          rotation: rotation,
        ),
        Paint()..color = outer,
      );
    }
    if (mi > 0) {
      canvas.drawPath(
        TodoFocusShapes.buildPath(
          radii,
          cx: center.dx,
          cy: center.dy,
          radius: radius * 0.52 * math.max(0, mi),
          rotation: -rotation,
        ),
        Paint()..color = inner,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _BadgeIntroPainter old) =>
      old.metric != metric || old.outer != outer || old.inner != inner;
}

/// “下一个：连续 100 天 · 30 / 100”与波浪进度条。
class _NextCard extends StatelessWidget {
  const _NextCard({required this.next});

  final TodoMilestone next;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = TodoMilestoneStyle.colorsOf(next.id.metric, scheme);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  l10n.todoMilestoneNext(
                    TodoAchievementLabels.milestoneName(l10n, next.id),
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelLarge?.copyWith(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                l10n.todoMilestoneProgress(next.current, next.target),
                style: habitDigitsStyle(
                  theme.textTheme.labelLarge,
                  fontSize: 13,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 12,
            child: CustomPaint(
              painter: _WavyProgressPainter(
                fraction: next.fraction,
                active: colors.accent,
                track: colors.container,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 波浪进度（M3 Expressive）：走过的一段画成正弦波，没走的是直的轨道，
/// 中间留一小段空。
class _WavyProgressPainter extends CustomPainter {
  const _WavyProgressPainter({
    required this.fraction,
    required this.active,
    required this.track,
  });

  final double fraction;
  final Color active;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 4.0;
    const gap = 8.0;
    const wavelength = 20.0;
    const amplitude = 2.0;
    final mid = size.height / 2;
    final start = stroke / 2;
    final end = size.width - stroke / 2;
    final split = start + (end - start) * fraction.clamp(0.0, 1.0);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    if (split > start) {
      final wave = Path()..moveTo(start, mid);
      for (var x = start; x <= split; x += 1) {
        wave.lineTo(
          x,
          mid + amplitude * math.sin((x - start) / wavelength * math.pi * 2),
        );
      }
      canvas.drawPath(wave, paint..color = active);
    }
    final trackFrom = split <= start ? start : split + gap;
    if (trackFrom < end) {
      canvas.drawLine(
        Offset(trackFrom, mid),
        Offset(end, mid),
        paint..color = track,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _WavyProgressPainter old) =>
      old.fraction != fraction || old.active != active || old.track != track;
}
