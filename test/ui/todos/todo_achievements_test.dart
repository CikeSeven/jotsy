import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/ui/todos/viewmodels/todo_achievement_bests.dart';
import 'package:node_diary/ui/todos/viewmodels/todo_achievements.dart';
import 'package:node_diary/ui/todos/viewmodels/todo_habit_board.dart';
import 'package:node_diary/ui/todos/viewmodels/todo_habit_calendar.dart';
import 'package:node_diary/ui/todos/viewmodels/todo_milestones.dart';

/// 成就的口径：范围里的数字与上一段的对比、连续天数、专注最多的两小时、
/// 热力图计数、个人最佳，以及里程碑的解锁日（专注计时关着时不列专注）。

// 2026-12-04 是周五；本周从 11-30 周一起。
final _today = DateTime(2026, 12, 4);

TodoRow _habitRow(
  String id,
  TodoHabit habit, {
  DateTime? created,
  DateTime? completedAt,
}) => TodoRow(
  id: 0,
  todoId: id,
  title: id,
  note: '',
  priority: 0,
  reminders: '[]',
  steps: '[]',
  sortOrder: 0,
  metadata: '{}',
  habit: habit.encode(),
  completedAt: completedAt,
  createdAt: created ?? DateTime(2026, 11, 1),
  updatedAt: DateTime(2026, 11, 1),
);

var _seq = 0;

TodoCheckinRow _log(
  String id,
  DateTime day,
  double value, {
  DateTime? at,
  String kind = 'log',
}) => TodoCheckinRow(
  id: 0,
  checkinId: 'c${_seq++}',
  todoId: id,
  day: formatAnniversaryDate(day),
  value: value,
  kind: kind,
  metadata: '{}',
  createdAt: at ?? DateTime(day.year, day.month, day.day, 12),
);

TodoFocusRow _focus(DateTime start, int seconds) => TodoFocusRow(
  id: 0,
  sessionId: 'f${_seq++}',
  startedAt: start,
  endedAt: start.add(Duration(seconds: seconds)),
  plannedSeconds: seconds,
  focusedSeconds: seconds,
  outcome: 'completed',
  metadata: '{}',
);

TodoAchievements _build({
  List<TodoRow> habits = const <TodoRow>[],
  List<TodoCheckinRow> checkins = const <TodoCheckinRow>[],
  List<DateTime> completions = const <DateTime>[],
  List<TodoFocusRow> focus = const <TodoFocusRow>[],
  DateTime? today,
}) {
  final day = today ?? _today;
  return TodoAchievements.build(
    board: TodoHabitBoard.build(habits: habits, checkins: checkins, today: day),
    checkins: checkins,
    moments: TodoHabitCalendarIndex.build(
      habits: habits,
      checkins: checkins,
    ).allMoments,
    completions: completions,
    focus: focus,
    today: day,
  );
}

void main() {
  final water = TodoHabit(kind: TodoHabitKind.amount, goal: 2000, unit: 'ml');

  TodoAchievements sample() => _build(
    habits: <TodoRow>[_habitRow('water', water)],
    checkins: <TodoCheckinRow>[
      _log('water', DateTime(2026, 12, 3), 2000),
      _log('water', _today, 500),
    ],
    completions: <DateTime>[
      DateTime(2026, 11, 25, 9),
      DateTime(2026, 11, 26, 8),
      DateTime(2026, 12, 2, 9),
      DateTime(2026, 12, 4, 10),
    ],
    focus: <TodoFocusRow>[
      _focus(DateTime(2026, 12, 1, 14), 1500),
      _focus(DateTime(2026, 12, 4, 9, 30), 3000),
    ],
  );

  group('范围', () {
    test('this week adds up each kind and compares with last week', () {
      final week = sample().period(TodoAchievementRange.week);
      expect(week.from, DateTime(2026, 11, 30));
      expect(week.to, _today);
      final now = week.totals;
      expect(now.todos, 2);
      expect(now.checkins, 2);
      expect(now.goals, 1, reason: '12-03 喝够了 2000 ml');
      expect(now.focusSeconds, 4500);
      expect(now.focusSessions, 2);
      expect(now.activeDays, 4, reason: '12-01 专注、12-02 待办、12-03 打卡、今天');
      // 上一段为上周一到上周五：11-25、11-26 各完成一件。
      expect(week.previous!.todos, 2);
      expect(week.previous!.activeDays, 2);
    });

    test('month and year compare with the same span; all has no previous', () {
      final data = sample();
      final month = data.period(TodoAchievementRange.month);
      expect(month.from, DateTime(2026, 12));
      expect(month.totals.todos, 2);
      expect(month.previous!.todos, 0, reason: '11-01 到 11-04 什么都没有');
      final year = data.period(TodoAchievementRange.year);
      expect(year.totals.todos, 4);
      expect(year.previous!.activeDays, 0);
      final all = data.period(TodoAchievementRange.all);
      expect(all.from, DateTime(2026, 11, 25), reason: '从第一个有动静的日子算起');
      expect(all.previous, isNull);
    });

    test('a month clamps last month to its length', () {
      final data = _build(
        completions: <DateTime>[
          DateTime(2027, 2, 27),
          DateTime(2027, 3, 2),
          DateTime(2027, 3, 30),
        ],
        today: DateTime(2027, 3, 31),
      );
      final month = data.period(TodoAchievementRange.month);
      expect(month.totals.todos, 2);
      // 2 月只有 28 天：上一段为 2-1 到 2-28，不越到 3 月。
      expect(month.previous!.todos, 1);
    });
  });

  group('连续与专注', () {
    test(
      'streaks count back from today, or from yesterday if today is empty',
      () {
        final data = sample();
        expect(data.activeStreak, 4);
        expect(data.focusStreak, 1);
        final tomorrow = _build(
          completions: <DateTime>[DateTime(2026, 12, 3), DateTime(2026, 12, 4)],
          today: DateTime(2026, 12, 5),
        );
        expect(tomorrow.activeStreak, 2, reason: '今天还没有不算断');
        final gap = _build(
          completions: <DateTime>[DateTime(2026, 12, 2)],
          today: DateTime(2026, 12, 4),
        );
        expect(gap.activeStreak, 0);
      },
    );

    test('focus bars, peak window and heatmap counts', () {
      final data = sample();
      expect(data.focusLastDays(7), <int>[0, 0, 0, 1500, 0, 0, 3000]);
      // 9:30 起 50 分钟：9 点 30 分钟、10 点 20 分钟，比 14 点那 25 分钟多。
      final week = data.period(TodoAchievementRange.week);
      expect(data.peakFocusHour(week.from, week.to), 9);
      expect(data.activityCounts(DateTime(2026, 12, 3), 3), <int>[
        1,
        3,
        -1,
      ], reason: '今天：一件待办 + 一笔打卡 + 一段专注；明天不画');
      expect(data.totalFocusSeconds, 4500);
      expect(data.habitTotals.single.row.todoId, 'water');
    });

    test('nothing recorded yet', () {
      final data = _build();
      expect(data.isEmpty, isTrue);
      expect(data.firstDay, isNull);
      expect(data.period(TodoAchievementRange.all).from, _today);
      expect(data.activeStreak, 0);
      expect(data.peakFocusHour(DateTime(2026), _today), isNull);
      expect(TodoAchievementBests.of(data).isEmpty, isTrue);
    });
  });

  test('personal bests pick the top day of each kind', () {
    final bests = TodoAchievementBests.of(sample());
    expect(bests.focusDay!.day, _today);
    expect(bests.focusDay!.seconds, 3000);
    expect(bests.todoDay!.count, 1);
    expect(bests.habitDay!.value, 2000);
    expect(bests.habitDay!.day, DateTime(2026, 12, 3));
  });

  group('里程碑', () {
    test('unlock days come from the records', () {
      final checkins = <TodoCheckinRow>[
        // 11-20 到 11-26 连续 7 天喝够，11-27 没喝够。
        for (var d = 20; d <= 26; d++)
          _log('water', DateTime(2026, 11, d), 2000),
        _log('water', DateTime(2026, 11, 27), 100),
      ];
      final data = _build(
        habits: <TodoRow>[_habitRow('water', water)],
        checkins: checkins,
        completions: <DateTime>[
          for (var i = 0; i < 100; i++)
            DateTime(2026, 11, 1 + i ~/ 10, 9, i % 10),
        ],
        focus: <TodoFocusRow>[
          for (var i = 0; i < 5; i++)
            _focus(DateTime(2026, 11, 10 + i, 9), 7920),
        ],
      );
      final board = TodoMilestoneBoard.build(data, focusEnabled: true);
      final first = board[TodoMilestoneId.firstGoal]!;
      expect(first.unlockedOn, DateTime(2026, 11, 20));
      expect(first.habitTitle, 'water');
      expect(
        board[TodoMilestoneId.streak7]!.unlockedOn,
        DateTime(2026, 11, 26),
      );
      expect(board[TodoMilestoneId.streak30]!.unlocked, isFalse);
      expect(
        board[TodoMilestoneId.todos100]!.unlockedOn,
        DateTime(2026, 11, 10),
        reason: '第 100 件在 11-10',
      );
      expect(
        board[TodoMilestoneId.focus10]!.unlockedOn,
        DateTime(2026, 11, 14),
      );
      expect(board[TodoMilestoneId.focus100]!.current, 11);
      expect(board.unlockedCount, 4);
      // 解锁的按解锁日在前。
      expect(board.ordered.take(4).map((m) => m.id), <TodoMilestoneId>[
        TodoMilestoneId.todos100,
        TodoMilestoneId.focus10,
        TodoMilestoneId.firstGoal,
        TodoMilestoneId.streak7,
      ]);
      // 同类还有没解锁的先给同类，否则给进度最高的。
      expect(
        board.nextAfter(TodoMilestoneId.streak7)!.id,
        TodoMilestoneId.streak30,
      );
      expect(
        board.nextAfter(TodoMilestoneId.firstGoal)!.id,
        TodoMilestoneId.focus100,
        reason: '11 / 100 的进度最高',
      );
    });

    test('focus milestones are left out while focus is off', () {
      final data = _build(
        focus: <TodoFocusRow>[_focus(DateTime(2026, 12, 1, 9), 11 * 3600)],
      );
      final on = TodoMilestoneBoard.build(data, focusEnabled: true);
      expect(on[TodoMilestoneId.focus10]!.unlockedOn, DateTime(2026, 12, 1));
      final off = TodoMilestoneBoard.build(data, focusEnabled: false);
      expect(off[TodoMilestoneId.focus10], isNull);
      expect(off[TodoMilestoneId.focus100], isNull);
      expect(off.milestones.length, TodoMilestoneId.values.length - 2);
      expect(off.unlockedCount, 0);
    });

    test(
      'ended at-most habits keep pre-end milestones but do not earn new ones',
      () {
        final coffee = TodoHabit(
          kind: TodoHabitKind.amount,
          goal: 1,
          unit: 'cup',
          mode: TodoHabitGoalMode.atMost,
        );
        final shortData = _build(
          habits: <TodoRow>[
            _habitRow(
              'short',
              coffee,
              created: DateTime(2026, 11, 20),
              completedAt: DateTime(2026, 11, 22, 18),
            ),
          ],
          today: _today,
        );
        final shortBoard = TodoMilestoneBoard.build(
          shortData,
          focusEnabled: true,
        );
        expect(shortBoard[TodoMilestoneId.streak7]!.unlocked, isFalse);

        final longData = _build(
          habits: <TodoRow>[
            _habitRow(
              'long',
              coffee,
              created: DateTime(2026, 11, 1),
              completedAt: DateTime(2026, 11, 10, 18),
            ),
          ],
          today: _today,
        );
        final longBoard = TodoMilestoneBoard.build(
          longData,
          focusEnabled: true,
        );
        expect(
          longBoard[TodoMilestoneId.streak7]!.unlockedOn,
          DateTime(2026, 11, 7),
        );
        expect(longBoard[TodoMilestoneId.streak30]!.unlocked, isFalse);
      },
    );

    test('rest days with logs do not count as goals or unlock firstGoal', () {
      final data = _build(
        habits: <TodoRow>[_habitRow('water', water)],
        checkins: <TodoCheckinRow>[
          _log('water', _today, 0, kind: 'rest'),
          _log('water', _today, 2000),
        ],
        today: _today,
      );
      expect(data.period(TodoAchievementRange.week).totals.goals, 0);
      final board = TodoMilestoneBoard.build(data, focusEnabled: true);
      expect(board[TodoMilestoneId.firstGoal]!.unlocked, isFalse);
    });
  });
}
