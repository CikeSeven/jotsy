import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/services/app_features.dart';
import 'package:node_diary/core/services/app_service.dart';
import 'package:node_diary/core/services/settings_service.dart';
import 'package:node_diary/core/services/todo_reminders/todo_notification_gateway.dart';
import 'package:node_diary/ui/todos/providers/todo_reminder_providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/fake_todo_notifications.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'the live scheduler replans on new habits, records, end, delete and feature disable',
    () async {
      SharedPreferences.setMockInitialValues({});
      final settings = await SettingsService.create();
      await settings.setAppFeaturesRaw(
        AppFeatures.defaults.copyWith(todos: true).encode(),
      );
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final gateway = FakeTodoNotificationGateway();
      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          settingsServiceProvider.overrideWith((_) async => settings),
          todoNotificationGatewayProvider.overrideWithValue(gateway),
        ],
      );
      addTearDown(container.dispose);
      await container.read(settingsServiceProvider.future);
      final subscription = container.listen(
        todoReminderSchedulerProvider,
        (_, _) {},
      );
      final scheduler = subscription.read()!;
      final today = DateTime.now();
      final habit = TodoHabit(
        kind: TodoHabitKind.check,
        goal: 1,
        reminders: TodoHabitReminders(fixedMinutes: [1439]),
      );
      Future<String> create() =>
          db.createTodoHabit(TodoHabitInput(title: '习惯', habit: habit));
      Future<void> waitFor(String step, bool Function() condition) async {
        for (var i = 0; i < 100; i++) {
          if (condition()) return;
          await Future<void>.delayed(const Duration(milliseconds: 10));
          await scheduler.replanNow();
        }
        expect(condition(), isTrue, reason: step);
      }

      final id = await create();
      bool todayAlarm(TodoNotificationRequest request) =>
          request.reminder.todoId == id &&
          formatAnniversaryDate(request.reminder.fireAt) ==
              formatAnniversaryDate(today);
      await waitFor(
        '新建',
        () => gateway.scheduled.values.any((r) => r.reminder.todoId == id),
      );
      final todayRequest = gateway.scheduled.values
          .where(todayAlarm)
          .firstOrNull;
      final request = todayRequest ?? gateway.scheduled.values.first;
      gateway.emit(
        TodoNotificationEvent.fromResponse(
          actionId: null,
          payload: request.payload,
        )!,
      );
      expect(container.read(todoNotificationOpenRequestProvider), (
        todoId: id,
        habit: true,
      ));

      await db.addTodoCheckin(
        TodoCheckinInput(todoId: id, day: today, value: 1),
      );
      await waitFor('记录达成', () => !gateway.scheduled.values.any(todayAlarm));
      if (todayRequest != null) {
        expect(gateway.cancelled, contains(todayRequest.id));
      }
      expect(gateway.scheduled, isNotEmpty);

      await db.setTodoHabitEnded(id, ended: true);
      await waitFor('结束', () => gateway.scheduled.isEmpty);
      await db.setTodoHabitEnded(id, ended: false);
      await waitFor('恢复', () => gateway.scheduled.isNotEmpty);
      await db.deleteTodoHabit(id);
      await waitFor('删除', () => gateway.scheduled.isEmpty);

      await create();
      await waitFor('再次新建', () => gateway.scheduled.isNotEmpty);
      await settings.setAppFeaturesRaw(AppFeatures.defaults.encode());
      await waitFor('关闭待办', () => gateway.scheduled.isEmpty);
      expect(gateway.permissionRequests, 0);
    },
  );
}
