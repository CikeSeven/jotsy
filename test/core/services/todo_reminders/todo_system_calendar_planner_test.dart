import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/services/todo_reminders/todo_system_calendar_planner.dart';

void main() {
  final labels = TodoCalendarEventLabels(
    sourceFooter: 'Synced from Jotsy To-dos',
    snoozedHeader: 'Snoozed',
    formatDueDateLine: (DateTime day) => 'Due: ${formatAnniversaryDate(day)}',
    formatHabitBody: (plan) => 'Progress ${plan.value}/${plan.habit.goal}',
  );

  var nextRowId = 1;

  TodoRow makeTodo({
    required String id,
    String title = 'Pay bills',
    String note = '',
    String? dueDate,
    int? dueMinute,
    List<TodoReminder> reminders = const <TodoReminder>[],
    TodoRepeatRule? repeat,
    DateTime? completedAt,
    DateTime? snoozedUntil,
    String? habit,
  }) {
    final created = DateTime(2026, 12, 1, 8);
    return TodoRow(
      id: nextRowId++,
      todoId: id,
      title: title,
      note: note,
      priority: 0,
      dueDate: dueDate,
      dueMinute: dueMinute,
      repeat: encodeTodoRepeat(repeat),
      reminders: encodeTodoReminders(reminders),
      steps: '[]',
      sortOrder: 0,
      createdAt: created,
      updatedAt: created,
      completedAt: completedAt,
      snoozedUntil: snoozedUntil,
      habit: habit,
      metadata: '{}',
    );
  }

  test(
    'merges multiple before-due reminders on a timed todo into one event',
    () {
      final now = DateTime(2026, 12, 10, 8, 0);
      final todo = makeTodo(
        id: 't1',
        title: 'Team sync',
        note: 'Bring slides',
        dueDate: '2026-12-10',
        dueMinute: 15 * 60,
        reminders: const <TodoReminder>[
          TodoReminder.beforeDue(30),
          TodoReminder.beforeDue(0),
          TodoReminder.onDay(days: 0, minute: 9 * 60),
        ],
      );

      final events = planTodoCalendarEvents(
        todos: <TodoRow>[todo],
        habits: const <TodoRow>[],
        checkins: const <TodoCheckinRow>[],
        now: now,
        horizonDays: 7,
        includeHabits: true,
        labels: labels,
      );

      expect(events, hasLength(1));
      final event = events.single;
      expect(event.syncKey, 'todo:t1:2026-12-10:due');
      expect(event.startAt, DateTime(2026, 12, 10, 15, 0));
      expect(event.endAt, DateTime(2026, 12, 10, 15, 30));
      expect(event.alarmOffsetsMinutes, <int>[0, 30, 360]);
      expect(event.notes, contains('Bring slides'));
      expect(event.notes, contains('Synced from Jotsy To-dos'));
    },
  );

  test('schedules all-day todo reminders at exact wall-clock fire time', () {
    final now = DateTime(2026, 12, 10, 8, 0);
    final todo = makeTodo(
      id: 't2',
      title: 'Renew passport',
      dueDate: '2026-12-12',
      dueMinute: null,
      reminders: const <TodoReminder>[
        TodoReminder.onDay(days: -1, minute: 20 * 60),
        TodoReminder.onDay(days: 0, minute: 9 * 60),
      ],
    );

    final events = planTodoCalendarEvents(
      todos: <TodoRow>[todo],
      habits: const <TodoRow>[],
      checkins: const <TodoCheckinRow>[],
      now: now,
      horizonDays: 7,
      includeHabits: false,
      labels: labels,
    );

    expect(events, hasLength(2));
    expect(events[0].startAt, DateTime(2026, 12, 11, 20, 0));
    expect(events[0].alarmOffsetsMinutes, <int>[0]);
    expect(events[0].notes, contains('Due: 2026-12-12'));
    expect(events[1].startAt, DateTime(2026, 12, 12, 9, 0));
    expect(events[1].alarmOffsetsMinutes, <int>[0]);
  });

  test(
    'expands repeating todos strictly within horizonDays and respects count',
    () {
      final now = DateTime(2026, 12, 10, 8, 0);
      final todo = makeTodo(
        id: 'repeat-1',
        title: 'Take vitamins',
        dueDate: '2026-12-10',
        dueMinute: 10 * 60,
        reminders: const <TodoReminder>[TodoReminder.beforeDue(0)],
        repeat: TodoRepeatRule(
          frequency: TodoRepeatFrequency.daily,
          anchor: DateTime(2026, 12, 10),
          count: 3,
        ),
      );

      final events = planTodoCalendarEvents(
        todos: <TodoRow>[todo],
        habits: const <TodoRow>[],
        checkins: const <TodoCheckinRow>[],
        now: now,
        horizonDays: 7,
        includeHabits: false,
        labels: labels,
      );

      expect(events.map((e) => e.occurrence).toList(), <String>[
        '2026-12-10',
        '2026-12-11',
        '2026-12-12',
      ]);
    },
  );

  test(
    'retains recently triggered synced events for 24h but skips unsynced past events',
    () {
      final now = DateTime(2026, 12, 10, 12, 0);
      final todo = makeTodo(
        id: 'past-1',
        title: 'Morning standup',
        dueDate: '2026-12-10',
        dueMinute: 10 * 60,
        reminders: const <TodoReminder>[TodoReminder.beforeDue(0)],
      );

      final withoutExisting = planTodoCalendarEvents(
        todos: <TodoRow>[todo],
        habits: const <TodoRow>[],
        checkins: const <TodoCheckinRow>[],
        now: now,
        horizonDays: 7,
        includeHabits: false,
        labels: labels,
      );
      expect(withoutExisting, isEmpty);

      final withExisting = planTodoCalendarEvents(
        todos: <TodoRow>[todo],
        habits: const <TodoRow>[],
        checkins: const <TodoCheckinRow>[],
        now: now,
        horizonDays: 7,
        includeHabits: false,
        labels: labels,
        existingKeys: const <String>{'todo:past-1:2026-12-10:due'},
      );
      expect(withExisting, hasLength(1));
    },
  );

  test('includes snoozed reminders and habit reminders when enabled', () {
    final now = DateTime(2026, 12, 10, 8, 0);
    final snoozed = makeTodo(
      id: 's1',
      title: 'Call dentist',
      snoozedUntil: DateTime(2026, 12, 10, 9, 30),
    );
    final habitConfig = TodoHabit(
      kind: TodoHabitKind.check,
      goal: 1,
      reminders: TodoHabitReminders(fixedMinutes: const <int>[10 * 60]),
    );
    final habit = makeTodo(
      id: 'h1',
      title: 'Drink water',
      habit: habitConfig.encode(),
    );

    final withHabits = planTodoCalendarEvents(
      todos: <TodoRow>[snoozed],
      habits: <TodoRow>[habit],
      checkins: const <TodoCheckinRow>[],
      now: now,
      horizonDays: 3,
      includeHabits: true,
      labels: labels,
    );
    expect(withHabits.any((e) => e.syncKey == 'todo:s1:snooze'), isTrue);
    final habitEvents = withHabits.where((e) => e.habit).toList();
    expect(habitEvents, hasLength(3));
    expect(habitEvents.first.startAt, DateTime(2026, 12, 10, 10, 0));

    final withoutHabits = planTodoCalendarEvents(
      todos: <TodoRow>[snoozed],
      habits: <TodoRow>[habit],
      checkins: const <TodoCheckinRow>[],
      now: now,
      horizonDays: 3,
      includeHabits: false,
      labels: labels,
    );
    expect(withoutHabits.where((e) => e.habit), isEmpty);
  });
}
