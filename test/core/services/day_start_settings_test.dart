import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/services/backup_settings.dart';
import 'package:node_diary/core/services/day_start_settings.dart';
import 'package:node_diary/core/services/settings_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('DayStartSettings codec and scope', () {
    test('defaults encode to null and leave both boundaries at midnight', () {
      expect(DayStartSettings.defaults.hour, 0);
      expect(DayStartSettings.defaults.isCustom, isFalse);
      expect(DayStartSettings.defaults.hasAnyActive, isFalse);
      expect(DayStartSettings.defaults.diaryBoundary, DayBoundary.midnight);
      expect(DayStartSettings.defaults.todoBoundary, DayBoundary.midnight);
      expect(DayStartSettings.defaults.encode(), isNull);
    });

    test('round-trips non-default values and clamps hour on copyWith', () {
      const custom = DayStartSettings(
        hour: 4,
        applyToDiaries: true,
        applyToTodos: false,
        timeDisplay: DayStartTimeDisplay.nextDay,
      );
      final raw = custom.encode();
      expect(raw, isNotNull);

      final decoded = DayStartSettings.decode(raw);
      expect(decoded, custom);
      expect(decoded.diaryHour, 4);
      expect(decoded.todoHour, 0);
      expect(decoded.hasAnyActive, isTrue);
      expect(decoded.diaryBoundary.startHour, 4);
      expect(decoded.diaryBoundary.timeDisplay, DayStartTimeDisplay.nextDay);
      expect(decoded.todoBoundary.isDefault, isTrue);

      expect(custom.copyWith(hour: -3).hour, 0);
      expect(custom.copyWith(hour: 12).hour, 6);
    });

    test('tolerates null, empty, malformed json and invalid field values', () {
      expect(DayStartSettings.decode(null), DayStartSettings.defaults);
      expect(DayStartSettings.decode('   '), DayStartSettings.defaults);
      expect(DayStartSettings.decode('{bad json'), DayStartSettings.defaults);
      expect(DayStartSettings.decode('[1,2,3]'), DayStartSettings.defaults);

      final outOfRange = DayStartSettings.decode(
        '{"hour":7,"diaries":"yes","todos":123,"time_display":"unknown"}',
      );
      expect(outOfRange, DayStartSettings.defaults);

      final negative = DayStartSettings.decode('{"hour":-1,"diaries":false}');
      expect(negative.hour, 0);
      expect(negative.applyToDiaries, isFalse);
      expect(negative.applyToTodos, isTrue);
      expect(negative.timeDisplay, DayStartTimeDisplay.extended24);
    });
  });

  group('DayBoundary date and range calculations', () {
    const midnight = DayBoundary.midnight;
    const cutoff4 = DayBoundary(
      startHour: 4,
      timeDisplay: DayStartTimeDisplay.extended24,
    );
    const cutoff4NextDay = DayBoundary(
      startHour: 4,
      timeDisplay: DayStartTimeDisplay.nextDay,
    );

    test(
      'midnight boundary preserves calendar dates and never flags overnight',
      () {
        final t = DateTime(2026, 12, 9, 0, 30);
        expect(midnight.isShifted, isFalse);
        expect(midnight.isDefault, isTrue);
        expect(midnight.offsetSeconds, 0);
        expect(midnight.dayOf(t), DateTime(2026, 12, 9));
        expect(midnight.dayKeyOf(t), 20261209);
        expect(midnight.isOvernight(t), isFalse);
        expect(midnight.extendedHourOf(t), 0);
        expect(midnight.minuteOfDay(t), 30);
        expect(
          midnight.nextRolloverAfter(DateTime(2026, 12, 9, 0, 0)),
          DateTime(2026, 12, 10, 0, 0),
        );
      },
    );

    test(
      'shifted boundary attributes pre-cutoff hours to previous logical day',
      () {
        final lateNight = DateTime(2026, 12, 8, 23, 45);
        final afterMidnight = DateTime(2026, 12, 9, 1, 30);
        final justBeforeCutoff = DateTime(2026, 12, 9, 3, 59, 59);
        final exactCutoff = DateTime(2026, 12, 9, 4, 0, 0);

        expect(cutoff4.isShifted, isTrue);
        expect(cutoff4.offsetSeconds, 4 * 3600);

        expect(cutoff4.dayOf(lateNight), DateTime(2026, 12, 8));
        expect(cutoff4.dayOf(afterMidnight), DateTime(2026, 12, 8));
        expect(cutoff4.dayOf(justBeforeCutoff), DateTime(2026, 12, 8));
        expect(cutoff4.dayOf(exactCutoff), DateTime(2026, 12, 9));

        expect(cutoff4.isSameDay(lateNight, afterMidnight), isTrue);
        expect(cutoff4.isSameDay(afterMidnight, exactCutoff), isFalse);

        expect(cutoff4.isOvernight(lateNight), isFalse);
        expect(cutoff4.isOvernight(afterMidnight), isTrue);
        expect(cutoff4.isOvernight(exactCutoff), isFalse);

        expect(cutoff4.extendedHourOf(afterMidnight), 25);
        expect(cutoff4.minuteOfDay(afterMidnight), 25 * 60 + 30);
        expect(cutoff4.minuteOfDay(lateNight), 23 * 60 + 45);
        expect(
          cutoff4.minuteOfDay(afterMidnight),
          greaterThan(cutoff4.minuteOfDay(lateNight)),
        );
      },
    );

    test('computes shifted day, month, year, span and month/year rollover', () {
      final newYearsOvernight = DateTime(2026, 1, 1, 2, 15);
      expect(cutoff4.dayOf(newYearsOvernight), DateTime(2025, 12, 31));
      expect(cutoff4.dayKeyOf(newYearsOvernight), 20251231);

      expect(cutoff4.dayRange(DateTime(2026, 12, 8)), (
        DateTime(2026, 12, 8, 4),
        DateTime(2026, 12, 9, 4),
      ));
      expect(cutoff4.monthRange(2026, 12), (
        DateTime(2026, 12, 1, 4),
        DateTime(2027, 1, 1, 4),
      ));
      expect(cutoff4.yearRange(2026), (
        DateTime(2026, 1, 1, 4),
        DateTime(2027, 1, 1, 4),
      ));
      expect(
        cutoff4.dateSpanRange(DateTime(2026, 3, 10), DateTime(2026, 3, 12)),
        (DateTime(2026, 3, 10, 4), DateTime(2026, 3, 13, 4)),
      );
    });

    test('nextRolloverAfter handles before, exact, and after cutoff', () {
      expect(
        cutoff4.nextRolloverAfter(DateTime(2026, 12, 9, 1, 30)),
        DateTime(2026, 12, 9, 4, 0),
      );
      expect(
        cutoff4.nextRolloverAfter(DateTime(2026, 12, 9, 4, 0)),
        DateTime(2026, 12, 10, 4, 0),
      );
      expect(
        cutoff4.nextRolloverAfter(DateTime(2026, 12, 9, 22, 0)),
        DateTime(2026, 12, 10, 4, 0),
      );
    });

    test(
      'formatClock and formatMinuteOfDay honor extended24, nextDay and compact',
      () {
        String nextDayFmt(String hhmm) => '次日 $hhmm';
        final overnight = DateTime(2026, 12, 9, 1, 5);
        final daytime = DateTime(2026, 12, 9, 9, 5);

        expect(
          cutoff4.formatClock(daytime, formatNextDay: nextDayFmt),
          '09:05',
        );
        expect(
          cutoff4.formatClock(overnight, formatNextDay: nextDayFmt),
          '25:05',
        );
        expect(
          cutoff4.formatClock(
            overnight,
            formatNextDay: nextDayFmt,
            compact: true,
          ),
          '25:05',
        );
        expect(
          cutoff4NextDay.formatClock(overnight, formatNextDay: nextDayFmt),
          '次日 01:05',
        );
        expect(
          cutoff4NextDay.formatClock(
            overnight,
            formatNextDay: nextDayFmt,
            compact: true,
          ),
          '01:05',
        );

        expect(
          cutoff4.formatMinuteOfDay(25 * 60 + 5, formatNextDay: nextDayFmt),
          '25:05',
        );
        expect(
          cutoff4NextDay.formatMinuteOfDay(
            25 * 60 + 5,
            formatNextDay: nextDayFmt,
          ),
          '次日 01:05',
        );
        expect(
          cutoff4NextDay.formatMinuteOfDay(
            25 * 60 + 5,
            formatNextDay: nextDayFmt,
            compact: true,
          ),
          '01:05',
        );
        expect(
          cutoff4NextDay.formatMinuteOfDay(
            9 * 60 + 5,
            formatNextDay: nextDayFmt,
          ),
          '09:05',
        );
      },
    );
  });

  group('SettingsService and BackupSettings day start persistence', () {
    const key = 'app.settings.day_start';

    setUp(() {
      SharedPreferences.setMockInitialValues(<String, Object>{});
    });

    test(
      'persists, notifies, clears on default and ignores wrong types',
      () async {
        final settings = await SettingsService.create();
        expect(settings.dayStartSettingsRaw, isNull);

        final notifications = <String?>[];
        settings.dayStartSettingsRawNotifier.addListener(() {
          notifications.add(settings.dayStartSettingsRawNotifier.value);
        });

        final encoded = const DayStartSettings(
          hour: 4,
          applyToTodos: false,
        ).encode();
        await settings.setDayStartSettingsRaw(encoded);
        expect(notifications, <String?>[encoded]);

        final reloaded = await SettingsService.create();
        expect(reloaded.dayStartSettingsRaw, encoded);
        expect(
          DayStartSettings.decode(reloaded.dayStartSettingsRaw),
          const DayStartSettings(hour: 4, applyToTodos: false),
        );

        await settings.setDayStartSettingsRaw(null);
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.containsKey(key), isFalse);

        SharedPreferences.setMockInitialValues(<String, Object>{key: 42});
        expect((await SettingsService.create()).dayStartSettingsRaw, isNull);
      },
    );

    test(
      'backups export, restore, preserve on old backups and reset on null',
      () async {
        final source = await SettingsService.create();
        final encoded = const DayStartSettings(
          hour: 5,
          timeDisplay: DayStartTimeDisplay.nextDay,
        ).encode()!;
        await source.setDayStartSettingsRaw(encoded);

        final exported = BackupSettings.capture(source);
        expect(exported['dayStartSettingsRaw'], encoded);

        SharedPreferences.setMockInitialValues(<String, Object>{});
        final target = await SettingsService.create();
        await BackupSettings.restore(target, exported);
        expect(target.dayStartSettingsRaw, encoded);

        // Older backup without key keeps local value.
        await BackupSettings.restore(target, <String, dynamic>{
          'themeMode': 'dark',
        });
        expect(target.dayStartSettingsRaw, encoded);

        // Map value in hand-edited backup is accepted.
        await BackupSettings.restore(target, <String, dynamic>{
          'dayStartSettingsRaw': <String, dynamic>{'hour': 3},
        });
        expect(
          DayStartSettings.decode(target.dayStartSettingsRaw),
          const DayStartSettings(hour: 3),
        );

        // Explicit null resets to default.
        await BackupSettings.restore(target, <String, dynamic>{
          'dayStartSettingsRaw': null,
        });
        expect(target.dayStartSettingsRaw, isNull);
      },
    );
  });
}
