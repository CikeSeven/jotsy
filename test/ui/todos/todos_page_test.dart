import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/todos/models/todo_settings.dart';
import 'package:node_diary/ui/todos/pages/todos_page.dart';
import 'package:node_diary/ui/todos/providers/todo_providers.dart';
import 'package:node_diary/ui/todos/sections/todo_detail_body.dart';
import 'package:node_diary/ui/todos/widgets/todo_detail_pane.dart';
import 'package:node_diary/ui/todos/widgets/todo_group_header.dart';
import 'package:node_diary/ui/todos/widgets/todo_labels.dart';
import 'package:node_diary/ui/todos/widgets/todo_tile.dart';
import 'package:node_diary/ui/todos/widgets/todo_complete_motion.dart';
import 'package:node_diary/ui/todos/widgets/todo_sidebar.dart';
import 'package:node_diary/ui/todos/widgets/todo_view_switcher.dart';
import 'package:node_diary/ui/widgets/expressive_menu/expressive_menu.dart';
import 'package:node_diary/ui/widgets/todo_check_box.dart';

import 'todos_page_harness.dart';

void main() {
  testWidgets('today shows overdue above today and hides undated todos', (
    tester,
  ) async {
    await pumpTodosPage(
      tester,
      seed: (db) async {
        await db.createTodo(const TodoInput(title: '没有日期'));
        await db.createTodo(TodoInput(title: '今天的', dueDate: todoToday));
        await db.createTodo(
          TodoInput(
            title: '上周的',
            dueDate: todoToday.subtract(const Duration(days: 7)),
          ),
        );
      },
    );
    final l10n = todoL10n(tester);
    expect(openTodoTitles(tester), <String>['上周的', '今天的']);
    expect(find.text(l10n.todoGroupOverdue), findsOneWidget);
    // 概览卡：还有 2 件，逾期 1。
    expect(find.text(l10n.todoHeroRemaining(2)), findsOneWidget);
    expect(find.text(l10n.todoHeroOverdue(1)), findsOneWidget);
    await unmountTodos(tester);
  });

  testWidgets('priority leads by default and shows only on the check box', (
    tester,
  ) async {
    await pumpTodosPage(
      tester,
      seed: (db) async {
        await db.createTodo(TodoInput(title: '没有优先级', dueDate: todoToday));
        await db.createTodo(
          TodoInput(
            title: '低优先级',
            dueDate: todoToday,
            priority: TodoPriority.low,
          ),
        );
        await db.createTodo(
          TodoInput(
            title: '高优先级',
            dueDate: todoToday,
            priority: TodoPriority.high,
          ),
        );
        final done = await db.createTodo(
          TodoInput(
            title: '做完的高优先级',
            dueDate: todoToday,
            priority: TodoPriority.high,
          ),
        );
        await db.completeTodo(done);
      },
    );
    // 没改过排序：默认按优先级，同一天里高的在前。
    expect(openTodoTitles(tester), <String>['高优先级', '低优先级', '没有优先级']);

    Finder inTile(String title, Finder finder) => find.descendant(
      of: find.ancestor(of: find.text(title), matching: find.byType(TodoTile)),
      matching: finder,
    );
    // 行上不另放优先级胶囊，只靠方框表达。
    expect(
      find.descendant(
        of: find.byType(TodoTile),
        matching: find.byIcon(FontAwesomeIcons.solidFlag.data),
      ),
      findsNothing,
    );

    // 有优先级的方框带淡底，没有的仍是空心细描边。
    TodoCheckBoxVisual box(String title) => tester.widget<TodoCheckBoxVisual>(
      inTile(title, find.byType(TodoCheckBoxVisual)),
    );
    expect(box('高优先级').tint, isNotNull);
    expect(box('高优先级').accent, isNot(box('低优先级').accent));
    expect(box('没有优先级').tint, isNull);
    expect(box('没有优先级').accent, isNull);
    await unmountTodos(tester);
  });

  testWidgets('ticking a todo collapses it, completes it and undo restores', (
    tester,
  ) async {
    final db = await pumpTodosPage(
      tester,
      seed: (db) async {
        await db.createTodo(TodoInput(title: '寄快递', dueDate: todoToday));
      },
    );
    final l10n = todoL10n(tester);
    await tester.tap(find.byType(TodoCheckBoxVisual));
    await tester.pump();
    // 勾选三拍（含停的一拍）播完后才开始收起，收起后才写库。
    await tester.pump(TodoCompleteMotion.check);
    expect((await todoRowTitled(tester, db, '寄快递')).completedAt, isNull);
    await tester.pump(TodoCompleteMotion.collapse);
    await settleTodos(tester);
    await settleTodos(tester);
    expect(openTodoTitles(tester), isEmpty);
    expect((await todoRowTitled(tester, db, '寄快递')).completedAt, isNotNull);
    expect(find.text(l10n.todoCompletedNotice), findsOneWidget);
    // 今天完成的出现在“今天已完成”组里。
    expect(find.text(l10n.todoGroupCompletedToday), findsOneWidget);

    await tester.tap(find.text(l10n.commonUndo));
    await settleTodos(tester);
    expect(openTodoTitles(tester), <String>['寄快递']);
    await unmountTodos(tester);
  });

  testWidgets('swiping right completes a todo, swiping left deletes one', (
    tester,
  ) async {
    final db = await pumpTodosPage(
      tester,
      seed: (db) async {
        await db.createTodo(TodoInput(title: '右滑完成', dueDate: todoToday));
        await db.createTodo(TodoInput(title: '左滑删除', dueDate: todoToday));
      },
    );
    await tester.drag(find.text('右滑完成'), const Offset(300, 0));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await settleTodos(tester);
    expect((await todoRowTitled(tester, db, '右滑完成')).completedAt, isNotNull);

    await tester.drag(find.text('左滑删除'), const Offset(-300, 0));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await settleTodos(tester);
    final open = await tester.runAsync(db.getOpenTodos);
    expect(open!.map((row) => row.title), isNot(contains('左滑删除')));
    await unmountTodos(tester);
  });

  testWidgets('the view sheet switches to a list', (tester) async {
    await pumpTodosPage(
      tester,
      todoSettings: const TodoSettings(defaultViewKey: 'today'),
      seed: (db) async {
        final list = await db.createTodoList(name: '工作');
        await db.createTodo(TodoInput(title: '开会', listId: list));
        await db.createTodo(const TodoInput(title: '买菜'));
      },
    );
    await tester.tap(find.byIcon(FontAwesomeIcons.angleDown.data).first);
    await settleTodos(tester);
    expect(find.text(todoL10n(tester).todoViewSheetTitle), findsOneWidget);
    await tester.tap(find.widgetWithText(TodoListNavRow, '工作'));
    await settleTodos(tester);
    expect(openTodoTitles(tester), <String>['开会']);
    await unmountTodos(tester);
  });

  testWidgets('more is a popup menu whose sort submenu stays open', (
    tester,
  ) async {
    await pumpTodosPage(
      tester,
      seed: (db) async {
        await db.createTodo(TodoInput(title: '买菜', dueDate: todoToday));
      },
    );
    final l10n = todoL10n(tester);
    Future<void> settleMenu() async {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 800));
    }

    await tester.tap(find.byTooltip(l10n.todoMore));
    await settleMenu();
    // 弹出菜单而不是底部面板：今天视图有排序与管理清单，没有清单专属的项。
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.byType(ExpressiveSubmenuItem), findsOneWidget);
    expect(find.text(l10n.todoListManage), findsOneWidget);
    expect(find.text(l10n.todoListDelete), findsNothing);

    await tester.tap(find.text(l10n.todoSortTitle));
    await settleMenu();
    final due = TodoLabels.sortMode(l10n, TodoSortMode.due);
    await tester.tap(find.text(due));
    await settleMenu();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(TodosPage)),
    );
    expect(container.read(todoSettingsProvider).sort, TodoSortMode.due);
    // 点了即生效、菜单保持打开，对勾移到新选的一项。
    final dueItem = tester.widget<ExpressiveMenuItem>(
      find.ancestor(
        of: find.text(due),
        matching: find.byType(ExpressiveMenuItem),
      ),
    );
    expect(dueItem.selected, isTrue);

    // 点外部先收回二级菜单，再点关掉菜单。
    await tester.tapAt(const Offset(200, 700));
    await settleMenu();
    expect(find.text(due), findsNothing);
    await tester.tapAt(const Offset(200, 700));
    await settleMenu();
    expect(find.text(l10n.todoListManage), findsNothing);
    await unmountTodos(tester);
  });

  testWidgets('long press selects rows and completes them in a batch', (
    tester,
  ) async {
    final selecting = <bool>[];
    final db = await pumpTodosPage(
      tester,
      onSelectionModeChanged: selecting.add,
      seed: (db) async {
        await db.createTodo(TodoInput(title: '甲', dueDate: todoToday));
        await db.createTodo(TodoInput(title: '乙', dueDate: todoToday));
        await db.createTodo(TodoInput(title: '丙', dueDate: todoToday));
      },
    );
    final l10n = todoL10n(tester);
    await tester.longPress(find.text('甲'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(selecting.last, isTrue);
    expect(find.text(l10n.todoSelectedCount(1)), findsOneWidget);
    await tester.tap(find.text('乙'));
    // 已选条数逐位滚动，停下后回到普通文字。
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text(l10n.todoSelectedCount(2)), findsOneWidget);

    await tester.tap(find.text(l10n.todoBatchActionComplete));
    await settleTodos(tester);
    expect(selecting.last, isFalse);
    expect(openTodoTitles(tester), <String>['丙']);
    expect(find.text(l10n.todoBatchCompleted(2)), findsOneWidget);

    await tester.tap(find.text(l10n.commonUndo));
    await settleTodos(tester);
    final open = await tester.runAsync(db.getOpenTodos);
    expect(open!.map((row) => row.title).toSet(), <String>{'甲', '乙', '丙'});
    await unmountTodos(tester);
  });

  testWidgets('inline add recognizes the date and list from the text', (
    tester,
  ) async {
    late String listId;
    final db = await pumpTodosPage(
      tester,
      seed: (db) async {
        listId = await db.createTodoList(name: '工作');
      },
    );
    final l10n = todoL10n(tester);
    await tester.tap(find.text(l10n.todoInlineAddHint));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.enterText(find.byType(TextField), '明天 交周报 #工作 !!!');
    await tester.pump();
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settleTodos(tester);
    final row = await todoRowTitled(tester, db, '交周报');
    expect(row.listId, listId);
    expect(row.priority, TodoPriority.high.index);
    expect(
      row.dueDate,
      formatAnniversaryDate(todoToday.add(const Duration(days: 1))),
    );
    // 输入框清空后留着，接着记下一条。
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      '',
    );
    await unmountTodos(tester);
  });

  testWidgets('the first inline add keeps the field focused for the next', (
    tester,
  ) async {
    final db = await pumpTodosPage(
      tester,
      todoSettings: const TodoSettings(defaultViewKey: 'today'),
    );
    final l10n = todoL10n(tester);
    await tester.tap(find.text(l10n.todoInlineAddHint));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.enterText(find.byType(TextField), '买菜');
    await tester.pump();
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settleTodos(tester);
    final row = await todoRowTitled(tester, db, '买菜');
    expect(row.dueDate, formatAnniversaryDate(todoToday));
    expect(openTodoTitles(tester), <String>['买菜']);
    // 列表从空到有一组，内联输入框换了位置也还是同一个：仍聚焦、接着记。
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.focusNode!.hasFocus, isTrue);
    expect(field.controller!.text, '');
    await unmountTodos(tester);
  });

  testWidgets('adding in the planned view dates it today so it shows up', (
    tester,
  ) async {
    final db = await pumpTodosPage(tester);
    final l10n = todoL10n(tester);
    await tester.tap(find.byIcon(FontAwesomeIcons.angleDown.data).first);
    await settleTodos(tester);
    await tester.tap(
      find.descendant(
        of: find.byType(TodoSmartViewGrid),
        matching: find.text(l10n.todoViewPlanned),
      ),
    );
    await settleTodos(tester);
    await tester.tap(find.text(l10n.todoInlineAddHint));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.enterText(find.byType(TextField), '交周报');
    await tester.pump();
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settleTodos(tester);
    // 计划只列有日期的待办：新建的带上今天，回车后就出现在“今天”组里。
    final row = await todoRowTitled(tester, db, '交周报');
    expect(row.dueDate, formatAnniversaryDate(todoToday));
    expect(openTodoTitles(tester), <String>['交周报']);
    expect(find.widgetWithText(TodoGroupHeader, l10n.todoGroupToday), findsOne);
    await unmountTodos(tester);
  });

  testWidgets('closing the keyboard releases the inline field and the gap', (
    tester,
  ) async {
    await pumpTodosPage(
      tester,
      seed: (db) async {
        await db.createTodo(TodoInput(title: '今天的', dueDate: todoToday));
      },
    );
    final l10n = todoL10n(tester);
    double viewportHeight() =>
        tester.getSize(find.byType(CustomScrollView)).height;
    final fullHeight = viewportHeight();

    await tester.tap(find.text(l10n.todoInlineAddHint));
    // 切换在重建的那一帧才开始，再推过 fast 的时长与移除旧子项的一帧。
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(find.text(l10n.todoInlineAddHint), findsNothing);
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pump();
    await tester.pump();
    expect(viewportHeight(), lessThan(fullHeight), reason: '列表让出键盘');

    // 用返回键 / 手势收起键盘：输入框失焦，空的就收回占位行，列表复原。
    tester.view.viewInsets = FakeViewPadding.zero;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(
      FocusManager.instance.primaryFocus?.context?.widget,
      isNot(isA<EditableText>()),
    );
    expect(find.text(l10n.todoInlineAddHint), findsOneWidget);
    expect(viewportHeight(), fullHeight);
    await unmountTodos(tester);
  });

  testWidgets('the overdue header moves every overdue todo to today', (
    tester,
  ) async {
    final db = await pumpTodosPage(
      tester,
      seed: (db) async {
        await db.createTodo(
          TodoInput(
            title: '交房租',
            dueDate: todoToday.subtract(const Duration(days: 2)),
            dueMinute: 9 * 60,
          ),
        );
      },
    );
    await tester.tap(find.text(todoL10n(tester).todoMoveOverdueToToday));
    await settleTodos(tester);
    final row = await todoRowTitled(tester, db, '交房租');
    expect(row.dueDate, formatAnniversaryDate(todoToday));
    expect(row.dueMinute, 9 * 60, reason: '各自的时刻保留');
    await unmountTodos(tester);
  });

  testWidgets('an empty up next view shows the empty hint', (tester) async {
    await pumpTodosPage(tester);
    final l10n = todoL10n(tester);
    expect(find.text(l10n.todoEmptyNext), findsOneWidget);
    expect(find.text(l10n.todoHeroNothing), findsOneWidget);
    await unmountTodos(tester);
  });

  testWidgets('tapping a row opens the detail sheet', (tester) async {
    await pumpTodosPage(
      tester,
      seed: (db) async {
        await db.createTodo(TodoInput(title: '写周报', dueDate: todoToday));
      },
    );
    await tester.tap(find.text('写周报'));
    await settleTodos(tester);
    expect(find.byType(TodoDetailBody), findsOneWidget);
    expect(find.byType(TodoDetailPane), findsNothing);
    await unmountTodos(tester);
  });

  testWidgets('wide desktop windows open details in the side pane', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    try {
      await pumpTodosPage(
        tester,
        width: 1280,
        height: 800,
        seed: (db) async {
          await db.createTodo(TodoInput(title: '写周报', dueDate: todoToday));
        },
      );
      await tester.tap(find.text('写周报'));
      await settleTodos(tester);
      expect(find.byType(TodoDetailPane), findsOneWidget);
      expect(find.byType(TodoSidebar), findsOneWidget);
      expect(tester.takeException(), isNull);
      await unmountTodos(tester);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  for (final locale in AppLocalizations.supportedLocales) {
    testWidgets('fits 320dp without overflow (${locale.languageCode})', (
      tester,
    ) async {
      await pumpTodosPage(
        tester,
        width: 320,
        locale: locale,
        brightness: Brightness.dark,
        seed: (db) async {
          final list = await db.createTodoList(name: '一个名字很长很长的清单');
          await db.createTodo(
            TodoInput(
              title: '一条标题很长很长很长很长很长很长很长很长很长的待办',
              listId: list,
              priority: TodoPriority.high,
              dueDate: todoToday,
              dueMinute: 15 * 60,
              reminders: const <TodoReminder>[TodoReminder.beforeDue(15)],
              steps: const <TodoStep>[TodoStep(id: 'a', title: '一步')],
              note: '备注',
            ),
          );
          await db.createTodo(
            TodoInput(
              title: '逾期',
              dueDate: todoToday.subtract(const Duration(days: 3)),
            ),
          );
        },
      );
      expect(tester.takeException(), isNull);
      // 多选态的页头与操作栏同样不溢出。
      await tester.longPress(find.text('逾期'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.takeException(), isNull);
      await unmountTodos(tester);
    });
  }
}
