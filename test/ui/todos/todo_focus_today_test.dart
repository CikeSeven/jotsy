import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/ui/todos/viewmodels/todo_focus_today.dart';

/// 专注卡上的数字：今天的时长与段数按开始时刻归日；连续天数今天还没专注时
/// 从昨天数起，断一天就停。
void main() {
  final today = DateTime(2026, 11, 28);
  var seq = 0;

  TodoFocusRow session(DateTime startedAt, {int seconds = 1500}) {
    seq++;
    return TodoFocusRow(
      id: seq,
      sessionId: 's$seq',
      todoId: null,
      startedAt: startedAt,
      endedAt: startedAt.add(Duration(seconds: seconds)),
      plannedSeconds: seconds,
      focusedSeconds: seconds,
      outcome: TodoFocusOutcome.completed.name,
      metadata: '{}',
    );
  }

  test('counts today and the run of days ending today', () {
    final summary = TodoFocusToday.build(<TodoFocusRow>[
      session(DateTime(2026, 11, 28, 9)),
      session(DateTime(2026, 11, 28, 14), seconds: 600),
      session(DateTime(2026, 11, 27, 23, 50)),
      session(DateTime(2026, 11, 26, 8)),
      session(DateTime(2026, 11, 24, 8)),
    ], today);
    expect(summary.seconds, 2100);
    expect(summary.sessions, 2);
    expect(summary.streakDays, 3, reason: '25 日断了，只数到 26 日');
  });

  test('without a session today the run still counts up to yesterday', () {
    final summary = TodoFocusToday.build(<TodoFocusRow>[
      session(DateTime(2026, 11, 27, 9)),
      session(DateTime(2026, 11, 26, 9)),
    ], today);
    expect(summary.seconds, 0);
    expect(summary.sessions, 0);
    expect(summary.streakDays, 2);
  });

  test('nothing yesterday or today means no run', () {
    expect(
      TodoFocusToday.build(<TodoFocusRow>[
        session(DateTime(2026, 11, 25, 9)),
      ], today),
      TodoFocusToday.empty,
    );
    expect(TodoFocusToday.build(const <TodoFocusRow>[], today).streakDays, 0);
    expect(TodoFocusToday.since(today), DateTime(2025, 10, 24));
  });

  test('hitLookback detects streaks that reach the lookback boundary', () {
    expect(
      const TodoFocusToday(
        seconds: 1500,
        sessions: 1,
        streakDays: TodoFocusToday.lookbackDays,
      ).hitLookback,
      isFalse,
    );
    expect(
      const TodoFocusToday(
        seconds: 1500,
        sessions: 1,
        streakDays: TodoFocusToday.lookbackDays + 1,
      ).hitLookback,
      isTrue,
    );
    expect(
      const TodoFocusToday(
        seconds: 0,
        sessions: 0,
        streakDays: TodoFocusToday.lookbackDays - 1,
      ).hitLookback,
      isFalse,
    );
    expect(
      const TodoFocusToday(
        seconds: 0,
        sessions: 0,
        streakDays: TodoFocusToday.lookbackDays,
      ).hitLookback,
      isTrue,
    );
  });
}
