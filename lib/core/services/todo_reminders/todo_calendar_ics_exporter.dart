import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'todo_system_calendar_gateway.dart';

/// 标准 RFC 5545 iCalendar (`.ics`) 导出器（纯 Dart，无 IO）。
///
/// 用于 Windows / Linux 等没有统一系统日历写入接口的桌面平台：将有提醒的待办
/// 导出为含标准 `VEVENT` 与 `VALARM` 的 `.ics` 文件，可直接导入 Outlook、
/// Thunderbird、GNOME Calendar、KOrganizer 或 Apple Calendar，且通过稳定
/// `UID` 支持重复导入自动覆盖更新而不产生重复日程。
String buildTodoCalendarIcs(
  List<PlannedCalendarEvent> events, {
  required DateTime generatedAt,
  required String calendarName,
}) {
  final buffer = StringBuffer();
  void writeLine(String line) {
    buffer.write(_foldIcsLine(line));
    buffer.write('\r\n');
  }

  writeLine('BEGIN:VCALENDAR');
  writeLine('VERSION:2.0');
  writeLine('PRODID:-//Jotsy//Todo Calendar//EN');
  writeLine('CALSCALE:GREGORIAN');
  writeLine('METHOD:PUBLISH');
  if (calendarName.trim().isNotEmpty) {
    writeLine('X-WR-CALNAME:${_escapeIcsText(calendarName.trim())}');
  }

  final dtStamp = _formatUtcTimestamp(generatedAt);
  for (final event in events) {
    final uidHash = sha256
        .convert(utf8.encode(event.syncKey))
        .toString()
        .substring(0, 32);
    writeLine('BEGIN:VEVENT');
    writeLine('UID:jotsy-$uidHash@jotsy.app');
    writeLine('DTSTAMP:$dtStamp');
    writeLine('DTSTART:${_formatUtcTimestamp(event.startAt)}');
    writeLine('DTEND:${_formatUtcTimestamp(event.endAt)}');
    writeLine('SUMMARY:${_escapeIcsText(event.title)}');
    if (event.notes.isNotEmpty) {
      writeLine('DESCRIPTION:${_escapeIcsText(event.notes)}');
    }
    writeLine('TRANSP:TRANSPARENT');
    writeLine('STATUS:CONFIRMED');
    for (final offsetMinutes in event.alarmOffsetsMinutes) {
      writeLine('BEGIN:VALARM');
      writeLine('ACTION:DISPLAY');
      writeLine(
        offsetMinutes <= 0 ? 'TRIGGER:PT0S' : 'TRIGGER:-PT${offsetMinutes}M',
      );
      writeLine('DESCRIPTION:${_escapeIcsText(event.title)}');
      writeLine('END:VALARM');
    }
    writeLine('END:VEVENT');
  }

  writeLine('END:VCALENDAR');
  return buffer.toString();
}

String _formatUtcTimestamp(DateTime value) {
  final utc = value.toUtc();
  final y = utc.year.toString().padLeft(4, '0');
  final m = utc.month.toString().padLeft(2, '0');
  final d = utc.day.toString().padLeft(2, '0');
  final h = utc.hour.toString().padLeft(2, '0');
  final min = utc.minute.toString().padLeft(2, '0');
  final s = utc.second.toString().padLeft(2, '0');
  return '$y$m${d}T$h$min${s}Z';
}

/// 按 RFC 5545 §3.3.11 转义反斜杠、分号、逗号与换行。
String _escapeIcsText(String value) {
  return value
      .replaceAll('\\', '\\\\')
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n')
      .replaceAll('\n', r'\n')
      .replaceAll(';', r'\;')
      .replaceAll(',', r'\,');
}

/// 按 RFC 5545 §3.1 将超过 75 UTF-8 字节的行按完整 Unicode 码点安全折行。
String _foldIcsLine(String line) {
  if (utf8.encode(line).length <= 75) return line;
  final out = StringBuffer();
  var bytesInLine = 0;
  var firstLine = true;
  for (final rune in line.runes) {
    final piece = String.fromCharCode(rune);
    final pieceBytes = utf8.encode(piece).length;
    final limit = firstLine ? 75 : 74; // 续行前面带 1 字节空格
    if (bytesInLine > 0 && bytesInLine + pieceBytes > limit) {
      out.write('\r\n ');
      bytesInLine = 0;
      firstLine = false;
    }
    out.write(piece);
    bytesInLine += pieceBytes;
  }
  return out.toString();
}
