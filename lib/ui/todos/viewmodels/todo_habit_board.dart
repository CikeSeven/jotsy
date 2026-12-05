import 'package:flutter/foundation.dart';

import '../../../core/database/app_database.dart';

/// 一个打卡在“今天”的样子：配置、按全部记录现算的进度与今天的记录。
@immutable
class TodoHabitEntry {
  const TodoHabitEntry({
    required this.row,
    required this.habit,
    required this.progress,
    required this.todayLogs,
  });

  final TodoRow row;
  final TodoHabit habit;
  final TodoHabitProgress progress;

  /// 今天的记录（含休息），按记下的时刻。
  final List<TodoCheckinRow> todayLogs;

  String get id => row.todoId;
  bool get ended => row.completedAt != null;
  DateTime get today => progress.today;

  bool get restToday => progress.dayTotal(today).rest;

  /// [day] 那天（按周时为那一周）的量、目标与是否达成 / 超出 / 休息；详情
  /// 里切到补记的日子时显示那天的。
  ({double value, double fraction, bool reached, bool over, bool rest}) spanOn(
    DateTime day,
  ) {
    final value = habit.period == TodoHabitPeriod.week
        ? progress.weekValue(day)
        : progress.valueOn(day);
    final goal = habit.goal;
    return (
      value: value,
      fraction: goal <= 0 ? 0.0 : (value / goal).clamp(0.0, 1.0),
      reached: habit.atLeast && value >= goal,
      over: !habit.atLeast && value > goal,
      rest: progress.dayTotal(day).rest,
    );
  }

  /// 今天是否“该打”：固定日子的看今天是不是要求日；“至少”类的每周 N 天与
  /// 按周累计看本周是否还没达成（达成了、但今天也记了的照样列着，不让刚打完
  /// 的卡消失）；“至多”类只要没结束就需要保留今日记录入口，不能因尚未超量
  /// 而隐藏。
  bool get dueToday {
    if (ended) return false;
    if (habit.atLeast &&
        (habit.period == TodoHabitPeriod.week ||
            habit.schedule.kind == TodoHabitScheduleKind.timesPerWeek)) {
      return !progress.weekMet(today) || progress.dayTotal(today).count > 0;
    }
    return habit.schedule.isScheduledOn(today);
  }

  /// 今天这张卡算不算“打完了”：“至少”达到目标（每周 N 天看今天，按周看
  /// 本周）；“至多”没超过；请了休息也算。
  bool get settledToday {
    if (restToday) return true;
    if (!habit.atLeast) return !progress.current.over;
    if (habit.period == TodoHabitPeriod.day) return progress.metOn(today);
    return progress.current.reached;
  }
}

/// 全部打卡：进行中的（拖动顺序）与已结束的。
@immutable
class TodoHabitBoard {
  const TodoHabitBoard({required this.active, required this.ended});

  static const TodoHabitBoard empty = TodoHabitBoard(
    active: <TodoHabitEntry>[],
    ended: <TodoHabitEntry>[],
  );

  final List<TodoHabitEntry> active;
  final List<TodoHabitEntry> ended;

  bool get isEmpty => active.isEmpty && ended.isEmpty;

  /// 今天该打的（顺序不随打完而变，卡片原地变形，不跳位置）。
  List<TodoHabitEntry> get dueToday =>
      active.where((entry) => entry.dueToday).toList(growable: false);

  ({int done, int total}) get todayCount {
    final due = dueToday;
    return (
      done: due.where((entry) => entry.settledToday).length,
      total: due.length,
    );
  }

  TodoHabitEntry? byId(String todoId) {
    for (final entry in active) {
      if (entry.id == todoId) return entry;
    }
    for (final entry in ended) {
      if (entry.id == todoId) return entry;
    }
    return null;
  }

  /// [habits] 为全部打卡行（拖动顺序），[checkins] 为全部记录，[today] 为
  /// 本地今天。配置读不出的行照样按打卡算（见 [TodoHabit.decode]）。
  static TodoHabitBoard build({
    required List<TodoRow> habits,
    required List<TodoCheckinRow> checkins,
    required DateTime today,
  }) {
    final byHabit = <String, List<TodoCheckinRow>>{};
    for (final row in checkins) {
      (byHabit[row.todoId] ??= <TodoCheckinRow>[]).add(row);
    }
    final todayText = formatAnniversaryDate(today);
    final active = <TodoHabitEntry>[];
    final ended = <TodoHabitEntry>[];
    for (final row in habits) {
      final habit = TodoHabit.decode(row.habit);
      if (habit == null) continue;
      final rows = byHabit[row.todoId] ?? const <TodoCheckinRow>[];
      final created = row.createdAt.toLocal();
      final completed = row.completedAt?.toLocal();
      final entry = TodoHabitEntry(
        row: row,
        habit: habit,
        progress: TodoHabitProgress.build(
          habit: habit,
          start: DateTime(created.year, created.month, created.day),
          logs: rows.map(todoHabitLogOf).whereType<TodoHabitLog>(),
          today: today,
          end: completed == null
              ? null
              : DateTime(completed.year, completed.month, completed.day),
        ),
        todayLogs: <TodoCheckinRow>[
          for (final log in rows)
            if (log.day == todayText) log,
        ]..sort((a, b) => a.createdAt.compareTo(b.createdAt)),
      );
      (row.completedAt == null ? active : ended).add(entry);
    }
    return TodoHabitBoard(active: active, ended: ended);
  }
}
