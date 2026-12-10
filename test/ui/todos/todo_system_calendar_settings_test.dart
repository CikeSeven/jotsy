import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/services/app_service.dart';
import 'package:node_diary/core/services/settings_service.dart';
import 'package:node_diary/core/services/todo_reminders/todo_system_calendar_gateway.dart';
import 'package:node_diary/core/services/todo_reminders/todo_system_calendar_settings.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/home/widgets/home_hint_visibility_scope.dart';
import 'package:node_diary/ui/todos/pages/todo_settings_page.dart';
import 'package:node_diary/ui/todos/providers/todo_reminder_providers.dart';
import 'package:node_diary/ui/todos/providers/todo_system_calendar_providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/expressive_test_theme.dart';
import '../../support/fake_todo_notifications.dart';
import '../../support/fake_todo_system_calendar.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump();
    }
    await tester.pump(const Duration(milliseconds: 500));
  }

  Future<void> scrollToCenter(WidgetTester tester, Finder finder) async {
    await Scrollable.ensureVisible(tester.element(finder), alignment: 0.5);
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> unmount(
    WidgetTester tester,
    AppDatabase database,
    HomeHintVisibilityController hintController,
  ) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(Duration.zero);
    debugDefaultTargetPlatformOverride = null;
    hintController.dispose();
    await tester.runAsync(database.close);
  }

  Future<
    ({
      AppDatabase db,
      SettingsService settings,
      HomeHintVisibilityController hints,
    })
  >
  pumpSettings(
    WidgetTester tester, {
    required TargetPlatform platform,
    required FakeTodoSystemCalendarGateway calendarGateway,
    TodoSystemCalendarSettings? initialCalendarSettings,
    Brightness brightness = Brightness.light,
  }) async {
    debugDefaultTargetPlatformOverride = platform;
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final database = AppDatabase.forTesting(NativeDatabase.memory());
    final settings = (await tester.runAsync(SettingsService.create))!;
    if (initialCalendarSettings != null) {
      await tester.runAsync(
        () =>
            settings.setTodoSystemCalendarRaw(initialCalendarSettings.encode()),
      );
    }
    final hints = HomeHintVisibilityController();
    final notificationGateway = FakeTodoNotificationGateway();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(database),
          settingsServiceProvider.overrideWith((_) async => settings),
          todoNotificationGatewayProvider.overrideWithValue(
            notificationGateway,
          ),
          todoSystemCalendarGatewayProvider.overrideWithValue(
            platform == TargetPlatform.android ||
                    platform == TargetPlatform.iOS ||
                    platform == TargetPlatform.macOS
                ? calendarGateway
                : null,
          ),
        ],
        child: MaterialApp(
          locale: const Locale('zh'),
          theme: expressiveTestTheme(brightness),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: HomeHintVisibilityScope(
            controller: hints,
            child: const TodoSettingsPage(),
          ),
        ),
      ),
    );
    await settle(tester);
    return (db: database, settings: settings, hints: hints);
  }

  testWidgets(
    'Android enables local calendar sync, picks target calendar, and creates dedicated calendar',
    (WidgetTester tester) async {
      final calendarGateway = FakeTodoSystemCalendarGateway()
        ..permission = SystemCalendarPermissionStatus.denied
        ..permissionAfterRequest = SystemCalendarPermissionStatus.granted;
      final env = await pumpSettings(
        tester,
        platform: TargetPlatform.android,
        calendarGateway: calendarGateway,
      );
      try {
        final switchTile = find.text('本地日历提醒');
        await scrollToCenter(tester, switchTile);
        expect(switchTile, findsOneWidget);

        await tester.tap(switchTile);
        await settle(tester);

        expect(calendarGateway.requestPermissionCalls, 1);
        expect(
          TodoSystemCalendarSettings.decode(
            env.settings.todoSystemCalendarRaw,
          ).enabled,
          isTrue,
        );
        expect(find.text('写入日历'), findsOneWidget);
        expect(find.text('同步范围'), findsOneWidget);
        expect(find.text('包含打卡提醒'), findsOneWidget);

        await scrollToCenter(tester, find.text('写入日历'));
        await tester.tap(find.text('写入日历'));
        await settle(tester);

        expect(find.text('Personal'), findsOneWidget);
        expect(find.text('Work'), findsOneWidget);
        expect(find.text('新建「Jotsy」专属日历'), findsOneWidget);

        await tester.tap(find.text('新建「Jotsy」专属日历'));
        await settle(tester);

        expect(calendarGateway.createAppCalendarCalls, 1);
        final updated = TodoSystemCalendarSettings.decode(
          env.settings.todoSystemCalendarRaw,
        );
        expect(updated.calendarName, 'Jotsy 待办');
      } finally {
        await unmount(tester, env.db, env.hints);
      }
    },
  );

  testWidgets(
    'denied calendar permission keeps switch off and offers Settings action',
    (WidgetTester tester) async {
      final calendarGateway = FakeTodoSystemCalendarGateway()
        ..permission = SystemCalendarPermissionStatus.denied
        ..permissionAfterRequest =
            SystemCalendarPermissionStatus.permanentlyDenied;
      final env = await pumpSettings(
        tester,
        platform: TargetPlatform.android,
        calendarGateway: calendarGateway,
      );
      try {
        final switchTile = find.text('本地日历提醒');
        await scrollToCenter(tester, switchTile);
        await tester.tap(switchTile);
        await settle(tester);

        expect(
          TodoSystemCalendarSettings.decode(
            env.settings.todoSystemCalendarRaw,
          ).enabled,
          isFalse,
        );
        expect(find.text('去开启'), findsOneWidget);
        await tester.tap(find.text('去开启'));
        await settle(tester);
        expect(calendarGateway.openSettingsCalls, 1);
      } finally {
        await unmount(tester, env.db, env.hints);
      }
    },
  );

  testWidgets('iOS writeOnly permission warns user and opens system settings', (
    WidgetTester tester,
  ) async {
    final calendarGateway = FakeTodoSystemCalendarGateway()
      ..permission = SystemCalendarPermissionStatus.writeOnly;
    final env = await pumpSettings(
      tester,
      platform: TargetPlatform.iOS,
      calendarGateway: calendarGateway,
      initialCalendarSettings: const TodoSystemCalendarSettings(enabled: true),
      brightness: Brightness.dark,
    );
    try {
      final permissionTile = find.text('日历权限');
      await scrollToCenter(tester, permissionTile);
      expect(permissionTile, findsOneWidget);
      expect(find.text('仅可添加，需完全访问'), findsOneWidget);

      await tester.tap(permissionTile);
      await settle(tester);
      expect(calendarGateway.openSettingsCalls, 1);
    } finally {
      await unmount(tester, env.db, env.hints);
    }
  });

  testWidgets(
    'macOS shows native local calendar sync and tailored desktop footer',
    (WidgetTester tester) async {
      final calendarGateway = FakeTodoSystemCalendarGateway();
      final env = await pumpSettings(
        tester,
        platform: TargetPlatform.macOS,
        calendarGateway: calendarGateway,
      );
      try {
        final switchTile = find.text('本地日历提醒');
        await scrollToCenter(tester, switchTile);
        expect(switchTile, findsOneWidget);

        final noteFinder = find.textContaining('关闭应用也可由系统日历准时提醒');
        await scrollToCenter(tester, noteFinder);
        expect(noteFinder, findsOneWidget);
      } finally {
        await unmount(tester, env.db, env.hints);
      }
    },
  );

  testWidgets(
    'Linux and Windows replace auto-sync with desktop .ics export entry',
    (WidgetTester tester) async {
      for (final platform in <TargetPlatform>[
        TargetPlatform.linux,
        TargetPlatform.windows,
      ]) {
        final calendarGateway = FakeTodoSystemCalendarGateway();
        final env = await pumpSettings(
          tester,
          platform: platform,
          calendarGateway: calendarGateway,
        );
        try {
          final exportTile = find.text('导出提醒日程到系统日历（.ics）');
          await scrollToCenter(tester, exportTile);
          expect(exportTile, findsOneWidget);
          expect(find.text('本地日历提醒'), findsNothing);
        } finally {
          await unmount(tester, env.db, env.hints);
        }
      }
    },
  );
}
