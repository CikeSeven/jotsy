import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/services/todo_reminders/todo_habit_notification_actions.dart';
import 'package:node_diary/core/services/todo_reminders/todo_habit_reminder_format.dart';
import 'package:node_diary/core/services/todo_reminders/todo_habit_reminder_planner.dart';
import 'package:node_diary/core/services/todo_reminders/todo_notification_actions.dart';
import 'package:node_diary/core/services/todo_reminders/todo_notification_gateway.dart';
import 'package:node_diary/core/services/todo_reminders/todo_reminder_planner.dart';
import 'package:node_diary/l10n/app_localizations_gen_zh.dart';

import '../../../support/fake_todo_notifications.dart';

void main() {
  final now = DateTime(2026, 12, 9, 10);
  final l10n = AppLocalizationsZh();
  late AppDatabase db;
  late FakeTodoNotificationGateway gateway;
  late TodoHabit habit;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    gateway = FakeTodoNotificationGateway();
    habit = TodoHabit(
      kind: TodoHabitKind.amount,
      goal: 600,
      unit: 'ml',
      presets: [250, 500],
      reminders: TodoHabitReminders(
        intervalEnabled: true,
        fixedMinutes: [1260],
      ),
    );
  });
  tearDown(() => db.close());

  Future<String> seed(TodoHabit habit) async {
    final id = await db.createTodoHabit(
      TodoHabitInput(title: '喝水', habit: habit),
    );
    for (final plan in planTodoHabitReminders(
      habits: await db.getTodoHabits(),
      checkins: const [],
      now: now,
    )) {
      await gateway.schedule(
        todoHabitNotificationRequest(
          l10n: l10n,
          plan: plan,
          hideOnLockScreen: false,
          androidExact: true,
        ),
      );
    }
    return id;
  }

  TodoNotificationEvent? press(TodoNotificationRequest request) =>
      TodoNotificationEvent.fromResponse(
        actionId: kTodoHabitCheckInActionId,
        payload: request.payload,
      );

  Future<void> reconcile(String id) => reconcileBackgroundTodoHabitReminders(
    database: db,
    gateway: gateway,
    todoId: id,
    now: now,
    l10n: l10n,
    hideOnLockScreen: false,
    androidExact: true,
  );

  test(
    'check-in writes one log in today and cancels the rest of the day',
    () async {
      final id = await seed(habit.copyWith(kind: TodoHabitKind.check, goal: 1));
      final request = gateway.scheduled.values.first;
      final oldNotice = todoHabitNotificationRequest(
        l10n: l10n,
        plan: (
          reminder: PlannedReminder(
            id: 55,
            todoId: id,
            title: '喝水',
            occurrence: DateTime(2026, 12, 8),
            dueMinute: null,
            fireAt: DateTime(2026, 12, 8, 21),
            habit: true,
          ),
          habit: habit.copyWith(kind: TodoHabitKind.check, goal: 1),
          value: 0,
        ),
        hideOnLockScreen: false,
        androidExact: true,
      );
      expect(request.habitAction?.label, '打卡');
      expect(
        await applyTodoNotificationAction(db, press(oldNotice)!, now: now),
        isTrue,
      );
      final log = (await db.watchTodoCheckins(id).first).single;
      expect((log.day, log.kind, log.value), ('2026-12-09', 'log', 1.0));
      await reconcile(id);
      expect(gateway.cancelled, [request.id]);
      expect(gateway.scheduled, hasLength(6));
    },
  );

  test(
    'the first preset is logged and remaining notices show the new progress',
    () async {
      final id = await seed(habit);
      final request = gateway.scheduled.values.first;
      expect(request.habitAction?.label, '+250 ml');
      expect(request.body, '今天还没打卡');
      expect(
        await applyTodoNotificationAction(db, press(request)!, now: now),
        isTrue,
      );
      expect((await db.watchTodoCheckins(id).first).single.value, 250);
      await reconcile(id);
      expect(gateway.cancelled, hasLength(2));
      final updated = gateway.scheduled.values.first;
      expect(updated.reminder.fireAt.hour, 15);
      expect(updated.body, '今天 250 / 600 ml · 还差 350 ml');

      await db.setTodoHabit(id, habit.copyWith(presets: [100]));
      expect(
        await applyTodoNotificationAction(db, press(request)!, now: now),
        isFalse,
      );
    },
  );

  test(
    'habits without a preset offer no action, and regular and focus payloads stay distinct',
    () async {
      await seed(habit.copyWith(presets: []));
      final request = gateway.scheduled.values.first;
      expect(request.habitAction, isNull);
      expect(request.hasTodoActions, isFalse);
      expect(press(request), isNull);
      expect(
        TodoNotificationEvent.fromResponse(
          actionId: null,
          payload: request.payload,
        )?.habit,
        isTrue,
      );
      // Windows 3.1.1 点通知正文时会把 launch payload 同时填进 actionId。
      final windowsOpen = TodoNotificationEvent.fromResponse(
        actionId: request.payload,
        payload: request.payload,
      );
      expect(windowsOpen?.action, TodoNotificationAction.open);
      expect(windowsOpen?.habit, isTrue);
      expect(windowsOpen?.todoId, request.reminder.todoId);
      expect(
        TodoNotificationEvent.fromResponse(
          actionId: 'unknown.action',
          payload: request.payload,
        ),
        isNull,
      );
      final regular = encodeTodoReminderPayload(
        todoId: 'todo',
        occurrence: '2026-12-09',
      );
      expect(
        TodoNotificationEvent.fromResponse(
          actionId: kTodoCompleteActionId,
          payload: regular,
        )?.action,
        TodoNotificationAction.complete,
      );
      expect(
        TodoNotificationEvent.fromResponse(
          actionId: null,
          payload: kTodoFocusPayloadPrefix,
        ),
        isNull,
      );
    },
  );

  test(
    'a background todo reminder takes the latest habit slot when full',
    () async {
      await seed(habit);
      final last = gateway.scheduled.values.last;
      final limit = gateway.scheduled.length;
      final request = TodoNotificationRequest(
        reminder: PlannedReminder(
          id: 45,
          todoId: 'regular',
          title: 'Regular task',
          occurrence: now,
          dueMinute: null,
          fireAt: now.add(const Duration(hours: 2)),
        ),
        body: '',
        languageCode: 'zh',
        snoozeMinutes: 10,
        hideOnLockScreen: false,
      );
      await scheduleBackgroundOrdinaryTodo(
        gateway: gateway,
        request: request,
        pending: await gateway.pending(),
        limit: limit,
      );
      expect(gateway.cancelled, [last.id]);
      expect(gateway.scheduled, hasLength(limit));
      expect(gateway.scheduled[request.id], request);
    },
  );

  test(
    'Windows body tap opens a habit that also has a check-in button',
    () async {
      final id = await seed(habit);
      final request = gateway.scheduled.values.first;
      final open = TodoNotificationEvent.fromResponse(
        actionId: request.payload,
        payload: request.payload,
      );
      expect(open?.action, TodoNotificationAction.open);
      expect(open?.habit, isTrue);
      expect(open?.todoId, id);
    },
  );

  test(
    'background habit reconcile keeps a still-valid overdue alarm without rescheduling',
    () async {
      final id = await seed(
        habit.copyWith(
          reminders: TodoHabitReminders(fixedMinutes: [540, 1260]),
        ),
      );
      final overdue = todoHabitNotificationRequest(
        l10n: l10n,
        plan: (
          reminder: PlannedReminder(
            id: todoReminderNotificationId(
              '$kTodoHabitPayloadPrefix$id',
              DateTime(2026, 12, 9, 9),
            ),
            todoId: id,
            title: '喝水',
            occurrence: DateTime(2026, 12, 9),
            dueMinute: null,
            fireAt: DateTime(2026, 12, 9, 9),
            habit: true,
          ),
          habit: habit.copyWith(
            reminders: TodoHabitReminders(fixedMinutes: [540, 1260]),
          ),
          value: 0,
        ),
        hideOnLockScreen: false,
        androidExact: false,
      );
      await gateway.schedule(overdue);
      final callsBefore = gateway.scheduleCalls;

      await db.addTodoCheckin(
        TodoCheckinInput(todoId: id, day: now, value: 250, at: now),
      );
      await reconcile(id);
      expect(gateway.scheduled.containsKey(overdue.id), isTrue);
      expect(gateway.cancelled, isNot(contains(overdue.id)));
      // 只更新了未来的 21:00 通知，没有重排已过点的 9:00 通知。
      expect(gateway.scheduleCalls, callsBefore + 1);

      await db.addTodoCheckin(
        TodoCheckinInput(todoId: id, day: now, value: 400, at: now),
      );
      await reconcile(id);
      expect(gateway.cancelled, contains(overdue.id));
    },
  );
}
