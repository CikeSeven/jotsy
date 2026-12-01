import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/services/backup_settings.dart';
import 'package:node_diary/core/services/onboarding_preferences.dart';
import 'package:node_diary/core/services/settings_service.dart';
import 'package:node_diary/ui/diaries/models/diary_create_prefs.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('OnboardingPreferences', () {
    test('defaults represent incomplete state with version 0', () {
      const prefs = OnboardingPreferences.defaults;
      expect(prefs.completed, isFalse);
      expect(prefs.acceptedTermsVersion, 0);
      expect(prefs.completedAtEpochMs, isNull);
    });

    test('markCompleted sets current version and timestamp', () {
      final now = DateTime.utc(2026, 11, 30, 12, 0);
      final completed = OnboardingPreferences.markCompleted(now: now);
      expect(completed.completed, isTrue);
      expect(
        completed.acceptedTermsVersion,
        OnboardingPreferences.currentTermsVersion,
      );
      expect(completed.completedAtEpochMs, now.millisecondsSinceEpoch);

      final roundTripped = OnboardingPreferences.decode(completed.encode());
      expect(roundTripped, completed);
    });

    test('decode tolerates null, empty, corrupt JSON, and wrong field types', () {
      expect(
        OnboardingPreferences.decode(null),
        OnboardingPreferences.defaults,
      );
      expect(
        OnboardingPreferences.decode('   '),
        OnboardingPreferences.defaults,
      );
      expect(
        OnboardingPreferences.decode('{not-valid'),
        OnboardingPreferences.defaults,
      );
      expect(
        OnboardingPreferences.decode('[1,2,3]'),
        OnboardingPreferences.defaults,
      );
      expect(
        OnboardingPreferences.decode(
          '{"completed":"yes","terms_version":-3,"completed_at":-1}',
        ),
        OnboardingPreferences.defaults,
      );
      expect(
        OnboardingPreferences.decode(
          '{"completed":true,"terms_version":"bad","completed_at":1700000000000}',
        ),
        const OnboardingPreferences(
          completed: true,
          acceptedTermsVersion: 0,
          completedAtEpochMs: 1700000000000,
        ),
      );
    });
  });

  group('SettingsService onboarding persistence', () {
    test('detects fresh install versus pre-existing preferences', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final fresh = await SettingsService.create();
      expect(fresh.hadPreexistingPrefsOnLaunch, isFalse);
      expect(
        OnboardingPreferences.decode(fresh.onboardingRaw).completed,
        isFalse,
      );

      // 首次启动即持久化「未完成」状态：用户在同意协议前退出后再次冷启动，
      // 不能被自动写入的字体/语言默认键误判为升级老用户。
      final restarted = await SettingsService.create();
      expect(restarted.hadPreexistingPrefsOnLaunch, isFalse);
      expect(
        OnboardingPreferences.decode(restarted.onboardingRaw).completed,
        isFalse,
      );

      SharedPreferences.setMockInitialValues(<String, Object>{
        'theme_mode': 'dark',
      });
      final upgraded = await SettingsService.create();
      expect(upgraded.hadPreexistingPrefsOnLaunch, isTrue);
    });

    test(
      'onboarding key stays device-local and is excluded from BackupSettings',
      () async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final settings = await SettingsService.create();
        await settings.setOnboardingRaw(
          OnboardingPreferences.completedCurrent.encode(),
        );
        expect(
          OnboardingPreferences.decode(settings.onboardingRaw).completed,
          isTrue,
        );

        final captured = BackupSettings.capture(settings);
        expect(captured.containsKey('onboarding'), isFalse);
        expect(captured.containsKey('onboardingRaw'), isFalse);
        expect(captured.containsKey(SettingsService.onboardingKey), isFalse);
      },
    );
  });

  group('DiaryCreatePrefs.autoLocation', () {
    test('defaults to true and round-trips sparse JSON', () {
      expect(DiaryCreatePrefs.defaults.autoLocation, isTrue);
      expect(DiaryCreatePrefs.decode(null).autoLocation, isTrue);
      expect(
        DiaryCreatePrefs.decode('{"auto_location":"bad"}').autoLocation,
        isTrue,
      );

      final disabled = DiaryCreatePrefs.defaults.copyWith(autoLocation: false);
      final encoded = disabled.encode();
      expect(encoded, contains('"auto_location":false'));
      expect(DiaryCreatePrefs.decode(encoded).autoLocation, isFalse);

      // 默认值不写冗余键。
      expect(
        DiaryCreatePrefs.defaults.encode(),
        isNot(contains('auto_location')),
      );
    });
  });
}
