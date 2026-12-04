/// 打卡记录的种类与打卡的取值、时间规则（纯函数，无 IO）：补记的范围、
/// 休息名额、数值的上限与精度、目标的规整、按周统计的起点。配置模型见
/// `todo_habits.dart`。
library;

import 'todo_habits.dart';

/// 一行打卡记录是什么。枚举名即持久化值（`todo_checkins.kind`）。
enum TodoCheckinKind {
  /// 记一次（打勾为 1，数值为量，计时为分钟）。
  log,

  /// 这天请休息：不算完成也不打断连续，每月至多
  /// [TodoHabitRules.maxRestDaysPerMonth] 天。
  rest;

  /// 认不出（新版本的种类）时为 null：统计里跳过，不当作一次记录。
  static TodoCheckinKind? of(String raw) {
    for (final value in values) {
      if (value.name == raw) return value;
    }
    return null;
  }
}

/// 打卡的取值与时间规则。
abstract final class TodoHabitRules {
  /// 可以补记今天之前几天（含第 7 天前那天）。更早的不能补：打卡的意义在于
  /// 当天坚持，允许任意改写历史会让连续天数失去分量。
  static const int backfillDays = 7;

  /// 每个自然月至多请几天休息。
  static const int maxRestDaysPerMonth = 4;

  /// 一次记录与目标的上限（防止误输入让统计离谱）。
  static const double maxValue = 1000000;

  /// 计时打卡的目标上限（分钟）：一天 24 小时。
  static const int maxDurationGoal = 24 * 60;

  /// 打勾的每天次数上限。
  static const int maxCheckGoal = 99;

  /// 数值保留到小数点后 2 位：浮点累加（0.1 + 0.2）不显示出一串 9。
  static double roundValue(double value) => (value * 100).roundToDouble() / 100;

  /// 规整目标：打勾为 1–[maxCheckGoal] 的整数，计时为 1–[maxDurationGoal]
  /// 分钟的整数，数值为大于 0 的量。
  static double normalizeGoal(TodoHabitKind kind, double goal) {
    final value = goal.isFinite ? goal : 1.0;
    return switch (kind) {
      TodoHabitKind.check => value.round().clamp(1, maxCheckGoal).toDouble(),
      TodoHabitKind.duration =>
        value.round().clamp(1, maxDurationGoal).toDouble(),
      TodoHabitKind.amount =>
        value <= 0 ? 1.0 : roundValue(value.clamp(0.01, maxValue)),
    };
  }

  /// 能否为 [day] 记一次（[today] 为本地今天）：不能记在将来，也不能早于
  /// [backfillDays] 天前。
  static bool canLogOn(DateTime day, DateTime today) {
    final diff = dayIndex(today) - dayIndex(day);
    return diff >= 0 && diff <= backfillDays;
  }

  /// 本地日期的序号（距 1970-01-01 的天数）：按 UTC 年月日算，夏令时那天
  /// 不会差一小时变成差一天。
  static int dayIndex(DateTime day) =>
      DateTime.utc(day.year, day.month, day.day).millisecondsSinceEpoch ~/
      Duration.millisecondsPerDay;

  /// [day] 所在周的周一（本地零点）。与待办回顾同一口径：一周从周一开始。
  static DateTime weekStart(DateTime day) =>
      DateTime(day.year, day.month, day.day - (day.weekday - DateTime.monday));
}
