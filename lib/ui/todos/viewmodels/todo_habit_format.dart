import 'package:intl/intl.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../core/database/app_database.dart';
import 'todo_focus_format.dart';

/// 打卡里数值的写法（纯展示，无副作用）。
abstract final class TodoHabitFormat {
  /// 去掉多余的小数：`2000`、`1.5`、`0.25`（至多两位，与存储精度一致）。
  static String number(double value) {
    final rounded = TodoHabitRules.roundValue(value);
    if (rounded == rounded.roundToDouble()) return rounded.round().toString();
    return rounded
        .toStringAsFixed(2)
        .replaceFirst(RegExp(r'0+$'), '')
        .replaceFirst(RegExp(r'\.$'), '');
  }

  /// 带单位的量：打勾为“3 次”，数值为“250 ml”，计时为“1 小时 5 分”。
  static String value(AppLocalizations l10n, TodoHabit habit, double value) =>
      switch (habit.kind) {
        TodoHabitKind.check => l10n.todoHabitTimes(value.round()),
        TodoHabitKind.amount => _withUnit(number(value), habit.unit),
        TodoHabitKind.duration => TodoFocusFormat.durationSmart(
          l10n,
          (value * 60).round(),
        ),
      };

  /// 加一次的按钮上的写法：“+250”“+1”“+15 分钟”。
  static String increment(
    AppLocalizations l10n,
    TodoHabit habit,
    double value,
  ) => switch (habit.kind) {
    TodoHabitKind.duration => '+${l10n.todoFocusMinutes(value.round())}',
    _ => '+${number(value)}',
  };

  /// 进度：“750 / 2000 ml”“2 / 3 次”“20 / 30 分钟”。
  static String progress(
    AppLocalizations l10n,
    TodoHabit habit,
    double current,
    double goal,
  ) {
    final a = number(current);
    final b = number(goal);
    return switch (habit.kind) {
      TodoHabitKind.check => l10n.todoHabitProgressTimes(a, b),
      TodoHabitKind.amount => _withUnit('$a / $b', habit.unit),
      TodoHabitKind.duration => l10n.todoHabitProgressMinutes(a, b),
    };
  }

  /// 目标的说法：“至少 2000 ml”“至多 1 小时”“3 次”。
  static String goal(AppLocalizations l10n, TodoHabit habit) {
    final amount = value(l10n, habit, habit.goal);
    if (habit.kind == TodoHabitKind.check) return amount;
    return habit.atLeast
        ? l10n.todoHabitGoalAtLeast(amount)
        : l10n.todoHabitGoalAtMost(amount);
  }

  /// 打卡日的说法：“每天”“周一、周三、周五”“每周 3 天”“每周累计”。
  static String schedule(AppLocalizations l10n, TodoHabit habit) {
    if (habit.period == TodoHabitPeriod.week) return l10n.todoHabitPeriodWeek;
    final schedule = habit.schedule;
    return switch (schedule.kind) {
      TodoHabitScheduleKind.daily => l10n.todoHabitScheduleDaily,
      TodoHabitScheduleKind.timesPerWeek => l10n.todoHabitTimesPerWeek(
        schedule.times,
      ),
      TodoHabitScheduleKind.weekdays =>
        schedule.weekdays
            .map((int day) => weekdayShort(l10n, day))
            .join(l10n.todoHabitWeekdaySeparator),
    };
  }

  /// 一行摘要：“每天 · 至少 2000 ml”。
  static String summary(AppLocalizations l10n, TodoHabit habit) =>
      '${schedule(l10n, habit)} · ${goal(l10n, habit)}';

  /// 星期的短写法（`DateTime.monday`–`sunday`），随界面语言（2024-01-01 是
  /// 周一）。
  static String weekdayShort(AppLocalizations l10n, int weekday) =>
      DateFormat.E(l10n.localeName).format(DateTime(2024, 1, weekday));

  static String _withUnit(String text, String unit) =>
      unit.isEmpty ? text : '$text $unit';
}
