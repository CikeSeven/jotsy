import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/todos/pages/todo_achievements_page.dart';
import 'package:node_diary/ui/todos/sections/todo_achievement_cards.dart';
import 'package:node_diary/ui/todos/viewmodels/todo_milestones.dart';
import 'package:node_diary/ui/todos/widgets/todo_achievement_focus_card.dart';
import 'package:node_diary/ui/todos/widgets/todo_achievement_heatmap.dart';
import 'package:node_diary/ui/todos/widgets/todo_achievement_hero.dart';
import 'package:node_diary/ui/todos/widgets/todo_milestone_badge.dart';

import 'todo_achievements_harness.dart';
import 'todos_page_harness.dart' show unmountTodos;

DateTime _todayAtNoon() {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day, 12);
}

DateTime _before(DateTime today, int days) =>
    DateTime(today.year, today.month, today.day - days, 12);

Future<void> _seedActivity(AppDatabase db, DateTime today) async {
  final todo = await db.createTodo(const TodoInput(title: 'Send report'));
  final habit = await db.createTodoHabit(
    TodoHabitInput(
      title: 'Read',
      habit: TodoHabit(kind: TodoHabitKind.check, goal: 1),
    ),
  );
  // 三类记录分属三天，关闭专注时才能看出专注独占的那天有没有被扣掉。
  await db.completeTodo(todo, now: _before(today, 14));
  await db.addTodoCheckin(TodoCheckinInput(todoId: habit, day: today));
  final start = _before(today, 1);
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
}

Finder _inCard(Type card, String text) =>
    find.descendant(of: find.byType(card), matching: find.text(text));

Future<void> _scrollTo(WidgetTester tester, Finder target) async {
  final list = find.descendant(
    of: find.byType(ListView),
    matching: find.byType(Scrollable),
  );
  await tester.scrollUntilVisible(
    target,
    300,
    scrollable: list,
    maxScrolls: 12,
  );
  await pumpAchievementTransition(tester);
  expect(target.hitTestable(), findsOneWidget);
  expect(tester.takeException(), isNull);
}

void main() {
  final l10n = lookupAppLocalizations(const Locale('zh'));
  final hero = find.byType(TodoAchievementHero);

  for (final (brightness, reducedMotion) in [
    (Brightness.light, false),
    (Brightness.dark, true),
  ]) {
    testWidgets('renders recorded achievements in ${brightness.name} theme', (
      tester,
    ) async {
      final today = _todayAtNoon();
      await pumpTodoAchievementsApp(
        tester,
        home: const TodoAchievementsPage(),
        brightness: brightness,
        disableAnimations: reducedMotion,
        now: today,
        seed: (db) => _seedActivity(db, today),
      );
      try {
        await pumpUntilAchievementShows(tester, hero);
        if (!reducedMotion) await pumpAchievementTransition(tester);
        expect(Theme.of(tester.element(hero)).brightness, brightness);
        expect(find.text(l10n.todoAchievementsTitle), findsOneWidget);
        expect(
          _inCard(
            TodoAchievementHero,
            DateFormat.y(l10n.localeName).format(today),
          ),
          findsOneWidget,
        );
        expect(
          find.text(l10n.todoAchieveHeroCaption).hitTestable(),
          findsOneWidget,
        );
        for (final label in [
          l10n.todoAchieveTileTodos,
          l10n.todoAchieveTileFocus,
          l10n.todoAchieveTileCheckins,
          l10n.todoAchieveTileGoals,
        ]) {
          expect(
            _inCard(TodoAchievementTiles, label).hitTestable(),
            findsOneWidget,
          );
        }
        expect(tester.takeException(), isNull);

        await tester.tap(find.text(l10n.todoAchieveRangeWeek));
        if (reducedMotion) {
          await tester.pump();
        } else {
          await pumpAchievementTransition(tester);
        }
        expect(
          _inCard(TodoAchievementHero, l10n.todoAchieveRangeWeek),
          findsOneWidget,
        );
        expect(
          _inCard(
            TodoAchievementHero,
            today.weekday == DateTime.monday ? '1' : '2',
          ),
          findsOneWidget,
        );

        await tester.tap(find.text(l10n.todoAchieveRangeAll));
        if (reducedMotion) {
          await tester.pump();
        } else {
          await pumpAchievementTransition(tester);
        }
        final firstDay = _before(today, 14);
        final firstDate = firstDay.year == today.year
            ? l10n.formatMonthDay(firstDay)
            : l10n.formatFullDate(firstDay);
        expect(
          _inCard(TodoAchievementHero, l10n.todoAchieveSince(firstDate)),
          findsOneWidget,
        );
        expect(_inCard(TodoAchievementHero, '3'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await _scrollTo(tester, find.text(l10n.todoAchieveJourneyTitle));
        await _scrollTo(tester, find.text(l10n.todoAchievePeakTitle));
        expect(find.byType(TodoAchievementFocusCard), findsOneWidget);
        await _scrollTo(tester, find.text(l10n.todoAchieveHeatmapTitle));
        expect(find.text(l10n.todoAchieveHeatmapActive(3)), findsOneWidget);
        await _scrollTo(tester, find.text(l10n.todoMilestonesTitle));
        expect(
          find.text(
            l10n.todoMilestonesUnlocked(1, TodoMilestoneId.values.length),
          ),
          findsOneWidget,
        );
        await _scrollTo(tester, find.text(l10n.todoAchieveBestsTitle));

        // 滚回顶部后，已播放过入场的大卡保持可见，不得隐藏重播。
        final list = find.descendant(
          of: find.byType(ListView),
          matching: find.byType(Scrollable),
        );
        await tester.scrollUntilVisible(hero, -400, scrollable: list);
        await tester.pump();
        final heroOpacity = tester.widget<Opacity>(
          find.ancestor(of: hero, matching: find.byType(Opacity)).first,
        );
        expect(heroOpacity.opacity, 1.0, reason: '上下滑动回到已看过的区块时不应隐藏并重播入场动画');
      } finally {
        await unmountTodos(tester);
      }
    });
  }

  testWidgets('empty records show the hint and omit activity history', (
    tester,
  ) async {
    await pumpTodoAchievementsApp(tester, home: const TodoAchievementsPage());
    try {
      await pumpUntilAchievementShows(tester, find.text(l10n.todoAchieveEmpty));
      await _scrollTo(tester, find.text(l10n.todoMilestonesTitle));
      for (final card in [
        TodoAchievementHeatmap,
        TodoAchievementJourneyCard,
        TodoAchievementBestsCard,
      ]) {
        expect(find.byType(card), findsNothing);
      }
      expect(tester.takeException(), isNull);
    } finally {
      await unmountTodos(tester);
    }
  });

  testWidgets('disabled focus removes its tiles, activity and milestones', (
    tester,
  ) async {
    final today = _todayAtNoon();
    await pumpTodoAchievementsApp(
      tester,
      home: const TodoAchievementsPage(),
      now: today,
      focusEnabled: false,
      seed: (db) => _seedActivity(db, today),
    );
    try {
      await pumpUntilAchievementShows(tester, hero);
      expect(find.text(l10n.todoAchieveHeroCaptionNoFocus), findsOneWidget);
      expect(
        _inCard(TodoAchievementTiles, l10n.todoAchieveTileFocus),
        findsNothing,
      );
      await _scrollTo(tester, find.text(l10n.todoAchieveHeatmapTitle));
      expect(find.text(l10n.todoAchieveHeatmapActive(2)), findsOneWidget);
      expect(find.byType(TodoAchievementFocusCard), findsNothing);
      await _scrollTo(tester, find.text(l10n.todoMilestonesTitle));
      final badges = tester.widgetList<TodoMilestoneBadge>(
        find.byType(TodoMilestoneBadge),
      );
      expect(
        badges.map((badge) => badge.milestone.id),
        unorderedEquals([
          for (final id in TodoMilestoneId.values)
            if (id.metric != TodoMilestoneMetric.focusHours) id,
        ]),
      );
      await _scrollTo(tester, find.text(l10n.todoAchieveBestsTitle));
      expect(find.text(l10n.todoAchieveBestFocusDay), findsNothing);
      expect(tester.takeException(), isNull);
    } finally {
      await unmountTodos(tester);
    }
  });
}
