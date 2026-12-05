import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/services/app_service.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/todos/controllers/todo_habit_actions.dart';
import 'package:node_diary/ui/todos/providers/todo_reminder_providers.dart';

import '../../support/expressive_test_theme.dart';

void main() {
  for (final brightness in Brightness.values) {
    testWidgets('edits and saves reminders at 400dp in ${brightness.name}', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(400, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      String? saved;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            todoNotificationGatewayProvider.overrideWithValue(null),
          ],
          child: MaterialApp(
            locale: const Locale('zh'),
            theme: expressiveTestTheme(brightness),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(alwaysUse24HourFormat: true),
              child: child!,
            ),
            home: Scaffold(
              body: Consumer(
                builder: (context, ref, _) => TextButton(
                  onPressed: () => unawaited(
                    createTodoHabitFlow(context, ref).then((id) => saved = id),
                  ),
                  child: const Text('测试入口'),
                ),
              ),
            ),
          ),
        ),
      );

      Future<void> tap(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.pumpAndSettle();
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      Future<void> pick(Finder finder, int hour) async {
        await tap(finder);
        final dialog = find.byType(TimePickerDialog);
        expect(dialog, findsOneWidget);
        Navigator.of(
          tester.element(dialog),
        ).pop(TimeOfDay(hour: hour, minute: 0));
        await tester.pumpAndSettle();
      }

      await tap(find.text('测试入口'));
      expect(find.text('间隔提醒'), findsNothing, reason: '打勾型');
      await tap(find.text('喝水 2000 ml'));

      // 开启定时提醒（默认 21:00），再加 8:00 与 12:00 满 3 个后隐藏“添加时间”。
      await tap(find.text('定时提醒'));
      final add = find.text('添加时间');
      Finder chip(String time) => find.widgetWithText(InputChip, time);
      expect(chip('21:00'), findsOneWidget);
      await pick(chip('21:00'), 20);
      await pick(chip('20:00'), 21);
      await pick(add, 8);
      await pick(add, 12);
      expect(add, findsNothing);
      expect(find.byType(InputChip), findsNWidgets(3));
      final remove = find.descendant(
        of: chip('08:00'),
        matching: find.byTooltip('移除提醒'),
      );
      await tap(remove);
      expect(add, findsOneWidget);
      expect(chip('08:00'), findsNothing);

      await tap(find.text('至多'));
      expect(find.text('间隔提醒'), findsNothing);
      await tap(find.text('至少'));
      await tap(find.text('间隔提醒'));
      expect(find.text('每 2 小时 · 09:00–21:00 · 进度落后才提醒'), findsOneWidget);
      await tap(find.text('3 小时'));
      await pick(find.text('开始 09:00'), 10);
      await pick(find.text('结束 21:00'), 22);
      expect(find.text('每 3 小时 · 10:00–22:00 · 进度落后才提醒'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.runAsync(() async {
        await tap(find.text('保存'));
        for (var i = 0; i < 50 && saved == null; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        final row = await db.getTodo(saved!);
        final reminders = TodoHabit.decode(row!.habit)!.reminders;
        expect(reminders.fixedMinutes, [720, 1260]);
        expect(reminders.intervalEnabled, isTrue);
        expect(reminders.intervalMinutes, 180);
        expect(reminders.startMinute, 600);
        expect(reminders.endMinute, 1320);
      });
      expect(tester.takeException(), isNull);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));
  }
}
