import 'package:meta/meta.dart';

/// 按天的目标落在哪些天。
enum TodoHabitScheduleKind {
  /// 每天。
  daily,

  /// 每周固定的几天（周一到周日的子集）。
  weekdays,

  /// 每周任意 N 天。
  timesPerWeek,
}

/// 按天的目标落在哪些天（按周累计的打卡总是 [TodoHabitSchedule.daily]）。
@immutable
class TodoHabitSchedule {
  const TodoHabitSchedule.daily()
    : kind = TodoHabitScheduleKind.daily,
      weekdays = const <int>[],
      times = 7;

  /// [days] 为 `DateTime.monday`–`DateTime.sunday`；去重排序，空或全选时为
  /// 每天。
  factory TodoHabitSchedule.weekdays(Iterable<int> days) {
    final set = <int>{
      for (final day in days)
        if (day >= DateTime.monday && day <= DateTime.sunday) day,
    };
    if (set.isEmpty || set.length == 7) return const TodoHabitSchedule.daily();
    return TodoHabitSchedule._(
      TodoHabitScheduleKind.weekdays,
      List<int>.unmodifiable(set.toList()..sort()),
      set.length,
    );
  }

  /// 每周任意 [times] 天（1–6；7 即每天）。
  factory TodoHabitSchedule.timesPerWeek(int times) {
    if (times >= 7) return const TodoHabitSchedule.daily();
    return TodoHabitSchedule._(
      TodoHabitScheduleKind.timesPerWeek,
      const <int>[],
      times < 1 ? 1 : times,
    );
  }

  const TodoHabitSchedule._(this.kind, this.weekdays, this.times);

  final TodoHabitScheduleKind kind;

  /// [TodoHabitScheduleKind.weekdays] 的那几天（升序）。
  final List<int> weekdays;

  /// 每周要达成的天数。
  final int times;

  /// [day] 是不是“要打卡的日子”：每天与每周 N 天的每一天都可以算，固定几天
  /// 的只有那几天。不是的日子照样可以记，只是不要求、不打断连续。
  bool isScheduledOn(DateTime day) =>
      kind != TodoHabitScheduleKind.weekdays || weekdays.contains(day.weekday);

  Map<String, Object?> toJson() => <String, Object?>{
    'kind': kind.name,
    if (kind == TodoHabitScheduleKind.weekdays) 'days': weekdays,
    if (kind == TodoHabitScheduleKind.timesPerWeek) 'times': times,
  };

  static TodoHabitSchedule fromJson(Object? raw) {
    if (raw is! Map) return const TodoHabitSchedule.daily();
    switch (raw['kind']) {
      case 'weekdays':
        final days = raw['days'];
        return TodoHabitSchedule.weekdays(<int>[
          if (days is List)
            for (final day in days)
              if (day is int) day,
        ]);
      case 'timesPerWeek':
        final times = raw['times'];
        return times is int
            ? TodoHabitSchedule.timesPerWeek(times)
            : const TodoHabitSchedule.daily();
      default:
        return const TodoHabitSchedule.daily();
    }
  }

  @override
  bool operator ==(Object other) =>
      other is TodoHabitSchedule &&
      other.kind == kind &&
      other.times == times &&
      _sameInts(other.weekdays, weekdays);

  @override
  int get hashCode => Object.hash(kind, times, Object.hashAll(weekdays));
}

bool _sameInts(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
