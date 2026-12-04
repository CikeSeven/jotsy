import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/services/app_features.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/explore/controllers/explore_module_actions.dart';
import 'package:node_diary/ui/explore/models/explore_layout.dart';
import 'package:node_diary/ui/explore/models/explore_module_id.dart';
import 'package:node_diary/ui/explore/sections/explore_achievements_card.dart';
import 'package:node_diary/ui/explore/sections/explore_content_view.dart';
import 'package:node_diary/ui/explore/widgets/explore_shared_widgets.dart';
import 'package:node_diary/ui/todos/providers/todo_achievement_providers.dart';
import 'package:node_diary/ui/todos/viewmodels/todo_achievements.dart';
import 'package:node_diary/ui/todos/viewmodels/todo_habit_board.dart';
import 'package:node_diary/ui/todos/viewmodels/todo_habit_calendar.dart';
import 'package:node_diary/ui/todos/viewmodels/todo_milestones.dart';
import 'package:node_diary/ui/todos/widgets/todo_milestone_badge.dart';

import '../../../support/expressive_test_theme.dart';

class _RecordingActions extends ExploreModuleActions {
  int opened = 0;

  @override
  void openTodoAchievements() => opened++;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

TodoAchievements _activity({bool unlockFour = false}) {
  final today = DateTime(2026, 12, 4);
  return TodoAchievements.build(
    board: TodoHabitBoard.empty,
    checkins: const [],
    moments: [
      if (unlockFour)
        TodoHabitMoment(
          todoId: 'reading',
          title: 'Read',
          habit: TodoHabit(kind: TodoHabitKind.check, goal: 1),
          day: today,
          minute: null,
          value: 1,
        ),
    ],
    // 上周的一件待办可绊住误用累计天数的测试，另外三个日期都在本周。
    completions: [
      DateTime(2026, 11, 27, 9),
      ...List.filled(99, DateTime(2026, 11, 30, 9)),
      ...List.filled(400, DateTime(2026, 12, 1, 9)),
      if (unlockFour) ...List.filled(500, DateTime(2026, 12, 3, 9)),
    ],
    focus: [
      for (final (index, startHour, hours) in [
        (0, 7, 4),
        (1, 12, 4),
        (2, 17, 2),
      ])
        TodoFocusRow(
          id: index,
          sessionId: 'session-$index',
          startedAt: DateTime(2026, 12, 2, startHour),
          endedAt: DateTime(2026, 12, 2, startHour + hours),
          plannedSeconds: hours * Duration.secondsPerHour,
          focusedSeconds: hours * Duration.secondsPerHour,
          outcome: TodoFocusOutcome.completed.name,
          metadata: '{}',
        ),
    ],
    today: today,
  );
}

void main() {
  final l10n = lookupAppLocalizations(const Locale('zh'));
  final data = _activity();
  final board = TodoMilestoneBoard.build(data, focusEnabled: true);
  const expectedBadges = [
    TodoMilestoneId.focus10,
    TodoMilestoneId.todos100,
    TodoMilestoneId.todos1000,
  ];

  Future<void> pumpCard(
    WidgetTester tester, {
    _RecordingActions? actions,
  }) async {
    tester.view.physicalSize = const Size(400, 860);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const card = ExploreAchievementsCard();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          todoAchievementsProvider.overrideWithValue(data),
          todoMilestoneBoardProvider.overrideWithValue(board),
        ],
        child: MaterialApp(
          theme: expressiveTestTheme(Brightness.light),
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: actions == null
                ? card
                : ExploreActionsScope(actions: actions, child: card),
          ),
        ),
      ),
    );
  }

  testWidgets('the card shows this week and opens achievements when tapped', (
    tester,
  ) async {
    final actions = _RecordingActions();
    await pumpCard(tester, actions: actions);
    expect(find.text(l10n.exploreModuleAchievements), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
    expect(find.text(l10n.todoAchieveDayUnit(3)), findsOneWidget);
    expect(find.text(l10n.todoAchieveExploreWeek), findsOneWidget);
    expect(
      find.text(l10n.todoMilestonesUnlocked(2, TodoMilestoneId.values.length)),
      findsOneWidget,
    );
    expect(
      tester
          .widgetList<TodoMilestoneBadge>(find.byType(TodoMilestoneBadge))
          .map((badge) => badge.milestone.id),
      expectedBadges,
    );
    await tester.tap(find.byType(ExploreCard));
    await tester.pump();
    expect(actions.opened, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('tapping the card without an actions scope is safe', (
    tester,
  ) async {
    await pumpCard(tester);
    await tester.tap(find.byType(ExploreCard));
    await tester.pump();
    expect(find.byType(ExploreAchievementsCard), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('badges fill remaining slots with the highest locked progress', () {
    expect(
      ExploreAchievementsCard.badgesOf(board).map((badge) => badge.id),
      expectedBadges,
    );
  });

  test('badges keep only the three most recently unlocked milestones', () {
    final four = TodoMilestoneBoard.build(
      _activity(unlockFour: true),
      focusEnabled: true,
    );
    expect(four.unlockedCount, 4);
    expect(ExploreAchievementsCard.badgesOf(four).map((badge) => badge.id), [
      TodoMilestoneId.firstGoal,
      TodoMilestoneId.todos1000,
      TodoMilestoneId.focus10,
    ]);
  });

  test('the layout hides the achievements card when todos are disabled', () {
    final layout = ExploreLayout.defaults;
    expect(layout.module(ExploreModuleId.achievements).visible, isTrue);
    final shown = ExploreContentView.shownModules(
      layout,
      const AppFeatures(todos: false),
      draftCount: 0,
    );
    expect(
      shown.map((config) => config.id),
      isNot(contains(ExploreModuleId.achievements)),
    );
  });
}
