import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/services/todo_reminders/todo_calendar_ics_exporter.dart';
import 'package:node_diary/core/services/todo_reminders/todo_system_calendar_gateway.dart';

void main() {
  test('generates valid RFC 5545 VCALENDAR with VEVENT and VALARM entries', () {
    final event = PlannedCalendarEvent(
      syncKey: 'todo:abc:2026-12-10:due',
      todoId: 'abc',
      occurrence: '2026-12-10',
      title: 'Review Q4; budget, plan',
      notes: 'Line 1\\path\nLine 2',
      startAt: DateTime.utc(2026, 12, 10, 7, 0),
      endAt: DateTime.utc(2026, 12, 10, 7, 30),
      alarmOffsetsMinutes: const <int>[0, 15],
    );

    final ics = buildTodoCalendarIcs(
      <PlannedCalendarEvent>[event],
      generatedAt: DateTime.utc(2026, 12, 10, 1, 0),
      calendarName: 'Jotsy To-dos',
    );

    expect(ics, startsWith('BEGIN:VCALENDAR\r\n'));
    expect(ics, endsWith('END:VCALENDAR\r\n'));
    expect(ics, contains('VERSION:2.0\r\n'));
    expect(ics, contains('X-WR-CALNAME:Jotsy To-dos\r\n'));
    expect(ics, contains('SUMMARY:Review Q4\\; budget\\, plan\r\n'));
    expect(ics, contains(r'DESCRIPTION:Line 1\\path\nLine 2'));
    expect(ics, contains('DTSTART:20261210T070000Z\r\n'));
    expect(ics, contains('DTEND:20261210T073000Z\r\n'));
    expect(ics, contains('TRANSP:TRANSPARENT\r\n'));
    expect(ics, contains('TRIGGER:PT0S\r\n'));
    expect(ics, contains('TRIGGER:-PT15M\r\n'));
  });

  test(
    'folds long UTF-8 lines at <= 75 octets without splitting multibyte runes',
    () {
      final longTitle = '这是一段很长的中文待办标题用于测试折行逻辑🎯' * 4;
      final event = PlannedCalendarEvent(
        syncKey: 'todo:fold:2026-12-10:due',
        todoId: 'fold',
        occurrence: '2026-12-10',
        title: longTitle,
        notes: '',
        startAt: DateTime.utc(2026, 12, 10, 9, 0),
        endAt: DateTime.utc(2026, 12, 10, 9, 30),
        alarmOffsetsMinutes: const <int>[0],
      );

      final ics = buildTodoCalendarIcs(
        <PlannedCalendarEvent>[event],
        generatedAt: DateTime.utc(2026, 12, 10, 1, 0),
        calendarName: 'Jotsy',
      );
      final lines = ics.split('\r\n');
      for (final line in lines) {
        expect(utf8.encode(line).length, lessThanOrEqualTo(75));
        // 验证 UTF-8 往返解码无损坏字符。
        expect(utf8.decode(utf8.encode(line)), line);
      }
      // 展开折行后应还原完整原标题。
      final unfolded = ics.replaceAll('\r\n ', '');
      expect(unfolded, contains('SUMMARY:$longTitle\r\n'));
    },
  );
}
