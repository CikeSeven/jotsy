import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/app/node_diary_app.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/services/app_features.dart';
import 'package:node_diary/core/services/app_service.dart';
import 'package:node_diary/core/services/onboarding_preferences.dart';
import 'package:node_diary/core/services/settings_service.dart';
import 'package:node_diary/core/services/todo_reminders/todo_notification_gateway.dart';
import 'package:node_diary/core/services/todo_reminders/todo_reminder_planner.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/home/widgets/home_bar/home_floating_bar.dart';
import 'package:node_diary/ui/todos/providers/todo_reminder_providers.dart';
import 'package:node_diary/ui/todos/widgets/todo_habit_detail_log.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/diary_drafts_harness.dart'
    show FakeDiaryMediaCleanupService;
import 'todos_page_harness.dart' show settleTodos;

void main() {
  testWidgets(
    'a habit notification selects the todos tab and opens its habit sheet',
    (tester) async {
      tester.view.physicalSize = const Size(400, 860);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({
        SettingsService.onboardingKey: OnboardingPreferences.completedCurrent
            .encode(),
      });
      final settings = await SettingsService.create();
      await settings.setAppFeaturesRaw(
        AppFeatures.defaults.copyWith(todos: true).encode(),
      );
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final id = (await tester.runAsync(() {
        return db.createTodoHabit(
          TodoHabitInput(
            title: 'Water habit',
            habit: TodoHabit(
              kind: TodoHabitKind.amount,
              goal: 600,
              unit: 'ml',
              reminders: TodoHabitReminders(fixedMinutes: [1260]),
            ),
          ),
        );
      }))!;
      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          settingsServiceProvider.overrideWith((_) async => settings),
          diaryMediaCleanupServiceProvider.overrideWithValue(
            FakeDiaryMediaCleanupService(),
          ),
          todoNotificationGatewayProvider.overrideWithValue(null),
        ],
      );
      var containerDisposed = false;
      void disposeContainer() {
        if (containerDisposed) return;
        containerDisposed = true;
        container.dispose();
      }

      addTearDown(disposeContainer);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const NodeDiaryApp(),
        ),
      );
      await tester.pump(const Duration(milliseconds: 1500));
      await tester.pumpAndSettle();

      TodoNotificationEvent? open(String payload) =>
          TodoNotificationEvent.fromResponse(actionId: null, payload: payload);
      String payload(String todoId, {bool habit = false}) =>
          encodeTodoReminderPayload(
            todoId: todoId,
            occurrence: '2026-12-09',
            habit: habit,
          );
      String selectedTab() {
        final bar = tester.widget<HomeFloatingBar>(
          find.byType(HomeFloatingBar),
        );
        return bar.items[bar.selectedIndex].label;
      }

      final home = tester.element(find.byType(HomeFloatingBar));
      final l10n = AppLocalizations.of(home);
      expect(selectedTab(), l10n.navDiaries);
      expect(open(kTodoFocusPayloadPrefix), isNull);
      expect(open(payload('ordinary'))?.habit, isFalse);
      final event = open(payload(id, habit: true))!;
      container
          .read(todoNotificationOpenRequestProvider.notifier)
          .request(event.todoId, habit: event.habit);
      await tester.pump();
      await tester.pumpAndSettle();
      await settleTodos(tester);
      await tester.pumpAndSettle();
      expect(selectedTab(), l10n.navTodos);
      expect(find.byType(TodoHabitDetailLog), findsOneWidget);
      expect(find.text('Water habit'), findsWidgets);

      Navigator.of(tester.element(find.byType(TodoHabitDetailLog))).pop();
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      // 容器里有跨零点等常驻定时器，需在测试体结束前于真实异步中销毁：
      // 既满足 Flutter 3.47 在 addTearDown 前的不变式校验，又避免在假时钟里
      // 取消 drift 流导致随后的 db.close() 阻塞。
      await tester.runAsync(() async => disposeContainer());
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );
}
