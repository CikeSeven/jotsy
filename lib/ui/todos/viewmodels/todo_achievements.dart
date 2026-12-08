import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../../../core/database/app_database.dart';
import '../../../core/services/day_start_settings.dart';
import 'todo_habit_board.dart';
import 'todo_habit_calendar.dart';

/// 成就页的统计范围。
enum TodoAchievementRange { week, month, year, all }

/// 一段日子里做了多少。
@immutable
class TodoActivityTotals {
  const TodoActivityTotals({
    this.todos = 0,
    this.focusSeconds = 0,
    this.focusSessions = 0,
    this.checkins = 0,
    this.goals = 0,
    this.activeDays = 0,
  });

  /// 完成的待办（不含打卡；重复待办每完成一次算一件）。
  final int todos;
  final int focusSeconds;
  final int focusSessions;

  /// 记了几笔打卡（不含休息）。
  final int checkins;

  /// “至少”打卡达到目标几次（与日历的达成同一口径）。
  final int goals;

  /// 有动静的日子：完成了待办、专注过或打过卡。
  final int activeDays;
}

/// 一个统计范围：这一段与上一段同样长的日子（“全部”没有上一段）。
@immutable
class TodoAchievementPeriod {
  const TodoAchievementPeriod({
    required this.range,
    required this.from,
    required this.to,
    required this.totals,
    this.previous,
  });

  final TodoAchievementRange range;

  /// 第一天与最后一天（今天），本地零点。
  final DateTime from;
  final DateTime to;
  final TodoActivityTotals totals;
  final TodoActivityTotals? previous;

  int get days =>
      TodoHabitRules.dayIndex(to) - TodoHabitRules.dayIndex(from) + 1;
}

/// 成就页的数字（纯函数，无 IO）：把全部已完成待办、专注记录与打卡按本地
/// 日期归到每一天，再按范围求和。不另存统计，每次按记录现算（与打卡进度、
/// 待办回顾同一做法）。
///
/// 口径：待办按完成时刻、专注按开始时刻、打卡按它算在的那天（`day`）归日；
/// 打卡只数记录、不数休息；“达成目标”只数“至少”打卡（[TodoHabitCalendarIndex]
/// 的达成时刻）。连续天数从今天往前数，今天还没动静时从昨天数起。
@immutable
class TodoAchievements {
  const TodoAchievements._({
    required this.today,
    required this.habits,
    required this.completionDays,
    required this.checkinDays,
    required this.focusByEnd,
    required this.moments,
    required this.todosByDay,
    required this.checkinsByDay,
    required this.goalsByDay,
    required this.focusSecondsByDay,
    required this.focusSessionsByDay,
    required this.focusSpans,
  });

  factory TodoAchievements.build({
    required TodoHabitBoard board,
    required List<TodoCheckinRow> checkins,
    required Iterable<TodoHabitMoment> moments,
    required List<DateTime> completions,
    required List<TodoFocusRow> focus,
    required DateTime today,
    DayBoundary boundary = DayBoundary.midnight,
  }) {
    int key(DateTime at) => TodoHabitRules.dayIndex(at);
    void bump(Map<int, int> map, int day, [int by = 1]) =>
        map[day] = (map[day] ?? 0) + by;

    final todos = <int, int>{};
    final completionDays = <int>[];
    for (final at in completions) {
      final day = key(boundary.dayOf(at));
      bump(todos, day);
      completionDays.add(day);
    }
    completionDays.sort();

    final checkinMap = <int, int>{};
    final checkinDays = <int>[];
    for (final row in checkins) {
      if (TodoCheckinKind.of(row.kind) != TodoCheckinKind.log) continue;
      final day = parseAnniversaryDate(row.day);
      if (day == null) continue;
      bump(checkinMap, key(day));
      checkinDays.add(key(day));
    }
    checkinDays.sort();

    final goals = <int, int>{};
    final momentList = moments.toList()..sort((a, b) => a.day.compareTo(b.day));
    for (final moment in momentList) {
      bump(goals, key(moment.day));
    }

    final seconds = <int, int>{};
    final sessions = <int, int>{};
    final spans = <({DateTime start, int day, int seconds})>[];
    final byEnd = <({int day, int seconds})>[];
    for (final row in focus) {
      final start = row.startedAt.toLocal();
      final startDay = key(boundary.dayOf(start));
      bump(seconds, startDay, row.focusedSeconds);
      bump(sessions, startDay);
      spans.add((start: start, day: startDay, seconds: row.focusedSeconds));
      byEnd.add((
        day: key(boundary.dayOf(row.endedAt)),
        seconds: row.focusedSeconds,
      ));
    }
    byEnd.sort((a, b) => a.day.compareTo(b.day));

    return TodoAchievements._(
      today: DateTime(today.year, today.month, today.day),
      habits: <TodoHabitEntry>[...board.active, ...board.ended],
      completionDays: completionDays,
      checkinDays: checkinDays,
      focusByEnd: byEnd,
      moments: momentList,
      todosByDay: todos,
      checkinsByDay: checkinMap,
      goalsByDay: goals,
      focusSecondsByDay: seconds,
      focusSessionsByDay: sessions,
      focusSpans: spans,
    );
  }

  /// 本地零点。
  final DateTime today;

  /// 全部打卡（进行中的在前，再是已结束的）。
  final List<TodoHabitEntry> habits;

  /// 每件已完成待办的完成日（[TodoHabitRules.dayIndex]），从早到晚。
  final List<int> completionDays;

  /// 每笔打卡记录算在的日子，从早到晚。
  final List<int> checkinDays;

  /// 每段专注的结束日与秒数，按结束日从早到晚（累计专注里程碑按结束算）。
  final List<({int day, int seconds})> focusByEnd;

  /// 全部达成时刻，从早到晚。
  final List<TodoHabitMoment> moments;

  /// 按天（[TodoHabitRules.dayIndex]）归总：完成的待办件数、打卡记录笔数、
  /// 达成次数、专注秒数与段数。
  final Map<int, int> todosByDay;
  final Map<int, int> checkinsByDay;
  final Map<int, int> goalsByDay;
  final Map<int, int> focusSecondsByDay;
  final Map<int, int> focusSessionsByDay;

  /// 每段专注的开始时刻（本地）、归属逻辑日索引与秒数。
  final List<({DateTime start, int day, int seconds})> focusSpans;

  int get _todayKey => TodoHabitRules.dayIndex(today);

  bool _activeOn(int day) =>
      todosByDay.containsKey(day) ||
      checkinsByDay.containsKey(day) ||
      focusSessionsByDay.containsKey(day);

  /// 第一个有动静的日子；什么都还没有时为 null。
  DateTime? get firstDay {
    final keys = <int>[
      if (completionDays.isNotEmpty) completionDays.first,
      if (checkinDays.isNotEmpty) checkinDays.first,
      if (focusSessionsByDay.isNotEmpty)
        focusSessionsByDay.keys.reduce(math.min),
    ];
    return keys.isEmpty ? null : dayOf(keys.reduce(math.min));
  }

  bool get isEmpty => firstDay == null;

  /// [TodoHabitRules.dayIndex] 换回本地零点。
  static DateTime dayOf(int index) {
    final utc = DateTime.fromMillisecondsSinceEpoch(
      index * Duration.millisecondsPerDay,
      isUtc: true,
    );
    return DateTime(utc.year, utc.month, utc.day);
  }

  /// [from]–[to]（含）里的数字。
  TodoActivityTotals totalsBetween(DateTime from, DateTime to) {
    final a = TodoHabitRules.dayIndex(from);
    final b = TodoHabitRules.dayIndex(to);
    int sum(Map<int, int> map) {
      var total = 0;
      for (final MapEntry(:key, :value) in map.entries) {
        if (key >= a && key <= b) total += value;
      }
      return total;
    }

    final days = <int>{
      for (final map in <Map<int, int>>[
        todosByDay,
        checkinsByDay,
        focusSessionsByDay,
      ])
        for (final day in map.keys)
          if (day >= a && day <= b) day,
    };
    return TodoActivityTotals(
      todos: sum(todosByDay),
      focusSeconds: sum(focusSecondsByDay),
      focusSessions: sum(focusSessionsByDay),
      checkins: sum(checkinsByDay),
      goals: sum(goalsByDay),
      activeDays: days.length,
    );
  }

  /// 一个范围：本周（周一起）/ 本月 / 今年到今天，各自与上一段同样长的
  /// 日子比（上月、去年同一天不存在时取那个月最后一天）；“全部”从第一个
  /// 有动静的日子算起。
  TodoAchievementPeriod period(TodoAchievementRange range) {
    final y = today.year;
    final m = today.month;
    final d = today.day;
    int lastDay(int year, int month) => DateTime(year, month + 1, 0).day;
    final (
      DateTime from,
      DateTime? prevFrom,
      DateTime? prevTo,
    ) = switch (range) {
      TodoAchievementRange.week => () {
        final monday = TodoHabitRules.weekStart(today);
        return (
          monday,
          DateTime(monday.year, monday.month, monday.day - 7),
          DateTime(y, m, d - 7),
        );
      }(),
      TodoAchievementRange.month => (
        DateTime(y, m),
        DateTime(y, m - 1),
        DateTime(y, m - 1, math.min(d, lastDay(y, m - 1))),
      ),
      TodoAchievementRange.year => (
        DateTime(y),
        DateTime(y - 1),
        DateTime(y - 1, m, math.min(d, lastDay(y - 1, m))),
      ),
      TodoAchievementRange.all => (firstDay ?? today, null, null),
    };
    return TodoAchievementPeriod(
      range: range,
      from: from,
      to: today,
      totals: totalsBetween(from, today),
      previous: prevFrom == null || prevTo == null
          ? null
          : totalsBetween(prevFrom, prevTo),
    );
  }

  int _streak(bool Function(int day) has) {
    var cursor = has(_todayKey) ? _todayKey : _todayKey - 1;
    var count = 0;
    while (has(cursor)) {
      count++;
      cursor--;
    }
    return count;
  }

  /// 连续有动静的天数。
  int get activeStreak => _streak(_activeOn);

  /// 连续专注的天数。
  int get focusStreak => _streak(focusSessionsByDay.containsKey);

  /// 最近 [days] 天（含今天，从早到晚）每天专注的秒数。
  List<int> focusLastDays(int days) => <int>[
    for (var i = days - 1; i >= 0; i--) focusSecondsByDay[_todayKey - i] ?? 0,
  ];

  /// [from]–[to] 里专注最多的两小时（返回开始的钟点，0–22）；没有专注时为
  /// null。一段跨钟点的专注按分钟摊到各个钟点。
  int? peakFocusHour(DateTime from, DateTime to) {
    final a = TodoHabitRules.dayIndex(from);
    final b = TodoHabitRules.dayIndex(to);
    final hours = List<int>.filled(24, 0);
    var any = false;
    for (final span in focusSpans) {
      if (span.day < a || span.day > b || span.seconds <= 0) continue;
      any = true;
      var at = span.start;
      var left = span.seconds;
      while (left > 0) {
        final nextHour = DateTime(at.year, at.month, at.day, at.hour + 1);
        final chunk = math.min(left, nextHour.difference(at).inSeconds);
        hours[at.hour] += math.max(chunk, 1);
        left -= math.max(chunk, 1);
        at = nextHour;
      }
    }
    if (!any) return null;
    var best = 0;
    for (var h = 1; h < 23; h++) {
      if (hours[h] + hours[h + 1] > hours[best] + hours[best + 1]) best = h;
    }
    return best;
  }

  /// 热力图：从 [start]（本地零点）起 [days] 天每天做了几件事（完成的待办、
  /// 打卡记录与专注段数之和）；今天之后为 -1。
  List<int> activityCounts(DateTime start, int days) {
    final first = TodoHabitRules.dayIndex(start);
    return <int>[
      for (var day = first; day < first + days; day++)
        day > _todayKey
            ? -1
            : (todosByDay[day] ?? 0) +
                  (checkinsByDay[day] ?? 0) +
                  (focusSessionsByDay[day] ?? 0),
    ];
  }

  int get totalTodos => completionDays.length;
  int get totalCheckins => checkinDays.length;
  int get totalFocusSessions => focusSpans.length;
  int get totalFocusSeconds =>
      focusSpans.fold<int>(0, (int sum, span) => sum + span.seconds);

  /// 记过的打卡，记过的天数多的在前（“一路走来”）。
  List<TodoHabitEntry> get habitTotals => <TodoHabitEntry>[
    for (final entry in habits)
      if (entry.progress.activeDays > 0) entry,
  ]..sort((a, b) => b.progress.activeDays.compareTo(a.progress.activeDays));
}
