import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/ui/todos/viewmodels/todo_habit_board.dart';
import 'package:node_diary/ui/todos/viewmodels/todo_habit_draft.dart';
import 'package:node_diary/ui/todos/viewmodels/todo_habit_style.dart';

/// 打卡编辑面板的草稿与“今天”的整理（纯逻辑，不挂界面）。
void main() {
  group('TodoHabitDraft', () {
    test('模板换成配置：喝水为计量 2000 ml、两个快捷加量', () {
      final habit = TodoHabitDraft.template(TodoHabitTemplate.water).build()!;
      expect(habit.kind, TodoHabitKind.amount);
      expect(habit.goal, 2000);
      expect(habit.unit, 'ml');
      expect(habit.presets, <double>[250, 500]);
      expect(habit.iconKey, TodoHabitIcon.water.name);
    });

    test('快捷加量认空格、逗号与顿号，丢掉非正数与认不出的', () {
      expect(TodoHabitDraft.parsePresets('250, 500、x -3 0 1.5'), <double>[
        250,
        500,
        1.5,
      ]);
    });

    test('目标空着或不是正数、固定日子一天都没选时换不出配置', () {
      final amount = TodoHabitDraft.blank.withKind(TodoHabitKind.amount);
      expect(amount.build(), isNull, reason: '计量的目标默认留空');
      expect(amount.copyWith(goalText: '-1').build(), isNull);
      expect(amount.copyWith(goalText: '1,5').build()!.goal, 1.5);
      final noDays = TodoHabitDraft.blank.copyWith(
        scheduleKind: TodoHabitScheduleKind.weekdays,
        weekdays: <int>{},
      );
      expect(noDays.build(), isNull);
    });

    test('换方式时目标换成这种方式的起点，没手选的图标跟着换默认', () {
      final duration = TodoHabitDraft.blank.withKind(TodoHabitKind.duration);
      expect(duration.goalText, '30');
      expect(duration.effectiveIcon, TodoHabitIcon.book);
      final picked = TodoHabitDraft.blank
          .copyWith(icon: TodoHabitIcon.star)
          .withKind(TodoHabitKind.amount);
      expect(picked.effectiveIcon, TodoHabitIcon.star);
    });

    test('编辑时回填原配置，新版本写进去的未知字段原样保留', () {
      final base = TodoHabit.decode(
        '{"kind":"amount","goal":5,"unit":"km","schedule":'
        '{"kind":"weekdays","days":[1,3]},"future":"x"}',
      )!;
      final draft = TodoHabitDraft.of(base);
      expect(draft.goalText, '5');
      expect(draft.weekdays, <int>{1, 3});
      final edited = draft.copyWith(goalText: '6').build(base: base)!;
      expect(edited.goal, 6);
      expect(edited.toJson()['future'], 'x');
    });
  });

  group('TodoHabitBoard', () {
    final today = DateTime(2026, 12, 2); // 周三
    TodoRow row(String id, TodoHabit habit, {bool ended = false}) => TodoRow(
      id: 0,
      todoId: id,
      title: id,
      note: '',
      priority: 0,
      reminders: '[]',
      steps: '[]',
      completedAt: ended ? today : null,
      sortOrder: 0,
      metadata: '{}',
      habit: habit.encode(),
      createdAt: DateTime(2026, 11, 1),
      updatedAt: DateTime(2026, 11, 1),
    );
    TodoCheckinRow log(String id, DateTime day, double value) => TodoCheckinRow(
      id: 0,
      checkinId: '$id-$day-$value',
      todoId: id,
      day: formatAnniversaryDate(day),
      value: value,
      kind: 'log',
      metadata: '{}',
      createdAt: day,
    );

    test('每周 N 天：本周已达成且今天没记时不再列在今天', () {
      final habit = TodoHabit(
        kind: TodoHabitKind.check,
        goal: 1,
        schedule: TodoHabitSchedule.timesPerWeek(2),
      );
      final board = TodoHabitBoard.build(
        habits: <TodoRow>[row('a', habit)],
        checkins: <TodoCheckinRow>[
          log('a', DateTime(2026, 11, 30), 1),
          log('a', DateTime(2026, 12, 1), 1),
        ],
        today: today,
      );
      expect(board.dueToday, isEmpty);
      expect(board.todayCount, (done: 0, total: 0));
    });

    test('“至多”没超过就算打完，超了不算；已结束的不算今天', () {
      final habit = TodoHabit(
        kind: TodoHabitKind.amount,
        goal: 2,
        unit: '杯',
        mode: TodoHabitGoalMode.atMost,
      );
      final board = TodoHabitBoard.build(
        habits: <TodoRow>[
          row('ok', habit),
          row('over', habit),
          row('ended', habit, ended: true),
        ],
        checkins: <TodoCheckinRow>[log('ok', today, 1), log('over', today, 3)],
        today: today,
      );
      expect(board.dueToday.map((e) => e.id), <String>['ok', 'over']);
      expect(board.byId('ok')!.settledToday, isTrue);
      expect(board.byId('over')!.settledToday, isFalse);
      expect(board.byId('over')!.progress.current.over, isTrue);
      expect(board.ended.single.id, 'ended');
      expect(board.todayCount, (done: 1, total: 2));
    });

    test('今天的记录按记下的时刻排好', () {
      final habit = TodoHabit(kind: TodoHabitKind.amount, goal: 10);
      final late = log('a', today, 2);
      final early = TodoCheckinRow(
        id: 0,
        checkinId: 'early',
        todoId: 'a',
        day: formatAnniversaryDate(today),
        value: 1,
        kind: 'log',
        metadata: '{}',
        createdAt: today.subtract(const Duration(hours: 1)),
      );
      final board = TodoHabitBoard.build(
        habits: <TodoRow>[row('a', habit)],
        checkins: <TodoCheckinRow>[late, early],
        today: today,
      );
      expect(board.byId('a')!.todayLogs.map((r) => r.value), <double>[1, 2]);
    });
  });
}
