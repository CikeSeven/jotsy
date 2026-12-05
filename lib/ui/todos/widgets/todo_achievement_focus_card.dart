import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../app/theme/expressive_motion.dart';
import '../../app_surface/widgets/app_glass_field.dart';
import '../viewmodels/todo_achievements.dart';
import 'todo_achievement_card.dart';
import 'todo_achievement_labels.dart';
import 'todo_habit_motion.dart';

/// 成就页的“专注”卡：最近 7 天每天专注几小时的柱子（今天用第三色实心，
/// 其余同色淡一些），下面两格为所选范围里最专注的两小时与连续专注天数。
/// 柱子从 0 长出来（`long` + spatial，减少动画时直接到位）。
class TodoAchievementFocusCard extends StatelessWidget {
  const TodoAchievementFocusCard({
    super.key,
    required this.data,
    required this.period,
    required this.revealed,
  });

  final TodoAchievements data;
  final TodoAchievementPeriod period;
  final bool revealed;

  static const double _barMax = 104;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final days = data.focusLastDays(7);
    final total = days.fold<int>(0, (int sum, int s) => sum + s);
    final top = days.fold<int>(0, math.max);
    final peak = data.peakFocusHour(period.from, period.to);
    final dayFormat = DateFormat.E(l10n.localeName);
    final duration = ExpressiveMotion.duration(context, ExpressiveMotion.long);
    return TodoAchievementCard(
      title: l10n.todoAchieveTileFocus,
      trailing: l10n.todoAchieveFocusWeek(TodoAchievementLabels.hours(total)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          SizedBox(
            // 两行字 + 弹簧越过终点的余量。
            height: _barMax + 64,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: <Widget>[
                for (final (index, seconds) in days.indexed)
                  Expanded(
                    child: _Bar(
                      seconds: seconds,
                      fraction: top == 0 || !revealed ? 0 : seconds / top,
                      label: index == days.length - 1
                          ? l10n.todoViewToday
                          : dayFormat.format(
                              DateTime(
                                data.today.year,
                                data.today.month,
                                data.today.day - (days.length - 1 - index),
                              ),
                            ),
                      today: index == days.length - 1,
                      duration: duration,
                      delay: index,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: <Widget>[
              Expanded(
                child: _MiniStat(
                  label: l10n.todoAchievePeakTitle,
                  value: peak == null
                      ? '—'
                      : TodoAchievementLabels.hourWindow(l10n, peak),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _MiniStat(
                  label: l10n.todoAchieveFocusStreakTitle,
                  value:
                      '${TodoAchievementLabels.integer(l10n, data.focusStreak)} '
                      '${l10n.todoAchieveDayUnit(data.focusStreak)}',
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({
    required this.seconds,
    required this.fraction,
    required this.label,
    required this.today,
    required this.duration,
    required this.delay,
  });

  final int seconds;
  final double fraction;
  final String label;
  final bool today;
  final Duration duration;

  /// 第几根：错峰长出来。
  final int delay;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final color = today
        ? scheme.tertiary
        : scheme.tertiary.withValues(alpha: 0.35);
    final stagger = duration == Duration.zero
        ? 0.0
        : (delay * 0.06).clamp(0.0, 0.4);
    return Column(
      mainAxisAlignment: MainAxisAlignment.end,
      children: <Widget>[
        Text(
          seconds == 0 ? '' : TodoAchievementLabels.hours(seconds),
          style: todoAchievementDigits(
            theme.textTheme.labelSmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ),
        const SizedBox(height: 6),
        TweenAnimationBuilder<double>(
          tween: Tween<double>(begin: 0, end: fraction),
          duration: duration,
          curve: Interval(stagger, 1, curve: ExpressiveMotion.spatial),
          builder: (BuildContext context, double t, Widget? child) => Container(
            width: 26,
            // 弹簧会越过终点一点：高度夹在 0 以上；有专注的日子至少一截。
            height: seconds == 0
                ? 4
                : math.max(
                    6,
                    TodoAchievementFocusCard._barMax * math.max(0, t),
                  ),
            decoration: BoxDecoration(
              color: seconds == 0 ? scheme.surfaceContainerHighest : color,
              borderRadius: BorderRadius.circular(9),
            ),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.clip,
          style: theme.textTheme.labelMedium?.copyWith(
            color: today ? scheme.onSurface : scheme.onSurfaceVariant,
            fontWeight: today ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
      ],
    );
  }
}

class _MiniStat extends StatelessWidget {
  const _MiniStat({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final glassField = AppGlassField.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: glassField?.fill ?? scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
        border: switch (glassField?.border) {
          final BorderSide side => Border.fromBorderSide(side),
          null => null,
        },
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelMedium?.copyWith(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: habitDigitsStyle(
              theme.textTheme.titleMedium,
              fontSize: 17,
              fontWeight: FontWeight.w700,
              color: scheme.onSurface,
            ),
          ),
        ],
      ),
    );
  }
}
