import 'package:flutter/foundation.dart';

import '../../../core/database/app_database.dart';
import '../../../core/services/day_start_settings.dart';

/// 打卡在日历上的一刻：某个打卡在某天达到了目标。
@immutable
class TodoHabitMoment {
  const TodoHabitMoment({
    required this.todoId,
    required this.title,
    required this.habit,
    required this.day,
    required this.minute,
    required this.value,
  });

  final String todoId;
  final String title;
  final TodoHabit habit;

  /// 算在哪天（本地零点）。
  final DateTime day;

  /// 达到目标的那一笔记在当天几点几分（0–1439）；补记（记下的日子不是
  /// 算在的那天）没有时刻，为 null，排进全天一栏。
  final int? minute;

  /// 达到目标时累计的量（按天为当天，按周为本周）。
  final double value;

  String get key => '${todoId}_${formatAnniversaryDate(day)}';
}

/// 日历用的打卡索引：每天有哪些打卡达到了目标（纯函数构建，无 IO）。
///
/// 只收“至少”的打卡：按天的，当天记录按记下的先后累加，第一次够目标的
/// 那一笔就是“达成的一刻”；按周的，本周记录按（算在哪天, 记下时刻）累加，
/// 够周目标的那一笔所在的天与时刻。“至多”是整天不超量，没有达成的一刻，
/// 不进日历。休息不算记录。已结束的打卡历史照样在。
@immutable
class TodoHabitCalendarIndex {
  const TodoHabitCalendarIndex._(this._byDay);

  static const TodoHabitCalendarIndex empty = TodoHabitCalendarIndex._(
    <String, List<TodoHabitMoment>>{},
  );

  final Map<String, List<TodoHabitMoment>> _byDay;

  bool get isEmpty => _byDay.isEmpty;

  /// [day] 那天达成的打卡（按达成时刻，全天的在前）。
  List<TodoHabitMoment> momentsOn(DateTime day) =>
      _byDay[formatAnniversaryDate(day)] ?? const <TodoHabitMoment>[];

  /// 全部达成的时刻（成就页的“达成目标”次数与“第一次达成”）。
  Iterable<TodoHabitMoment> get allMoments =>
      _byDay.values.expand((List<TodoHabitMoment> list) => list);

  /// [day] 那天有没有打卡达成（日期格的角标）。
  bool hasReachedOn(DateTime day) =>
      _byDay.containsKey(formatAnniversaryDate(day));

  static TodoHabitCalendarIndex build({
    required List<TodoRow> habits,
    required List<TodoCheckinRow> checkins,
    DayBoundary boundary = DayBoundary.midnight,
  }) {
    if (habits.isEmpty || checkins.isEmpty) return empty;
    final logsByHabit = <String, List<TodoCheckinRow>>{};
    final restDaysByHabit = <String, Set<int>>{};
    for (final row in checkins) {
      final kind = TodoCheckinKind.of(row.kind);
      if (kind == TodoCheckinKind.rest) {
        final day = parseAnniversaryDate(row.day);
        if (day != null) {
          (restDaysByHabit[row.todoId] ??= <int>{}).add(
            TodoHabitRules.dayIndex(day),
          );
        }
        continue;
      }
      if (kind != TodoCheckinKind.log) continue;
      (logsByHabit[row.todoId] ??= <TodoCheckinRow>[]).add(row);
    }
    final byDay = <String, List<TodoHabitMoment>>{};
    for (final row in habits) {
      final habit = TodoHabit.decode(row.habit);
      final logs = logsByHabit[row.todoId];
      if (habit == null || !habit.atLeast || logs == null) continue;
      final restDays = restDaysByHabit[row.todoId] ?? const <int>{};
      for (final moment in _momentsOf(row, habit, logs, restDays, boundary)) {
        (byDay[formatAnniversaryDate(moment.day)] ??= <TodoHabitMoment>[]).add(
          moment,
        );
      }
    }
    for (final list in byDay.values) {
      list.sort((a, b) => (a.minute ?? -1).compareTo(b.minute ?? -1));
    }
    return TodoHabitCalendarIndex._(byDay);
  }

  static Iterable<TodoHabitMoment> _momentsOf(
    TodoRow row,
    TodoHabit habit,
    List<TodoCheckinRow> logs,
    Set<int> restDays,
    DayBoundary boundary,
  ) sync* {
    // 一段（按天为一天，按周为一周）里按先后累加；请了休息的日子与详情保持
    // 同一口径，不算达成。
    final spans = <int, List<(DateTime, TodoCheckinRow)>>{};
    for (final log in logs) {
      final day = parseAnniversaryDate(log.day);
      if (day == null) continue;
      if (restDays.contains(TodoHabitRules.dayIndex(day))) continue;
      final span = habit.period == TodoHabitPeriod.week
          ? TodoHabitRules.weekStart(day)
          : day;
      (spans[TodoHabitRules.dayIndex(span)] ??= <(DateTime, TodoCheckinRow)>[])
          .add((day, log));
    }
    for (final items in spans.values) {
      items.sort((a, b) {
        final byDay = a.$1.compareTo(b.$1);
        return byDay != 0 ? byDay : a.$2.createdAt.compareTo(b.$2.createdAt);
      });
      var sum = 0.0;
      for (final (day, log) in items) {
        sum = TodoHabitRules.roundValue(sum + log.value);
        if (sum < habit.goal) continue;
        final at = log.createdAt.toLocal();
        final sameDay =
            TodoHabitRules.dayIndex(boundary.dayOf(at)) ==
            TodoHabitRules.dayIndex(day);
        yield TodoHabitMoment(
          todoId: row.todoId,
          title: row.title,
          habit: habit,
          day: day,
          minute: sameDay ? boundary.minuteOfDay(at) : null,
          value: sum,
        );
        break;
      }
    }
  }
}
