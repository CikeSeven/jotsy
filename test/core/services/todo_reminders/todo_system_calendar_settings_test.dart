import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/services/settings_service.dart';
import 'package:node_diary/core/services/todo_reminders/todo_system_calendar_settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('decodes valid settings and omits default values when encoding', () {
    expect(TodoSystemCalendarSettings.defaults.encode(), isNull);
    expect(
      TodoSystemCalendarSettings.decode(null),
      TodoSystemCalendarSettings.defaults,
    );
    expect(
      TodoSystemCalendarSettings.decode('not json'),
      TodoSystemCalendarSettings.defaults,
    );

    const custom = TodoSystemCalendarSettings(
      enabled: true,
      calendarId: 'cal-42',
      calendarName: 'Work',
      horizonDays: 14,
      includeHabits: false,
    );
    final raw = custom.encode();
    expect(raw, isNotNull);
    expect(TodoSystemCalendarSettings.decode(raw), custom);
  });

  test('falls back field-by-field on invalid values', () {
    final decoded = TodoSystemCalendarSettings.decode(
      '{"enabled":true,"calendarId":"  ","calendarName":"Ignored",'
      '"horizonDays":99,"includeHabits":"yes"}',
    );
    expect(decoded.enabled, isTrue);
    expect(decoded.calendarId, isNull);
    expect(decoded.calendarName, isNull);
    expect(decoded.horizonDays, TodoSystemCalendarSettings.defaultHorizonDays);
    expect(decoded.includeHabits, isTrue);
  });

  test(
    'device-local setting persists and is excluded from backup snapshot',
    () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final service = await SettingsService.create();
      const saved = TodoSystemCalendarSettings(
        enabled: true,
        calendarId: 'primary-1',
        calendarName: 'Personal',
        horizonDays: 3,
      );
      await service.setTodoSystemCalendarRaw(saved.encode());
      expect(
        TodoSystemCalendarSettings.decode(service.todoSystemCalendarRaw),
        saved,
      );

      // 确认重启后能读回，且不在备份快照字段中（本机专属）。
      final reloaded = await SettingsService.create();
      expect(
        TodoSystemCalendarSettings.decode(reloaded.todoSystemCalendarRaw),
        saved,
      );
      final snapshot = reloaded.captureBackupSnapshot();
      expect(snapshot.toString(), isNot(contains('primary-1')));

      await reloaded.setTodoSystemCalendarRaw(null);
      expect(reloaded.todoSystemCalendarRaw, isNull);
    },
  );
}
