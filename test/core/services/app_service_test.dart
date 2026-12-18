import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/services/app_service.dart';
import 'package:node_diary/core/services/settings_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('diaryCardTagLimitProvider', () {
    setUp(() {
      SharedPreferences.setMockInitialValues(<String, Object>{});
    });

    test(
      'returns the stored limit synchronously once settings are ready',
      () async {
        SharedPreferences.setMockInitialValues(<String, Object>{
          'app.settings.diary_card_tag_limit': 6,
        });
        final settings = await SettingsService.create();
        final container = ProviderContainer(
          overrides: [
            settingsServiceProvider.overrideWith((ref) async => settings),
          ],
        );
        addTearDown(container.dispose);

        // 设置未就绪时回落默认值，就绪后首帧即同步返回存储值，不经 loading 闪变。
        expect(
          container.read(diaryCardTagLimitProvider),
          SettingsService.defaultDiaryCardTagLimit,
        );
        await container.read(settingsServiceProvider.future);
        expect(container.read(diaryCardTagLimitProvider), 6);
      },
    );

    test('delivers updates and detaches when disposed', () async {
      final settings = await SettingsService.create();
      final container = ProviderContainer(
        overrides: [
          settingsServiceProvider.overrideWith((ref) async => settings),
        ],
      );
      final emittedValues = <int>[];
      ProviderSubscription<int>? subscription;

      try {
        await container.read(settingsServiceProvider.future);
        subscription = container.listen<int>(
          diaryCardTagLimitProvider,
          (previous, next) => emittedValues.add(next),
          fireImmediately: true,
        );
        expect(emittedValues, <int>[2]);

        await settings.setDiaryCardTagLimit(7);
        expect(emittedValues, <int>[2, 7]);

        container.dispose();
        expect(() {
          settings.diaryCardTagLimitNotifier.value = 9;
        }, returnsNormally);
        expect(emittedValues, <int>[2, 7]);
      } finally {
        subscription?.close();
        container.dispose();
      }
    });
  });
}
