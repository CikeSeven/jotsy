import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/services/app_service.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/todos/models/todo_settings.dart';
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

  testWidgets(
    'undoing an unlock while covered suppresses the dialog and lets a real unlock show later',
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
                  .read(todoMilestoneBoardProvider)?[TodoMilestoneId.firstGoal]
                  ?.unlocked ==
              false,
          reason: '写入打卡前应先建立未解锁基线',
        );

        // 打卡详情是半透明底部面板（opaque: false）：首页不是当前页，但仍保持订阅。
        const coveringKey = Key('detail-sheet-route');
        unawaited(
          navigator.push<void>(
            PageRouteBuilder<void>(
              opaque: false,
              pageBuilder: (_, _, _) => const Scaffold(key: coveringKey),
            ),
          ),
        );
        await pumpAchievementTransition(tester);

        final checkinId = await tester.runAsync(
          () => db.addTodoCheckin(TodoCheckinInput(todoId: habit, day: now)),
        );
        await pumpUntilAchievementFrame(
          tester,
          () =>
              container.read(todoMilestoneCelebrationProvider)?.id ==
              TodoMilestoneId.firstGoal,
          reason: '打卡写入后应先进入待弹状态但暂不弹出',
        );
        expect(dialog, findsNothing);

        // 在详情面板内撤销，随后关闭面板回到首页：不应弹窗，也不应记入 celebrated。
        await tester.runAsync(() => db.deleteTodoCheckin(checkinId!));
        await pumpUntilAchievementFrame(
          tester,
          () =>
              container
                  .read(todoMilestoneBoardProvider)?[TodoMilestoneId.firstGoal]
                  ?.unlocked ==
              false,
          reason: '撤销后应回到未解锁',
        );
        expect(container.read(todoMilestoneCelebrationProvider), isNull);
        navigator.pop();
        await pumpAchievementTransition(tester);
        expect(dialog, findsNothing);
        final settings = await tester.runAsync(
          () => container.read(settingsServiceProvider.future),
        );
        expect(
          TodoSettings.decode(settings!.todoSettingsRaw).milestones.celebrated,
          isEmpty,
        );

        // 真正再次达成时应正常弹窗庆祝。
        await tester.runAsync(
          () => db.addTodoCheckin(TodoCheckinInput(todoId: habit, day: now)),
        );
        await pumpUntilAchievementShows(tester, dialog);
        await pumpAchievementTransition(tester);
        expect(find.text(l10n.todoMilestoneFirstGoal), findsOneWidget);
        expect(tester.takeException(), isNull);
      } finally {
        await unmountTodos(tester);
      }
    },
  );
}
