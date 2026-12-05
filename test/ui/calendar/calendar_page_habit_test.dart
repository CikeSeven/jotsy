import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/calendar/pages/calendar_page.dart';
import 'package:node_diary/ui/calendar/widgets/calendar_day_cell.dart';
import 'package:node_diary/ui/calendar/widgets/calendar_day_empty_state.dart';
import 'package:node_diary/ui/calendar/widgets/calendar_timeline_habit.dart';

import '../../support/calendar_test_harness.dart';

/// 打卡在日历里：日期格角标与选中日时间线上“达成的一刻”。

const _featuresKey = 'app.settings.app_features';
const _optionsKey = 'app.settings.calendar_display_options';

TodoRow _habit(String title, TodoHabit habit) => TodoRow(
  id: title.hashCode,
  todoId: 'habit-$title',
  title: title,
  note: '',
  priority: 0,
  reminders: '[]',
  steps: '[]',
  sortOrder: 0,
  metadata: '{}',
  habit: habit.encode(),
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

var _seq = 0;

TodoCheckinRow _log(String title, DateTime day, double value, DateTime at) =>
    TodoCheckinRow(
      id: _seq,
      checkinId: 'c${_seq++}',
      todoId: 'habit-$title',
      day: formatAnniversaryDate(day),
      value: value,
      kind: 'log',
      metadata: '{}',
      createdAt: at,
    );

void main() {
  DateTime currentToday() => DateUtils.dateOnly(DateTime.now());

  Finder cellOn(DateTime day) => find.byWidgetPredicate(
    (Widget widget) =>
        widget is CalendarDayCell &&
        widget.day.month == day.month &&
        widget.day.day == day.day,
  );

  final water = TodoHabit(kind: TodoHabitKind.amount, goal: 1000, unit: 'ml');

  testWidgets('a reached habit marks the day and sits on the timeline', (
    tester,
  ) async {
    final today = currentToday();
    await pumpCalendarPage(
      tester,
      prefs: const <String, Object>{_featuresKey: '{"todos":true}'},
      habits: <TodoRow>[_habit('喝水', water)],
      habitCheckins: <TodoCheckinRow>[
        _log('喝水', today, 600, today.add(const Duration(hours: 9))),
        _log('喝水', today, 500, today.add(const Duration(hours: 15))),
      ],
    );
    final l10n = tester.element(find.byType(CalendarPage)).l10n;
    expect(
      tester.widget<CalendarDayCell>(cellOn(today).first).habitReached,
      isTrue,
    );
    // 只有打卡达成的一天也排时间线，不是整块空状态。
    expect(find.byType(CalendarDayEmptyState), findsNothing);
    final tile = find.byType(CalendarTimelineHabitTile);
    expect(tile, findsOneWidget);
    for (final text in <String>[
      '喝水',
      '${l10n.todoHabitReached} · 1100 ml',
      '15:00',
    ]) {
      expect(
        find.descendant(of: tile, matching: find.text(text)),
        findsOneWidget,
      );
    }
  });

  testWidgets('a habit short of its goal leaves the day unmarked', (
    tester,
  ) async {
    final today = currentToday();
    await pumpCalendarPage(
      tester,
      prefs: const <String, Object>{_featuresKey: '{"todos":true}'},
      habits: <TodoRow>[_habit('喝水', water)],
      habitCheckins: <TodoCheckinRow>[
        _log('喝水', today, 600, today.add(const Duration(hours: 9))),
      ],
    );
    expect(
      tester.widget<CalendarDayCell>(cellOn(today).first).habitReached,
      isFalse,
    );
    expect(find.byType(CalendarTimelineHabitTile), findsNothing);
    expect(find.byType(CalendarDayEmptyState), findsOneWidget);
  });

  testWidgets('hiding to-dos hides habits too', (tester) async {
    final today = currentToday();
    await pumpCalendarPage(
      tester,
      prefs: const <String, Object>{
        _featuresKey: '{"todos":true}',
        _optionsKey: '{"showTodos":false}',
      },
      habits: <TodoRow>[_habit('喝水', water)],
      habitCheckins: <TodoCheckinRow>[
        _log('喝水', today, 1000, today.add(const Duration(hours: 9))),
      ],
    );
    expect(
      tester.widget<CalendarDayCell>(cellOn(today).first).habitReached,
      isFalse,
    );
    expect(find.byType(CalendarTimelineHabitTile), findsNothing);
  });
}
