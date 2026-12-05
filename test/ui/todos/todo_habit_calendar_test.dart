import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/ui/todos/viewmodels/todo_habit_calendar.dart';

/// 日历用的打卡索引：哪天、几点达到了目标。

TodoRow _row(String id, TodoHabit habit) => TodoRow(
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
  createdAt: DateTime(2026, 11, 1),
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
  createdAt: at ?? day,
);

void main() {
  final day = DateTime(2026, 12, 2); // 周三

  test('按天的打卡在累计够目标的那一笔记下的时刻达成', () {
    final index = TodoHabitCalendarIndex.build(
      habits: <TodoRow>[
        _row('water', TodoHabit(kind: TodoHabitKind.amount, goal: 1000)),
      ],
      checkins: <TodoCheckinRow>[
        _log('water', day, 500, at: DateTime(2026, 12, 2, 9, 5)),
        _log('water', day, 600, at: DateTime(2026, 12, 2, 15, 40)),
        _log('water', day, 300, at: DateTime(2026, 12, 2, 20, 0)),
      ],
    );
    final moment = index.momentsOn(day).single;
    expect(moment.minute, 15 * 60 + 40);
    expect(moment.value, 1100);
    expect(index.hasReachedOn(day), isTrue);
    expect(index.hasReachedOn(DateTime(2026, 12, 1)), isFalse);
  });

  test('补记达成的没有时刻；没够目标、休息与“至多”都不进日历', () {
    final yesterday = DateTime(2026, 12, 1);
    final index = TodoHabitCalendarIndex.build(
      habits: <TodoRow>[
        _row('read', TodoHabit(kind: TodoHabitKind.duration, goal: 30)),
        _row('run', TodoHabit(kind: TodoHabitKind.amount, goal: 5)),
        _row(
          'coffee',
          TodoHabit(
            kind: TodoHabitKind.amount,
            goal: 2,
            mode: TodoHabitGoalMode.atMost,
          ),
        ),
      ],
      checkins: <TodoCheckinRow>[
        // 今天补记昨天的 30 分钟。
        _log('read', yesterday, 30, at: DateTime(2026, 12, 2, 8, 0)),
        _log('run', yesterday, 3),
        _log('run', yesterday, 0, kind: 'rest'),
        _log('coffee', yesterday, 1),
      ],
    );
    final moments = index.momentsOn(yesterday);
    expect(moments.map((m) => m.todoId), <String>['read']);
    expect(moments.single.minute, isNull);
  });

  test('按周累计的打卡落在够周目标的那一天', () {
    final index = TodoHabitCalendarIndex.build(
      habits: <TodoRow>[
        _row(
          'gym',
          TodoHabit(
            kind: TodoHabitKind.check,
            goal: 3,
            period: TodoHabitPeriod.week,
          ),
        ),
      ],
      checkins: <TodoCheckinRow>[
        _log('gym', DateTime(2026, 11, 30), 1),
        _log('gym', DateTime(2026, 12, 2), 1),
        _log('gym', DateTime(2026, 12, 4), 1, at: DateTime(2026, 12, 4, 19)),
        _log('gym', DateTime(2026, 12, 5), 1),
      ],
    );
    expect(index.hasReachedOn(DateTime(2026, 12, 2)), isFalse);
    final moment = index.momentsOn(DateTime(2026, 12, 4)).single;
    expect(moment.minute, 19 * 60);
    expect(
      index.hasReachedOn(DateTime(2026, 12, 5)),
      isFalse,
      reason: '一周只达成一次',
    );
  });

  test('没有打卡或没有记录时为空索引', () {
    expect(
      TodoHabitCalendarIndex.build(
        habits: const <TodoRow>[],
        checkins: <TodoCheckinRow>[_log('x', day, 1)],
      ).isEmpty,
      isTrue,
    );
  });

  test('请了休息的日子即使同时补记到目标也不计为日历达成', () {
    final index = TodoHabitCalendarIndex.build(
      habits: <TodoRow>[
        _row('water', TodoHabit(kind: TodoHabitKind.amount, goal: 1000)),
        _row('read', TodoHabit(kind: TodoHabitKind.check, goal: 1)),
      ],
      checkins: <TodoCheckinRow>[
        // 先请休息，再补记到目标。
        _log('water', day, 0, at: DateTime(2026, 12, 2, 8), kind: 'rest'),
        _log('water', day, 1000, at: DateTime(2026, 12, 2, 14)),
        // 另一项打卡同一天未请休息，照常达成。
        _log('read', day, 1, at: DateTime(2026, 12, 2, 18)),
      ],
    );
    expect(index.momentsOn(day).map((m) => m.todoId), <String>['read']);
  });
}
