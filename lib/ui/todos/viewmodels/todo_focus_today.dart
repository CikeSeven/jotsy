import 'package:flutter/foundation.dart';

import '../../../core/database/app_database.dart';
import '../../../core/services/day_start_settings.dart';

/// 今天视图专注卡上的数字（纯函数，无 IO）：今天专注了多久、几段，以及连续
/// 专注了几天。
///
/// 一段专注按开始时刻的本地日期归到那一天（与专注页的今日时间线、回顾卡
/// 同一口径）。连续天数从今天往前数每天都有专注记录的天数；今天还没专注时
/// 从昨天数起（今天还有机会接上，不先把连续清零），昨天也没有则为 0。
@immutable
class TodoFocusToday {
  const TodoFocusToday({
    required this.seconds,
    required this.sessions,
    required this.streakDays,
  });

  static const TodoFocusToday empty = TodoFocusToday(
    seconds: 0,
    sessions: 0,
    streakDays: 0,
  );

  /// 常规查询往前看多少天；连续天数触及此边界时由 provider 继续读取更早记录。
  static const int lookbackDays = 400;

  final int seconds;
  final int sessions;
  final int streakDays;

  /// 本次统计的连续天数是否已连到 [since] 边界（可能还有更早的连续日未查入）。
  bool get hitLookback =>
      streakDays >= (sessions > 0 ? lookbackDays + 1 : lookbackDays);

  /// 查询起点：[today] 往前 [lookbackDays] 天的逻辑起点。
  static DateTime since(
    DateTime today, {
    DayBoundary boundary = DayBoundary.midnight,
  }) => boundary.dayStart(
    DateTime(today.year, today.month, today.day - lookbackDays),
  );

  /// [rows] 为 [since] 起的专注记录（顺序不限），[today] 为本地零点。
  factory TodoFocusToday.build(
    List<TodoFocusRow> rows,
    DateTime today, {
    DayBoundary boundary = DayBoundary.midnight,
  }) {
    final day = DateTime(today.year, today.month, today.day);
    var seconds = 0;
    var sessions = 0;
    final days = <int>{};
    for (final row in rows) {
      final key = _dayKey(boundary.dayOf(row.startedAt));
      days.add(key);
      if (key == _dayKey(day)) {
        seconds += row.focusedSeconds;
        sessions++;
      }
    }
    var cursor = days.contains(_dayKey(day))
        ? day
        : DateTime(day.year, day.month, day.day - 1);
    var streak = 0;
    while (days.contains(_dayKey(cursor))) {
      streak++;
      cursor = DateTime(cursor.year, cursor.month, cursor.day - 1);
    }
    return TodoFocusToday(
      seconds: seconds,
      sessions: sessions,
      streakDays: streak,
    );
  }

  /// 按日历日比较的键（避开夏令时那天不是 24 小时的问题）。
  static int _dayKey(DateTime day) =>
      day.year * 10000 + day.month * 100 + day.day;

  @override
  bool operator ==(Object other) =>
      other is TodoFocusToday &&
      other.seconds == seconds &&
      other.sessions == sessions &&
      other.streakDays == streakDays;

  @override
  int get hashCode => Object.hash(seconds, sessions, streakDays);
}
