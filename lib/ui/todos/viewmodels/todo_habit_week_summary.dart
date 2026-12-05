import 'package:flutter/foundation.dart';

import '../../../core/database/app_database.dart';
import 'todo_habit_board.dart';

/// 打卡视图顶部“本周概览卡”的纯计算汇总（周一到周日，无 IO）。
@immutable
class TodoHabitWeekDayStat {
  const TodoHabitWeekDayStat({
    required this.day,
    required this.done,
    required this.due,
    required this.isToday,
    required this.isFuture,
  });

  final DateTime day;
  final int done;
  final int due;
  final bool isToday;
  final bool isFuture;

  double get fraction => due == 0 ? 0.0 : (done / due).clamp(0.0, 1.0);
  bool get allDone => !isFuture && due > 0 && done >= due;
}

@immutable
class TodoHabitWeekSummary {
  const TodoHabitWeekSummary({
    required this.monday,
    required this.sunday,
    required this.days,
    required this.doneCount,
    required this.dueCount,
    required this.deltaPercent,
  });

  final DateTime monday;
  final DateTime sunday;
  final List<TodoHabitWeekDayStat> days;
  final int doneCount;
  final int dueCount;

  /// 与上周同一时间段的完成率差值（百分点，四舍五入）；上周无要求日时为 null。
  final int? deltaPercent;

  int get completionPercent =>
      dueCount == 0 ? 0 : ((doneCount / dueCount) * 100).round();

  static TodoHabitWeekSummary build(
    List<TodoHabitEntry> active,
    DateTime today,
  ) {
    final todayOnly = DateTime(today.year, today.month, today.day);
    final todayKey = TodoHabitRules.dayIndex(todayOnly);
    final monday = TodoHabitRules.weekStart(todayOnly);
    final sunday = DateTime(monday.year, monday.month, monday.day + 6);
    final days = <TodoHabitWeekDayStat>[];
    var doneTotal = 0;
    var dueTotal = 0;

    for (var i = 0; i < 7; i++) {
      final day = DateTime(monday.year, monday.month, monday.day + i);
      final dayKey = TodoHabitRules.dayIndex(day);
      final isFuture = dayKey > todayKey;
      final isToday = dayKey == todayKey;
      var done = 0;
      var due = 0;
      if (!isFuture) {
        for (final entry in active) {
          final (dayDue, dayDone) = _countForDay(entry, day, isToday: isToday);
          if (dayDue) {
            due++;
            if (dayDone) done++;
          }
        }
      }
      doneTotal += done;
      dueTotal += due;
      days.add(
        TodoHabitWeekDayStat(
          day: day,
          done: done,
          due: due,
          isToday: isToday,
          isFuture: isFuture,
        ),
      );
    }

    // 上周同期（周一到上周的对应星期几）做对比。
    final prevMonday = DateTime(monday.year, monday.month, monday.day - 7);
    final elapsedDays = todayOnly.weekday;
    var prevDone = 0;
    var prevDue = 0;
    for (var i = 0; i < elapsedDays; i++) {
      final day = DateTime(
        prevMonday.year,
        prevMonday.month,
        prevMonday.day + i,
      );
      for (final entry in active) {
        final (dayDue, dayDone) = _countForDay(entry, day, isToday: false);
        if (dayDue) {
          prevDue++;
          if (dayDone) prevDone++;
        }
      }
    }

    final int? deltaPercent;
    if (prevDue == 0 || dueTotal == 0) {
      deltaPercent = null;
    } else {
      final currentPct = (doneTotal / dueTotal) * 100;
      final prevPct = (prevDone / prevDue) * 100;
      deltaPercent = (currentPct - prevPct).round();
    }

    return TodoHabitWeekSummary(
      monday: monday,
      sunday: sunday,
      days: days,
      doneCount: doneTotal,
      dueCount: dueTotal,
      deltaPercent: deltaPercent,
    );
  }

  static (bool due, bool done) _countForDay(
    TodoHabitEntry entry,
    DateTime day, {
    required bool isToday,
  }) {
    final progress = entry.progress;
    final dayKey = TodoHabitRules.dayIndex(day);
    if (dayKey < TodoHabitRules.dayIndex(progress.start) ||
        dayKey > TodoHabitRules.dayIndex(progress.until)) {
      return (false, false);
    }
    final total = progress.dayTotal(day);
    if (total.rest) return (false, false);
    final habit = entry.habit;
    if (habit.period == TodoHabitPeriod.week ||
        habit.schedule.kind == TodoHabitScheduleKind.timesPerWeek) {
      // 按周累计 / 每周 N 天：记过那天算作有安排并看是否达成；今天若本周尚未达成
      // 也计入今天的分母，让进度随记录即时反馈。
      if (total.count > 0) {
        return (true, progress.metOn(day));
      }
      if (isToday && (!habit.atLeast || !progress.weekMet(day))) {
        return (true, progress.metOn(day));
      }
      return (false, false);
    }
    if (!habit.schedule.isScheduledOn(day)) return (false, false);
    return (true, progress.metOn(day));
  }
}
