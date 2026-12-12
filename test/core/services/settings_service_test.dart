import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/services/backup_settings.dart';
import 'package:node_diary/core/services/feature_tips.dart';
import 'package:node_diary/core/services/settings_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  group('SettingsService mood options codec', () {
    test('batch score maps preserve normalized and legacy symbol scores', () {
      for (final options in <List<String>>[
        SettingsService.defaultMoodOptions,
        [],
        [' custom ', '', 'custom', '😊'],
      ]) {
        final scores = SettingsService.buildMoodScoreMap(options);
        for (final entry in scores.entries) {
          expect(entry.value, SettingsService.moodScore(entry.key, options));
        }
        expect(scores['unknown'], isNull);
      }
    });
    test('normalizes to exactly ten mood slots', () {
      final options = SettingsService.normalizeMoodOptions(<String>[
        ' 😡 ',
        '',
        '😶',
      ]);

      expect(options.length, SettingsService.moodOptionCount);
      expect(options[0], '😡');
      expect(options[1], SettingsService.defaultMoodOptions[1]);
      expect(options[2], '😶');
      expect(options.last, SettingsService.defaultMoodOptions.last);
    });

    test('round-trips custom mood options and falls back on invalid json', () {
      final custom = <String>[
        '😡',
        '😣',
        '🙁',
        '😕',
        '😐',
        '🙂',
        '😌',
        '😁',
        '🥳',
        '✨',
      ];
      final encoded = SettingsService.encodeMoodOptions(custom);

      expect(SettingsService.decodeMoodOptions(encoded), custom);
      expect(
        SettingsService.decodeMoodOptions('not json'),
        SettingsService.defaultMoodOptions,
      );
    });

    test('maps both default and custom mood emojis to weights', () {
      final custom = <String>[
        '😡',
        '😣',
        '🙁',
        '😕',
        '😐',
        '🙂',
        '😌',
        '😁',
        '🥳',
        '✨',
      ];

      expect(SettingsService.moodWeight('😡', custom), 1);
      expect(SettingsService.moodWeight('✨', custom), 10);
      expect(SettingsService.moodWeight('😭', custom), 1);
      expect(SettingsService.moodForWeight(10, custom), '✨');
      expect(SettingsService.moodScore('✨', custom), 5);
    });
  });

  group('SettingsService tag filter memory', () {
    setUp(() {
      SharedPreferences.setMockInitialValues(<String, Object>{});
    });

    test('create leaves tag filter memory disabled', () async {
      final settings = await SettingsService.create();

      expect(settings.isTagFilterMemoryEnabled, isFalse);
    });

    test('persists remembered tag ids after memory is enabled', () async {
      final settings = await SettingsService.create();

      await settings.setTagFilterMemoryEnabled(true);
      await settings.setRememberedTagFilterIdsRaw(' 3,1,2 ');

      expect(settings.isTagFilterMemoryEnabled, isTrue);
      expect(settings.rememberedTagFilterIdsRaw, '3,1,2');

      final restored = await SettingsService.create();
      expect(restored.isTagFilterMemoryEnabled, isTrue);
      expect(restored.rememberedTagFilterIdsRaw, '3,1,2');
    });

    test('disabling tag filter memory clears remembered tag ids', () async {
      final settings = await SettingsService.create();

      await settings.setTagFilterMemoryEnabled(true);
      await settings.setRememberedTagFilterIdsRaw('4,8');
      await settings.setTagFilterMemoryEnabled(false);

      expect(settings.isTagFilterMemoryEnabled, isFalse);
      expect(settings.rememberedTagFilterIdsRaw, isNull);

      final restored = await SettingsService.create();
      expect(restored.isTagFilterMemoryEnabled, isFalse);
      expect(restored.rememberedTagFilterIdsRaw, isNull);
    });
  });

  group('SettingsService diary card tag limit', () {
    const key = 'app.settings.diary_card_tag_limit';

    setUp(() {
      SharedPreferences.setMockInitialValues(<String, Object>{});
    });

    test('defaults a missing diary card tag limit to two', () async {
      final settings = await SettingsService.create();
      final prefs = await SharedPreferences.getInstance();

      expect(settings.diaryCardTagLimit, 2);
      expect(prefs.get(key), 2);
    });

    test('restores a valid stored diary card tag limit unchanged', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{key: 7});

      final settings = await SettingsService.create();
      final prefs = await SharedPreferences.getInstance();

      expect(settings.diaryCardTagLimit, 7);
      expect(prefs.get(key), 7);
    });

    test(
      'setting zero notifies and persists the diary card tag limit',
      () async {
        final settings = await SettingsService.create();
        final notifiedValues = <int>[];
        settings.diaryCardTagLimitNotifier.addListener(() {
          notifiedValues.add(settings.diaryCardTagLimitNotifier.value);
        });

        await settings.setDiaryCardTagLimit(0);

        final prefs = await SharedPreferences.getInstance();
        expect(settings.diaryCardTagLimit, 0);
        expect(notifiedValues, <int>[0]);
        expect(prefs.get(key), 0);
      },
    );

    test(
      'setting above twenty clamps, notifies, and persists twenty',
      () async {
        final settings = await SettingsService.create();
        final notifiedValues = <int>[];
        settings.diaryCardTagLimitNotifier.addListener(() {
          notifiedValues.add(settings.diaryCardTagLimitNotifier.value);
        });

        await settings.setDiaryCardTagLimit(99);

        final prefs = await SharedPreferences.getInstance();
        expect(settings.diaryCardTagLimit, 20);
        expect(notifiedValues, <int>[20]);
        expect(prefs.get(key), 20);
      },
    );

    test('repairs a stored diary card tag limit below zero', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{key: -4});

      final settings = await SettingsService.create();
      final prefs = await SharedPreferences.getInstance();

      expect(settings.diaryCardTagLimit, 0);
      expect(prefs.get(key), 0);
    });

    test('repairs a stored diary card tag limit above twenty', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{key: 40});

      final settings = await SettingsService.create();
      final prefs = await SharedPreferences.getInstance();

      expect(settings.diaryCardTagLimit, 20);
      expect(prefs.get(key), 20);
    });

    test(
      'repairs a wrong-type diary card tag limit with the default',
      () async {
        SharedPreferences.setMockInitialValues(<String, Object>{
          key: 'invalid',
        });

        final settings = await SettingsService.create();
        final prefs = await SharedPreferences.getInstance();

        expect(settings.diaryCardTagLimit, 2);
        expect(prefs.get(key), 2);
      },
    );
  });

  group('SettingsService calendar display options', () {
    const key = 'app.settings.calendar_display_options';

    setUp(() {
      SharedPreferences.setMockInitialValues(<String, Object>{});
    });

    test('persists the raw json and clears it with null', () async {
      final settings = await SettingsService.create();
      expect(settings.calendarDisplayOptionsRaw, isNull);

      await settings.setCalendarDisplayOptionsRaw('{"cellStyle":"heat"}');
      expect(
        (await SettingsService.create()).calendarDisplayOptionsRaw,
        '{"cellStyle":"heat"}',
      );

      await settings.setCalendarDisplayOptionsRaw(null);
      final prefs = await SharedPreferences.getInstance();
      expect(settings.calendarDisplayOptionsRaw, isNull);
      expect(prefs.containsKey(key), isFalse);
    });

    test(
      'backups carry the options and older backups keep local ones',
      () async {
        final settings = await SettingsService.create();
        await settings.setCalendarDisplayOptionsRaw('{"cellStyle":"photo"}');

        final captured = BackupSettings.capture(settings);
        expect(captured['calendarDisplayOptionsRaw'], '{"cellStyle":"photo"}');

        await BackupSettings.restore(settings, <String, dynamic>{
          'themeMode': 'dark',
        });
        expect(settings.calendarDisplayOptionsRaw, '{"cellStyle":"photo"}');

        await BackupSettings.restore(settings, <String, dynamic>{
          'calendarDisplayOptionsRaw': null,
        });
        expect(settings.calendarDisplayOptionsRaw, isNull);
      },
    );
  });

  group('SettingsService diary typography', () {
    const key = 'app.settings.diary_typography';
    const legacyFontSizeKey = 'app.settings.editor_body_font_size_preset';
    const legacyLineHeightKey = 'app.settings.editor_body_line_height_preset';

    test('a fresh install uses the default typography', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});

      final settings = await SettingsService.create();

      expect(settings.diaryTypography, const DiaryTypography());
    });

    test(
      'migrates the old editor presets once and removes the old keys',
      () async {
        SharedPreferences.setMockInitialValues(<String, Object>{
          legacyFontSizeKey: 'small',
          legacyLineHeightKey: 'relaxed',
        });

        final settings = await SettingsService.create();
        final prefs = await SharedPreferences.getInstance();

        expect(settings.diaryTypography.fontSize, 14);
        expect(settings.diaryTypography.lineHeight, 1.75);
        expect(prefs.containsKey(legacyFontSizeKey), isFalse);
        expect(prefs.containsKey(legacyLineHeightKey), isFalse);
        expect(
          DiaryTypography.fromRaw(prefs.getString(key)),
          settings.diaryTypography,
        );
      },
    );

    test('persists changes and notifies listeners', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final settings = await SettingsService.create();
      var notified = 0;
      settings.diaryTypographyNotifier.addListener(() => notified += 1);
      final next = const DiaryTypography().copyWith(
        fontId: DiaryTypography.systemFontId,
        fontSize: 22,
        paragraphSpacing: 10,
      );

      await settings.setDiaryTypography(next);

      expect(notified, 1);
      expect((await SettingsService.create()).diaryTypography, next);
    });

    test('a corrupt stored value falls back to the defaults', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        key: '{oops',
        legacyFontSizeKey: 'large',
      });

      final settings = await SettingsService.create();

      // 新键存在时不再读取旧键，损坏的新键回到默认值。
      expect(settings.diaryTypography, const DiaryTypography());
    });

    test('backups round-trip the typography and restore old presets', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final settings = await SettingsService.create();
      final custom = const DiaryTypography().copyWith(
        fontId: 'fimported',
        fontSize: 20,
        lineHeight: 2,
        letterSpacing: 0.5,
        paragraphSpacing: 8,
      );
      await settings.setDiaryTypography(custom);
      // 备份经 JSON 落盘，嵌套对象读回来是 Map<String, dynamic>。
      final captured =
          jsonDecode(jsonEncode(BackupSettings.capture(settings)))
              as Map<String, dynamic>;

      await settings.setDiaryTypography(const DiaryTypography());
      await BackupSettings.restore(settings, captured);
      expect(settings.diaryTypography, custom);

      await BackupSettings.restore(settings, <String, dynamic>{
        'themeMode': 'light',
      });
      expect(settings.diaryTypography, custom);

      await BackupSettings.restore(settings, <String, dynamic>{
        'editorBodyFontSizePreset': 'large',
        'editorBodyLineHeightPreset': 'compact',
      });
      expect(settings.diaryTypography.fontSize, 18);
      expect(settings.diaryTypography.lineHeight, 1.35);
    });

    test('a failed backup import rolls the typography back', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final settings = await SettingsService.create();
      final before = const DiaryTypography().copyWith(fontSize: 12);
      await settings.setDiaryTypography(before);
      final snapshot = settings.captureBackupSnapshot();

      await settings.setDiaryTypography(
        const DiaryTypography().copyWith(fontSize: 30),
      );
      await snapshot.restore();

      expect(settings.diaryTypography, before);
      expect((await SettingsService.create()).diaryTypography, before);
    });
  });

  group('SettingsService diary card style', () {
    const key = 'app.settings.diary_card_style';

    setUp(() {
      SharedPreferences.setMockInitialValues(<String, Object>{});
    });

    test('persists the raw json and clears it with null or blank', () async {
      final settings = await SettingsService.create();
      expect(settings.diaryCardStyleRaw, isNull);

      await settings.setDiaryCardStyleRaw('  {"v":1,"current":{}}  ');
      expect(settings.diaryCardStyleRaw, '{"v":1,"current":{}}');
      expect(
        (await SettingsService.create()).diaryCardStyleRaw,
        '{"v":1,"current":{}}',
      );

      await settings.setDiaryCardStyleRaw('   ');
      final prefs = await SharedPreferences.getInstance();
      expect(settings.diaryCardStyleRaw, isNull);
      expect(prefs.containsKey(key), isFalse);

      await settings.setDiaryCardStyleRaw('{"v":1}');
      await settings.setDiaryCardStyleRaw(null);
      expect(prefs.containsKey(key), isFalse);
    });

    test('tolerates a stored value of the wrong type', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{key: 42});
      final settings = await SettingsService.create();
      expect(settings.diaryCardStyleRaw, isNull);
    });

    test(
      'backups carry the style and older backups keep the local one',
      () async {
        final settings = await SettingsService.create();
        await settings.setDiaryCardStyleRaw('{"v":1,"current":{"a":1}}');

        final captured = BackupSettings.capture(settings);
        expect(captured['diaryCardStyleRaw'], '{"v":1,"current":{"a":1}}');

        await BackupSettings.restore(settings, <String, dynamic>{
          'themeMode': 'dark',
        });
        expect(settings.diaryCardStyleRaw, '{"v":1,"current":{"a":1}}');

        // 手工编辑过的备份把样式写成了对象：按 JSON 重新编码后保存。
        await BackupSettings.restore(settings, <String, dynamic>{
          'diaryCardStyleRaw': <String, dynamic>{'v': 1},
        });
        expect(settings.diaryCardStyleRaw, '{"v":1}');

        await BackupSettings.restore(settings, <String, dynamic>{
          'diaryCardStyleRaw': null,
        });
        expect(settings.diaryCardStyleRaw, isNull);
      },
    );
  });

  group('SettingsService diary preview style', () {
    const key = 'app.settings.diary_preview_style';

    setUp(() {
      SharedPreferences.setMockInitialValues(<String, Object>{});
    });

    test('persists the raw json and clears it with null or blank', () async {
      final settings = await SettingsService.create();
      expect(settings.diaryPreviewStyleRaw, isNull);

      await settings.setDiaryPreviewStyleRaw('  {"v":1,"current":{}}  ');
      expect(settings.diaryPreviewStyleRaw, '{"v":1,"current":{}}');
      expect(
        (await SettingsService.create()).diaryPreviewStyleRaw,
        '{"v":1,"current":{}}',
      );

      await settings.setDiaryPreviewStyleRaw('   ');
      final prefs = await SharedPreferences.getInstance();
      expect(settings.diaryPreviewStyleRaw, isNull);
      expect(prefs.containsKey(key), isFalse);
    });

    test('tolerates a stored value of the wrong type', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{key: true});
      final settings = await SettingsService.create();
      expect(settings.diaryPreviewStyleRaw, isNull);
    });

    test(
      'backups carry the settings and older backups keep the local ones',
      () async {
        final settings = await SettingsService.create();
        await settings.setDiaryPreviewStyleRaw('{"v":1,"behavior":{"a":1}}');

        final captured = BackupSettings.capture(settings);
        expect(captured['diaryPreviewStyleRaw'], '{"v":1,"behavior":{"a":1}}');

        await BackupSettings.restore(settings, <String, dynamic>{
          'themeMode': 'dark',
        });
        expect(settings.diaryPreviewStyleRaw, '{"v":1,"behavior":{"a":1}}');

        await BackupSettings.restore(settings, <String, dynamic>{
          'diaryPreviewStyleRaw': <String, dynamic>{'v': 1},
        });
        expect(settings.diaryPreviewStyleRaw, '{"v":1}');

        await BackupSettings.restore(settings, <String, dynamic>{
          'diaryPreviewStyleRaw': null,
        });
        expect(settings.diaryPreviewStyleRaw, isNull);
      },
    );
  });

  group('SettingsService diary code block style', () {
    const key = 'app.settings.diary_code_block_style';

    setUp(() {
      SharedPreferences.setMockInitialValues(<String, Object>{});
    });

    test('persists the raw json and clears it with null or blank', () async {
      final settings = await SettingsService.create();
      expect(settings.diaryCodeBlockStyleRaw, isNull);

      await settings.setDiaryCodeBlockStyleRaw('  {"theme":"nord"}  ');
      expect(settings.diaryCodeBlockStyleRaw, '{"theme":"nord"}');
      expect(settings.diaryCodeBlockStyleRawNotifier.value, '{"theme":"nord"}');
      expect(
        (await SettingsService.create()).diaryCodeBlockStyleRaw,
        '{"theme":"nord"}',
      );

      await settings.setDiaryCodeBlockStyleRaw(null);
      final prefs = await SharedPreferences.getInstance();
      expect(settings.diaryCodeBlockStyleRaw, isNull);
      expect(prefs.containsKey(key), isFalse);
    });

    test('tolerates a stored value of the wrong type', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{key: 3});
      final settings = await SettingsService.create();
      expect(settings.diaryCodeBlockStyleRaw, isNull);
    });

    test(
      'backups carry the style and older backups keep the local one',
      () async {
        final settings = await SettingsService.create();
        await settings.setDiaryCodeBlockStyleRaw('{"lineNumbers":false}');

        final captured = BackupSettings.capture(settings);
        expect(captured['diaryCodeBlockStyleRaw'], '{"lineNumbers":false}');

        await BackupSettings.restore(settings, <String, dynamic>{
          'themeMode': 'dark',
        });
        expect(settings.diaryCodeBlockStyleRaw, '{"lineNumbers":false}');

        await BackupSettings.restore(settings, <String, dynamic>{
          'diaryCodeBlockStyleRaw': <String, dynamic>{'theme': 'dracula'},
        });
        expect(settings.diaryCodeBlockStyleRaw, '{"theme":"dracula"}');

        await BackupSettings.restore(settings, <String, dynamic>{
          'diaryCodeBlockStyleRaw': null,
        });
        expect(settings.diaryCodeBlockStyleRaw, isNull);
      },
    );

    test(
      'a backup snapshot rolls back both the key and the notifier',
      () async {
        final settings = await SettingsService.create();
        await settings.setDiaryCodeBlockStyleRaw('{"border":true}');
        final snapshot = settings.captureBackupSnapshot();

        await settings.setDiaryCodeBlockStyleRaw('{"theme":"nord"}');
        await snapshot.restore();

        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getString(key), '{"border":true}');
        expect(
          settings.diaryCodeBlockStyleRawNotifier.value,
          '{"border":true}',
        );
      },
    );

    test('a snapshot taken without the key removes it again', () async {
      final settings = await SettingsService.create();
      final snapshot = settings.captureBackupSnapshot();

      await settings.setDiaryCodeBlockStyleRaw('{"theme":"nord"}');
      await snapshot.restore();

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.containsKey(key), isFalse);
      expect(settings.diaryCodeBlockStyleRaw, isNull);
    });
  });

  group('SettingsService explore layout', () {
    const key = 'app.settings.explore_layout';
    const raw = '{"v":1,"behavior":{"period":"month"}}';

    setUp(() {
      SharedPreferences.setMockInitialValues(<String, Object>{});
    });

    test('persists the raw json and clears it with null or blank', () async {
      final settings = await SettingsService.create();
      expect(settings.exploreLayoutRaw, isNull);

      await settings.setExploreLayoutRaw('  $raw  ');
      expect(settings.exploreLayoutRaw, raw);
      expect(settings.exploreLayoutRawNotifier.value, raw);
      expect((await SettingsService.create()).exploreLayoutRaw, raw);

      await settings.setExploreLayoutRaw('   ');
      final prefs = await SharedPreferences.getInstance();
      expect(settings.exploreLayoutRaw, isNull);
      expect(prefs.containsKey(key), isFalse);
    });

    test('tolerates a stored value of the wrong type', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{key: 3});
      final settings = await SettingsService.create();
      expect(settings.exploreLayoutRaw, isNull);
    });

    test(
      'backups carry the layout, older backups keep the local one, maps are re-encoded and null resets',
      () async {
        final settings = await SettingsService.create();
        await settings.setExploreLayoutRaw(raw);
        expect(BackupSettings.capture(settings)['exploreLayoutRaw'], raw);

        await BackupSettings.restore(settings, <String, dynamic>{
          'themeMode': 'dark',
        });
        expect(settings.exploreLayoutRaw, raw);

        await BackupSettings.restore(settings, <String, dynamic>{
          'exploreLayoutRaw': <String, dynamic>{
            'v': 1,
            'behavior': <String, dynamic>{'period': 'year'},
          },
        });
        expect(
          settings.exploreLayoutRaw,
          '{"v":1,"behavior":{"period":"year"}}',
        );

        await BackupSettings.restore(settings, <String, dynamic>{
          'exploreLayoutRaw': null,
        });
        expect(settings.exploreLayoutRaw, isNull);
      },
    );
  });

  group('SettingsService diary create prefs', () {
    const key = 'app.settings.diary_create_prefs';
    const raw = '{"leave":"publish"}';

    setUp(() {
      SharedPreferences.setMockInitialValues(<String, Object>{});
    });

    test('persists the raw json and clears it with null or blank', () async {
      final settings = await SettingsService.create();
      expect(settings.diaryCreatePrefsRaw, isNull);

      await settings.setDiaryCreatePrefsRaw('  $raw  ');
      expect(settings.diaryCreatePrefsRaw, raw);
      expect(settings.diaryCreatePrefsRawNotifier.value, raw);
      expect((await SettingsService.create()).diaryCreatePrefsRaw, raw);

      await settings.setDiaryCreatePrefsRaw(null);
      final prefs = await SharedPreferences.getInstance();
      expect(settings.diaryCreatePrefsRaw, isNull);
      expect(prefs.containsKey(key), isFalse);
    });

    test('tolerates a stored value of the wrong type', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{key: 3});
      final settings = await SettingsService.create();
      expect(settings.diaryCreatePrefsRaw, isNull);
    });

    test(
      'backups carry the prefs, older backups keep the local ones and null resets',
      () async {
        final settings = await SettingsService.create();
        await settings.setDiaryCreatePrefsRaw(raw);
        expect(BackupSettings.capture(settings)['diaryCreatePrefsRaw'], raw);

        await BackupSettings.restore(settings, <String, dynamic>{
          'themeMode': 'dark',
        });
        expect(settings.diaryCreatePrefsRaw, raw);

        await BackupSettings.restore(settings, <String, dynamic>{
          'diaryCreatePrefsRaw': <String, dynamic>{'leave': 'draft'},
        });
        expect(settings.diaryCreatePrefsRaw, '{"leave":"draft"}');

        await BackupSettings.restore(settings, <String, dynamic>{
          'diaryCreatePrefsRaw': null,
        });
        expect(settings.diaryCreatePrefsRaw, isNull);
      },
    );
  });

  group('SettingsService diary edit prefs', () {
    const key = 'app.settings.diary_edit_prefs';
    const raw = '{"save":"manual"}';

    setUp(() {
      SharedPreferences.setMockInitialValues(<String, Object>{});
    });

    test('persists the raw json and clears it with null or blank', () async {
      final settings = await SettingsService.create();
      expect(settings.diaryEditPrefsRaw, isNull);

      await settings.setDiaryEditPrefsRaw('  $raw  ');
      expect(settings.diaryEditPrefsRaw, raw);
      expect(settings.diaryEditPrefsRawNotifier.value, raw);
      expect((await SettingsService.create()).diaryEditPrefsRaw, raw);

      await settings.setDiaryEditPrefsRaw('  ');
      final prefs = await SharedPreferences.getInstance();
      expect(settings.diaryEditPrefsRaw, isNull);
      expect(prefs.containsKey(key), isFalse);
    });

    test('tolerates a stored value of the wrong type', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{key: 3});
      final settings = await SettingsService.create();
      expect(settings.diaryEditPrefsRaw, isNull);
    });

    test(
      'backups carry the prefs, older backups keep the local ones and null resets',
      () async {
        final settings = await SettingsService.create();
        await settings.setDiaryEditPrefsRaw(raw);
        expect(BackupSettings.capture(settings)['diaryEditPrefsRaw'], raw);

        await BackupSettings.restore(settings, <String, dynamic>{
          'themeMode': 'dark',
        });
        expect(settings.diaryEditPrefsRaw, raw);

        await BackupSettings.restore(settings, <String, dynamic>{
          'diaryEditPrefsRaw': <String, dynamic>{'save': 'auto'},
        });
        expect(settings.diaryEditPrefsRaw, '{"save":"auto"}');

        await BackupSettings.restore(settings, <String, dynamic>{
          'diaryEditPrefsRaw': null,
        });
        expect(settings.diaryEditPrefsRaw, isNull);
      },
    );
  });

  group('SettingsService feature tips', () {
    setUp(() {
      SharedPreferences.setMockInitialValues(<String, Object>{});
    });

    test('updates merge into the latest stored progress', () async {
      final settings = await SettingsService.create();
      // 两条提示各自改自己那一条：后写的不会抹掉先写的。
      await settings.updateFeatureTips(
        (latest) => latest.markShown(FeatureTip.tagFilterPull),
      );
      await settings.updateFeatureTips(
        (latest) => latest.markLearned(FeatureTip.tagFilterMultiSelect),
      );
      final tips = FeatureTips.decode(settings.featureTipsRaw);
      expect(tips.recordOf(FeatureTip.tagFilterPull).shown, 1);
      expect(tips.recordOf(FeatureTip.tagFilterMultiSelect).learned, isTrue);

      // 没有变化时不写。
      final before = settings.featureTipsRaw;
      await settings.updateFeatureTips(
        (latest) => latest.markLearned(FeatureTip.tagFilterMultiSelect),
      );
      expect(settings.featureTipsRaw, same(before));
    });
  });

  group('device Liquid Glass preference', () {
    test('defaults to on for missing or malformed settings', () async {
      for (final raw in [null, 5, '{', '[]', '{}', '{"enabled":"false"}']) {
        SharedPreferences.setMockInitialValues({
          'app.settings.ios_liquid_glass': ?raw,
        });
        final service = await SettingsService.create();
        expect(
          service.iosLiquidGlassEnabledNotifier.value,
          isTrue,
          reason: '$raw',
        );
      }
    });

    test(
      'survives restart, backup restore and rollback on this device only',
      () async {
        SharedPreferences.setMockInitialValues({});
        final service = await SettingsService.create();
        final backup = BackupSettings.capture(service);
        final snapshot = service.captureBackupSnapshot();
        await service.setIosLiquidGlassEnabled(false);
        expect(BackupSettings.capture(service), backup);
        await BackupSettings.restore(service, backup);
        await snapshot.restore();
        expect(service.iosLiquidGlassEnabledNotifier.value, isFalse);
        final reopened = await SettingsService.create();
        expect(reopened.iosLiquidGlassEnabledNotifier.value, isFalse);
        await reopened.setIosLiquidGlassEnabled(true);
        expect(
          (await SettingsService.create()).iosLiquidGlassEnabledNotifier.value,
          isTrue,
        );
      },
    );
  });

  group('SettingsService home bar style', () {
    const key = 'app.settings.home_bar_style';
    const raw = '{"v":1,"current":{"material":"glass"}}';

    setUp(() {
      SharedPreferences.setMockInitialValues(<String, Object>{});
    });

    test('persists the raw json and clears it with null or blank', () async {
      final settings = await SettingsService.create();
      expect(settings.homeBarStyleRaw, isNull);

      await settings.setHomeBarStyleRaw('  $raw  ');
      expect(settings.homeBarStyleRaw, raw);
      expect(settings.homeBarStyleRawNotifier.value, raw);
      expect((await SettingsService.create()).homeBarStyleRaw, raw);

      await settings.setHomeBarStyleRaw('   ');
      final prefs = await SharedPreferences.getInstance();
      expect(settings.homeBarStyleRaw, isNull);
      expect(prefs.containsKey(key), isFalse);

      await settings.setHomeBarStyleRaw(raw);
      await settings.setHomeBarStyleRaw(null);
      expect(settings.homeBarStyleRaw, isNull);
      expect(prefs.containsKey(key), isFalse);
    });

    test('tolerates a stored value of the wrong type', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{key: 3});
      final settings = await SettingsService.create();
      expect(settings.homeBarStyleRaw, isNull);
    });

    test(
      'backups carry the style, older backups keep the local one, maps are re-encoded and null resets',
      () async {
        final settings = await SettingsService.create();
        await settings.setHomeBarStyleRaw(raw);

        final captured = BackupSettings.capture(settings);
        expect(captured['homeBarStyleRaw'], raw);

        await BackupSettings.restore(settings, <String, dynamic>{
          'themeMode': 'dark',
        });
        expect(settings.homeBarStyleRaw, raw);

        await BackupSettings.restore(settings, <String, dynamic>{
          'homeBarStyleRaw': '{"v":1,"current":{"iconSize":24}}',
        });
        expect(settings.homeBarStyleRaw, '{"v":1,"current":{"iconSize":24}}');

        await BackupSettings.restore(settings, <String, dynamic>{
          'homeBarStyleRaw': <String, dynamic>{'v': 1},
        });
        expect(settings.homeBarStyleRaw, '{"v":1}');

        await BackupSettings.restore(settings, <String, dynamic>{
          'homeBarStyleRaw': null,
        });
        expect(settings.homeBarStyleRaw, isNull);
      },
    );
  });

  group('SettingsService app surface', () {
    const key = 'app.settings.app_surface';
    const raw = '{"v":1,"glass":{"mode":"glass"}}';

    setUp(() {
      SharedPreferences.setMockInitialValues(<String, Object>{});
    });

    test('persists the raw json and clears it with null or blank', () async {
      final settings = await SettingsService.create();
      expect(settings.appSurfaceRaw, isNull);

      await settings.setAppSurfaceRaw('  $raw  ');
      expect(settings.appSurfaceRaw, raw);
      expect(settings.appSurfaceRawNotifier.value, raw);
      expect((await SettingsService.create()).appSurfaceRaw, raw);

      await settings.setAppSurfaceRaw('   ');
      final prefs = await SharedPreferences.getInstance();
      expect(settings.appSurfaceRaw, isNull);
      expect(prefs.containsKey(key), isFalse);

      await settings.setAppSurfaceRaw(raw);
      await settings.setAppSurfaceRaw(null);
      expect(settings.appSurfaceRaw, isNull);
      expect(prefs.containsKey(key), isFalse);
    });

    test('tolerates a stored value of the wrong type', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{key: 3});
      final settings = await SettingsService.create();
      expect(settings.appSurfaceRaw, isNull);
    });

    test(
      'backups carry the settings, older backups keep the local ones, maps are re-encoded and null resets',
      () async {
        final settings = await SettingsService.create();
        await settings.setAppSurfaceRaw(raw);

        final captured = BackupSettings.capture(settings);
        expect(captured['appSurfaceRaw'], raw);

        await BackupSettings.restore(settings, <String, dynamic>{
          'themeMode': 'dark',
        });
        expect(settings.appSurfaceRaw, raw);

        await BackupSettings.restore(settings, <String, dynamic>{
          'appSurfaceRaw': '{"v":1,"global":{"kind":"color"}}',
        });
        expect(settings.appSurfaceRaw, '{"v":1,"global":{"kind":"color"}}');

        await BackupSettings.restore(settings, <String, dynamic>{
          'appSurfaceRaw': <String, dynamic>{'v': 1},
        });
        expect(settings.appSurfaceRaw, '{"v":1}');

        await BackupSettings.restore(settings, <String, dynamic>{
          'appSurfaceRaw': null,
        });
        expect(settings.appSurfaceRaw, isNull);
      },
    );
  });

  group('SettingsService diary template prefs', () {
    const key = 'app.settings.diary_template_prefs';

    setUp(() {
      SharedPreferences.setMockInitialValues(<String, Object>{});
    });

    test('persists the raw json and clears it with null or blank', () async {
      final settings = await SettingsService.create();
      expect(settings.diaryTemplatePrefsRaw, isNull);

      await settings.setDiaryTemplatePrefsRaw('  {"v":1,"strip":false}  ');
      expect(settings.diaryTemplatePrefsRaw, '{"v":1,"strip":false}');
      expect(
        (await SettingsService.create()).diaryTemplatePrefsRaw,
        '{"v":1,"strip":false}',
      );

      await settings.setDiaryTemplatePrefsRaw(null);
      final prefs = await SharedPreferences.getInstance();
      expect(settings.diaryTemplatePrefsRaw, isNull);
      expect(prefs.containsKey(key), isFalse);
    });

    test('tolerates a stored value of the wrong type', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{key: 3});
      final settings = await SettingsService.create();
      expect(settings.diaryTemplatePrefsRaw, isNull);
    });

    test(
      'backups carry the prefs and older backups keep the local ones',
      () async {
        final settings = await SettingsService.create();
        await settings.setDiaryTemplatePrefsRaw(
          '{"v":1,"auto":"builtin.daily"}',
        );

        final captured = BackupSettings.capture(settings);
        expect(
          captured['diaryTemplatePrefsRaw'],
          '{"v":1,"auto":"builtin.daily"}',
        );

        await BackupSettings.restore(settings, <String, dynamic>{
          'themeMode': 'dark',
        });
        expect(
          settings.diaryTemplatePrefsRaw,
          '{"v":1,"auto":"builtin.daily"}',
        );

        await BackupSettings.restore(settings, <String, dynamic>{
          'diaryTemplatePrefsRaw': <String, dynamic>{'v': 1, 'strip': false},
        });
        expect(settings.diaryTemplatePrefsRaw, '{"v":1,"strip":false}');

        await BackupSettings.restore(settings, <String, dynamic>{
          'diaryTemplatePrefsRaw': null,
        });
        expect(settings.diaryTemplatePrefsRaw, isNull);
      },
    );
  });

  group('SettingsService diary share options', () {
    const key = 'app.settings.diary_share_options';

    setUp(() {
      SharedPreferences.setMockInitialValues(<String, Object>{});
    });

    test('persists the raw json and clears it with null or blank', () async {
      final settings = await SettingsService.create();
      expect(settings.diaryShareOptionsRaw, isNull);

      await settings.setDiaryShareOptionsRaw(' {"location":true} ');
      expect(settings.diaryShareOptionsRaw, '{"location":true}');
      expect(
        (await SettingsService.create()).diaryShareOptionsRaw,
        '{"location":true}',
      );

      await settings.setDiaryShareOptionsRaw('  ');
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.containsKey(key), isFalse);
    });

    test('tolerates a stored value of the wrong type', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{key: 7});
      final settings = await SettingsService.create();
      expect(settings.diaryShareOptionsRaw, isNull);
    });

    test(
      'backups carry the options and older backups keep the local ones',
      () async {
        final settings = await SettingsService.create();
        await settings.setDiaryShareOptionsRaw('{"title":false}');

        expect(
          BackupSettings.capture(settings)['diaryShareOptionsRaw'],
          '{"title":false}',
        );

        await BackupSettings.restore(settings, <String, dynamic>{
          'themeMode': 'dark',
        });
        expect(settings.diaryShareOptionsRaw, '{"title":false}');

        await BackupSettings.restore(settings, <String, dynamic>{
          'diaryShareOptionsRaw': <String, dynamic>{'tags': false},
        });
        expect(settings.diaryShareOptionsRaw, '{"tags":false}');

        await BackupSettings.restore(settings, <String, dynamic>{
          'diaryShareOptionsRaw': null,
        });
        expect(settings.diaryShareOptionsRaw, isNull);
      },
    );
  });

  group('SettingsService app features', () {
    const key = 'app.settings.app_features';

    setUp(() {
      SharedPreferences.setMockInitialValues(<String, Object>{});
    });

    test('persists the raw json and clears it with null or blank', () async {
      final settings = await SettingsService.create();
      expect(settings.appFeaturesRaw, isNull);

      await settings.setAppFeaturesRaw(' {"calendar":false} ');
      expect(settings.appFeaturesRaw, '{"calendar":false}');
      expect(
        (await SettingsService.create()).appFeaturesRaw,
        '{"calendar":false}',
      );

      await settings.setAppFeaturesRaw('  ');
      expect(settings.appFeaturesRaw, isNull);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.containsKey(key), isFalse);

      await settings.setAppFeaturesRaw('{"explore":false}');
      await settings.setAppFeaturesRaw(null);
      expect(prefs.containsKey(key), isFalse);
    });

    test('tolerates a stored value of the wrong type', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{key: 7});
      final settings = await SettingsService.create();
      expect(settings.appFeaturesRaw, isNull);
    });

    test('notifies listeners when the raw value changes', () async {
      final settings = await SettingsService.create();
      final seen = <String?>[];
      settings.appFeaturesRawNotifier.addListener(
        () => seen.add(settings.appFeaturesRawNotifier.value),
      );

      await settings.setAppFeaturesRaw('{"notebooks":false}');
      await settings.setAppFeaturesRaw(null);

      expect(seen, <String?>['{"notebooks":false}', null]);
    });

    test(
      'backups carry the toggles and older backups keep the local ones',
      () async {
        final settings = await SettingsService.create();
        await settings.setAppFeaturesRaw('{"templates":false}');

        expect(
          BackupSettings.capture(settings)['appFeaturesRaw'],
          '{"templates":false}',
        );

        await BackupSettings.restore(settings, <String, dynamic>{
          'themeMode': 'dark',
        });
        expect(settings.appFeaturesRaw, '{"templates":false}');

        await BackupSettings.restore(settings, <String, dynamic>{
          'appFeaturesRaw': <String, dynamic>{'timeCapsules': false},
        });
        expect(settings.appFeaturesRaw, '{"timeCapsules":false}');

        await BackupSettings.restore(settings, <String, dynamic>{
          'appFeaturesRaw': null,
        });
        expect(settings.appFeaturesRaw, isNull);
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.containsKey(key), isFalse);
      },
    );
  });

  group('SettingsService diary saved colors', () {
    const key = 'app.settings.diary_recent_colors';
    const raw = '{"text":["#FF3A7BD5"],"background":[]}';

    setUp(() {
      SharedPreferences.setMockInitialValues(<String, Object>{});
    });

    test('persists the raw json, notifies and clears it with null', () async {
      final settings = await SettingsService.create();
      expect(settings.diarySavedColorsRaw, isNull);
      final seen = <String?>[];
      settings.diarySavedColorsRawNotifier.addListener(
        () => seen.add(settings.diarySavedColorsRawNotifier.value),
      );

      await settings.setDiarySavedColorsRaw(' $raw ');
      expect(settings.diarySavedColorsRaw, raw);
      expect((await SettingsService.create()).diarySavedColorsRaw, raw);

      await settings.setDiarySavedColorsRaw(null);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.containsKey(key), isFalse);
      expect(seen, <String?>[raw, null]);
    });

    test('tolerates a stored value of the wrong type', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{key: 7});
      final settings = await SettingsService.create();
      expect(settings.diarySavedColorsRaw, isNull);
    });

    test(
      'backups carry the colors and older backups keep the local ones',
      () async {
        final settings = await SettingsService.create();
        await settings.setDiarySavedColorsRaw(raw);
        expect(BackupSettings.capture(settings)['diaryRecentColorsRaw'], raw);

        await BackupSettings.restore(settings, <String, dynamic>{
          'themeMode': 'dark',
        });
        expect(settings.diarySavedColorsRaw, raw);

        await BackupSettings.restore(settings, <String, dynamic>{
          'diaryRecentColorsRaw': <String, dynamic>{
            'text': <String>['#FF112233'],
          },
        });
        expect(settings.diarySavedColorsRaw, '{"text":["#FF112233"]}');

        await BackupSettings.restore(settings, <String, dynamic>{
          'diaryRecentColorsRaw': null,
        });
        expect(settings.diarySavedColorsRaw, isNull);
      },
    );
  });

  group('SettingsService mood options and colors backup', () {
    setUp(() {
      SharedPreferences.setMockInitialValues(<String, Object>{});
    });

    final custom = <String>[
      '😡',
      ...SettingsService.defaultMoodOptions.sublist(1, 9),
      '🥰',
    ];
    const colors = '{"1":"#FF112233"}';

    test(
      'backups carry mood options and colors; restore applies them',
      () async {
        final source = await SettingsService.create();
        await source.setMoodOptions(custom);
        await source.setMoodColorsRaw(colors);
        final node = BackupSettings.capture(source);
        expect(
          node['moodOptionsRaw'],
          SettingsService.encodeMoodOptions(custom),
        );
        expect(node['moodColorsRaw'], colors);

        SharedPreferences.setMockInitialValues(<String, Object>{});
        final target = await SettingsService.create();
        await BackupSettings.restore(target, node);
        expect(target.moodOptions, custom);
        expect(target.moodColorsRaw, colors);
        // 重启后仍在（写进了持久化存储）。
        final reloaded = await SettingsService.create();
        expect(reloaded.moodOptions, custom);
        expect(reloaded.moodColorsRaw, colors);
      },
    );

    test(
      'older backups keep local values; explicit null resets to defaults',
      () async {
        final settings = await SettingsService.create();
        await settings.setMoodOptions(custom);
        await settings.setMoodColorsRaw(colors);

        await BackupSettings.restore(settings, <String, dynamic>{
          'themeMode': 'dark',
        });
        expect(settings.moodOptions, custom);
        expect(settings.moodColorsRaw, colors);

        await BackupSettings.restore(settings, <String, dynamic>{
          'moodOptionsRaw': null,
          'moodColorsRaw': null,
        });
        expect(settings.moodOptionsRaw, isNull);
        expect(settings.moodOptions, SettingsService.defaultMoodOptions);
        expect(settings.moodColorsRaw, isNull);
      },
    );

    test(
      'hand-edited backups: array options and object colors are accepted',
      () async {
        final settings = await SettingsService.create();
        await BackupSettings.restore(settings, <String, dynamic>{
          'moodOptionsRaw': <Object?>['😡', null, ' '],
          'moodColorsRaw': <String, dynamic>{'1': '#FF112233'},
        });
        expect(settings.moodOptions, <String>[
          '😡',
          ...SettingsService.defaultMoodOptions.sublist(1),
        ]);
        expect(settings.moodColorsRaw, colors);
      },
    );
  });

  group('SettingsService diary export options', () {
    const key = 'app.settings.diary_export_options';

    setUp(() {
      SharedPreferences.setMockInitialValues(<String, Object>{});
    });

    test('persists the raw json, clears it and ignores wrong types', () async {
      final settings = await SettingsService.create();
      expect(settings.diaryExportOptionsRaw, isNull);
      await settings.setDiaryExportOptionsRaw(' {"format":"word"} ');
      expect(
        (await SettingsService.create()).diaryExportOptionsRaw,
        '{"format":"word"}',
      );
      await settings.setDiaryExportOptionsRaw(null);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.containsKey(key), isFalse);

      SharedPreferences.setMockInitialValues(<String, Object>{key: true});
      expect((await SettingsService.create()).diaryExportOptionsRaw, isNull);
    });

    test(
      'backups carry the options and older backups keep local ones',
      () async {
        final settings = await SettingsService.create();
        await settings.setDiaryExportOptionsRaw('{"format":"csv"}');
        expect(
          BackupSettings.capture(settings)['diaryExportOptionsRaw'],
          '{"format":"csv"}',
        );
        await BackupSettings.restore(settings, <String, dynamic>{});
        expect(settings.diaryExportOptionsRaw, '{"format":"csv"}');
        await BackupSettings.restore(settings, <String, dynamic>{
          'diaryExportOptionsRaw': <String, dynamic>{'format': 'html'},
        });
        expect(settings.diaryExportOptionsRaw, '{"format":"html"}');
      },
    );
  });

  group('SettingsService removed tab switch curve', () {
    const legacyKey = 'app.settings.home_tab_switch_curve';

    test('create drops the stored legacy curve', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        legacyKey: 'linear',
      });
      await SettingsService.create();
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.containsKey(legacyKey), isFalse);
    });

    test('backups no longer carry it and old backups still restore', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final settings = await SettingsService.create();
      expect(
        BackupSettings.capture(settings).containsKey('homeTabSwitchCurveType'),
        isFalse,
      );

      // 旧版备份带着这个字段：忽略它，其余设置照常恢复。
      await BackupSettings.restore(settings, <String, dynamic>{
        'themeMode': 'dark',
        'homeTabSwitchCurveType': 'linear',
      });
      expect(settings.themeModeNotifier.value.name, 'dark');
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.containsKey(legacyKey), isFalse);
    });
  });
}
