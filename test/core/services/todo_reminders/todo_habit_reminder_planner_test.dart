import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/services/todo_reminders/todo_habit_reminder_planner.dart';
import 'package:node_diary/core/services/todo_reminders/todo_reminder_requests.dart';
import 'package:node_diary/l10n/app_localizations_gen_en.dart';

void main() {
  setUpAll(() => initializeDateFormatting('en'));
  final now = DateTime(2026, 12, 9, 10); // 周三
  late AppDatabase db;
  final check = TodoHabit(
    kind: TodoHabitKind.check,
    goal: 1,
    reminders: TodoHabitReminders(fixedMinutes: [540, 1260]),
  );
  setUp(() => db = AppDatabase.forTesting(NativeDatabase.memory()));
  tearDown(() => db.close());

  Future<String> create(TodoHabit habit) async {
    final id = await db.createTodoHabit(
      TodoHabitInput(title: '习惯', habit: habit),
    );
    return id;
  }

  Future<void> log(String id, int day, {double value = 1, bool rest = false}) =>
      db.addTodoCheckin(
        TodoCheckinInput(
          todoId: id,
          day: DateTime(2026, 12, day),
          value: value,
          kind: rest ? TodoCheckinKind.rest : TodoCheckinKind.log,
        ),
      );

  Future<List<PlannedTodoHabitReminder>> plan({
    DateTime? clock,
    Set<int> pendingIds = const <int>{},
  }) async => planTodoHabitReminders(
    habits: [
      for (final row in await db.getTodoHabits())
        row.copyWith(createdAt: DateTime(2026, 12, 1)),
    ],
    checkins: await db.watchAllTodoCheckins().first,
    now: clock ?? now,
    pendingIds: pendingIds,
  );

  test(
    'fixed reminders respect weekdays, rest, completion and at-most goals',
    () async {
      final id = await create(
        check.copyWith(schedule: TodoHabitSchedule.weekdays([3, 5])),
      );
      final dates = await plan();
      expect(dates.map((item) => item.reminder.fireAt), [
        DateTime(2026, 12, 9, 21),
        DateTime(2026, 12, 11, 9),
        DateTime(2026, 12, 11, 21),
      ]);
      await log(id, 9, rest: true);
      expect((await plan()).map((item) => item.reminder.fireAt.day), [11, 11]);
      await log(id, 11);
      expect(
        await plan(clock: DateTime(2026, 12, 11, 10)),
        isNot(
          contains(
            predicate<PlannedTodoHabitReminder>(
              (item) => item.reminder.fireAt.day == 11,
            ),
          ),
        ),
      );
      await db.setTodoHabit(
        id,
        check.copyWith(
          kind: TodoHabitKind.amount,
          mode: TodoHabitGoalMode.atMost,
          schedule: TodoHabitSchedule.weekdays([3, 5]),
        ),
      );
      expect(
        (await plan(
          clock: DateTime(2026, 12, 11, 10),
        )).first.reminder.fireAt.day,
        11,
      );
      await db.setTodoHabitEnded(id, ended: true);
      expect(await plan(), isEmpty);
    },
  );

  test(
    'weekly quota and cumulative goal suppress the rest of the same week',
    () async {
      final quota = await create(
        check.copyWith(schedule: TodoHabitSchedule.timesPerWeek(2)),
      );
      final weekly = await create(
        check.copyWith(period: TodoHabitPeriod.week, goal: 2),
      );
      await log(quota, 7);
      await log(quota, 8);
      await log(weekly, 8, value: 2);
      final plans = await plan();
      expect(plans.map((item) => item.reminder.todoId).toSet(), {
        quota,
        weekly,
      });
      expect(plans.first.reminder.fireAt, DateTime(2026, 12, 14, 9));
      expect(plans.last.reminder.fireAt, DateTime(2026, 12, 15, 21));
      expect(plans.every((item) => item.value == 0), isTrue);
    },
  );

  test(
    'intervals start after one step, include the end and require strict lag',
    () async {
      final id = await create(
        check.copyWith(
          kind: TodoHabitKind.amount,
          goal: 600,
          reminders: TodoHabitReminders(
            fixedMinutes: [1260],
            intervalEnabled: true,
          ),
        ),
      );
      await log(id, 9, value: 200);
      Iterable<int> hours(List<PlannedTodoHabitReminder> entries, int day) =>
          entries
              .where((item) => item.reminder.fireAt.day == day)
              .map((item) => item.reminder.fireAt.hour);
      final entries = await plan(clock: DateTime(2026, 12, 9, 14));
      expect(hours(entries, 9), [15, 17, 19, 21]);
      expect(hours(entries, 10), [11, 13, 15, 17, 19, 21]);
      await log(id, 9, value: 400);
      expect(hours(await plan(), 9), isEmpty);
    },
  );

  test(
    'the iOS queue leaves room for regular reminders and digest first',
    () async {
      await create(
        check.copyWith(
          kind: TodoHabitKind.amount,
          reminders: TodoHabitReminders(
            intervalEnabled: true,
            intervalMinutes: 60,
          ),
        ),
      );
      for (var i = 0; i < 51; i++) {
        await db.createTodo(
          TodoInput(
            title: 'Todo $i',
            dueDate: now,
            dueMinute: 1260,
            reminders: const [TodoReminder.beforeDue(15)],
          ),
        );
      }
      final requests = planTodoNotificationRequests(
        todos: await db.getOpenTodos(),
        habits: await db.getTodoHabits(),
        checkins: const [],
        now: now,
        limit: 60,
        pendingIds: const {},
        digestMinute: 18 * 60,
        snoozeMinutes: 10,
        hideOnLockScreen: false,
        androidExact: null,
        l10n: AppLocalizationsEn(),
      ).values.map((request) => request.reminder).toList();
      expect(requests, hasLength(60));
      expect(requests.where((item) => item.digest), hasLength(7));
      expect(
        requests.where((item) => !item.digest && !item.habit),
        hasLength(51),
      );
      expect(
        requests.where((item) => item.habit).map((item) => item.fireAt.hour),
        [11, 12],
      );
    },
  );

  test(
    'overdue habit reminders today stay only while pending and still valid',
    () async {
      final id = await create(check);
      final morning = (await plan(
        clock: DateTime(2026, 12, 9, 8),
      )).first.reminder;
      expect(morning.fireAt, DateTime(2026, 12, 9, 9));

      // 恢复排程（无 pendingIds）跳过已过点提醒。
      expect(
        (await plan(
          clock: DateTime(2026, 12, 9, 9, 15),
        )).map((item) => item.reminder.id),
        isNot(contains(morning.id)),
      );
      // 正常对账时（仍在系统队列中）保留尚未投递的有效提醒。
      expect(
        (await plan(
          clock: DateTime(2026, 12, 9, 9, 15),
          pendingIds: {morning.id},
        )).first.reminder.id,
        morning.id,
      );
      // 当天已达成后，即使仍在队列中也会被移除。
      await log(id, 9);
      expect(
        (await plan(
          clock: DateTime(2026, 12, 9, 9, 15),
          pendingIds: {morning.id},
        )).map((item) => item.reminder.id),
        isNot(contains(morning.id)),
      );
    },
  );
}
