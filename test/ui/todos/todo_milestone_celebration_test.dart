import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/services/app_service.dart';
import 'package:node_diary/core/services/settings_service.dart';
import 'package:node_diary/ui/settings/providers/app_features_provider.dart';
import 'package:node_diary/ui/todos/models/todo_settings.dart';
import 'package:node_diary/ui/todos/providers/todo_achievement_providers.dart';
import 'package:node_diary/ui/todos/providers/todo_providers.dart';
import 'package:node_diary/ui/todos/viewmodels/todo_milestones.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _waitFor(bool Function() ready, {required String reason}) async {
  // 等看板反映这次写入后再断言，避免把 Drift 尚未出值误判为没有弹窗。
  for (var attempt = 0; attempt < 100 && !ready(); attempt++) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  expect(ready(), isTrue, reason: reason);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;
  late SettingsService settings;
  late ProviderContainer container;
  late DateTime now;
  late DateTime createdDay;
  late List<TodoMilestoneId> offered;

  TodoMilestone? pending() => container.read(todoMilestoneCelebrationProvider);
  TodoMilestone? take() =>
      container.read(todoMilestoneCelebrationProvider.notifier).take();
  TodoMilestoneBoard? board() => container.read(todoMilestoneBoardProvider);

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    settings = await SettingsService.create();
    db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final clock = DateTime.now();
    now = DateTime(clock.year, clock.month, clock.day, 12);
    createdDay = DateTime(now.year, now.month, now.day);
    offered = <TodoMilestoneId>[];
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        settingsServiceProvider.overrideWith((_) async => settings),
        todoNowProvider.overrideWithValue(() => now),
      ],
    );
    addTearDown(container.dispose);
  });

  Future<String> createHabit({
    double goal = 1,
    TodoHabitGoalMode mode = TodoHabitGoalMode.atLeast,
  }) => db.createTodoHabit(
    TodoHabitInput(
      title: 'Read',
      habit: TodoHabit(kind: TodoHabitKind.amount, goal: goal, mode: mode),
    ),
  );

  Future<String?> log(String habit, {double value = 1, DateTime? day}) =>
      db.addTodoCheckin(
        TodoCheckinInput(todoId: habit, day: day ?? now, value: value),
      );

  Future<void> start({
    bool todos = true,
    TodoMilestoneSettings milestones = TodoMilestoneSettings.defaults,
  }) async {
    await settings.setAppFeaturesRaw('{"todos":$todos}');
    await saveTodoSettings(settings, TodoSettings(milestones: milestones));
    await container.read(settingsServiceProvider.future);
    expect(container.read(appFeaturesProvider).todos, todos);
    expect(container.read(todoSettingsProvider).milestones, milestones);
    container.listen(todoMilestoneCelebrationProvider, (_, next) {
      if (next != null) offered.add(next.id);
    }, fireImmediately: true);
  }

  Future<void> expectUnlocked(TodoMilestoneId id, bool unlocked) async {
    await _waitFor(
      () => board()?[id]?.unlocked == unlocked,
      reason: '${id.name}.unlocked should become $unlocked',
    );
    await container.pump();
  }

  test('already unlocked milestones form the baseline on startup', () async {
    final habit = await createHabit();
    await log(habit);
    await start();
    await expectUnlocked(TodoMilestoneId.firstGoal, true);

    expect(pending(), isNull);
    expect(take(), isNull);
    expect(offered, isEmpty);
    expect(
      TodoSettings.decode(settings.todoSettingsRaw).milestones.celebrated,
      isEmpty,
    );
  });

  test(
    'new milestones are consumed, persisted and never offered again',
    () async {
      final habit = await createHabit();
      await start();
      await expectUnlocked(TodoMilestoneId.firstGoal, false);

      final checkin = await log(habit);
      await expectUnlocked(TodoMilestoneId.firstGoal, true);
      final milestone = pending();
      expect(milestone?.id, TodoMilestoneId.firstGoal);
      expect(milestone?.unlockedOn, createdDay);
      expect(take(), milestone);
      expect(pending(), isNull);
      expect(take(), isNull);
      expect(
        TodoSettings.decode(settings.todoSettingsRaw).milestones.celebrated,
        {'firstGoal'},
      );

      await db.deleteTodoCheckin(checkin!);
      await expectUnlocked(TodoMilestoneId.firstGoal, false);
      await log(habit);
      await expectUnlocked(TodoMilestoneId.firstGoal, true);
      expect(offered, [TodoMilestoneId.firstGoal]);
      expect(pending(), isNull);
    },
  );

  test(
    'an id already saved as celebrated is suppressed on a new unlock',
    () async {
      final habit = await createHabit();
      await start(
        milestones: const TodoMilestoneSettings(celebrated: {'firstGoal'}),
      );
      await expectUnlocked(TodoMilestoneId.firstGoal, false);
      await log(habit);
      await expectUnlocked(TodoMilestoneId.firstGoal, true);

      expect(pending(), isNull);
      expect(offered, isEmpty);
    },
  );

  for (final (label, todos, popup) in [
    ('popup preference', true, false),
    ('todos feature', false, true),
  ]) {
    test(
      'a disabled $label suppresses celebrations and data subscriptions',
      () async {
        final habit = await createHabit();
        await start(
          todos: todos,
          milestones: TodoMilestoneSettings(popup: popup),
        );
        expect(pending(), isNull);
        expect(container.exists(todoMilestoneBoardProvider), isFalse);

        await log(habit);
        await container.pump();
        expect(pending(), isNull);
        expect(offered, isEmpty);
        expect(container.exists(todoMilestoneBoardProvider), isFalse);
      },
    );
  }

  test(
    'simultaneous unlocks offer the hardest one and remember them all',
    () async {
      final habit = await createHabit(goal: 2);
      // 每天一笔低于目标。最后一笔补足当天目标，也恰好是累计第 365 笔。
      await db.transaction(() async {
        for (var offset = 0; offset < 364; offset++) {
          await log(
            habit,
            day: DateTime(
              createdDay.year,
              createdDay.month,
              createdDay.day + offset,
            ),
          );
        }
      });
      now = DateTime(
        createdDay.year,
        createdDay.month,
        createdDay.day + 363,
        12,
      );
      await start(
        milestones: const TodoMilestoneSettings(celebrated: {'streak7'}),
      );
      await expectUnlocked(TodoMilestoneId.checkins365, false);
      expect(board()![TodoMilestoneId.checkins365]?.current, 364);
      expect(board()![TodoMilestoneId.firstGoal]?.unlocked, isFalse);

      await log(habit);
      await expectUnlocked(TodoMilestoneId.checkins365, true);
      expect(board()![TodoMilestoneId.firstGoal]?.unlocked, isTrue);
      expect(offered, [TodoMilestoneId.checkins365]);
      expect(take()?.id, TodoMilestoneId.checkins365);
      expect(pending(), isNull);
      expect(
        TodoSettings.decode(settings.todoSettingsRaw).milestones.celebrated,
        {'firstGoal', 'checkins365', 'streak7'},
      );
    },
  );

  test(
    'rolling over to a new day baselines a streak earned without a new log',
    () async {
      await createHabit(mode: TodoHabitGoalMode.atMost);
      final habit = await createHabit();
      now = DateTime(createdDay.year, createdDay.month, createdDay.day + 5, 23);
      await start();
      await expectUnlocked(TodoMilestoneId.streak7, false);

      now = DateTime(now.year, now.month, now.day + 1);
      container.read(todoTodayProvider.notifier).refresh();
      await expectUnlocked(TodoMilestoneId.streak7, true);
      expect(board()![TodoMilestoneId.streak7]?.unlockedOn, now);
      expect(pending(), isNull);
      expect(offered, isEmpty);

      await log(habit);
      await expectUnlocked(TodoMilestoneId.firstGoal, true);
      expect(offered, [TodoMilestoneId.firstGoal]);
    },
  );
}
