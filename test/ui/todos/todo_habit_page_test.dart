import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:intl/intl.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/services/editing_session_registry.dart';
import 'package:node_diary/core/services/settings_service.dart';
import 'package:node_diary/ui/todos/models/todo_settings.dart';
import 'package:node_diary/ui/todos/sections/todo_habit_today_section.dart';
import 'package:node_diary/ui/todos/viewmodels/todo_habit_board.dart';
import 'package:node_diary/ui/todos/widgets/todo_focus_banner.dart';
import 'package:node_diary/ui/todos/widgets/todo_focus_today_card.dart';
import 'package:node_diary/ui/todos/widgets/todo_habit_motion.dart';
import 'package:node_diary/ui/todos/widgets/todo_habit_ring.dart';
import 'package:node_diary/ui/todos/widgets/todo_habit_row.dart';
import 'package:node_diary/ui/todos/widgets/todo_habit_tile.dart';
import 'package:node_diary/ui/todos/widgets/todo_habit_week_hero.dart';
import 'package:node_diary/ui/todos/widgets/todo_today_hero.dart';
import 'package:node_diary/ui/todos/widgets/todo_view_switcher.dart';

import 'todos_page_harness.dart';

/// 打卡在待办页里的样子：今天视图的“今日打卡”与“打卡”视图（含明暗主题）。

Future<String> _seedHabit(AppDatabase db, String title, TodoHabit habit) =>
    db.createTodoHabit(TodoHabitInput(title: title, habit: habit));

Future<List<TodoCheckinRow>> _checkins(WidgetTester tester, AppDatabase db) =>
    tester.runAsync(() => db.watchAllTodoCheckins().first).then((r) => r!);

void main() {
  testWidgets('今天视图列出今日打卡，点快捷按钮静默记一笔，详情里删除/撤销原地变恢复且关闭后清理', (tester) async {
    final db = await pumpTodosPage(
      tester,
      height: 1200,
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
    expect(
      find.descendant(of: find.byType(TodoHabitTile), matching: find.text('0')),
      findsOneWidget,
    );
    expect(find.text('/ 2000 ml'), findsOneWidget);

    await tester.tap(find.byType(TodoHabitQuickButton));
    await settleTodos(tester);
    var rows = await _checkins(tester, db);
    expect(rows.map((row) => row.value), <double>[250]);
    expect(find.byType(SnackBar), findsNothing, reason: '点打卡快捷按钮不弹提示');
    expect(find.text('已记录 250 ml'), findsNothing);
    // 卡片数字逐位滚动，停稳后为完整文字。
    await tester.pump(const Duration(milliseconds: 800));
    expect(
      find.descendant(
        of: find.byType(TodoHabitTile),
        matching: find.text('250'),
      ),
      findsOneWidget,
    );

    // 打开详情：叉掉记录不弹提示，叉变为“恢复”并可原地还原。
    await tester.tap(find.text('喝水'));
    await settleTodos(tester);
    await tester.tap(find.byTooltip('删除'));
    await settleTodos(tester);
    expect(find.byType(SnackBar), findsNothing, reason: '删记录不弹提示');
    expect(await _checkins(tester, db), isEmpty);
    expect(find.byTooltip('恢复'), findsOneWidget);

    await tester.tap(find.byTooltip('恢复'));
    await settleTodos(tester);
    rows = await _checkins(tester, db);
    expect(rows.map((row) => row.value), <double>[250]);
    expect(find.byTooltip('删除'), findsOneWidget);

    // 点撤销上一笔：同样不弹提示且原地变成“恢复”，关闭再打开详情后清理掉。
    await tester.tap(find.byTooltip('撤销上一笔'));
    await settleTodos(tester);
    expect(find.byType(SnackBar), findsNothing);
    expect(await _checkins(tester, db), isEmpty);
    expect(find.byTooltip('恢复'), findsOneWidget);

    Navigator.of(tester.element(find.byTooltip('恢复'))).pop();
    await settleTodos(tester);
    await tester.tap(find.text('喝水'));
    await settleTodos(tester);
    expect(find.byTooltip('恢复'), findsNothing, reason: '关闭详情后已清理被删记录');
    expect(find.text('今天还没有记录，点上面的按钮记一笔。'), findsOneWidget);
    await unmountTodos(tester);
  });

  testWidgets('单次打勾打卡以胶囊呈现，点按切换完成态且计数滚动', (tester) async {
    final db = await pumpTodosPage(
      tester,
      seed: (db) =>
          _seedHabit(db, '吃维生素', TodoHabit(kind: TodoHabitKind.check, goal: 1)),
    );
    TodoHabitCheckMorph morph() =>
        tester.widget<TodoHabitCheckMorph>(find.byType(TodoHabitCheckMorph));
    expect(morph().checked, isFalse);

    await tester.tap(find.byType(TodoHabitCheckPill));
    await settleTodos(tester);
    expect((await _checkins(tester, db)), hasLength(1));
    expect(morph().checked, isTrue);
    expect(find.text('今日打卡已完成'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('1/1'), findsOneWidget);
    await unmountTodos(tester);
  });

  testWidgets('计量打卡记满目标后进度环变成完成态，标题换成已完成', (tester) async {
    final db = await pumpTodosPage(
      tester,
      seed: (db) => _seedHabit(
        db,
        '喝水',
        TodoHabit(
          kind: TodoHabitKind.amount,
          goal: 500,
          unit: 'ml',
          presets: const <double>[500],
        ),
      ),
    );
    TodoHabitRing ring() =>
        tester.widget<TodoHabitRing>(find.byType(TodoHabitRing));
    expect(ring().settled, isFalse);

    await tester.tap(find.byType(TodoHabitQuickButton));
    await settleTodos(tester);
    expect((await _checkins(tester, db)), hasLength(1));
    expect(ring().settled, isTrue);
    expect(find.text('今日打卡已完成'), findsOneWidget);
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
    expect(find.byType(TodoHabitCheckPill), findsNothing);
    await unmountTodos(tester);
  });

  for (final brightness in Brightness.values) {
    testWidgets('打卡视图展示本周概览卡、分段筛选与周进度行（${brightness.name}）', (tester) async {
      await pumpTodosPage(
        tester,
        brightness: brightness,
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
      expect(find.byType(TodoHabitWeekHero), findsOneWidget);
      expect(find.text('进行中 1'), findsOneWidget);
      expect(find.text('已结束 1'), findsOneWidget);
      expect(find.byType(TodoHabitRow), findsOneWidget);
      expect(find.text('阅读'), findsOneWidget);

      await tester.tap(find.text('已结束 1'));
      await settleTodos(tester);
      expect(find.byType(TodoHabitRow), findsOneWidget);
      expect(find.text('早起'), findsOneWidget);
      await unmountTodos(tester);
    });
  }

  testWidgets('打卡视图没有打卡时是空状态', (tester) async {
    await pumpTodosPage(
      tester,
      todoSettings: const TodoSettings(defaultViewKey: 'habits'),
    );
    expect(find.text('还没有打卡'), findsOneWidget);
    expect(find.byType(TodoHabitRow), findsNothing);
    await unmountTodos(tester);
  });

  testWidgets('点今日打卡的卡片打开详情，详情里展开补打卡可补记前一天', (tester) async {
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

    // 滚动到面板底部的“补打卡”并展开 7 天日期条，切到昨天再记 3 km。
    final backfill = find.text('补打卡');
    await tester.scrollUntilVisible(
      backfill,
      300,
      scrollable: find.byType(Scrollable).last,
      maxScrolls: 12,
    );
    await settleTodos(tester);
    await tester.tap(backfill);
    await settleTodos(tester);

    final today = todoToday;
    final yesterday = DateTime(today.year, today.month, today.day - 1);
    final label = '${DateFormat.E('zh').format(yesterday)} ${yesterday.day}';
    final chip = find.widgetWithText(ChoiceChip, label);
    await tester.ensureVisible(chip);
    await settleTodos(tester);
    await tester.tap(chip);
    await settleTodos(tester);

    final add3 = find.text('+3');
    await tester.ensureVisible(add3);
    await settleTodos(tester);
    await tester.tap(add3);
    await settleTodos(tester);
    final rows = await _checkins(tester, db);
    expect(rows, hasLength(1));
    expect(rows.single.day, formatAnniversaryDate(yesterday));
    expect(rows.single.value, 3);
    await unmountTodos(tester);
  });

  testWidgets('按周“至多”打卡未超量时仍保留在今日打卡，按周“至少”达成后隐藏', (tester) async {
    final today = DateTime(2026, 12, 3); // 周四
    final earlierThisWeek = DateTime(2026, 12, 1); // 周二
    await pumpTodosPage(
      tester,
      now: () => DateTime(2026, 12, 3, 10),
      seed: (db) async {
        await _seedHabit(
          db,
          '少喝咖啡',
          TodoHabit(
            kind: TodoHabitKind.amount,
            goal: 5,
            unit: '杯',
            mode: TodoHabitGoalMode.atMost,
            period: TodoHabitPeriod.week,
            presets: const <double>[1],
          ),
        );
        final runId = await _seedHabit(
          db,
          '每周跑步',
          TodoHabit(
            kind: TodoHabitKind.amount,
            goal: 10,
            unit: 'km',
            mode: TodoHabitGoalMode.atLeast,
            period: TodoHabitPeriod.week,
            presets: const <double>[5],
          ),
        );
        await db.addTodoCheckin(
          TodoCheckinInput(todoId: runId, day: earlierThisWeek, value: 10),
        );
      },
    );
    expect(find.text('今日打卡已完成'), findsOneWidget);
    expect(find.text('少喝咖啡'), findsOneWidget);
    expect(find.text('每周跑步'), findsNothing, reason: '本周目标已达成且今天未记录');

    // 验证每周任意 N 天的“至多”同样保留在今日打卡，而“至少”达标后隐藏。
    final board = TodoHabitBoard.build(
      habits: <TodoRow>[
        TodoRow(
          id: 1,
          todoId: 'atMostQuota',
          title: '控糖',
          note: '',
          priority: 0,
          reminders: '[]',
          steps: '[]',
          sortOrder: 0,
          metadata: '{}',
          habit: TodoHabit(
            kind: TodoHabitKind.amount,
            goal: 2,
            mode: TodoHabitGoalMode.atMost,
            schedule: TodoHabitSchedule.timesPerWeek(2),
          ).encode(),
          createdAt: DateTime(2026, 11, 30),
          updatedAt: DateTime(2026, 11, 30),
        ),
        TodoRow(
          id: 2,
          todoId: 'atLeastQuota',
          title: '健身',
          note: '',
          priority: 0,
          reminders: '[]',
          steps: '[]',
          sortOrder: 1,
          metadata: '{}',
          habit: TodoHabit(
            kind: TodoHabitKind.check,
            goal: 1,
            schedule: TodoHabitSchedule.timesPerWeek(1),
          ).encode(),
          createdAt: DateTime(2026, 11, 30),
          updatedAt: DateTime(2026, 11, 30),
        ),
      ],
      checkins: <TodoCheckinRow>[
        TodoCheckinRow(
          id: 1,
          checkinId: 'c1',
          todoId: 'atLeastQuota',
          day: formatAnniversaryDate(earlierThisWeek),
          value: 1,
          kind: 'log',
          metadata: '{}',
          createdAt: earlierThisWeek,
        ),
      ],
      today: today,
    );
    expect(board.byId('atMostQuota')!.dueToday, isTrue);
    expect(board.byId('atLeastQuota')!.dueToday, isFalse);
    await unmountTodos(tester);
  });

  testWidgets('编辑现有打卡期间登记 EditingSessionRegistry，保存与取消后均释放', (tester) async {
    addTearDown(EditingSessionRegistry.instance.debugReset);
    final db = await pumpTodosPage(
      tester,
      height: 1400,
      seed: (db) => _seedHabit(
        db,
        '喝水',
        TodoHabit(
          kind: TodoHabitKind.amount,
          goal: 2000,
          unit: 'ml',
          presets: const <double>[250],
        ),
      ),
    );
    expect(EditingSessionRegistry.instance.isEditing, isFalse);

    // 打开详情 -> 编辑打卡：编辑期间必须阻止局域网同步。
    await tester.tap(find.text('喝水'));
    await settleTodos(tester);
    await tester.tap(find.byTooltip('编辑打卡'));
    await settleTodos(tester);
    expect(find.text('编辑打卡'), findsOneWidget);
    expect(EditingSessionRegistry.instance.isEditing, isTrue);
    expect(
      EditingSessionRegistry.instance.activeEditorLabels,
      contains('todo-habit-edit'),
    );

    // 保存完成后释放阻塞，并写入新目标。
    await tester.enterText(find.widgetWithText(TextField, '2000'), '2500');
    await tester.pump();
    await tester.tap(find.text('保存'));
    await settleTodos(tester);
    expect(EditingSessionRegistry.instance.isEditing, isFalse);
    final updated = (await tester.runAsync(() => db.getTodoHabits()))!.single;
    expect(TodoHabit.decode(updated.habit)!.goal, 2500);

    // 再次打开编辑后取消（关闭面板）：同样释放阻塞。
    await tester.tap(find.byTooltip('编辑打卡'));
    await settleTodos(tester);
    expect(EditingSessionRegistry.instance.isEditing, isTrue);
    Navigator.of(tester.element(find.text('编辑打卡'))).pop();
    await settleTodos(tester);
    expect(EditingSessionRegistry.instance.isEditing, isFalse);
    await unmountTodos(tester);
  });

  testWidgets('打卡详情内记一笔静默不占撤销窗口；结束打卡后立即关闭面板，撤销窗口计数立刻归零', (tester) async {
    addTearDown(EditingSessionRegistry.instance.debugReset);
    await pumpTodosPage(
      tester,
      height: 1200,
      seed: (db) => _seedHabit(
        db,
        '喝水',
        TodoHabit(
          kind: TodoHabitKind.amount,
          goal: 2000,
          unit: 'ml',
          presets: const <double>[250],
        ),
      ),
    );
    expect(EditingSessionRegistry.instance.openUndoWindowCount, 0);

    await tester.tap(find.text('喝水'));
    await settleTodos(tester);
    final add250 = find.descendant(
      of: find.byType(HabitConnectedBar),
      matching: find.text('+250 ml'),
    );
    await tester.tap(add250);
    await settleTodos(tester);
    expect(
      EditingSessionRegistry.instance.openUndoWindowCount,
      0,
      reason: '静默记一笔不弹撤销提示，不占撤销窗口',
    );

    // 结束打卡仍弹面板内撤销提示，且“更多”菜单里不再重复出现“编辑”项；
    // 立即关闭面板后必须立刻释放撤销窗口。
    await tester.tap(find.byTooltip('更多').last);
    await settleTodos(tester);
    expect(find.text('编辑'), findsNothing, reason: '顶栏外部已有编辑铅笔按钮，更多菜单不重复');
    await tester.tap(find.text('结束打卡'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(
      EditingSessionRegistry.instance.openUndoWindowCount,
      greaterThan(0),
      reason: '面板内结束打卡的撤销提示显示期间应登记撤销窗口',
    );

    Navigator.of(tester.element(find.byTooltip('更多').last)).pop();
    await settleTodos(tester);
    expect(
      EditingSessionRegistry.instance.openUndoWindowCount,
      0,
      reason: '关闭面板后必须释放所有未结束的撤销窗口，不能阻塞同步',
    );
    await unmountTodos(tester);
  });

  testWidgets('详情页打卡记录按时间倒序展示，最新在最上面且撤销上一笔仍撤掉最上面一条', (tester) async {
    final db = await pumpTodosPage(
      tester,
      height: 1200,
      seed: (db) async {
        final id = await _seedHabit(
          db,
          '喝水',
          TodoHabit(
            kind: TodoHabitKind.amount,
            goal: 2000,
            unit: 'ml',
            presets: const <double>[250, 500],
          ),
        );
        await db.addTodoCheckin(
          TodoCheckinInput(
            todoId: id,
            day: todoToday,
            value: 250,
            at: DateTime(2026, 12, 5, 8, 15),
          ),
        );
        await db.addTodoCheckin(
          TodoCheckinInput(
            todoId: id,
            day: todoToday,
            value: 500,
            at: DateTime(2026, 12, 5, 12, 30),
          ),
        );
        await db.addTodoCheckin(
          TodoCheckinInput(
            todoId: id,
            day: todoToday,
            value: 100,
            at: DateTime(2026, 12, 5, 19, 45),
          ),
        );
      },
    );

    await tester.tap(find.text('喝水'));
    await settleTodos(tester);

    final latestY = tester.getCenter(find.text('19:45')).dy;
    final middleY = tester.getCenter(find.text('12:30')).dy;
    final earliestY = tester.getCenter(find.text('08:15')).dy;
    expect(latestY, lessThan(middleY), reason: '最新的记录应排在最上面');
    expect(middleY, lessThan(earliestY), reason: '更早的记录应排在更下面');

    final firstDeleteY = tester.getCenter(find.byTooltip('删除').first).dy;
    // 点撤销上一笔：应撤掉最新（最上面）那一条 +100 ml，且原地变成“恢复”。
    await tester.tap(find.byTooltip('撤销上一笔'));
    await settleTodos(tester);
    expect((await _checkins(tester, db)).map((r) => r.value), <double>[
      250,
      500,
    ]);
    expect(
      tester.getCenter(find.byTooltip('恢复')).dy,
      moreOrLessEquals(firstDeleteY, epsilon: 0.5),
    );
    await unmountTodos(tester);
  });

  testWidgets('同一秒多条打卡记录按倒序展示，点叉时精准原地删掉所点那一条且位置与高度不闪烁', (tester) async {
    final sameSecond = DateTime(2026, 12, 5, 18, 0, 10);
    final db = await pumpTodosPage(
      tester,
      height: 1200,
      seed: (db) async {
        final id = await _seedHabit(
          db,
          '喝水',
          TodoHabit(
            kind: TodoHabitKind.amount,
            goal: 2000,
            unit: 'ml',
            presets: const <double>[250, 500],
          ),
        );
        await db.addTodoCheckin(
          TodoCheckinInput(
            todoId: id,
            day: todoToday,
            value: 250,
            at: sameSecond,
          ),
        );
        await db.addTodoCheckin(
          TodoCheckinInput(
            todoId: id,
            day: todoToday,
            value: 500,
            at: sameSecond,
          ),
        );
        await db.addTodoCheckin(
          TodoCheckinInput(
            todoId: id,
            day: todoToday,
            value: 100,
            at: sameSecond,
          ),
        );
      },
    );

    await tester.tap(find.text('喝水'));
    await settleTodos(tester);

    final deleteButtons = find.byTooltip('删除');
    expect(deleteButtons, findsNWidgets(3));
    final firstDeleteY = tester.getCenter(deleteButtons.first).dy;
    final secondDeleteY = tester.getCenter(deleteButtons.at(1)).dy;
    final thirdDeleteY = tester.getCenter(deleteButtons.at(2)).dy;

    // 倒序展示：最上面一条是最后写入的 +100 ml；点叉后第一帧就原地变为“恢复”且其余两行位置不变。
    await tester.tap(deleteButtons.first);
    await tester.pump();
    expect(find.byTooltip('恢复'), findsOneWidget);
    expect(find.byTooltip('删除'), findsNWidgets(2));
    expect(
      tester.getCenter(find.byTooltip('恢复')).dy,
      moreOrLessEquals(firstDeleteY, epsilon: 0.5),
      reason: '第一条被删后必须留在原位，不能窜到下一条',
    );
    expect(
      tester.getCenter(find.byTooltip('删除').first).dy,
      moreOrLessEquals(secondDeleteY, epsilon: 0.5),
    );
    expect(
      tester.getCenter(find.byTooltip('删除').at(1)).dy,
      moreOrLessEquals(thirdDeleteY, epsilon: 0.5),
    );

    await settleTodos(tester);
    final remaining = await _checkins(tester, db);
    expect(remaining.map((r) => r.value), <double>[250, 500]);
    expect(
      tester.getCenter(find.byTooltip('恢复')).dy,
      moreOrLessEquals(firstDeleteY, epsilon: 0.5),
    );

    // 点“恢复”：仍在第一条原位还原，不跳到末尾。
    await tester.tap(find.byTooltip('恢复'));
    await tester.pump();
    expect(find.byTooltip('删除'), findsNWidgets(3));
    expect(
      tester.getCenter(find.byTooltip('删除').first).dy,
      moreOrLessEquals(firstDeleteY, epsilon: 0.5),
    );
    await settleTodos(tester);
    expect((await _checkins(tester, db)).map((r) => r.value), <double>[
      250,
      500,
      100,
    ]);
    await unmountTodos(tester);
  });

  for (final brightness in Brightness.values) {
    testWidgets('打卡详情自定义数值为空时“数值”提示在编辑框垂直居中，输入并提交后清空仍对齐 (${brightness.name})', (
      tester,
    ) async {
      final db = await pumpTodosPage(
        tester,
        height: 1200,
        brightness: brightness,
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
      await tester.tap(find.text('喝水'));
      await settleTodos(tester);

      // 点连接按钮组里的“自定义”展开内联输入条。
      await tester.tap(find.text('自定义'));
      await settleTodos(tester);

      final field = find.widgetWithText(TextField, '数值');
      expect(field, findsOneWidget);
      final hint = find.descendant(of: field, matching: find.text('数值'));
      expect(hint, findsOneWidget);

      final container = find
          .ancestor(of: field, matching: find.byType(Container))
          .first;
      expect(tester.getSize(container).height, 52);
      final prefix = find.descendant(of: container, matching: find.text('这一笔'));
      final unit = find.descendant(of: container, matching: find.text('ml'));

      final boxCenterY = tester.getCenter(container).dy;
      final hintCenterY = tester.getCenter(hint).dy;
      expect(
        hintCenterY,
        moreOrLessEquals(boxCenterY, epsilon: 0.5),
        reason: '“数值”提示必须垂直居中于自定义编辑框内，不能靠下',
      );
      expect(
        hintCenterY,
        moreOrLessEquals(tester.getCenter(prefix).dy, epsilon: 0.5),
      );
      expect(
        hintCenterY,
        moreOrLessEquals(tester.getCenter(unit).dy, epsilon: 0.5),
      );

      // 输入有效数值提交后，记录落库且输入框清空，提示仍居中对齐。
      await tester.enterText(field, '350');
      await tester.pump();
      await tester.tap(find.text('记一笔'));
      await settleTodos(tester);

      final rows = await _checkins(tester, db);
      expect(rows.map((r) => r.value), <double>[350]);
      expect(
        tester.getCenter(hint).dy,
        moreOrLessEquals(tester.getCenter(container).dy, epsilon: 0.5),
      );
      await unmountTodos(tester);
    });
  }

  for (final brightness in Brightness.values) {
    testWidgets(
      '全部视图按“今日概览 → 专注 → 打卡 → 待办”排列，并纳入所有进行中打卡 (${brightness.name})',
      (tester) async {
        final today = todoToday.weekday;
        final otherDay = today == DateTime.monday
            ? DateTime.tuesday
            : DateTime.monday;
        await pumpTodosPage(
          tester,
          height: 1600,
          brightness: brightness,
          todoSettings: const TodoSettings(defaultViewKey: 'all'),
          prepare: (SettingsService settings) =>
              settings.setAppFeaturesRaw('{"todos":true}'),
          seed: (db) async {
            final work = await db.createTodoList(name: '工作');
            await db.createTodo(
              TodoInput(
                title: '上周的',
                dueDate: todoToday.subtract(const Duration(days: 7)),
              ),
            );
            await db.createTodo(TodoInput(title: '今天的', dueDate: todoToday));
            await db.createTodo(const TodoInput(title: '买菜'));
            await db.createTodo(TodoInput(title: '写周报', listId: work));
            await _seedHabit(
              db,
              '喝水',
              TodoHabit(
                kind: TodoHabitKind.amount,
                goal: 2000,
                unit: 'ml',
                presets: const <double>[250],
              ),
            );
            await _seedHabit(
              db,
              '吃维生素',
              TodoHabit(kind: TodoHabitKind.check, goal: 1),
            );
            await _seedHabit(
              db,
              '游泳',
              TodoHabit(
                kind: TodoHabitKind.check,
                goal: 1,
                schedule: TodoHabitSchedule.weekdays(<int>[otherDay]),
              ),
            );
            final endedId = await _seedHabit(
              db,
              '早起',
              TodoHabit(kind: TodoHabitKind.check, goal: 1),
            );
            await db.setTodoHabitEnded(endedId, ended: true);
          },
        );
        final l10n = todoL10n(tester);

        // 顶栏为今日完成情况概览卡（含今日打卡与今日待办胶囊）。
        expect(find.byType(TodoTodayHero), findsOneWidget);
        expect(find.text(l10n.todoHeroRemaining(2)), findsOneWidget);
        expect(find.text(l10n.todoHeroOverdue(1)), findsOneWidget);
        expect(find.text(l10n.todoHeroHabitProgress(0, 2)), findsOneWidget);
        expect(find.text(l10n.todoHeroTodoProgress(0, 2)), findsOneWidget);

        // 专注卡直接展示在概览卡下，不再叠专注胶囊。
        expect(find.byType(TodoFocusTodayCard), findsOneWidget);
        expect(find.byType(TodoFocusBanner), findsNothing);

        // 打卡区标题为“打卡”+ 进行中总数 3，包含今日非要求日打卡、不含已结束打卡。
        final habitSection = find.byType(TodoHabitTodaySection);
        expect(habitSection, findsOneWidget);
        expect(
          find.descendant(
            of: habitSection,
            matching: find.text(l10n.todoViewHabits),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(of: habitSection, matching: find.text('3')),
          findsOneWidget,
        );
        expect(find.text('喝水'), findsOneWidget);
        expect(find.text('吃维生素'), findsOneWidget);
        expect(find.text('游泳'), findsOneWidget);
        expect(find.text('早起'), findsNothing, reason: '已结束打卡不出现在全部视图');

        // 待办按清单分组列在打卡下方。
        expect(openTodoTitles(tester), <String>['上周的', '今天的', '买菜', '写周报']);

        // 严格按 今日概览 → 专注 → 打卡 → 待办 纵向排列。
        final heroY = tester.getTopLeft(find.byType(TodoTodayHero)).dy;
        final focusY = tester.getTopLeft(find.byType(TodoFocusTodayCard)).dy;
        final habitY = tester.getTopLeft(habitSection).dy;
        final todoY = tester.getTopLeft(find.text('上周的')).dy;
        expect(heroY, lessThan(focusY));
        expect(focusY, lessThan(habitY));
        expect(habitY, lessThan(todoY));
        expect(tester.takeException(), isNull);
        await unmountTodos(tester);
      },
    );
  }

  testWidgets('全部视图中可直接快捷打卡、切换打勾胶囊并跳转打卡视图', (tester) async {
    final db = await pumpTodosPage(
      tester,
      height: 1400,
      todoSettings: const TodoSettings(defaultViewKey: 'all'),
      seed: (db) async {
        await db.createTodo(const TodoInput(title: '整理书桌'));
        await _seedHabit(
          db,
          '喝水',
          TodoHabit(
            kind: TodoHabitKind.amount,
            goal: 500,
            unit: 'ml',
            presets: const <double>[500],
          ),
        );
        await _seedHabit(
          db,
          '吃维生素',
          TodoHabit(kind: TodoHabitKind.check, goal: 1),
        );
      },
    );
    final l10n = todoL10n(tester);

    // 点计量打卡快捷加量：静默落库并让进度环完成。
    await tester.tap(find.byType(TodoHabitQuickButton));
    await settleTodos(tester);
    expect(await _checkins(tester, db), hasLength(1));
    expect(
      tester.widget<TodoHabitRing>(find.byType(TodoHabitRing)).settled,
      isTrue,
    );

    // 点单次打勾胶囊：切换为完成态。
    await tester.tap(find.byType(TodoHabitCheckPill));
    await settleTodos(tester);
    expect(
      tester
          .widget<TodoHabitCheckMorph>(find.byType(TodoHabitCheckMorph))
          .checked,
      isTrue,
    );

    // 点打卡区右侧“全部”切到打卡视图。
    await tester.tap(
      find.descendant(
        of: find.byType(TodoHabitTodaySection),
        matching: find.text(l10n.todoHabitSeeAll),
      ),
    );
    await settleTodos(tester);
    expect(find.byType(TodoHabitWeekHero), findsOneWidget);
    await unmountTodos(tester);
  });

  testWidgets('全部视图仅有进行中打卡且无未完成待办时不显示空状态', (tester) async {
    final today = todoToday.weekday;
    final otherDay = today == DateTime.monday
        ? DateTime.tuesday
        : DateTime.monday;
    await pumpTodosPage(
      tester,
      height: 1200,
      todoSettings: const TodoSettings(defaultViewKey: 'all'),
      seed: (db) => _seedHabit(
        db,
        '游泳',
        TodoHabit(
          kind: TodoHabitKind.check,
          goal: 1,
          schedule: TodoHabitSchedule.weekdays(<int>[otherDay]),
        ),
      ),
    );
    final l10n = todoL10n(tester);
    expect(find.text('游泳'), findsOneWidget);
    expect(find.text(l10n.todoInlineAddHint), findsOneWidget);
    expect(find.text(l10n.todoEmptyAll), findsNothing);
    await unmountTodos(tester);
  });

  testWidgets('全部视图无未完成待办且仅有已结束打卡时隐藏打卡区并显示空状态', (tester) async {
    await pumpTodosPage(
      tester,
      height: 1200,
      todoSettings: const TodoSettings(defaultViewKey: 'all'),
      seed: (db) async {
        final id = await _seedHabit(
          db,
          '早起',
          TodoHabit(kind: TodoHabitKind.check, goal: 1),
        );
        await db.setTodoHabitEnded(id, ended: true);
      },
    );
    final l10n = todoL10n(tester);
    expect(find.byType(TodoHabitTile), findsNothing);
    expect(find.byType(TodoHabitCheckPill), findsNothing);
    expect(find.text(l10n.todoEmptyAll), findsOneWidget);
    expect(find.text(l10n.todoEmptyAllHint), findsOneWidget);
    await unmountTodos(tester);
  });

  testWidgets('专注计时关闭时全部视图隐藏专注卡并保持概览卡→打卡→待办排列', (tester) async {
    await pumpTodosPage(
      tester,
      height: 1200,
      todoSettings: const TodoSettings(defaultViewKey: 'all'),
      prepare: (SettingsService settings) =>
          settings.setAppFeaturesRaw('{"todos":true,"todoFocus":false}'),
      seed: (db) async {
        await db.createTodo(const TodoInput(title: '整理文档'));
        await _seedHabit(
          db,
          '阅读',
          TodoHabit(kind: TodoHabitKind.duration, goal: 30),
        );
      },
    );
    expect(find.byType(TodoFocusTodayCard), findsNothing);
    expect(find.byType(TodoTodayHero), findsOneWidget);
    expect(find.byType(TodoHabitTile), findsOneWidget);
    expect(find.text('整理文档'), findsOneWidget);
    final heroY = tester.getTopLeft(find.byType(TodoTodayHero)).dy;
    final habitY = tester.getTopLeft(find.byType(TodoHabitTodaySection)).dy;
    final todoY = tester.getTopLeft(find.text('整理文档')).dy;
    expect(heroY, lessThan(habitY));
    expect(habitY, lessThan(todoY));
    await unmountTodos(tester);
  });

  testWidgets('窄屏视图面板的打卡格显示今天剩余未打完个数', (tester) async {
    await pumpTodosPage(
      tester,
      height: 1200,
      seed: (db) =>
          _seedHabit(db, '喝水', TodoHabit(kind: TodoHabitKind.check, goal: 1)),
    );
    await tester.tap(find.byIcon(FontAwesomeIcons.angleDown.data).first);
    await settleTodos(tester);
    final grid = find.byType(TodoSmartViewGrid);
    expect(grid, findsOneWidget);
    expect(find.descendant(of: grid, matching: find.text('1')), findsOneWidget);
    await unmountTodos(tester);
  });
}
