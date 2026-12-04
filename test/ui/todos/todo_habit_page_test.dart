import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/ui/todos/models/todo_settings.dart';
import 'package:node_diary/ui/todos/widgets/todo_habit_ring.dart';
import 'package:node_diary/ui/todos/widgets/todo_habit_row.dart';
import 'package:node_diary/ui/todos/widgets/todo_habit_tile.dart';

import 'todos_page_harness.dart';

/// 打卡在待办页里的样子：今天视图的“今日打卡”与“打卡”视图。

Future<String> _seedHabit(AppDatabase db, String title, TodoHabit habit) =>
    db.createTodoHabit(TodoHabitInput(title: title, habit: habit));

Future<List<TodoCheckinRow>> _checkins(WidgetTester tester, AppDatabase db) =>
    tester.runAsync(() => db.watchAllTodoCheckins().first).then((r) => r!);

void main() {
  testWidgets('今天视图列出今日打卡，点小圆钮记一笔快捷加量并可撤销', (tester) async {
    final db = await pumpTodosPage(
      tester,
      seed: (db) => _seedHabit(
        db,
        '喝水',
        TodoHabit(
          kind: TodoHabitKind.amount,
          goal: 2000,
          unit: 'ml',
          presets: const <double>[250, 500],
        ),
      ),
    );
    expect(find.text('今日打卡'), findsOneWidget);
    expect(find.text('0/1'), findsOneWidget);
    expect(find.text('0 / 2000 ml'), findsOneWidget);

    await tester.tap(find.byType(TodoHabitQuickButton));
    await settleTodos(tester);
    var rows = await _checkins(tester, db);
    expect(rows.map((row) => row.value), <double>[250]);
    expect(find.text('250 / 2000 ml'), findsOneWidget);
    expect(find.text('已记录 250 ml'), findsOneWidget);

    await tester.tap(find.text('撤销'));
    await settleTodos(tester);
    rows = await _checkins(tester, db);
    expect(rows, isEmpty, reason: '撤销删掉刚记的那一笔');
    await unmountTodos(tester);
  });

  testWidgets('打勾的打卡记满目标后进度环变成完成态，标题换成已完成', (tester) async {
    final db = await pumpTodosPage(
      tester,
      seed: (db) =>
          _seedHabit(db, '吃维生素', TodoHabit(kind: TodoHabitKind.check, goal: 1)),
    );
    TodoHabitRing ring() =>
        tester.widget<TodoHabitRing>(find.byType(TodoHabitRing));
    expect(ring().settled, isFalse);

    await tester.tap(find.byType(TodoHabitQuickButton));
    await settleTodos(tester);
    expect((await _checkins(tester, db)), hasLength(1));
    expect(ring().settled, isTrue);
    expect(find.text('今日打卡已完成'), findsOneWidget);
    // 计数逐位滚动，停稳后才是普通文字。
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('1/1'), findsOneWidget);
    await unmountTodos(tester);
  });

  testWidgets('今天不是要求日、或已结束的打卡不出现在今天视图', (tester) async {
    final today = todoToday.weekday;
    final otherDay = today == DateTime.monday
        ? DateTime.tuesday
        : DateTime.monday;
    await pumpTodosPage(
      tester,
      seed: (db) async {
        await _seedHabit(
          db,
          '游泳',
          TodoHabit(
            kind: TodoHabitKind.check,
            goal: 1,
            schedule: TodoHabitSchedule.weekdays(<int>[otherDay]),
          ),
        );
        final id = await _seedHabit(
          db,
          '早起',
          TodoHabit(kind: TodoHabitKind.check, goal: 1),
        );
        await db.setTodoHabitEnded(id, ended: true);
      },
    );
    expect(find.text('今日打卡'), findsNothing);
    expect(find.byType(TodoHabitTile), findsNothing);
    await unmountTodos(tester);
  });

  testWidgets('打卡视图列出进行中的打卡，已结束的另起一组', (tester) async {
    await pumpTodosPage(
      tester,
      todoSettings: const TodoSettings(defaultViewKey: 'habits'),
      seed: (db) async {
        await _seedHabit(
          db,
          '阅读',
          TodoHabit(kind: TodoHabitKind.duration, goal: 30),
        );
        final id = await _seedHabit(
          db,
          '早起',
          TodoHabit(kind: TodoHabitKind.check, goal: 1),
        );
        await db.setTodoHabitEnded(id, ended: true);
      },
    );
    expect(find.byType(TodoHabitRow), findsNWidgets(2));
    expect(find.text('已结束 · 1'), findsOneWidget);
    expect(find.text('今天还有 1 个'), findsOneWidget);
    // 已结束的没有记一次的圆钮。
    expect(find.byType(TodoHabitQuickButton), findsOneWidget);
    await unmountTodos(tester);
  });

  testWidgets('打卡视图没有打卡时是空状态', (tester) async {
    await pumpTodosPage(
      tester,
      todoSettings: const TodoSettings(defaultViewKey: 'habits'),
    );
    expect(find.text('还没有打卡'), findsOneWidget);
    expect(find.byType(TodoHabitRow), findsNothing);
    await unmountTodos(tester);
  });

  testWidgets('点今日打卡的格子打开详情，详情里可补记前一天', (tester) async {
    final db = await pumpTodosPage(
      tester,
      height: 1200,
      seed: (db) => _seedHabit(
        db,
        '跑步',
        TodoHabit(
          kind: TodoHabitKind.amount,
          goal: 5,
          unit: 'km',
          presets: const <double>[1, 3],
        ),
      ),
    );
    await tester.tap(find.text('跑步'));
    await settleTodos(tester);
    expect(find.text('还差 5 km'), findsOneWidget);

    // 切到昨天再记 3 km：记在昨天，今天的进度不变。
    final today = todoToday;
    final yesterday = DateTime(today.year, today.month, today.day - 1);
    final label = '${DateFormat.E('zh').format(yesterday)} ${yesterday.day}';
    await tester.tap(find.widgetWithText(ChoiceChip, label));
    await settleTodos(tester);
    await tester.tap(find.text('+3'));
    await settleTodos(tester);
    final rows = await _checkins(tester, db);
    expect(rows, hasLength(1));
    expect(rows.single.day, formatAnniversaryDate(yesterday));
    expect(rows.single.value, 3);
    await unmountTodos(tester);
  });
}
