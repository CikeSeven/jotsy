import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/services/app_service.dart';
import 'package:node_diary/core/services/settings_service.dart';
import 'package:node_diary/ui/todos/controllers/todo_focus_controller.dart';
import 'package:node_diary/ui/todos/models/todo_focus_run.dart';
import 'package:node_diary/ui/todos/providers/todo_providers.dart';
import 'package:node_diary/ui/todos/providers/todo_reminder_providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/fake_todo_notifications.dart';

/// 专注计时的控制器：开始排通知、暂停撤下、继续按新的结束时刻重排；走完按
/// 计划时刻记一行；提前结束满 60 秒才记；进程重启后读回接着算；休息与下一
/// 轮；功能关掉时停下、不记。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  late SettingsService settings;
  late FakeTodoNotificationGateway gateway;
  final start = DateTime(2026, 11, 28, 9);
  late DateTime clock;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    db = AppDatabase.forTesting(NativeDatabase.memory());
    settings = await SettingsService.create();
    await settings.setAppFeaturesRaw('{"todos":true}');
    gateway = FakeTodoNotificationGateway();
    clock = start;
  });
  tearDown(() => db.close());

  Future<ProviderContainer> container() async {
    final c = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        settingsServiceProvider.overrideWith((ref) async => settings),
        todoNowProvider.overrideWithValue(() => clock),
        todoNotificationGatewayProvider.overrideWithValue(gateway),
      ],
    );
    await c.read(settingsServiceProvider.future);
    c.read(todoFocusProvider);
    // 读回本机保存的计时是异步的。
    for (var i = 0; i < 5; i++) {
      await Future<void>.delayed(Duration.zero);
    }
    return c;
  }

  Future<List<TodoFocusRow>> sessions() =>
      db.select(db.todoFocusSessions).get();

  test('pausing and resuming moves the end; running out records it', () async {
    final c = await container();
    final focus = c.read(todoFocusProvider.notifier);
    await focus.start(todoId: 't1', title: '写报告');
    expect(gateway.focus!.endsAt, start.add(const Duration(minutes: 25)));
    expect(gateway.focus!.title, contains('写报告'));

    clock = start.add(const Duration(minutes: 10));
    await focus.pause();
    expect(gateway.focus, isNull);
    clock = start.add(const Duration(minutes: 15));
    await focus.resume();
    expect(gateway.focus!.endsAt, start.add(const Duration(minutes: 30)));

    clock = start.add(const Duration(minutes: 31));
    await focus.check();
    final state = c.read(todoFocusProvider);
    expect(state.run, isNull);
    expect(state.ended!.focusedSeconds, 1500);
    final row = (await sessions()).single;
    expect(row.todoId, 't1');
    expect(row.endedAt, start.add(const Duration(minutes: 30)));
    expect(row.focusedSeconds, 1500);
    expect(TodoFocusOutcome.of(row.outcome), TodoFocusOutcome.completed);
    c.dispose();
  });

  test('ending early keeps what was focused, from a minute on', () async {
    final c = await container();
    final focus = c.read(todoFocusProvider.notifier);
    await focus.start(todoId: null, title: '');
    clock = start.add(const Duration(minutes: 10));
    await focus.stop();
    expect(c.read(todoFocusProvider).idle, isTrue);
    await focus.start(todoId: null, title: '');
    clock = clock.add(const Duration(seconds: 30));
    await focus.stop();
    final rows = await sessions();
    expect(rows.single.focusedSeconds, 600);
    expect(TodoFocusOutcome.of(rows.single.outcome), TodoFocusOutcome.stopped);
    expect(gateway.focusCancels, greaterThanOrEqualTo(2));
    c.dispose();
  });

  test('after a restart a run that ran out is recorded at its end', () async {
    var c = await container();
    await c.read(todoFocusProvider.notifier).start(todoId: 't1', title: '写报告');
    c.dispose();

    clock = start.add(const Duration(hours: 2));
    c = await container();
    final state = c.read(todoFocusProvider);
    expect(state.ended?.phase, TodoFocusPhase.focus);
    final row = (await sessions()).single;
    expect(row.endedAt, start.add(const Duration(minutes: 25)));
    c.dispose();

    // 再开一次不重复记。
    c = await container();
    expect(await sessions(), hasLength(1));
    expect(c.read(todoFocusProvider).ended, isNotNull);
    c.dispose();
  });

  test('a break follows a focus, then the next round', () async {
    final c = await container();
    final focus = c.read(todoFocusProvider.notifier);
    await focus.start(todoId: 't1', title: '写报告');
    clock = start.add(const Duration(minutes: 26));
    await focus.check();
    await focus.startBreak();
    var run = c.read(todoFocusProvider).run!;
    expect(run.phase, TodoFocusPhase.shortBreak);
    expect(run.plannedSeconds, 5 * 60);
    clock = clock.add(const Duration(minutes: 6));
    await focus.check();
    expect(c.read(todoFocusProvider).ended!.phase, TodoFocusPhase.shortBreak);
    await focus.startNext();
    run = c.read(todoFocusProvider).run!;
    expect((run.phase, run.round, run.todoId), (TodoFocusPhase.focus, 2, 't1'));
    expect(await sessions(), hasLength(1), reason: '休息不记');
    c.dispose();
  });

  test(
    'skipBreak starts the next focus round and setRunTodo relinks live',
    () async {
      final c = await container();
      final focus = c.read(todoFocusProvider.notifier);
      await focus.start(todoId: null, title: '');
      expect(c.read(todoFocusProvider).run!.todoId, isNull);

      await focus.setRunTodo(todoId: 't2', title: '补齐单测');
      expect(c.read(todoFocusProvider).run!.todoId, 't2');
      expect(gateway.focus!.title, contains('补齐单测'));

      clock = start.add(const Duration(minutes: 26));
      await focus.check();
      await focus.startBreak();
      expect(c.read(todoFocusProvider).run!.phase, TodoFocusPhase.shortBreak);

      await focus.skipBreak();
      final next = c.read(todoFocusProvider).run!;
      expect(next.phase, TodoFocusPhase.focus);
      expect(next.round, 2);
      expect(next.todoId, 't2');
      c.dispose();
    },
  );

  group('focusing on a duration habit', () {
    Future<String> habit(TodoHabitKind kind) => db.createTodoHabit(
      TodoHabitInput(
        title: '冥想',
        habit: TodoHabit(kind: kind, goal: 15),
      ),
    );

    Future<List<TodoCheckinRow>> checkins() => db.select(db.todoCheckins).get();

    test('a finished or stopped session logs its minutes', () async {
      final id = await habit(TodoHabitKind.duration);
      final c = await container();
      final focus = c.read(todoFocusProvider.notifier);
      await focus.start(todoId: id, title: '冥想');
      clock = start.add(const Duration(minutes: 26));
      await focus.check();
      await focus.dismiss();
      await focus.start(todoId: id, title: '冥想');
      clock = clock.add(const Duration(minutes: 7, seconds: 40));
      await focus.stop();

      final rows = await checkins();
      expect(rows.map((TodoCheckinRow r) => r.value), <double>[25, 8]);
      expect(rows.first.day, '2026-11-28');
      expect(rows.first.createdAt, start.add(const Duration(minutes: 25)));
      final sessionIds = (await sessions()).map((r) => r.sessionId).toSet();
      for (final row in rows) {
        final meta = jsonDecode(row.metadata) as Map<String, Object?>;
        expect(sessionIds, contains(meta['focusSessionId']));
      }
      c.dispose();
    });

    test('other habits, ended habits and short sessions log nothing', () async {
      final check = await habit(TodoHabitKind.check);
      final ended = await habit(TodoHabitKind.duration);
      await db.setTodoHabitEnded(ended, ended: true);
      final short = await habit(TodoHabitKind.duration);
      final c = await container();
      final focus = c.read(todoFocusProvider.notifier);
      for (final id in <String>[check, ended]) {
        await focus.start(todoId: id, title: '');
        clock = clock.add(const Duration(minutes: 5));
        await focus.stop();
      }
      await focus.start(todoId: short, title: '');
      clock = clock.add(const Duration(seconds: 50));
      await focus.stop();

      expect(await sessions(), hasLength(2));
      expect(await checkins(), isEmpty);
      c.dispose();
    });

    test(
      'rolls back the focus session if the habit check-in write fails',
      () async {
        final id = await habit(TodoHabitKind.duration);
        final c = await container();
        final focus = c.read(todoFocusProvider.notifier);
        await db.customStatement('''
        CREATE TRIGGER fail_habit_checkin
        BEFORE INSERT ON todo_checkins
        BEGIN
          SELECT RAISE(ABORT, 'simulated checkin write failure');
        END;
      ''');

        await focus.start(todoId: id, title: '冥想');
        clock = start.add(const Duration(minutes: 10));
        await expectLater(focus.stop(), throwsA(anything));
        expect(await sessions(), isEmpty, reason: '打卡写入失败时专注记录必须一同回滚');
        expect(await checkins(), isEmpty);

        await db.customStatement('DROP TRIGGER fail_habit_checkin');
        await focus.start(todoId: id, title: '冥想');
        clock = clock.add(const Duration(minutes: 10));
        await focus.stop();
        expect(await sessions(), hasLength(1));
        expect(await checkins(), hasLength(1));
        c.dispose();
      },
    );
  });

  test('turning the timer off stops it without recording', () async {
    final c = await container();
    await c.read(todoFocusProvider.notifier).start(todoId: null, title: '');
    clock = start.add(const Duration(minutes: 10));
    await settings.setAppFeaturesRaw('{"todos":true,"todoFocus":false}');
    for (var i = 0; i < 5; i++) {
      await Future<void>.delayed(Duration.zero);
    }
    expect(c.read(todoFocusProvider).idle, isTrue);
    expect(gateway.focus, isNull);
    expect(await sessions(), isEmpty);
    await c.read(todoFocusProvider.notifier).start(todoId: null, title: '');
    expect(c.read(todoFocusProvider).idle, isTrue, reason: '关着时不能开始');
    c.dispose();
  });

  test('todoFocusTodayProvider reports streaks beyond 401 days', () async {
    await db.transaction(() async {
      // 从昨天往前连续 410 天都有专注（先不记今天，覆盖 400 天边界）。
      for (var offset = 1; offset <= 410; offset++) {
        final day = DateTime(start.year, start.month, start.day - offset, 9);
        await db.addTodoFocusSession(
          TodoFocusInput(
            todoId: null,
            startedAt: day,
            endedAt: day.add(const Duration(minutes: 25)),
            plannedSeconds: 1500,
            focusedSeconds: 1500,
            outcome: TodoFocusOutcome.completed,
          ),
        );
      }
    });
    final c = await container();
    final sub = c.listen(todoFocusTodayProvider, (_, _) {});
    Future<void> waitStreak(int expected) async {
      for (var i = 0; i < 100; i++) {
        if (c.read(todoFocusTodayProvider).streakDays == expected) return;
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(c.read(todoFocusTodayProvider).streakDays, expected);
    }

    await waitStreak(410);

    // 再记今天一段，应显示 411 天而非卡在 401。
    await db.addTodoFocusSession(
      TodoFocusInput(
        todoId: null,
        startedAt: start,
        endedAt: start.add(const Duration(minutes: 25)),
        plannedSeconds: 1500,
        focusedSeconds: 1500,
        outcome: TodoFocusOutcome.completed,
      ),
    );
    await waitStreak(411);
    sub.close();
    c.dispose();
  });
}
