import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/services/editing_session_registry.dart';
import 'package:node_diary/core/services/lan_sync/sync/sync_canonical_todo.dart';
import 'package:node_diary/core/services/lan_sync/sync/sync_canonical_todo_checkin.dart';
import 'package:node_diary/core/services/lan_sync/sync/sync_model.dart';

import '../../../../support/lan_sync_two_devices.dart';

/// 打卡的同步（格式版本 10）：规范记录往返，普通待办的规范值不多出 `habit`；
/// 两台设备各自记下的打卡取并集；删一条、删整个打卡都传播；对方删了打卡后
/// 这边又记了一次，打卡连同全部记录复活。
void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  setUp(EditingSessionRegistry.instance.debugReset);

  SyncRawTodo rawTodo({String? habit}) => SyncRawTodo(
    localId: 1,
    todoId: 't1',
    listId: null,
    title: '喝水',
    note: '',
    priority: 0,
    dueDate: null,
    dueMinute: null,
    reminders: '[]',
    repeat: null,
    steps: '[]',
    completedAt: null,
    snoozedUntil: null,
    linkedDiaryId: null,
    sortOrder: 1,
    metadata: '{}',
    createdAt: 1700000000,
    updatedAt: 1700000000,
    habit: habit,
  );

  test('canonical records round-trip; plain to-dos carry no habit', () {
    final plain = syncTodoRecord(rawTodo());
    expect(
      (plain.facets[SyncFacet.main]! as Map).containsKey('habit'),
      isFalse,
    );
    expect(SyncTodoColumns.fromRecord(plain).habit, isNull);
    final habit = syncTodoRecord(rawTodo(habit: '{"kind":"check","goal":1}'));
    expect(
      SyncTodoColumns.fromRecord(habit).habit,
      '{"goal":1,"kind":"check"}',
    );

    const row = SyncRawTodoCheckin(
      localId: 3,
      checkinId: 'c1',
      todoId: 't1',
      day: '2026-12-04',
      value: 250,
      kind: 'log',
      metadata: '{}',
      createdAt: 1700000000,
    );
    final record = syncTodoCheckinRecord(row);
    expect(record.key, const SyncKey(SyncEntity.todoCheckin, 'c1'));
    final columns = SyncTodoCheckinColumns.fromRecord(record);
    expect(columns.todoId, 't1');
    expect(columns.day, '2026-12-04');
    expect(columns.value, 250.0);
    expect(columns.createdAt.millisecondsSinceEpoch, 1700000000 * 1000);
    SyncRecord withMain(Map<String, Object?> change) =>
        SyncRecord(record.key, <String, Object?>{
          SyncFacet.main: <String, Object?>{
            ...(record.facets[SyncFacet.main]! as Map).cast<String, Object?>(),
            ...change,
          },
        });
    expect(
      () => SyncTodoCheckinColumns.fromRecord(withMain({'day': '12/04'})),
      throwsFormatException,
    );
    expect(
      () => SyncTodoCheckinColumns.fromRecord(withMain({'value': -1.0})),
      throwsFormatException,
    );
  });

  group('两台设备', () {
    late LanSyncTestDevice a;
    late LanSyncTestDevice b;
    late String habitId;

    setUp(() async {
      final clock = LanSyncTestClock();
      a = await LanSyncTestDevice.create('habit-a', clock: clock);
      b = await LanSyncTestDevice.create('habit-b', clock: clock);
      habitId = await a.db.createTodoHabit(
        TodoHabitInput(
          title: '喝水',
          habit: TodoHabit(kind: TodoHabitKind.amount, goal: 2000),
        ),
      );
    });

    tearDown(() async {
      await a.dispose();
      await b.dispose();
    });

    Future<void> converge() async {
      final round = await runLanSyncRound(a, b);
      expect(round.initiatorResult?.skipped ?? const [], isEmpty);
      expect(round.responderResult?.skipped ?? const [], isEmpty);
      expect(await a.canonical(), await b.canonical());
      expect((await planLanSyncRound(a, b)).isEmpty, isTrue);
    }

    Future<Set<String>> ids(LanSyncTestDevice d) async => {
      for (final row in await d.db.select(d.db.todoCheckins).get())
        row.checkinId,
    };

    Future<String> log(LanSyncTestDevice d, {int day = 4}) async =>
        (await d.db.addTodoCheckin(
          TodoCheckinInput(
            todoId: habitId,
            day: DateTime(2026, 12, day),
            value: 250,
          ),
        ))!;

    test('the habit arrives as a habit; check-ins are unioned', () async {
      await converge();
      final habit = (await b.db.getTodoHabits()).single;
      expect(TodoHabit.decode(habit.habit)!.goal, 2000);
      expect(await b.db.getOpenTodos(), isEmpty);

      final fromA = await log(a);
      final fromB = await log(b, day: 3);
      await converge();
      for (final device in [a, b]) {
        expect(await ids(device), <String>{fromA, fromB});
      }
    });

    test('deleting a check-in or the habit propagates', () async {
      final first = await log(a);
      final second = await log(a, day: 3);
      await converge();
      await b.db.deleteTodoCheckin(first);
      await converge();
      expect(await ids(a), <String>{second});

      await a.db.deleteTodoHabit(habitId);
      await converge();
      for (final device in [a, b]) {
        expect(await device.db.getTodoHabits(), isEmpty);
        expect(await ids(device), isEmpty);
      }
    });

    test('logging after the other side deleted the habit revives it', () async {
      final old = await log(a, day: 2);
      await converge();
      await a.db.deleteTodoHabit(habitId);
      final fresh = await log(b);
      await converge();
      for (final device in [a, b]) {
        expect((await device.db.getTodoHabits()).single.todoId, habitId);
        expect(await ids(device), <String>{old, fresh});
      }
    });
  });
}
