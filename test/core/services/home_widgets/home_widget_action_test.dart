import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/services/day_start_settings.dart';
import 'package:node_diary/core/services/home_widgets/home_widget_action.dart';
import 'package:node_diary/ui/home_widgets/controllers/home_widget_actions.dart';

void main() {
  group('HomeWidgetAction.parse', () {
    test('reads a mood for a day', () {
      final action =
          HomeWidgetAction.parse(
                Uri.parse(
                  'jotsy://widget-action/mood?day=2026-11-15&mood=good',
                ),
              )!
              as HomeWidgetSetMoodAction;
      expect(action.day, DateTime(2026, 11, 15));
      expect(action.mood, DayMood.good);
    });

    test('an empty mood clears the day', () {
      final action =
          HomeWidgetAction.parse(
                Uri.parse('jotsy://widget-action/mood?day=2026-11-15&mood='),
              )!
              as HomeWidgetSetMoodAction;
      expect(action.mood, isNull);
    });

    test('rejects broken or foreign links', () {
      for (final raw in <String>[
        'jotsy://widget-action/mood?day=2026-13-40&mood=good',
        'jotsy://widget-action/mood?day=2026-11-15&mood=ecstatic',
        'jotsy://widget-action/mood?mood=good',
        'jotsy://widget/mood?day=2026-11-15&mood=good',
        'https://widget-action/mood?day=2026-11-15&mood=good',
        'jotsy://widget-action/teleport',
      ]) {
        expect(HomeWidgetAction.parse(Uri.parse(raw)), isNull, reason: raw);
      }
      expect(HomeWidgetAction.parse(null), isNull);
    });
  });

  group('applyHomeWidgetAction', () {
    late AppDatabase database;

    setUp(() => database = AppDatabase.forTesting(NativeDatabase.memory()));
    tearDown(() => database.close());

    Future<Map<String, String>> moods() async => <String, String>{
      for (final row in await database.watchDayMoods().first) row.day: row.mood,
    };

    test('sets and then clears the mood of a day', () async {
      final day = DateTime(2026, 11, 15);
      expect(
        await applyHomeWidgetAction(
          database,
          HomeWidgetSetMoodAction(day: day, mood: DayMood.great),
        ),
        isTrue,
      );
      expect(await moods(), <String, String>{'2026-11-15': 'great'});
      expect(
        await applyHomeWidgetAction(
          database,
          HomeWidgetSetMoodAction(day: day, mood: null),
        ),
        isTrue,
      );
      expect(await moods(), isEmpty);
    });

    Future<String> addTodo({String? due}) => database.createTodo(
      TodoInput(
        title: '交房租',
        dueDate: due == null ? null : parseAnniversaryDate(due),
      ),
    );

    test(
      'completes the occurrence the widget showed, then reopens it',
      () async {
        final id = await addTodo(due: '2026-11-15');
        expect(
          await applyHomeWidgetAction(
            database,
            HomeWidgetCompleteTodoAction(todoId: id, occurrence: '2026-11-15'),
          ),
          isTrue,
        );
        expect((await database.getTodo(id))!.completedAt, isNotNull);
        expect(
          await applyHomeWidgetAction(
            database,
            HomeWidgetReopenTodoAction(todoId: id),
          ),
          isTrue,
        );
        expect((await database.getTodo(id))!.completedAt, isNull);
      },
    );

    test('a stale occurrence is not completed again', () async {
      final id = await addTodo(due: '2026-11-16');
      expect(
        await applyHomeWidgetAction(
          database,
          HomeWidgetCompleteTodoAction(todoId: id, occurrence: '2026-11-15'),
        ),
        isFalse,
      );
      expect((await database.getTodo(id))!.completedAt, isNull);
    });

    test('parses the to-do links', () {
      final complete =
          HomeWidgetAction.parse(
                Uri.parse('jotsy://widget-action/todo-complete?id=t1&due='),
              )!
              as HomeWidgetCompleteTodoAction;
      expect(complete.todoId, 't1');
      expect(complete.occurrence, isNull);
      expect(
        HomeWidgetAction.parse(Uri.parse('jotsy://widget-action/todo-reopen')),
        isNull,
      );
    });

    test('clearing a day without a mood writes nothing', () async {
      expect(
        await applyHomeWidgetAction(
          database,
          HomeWidgetSetMoodAction(day: DateTime(2026, 11, 15), mood: null),
        ),
        isFalse,
      );
    });

    test('parses habit-log links and rejects invalid values', () {
      final parsed =
          HomeWidgetAction.parse(
                Uri.parse(
                  'jotsy://widget-action/habit-log?id=h1&value=250&day=2026-11-15',
                ),
              )!
              as HomeWidgetLogHabitAction;
      expect(parsed.todoId, 'h1');
      expect(parsed.value, 250);
      expect(parsed.day, DateTime(2026, 11, 15));

      for (final bad in <String>[
        'jotsy://widget-action/habit-log?id=h1&value=0&day=2026-11-15',
        'jotsy://widget-action/habit-log?id=h1&value=-5&day=2026-11-15',
        'jotsy://widget-action/habit-log?id=h1&value=NaN&day=2026-11-15',
        'jotsy://widget-action/habit-log?id=h1&value=1&day=2026-02-31',
        'jotsy://widget-action/habit-log?value=1&day=2026-11-15',
      ]) {
        expect(HomeWidgetAction.parse(Uri.parse(bad)), isNull, reason: bad);
      }
    });

    test('logs a checkin for an active habit and skips non-habits', () async {
      final habitId = await database.createTodoHabit(
        TodoHabitInput(
          title: '喝水',
          habit: TodoHabit(
            kind: TodoHabitKind.amount,
            goal: 2000,
            unit: 'ml',
            presets: const <double>[250],
          ),
        ),
      );
      final plainTodoId = await addTodo(due: '2026-11-15');
      expect(
        await applyHomeWidgetAction(
          database,
          HomeWidgetLogHabitAction(
            todoId: habitId,
            value: 250,
            day: DateTime(2026, 11, 15),
          ),
          now: DateTime(2026, 11, 15, 10),
        ),
        isTrue,
      );
      final checkins = await database.watchAllTodoCheckins().first;
      expect(checkins, hasLength(1));
      expect(checkins.single.todoId, habitId);
      expect(checkins.single.value, 250);
      expect(checkins.single.day, '2026-11-15');

      // 普通待办与不存在的 id 不写入打卡记录。
      expect(
        await applyHomeWidgetAction(
          database,
          HomeWidgetLogHabitAction(
            todoId: plainTodoId,
            value: 1,
            day: DateTime(2026, 11, 15),
          ),
        ),
        isFalse,
      );
      expect(
        await applyHomeWidgetAction(
          database,
          HomeWidgetLogHabitAction(
            todoId: 'missing',
            value: 1,
            day: DateTime(2026, 11, 15),
          ),
        ),
        isFalse,
      );
    });

    test(
      'habit log deduplicates identical opId and checks weekday schedule',
      () async {
        // 2026-11-13 为周五，2026-11-14 为周六。
        final fridayHabitId = await database.createTodoHabit(
          TodoHabitInput(
            title: '周五复盘',
            habit: TodoHabit(
              kind: TodoHabitKind.check,
              goal: 1,
              schedule: TodoHabitSchedule.weekdays(const <int>[
                DateTime.friday,
              ]),
            ),
          ),
        );
        final parsed =
            HomeWidgetAction.parse(
                  Uri.parse(
                    'jotsy://widget-action/habit-log?id=$fridayHabitId&value=1&day=2026-11-13&op=op-unique-1',
                  ),
                )!
                as HomeWidgetLogHabitAction;
        expect(parsed.opId, 'op-unique-1');

        // 周六（非打卡日）拒绝写入。
        expect(
          await applyHomeWidgetAction(
            database,
            HomeWidgetLogHabitAction(
              todoId: fridayHabitId,
              value: 1,
              day: DateTime(2026, 11, 14),
              opId: 'op-sat',
            ),
            now: DateTime(2026, 11, 14, 10),
          ),
          isFalse,
        );
        expect(await database.watchAllTodoCheckins().first, isEmpty);

        // 跨日作息（04:00）下，周六凌晨 02:30 仍属周五，允许写入；同 opId 重放不重复写入。
        const boundary = DayBoundary(startHour: 4);
        expect(
          await applyHomeWidgetAction(
            database,
            parsed,
            now: DateTime(2026, 11, 14, 2, 30),
            todoBoundary: boundary,
          ),
          isTrue,
        );
        expect(
          await applyHomeWidgetAction(
            database,
            parsed,
            now: DateTime(2026, 11, 14, 2, 31),
            todoBoundary: boundary,
          ),
          isFalse,
        );
        final rows = await database.watchAllTodoCheckins().first;
        expect(rows, hasLength(1));
        expect(rows.single.checkinId, 'op-unique-1');
      },
    );

    test(
      'HomeWidgetActionPort acknowledges immediately before slow DB write',
      () async {
        final gate = Completer<void>();
        var calls = 0;
        final port = HomeWidgetActionPort((HomeWidgetAction action) async {
          calls++;
          await gate.future;
        })..open();
        addTearDown(() {
          if (!gate.isCompleted) gate.complete();
          port.close();
        });

        final handedOff = await forwardHomeWidgetActionForTest(
          Uri.parse(
            'jotsy://widget-action/habit-log?id=h1&value=1&day=2026-11-15&op=op-1',
          ),
          habit: true,
          timeout: const Duration(milliseconds: 200),
        );
        expect(handedOff, isTrue);
        gate.complete();
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(calls, 1);
      },
    );
  });
}
