import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../app/theme/app_spacing.dart';
import '../../../core/database/app_database.dart';
import '../../app_surface/widgets/app_glass_field.dart';
import '../../widgets/animated_rolling_text.dart';
import '../viewmodels/todo_habit_board.dart';
import '../../../core/services/todo_reminders/todo_habit_format.dart';
import '../viewmodels/todo_streak.dart';
import 'todo_habit_tile.dart';
import 'todo_streak_grid.dart';

/// 打卡详情的统计区：四格数字（当前连续、最长连续、累计、近 30 天完成率）
/// 与按打卡颜色着色的完成热力图（与待办的坚持记录同一个 [TodoStreakGrid]，
/// 达成的日子记 1 次）。数字都按全部记录现算（[TodoHabitProgress]）。
class TodoHabitDetailStats extends StatelessWidget {
  const TodoHabitDetailStats({super.key, required this.entry});

  final TodoHabitEntry entry;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final progress = entry.progress;
    final habit = entry.habit;
    final weekly = progress.streakUnit == TodoHabitStreakUnit.week;
    String streak(int count) => weekly
        ? l10n.todoHabitStreakWeeks(count)
        : l10n.todoHabitStreakDays(count);
    final today = entry.today;
    final rate = progress.completionRate(
      DateTime(today.year, today.month, today.day - 29),
      today,
    );
    final total = habit.kind == TodoHabitKind.check
        ? l10n.todoHabitTimes(progress.totalValue.round())
        : TodoHabitFormat.value(l10n, habit, progress.totalValue);
    final colors = todoHabitColorsOf(entry, scheme);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: _StatTile(
                value: streak(progress.currentStreak),
                number: progress.currentStreak,
                label: l10n.todoHabitStatCurrentStreak,
                accent: colors.accent,
              ),
            ),
            const SizedBox(width: AppSpacing.s),
            Expanded(
              child: _StatTile(
                value: streak(progress.bestStreak),
                number: progress.bestStreak,
                label: l10n.todoHabitStatBestStreak,
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.s),
        Row(
          children: <Widget>[
            Expanded(
              child: _StatTile(value: total, label: l10n.todoHabitStatTotal),
            ),
            const SizedBox(width: AppSpacing.s),
            Expanded(
              child: _StatTile(
                value: rate == null ? '—' : '${(rate * 100).round()}%',
                number: rate == null ? null : (rate * 100).round(),
                label: l10n.todoHabitStatRate30,
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.l),
        Text(
          l10n.todoStreakTitle,
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: AppSpacing.s),
        // 热力图按打卡自己的颜色涂：只换 primary，其余照主题。
        Theme(
          data: theme.copyWith(
            colorScheme: scheme.copyWith(primary: colors.accent),
          ),
          child: LayoutBuilder(
            builder: (BuildContext context, BoxConstraints constraints) {
              const gap = TodoStreakGrid.defaultGap;
              const labelWidth = TodoStreakGrid.defaultLabelWidth;
              final maxWidth = constraints.maxWidth.isFinite
                  ? constraints.maxWidth
                  : 300.0;
              final available = math.max(120.0, maxWidth - labelWidth);
              final weeks = TodoStreak.weeksForWidth(available, gap: gap);
              final cell = ((available - gap * (weeks - 1)) / weeks).clamp(
                TodoStreakGrid.minCell,
                TodoStreakGrid.maxCell,
              );
              return TodoStreakGrid(
                streak: todoHabitStreakGrid(entry, weeks),
                cell: cell,
                gap: gap,
                labelWidth: labelWidth,
              );
            },
          ),
        ),
      ],
    );
  }
}

/// 热力图的数据：最近 [weeks] 周每天是否达成（达成记 1，没达成 0，将来
/// -1）。按周累计的打卡那天记过就算；“至多”没超过就算（没记也算）。
TodoStreak todoHabitStreakGrid(TodoHabitEntry entry, int weeks) {
  final progress = entry.progress;
  final today = entry.today;
  final monday = TodoHabitRules.weekStart(today);
  final start = DateTime(
    monday.year,
    monday.month,
    monday.day - (weeks - 1) * 7,
  );
  final todayIndex = TodoHabitRules.dayIndex(today);
  var total = 0;
  final days = <int>[
    for (var i = 0; i < weeks * 7; i++)
      () {
        final day = DateTime(start.year, start.month, start.day + i);
        if (TodoHabitRules.dayIndex(day) > todayIndex) return -1;
        final met = progress.metOn(day);
        if (met) total++;
        return met ? 1 : 0;
      }(),
  ];
  return TodoStreak(
    total: total,
    streak: progress.currentStreak,
    days: days,
    weeks: weeks,
    start: start,
    today: today,
  );
}

/// 一格数字：大号数值（有 [number] 时逐位滚动）与小标签。底色随“控件”
/// 材质（[AppGlassField]）。
class _StatTile extends StatelessWidget {
  const _StatTile({
    required this.value,
    required this.label,
    this.number,
    this.accent,
  });

  final String value;
  final String label;
  final int? number;
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final glassField = AppGlassField.of(context);
    final style = theme.textTheme.titleLarge?.copyWith(
      fontWeight: FontWeight.w800,
      color: accent ?? scheme.onSurface,
      fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
    );
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.m,
        vertical: AppSpacing.m,
      ),
      decoration: BoxDecoration(
        color: glassField?.fill ?? scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(18),
        border: switch (glassField?.border) {
          final BorderSide side => Border.fromBorderSide(side),
          null => null,
        },
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          AnimatedRollingText.sentence(
            value,
            number: number,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: style,
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelMedium?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
