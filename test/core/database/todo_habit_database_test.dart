import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:sqlite3/sqlite3.dart';

/// 打卡的读写：不出现在普通待办的查询里；记录、休息去重；删打卡（与删清单、
/// 批量删除）连同记录一起删，撤销一并带回；v25 升级补上列与表。
void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late AppDatabase db;
  setUp(() => db = AppDatabase.forTesting(NativeDatabase.memory()));
  tearDown(() => db.close());

  final water = TodoHabit(kind: TodoHabitKind.amount, goal: 2000, unit: 'ml');

  Future<String> habit([String title = '喝水']) =>
      db.createTodoHabit(TodoHabitInput(title: title, habit: water));

  Future<String> checkin(
    String todoId, {
    double value = 250,
    int day = 4,
  }) async => (await db.addTodoCheckin(
    TodoCheckinInput(
      todoId: todoId,
      day: DateTime(2026, 12, day),
      value: value,
    ),
  ))!;

  test('habits stay out of the regular to-do queries', () async {
    final id = await habit();
    final todo = await db.createTodo(const TodoInput(title: '写报告'));
    expect((await db.watchOpenTodos().first).map((r) => r.todoId), [todo]);
    expect((await db.getOpenTodos()).map((r) => r.todoId), [todo]);
    expect(await db.watchTodoSearch('喝水').first, isEmpty);
    expect((await db.watchTodoListProgress().first)[null]!.open, 1);

    final habits = await db.watchTodoHabits().first;
    expect(habits.single.todoId, id);
    expect(TodoHabit.decode(habits.single.habit), water);

    // 结束的打卡也有 completed_at，但它不是已完成的待办，清空已完成不删它。
    expect(await db.completeTodo(id), isNull, reason: '普通待办完成接口不得结束打卡');
    expect((await db.getTodo(id))!.completedAt, isNull);
    await db.setTodoHabitEnded(id, ended: true);
    expect(await db.uncompleteTodo(id), isNull, reason: '普通待办取消完成接口不得恢复打卡');
    expect(await db.watchCompletedTodos().first, isEmpty);
    expect(await db.deleteCompletedTodos(allLists: true), isEmpty);
    expect((await db.getTodoHabits()).single.completedAt, isNotNull);
    await db.setTodoHabitEnded(id, ended: false);
    expect((await db.getTodoHabits()).single.completedAt, isNull);

    await db.setTodoHabit(id, water.copyWith(goal: 1500));
    expect(TodoHabit.decode((await db.getTodo(id))!.habit)!.goal, 1500);
    await db.setTodoHabit(todo, water);
    expect((await db.getTodo(todo))!.habit, isNull, reason: '普通待办不动');
  });

  test(
    'check-ins are recorded; a second rest the same day is ignored',
    () async {
      final id = await habit();
      await checkin(id, value: 250.004);
      await checkin(id, value: 500, day: 3);
      final rest1 = await db.addTodoCheckin(
        TodoCheckinInput(
          todoId: id,
          day: DateTime(2026, 12, 2),
          value: 9,
          kind: TodoCheckinKind.rest,
        ),
      );
      final rest2 = await db.addTodoCheckin(
        TodoCheckinInput(
          todoId: id,
          day: DateTime(2026, 12, 2),
          kind: TodoCheckinKind.rest,
        ),
      );
      expect(rest2, rest1);
      expect(
        await db.addTodoCheckin(
          TodoCheckinInput(todoId: 'missing', day: DateTime(2026, 12, 4)),
        ),
        isNull,
      );
      final rows = await db.watchTodoCheckins(id).first;
      expect(rows.map((r) => r.day), [
        '2026-12-02',
        '2026-12-03',
        '2026-12-04',
      ]);
      expect(rows.first.value, 0, reason: '休息记 0');
      expect(rows.last.value, 250);
      final between = await db
          .watchTodoCheckinsBetween(
            DateTime(2026, 12, 3),
            DateTime(2026, 12, 4),
          )
          .first;
      expect(between, hasLength(2));
      final logs = rows.map(todoHabitLogOf).whereType<TodoHabitLog>();
      expect(logs.where((l) => l.kind == TodoCheckinKind.rest), hasLength(1));

      final deleted = await db.deleteTodoCheckin(rows.last.checkinId);
      expect(await db.watchTodoCheckins(id).first, hasLength(2));
      await db.restoreTodoCheckins(<TodoCheckinRow>[deleted!]);
      expect(await db.watchTodoCheckins(id).first, hasLength(3));
    },
  );

  test('deleting a habit removes its check-ins; undo restores both', () async {
    final id = await habit();
    final other = await habit('跑步');
    await checkin(id);
    await checkin(id, day: 3);
    await checkin(other);
    final deletion = await db.deleteTodoHabit(id);
    expect(deletion!.checkins, hasLength(2));
    expect(await db.getTodo(id), isNull);
    expect(await db.watchTodoCheckins(id).first, isEmpty);
    expect(await db.watchTodoCheckins(other).first, hasLength(1));
    expect(await db.deleteTodoHabit('missing'), isNull);

    await db.restoreTodoHabit(deletion);
    expect((await db.getTodo(id))!.title, '喝水');
    expect(await db.watchTodoCheckins(id).first, hasLength(2));
  });

  test('other delete paths leave no dangling check-ins', () async {
    final id = await habit();
    await checkin(id);
    await db.deleteTodos(<String>[id]);
    expect(await db.select(db.todoCheckins).get(), isEmpty);

    final listId = await db.createTodoList(name: '健康');
    final inList = await habit('拉伸');
    await db.setTodoListId(inList, listId);
    await checkin(inList);
    final deletion = await db.deleteTodoList(listId);
    expect(deletion!.checkins, hasLength(1));
    expect(await db.select(db.todoCheckins).get(), isEmpty);
    await db.restoreTodoList(deletion);
    expect(await db.watchTodoCheckins(inList).first, hasLength(1));
  });

  test('upgrading from v25 adds the habit column and check-in table', () async {
    final root = await Directory.systemTemp.createTemp('habit_migration');
    addTearDown(() => root.delete(recursive: true));
    final file = File('${root.path}/v25.sqlite');
    final original = AppDatabase.forTesting(NativeDatabase(file));
    try {
      await original.createTodo(const TodoInput(title: '升级前的待办'));
    } finally {
      await original.close();
    }
    final legacy = sqlite3.open(file.path);
    legacy.execute('DROP TABLE todo_checkins');
    legacy.execute('ALTER TABLE todos DROP COLUMN habit');
    legacy.execute('PRAGMA user_version = 25');
    legacy.close();

    final migrated = AppDatabase.forTesting(NativeDatabase(file));
    try {
      expect((await migrated.getOpenTodos()).single.title, '升级前的待办');
      final id = await migrated.createTodoHabit(
        TodoHabitInput(title: '背单词', habit: water),
      );
      await migrated.addTodoCheckin(
        TodoCheckinInput(todoId: id, day: DateTime(2026, 12, 4)),
      );
      expect(await migrated.watchTodoCheckins(id).first, hasLength(1));
    } finally {
      await migrated.close();
    }
  });
}
