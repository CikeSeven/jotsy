import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/services/day_start_settings.dart';
import 'package:node_diary/ui/settings/providers/day_start_settings_provider.dart';
import 'package:node_diary/ui/todos/controllers/todo_completion_queue.dart';
import 'package:node_diary/ui/todos/controllers/todo_completion_undo.dart';

void main() {
  testWidgets(
    'a row ticked just before the day start keeps that day after unmount',
    (WidgetTester tester) async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final id = (await tester.runAsync(() {
        return db.createTodo(
          TodoInput(
            title: '背单词',
            dueDate: DateTime(2026, 11, 2),
            repeat: TodoRepeatRule(
              frequency: TodoRepeatFrequency.daily,
              anchor: DateTime(2026, 11, 2),
            ),
          ),
        );
      }))!;
      final row = (await tester.runAsync(() => db.getTodo(id)))!;

      late BuildContext context;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            todoDayBoundaryProvider.overrideWithValue(
              const DayBoundary(startHour: 4),
            ),
          ],
          child: MaterialApp(
            home: Builder(
              builder: (BuildContext c) {
                context = c;
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );

      // 04:00 是新的一天：03:59:59 勾选的仍算 11 月 2 日。写库发生在收起
      // 动画之后或页面卸载时，那时已经过了 04:00，也要按勾选这一刻算。
      final queue = TodoCompletionQueue(
        onChanged: () {},
        undo: TodoCompletionUndo(todayOf: () => DateTime(2026, 11, 2)),
        clock: () => DateTime(2026, 11, 3, 3, 59, 59),
      );
      final series = await tester.runAsync(() async {
        queue.start(context, db, row);
        queue.dispose();
        for (var i = 0; i < 50; i++) {
          final current = (await db.getTodo(id))!;
          if (current.dueDate != '2026-11-02') return current;
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
        return db.getTodo(id);
      });
      expect(series!.dueDate, '2026-11-03');

      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
