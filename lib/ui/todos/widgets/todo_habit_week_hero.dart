import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../app/theme/expressive_motion.dart';
import '../../app_surface/widgets/app_card_surface.dart';
import '../../widgets/animated_rolling_text.dart';
import '../viewmodels/todo_habit_board.dart';
import '../viewmodels/todo_habit_week_summary.dart';
import 'todo_habit_motion.dart';

/// “打卡”视图顶部的本周概览卡（对齐设计稿《「打卡」视图》）：
///
/// - 顶行左侧：眉线“本周 · 11月30日–12月6日”、44px Roboto Flex 完成率大字 + `% 完成率`；
/// - 顶行右侧：“已打卡 23 / 28 次”与“比上周 +6%”（正增长主色高亮）；
/// - 底部 7 格：周一到周日每日 36dp 进度环（100% 达成时环心弹出八瓣饼干 + 白色对勾），
///   下方星期标签（今天写“今天”并用主色加粗）。
class TodoHabitWeekHero extends StatelessWidget {
  const TodoHabitWeekHero({
    super.key,
    required this.board,
    required this.today,
  });

  final TodoHabitBoard board;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final summary = TodoHabitWeekSummary.build(board.active, today);
    final narrowWeekday = DateFormat('EEEEE', l10n.localeName);
    final rangeText =
        '${l10n.formatMonthDay(summary.monday)}–${l10n.formatMonthDay(summary.sunday)}';
    final delta = summary.deltaPercent;

    return AppCardSurface(
      shadow: false,
      padding: const EdgeInsets.fromLTRB(20, 18, 18, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      l10n.todoHabitWeekHeader(rangeText),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelLarge?.copyWith(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: <Widget>[
                        AnimatedRollingText(
                          '${summary.completionPercent}',
                          style: habitDigitsStyle(
                            theme.textTheme.displaySmall,
                            fontSize: 44,
                            fontWeight: FontWeight.w700,
                            height: 1.1,
                            color: scheme.onSurface,
                          ),
                        ),
                        Text(
                          '%',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            color: scheme.onSurface,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            l10n.todoHabitCompletionRateLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontSize: 13,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: <Widget>[
                  Text(
                    l10n.todoHabitWeekCheckedCount(
                      summary.doneCount,
                      summary.dueCount,
                    ),
                    style: habitDigitsStyle(
                      theme.textTheme.bodySmall,
                      fontSize: 12.5,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  if (delta != null) ...<Widget>[
                    const SizedBox(height: 2),
                    Text(
                      delta > 0
                          ? l10n.todoHabitWeekDeltaUp(delta)
                          : delta < 0
                          ? l10n.todoHabitWeekDeltaDown(-delta)
                          : l10n.todoHabitWeekDeltaSame,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontSize: 12.5,
                        fontWeight: delta > 0
                            ? FontWeight.w700
                            : FontWeight.w500,
                        color: delta > 0
                            ? scheme.primary
                            : scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: <Widget>[
              for (final stat in summary.days)
                SizedBox(
                  width: 40,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      _WeekDayRing(stat: stat),
                      const SizedBox(height: 4),
                      Text(
                        stat.isToday
                            ? l10n.todoViewToday
                            : narrowWeekday.format(stat.day),
                        maxLines: 1,
                        overflow: TextOverflow.clip,
                        style: theme.textTheme.labelSmall?.copyWith(
                          fontSize: 12,
                          fontWeight: stat.isToday
                              ? FontWeight.w700
                              : FontWeight.w500,
                          color: stat.isToday
                              ? scheme.primary
                              : stat.isFuture
                              ? scheme.outlineVariant
                              : scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _WeekDayRing extends StatelessWidget {
  const _WeekDayRing({required this.stat});

  final TodoHabitWeekDayStat stat;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox.square(
      dimension: 36,
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(end: stat.fraction),
        duration: ExpressiveMotion.duration(context, ExpressiveMotion.standard),
        curve: ExpressiveMotion.habitEffectsCurve,
        builder: (BuildContext context, double value, Widget? _) => CustomPaint(
          painter: _WeekDayRingPainter(
            progress: value,
            allDone: stat.allDone,
            isFuture: stat.isFuture,
            primary: scheme.primary,
            onPrimary: scheme.onPrimary,
            track: scheme.secondaryContainer,
          ),
        ),
      ),
    );
  }
}

class _WeekDayRingPainter extends CustomPainter {
  const _WeekDayRingPainter({
    required this.progress,
    required this.allDone,
    required this.isFuture,
    required this.primary,
    required this.onPrimary,
    required this.track,
  });

  final double progress;
  final bool allDone;
  final bool isFuture;
  final Color primary;
  final Color onPrimary;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = size.height / 2;
    const radius = 14.0;
    const stroke = 3.5;

    if (!allDone) {
      final trackPath = buildHabitGappedTrackPath(
        cx: cx,
        cy: cy,
        radius: radius,
        progress: progress,
        gap: progress > 0 ? 0.07 : 0,
      );
      if (!trackPath.getBounds().isEmpty) {
        canvas.drawPath(
          trackPath,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = stroke
            ..strokeCap = StrokeCap.round
            ..color = track.withValues(alpha: isFuture ? 0.6 : 1.0),
        );
      }
    }

    if (allDone) {
      canvas.drawCircle(
        Offset(cx, cy),
        radius,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke
          ..color = primary,
      );
      canvas.drawPath(
        buildHabitCookiePath(
          cx: cx,
          cy: cy,
          radius: 10.5,
          amplitude: 0.1,
          lobes: 8,
          samples: 72,
        ),
        Paint()..color = primary,
      );
      canvas.drawPath(
        buildHabitCheckmarkPath(
          start: const Offset(13.2, 18.3),
          mid: const Offset(16.4, 21.5),
          end: const Offset(22.7, 14.9),
          progress: 1,
        ),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.6
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..color = onPrimary,
      );
    } else if (progress > 0.004) {
      final rect = Rect.fromCircle(center: Offset(cx, cy), radius: radius);
      canvas.drawArc(
        rect,
        -math.pi / 2,
        progress.clamp(0.0, 1.0) * math.pi * 2,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke
          ..strokeCap = StrokeCap.round
          ..color = primary,
      );
    }
  }

  @override
  bool shouldRepaint(_WeekDayRingPainter old) =>
      old.progress != progress ||
      old.allDone != allDone ||
      old.isFuture != isFuture ||
      old.primary != primary ||
      old.onPrimary != onPrimary ||
      old.track != track;
}
