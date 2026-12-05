import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../core/database/app_database.dart';
import '../../../core/services/todo_reminders/todo_habit_format.dart';
import '../../app_surface/widgets/app_glass_field.dart';
import '../../widgets/animated_rolling_text.dart';
import '../viewmodels/todo_habit_board.dart';
import '../viewmodels/todo_streak.dart';
import 'todo_habit_detail_charts.dart';
import 'todo_habit_motion.dart';
import 'todo_habit_reminder_fields.dart';
import 'todo_time_picker.dart';

/// 打卡详情下半区（对齐设计稿《打卡详情》）：
///
/// 1. 3 列统计卡（当前连续、最长连续、近 30 天达成）；
/// 2. 近 7 天柱状图卡（[TodoHabitLast7DaysCard]）；
/// 3. 坚持记录 4 级热力图卡（[TodoHabitHeatmapCard]）；
/// 4. 3 行设置摘要卡（提醒、目标与频率、日历与日记）。
class TodoHabitDetailStats extends StatelessWidget {
  const TodoHabitDetailStats({super.key, required this.entry, this.onEdit});

  final TodoHabitEntry entry;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final progress = entry.progress;
    final today = entry.today;
    final weekly = progress.streakUnit == TodoHabitStreakUnit.week;
    final rate = progress.completionRate(
      DateTime(today.year, today.month, today.day - 29),
      today,
    );
    final ratePercent = rate == null ? null : (rate * 100).round();

    String unitForStreak(int count) {
      if (!weekly) return l10n.todoAchieveDayUnit(count);
      return l10n.todoHabitStreakWeeks(count).replaceFirst('$count', '').trim();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: _StatCard(
                label: l10n.todoHabitStatCurrentStreak,
                value: '${progress.currentStreak}',
                unit: unitForStreak(progress.currentStreak),
                rolling: true,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _StatCard(
                label: l10n.todoHabitStatBestStreak,
                value: '${progress.bestStreak}',
                unit: unitForStreak(progress.bestStreak),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _StatCard(
                label: l10n.todoHabitStatRate30Short,
                value: ratePercent == null ? '—' : '$ratePercent',
                unit: ratePercent == null ? '' : '%',
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        TodoHabitLast7DaysCard(entry: entry),
        const SizedBox(height: 12),
        TodoHabitHeatmapCard(entry: entry),
        const SizedBox(height: 12),
        _SettingsSummaryCard(entry: entry, onEdit: onEdit),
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

class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.label,
    required this.value,
    required this.unit,
    this.rolling = false,
  });

  final String label;
  final String value;
  final String unit;
  final bool rolling;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final glassField = AppGlassField.of(context);
    final digitStyle = habitDigitsStyle(
      theme.textTheme.headlineSmall,
      fontSize: 26,
      fontWeight: FontWeight.w700,
      height: 1.15,
      color: scheme.onSurface,
    );

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
      decoration: BoxDecoration(
        color: glassField?.fill ?? scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(20),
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
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: <Widget>[
                if (rolling)
                  AnimatedRollingText(value, style: digitStyle)
                else
                  Text(value, style: digitStyle),
                if (unit.isNotEmpty) ...<Widget>[
                  const SizedBox(width: 3),
                  Text(
                    unit,
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontSize: 12.5,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SettingsSummaryCard extends StatelessWidget {
  const _SettingsSummaryCard({required this.entry, required this.onEdit});

  final TodoHabitEntry entry;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final glassField = AppGlassField.of(context);
    final habit = entry.habit;
    final reminderSub = _formatReminderDetail(context, habit);
    final goalSub = _formatGoalDetail(l10n, habit);

    return Container(
      padding: const EdgeInsets.symmetric(vertical: 6),
      decoration: BoxDecoration(
        color: glassField?.fill ?? scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(24),
        border: switch (glassField?.border) {
          final BorderSide side => Border.fromBorderSide(side),
          null => null,
        },
      ),
      child: Column(
        children: <Widget>[
          _SummaryRow(
            icon: FontAwesomeIcons.bell,
            title: l10n.todoHabitRemindersLabel,
            subtitle: reminderSub,
            onTap: onEdit,
          ),
          _SummaryRow(
            icon: FontAwesomeIcons.repeat,
            title: l10n.todoHabitDetailGoalAndFreq,
            subtitle: goalSub,
            onTap: onEdit,
          ),
          _SummaryRow(
            icon: FontAwesomeIcons.calendarDay,
            title: l10n.todoHabitDetailCalendarLink,
            subtitle: l10n.todoHabitDetailCalendarLinkSub,
          ),
        ],
      ),
    );
  }

  String _formatReminderDetail(BuildContext context, TodoHabit habit) {
    final l10n = context.l10n;
    if (!habit.hasReminders) return l10n.todoHabitDetailRemindersOff;
    final reminders = habit.reminders;
    final parts = <String>[
      if (reminders.fixedMinutes.isNotEmpty)
        reminders.fixedMinutes
            .map((int m) => todoTimeOfDay(m).format(context))
            .join(' · '),
      if (habit.intervalRemindersEnabled)
        l10n.todoHabitReminderWindowSummary(
          formatHabitReminderInterval(l10n, reminders.intervalMinutes),
          todoTimeOfDay(reminders.startMinute).format(context),
          todoTimeOfDay(reminders.endMinute).format(context),
        ),
    ];
    return parts.join(' · ');
  }

  String _formatGoalDetail(AppLocalizations l10n, TodoHabit habit) {
    final base = TodoHabitFormat.summary(l10n, habit);
    if (habit.kind == TodoHabitKind.check || habit.presets.isEmpty) return base;
    final presets = habit.presets.map(TodoHabitFormat.number).join(' / ');
    final unit = habit.kind == TodoHabitKind.duration
        ? ' ${l10n.todoHabitMinutesUnit}'
        : habit.unit.isEmpty
        ? ''
        : ' ${habit.unit}';
    return '$base · $presets$unit';
  }
}

class _SummaryRow extends StatelessWidget {
  const _SummaryRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.onTap,
  });

  final FaIconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final content = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 56),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 10, 16, 10),
        child: Row(
          children: <Widget>[
            SizedBox(
              width: 22,
              child: Center(
                child: FaIcon(icon, size: 17, color: scheme.onSurfaceVariant),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    title,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontSize: 12.5,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            if (onTap != null) ...<Widget>[
              const SizedBox(width: 8),
              FaIcon(
                FontAwesomeIcons.angleRight,
                size: 13,
                color: scheme.onSurfaceVariant,
              ),
            ],
          ],
        ),
      ),
    );
    if (onTap == null) return content;
    return Material(
      type: MaterialType.transparency,
      child: InkWell(onTap: onTap, child: content),
    );
  }
}
