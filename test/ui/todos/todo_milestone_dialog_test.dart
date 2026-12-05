import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/todos/viewmodels/todo_milestones.dart';
import 'package:node_diary/ui/todos/widgets/todo_milestone_dialog.dart';

import 'todo_achievements_harness.dart';
import 'todos_page_harness.dart' show unmountTodos;

void main() {
  final l10n = lookupAppLocalizations(const Locale('zh'));
  final milestone = TodoMilestone(
    id: TodoMilestoneId.firstGoal,
    current: 1,
    unlockedOn: DateTime(2026, 12, 4),
    habitTitle: 'Read',
  );
  const next = TodoMilestone(id: TodoMilestoneId.streak7, current: 2);
  const homeKey = Key('dialog-home');
  final dialog = find.byType(TodoMilestoneDialog);
  final nextTitle = l10n.todoMilestoneNext(
    l10n.todoMilestoneStreak(next.target),
  );
  final nextProgress = l10n.todoMilestoneProgress(next.current, next.target);

  testWidgets('the dialog shows the milestone and returns true for view', (
    tester,
  ) async {
    await pumpTodoAchievementsApp(
      tester,
      home: const Scaffold(key: homeKey),
      disableAnimations: false,
    );
    try {
      final result = showTodoMilestoneDialog(
        tester.element(find.byKey(homeKey)),
        milestone: milestone,
        next: next,
      );
      await pumpAchievementTransition(tester);
      expect(find.text(l10n.todoMilestoneUnlocked), findsOneWidget);
      expect(find.text(l10n.todoMilestoneFirstGoal), findsOneWidget);
      expect(
        find.text(l10n.todoMilestoneFirstGoalDesc(milestone.habitTitle!)),
        findsOneWidget,
      );
      expect(find.text(nextTitle), findsOneWidget);
      expect(find.text(nextProgress), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(find.text(l10n.todoMilestoneView));
      await pumpAchievementTransition(tester);
      expect(await result, isTrue);
      expect(dialog, findsNothing);
      expect(tester.takeException(), isNull);
    } finally {
      await unmountTodos(tester);
    }
  });

  testWidgets(
    'reduced motion shows the badge immediately and okay returns false',
    (tester) async {
      await pumpTodoAchievementsApp(
        tester,
        home: const Scaffold(key: homeKey),
        brightness: Brightness.dark,
      );
      try {
        final result = showTodoMilestoneDialog(
          tester.element(find.byKey(homeKey)),
          milestone: milestone,
          next: null,
        );
        await tester.pump();
        final badgeFade = tester.widget<FadeTransition>(
          find.descendant(of: dialog, matching: find.byType(FadeTransition)),
        );
        expect(badgeFade.opacity.value, 1);
        expect(find.text(l10n.todoMilestoneUnlocked), findsOneWidget);
        expect(find.text(nextTitle), findsNothing);
        expect(find.text(nextProgress), findsNothing);
        expect(tester.takeException(), isNull);

        await pumpAchievementTransition(tester);
        await tester.tap(find.text(l10n.todoMilestoneDismiss));
        await pumpAchievementTransition(tester);
        expect(await result, isFalse);
        expect(dialog, findsNothing);
        expect(tester.takeException(), isNull);
      } finally {
        await unmountTodos(tester);
      }
    },
  );
}
