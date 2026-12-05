import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/services/app_service.dart';
import 'package:node_diary/core/services/settings_service.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/diaries/widgets/diary_swipe_action_item.dart';
import 'package:node_diary/ui/todos/models/todo_settings.dart';
import 'package:node_diary/ui/todos/controllers/todo_focus_controller.dart';
import 'package:node_diary/ui/todos/controllers/todo_focus_sound.dart';
import 'package:node_diary/ui/todos/pages/todo_focus_page.dart';
import 'package:node_diary/ui/todos/pages/todos_page.dart';
import 'package:node_diary/ui/todos/providers/todo_reminder_providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/expressive_test_theme.dart';
import '../../support/fake_todo_focus_sound.dart';
import '../../support/fake_todo_notifications.dart';
import 'todos_page_harness.dart';

/// 待办页自定义左右侧滑动作：完成 / 恢复、改期、移到清单、更改优先级、开始
/// 专注（专注计时关着时不生效）、删除、无操作（含释放给外层 PageView 与双侧无操作不挂侧滑包装）。
void main() {
  Future<void> settleMotion(WidgetTester tester) async {
    await settleTodos(tester);
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('swiping right reschedules without collapsing the row', (
    tester,
  ) async {
    final db = await pumpTodosPage(
      tester,
      todoSettings: const TodoSettings(swipeRight: TodoSwipeAction.reschedule),
      seed: (db) async {
        await db.createTodo(TodoInput(title: '体检', dueDate: todoToday));
      },
    );
    final l10n = todoL10n(tester);
    await tester.drag(find.text('体检'), const Offset(300, 0));
    await settleMotion(tester);
    expect(find.text(l10n.todoDueTomorrow), findsOneWidget);
    await tester.tap(find.text(l10n.todoDueTomorrow));
    await settleMotion(tester);
    final row = await todoRowTitled(tester, db, '体检');
    expect(
      row.dueDate,
      formatAnniversaryDate(todoToday.add(const Duration(days: 1))),
    );
    await unmountTodos(tester);
  });

  testWidgets('swiping left moves a todo to another list with undo', (
    tester,
  ) async {
    late String workId;
    final db = await pumpTodosPage(
      tester,
      todoSettings: const TodoSettings(swipeLeft: TodoSwipeAction.moveToList),
      seed: (db) async {
        workId = await db.createTodoList(name: '工作');
        await db.createTodo(TodoInput(title: '整理文档', dueDate: todoToday));
      },
    );
    final l10n = todoL10n(tester);
    await tester.drag(find.text('整理文档'), const Offset(-300, 0));
    await settleMotion(tester);
    await tester.tap(
      find.descendant(of: find.byType(BottomSheet), matching: find.text('工作')),
    );
    await settleMotion(tester);
    expect((await todoRowTitled(tester, db, '整理文档')).listId, workId);

    // 撤销恢复回收集箱。
    await tester.tap(find.text(l10n.commonUndo));
    await settleMotion(tester);
    expect((await todoRowTitled(tester, db, '整理文档')).listId, isNull);
    await unmountTodos(tester);
  });

  testWidgets(
    'swiping right changes priority via sheet with undo in dark mode',
    (tester) async {
      final db = await pumpTodosPage(
        tester,
        brightness: Brightness.dark,
        todoSettings: const TodoSettings(swipeRight: TodoSwipeAction.priority),
        seed: (db) async {
          await db.createTodo(TodoInput(title: '交税', dueDate: todoToday));
        },
      );
      final l10n = todoL10n(tester);
      await tester.drag(find.text('交税'), const Offset(300, 0));
      await settleMotion(tester);
      await tester.tap(
        find.descendant(
          of: find.byType(BottomSheet),
          matching: find.text(l10n.todoPriorityHigh),
        ),
      );
      await settleMotion(tester);
      expect(
        (await todoRowTitled(tester, db, '交税')).priority,
        TodoPriority.high.index,
      );

      await tester.tap(find.text(l10n.commonUndo));
      await settleMotion(tester);
      expect(
        (await todoRowTitled(tester, db, '交税')).priority,
        TodoPriority.none.index,
      );
      await unmountTodos(tester);
    },
  );

  testWidgets('swiping left completes and swiping right deletes when swapped', (
    tester,
  ) async {
    final db = await pumpTodosPage(
      tester,
      todoSettings: const TodoSettings(
        swipeLeft: TodoSwipeAction.complete,
        swipeRight: TodoSwipeAction.delete,
      ),
      seed: (db) async {
        await db.createTodo(TodoInput(title: '甲', dueDate: todoToday));
        await db.createTodo(TodoInput(title: '乙', dueDate: todoToday));
      },
    );
    await tester.drag(find.text('甲'), const Offset(-300, 0));
    await settleMotion(tester);
    expect((await todoRowTitled(tester, db, '甲')).completedAt, isNotNull);

    await tester.drag(find.text('乙'), const Offset(300, 0));
    await settleMotion(tester);
    final open = await tester.runAsync(db.getOpenTodos);
    expect(open!.where((row) => row.title == '乙'), isEmpty);
    await unmountTodos(tester);
  });

  testWidgets('setting both swipe actions to none omits swipe wrapper', (
    tester,
  ) async {
    final db = await pumpTodosPage(
      tester,
      todoSettings: const TodoSettings(
        swipeLeft: TodoSwipeAction.none,
        swipeRight: TodoSwipeAction.none,
      ),
      seed: (db) async {
        await db.createTodo(TodoInput(title: '静置', dueDate: todoToday));
      },
    );
    expect(find.byType(DiarySwipeActionItem), findsNothing);
    await tester.drag(find.text('静置'), const Offset(-300, 0));
    await settleMotion(tester);
    await tester.drag(find.text('静置'), const Offset(300, 0));
    await settleMotion(tester);
    final row = await todoRowTitled(tester, db, '静置');
    expect(row.completedAt, isNull);
    await unmountTodos(tester);
  });

  testWidgets(
    'a direction set to none passes drags through to outer PageView',
    (tester) async {
      tester.view.physicalSize = const Size(400, 860);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final settings = await SettingsService.create();
      await settings.setTodoSettingsRaw(
        const TodoSettings(
          swipeLeft: TodoSwipeAction.none,
          swipeRight: TodoSwipeAction.complete,
        ).encode(),
      );
      await tester.runAsync(
        () => db.createTodo(TodoInput(title: '买牛奶', dueDate: todoToday)),
      );
      final controller = PageController(initialPage: 1);
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            settingsServiceProvider.overrideWith((_) async => settings),
          ],
          child: MaterialApp(
            locale: const Locale('zh'),
            theme: expressiveTestTheme(Brightness.light),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: PageView(
                controller: controller,
                children: const <Widget>[
                  Center(child: Text('prev-tab')),
                  TodosPage(),
                  Center(child: Text('next-tab')),
                ],
              ),
            ),
          ),
        ),
      );
      await settleTodos(tester);

      // 左滑设为无操作：在待办行上左滑交给外层 PageView 翻到下一页，条目未变。
      await tester.drag(find.text('买牛奶'), const Offset(-300, 0));
      await settleMotion(tester);
      expect(controller.page?.round(), 2);
      expect((await todoRowTitled(tester, db, '买牛奶')).completedAt, isNull);

      // 切回待办页后，右滑仍可触发完成。
      controller.jumpToPage(1);
      await settleMotion(tester);
      await tester.drag(find.text('买牛奶'), const Offset(300, 0));
      await settleMotion(tester);
      expect((await todoRowTitled(tester, db, '买牛奶')).completedAt, isNotNull);
      await unmountTodos(tester);
    },
  );

  group('swipe to focus', () {
    Future<AppDatabase> pumpFocus(WidgetTester tester, {required bool on}) =>
        pumpTodosPage(
          tester,
          todoSettings: const TodoSettings(swipeLeft: TodoSwipeAction.focus),
          prepare: (SettingsService settings) => settings.setAppFeaturesRaw(
            on ? '{"todos":true}' : '{"todos":true,"todoFocus":false}',
          ),
          seed: (db) async {
            await db.createTodo(TodoInput(title: '体检', dueDate: todoToday));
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

    testWidgets('starts focus on that todo and keeps the row', (tester) async {
      await pumpFocus(tester, on: true);
      // 专注页盖住待办页后就找不到待办页了：先取好文案。
      final l10n = todoL10n(tester);
      await tester.drag(find.text('体检'), const Offset(-300, 0));
      await settleMotion(tester);
      expect(find.byType(TodoFocusPage), findsOneWidget);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(TodoFocusPage)),
      );
      expect(container.read(todoFocusProvider).run?.title, '体检');
      await tester.tap(find.byTooltip(l10n.commonBack).last);
      await settleMotion(tester);
      expect(openTodoTitles(tester), <String>['体检']);
      await unmountTodos(tester);
    });

    testWidgets('does nothing while the focus timer is off', (tester) async {
      await pumpFocus(tester, on: false);
      await tester.drag(find.text('体检'), const Offset(-300, 0));
      await settleMotion(tester);
      expect(find.byType(TodoFocusPage), findsNothing);
      expect(openTodoTitles(tester), <String>['体检']);
      await unmountTodos(tester);
    });

    test('the setting falls back to none while the timer is off', () {
      expect(
        TodoSwipeAction.focus.effective(focusEnabled: false),
        TodoSwipeAction.none,
      );
      expect(
        TodoSwipeAction.focus.effective(focusEnabled: true),
        TodoSwipeAction.focus,
      );
      expect(
        TodoSwipeAction.delete.effective(focusEnabled: false),
        TodoSwipeAction.delete,
      );
      final decoded = TodoSettings.decode(
        const TodoSettings(swipeLeft: TodoSwipeAction.focus).encode(),
      );
      expect(decoded.swipeLeft, TodoSwipeAction.focus);
    });
  });
}
