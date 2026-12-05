import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/todo_habit_stats.dart';
import 'package:node_diary/core/database/todo_habits.dart';

/// 打卡配置的容错编解码与进度口径：连续（今天没达成不算断、休息不打断、
/// 不要求的日子跳过）、“至多”、每周 N 天与按周累计的周连续、完成率、补记与
/// 休息的范围。
void main() {
  // 2026-12-04 是周五。
  final today = DateTime(2026, 12, 4);

  TodoHabitLog log(DateTime day, double value) =>
      TodoHabitLog(day: day, value: value, kind: TodoCheckinKind.log);

  TodoHabitLog rest(DateTime day) =>
      TodoHabitLog(day: day, value: 0, kind: TodoCheckinKind.rest);

  DateTime daysAgo(int n) => DateTime(today.year, today.month, today.day - n);

  group('配置', () {
    test('round-trips and keeps unknown keys', () {
      final habit = TodoHabit(
        kind: TodoHabitKind.amount,
        goal: 2000,
        unit: 'ml',
        schedule: TodoHabitSchedule.weekdays(<int>[5, 1, 3, 3]),
        presets: <double>[500, 250, 250, -1],
        colorKey: 'blue',
      );
      final decoded = TodoHabit.decode(habit.encode())!;
      expect(decoded, habit);
      expect(decoded.schedule.weekdays, <int>[1, 3, 5]);
      expect(decoded.presets, <double>[250, 500]);

      final raw = jsonEncode(<String, Object?>{
        ...habit.toJson(),
        'future': <String, Object?>{'x': 1},
      });
      final edited = TodoHabit.decode(raw)!.copyWith(goal: 1500);
      expect(jsonDecode(edited.encode())['future'], <String, Object?>{'x': 1});
    });

    test('tolerates bad values and normalizes by kind', () {
      expect(TodoHabit.decode(null), isNull);
      final broken = TodoHabit.decode('not json')!;
      expect(broken.kind, TodoHabitKind.check);
      expect(broken.goal, 1);
      final odd = TodoHabit.decode(
        '{"kind":"nope","goal":"x","mode":"atMost","schedule":{"kind":"?"}}',
      )!;
      expect(odd.kind, TodoHabitKind.check);
      expect(odd.mode, TodoHabitGoalMode.atLeast, reason: '打勾没有“至多”');
      expect(odd.schedule, const TodoHabitSchedule.daily());
      expect(
        TodoHabit(kind: TodoHabitKind.duration, goal: 9999).goal,
        TodoHabitRules.maxDurationGoal,
      );
      expect(TodoHabit(kind: TodoHabitKind.check, goal: 2.6).goal, 3);
      expect(
        TodoHabit(
          kind: TodoHabitKind.amount,
          goal: 5,
          period: TodoHabitPeriod.week,
          schedule: TodoHabitSchedule.timesPerWeek(3),
        ).schedule,
        const TodoHabitSchedule.daily(),
        reason: '按周累计不分哪几天',
      );
      expect(
        TodoHabitSchedule.weekdays(<int>[1, 2, 3, 4, 5, 6, 7]),
        const TodoHabitSchedule.daily(),
      );
    });
  });

  group('按天', () {
    final water = TodoHabit(kind: TodoHabitKind.amount, goal: 2000);

    test('today pending does not break the streak; a missed day does', () {
      final progress = TodoHabitProgress.build(
        habit: water,
        start: daysAgo(10),
        logs: <TodoHabitLog>[
          log(daysAgo(6), 2000),
          // 5 天前没达成：断在这里。
          log(daysAgo(5), 1500),
          log(daysAgo(4), 2100),
          log(daysAgo(3), 1000),
          log(daysAgo(3), 1000),
          log(daysAgo(2), 2500),
          log(daysAgo(1), 2000),
          log(today, 500),
        ],
        today: today,
      );
      expect(progress.currentStreak, 4);
      expect(progress.bestStreak, 4);
      expect(progress.valueOn(daysAgo(3)), 2000);
      expect(progress.current.value, 500);
      expect(progress.current.fraction, 0.25);
      expect(progress.current.reached, isFalse);
      expect(progress.activeDays, 7);
      expect(progress.bestDay!.value, 2500);
      expect(progress.totalValue, 12600);
      // 成就的“连续 N 天”：第一次数到 N 的那天。
      expect(progress.dayStreakReachedOn(1), daysAgo(6));
      expect(progress.dayStreakReachedOn(4), daysAgo(1));
      expect(progress.dayStreakReachedOn(5), isNull, reason: '还没数到');
      expect(progress.dayStreakReachedOn(0), isNull);
    });

    test('rest days and unscheduled days are skipped', () {
      final weekdays = water.copyWith(
        schedule: TodoHabitSchedule.weekdays(<int>[1, 2, 3, 4, 5]),
      );
      final progress = TodoHabitProgress.build(
        habit: weekdays,
        // 11-23 周一。
        start: DateTime(2026, 11, 23),
        logs: <TodoHabitLog>[
          for (final day in <int>[23, 24, 25, 26, 27])
            log(DateTime(2026, 11, day), 2000),
          // 周末没记、11-30 周一请了休息。
          rest(DateTime(2026, 11, 30)),
          log(DateTime(2026, 12, 1), 2000),
          log(DateTime(2026, 12, 2), 2000),
          log(DateTime(2026, 12, 3), 2000),
          log(today, 2000),
        ],
        today: today,
      );
      expect(progress.currentStreak, 9);
      expect(progress.current.reached, isTrue);
      expect(
        progress.completionRate(DateTime(2026, 11, 23), today),
        1,
        reason: '休息日不进分母',
      );
      expect(
        progress.dayStreakReachedOn(7),
        DateTime(2026, 12, 2),
        reason: '周末与休息日跳过、不打断',
      );
    });

    test('at most: staying under counts, going over breaks', () {
      final coffee = TodoHabit(
        kind: TodoHabitKind.amount,
        goal: 1,
        unit: 'cup',
        mode: TodoHabitGoalMode.atMost,
      );
      final progress = TodoHabitProgress.build(
        habit: coffee,
        start: daysAgo(4),
        logs: <TodoHabitLog>[log(daysAgo(3), 2), log(daysAgo(1), 1)],
        today: today,
      );
      expect(progress.metOn(daysAgo(2)), isTrue, reason: '没记也算没超过');
      expect(progress.currentStreak, 3);
      expect(progress.bestStreak, 3);
      expect(progress.current.over, isFalse);
      expect(progress.completionRate(daysAgo(4), today), 4 / 5);
    });

    test(
      'ended habits stop counting after their end day while keeping history',
      () {
        final coffee = TodoHabit(
          kind: TodoHabitKind.amount,
          goal: 1,
          unit: 'cup',
          mode: TodoHabitGoalMode.atMost,
        );
        final shortEnded = TodoHabitProgress.build(
          habit: coffee,
          start: DateTime(2026, 12, 1),
          logs: const <TodoHabitLog>[],
          today: DateTime(2026, 12, 10),
          end: DateTime(2026, 12, 3),
        );
        expect(shortEnded.metOn(DateTime(2026, 12, 3)), isTrue);
        expect(shortEnded.metOn(DateTime(2026, 12, 4)), isFalse);
        expect(shortEnded.currentStreak, 3);
        expect(shortEnded.bestStreak, 3);
        expect(shortEnded.dayStreakReachedOn(7), isNull);

        final longEnded = TodoHabitProgress.build(
          habit: coffee,
          start: DateTime(2026, 11, 1),
          logs: const <TodoHabitLog>[],
          today: DateTime(2026, 12, 10),
          end: DateTime(2026, 11, 10),
        );
        expect(longEnded.bestStreak, 10);
        expect(longEnded.dayStreakReachedOn(7), DateTime(2026, 11, 7));
        expect(longEnded.dayStreakReachedOn(30), isNull);

        // 时钟回拨导致结束日晚于今天时，统计终点仍被夹到今天。
        final futureEnd = TodoHabitProgress.build(
          habit: coffee,
          start: DateTime(2026, 12, 1),
          logs: const <TodoHabitLog>[],
          today: DateTime(2026, 12, 3),
          end: DateTime(2026, 12, 20),
        );
        expect(futureEnd.until, DateTime(2026, 12, 3));
        expect(futureEnd.bestStreak, 3);
      },
    );

    test(
      'a rest day never counts as met even if logs reach the goal or at-most is 0',
      () {
        final atLeastProgress = TodoHabitProgress.build(
          habit: water,
          start: DateTime(2026, 12, 1),
          logs: <TodoHabitLog>[
            log(DateTime(2026, 12, 1), 2000),
            rest(DateTime(2026, 12, 2)),
            log(DateTime(2026, 12, 2), 2000),
            log(DateTime(2026, 12, 3), 2000),
          ],
          today: DateTime(2026, 12, 3),
        );
        expect(atLeastProgress.metOn(DateTime(2026, 12, 2)), isFalse);
        expect(atLeastProgress.currentStreak, 2, reason: '休息日跳过，不计入连续');
        expect(atLeastProgress.bestStreak, 2);
        expect(
          atLeastProgress.completionRate(
            DateTime(2026, 12, 1),
            DateTime(2026, 12, 3),
          ),
          1,
        );

        final coffee = TodoHabit(
          kind: TodoHabitKind.amount,
          goal: 1,
          unit: 'cup',
          mode: TodoHabitGoalMode.atMost,
        );
        final atMostProgress = TodoHabitProgress.build(
          habit: coffee,
          start: DateTime(2026, 12, 1),
          logs: <TodoHabitLog>[rest(DateTime(2026, 12, 2))],
          today: DateTime(2026, 12, 3),
        );
        expect(atMostProgress.metOn(DateTime(2026, 12, 2)), isFalse);
        expect(atMostProgress.currentStreak, 2);
        expect(atMostProgress.bestStreak, 2);
      },
    );

    test('backfill window and monthly rest limit', () {
      expect(TodoHabitRules.canLogOn(today, today), isTrue);
      expect(TodoHabitRules.canLogOn(daysAgo(7), today), isTrue);
      expect(TodoHabitRules.canLogOn(daysAgo(8), today), isFalse);
      expect(TodoHabitRules.canLogOn(daysAgo(-1), today), isFalse);

      final progress = TodoHabitProgress.build(
        habit: water,
        start: DateTime(2026, 11, 1),
        logs: <TodoHabitLog>[
          rest(DateTime(2026, 12, 1)),
          rest(DateTime(2026, 12, 2)),
          rest(DateTime(2026, 12, 3)),
          log(today, 2000),
        ],
        today: today,
      );
      expect(progress.canRestOn(today), isFalse, reason: '今天已达成');
      expect(progress.canRestOn(DateTime(2026, 11, 30)), isTrue);
      final full = TodoHabitProgress.build(
        habit: water,
        start: DateTime(2026, 11, 1),
        logs: <TodoHabitLog>[
          for (final day in <int>[1, 2, 3]) rest(DateTime(2026, 12, day)),
          rest(DateTime(2026, 11, 28)),
        ],
        today: DateTime(2026, 12, 5),
      );
      expect(full.restDaysInMonth(today), 3);
      expect(full.canRestOn(DateTime(2026, 12, 4)), isTrue);
      final over = TodoHabitProgress.build(
        habit: water,
        start: DateTime(2026, 11, 1),
        logs: <TodoHabitLog>[
          for (final day in <int>[1, 2, 3, 4]) rest(DateTime(2026, 12, day)),
        ],
        today: DateTime(2026, 12, 5),
      );
      expect(over.canRestOn(DateTime(2026, 12, 5)), isFalse, reason: '每月 4 天');
      expect(
        TodoHabitProgress.build(
          habit: water.copyWith(schedule: TodoHabitSchedule.timesPerWeek(3)),
          start: daysAgo(3),
          logs: const <TodoHabitLog>[],
          today: today,
        ).canRestOn(today),
        isFalse,
        reason: '每周 N 天本来就能空几天',
      );
    });
  });

  group('按周', () {
    test('times per week counts weeks; this week pending does not break', () {
      final run = TodoHabit(
        kind: TodoHabitKind.amount,
        goal: 3,
        unit: 'km',
        schedule: TodoHabitSchedule.timesPerWeek(2),
      );
      final progress = TodoHabitProgress.build(
        habit: run,
        // 11-12 周四：起始那一周只剩几天，没达成不算断。
        start: DateTime(2026, 11, 12),
        logs: <TodoHabitLog>[
          log(DateTime(2026, 11, 16), 3),
          log(DateTime(2026, 11, 18), 5),
          log(DateTime(2026, 11, 23), 3),
          log(DateTime(2026, 11, 26), 3.2),
          log(DateTime(2026, 12, 1), 4),
        ],
        today: today,
      );
      expect(progress.streakUnit, TodoHabitStreakUnit.week);
      expect(progress.currentStreak, 2);
      expect(progress.bestStreak, 2);
      expect(
        progress.dayStreakReachedOn(1),
        isNull,
        reason: '按周数连续的不算“连续 N 天”',
      );
      expect(progress.weekMet(today), isFalse);
      expect(
        progress.completionRate(DateTime(2026, 11, 12), today),
        1,
        reason: '起始那一周与本周没达成都不算',
      );
    });

    test('weekly total adds up the whole week', () {
      final read = TodoHabit(
        kind: TodoHabitKind.duration,
        goal: 300,
        period: TodoHabitPeriod.week,
      );
      final progress = TodoHabitProgress.build(
        habit: read,
        start: DateTime(2026, 11, 23),
        logs: <TodoHabitLog>[
          log(DateTime(2026, 11, 24), 200),
          log(DateTime(2026, 11, 29), 120),
          log(DateTime(2026, 11, 30), 90),
          log(today, 60),
        ],
        today: today,
      );
      expect(progress.weekValue(DateTime(2026, 11, 25)), 320);
      expect(progress.current.value, 150);
      expect(progress.current.fraction, 0.5);
      expect(progress.currentStreak, 1);
      expect(progress.metOn(today), isTrue, reason: '按周累计时那天记过就算');
    });

    test(
      'ended weekly at-most habits stop accumulating after their end week',
      () {
        final coffee = TodoHabit(
          kind: TodoHabitKind.amount,
          goal: 5,
          unit: 'cup',
          mode: TodoHabitGoalMode.atMost,
          period: TodoHabitPeriod.week,
        );
        final progress = TodoHabitProgress.build(
          habit: coffee,
          start: DateTime(2026, 11, 23),
          logs: const <TodoHabitLog>[],
          today: DateTime(2026, 12, 20),
          end: DateTime(2026, 12, 3),
        );
        expect(progress.weekMet(DateTime(2026, 11, 30)), isTrue);
        expect(progress.weekMet(DateTime(2026, 12, 7)), isFalse);
        expect(progress.currentStreak, 2);
        expect(progress.bestStreak, 2);
      },
    );
  });
}
