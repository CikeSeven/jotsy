import 'package:intl/intl.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../viewmodels/todo_achievements.dart';
import '../../../core/services/todo_reminders/todo_habit_format.dart';
import '../viewmodels/todo_milestones.dart';

/// 成就页、探索页成就卡与里程碑弹窗里的写法（纯展示，无副作用）。
abstract final class TodoAchievementLabels {
  static String range(AppLocalizations l10n, TodoAchievementRange range) =>
      switch (range) {
        TodoAchievementRange.week => l10n.todoAchieveRangeWeek,
        TodoAchievementRange.month => l10n.todoAchieveRangeMonth,
        TodoAchievementRange.year => l10n.todoAchieveRangeYear,
        TodoAchievementRange.all => l10n.todoAchieveRangeAll,
      };

  /// 大数字上面的一行：“本周”“12月”“2026年”“从 5月16日 起”。
  static String eyebrow(AppLocalizations l10n, TodoAchievementPeriod period) =>
      switch (period.range) {
        TodoAchievementRange.week => l10n.todoAchieveRangeWeek,
        TodoAchievementRange.month => DateFormat.MMMM(
          l10n.localeName,
        ).format(period.to),
        TodoAchievementRange.year => DateFormat.y(
          l10n.localeName,
        ).format(period.to),
        TodoAchievementRange.all => l10n.todoAchieveSince(
          date(l10n, period.from, period.to),
        ),
      };

  /// 日期：今年的写“5月16日”，往年的带年份。
  static String date(AppLocalizations l10n, DateTime day, DateTime today) =>
      day.year == today.year
      ? l10n.formatMonthDay(day)
      : l10n.formatFullDate(day);

  static String integer(AppLocalizations l10n, int value) =>
      NumberFormat.decimalPattern(l10n.localeName).format(value);

  /// 小时：至多一位小数（`11.6`、`12`）。
  static String hours(int seconds) =>
      TodoHabitFormat.number((seconds / 360).round() / 10);

  /// 和上一段比：“比上周 +4”“与上月同期持平”；“全部”为日均。
  static String delta(
    AppLocalizations l10n,
    TodoAchievementPeriod period, {
    required num current,
    required num? previous,
    required String Function(num value) format,
  }) {
    if (previous == null) {
      return l10n.todoAchieveDailyAverage(format(current / period.days));
    }
    final key = switch (period.range) {
      TodoAchievementRange.week => 'week',
      TodoAchievementRange.month => 'month',
      _ => 'year',
    };
    final diff = current - previous;
    final text = format(diff.abs());
    if (text == format(0)) return l10n.todoAchieveDeltaSame(key);
    // 负号用 U+2212，与正号等宽。
    return l10n.todoAchieveDelta(key, '${diff > 0 ? '+' : '−'}$text');
  }

  /// 最专注的两小时：“9:00–11:00”。
  static String hourWindow(AppLocalizations l10n, int startHour) {
    final format = DateFormat.Hm(l10n.localeName);
    final day = DateTime(2000);
    return '${format.format(day.add(Duration(hours: startHour)))}'
        '–${format.format(day.add(Duration(hours: startHour + 2)))}';
  }

  static String milestoneName(AppLocalizations l10n, TodoMilestoneId id) =>
      switch (id.metric) {
        TodoMilestoneMetric.goal => l10n.todoMilestoneFirstGoal,
        TodoMilestoneMetric.streak => l10n.todoMilestoneStreak(id.target),
        TodoMilestoneMetric.todos => l10n.todoMilestoneTodos(id.target),
        TodoMilestoneMetric.focusHours => l10n.todoMilestoneFocus(id.target),
        TodoMilestoneMetric.checkins => l10n.todoMilestoneCheckins(id.target),
      };

  /// 弹窗里的一句：哪个打卡、做到了什么。
  static String milestoneDescription(
    AppLocalizations l10n,
    TodoMilestone milestone,
  ) {
    final habit = milestone.habitTitle ?? '';
    return switch (milestone.id.metric) {
      TodoMilestoneMetric.goal => l10n.todoMilestoneFirstGoalDesc(habit),
      TodoMilestoneMetric.streak => l10n.todoMilestoneStreakDesc(
        habit,
        milestone.target,
      ),
      TodoMilestoneMetric.todos => l10n.todoMilestoneTodosDesc(
        milestone.target,
      ),
      TodoMilestoneMetric.focusHours => l10n.todoMilestoneFocusDesc(
        milestone.target,
      ),
      TodoMilestoneMetric.checkins => l10n.todoMilestoneCheckinsDesc(
        milestone.target,
      ),
    };
  }

  /// 徽章下的小字：解锁日、“141 / 200”或“还没解锁”。
  static String milestoneMeta(
    AppLocalizations l10n,
    TodoMilestone milestone,
    DateTime today,
  ) {
    final unlockedOn = milestone.unlockedOn;
    if (unlockedOn != null) return date(l10n, unlockedOn, today);
    if (milestone.current <= 0) return l10n.todoMilestoneLocked;
    return l10n.todoMilestoneProgress(milestone.current, milestone.target);
  }
}
