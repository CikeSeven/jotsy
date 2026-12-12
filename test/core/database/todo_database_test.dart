import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/services/day_start_settings.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('todo writes', () {
    late AppDatabase db;
    setUp(() => db = AppDatabase.forTesting(NativeDatabase.memory()));
    tearDown(() => db.close());

    test('create puts new todos first and fields round-trip', () async {
      final first = await db.createTodo(const TodoInput(title: ' 第一条 '));
      final second = await db.createTodo(
        TodoInput(
          title: '交周报',
          note: ' 周五前 ',
          priority: TodoPriority.high,
          dueDate: DateTime(2026, 11, 13, 18),
          dueMinute: 15 * 60,
          reminders: const <TodoReminder>[TodoReminder.beforeDue(30)],
          steps: const <TodoStep>[TodoStep(id: 'a', title: '整理数据')],
        ),
      );
      final rows = await db.watchOpenTodos().first;
      expect(rows.map((r) => r.todoId), <String>[second, first]);
      final row = rows.first;
      expect(row.title, '交周报');
      expect(row.note, '周五前');
      expect(row.priority, TodoPriority.high.index);
      expect(row.dueDate, '2026-11-13');
      expect(row.dueMinute, 15 * 60);
      expect(decodeTodoReminders(row.reminders).single.minutesBefore, 30);
      expect(decodeTodoSteps(row.steps).single.title, '整理数据');
      expect(rows.last.title, '第一条');
      expect(
        () => db.createTodo(const TodoInput(title: '  ')),
        throwsFormatException,
      );
    });

    test('batch create keeps the given order at the top', () async {
      await db.createTodo(const TodoInput(title: '旧的'));
      await db.createTodos(const <TodoInput>[
        TodoInput(title: 'A'),
        TodoInput(title: 'B'),
      ]);
      final rows = await db.watchOpenTodos().first;
      expect(rows.map((r) => r.title), <String>['A', 'B', '旧的']);
    });

    test('moving between neighbours only rewrites the moved row', () async {
      final a = await db.createTodo(const TodoInput(title: 'A'));
      final b = await db.createTodo(const TodoInput(title: 'B'));
      final c = await db.createTodo(const TodoInput(title: 'C'));
      // 现在顺序是 C B A；把 A 拖到 C 与 B 之间。
      final before = await db.getTodo(b);
      await db.moveTodo(a, aboveId: c, belowId: b);
      final rows = await db.watchOpenTodos().first;
      expect(rows.map((r) => r.title), <String>['C', 'A', 'B']);
      expect((await db.getTodo(b))!.updatedAt, before!.updatedAt);
    });

    test(
      'setting a due date re-anchors the repeat; clearing drops it',
      () async {
        final id = await db.createTodo(
          TodoInput(
            title: '还信用卡',
            dueDate: DateTime(2026, 1, 31),
            repeat: TodoRepeatRule(
              frequency: TodoRepeatFrequency.monthly,
              anchor: DateTime(2026, 1, 31),
            ),
          ),
        );
        await db.setTodoDue(id, date: DateTime(2026, 2, 15));
        var row = (await db.getTodo(id))!;
        expect(decodeTodoRepeat(row.repeat)!.anchor, DateTime(2026, 2, 15));
        await db.setTodoDue(id, date: null);
        row = (await db.getTodo(id))!;
        expect(row.dueDate, isNull);
        expect(row.repeat, isNull);
      },
    );

    test('search matches title, note and step titles only', () async {
      await db.createTodo(
        const TodoInput(
          title: '准备旅行',
          steps: <TodoStep>[TodoStep(id: 'a', title: '订酒店')],
        ),
      );
      await db.createTodo(const TodoInput(title: '买书', note: '旅行时看'));
      await db.createTodo(
        const TodoInput(
          title: '别的',
          steps: <TodoStep>[TodoStep(id: 'b', title: '无关', done: true)],
        ),
      );
      expect(
        (await db.watchTodoSearch('酒店').first).map((r) => r.title),
        <String>['准备旅行'],
      );
      expect((await db.watchTodoSearch('旅行').first), hasLength(2));
      expect(
        await db.watchTodoSearch('done').first,
        isEmpty,
        reason: '步骤 JSON 的键名不算命中',
      );
    });

    test('completing a plain todo and undoing it', () async {
      final id = await db.createTodo(const TodoInput(title: '寄快递'));
      final done = (await db.completeTodo(id))!;
      expect(done.advanced, isFalse);
      expect((await db.getTodo(id))!.completedAt, isNotNull);
      expect(await db.completeTodo(id), isNull, reason: '已完成的不再完成');
      await db.undoTodoCompletion(done);
      expect((await db.getTodo(id))!.completedAt, isNull);
    });

    test(
      'completing a repeating todo advances it and records the occurrence',
      () async {
        final id = await db.createTodo(
          TodoInput(
            title: '浇花',
            dueDate: DateTime(2026, 11, 2),
            repeat: TodoRepeatRule(
              frequency: TodoRepeatFrequency.weekly,
              anchor: DateTime(2026, 11, 2),
            ),
            steps: const <TodoStep>[TodoStep(id: 'a', title: '阳台', done: true)],
          ),
        );
        final result = (await db.completeTodo(
          id,
          now: DateTime(2026, 11, 2, 20),
        ))!;
        expect(result.nextDue, DateTime(2026, 11, 9));
        final original = (await db.getTodo(id))!;
        expect(original.completedAt, isNull);
        expect(original.dueDate, '2026-11-09');
        expect(decodeTodoSteps(original.steps).single.done, isFalse);
        expect(
          decodeTodoMetadata(original.metadata)[TodoMetadataKeys.repeatDone],
          1,
        );
        final copy = (await db.getTodo(result.copyId!))!;
        expect(copy.completedAt, isNotNull);
        expect(copy.dueDate, '2026-11-02');
        expect(copy.repeat, isNull);
        expect(result.copyId, todoOccurrenceId(id, '2026-11-02'));

        await db.undoTodoCompletion(result);
        expect((await db.getTodo(id))!.dueDate, '2026-11-02');
        expect(await db.getTodo(result.copyId!), isNull);
      },
    );

    test(
      'the last occurrence of a counted series completes the todo',
      () async {
        final id = await db.createTodo(
          TodoInput(
            title: '吃药',
            dueDate: DateTime(2026, 11, 2),
            repeat: TodoRepeatRule(
              frequency: TodoRepeatFrequency.daily,
              anchor: DateTime(2026, 11, 2),
              count: 1,
            ),
          ),
        );
        final result = (await db.completeTodo(id, now: DateTime(2026, 11, 2)))!;
        expect(result.advanced, isFalse);
        expect((await db.getTodo(id))!.completedAt, isNotNull);
        expect(await db.watchCompletedTodos().first, hasLength(1));
      },
    );

    test('step toggles and snooze', () async {
      final id = await db.createTodo(
        const TodoInput(
          title: '搬家',
          steps: <TodoStep>[TodoStep(id: 'a', title: '打包')],
        ),
      );
      await db.setTodoStepDone(id, 'a', true);
      expect(
        decodeTodoSteps((await db.getTodo(id))!.steps).single.done,
        isTrue,
      );
      final until = DateTime(2026, 11, 8, 10, 30);
      await db.snoozeTodo(id, until);
      expect((await db.getTodo(id))!.snoozedUntil, until);
    });

    test('deleting a list removes its todos and undo restores both', () async {
      final listId = await db.createTodoList(name: '工作');
      final inList = await db.createTodo(
        TodoInput(title: '开会', listId: listId),
      );
      final inbox = await db.createTodo(const TodoInput(title: '收集箱里的'));
      expect(
        await db.watchTodoListProgress().first,
        <String?, TodoListProgress>{
          listId: const TodoListProgress(open: 1, done: 0),
          null: const TodoListProgress(open: 1, done: 0),
        },
      );
      final deletion = (await db.deleteTodoList(listId))!;
      expect(deletion.todos.single.todoId, inList);
      expect(await db.getTodo(inList), isNull);
      expect(await db.getTodo(inbox), isNotNull);
      await db.restoreTodoList(deletion);
      expect((await db.getTodo(inList))!.listId, listId);
      expect(await db.watchTodoLists().first, hasLength(1));
    });

    test('lists keep drag order', () async {
      final a = await db.createTodoList(name: 'A');
      final b = await db.createTodoList(name: 'B');
      final c = await db.createTodoList(name: 'C');
      await db.moveTodoList(c, belowId: a);
      expect((await db.watchTodoLists().first).map((l) => l.listId), <String>[
        c,
        a,
        b,
      ]);
    });

    test('clearing completed todos returns them for undo', () async {
      final a = await db.createTodo(const TodoInput(title: 'A'));
      await db.createTodo(const TodoInput(title: 'B'));
      await db.completeTodo(a);
      final removed = await db.deleteCompletedTodos();
      expect(removed.single.todoId, a);
      expect(await db.watchCompletedTodos().first, isEmpty);
      await db.restoreTodos(removed);
      expect(await db.watchCompletedTodos().first, hasLength(1));
    });

    test('hard-deleting a diary clears todo links', () async {
      final diaryId = await db.createDiary(
        title: '日记',
        contentDocJson: '[{"insert":"正文\\n"}]',
        contentText: '正文',
        metadataJson: '{}',
      );
      final todo = await db.createTodo(
        TodoInput(title: '跟进', linkedDiaryId: diaryId),
      );
      expect(await db.watchTodosLinkedToDiary(diaryId).first, hasLength(1));
      await db.hardDeleteDiary(diaryId);
      expect((await db.getTodo(todo))!.linkedDiaryId, isNull);
    });

    test('linking a repeating todo carries its done occurrences', () async {
      final id = await db.createTodo(
        TodoInput(
          title: '浇花',
          dueDate: DateTime(2026, 11, 2),
          repeat: TodoRepeatRule(
            frequency: TodoRepeatFrequency.daily,
            anchor: DateTime(2026, 11, 2),
          ),
        ),
      );
      final first = (await db.completeTodo(
        id,
        now: DateTime(2026, 11, 2, 20),
      ))!.copyId!;
      final second = (await db.completeTodo(
        id,
        now: DateTime(2026, 11, 3, 20),
      ))!.copyId!;
      // 更早的历史记录取消完成后成为普通单次待办，不再跟着这一串（原待办在
      // 11-04，仍保留最新那次 second）。
      final standalone = (await db.uncompleteTodo(first))!;
      expect(standalone.rolledBack, isFalse);

      await db.setTodoLinkedDiary(id, 'diary-a');
      expect((await db.getTodo(id))!.linkedDiaryId, 'diary-a');
      expect((await db.getTodo(second))!.linkedDiaryId, 'diary-a');
      expect((await db.getTodo(first))!.linkedDiaryId, isNull);

      // 改某一次只改它自己。
      await db.setTodoLinkedDiary(second, 'diary-b');
      expect((await db.getTodo(id))!.linkedDiaryId, 'diary-a');

      // 关联本来就相同的那一次不写（updated_at 不动，同步不会多发一条）。
      final old = DateTime(2020);
      await (db.update(db.todos)..where((t) => t.todoId.equals(second))).write(
        TodosCompanion(updatedAt: Value(old)),
      );
      await db.setTodoLinkedDiary(id, 'diary-b');
      expect((await db.getTodo(second))!.updatedAt, old);

      // 取消关联同样带上各次。
      await db.setTodoLinkedDiary(id, null);
      expect((await db.getTodo(second))!.linkedDiaryId, isNull);
      expect((await db.getTodo(second))!.updatedAt.isAfter(old), isTrue);
    });

    test(
      'uncompleting the latest occurrence rolls back the repeating series and can be undone',
      () async {
        final id = await db.createTodo(
          TodoInput(
            title: '浇花',
            dueDate: DateTime(2026, 11, 2),
            repeat: TodoRepeatRule(
              frequency: TodoRepeatFrequency.daily,
              interval: 3,
              basis: TodoRepeatBasis.completion,
              anchor: DateTime(2026, 11, 2),
            ),
            steps: const <TodoStep>[
              TodoStep(id: 's0', title: '阳台', done: true),
            ],
          ),
        );
        final first = (await db.completeTodo(
          id,
          now: DateTime(2026, 11, 2, 18),
        ))!;
        final second = (await db.completeTodo(
          id,
          now: DateTime(2026, 11, 5, 18),
        ))!;
        expect((await db.getTodo(id))!.dueDate, '2026-11-08');

        // 连续取消最近两次完成：逐级回滚，且重复规则、锚点与步骤都复原。
        final rollbackSecond = (await db.uncompleteTodo(second.copyId!))!;
        expect(rollbackSecond.rolledBack, isTrue);
        expect(rollbackSecond.resultingTodoId, id);
        expect(await db.getTodo(second.copyId!), isNull);
        expect((await db.getTodo(id))!.dueDate, '2026-11-05');
        expect(
          decodeTodoRepeat((await db.getTodo(id))!.repeat)!.anchor,
          DateTime(2026, 11, 5),
        );

        // 撤销这次取消完成：原待办与第二次已完成副本一起恢复。
        await db.undoTodoUncompletion(rollbackSecond);
        expect((await db.getTodo(id))!.dueDate, '2026-11-08');
        expect((await db.getTodo(second.copyId!))!.completedAt, isNotNull);

        // 再次倒序逐级回滚到最初的一天。
        await db.uncompleteTodo(second.copyId!);
        final rollbackFirst = (await db.uncompleteTodo(first.copyId!))!;
        expect(rollbackFirst.rolledBack, isTrue);
        final restored = (await db.getTodo(id))!;
        expect(restored.dueDate, '2026-11-02');
        expect(
          decodeTodoRepeat(restored.repeat)!.anchor,
          DateTime(2026, 11, 2),
        );
        expect(decodeTodoSteps(restored.steps).single.done, isTrue);
        expect(
          decodeTodoMetadata(restored.metadata)[TodoMetadataKeys.repeatDone],
          0,
        );
        expect(await db.getTodo(first.copyId!), isNull);
      },
    );

    test(
      'legacy occurrences without repeatNextDue still roll back when latest',
      () async {
        final id = await db.createTodo(
          TodoInput(
            title: '背单词',
            dueDate: DateTime(2026, 11, 2),
            repeat: TodoRepeatRule(
              frequency: TodoRepeatFrequency.daily,
              anchor: DateTime(2026, 11, 2),
            ),
          ),
        );
        final completed = (await db.completeTodo(
          id,
          now: DateTime(2026, 11, 2, 12),
        ))!;
        // 模拟升级前只含 repeatOf 的旧副本 metadata。
        await (db.update(
          db.todos,
        )..where((t) => t.todoId.equals(completed.copyId!))).write(
          TodosCompanion(
            metadata: Value('{"${TodoMetadataKeys.repeatOf}":"$id"}'),
          ),
        );
        final result = (await db.uncompleteTodo(completed.copyId!))!;
        expect(result.rolledBack, isTrue);
        expect((await db.getTodo(id))!.dueDate, '2026-11-02');
        expect(await db.getTodo(completed.copyId!), isNull);
      },
    );

    test(
      'reopening a standalone historical occurrence and adding repeat detaches it',
      () async {
        final id = await db.createTodo(
          TodoInput(
            title: '写总结',
            dueDate: DateTime(2026, 11, 2),
            repeat: TodoRepeatRule(
              frequency: TodoRepeatFrequency.daily,
              anchor: DateTime(2026, 11, 2),
            ),
          ),
        );
        final first = (await db.completeTodo(
          id,
          now: DateTime(2026, 11, 2, 10),
        ))!.copyId!;
        await db.completeTodo(id, now: DateTime(2026, 11, 3, 10));
        final reopened = (await db.uncompleteTodo(first))!;
        expect(reopened.rolledBack, isFalse);
        await db.setTodoRepeat(
          first,
          TodoRepeatRule(
            frequency: TodoRepeatFrequency.weekly,
            anchor: DateTime(2026, 11, 2),
          ),
        );
        final detached = (await db.getTodo(first))!;
        expect(
          decodeTodoMetadata(detached.metadata)[TodoMetadataKeys.repeatOf],
          isNull,
        );
      },
    );

    test(
      'uncompleting the final occurrence of a counted series decrements repeatDone',
      () async {
        final id = await db.createTodo(
          TodoInput(
            title: '吃药',
            dueDate: DateTime(2026, 11, 2),
            repeat: TodoRepeatRule(
              frequency: TodoRepeatFrequency.daily,
              anchor: DateTime(2026, 11, 2),
              count: 2,
            ),
          ),
        );
        await db.completeTodo(id, now: DateTime(2026, 11, 2));
        await db.completeTodo(id, now: DateTime(2026, 11, 3));
        expect((await db.getTodo(id))!.completedAt, isNotNull);
        expect(
          decodeTodoMetadata(
            (await db.getTodo(id))!.metadata,
          )[TodoMetadataKeys.repeatDone],
          2,
        );
        final result = (await db.uncompleteTodo(id))!;
        expect(result.rolledBack, isFalse);
        final after = (await db.getTodo(id))!;
        expect(after.completedAt, isNull);
        expect(
          decodeTodoMetadata(after.metadata)[TodoMetadataKeys.repeatDone],
          1,
        );
      },
    );
  });

  group('completing a repeating todo with a day start', () {
    late AppDatabase db;
    setUp(() => db = AppDatabase.forTesting(NativeDatabase.memory()));
    tearDown(() => db.close());

    /// 新的一天从凌晨 4 点开始：11 月 3 日 01:00 仍算 11 月 2 日。
    const fourAm = DayBoundary(startHour: 4);
    final afterMidnight = DateTime(2026, 11, 3, 1);

    Future<String> daily({
      TodoRepeatBasis basis = TodoRepeatBasis.due,
      int dueDay = 2,
    }) {
      return db.createTodo(
        TodoInput(
          title: '背单词',
          dueDate: DateTime(2026, 11, dueDay),
          repeat: TodoRepeatRule(
            frequency: TodoRepeatFrequency.daily,
            anchor: DateTime(2026, 11, dueDay),
            basis: basis,
          ),
        ),
      );
    }

    test(
      'completing before the day start counts for the previous day',
      () async {
        final id = await daily();
        final result = (await db.completeTodo(
          id,
          now: afterMidnight,
          boundary: fourAm,
        ))!;
        // 逻辑上还是 11 月 2 日：下一次是 11 月 3 日，不跳过一天。
        expect(result.nextDue, DateTime(2026, 11, 3));
        expect((await db.getTodo(id))!.dueDate, '2026-11-03');
        final copy = (await db.getTodo(result.copyId!))!;
        expect(copy.dueDate, '2026-11-02');
        // 完成时间照旧存真实时刻。
        expect(copy.completedAt, afterMidnight);
      },
    );

    test(
      'a series repeating from completion steps from the logical day',
      () async {
        final id = await daily(basis: TodoRepeatBasis.completion);
        final result = (await db.completeTodo(
          id,
          now: afterMidnight,
          boundary: fourAm,
        ))!;
        expect(result.nextDue, DateTime(2026, 11, 3));
        final rule = decodeTodoRepeat((await db.getTodo(id))!.repeat)!;
        expect(rule.anchor, DateTime(2026, 11, 3));
      },
    );

    test('after the day start the next one is the day after', () async {
      final id = await daily();
      final result = (await db.completeTodo(
        id,
        now: DateTime(2026, 11, 3, 4),
        boundary: fourAm,
      ))!;
      expect(result.nextDue, DateTime(2026, 11, 4));
    });

    test('without a day start the real date still decides', () async {
      final id = await daily();
      final result = (await db.completeTodo(id, now: afterMidnight))!;
      expect(result.nextDue, DateTime(2026, 11, 4));
    });

    test('batch completion uses the same day start', () async {
      final id = await daily();
      final results = await db.completeTodos(
        <String>[id],
        now: afterMidnight,
        boundary: fourAm,
      );
      expect(results.single.nextDue, DateTime(2026, 11, 3));
    });

    test(
      'two completions around the day start keep separate records',
      () async {
        // 11 月 3 日截止、按完成日每天重复：01:00 完成算 11 月 2 日，加一天
        // 正好落回 11 月 3 日，要推到 11 月 4 日，两次完成的副本 id 才不同。
        final id = await daily(basis: TodoRepeatBasis.completion, dueDay: 3);
        final first = (await db.completeTodo(
          id,
          now: afterMidnight,
          boundary: fourAm,
        ))!;
        expect(first.nextDue, DateTime(2026, 11, 4));
        final second = (await db.completeTodo(
          id,
          now: DateTime(2026, 11, 3, 9),
          boundary: fourAm,
        ))!;
        expect(second.copyId, isNot(first.copyId));

        final reopened = (await db.uncompleteTodo(second.copyId!))!;
        expect(reopened.rolledBack, isTrue);
        final kept = (await db.getTodo(first.copyId!))!;
        expect(kept.dueDate, '2026-11-03');
        expect(kept.completedAt, afterMidnight);
        final series = (await db.getTodo(id))!;
        expect(series.dueDate, '2026-11-04');
        expect(
          decodeTodoMetadata(series.metadata)[TodoMetadataKeys.repeatDone],
          1,
        );
      },
    );

    test(
      'uncompleting an occurrence done before the day start rolls back',
      () async {
        final id = await daily();
        final result = (await db.completeTodo(
          id,
          now: afterMidnight,
          boundary: fourAm,
        ))!;
        final reopened = (await db.uncompleteTodo(result.copyId!))!;
        expect(reopened.rolledBack, isTrue);
        expect((await db.getTodo(id))!.dueDate, '2026-11-02');
      },
    );
  });

  group('schema v19 migration', () {
    Future<File> v18DatabaseFile({required bool keepTodoTables}) async {
      final root = await Directory.systemTemp.createTemp('jotsy_v19_todos');
      addTearDown(() => root.delete(recursive: true));
      final file = File('${root.path}/v18.sqlite');
      final original = AppDatabase.forTesting(NativeDatabase(file));
      try {
        await original.createDiary(
          title: '升级前的日记',
          contentDocJson: '[{"insert":"正文\\n"}]',
          contentText: '正文',
          metadataJson: '{}',
        );
        if (keepTodoTables) {
          await original.createTodo(const TodoInput(title: '降级前写的'));
        }
      } finally {
        await original.close();
      }
      final legacy = sqlite3.open(file.path);
      if (!keepTodoTables) {
        legacy.execute('DROP TABLE todos');
        legacy.execute('DROP TABLE todo_lists');
      }
      legacy.execute('PRAGMA user_version = 18');
      legacy.close();
      return file;
    }

    test('v18 upgrade creates the tables and keeps the diaries', () async {
      final file = await v18DatabaseFile(keepTodoTables: false);
      final migrated = AppDatabase.forTesting(NativeDatabase(file));
      try {
        final diary = await migrated.select(migrated.diaries).getSingle();
        expect(diary.title, '升级前的日记');
        await migrated.createTodo(const TodoInput(title: '新的'));
        expect(await migrated.watchOpenTodos().first, hasLength(1));
      } finally {
        await migrated.close();
      }
    });

    test('upgrading over tables a downgrade left keeps their rows', () async {
      final file = await v18DatabaseFile(keepTodoTables: true);
      final migrated = AppDatabase.forTesting(NativeDatabase(file));
      try {
        final rows = await migrated.select(migrated.todos).get();
        expect(rows.single.title, '降级前写的');
        final version = await migrated
            .customSelect('PRAGMA user_version')
            .getSingle();
        expect(version.read<int>('user_version'), migrated.schemaVersion);
      } finally {
        await migrated.close();
      }
    });
  });
}
