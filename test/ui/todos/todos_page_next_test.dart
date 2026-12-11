import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/ui/todos/viewmodels/todo_groups.dart';
import 'package:node_diary/ui/todos/widgets/todo_group_header.dart';

import 'todos_page_harness.dart';

/// 待办页的“接下来”视图（默认视图）：下周才截止的事今天就看得见，没有日期
/// 与还没到显示时机的折着，刚建的一条落进折着的组时展开那一组。
void main() {
  DateTime day(int offset) =>
      DateTime(todoToday.year, todoToday.month, todoToday.day + offset);

  List<TodoGroupKind> headers(WidgetTester tester) => tester
      .widgetList<TodoGroupHeader>(find.byType(TodoGroupHeader))
      .map((TodoGroupHeader header) => header.group.kind)
      .toList();

  testWidgets('opens on up next with everything coming up', (tester) async {
    final weekly = TodoRepeatRule(
      frequency: TodoRepeatFrequency.weekly,
      anchor: day(5),
    );
    await pumpTodosPage(
      tester,
      height: 1200,
      seed: (AppDatabase db) async {
        await db.createTodo(TodoInput(title: '季度报告', dueDate: day(5)));
        await db.createTodo(TodoInput(title: '交房租', dueDate: day(0)));
        await db.createTodo(const TodoInput(title: '读书'));
        await db.createTodo(
          TodoInput(title: '周会', dueDate: day(5), repeat: weekly),
        );
      },
    );
    final l10n = todoL10n(tester);
    expect(find.text(l10n.todoViewNext), findsWidgets);
    // 截止在几天后的一次性待办今天就在列表里，写出还剩几天。
    expect(openTodoTitles(tester), <String>['交房租', '季度报告']);
    expect(find.textContaining(l10n.todoDueDaysLeft('', 5)), findsOneWidget);
    expect(headers(tester), <TodoGroupKind>[
      TodoGroupKind.today,
      TodoGroupKind.soon,
      TodoGroupKind.noDate,
      TodoGroupKind.waiting,
    ]);
    expect(find.text(l10n.todoHeroSoon(1)), findsOneWidget);

    // 点开“稍后出现”：重复待办写着哪天起显示。
    await tester.tap(
      find.widgetWithText(TodoGroupHeader, l10n.todoGroupWaiting),
    );
    await settleTodos(tester);
    expect(openTodoTitles(tester), contains('周会'));
    await unmountTodos(tester);
  });

  testWidgets('a new undated todo unfolds the no-date group', (tester) async {
    final db = await pumpTodosPage(
      tester,
      seed: (AppDatabase db) async {
        await db.createTodo(const TodoInput(title: '读书'));
      },
    );
    final l10n = todoL10n(tester);
    expect(openTodoTitles(tester), isEmpty, reason: '没有日期的一组默认折着');

    await tester.tap(find.text(l10n.todoInlineAddHint));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.enterText(find.byType(TextField), '买菜');
    await tester.pump();
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settleTodos(tester);
    final row = await todoRowTitled(tester, db, '买菜');
    expect(row.dueDate, isNull, reason: '“接下来”不预填日期');
    expect(openTodoTitles(tester), containsAll(<String>['买菜', '读书']));
    await unmountTodos(tester);
  });
}
