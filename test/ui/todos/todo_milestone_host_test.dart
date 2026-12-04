import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/todos/pages/todo_achievements_page.dart';
import 'package:node_diary/ui/todos/providers/todo_achievement_providers.dart';
import 'package:node_diary/ui/todos/viewmodels/todo_milestones.dart';
import 'package:node_diary/ui/todos/widgets/todo_milestone_dialog.dart';
import 'package:node_diary/ui/todos/widgets/todo_milestone_host.dart';

import 'todo_achievements_harness.dart';
import 'todos_page_harness.dart' show unmountTodos;

void main() {
  final l10n = lookupAppLocalizations(const Locale('zh'));
  final host = find.byType(TodoMilestoneCelebrationHost);
  final dialog = find.byType(TodoMilestoneDialog, skipOffstage: false);

  for (final covered in [false, true]) {
    testWidgets(
      covered
          ? 'an unlock waits for the home route to return and shows only once'
          : 'an unlock on the current home route opens achievements once',
      (tester) async {
        final now = DateTime.now();
        late String habit;
        final db = await pumpTodoAchievementsApp(
          tester,
          home: const Scaffold(body: TodoMilestoneCelebrationHost()),
          now: now,
          seed: (db) async {
            habit = await db.createTodoHabit(
              TodoHabitInput(
                title: 'Read',
                habit: TodoHabit(kind: TodoHabitKind.check, goal: 1),
              ),
            );
          },
        );
        try {
          final context = tester.element(host);
          final navigator = Navigator.of(context);
          final container = ProviderScope.containerOf(context);
          await pumpUntilAchievementFrame(
            tester,
            () =>
                container
                    .read(
                      todoMilestoneBoardProvider,
                    )?[TodoMilestoneId.firstGoal]
                    ?.unlocked ==
                false,
            reason: '写入打卡前应先建立未解锁的基线',
          );
          expect(dialog, findsNothing);

          if (covered) {
            const coveringKey = Key('covering-route');
            unawaited(
              navigator.push<void>(
                MaterialPageRoute<void>(
                  builder: (_) => const Scaffold(key: coveringKey),
                ),
              ),
            );
            await pumpAchievementTransition(tester);
            expect(find.byKey(coveringKey), findsOneWidget);
          }

          Future<void> log() async {
            final id = await tester.runAsync(
              () =>
                  db.addTodoCheckin(TodoCheckinInput(todoId: habit, day: now)),
            );
            expect(id, isNotNull);
          }

          await log();
          if (covered) {
            await pumpAchievementTransition(tester);
            expect(dialog, findsNothing);
            navigator.pop();
          }

          await pumpUntilAchievementShows(tester, dialog);
          await pumpAchievementTransition(tester);
          expect(find.text(l10n.todoMilestoneFirstGoal), findsOneWidget);
          expect(container.read(todoMilestoneCelebrationProvider), isNull);

          if (covered) {
            await tester.tap(find.text(l10n.todoMilestoneDismiss));
          } else {
            await tester.tap(find.text(l10n.todoMilestoneView));
            await pumpAchievementTransition(tester);
            expect(find.byType(TodoAchievementsPage), findsOneWidget);
            navigator.pop();
          }
          await pumpAchievementTransition(tester);
          expect(host, findsOneWidget);
          expect(dialog, findsNothing);

          await log();
          await pumpUntilAchievementFrame(
            tester,
            () => container.read(todoAchievementsProvider)?.totalCheckins == 2,
            reason: '重复记录必须已送达，才能确认没有重弹',
          );
          await pumpAchievementTransition(tester);
          expect(dialog, findsNothing);
          expect(tester.takeException(), isNull);
        } finally {
          await unmountTodos(tester);
        }
      },
    );
  }
}
