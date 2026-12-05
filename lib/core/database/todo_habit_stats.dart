/// 一个打卡的进度与坚持统计（纯函数，无 IO）。
///
/// 输入：打卡配置、起始日（新建那天；有更早的补记时取最早一条）、全部记录与
/// 本地今天；输出：每天的累计、是否达成、连续与最长连续、完成率。不另存任何
/// 统计，界面每次按记录现算（与待办回顾同一做法）。
///
/// 口径：
/// - 按天的打卡：“至少”累计到目标算达成；“至多”没超过算达成（没记也算），
///   今天还没达成的不算断；
/// - 连续：固定日子的（每天 / 每周固定几天）按天数，不要求的日子跳过、休息日
///   不打断也不计数；每周任意 N 天与按周累计的按周数，一周达成才计一周，
///   本周还没达成的不算断，起始那一周没达成也不算断（可能只剩几天）；
/// - 完成率：按天的为达成的要求日 / 要求日（扣掉休息日，今天没达成的不算
///   进分母）；按周的为达成的周 / 周数（本周与起始那一周同理）。
library;

import 'package:meta/meta.dart';

import 'todo_habits.dart';

/// 一条打卡记录（统计用的最小形态，由 `TodoCheckinRow` 映射而来）。
@immutable
class TodoHabitLog {
  const TodoHabitLog({
    required this.day,
    required this.value,
    required this.kind,
  });

  /// 这条记录算在哪天（本地零点）。
  final DateTime day;
  final double value;
  final TodoCheckinKind kind;
}

/// 一天的累计。
@immutable
class TodoHabitDayTotal {
  const TodoHabitDayTotal({this.value = 0, this.count = 0, this.rest = false});

  static const TodoHabitDayTotal empty = TodoHabitDayTotal();

  final double value;

  /// 记了几次（不含休息）。
  final int count;
  final bool rest;
}

/// 连续是按天还是按周数的。
enum TodoHabitStreakUnit { day, week }

class TodoHabitProgress {
  TodoHabitProgress._(
    this.habit,
    this.start,
    this.today,
    this.until,
    this._days,
  );

  factory TodoHabitProgress.build({
    required TodoHabit habit,
    required DateTime start,
    required Iterable<TodoHabitLog> logs,
    required DateTime today,
    DateTime? end,
  }) {
    final sums = <int, ({double value, int count, bool rest})>{};
    var first = TodoHabitRules.dayIndex(start);
    for (final log in logs) {
      final index = TodoHabitRules.dayIndex(log.day);
      if (index < first) first = index;
      final prev = sums[index] ?? (value: 0.0, count: 0, rest: false);
      sums[index] = log.kind == TodoCheckinKind.rest
          ? (value: prev.value, count: prev.count, rest: true)
          : (
              value: prev.value + log.value,
              count: prev.count + 1,
              rest: prev.rest,
            );
    }
    final todayDay = DateTime(today.year, today.month, today.day);
    final endDay = end == null ? null : DateTime(end.year, end.month, end.day);
    final until = endDay != null && !_after(endDay, todayDay)
        ? endDay
        : todayDay;
    return TodoHabitProgress._(
      habit,
      _dayOfIndex(first),
      todayDay,
      until,
      <int, TodoHabitDayTotal>{
        for (final entry in sums.entries)
          entry.key: TodoHabitDayTotal(
            value: TodoHabitRules.roundValue(entry.value.value),
            count: entry.value.count,
            rest: entry.value.rest,
          ),
      },
    );
  }

  final TodoHabit habit;

  /// 统计的第一天（本地零点）。
  final DateTime start;
  final DateTime today;

  /// 统计的最后一天（本地零点）：进行中时等于 [today]，已结束时截断到结束日，
  /// 避免已结束的“至多”打卡在结束后的空白日继续累计达成与连续天数。
  final DateTime until;
  final Map<int, TodoHabitDayTotal> _days;

  TodoHabitStreakUnit get streakUnit =>
      habit.period == TodoHabitPeriod.week ||
          habit.schedule.kind == TodoHabitScheduleKind.timesPerWeek
      ? TodoHabitStreakUnit.week
      : TodoHabitStreakUnit.day;

  TodoHabitDayTotal dayTotal(DateTime day) =>
      _days[TodoHabitRules.dayIndex(day)] ?? TodoHabitDayTotal.empty;

  double valueOn(DateTime day) => dayTotal(day).value;

  /// 一周（[day] 所在的周一到周日）的累计量。
  double weekValue(DateTime day) {
    final monday = TodoHabitRules.dayIndex(TodoHabitRules.weekStart(day));
    var sum = 0.0;
    for (var i = monday; i < monday + 7; i++) {
      sum += _days[i]?.value ?? 0;
    }
    return TodoHabitRules.roundValue(sum);
  }

  /// 按天的目标在 [day] 是否达成（按周累计的打卡：那天记过就算；休息日不算达成）。
  bool metOn(DateTime day) {
    final index = TodoHabitRules.dayIndex(day);
    if (index < TodoHabitRules.dayIndex(start) || _after(day, until)) {
      return false;
    }
    final total = _days[index] ?? TodoHabitDayTotal.empty;
    if (total.rest) return false;
    final goal = habit.dailyGoal;
    if (goal == null) return total.count > 0;
    return habit.atLeast ? total.value >= goal : total.value <= goal;
  }

  /// 一周是否达成：按周累计看累计量；每周 N 天看达成的天数；固定日子的看
  /// 要求日是否都达成或休息。
  bool weekMet(DateTime day) {
    final monday = TodoHabitRules.weekStart(day);
    if (_after(monday, until)) return false;
    if (habit.period == TodoHabitPeriod.week) {
      if (_after(TodoHabitRules.weekStart(start), monday)) return false;
      final value = weekValue(monday);
      return habit.atLeast ? value >= habit.goal : value <= habit.goal;
    }
    var met = 0;
    for (var i = 0; i < 7; i++) {
      final date = _plusDays(monday, i);
      if (!dayTotal(date).rest && metOn(date)) met++;
    }
    return met >= habit.schedule.times;
  }

  /// 今天（按周时为本周）的量、目标与比例。“至多”的比例是用掉的份额。
  ({double value, double goal, double fraction, bool reached, bool over})
  get current {
    final value = habit.period == TodoHabitPeriod.week
        ? weekValue(today)
        : valueOn(today);
    final goal = habit.goal;
    final fraction = goal <= 0 ? 0.0 : (value / goal).clamp(0.0, 1.0);
    return (
      value: value,
      goal: goal,
      fraction: fraction,
      reached: habit.atLeast ? value >= goal : false,
      over: !habit.atLeast && value > goal,
    );
  }

  /// 当前连续（按 [streakUnit] 计）：今天 / 本周还没达成的不算断。
  int get currentStreak => streakUnit == TodoHabitStreakUnit.day
      ? _currentDayStreak()
      : _currentWeekStreak();

  /// 最长连续。
  int get bestStreak => streakUnit == TodoHabitStreakUnit.day
      ? _bestDayStreak()
      : _bestWeekStreak();

  /// 按天连续第一次数到 [days] 天的那一天（成就的“连续 N 天”里程碑）；与
  /// [bestStreak] 同一口径（不要求的日子与休息跳过）。按周数连续的打卡与
  /// 还没数到的为 null。
  DateTime? dayStreakReachedOn(int days) {
    if (streakUnit != TodoHabitStreakUnit.day || days <= 0) return null;
    var run = 0;
    for (var day = start; !_after(day, until); day = _plusDays(day, 1)) {
      final step = _dayStep(day);
      if (step == null) continue;
      if (step) {
        if (++run >= days) return day;
      } else {
        run = 0;
      }
    }
    return null;
  }

  /// 全部记录的累计量（打勾为次数，计时为分钟）。
  double get totalValue {
    var sum = 0.0;
    for (final total in _days.values) {
      sum += total.value;
    }
    return TodoHabitRules.roundValue(sum);
  }

  /// 记过的天数（不含只请了休息的日子）。
  int get activeDays => _days.values.where((day) => day.count > 0).length;

  /// 一天记得最多的量与那天；没有记录时为 null。
  ({DateTime day, double value})? get bestDay {
    ({DateTime day, double value})? best;
    for (final entry in _days.entries) {
      if (entry.value.count == 0) continue;
      if (best == null || entry.value.value > best.value) {
        best = (day: _dayOfIndex(entry.key), value: entry.value.value);
      }
    }
    return best;
  }

  /// [day] 所在自然月请了几天休息。
  int restDaysInMonth(DateTime day) {
    var count = 0;
    for (final entry in _days.entries) {
      if (!entry.value.rest) continue;
      final date = _dayOfIndex(entry.key);
      if (date.year == day.year && date.month == day.month) count++;
    }
    return count;
  }

  /// [day] 能不能请休息：允许休息的打卡、要求的日子、还没达成也没请过、
  /// 在可补记的范围里、这个月还有名额。
  bool canRestOn(DateTime day) {
    if (!habit.allowsRestDays || !habit.schedule.isScheduledOn(day)) {
      return false;
    }
    if (!TodoHabitRules.canLogOn(day, today)) return false;
    final total = dayTotal(day);
    if (total.rest || metOn(day)) return false;
    return restDaysInMonth(day) < TodoHabitRules.maxRestDaysPerMonth;
  }

  /// [from]–[to]（含）的完成率（0–1）；范围里还没有要求的日子 / 周时为 null。
  double? completionRate(DateTime from, DateTime to) {
    final first = _later(from, start);
    final last = _after(to, until) ? until : to;
    if (_after(first, last)) return null;
    var done = 0;
    var due = 0;
    if (streakUnit == TodoHabitStreakUnit.week) {
      for (
        var monday = TodoHabitRules.weekStart(first);
        !_after(monday, last);
        monday = _plusDays(monday, 7)
      ) {
        final met = weekMet(monday);
        // 本周还没过完、起始那一周可能只剩几天：没达成都不算没完成。
        if (!met && (_sameWeek(monday, until) || _sameWeek(monday, start))) {
          continue;
        }
        due++;
        if (met) done++;
      }
    } else {
      for (var day = first; !_after(day, last); day = _plusDays(day, 1)) {
        if (!habit.schedule.isScheduledOn(day) || dayTotal(day).rest) continue;
        final met = metOn(day);
        if (!met && _sameDay(day, until)) continue;
        due++;
        if (met) done++;
      }
    }
    return due == 0 ? null : done / due;
  }

  int _currentDayStreak() {
    var count = 0;
    for (var day = until; !_after(start, day); day = _plusDays(day, -1)) {
      final step = _dayStep(day);
      if (step == null) continue;
      if (!step) {
        if (_sameDay(day, until)) continue;
        break;
      }
      count++;
    }
    return count;
  }

  int _bestDayStreak() {
    var best = 0;
    var run = 0;
    for (var day = start; !_after(day, until); day = _plusDays(day, 1)) {
      final step = _dayStep(day);
      if (step == null) continue;
      if (step) {
        run++;
        if (run > best) best = run;
      } else if (!_sameDay(day, until)) {
        run = 0;
      }
    }
    return best;
  }

  /// 按天连续的一步：达成为 true，没达成为 false，不要求或休息为 null
  /// （跳过，不计数也不打断）。
  bool? _dayStep(DateTime day) {
    if (!habit.schedule.isScheduledOn(day) || dayTotal(day).rest) return null;
    if (metOn(day)) return true;
    return false;
  }

  int _currentWeekStreak() {
    var count = 0;
    final firstWeek = TodoHabitRules.weekStart(start);
    for (
      var monday = TodoHabitRules.weekStart(until);
      !_after(firstWeek, monday);
      monday = _plusDays(monday, -7)
    ) {
      if (weekMet(monday)) {
        count++;
      } else if (!_sameWeek(monday, until) && !_sameDay(monday, firstWeek)) {
        break;
      }
    }
    return count;
  }

  int _bestWeekStreak() {
    var best = 0;
    var run = 0;
    final firstWeek = TodoHabitRules.weekStart(start);
    for (
      var monday = firstWeek;
      !_after(monday, until);
      monday = _plusDays(monday, 7)
    ) {
      if (weekMet(monday)) {
        run++;
        if (run > best) best = run;
      } else if (!_sameWeek(monday, until) && !_sameDay(monday, firstWeek)) {
        run = 0;
      }
    }
    return best;
  }
}

DateTime _dayOfIndex(int index) {
  final utc = DateTime.fromMillisecondsSinceEpoch(
    index * Duration.millisecondsPerDay,
    isUtc: true,
  );
  return DateTime(utc.year, utc.month, utc.day);
}

DateTime _plusDays(DateTime day, int days) =>
    DateTime(day.year, day.month, day.day + days);

bool _after(DateTime a, DateTime b) =>
    TodoHabitRules.dayIndex(a) > TodoHabitRules.dayIndex(b);

DateTime _later(DateTime a, DateTime b) {
  final day = _after(a, b) ? a : b;
  return DateTime(day.year, day.month, day.day);
}

bool _sameDay(DateTime a, DateTime b) =>
    TodoHabitRules.dayIndex(a) == TodoHabitRules.dayIndex(b);

bool _sameWeek(DateTime a, DateTime b) =>
    _sameDay(TodoHabitRules.weekStart(a), TodoHabitRules.weekStart(b));
