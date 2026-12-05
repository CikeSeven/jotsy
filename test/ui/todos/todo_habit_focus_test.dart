import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/services/settings_service.dart';
import 'package:node_diary/ui/todos/controllers/todo_focus_controller.dart';
import 'package:node_diary/ui/todos/controllers/todo_focus_sound.dart';
import 'package:node_diary/ui/todos/pages/todo_focus_page.dart';
import 'package:node_diary/ui/todos/providers/todo_reminder_providers.dart';
import 'package:node_diary/core/services/todo_reminders/todo_habit_format.dart';

import '../../support/fake_todo_focus_sound.dart';
import '../../support/fake_todo_notifications.dart';
import 'todos_page_harness.dart';

/// 计时打卡与专注：专注页“关联待办”里列出计时打卡，选它专注、结束后把分钟
/// 数记成一笔；计时打卡的详情里有“开始专注”，数值打卡与专注计时关着时没有。
void main() {
  final start = DateTime(2026, 11, 28, 9);
  late DateTime clock;
  final meditate = TodoHabit(
    kind: TodoHabitKind.duration,
    goal: 15,
    presets: const <double>[5],
  );

  Future<void> settle(WidgetTester tester) async {
    await settleTodos(tester);
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<(AppDatabase, String)> pump(
    WidgetTester tester, {
    TodoHabit? habit,
    bool focusOn = true,
  }) async {
    clock = start;
    late String id;
    final db = await pumpTodosPage(
      tester,
      // 默认 400dp 宽：准备态进计时的操控栏在窄屏上不能溢出。
      height: 1100,
      now: () => clock,
      prepare: (SettingsService settings) => settings.setAppFeaturesRaw(
        focusOn ? '{"todos":true}' : '{"todos":true,"todoFocus":false}',
      ),
      seed: (AppDatabase db) async {
        id = await db.createTodoHabit(
          TodoHabitInput(title: '冥想', habit: habit ?? meditate),
        );
      },
      overrides: [
        todoNotificationGatewayProvider.overrideWithValue(
          FakeTodoNotificationGateway(),
        ),
        todoFocusSoundEngineProvider.overrideWithValue(
          FakeTodoFocusSoundEngine(),
        ),
      ],
    );
    return (db, id);
  }

  Future<List<TodoCheckinRow>> checkins(WidgetTester tester, AppDatabase db) =>
      tester.runAsync(() => db.watchAllTodoCheckins().first).then((r) => r!);

  testWidgets('pick a duration habit on the focus page; stopping logs it', (
    tester,
  ) async {
    final (db, id) = await pump(tester);
    final l10n = todoL10n(tester);
    await tester.tap(find.byTooltip(l10n.todoFocusTodayCardSetup));
    await settle(tester);
    expect(find.byType(TodoFocusPage), findsOneWidget);

    await tester.tap(find.text(l10n.todoFocusNoTodoTitle));
    await settle(tester);
    final meta = l10n.todoFocusHabitPickerMeta(
      TodoHabitFormat.progress(l10n, meditate, 0, 15),
    );
    expect(find.text(meta), findsOneWidget);
    await tester.tap(find.text('冥想').last);
    await settle(tester);
    await tester.tap(find.text(l10n.todoFocusStartAction));
    await settle(tester);

    final container = ProviderScope.containerOf(
      tester.element(find.byType(TodoFocusPage)),
    );
    expect(container.read(todoFocusProvider).run?.todoId, id);
    clock = start.add(const Duration(minutes: 10, seconds: 20));
    await container.read(todoFocusProvider.notifier).stop();
    await settle(tester);
    final rows = await checkins(tester, db);
    expect(rows.single.value, 10);
    expect(
      (jsonDecode(rows.single.metadata) as Map)['focusSessionId'],
      isA<String>(),
    );
    await unmountTodos(tester);
  });

  testWidgets('a duration habit offers focus in its details', (tester) async {
    final (_, id) = await pump(tester);
    final l10n = todoL10n(tester);
    await tester.tap(find.text('冥想'));
    await settle(tester);
    final button = find.text(l10n.todoFocusAction);
    expect(button, findsOneWidget);
    await tester.tap(button);
    await settle(tester);
    expect(find.byType(TodoFocusPage), findsOneWidget);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(TodoFocusPage)),
    );
    expect(container.read(todoFocusProvider).run?.todoId, id);
    // 关联卡上写“打卡 · 累计专注 …”，不写“收集箱”。
    expect(find.textContaining('${l10n.todoViewHabits} · '), findsOneWidget);

    // 返回待办页再次打开该打卡详情：专注进行中时按钮显示“专注中”而非“开始专注”，
    // 且点按直接回到专注页不打断会话。
    Navigator.of(tester.element(find.byType(TodoFocusPage))).pop();
    await settle(tester);
    expect(find.text(l10n.todoHabitFocusing), findsAtLeastNWidgets(1));
    expect(find.text(l10n.todoFocusAction), findsNothing);
    await tester.tap(find.text(l10n.todoHabitFocusing).last);
    await settle(tester);
    expect(find.byType(TodoFocusPage), findsOneWidget);
    await unmountTodos(tester);
  });

  Future<void> expectNoFocusButton(WidgetTester tester) async {
    final l10n = todoL10n(tester);
    await tester.tap(find.text('冥想'));
    await settle(tester);
    expect(find.text(l10n.todoHabitLogCustom), findsOneWidget);
    expect(find.text(l10n.todoFocusAction), findsNothing);
    await unmountTodos(tester);
  }

  testWidgets('no focus button for an amount habit', (tester) async {
    await pump(
      tester,
      habit: TodoHabit(kind: TodoHabitKind.amount, goal: 2000, unit: 'ml'),
    );
    await expectNoFocusButton(tester);
  });

  testWidgets('no focus button while the focus timer is off', (tester) async {
    await pump(tester, focusOn: false);
    await expectNoFocusButton(tester);
  });

  testWidgets(
    'finished focus on a duration habit does not offer complete-todo button',
    (tester) async {
      final (db, id) = await pump(tester);
      final l10n = todoL10n(tester);
      await tester.tap(find.text('冥想'));
      await settle(tester);
      await tester.tap(find.text(l10n.todoFocusAction));
      await settle(tester);
      expect(find.byType(TodoFocusPage), findsOneWidget);

      final container = ProviderScope.containerOf(
        tester.element(find.byType(TodoFocusPage)),
      );
      clock = start.add(const Duration(minutes: 26));
      await container.read(todoFocusProvider.notifier).check();
      await settle(tester);

      expect(find.text(l10n.todoFocusDoneTitle), findsOneWidget);
      expect(find.text('冥想'), findsOneWidget);
      expect(find.text(l10n.todoFocusCompleteTodo), findsNothing);
      expect(find.text(l10n.todoFocusTodoCompleted), findsNothing);
      final row = await tester.runAsync(() => db.getTodo(id));
      expect(row?.completedAt, isNull, reason: '计时打卡专注走完不会结束打卡');
      expect((await checkins(tester, db)).single.value, 25);
      await unmountTodos(tester);
    },
  );
}
