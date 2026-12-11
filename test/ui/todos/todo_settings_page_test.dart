import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/services/app_service.dart';
import 'package:node_diary/core/services/settings_service.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/todos/models/todo_settings.dart';
import 'package:node_diary/ui/todos/pages/todo_settings_page.dart';
import 'package:node_diary/ui/todos/providers/todo_providers.dart';
import 'package:node_diary/ui/todos/providers/todo_reminder_providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/expressive_test_theme.dart';
import '../../support/fake_todo_notifications.dart';

const _nativeChannel = MethodChannel('com.jotsy.diary/notifications');

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() {
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      _nativeChannel,
      null,
    );
    debugDefaultTargetPlatformOverride = null;
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump();
    }
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<void> unmount(WidgetTester tester, AppDatabase database) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(Duration.zero);
    debugDefaultTargetPlatformOverride = null;
    await tester.runAsync(database.close);
  }

  Future<AppDatabase> pumpSettings(
    WidgetTester tester, {
    required FakeTodoNotificationGateway gateway,
    Brightness brightness = Brightness.light,
  }) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final database = AppDatabase.forTesting(NativeDatabase.memory());
    final settings = await tester.runAsync(SettingsService.create);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(database),
          settingsServiceProvider.overrideWith((_) async => settings!),
          todoNotificationGatewayProvider.overrideWithValue(gateway),
        ],
        child: MaterialApp(
          locale: const Locale('zh'),
          theme: expressiveTestTheme(brightness),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const TodoSettingsPage(),
        ),
      ),
    );
    await settle(tester);
    return database;
  }

  testWidgets(
    'Android settings expose exact alarm, battery optimization, and reliability actions',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final calls = <String>[];
      binding.defaultBinaryMessenger.setMockMethodCallHandler(_nativeChannel, (
        call,
      ) async {
        calls.add(call.method);
        return switch (call.method) {
          'isIgnoringBatteryOptimizations' => false,
          'requestExactAlarmsPermission' => true,
          'requestIgnoreBatteryOptimizations' => true,
          'openAutoStartSettings' => true,
          _ => null,
        };
      });

      final gateway = FakeTodoNotificationGateway()
        ..enabled = true
        ..exact = false;
      final database = await pumpSettings(tester, gateway: gateway);
      try {
        expect(find.text('通知权限'), findsOneWidget);
        expect(find.text('系统限制了准时闹钟，提醒可能晚几分钟'), findsOneWidget);
        expect(find.text('电池优化'), findsOneWidget);
        expect(find.text('受限制，点按开启'), findsOneWidget);

        // 显示分组多了“重复待办什么时候出现”一行，提醒分组往下挪。
        await tester.ensureVisible(find.text('通知权限'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('通知权限'));
        await tester.pumpAndSettle();
        expect(calls, contains('requestExactAlarmsPermission'));

        await tester.ensureVisible(find.text('电池优化'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('电池优化'));
        await tester.pumpAndSettle();
        expect(calls, contains('requestIgnoreBatteryOptimizations'));

        await Scrollable.ensureVisible(
          tester.element(find.text('提醒不准时？')),
          alignment: 0.5,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('提醒不准时？'));
        await tester.pumpAndSettle();

        expect(find.text('闹钟和提醒权限'), findsOneWidget);
        expect(find.text('自启动与后台管理'), findsOneWidget);

        await tester.tap(find.text('自启动与后台管理'));
        await tester.pumpAndSettle();
        expect(calls, contains('openAutoStartSettings'));
      } finally {
        await unmount(tester, database);
      }
    },
  );

  testWidgets(
    'Todo settings and reliability sheet render cleanly in dark theme',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      binding.defaultBinaryMessenger.setMockMethodCallHandler(_nativeChannel, (
        call,
      ) async {
        if (call.method == 'isIgnoringBatteryOptimizations') return true;
        return true;
      });

      final gateway = FakeTodoNotificationGateway()
        ..enabled = true
        ..exact = true;
      final database = await pumpSettings(
        tester,
        gateway: gateway,
        brightness: Brightness.dark,
      );
      try {
        expect(find.text('无限制'), findsOneWidget);
        expect(find.text('左滑操作'), findsOneWidget);
        expect(find.text('右滑操作'), findsOneWidget);
        await tester.tap(find.text('右滑操作'));
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: find.byType(BottomSheet),
            matching: find.text('无操作'),
          ),
          findsOneWidget,
        );
        await tester.tapAt(const Offset(10, 10));
        await tester.pumpAndSettle();
        await Scrollable.ensureVisible(
          tester.element(find.text('提醒不准时？')),
          alignment: 0.5,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('提醒不准时？'));
        await tester.pumpAndSettle();
        expect(find.text('已开启'), findsNWidgets(3));
      } finally {
        await unmount(tester, database);
      }
    },
  );
  testWidgets(
    'turning on the daily digest asks for notifications and reveals its time',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      binding.defaultBinaryMessenger.setMockMethodCallHandler(
        _nativeChannel,
        (call) async => true,
      );
      final gateway = FakeTodoNotificationGateway()..enabled = false;
      final database = await pumpSettings(tester, gateway: gateway);
      try {
        final container = ProviderScope.containerOf(
          tester.element(find.byType(TodoSettingsPage)),
        );
        expect(find.text('摘要时间'), findsNothing);

        await Scrollable.ensureVisible(
          tester.element(find.text('每日摘要')),
          alignment: 0.5,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('每日摘要'));
        await settle(tester);
        await tester.pumpAndSettle();

        expect(container.read(todoSettingsProvider).digestMinute, 8 * 60);
        expect(find.text('摘要时间'), findsOneWidget);
        expect(gateway.permissionRequests, 1);

        await tester.tap(find.text('每日摘要'));
        await settle(tester);
        await tester.pumpAndSettle();
        expect(container.read(todoSettingsProvider).digestMinute, isNull);
        expect(find.text('摘要时间'), findsNothing);
      } finally {
        await unmount(tester, database);
      }
    },
  );

  testWidgets(
    'mobile settings customize both swipe directions including none',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      binding.defaultBinaryMessenger.setMockMethodCallHandler(
        _nativeChannel,
        (call) async => true,
      );
      final gateway = FakeTodoNotificationGateway()
        ..enabled = true
        ..exact = true;
      final database = await pumpSettings(tester, gateway: gateway);
      try {
        final container = ProviderScope.containerOf(
          tester.element(find.byType(TodoSettingsPage)),
        );
        expect(find.text('左滑操作'), findsOneWidget);
        expect(find.text('右滑操作'), findsOneWidget);
        expect(find.text('删除'), findsOneWidget);
        expect(find.text('完成 / 恢复'), findsOneWidget);

        await tester.tap(find.text('左滑操作'));
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: find.byType(BottomSheet),
            matching: find.text('移到清单'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byType(BottomSheet),
            matching: find.text('更改优先级'),
          ),
          findsOneWidget,
        );
        await tester.tap(
          find.descendant(
            of: find.byType(BottomSheet),
            matching: find.text('无操作'),
          ),
        );
        await settle(tester);
        await tester.pumpAndSettle();
        expect(
          container.read(todoSettingsProvider).swipeLeft,
          TodoSwipeAction.none,
        );

        await tester.tap(find.text('右滑操作'));
        await tester.pumpAndSettle();
        await tester.tap(
          find.descendant(
            of: find.byType(BottomSheet),
            matching: find.text('更改优先级'),
          ),
        );
        await settle(tester);
        await tester.pumpAndSettle();
        expect(
          container.read(todoSettingsProvider).swipeRight,
          TodoSwipeAction.priority,
        );
        expect(find.text('无操作'), findsOneWidget);
        expect(find.text('更改优先级'), findsOneWidget);
      } finally {
        await unmount(tester, database);
      }
    },
  );

  testWidgets('desktop settings hide both swipe action rows', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    final gateway = FakeTodoNotificationGateway()
      ..enabled = true
      ..exact = true;
    final database = await pumpSettings(tester, gateway: gateway);
    try {
      expect(find.text('左滑操作'), findsNothing);
      expect(find.text('右滑操作'), findsNothing);
    } finally {
      await unmount(tester, database);
    }
  });
}
