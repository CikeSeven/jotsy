import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/services/app_service.dart';
import 'package:node_diary/core/services/settings_service.dart';
import 'package:node_diary/core/services/todo_reminders/todo_system_calendar_gateway.dart';
import 'package:node_diary/core/services/todo_reminders/todo_system_calendar_settings.dart';
import 'package:node_diary/ui/todos/controllers/todo_system_calendar_controller.dart';
import 'package:node_diary/ui/todos/providers/todo_system_calendar_providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/fake_todo_system_calendar.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  late FakeTodoSystemCalendarGateway gateway;
  late TodoSystemCalendarController controller;
  late DateTime now;
  final states = <TodoSystemCalendarSyncState>[];

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    gateway = FakeTodoSystemCalendarGateway();
    now = DateTime(2026, 12, 10, 8, 0);
    states.clear();
    controller = TodoSystemCalendarController(
      gateway: gateway,
      onStateChanged: states.add,
      now: () => now,
    )..locale = const Locale('zh');
  });

  tearDown(() async {
    controller.dispose();
    await db.close();
  });

  Future<void> feed() async {
    controller.todos = await db.getOpenTodos();
    await controller.syncNow();
  }

  Future<String> addTodo({
    String title = '提交周报',
    List<TodoReminder> reminders = const <TodoReminder>[
      TodoReminder.beforeDue(15),
    ],
  }) => db.createTodo(
    TodoInput(
      title: title,
      dueDate: DateTime(2026, 12, 11),
      dueMinute: 10 * 60,
      reminders: reminders,
    ),
  );

  test(
    'syncs reminders when enabled, updates on edits, and clears when disabled',
    () async {
      final id = await addTodo();
      controller
        ..featureEnabled = true
        ..calendarSettings = const TodoSystemCalendarSettings(enabled: true);
      await feed();

      expect(gateway.synced, hasLength(1));
      final synced = gateway.synced.values.single;
      expect(synced.title, '提交周报');
      expect(synced.alarmOffsetsMinutes, <int>[15]);
      expect(controller.state.lastResult?.syncedCount, 1);

      // 标题变更后重新对账。
      await db.setTodoTitle(id, '提交月报');
      await feed();
      expect(gateway.synced.values.single.title, '提交月报');

      // 完成后从系统日历移除。
      await db.completeTodo(id);
      await feed();
      expect(gateway.synced, isEmpty);

      // 新增一条后关闭本地日历开关，托管日程自动清理。
      await addTodo(title: '另一项');
      await feed();
      expect(gateway.synced, hasLength(1));

      controller.calendarSettings = TodoSystemCalendarSettings.defaults;
      await controller.syncNow();
      expect(gateway.clearAllCalls, 1);
      expect(gateway.synced, isEmpty);
    },
  );

  test(
    'disabling the todos feature cleans up synced calendar events',
    () async {
      await addTodo();
      controller
        ..featureEnabled = true
        ..calendarSettings = const TodoSystemCalendarSettings(enabled: true);
      await feed();
      expect(gateway.synced, hasLength(1));

      controller.featureEnabled = false;
      await controller.syncNow();
      expect(gateway.clearAllCalls, 1);
      expect(gateway.synced, isEmpty);
    },
  );

  test(
    'writeOnly or revoked permission skips writes gracefully without prompting',
    () async {
      await addTodo();
      gateway.permission = SystemCalendarPermissionStatus.writeOnly;
      controller
        ..featureEnabled = true
        ..calendarSettings = const TodoSystemCalendarSettings(enabled: true);
      await feed();

      expect(gateway.requestPermissionCalls, 0);
      expect(gateway.reconcileCalls, 0);
      expect(
        controller.state.permission,
        SystemCalendarPermissionStatus.writeOnly,
      );
    },
  );

  test(
    'cold startup waits for settings before touching existing events',
    () async {
      await addTodo();
      gateway.synced['todo:existing:2026-12-11:due'] = PlannedCalendarEvent(
        syncKey: 'todo:existing:2026-12-11:due',
        todoId: 'existing',
        occurrence: '2026-12-11',
        title: 'Existing',
        notes: '',
        startAt: DateTime(2026, 12, 11, 9),
        endAt: DateTime(2026, 12, 11, 9, 30),
        alarmOffsetsMinutes: const <int>[0],
      );

      SharedPreferences.setMockInitialValues(<String, Object>{});
      final ready = Completer<SettingsService>();
      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          todoSystemCalendarGatewayProvider.overrideWithValue(gateway),
          settingsServiceProvider.overrideWith((_) => ready.future),
        ],
      );
      addTearDown(container.dispose);

      final started = container.read(todoSystemCalendarControllerProvider)!;
      await started.syncNow();
      expect(gateway.clearAllCalls, 0);
      expect(gateway.synced, hasLength(1));

      ready.complete(await SettingsService.create());
      await container.read(settingsServiceProvider.future);
      await started.syncNow();
      expect(gateway.clearAllCalls, 0, reason: '从未开启过，不重复调清理');
    },
  );

  test(
    'records no_writable_calendar error cleanly without infinite retry',
    () async {
      await addTodo();
      gateway.nextReconcilePlatformError = PlatformException(
        code: 'no_writable_calendar',
      );
      controller
        ..featureEnabled = true
        ..calendarSettings = const TodoSystemCalendarSettings(enabled: true);
      await feed();

      expect(controller.state.errorCode, 'no_writable_calendar');
      expect(controller.state.syncing, isFalse);
    },
  );

  testWidgets('retries transient reconcile failures with backoff', (
    WidgetTester tester,
  ) async {
    final rows = await tester.runAsync(() async {
      await addTodo();
      return db.getOpenTodos();
    });
    gateway.reconcileFailuresRemaining = 1;

    final retrying = TodoSystemCalendarController(
      gateway: gateway,
      now: () => now,
    )..locale = const Locale('zh');
    try {
      retrying
        ..todos = rows!
        ..featureEnabled = true
        ..calendarSettings = const TodoSystemCalendarSettings(enabled: true);
      await tester.pump(Duration.zero);
      expect(gateway.reconcileCalls, 1);
      expect(retrying.state.errorCode, 'sync_failed');

      await tester.pump(const Duration(seconds: 2));
      expect(gateway.reconcileCalls, 2);
      expect(retrying.state.errorCode, isNull);
      expect(gateway.synced, hasLength(1));
    } finally {
      retrying.dispose();
    }
  });
}
