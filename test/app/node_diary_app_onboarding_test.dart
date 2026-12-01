import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/app/node_diary_app.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/services/app_exit_service.dart';
import 'package:node_diary/core/services/app_service.dart';
import 'package:node_diary/core/services/onboarding_preferences.dart';
import 'package:node_diary/core/services/settings_service.dart';
import 'package:node_diary/ui/diaries/pages/edit_diary_page.dart';
import 'package:node_diary/ui/home/pages/home_page.dart';
import 'package:node_diary/ui/onboarding/pages/onboarding_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<({AppDatabase db, SettingsService settings})> _pumpApp(
  WidgetTester tester, {
  Map<String, Object> preferences = const <String, Object>{},
  bool seedDiary = false,
}) async {
  tester.view.physicalSize = const Size(400, 860);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  SharedPreferences.setMockInitialValues(preferences);
  final db = AppDatabase.forTesting(NativeDatabase.memory());
  addTearDown(db.close);
  final settings = await SettingsService.create();
  if (seedDiary) {
    await tester.runAsync(
      () => db.createDiary(
        title: 'Existing entry',
        contentDocJson: '[{"insert":"hello\\n"}]',
        contentText: 'hello',
        metadataJson: '{}',
      ),
    );
  }
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        settingsServiceProvider.overrideWith((ref) async => settings),
      ],
      child: const NodeDiaryApp(),
    ),
  );
  return (db: db, settings: settings);
}

Future<void> _pumpUntil(WidgetTester tester, Finder finder) async {
  for (var frame = 0; frame < 140; frame++) {
    if (finder.evaluate().isNotEmpty) return;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 2)),
    );
    await tester.pump(const Duration(milliseconds: 20));
  }
  fail('$finder never appeared');
}

Future<void> _unmount(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(Duration.zero);
}

void main() {
  testWidgets('fresh install shows OnboardingPage before HomePage', (
    tester,
  ) async {
    final env = await _pumpApp(tester);
    await _pumpUntil(tester, find.byType(OnboardingPage));

    expect(find.byType(OnboardingPage), findsOneWidget);
    expect(find.byType(HomePage), findsNothing);
    expect(
      OnboardingPreferences.decode(env.settings.onboardingRaw).completed,
      isFalse,
    );

    // 点按开场跳过，进入欢迎页。
    await tester.tap(find.byType(OnboardingPage));
    await tester.pumpAndSettle();
    expect(find.text('Get started'), findsOneWidget);

    await _unmount(tester);
  });

  testWidgets(
    'upgrading user with pre-existing preferences sees OnboardingPage and preserves settings',
    (tester) async {
      final env = await _pumpApp(
        tester,
        preferences: const <String, Object>{'app.settings.theme_mode': 'dark'},
      );
      await _pumpUntil(tester, find.byType(OnboardingPage));

      // 老用户未完成引导时同样展示欢迎页，且不会在未勾选协议前记为已同意。
      expect(find.byType(OnboardingPage), findsOneWidget);
      expect(find.byType(HomePage), findsNothing);
      final before = OnboardingPreferences.decode(env.settings.onboardingRaw);
      expect(before.completed, isFalse);
      expect(before.acceptedTermsVersion, 0);
      expect(env.settings.themeModeNotifier.value, ThemeMode.dark);

      // 走完协议并跳过个性化进入首页，原有暗色偏好保持不变。
      await tester.tap(find.byType(OnboardingPage));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Get started'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('onboarding_terms_checkbox')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Agree and continue'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Skip'));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(find.text('Explore home first'));
      await _pumpUntil(tester, find.byType(HomePage));

      expect(env.settings.themeModeNotifier.value, ThemeMode.dark);
      final after = OnboardingPreferences.decode(env.settings.onboardingRaw);
      expect(after.completed, isTrue);
      expect(
        after.acceptedTermsVersion,
        OnboardingPreferences.currentTermsVersion,
      );

      await _unmount(tester);
    },
  );

  testWidgets(
    'upgrading user with existing diaries sees OnboardingPage without silently accepting terms',
    (tester) async {
      final env = await _pumpApp(tester, seedDiary: true);
      await _pumpUntil(tester, find.byType(OnboardingPage));

      expect(find.byType(OnboardingPage), findsOneWidget);
      expect(find.byType(HomePage), findsNothing);
      final prefs = OnboardingPreferences.decode(env.settings.onboardingRaw);
      expect(prefs.completed, isFalse);
      expect(prefs.acceptedTermsVersion, 0);

      await _unmount(tester);
    },
  );

  testWidgets(
    'completing onboarding with write-first opens HomePage then EditDiaryPage',
    (tester) async {
      final env = await _pumpApp(tester);
      await _pumpUntil(tester, find.byType(OnboardingPage));

      // 开场 → 欢迎页
      await tester.tap(find.byType(OnboardingPage));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Get started'));
      await tester.pumpAndSettle();

      // 同意协议并继续
      await tester.tap(
        find.byKey(const ValueKey<String>('onboarding_terms_checkbox')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Agree and continue'));
      await tester.pumpAndSettle();

      // 4 步快速下一步（AI 默认关闭，跳过 AI 步骤）
      for (var i = 0; i < 3; i++) {
        await tester.tap(find.text('Next'));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('Finish'));
      // 完成页顶部 12 瓣太阳徽章持续缓转，不用 pumpAndSettle。
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));

      // 完成页点击「写第一篇日记」
      await tester.tap(find.text('Write first diary'));
      await _pumpUntil(tester, find.byType(EditDiaryPage));

      expect(
        OnboardingPreferences.decode(env.settings.onboardingRaw).completed,
        isTrue,
      );
      expect(find.byType(EditDiaryPage), findsOneWidget);

      await _unmount(tester);
    },
  );

  testWidgets(
    'cold restart after declining or quitting before accepting terms still gates on OnboardingPage',
    (tester) async {
      tester.view.physicalSize = const Size(400, 860);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      SharedPreferences.setMockInitialValues(<String, Object>{});
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);

      // 第一次冷启动：进入协议页并明确点击拒绝退出。
      var exitCalls = 0;
      final firstSettings = await SettingsService.create();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            settingsServiceProvider.overrideWith((ref) async => firstSettings),
            appExitActionProvider.overrideWithValue(() async {
              exitCalls += 1;
            }),
          ],
          child: const NodeDiaryApp(),
        ),
      );
      await _pumpUntil(tester, find.byType(OnboardingPage));
      await tester.tap(find.byType(OnboardingPage));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Get started'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Decline'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Exit app'));
      await tester.pumpAndSettle();
      expect(exitCalls, 1);

      await _unmount(tester);

      // 第二次冷启动：沿用同一 SharedPreferences 重新创建 SettingsService 与应用，
      // 必须仍然停留在欢迎引导页，不得跳过协议进入首页或标记为已同意。
      final secondSettings = await SettingsService.create();
      expect(
        OnboardingPreferences.decode(secondSettings.onboardingRaw).completed,
        isFalse,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            settingsServiceProvider.overrideWith((ref) async => secondSettings),
          ],
          child: const NodeDiaryApp(),
        ),
      );
      await _pumpUntil(tester, find.byType(OnboardingPage));
      expect(find.byType(OnboardingPage), findsOneWidget);
      expect(find.byType(HomePage), findsNothing);
      expect(
        OnboardingPreferences.decode(secondSettings.onboardingRaw).completed,
        isFalse,
      );

      await _unmount(tester);
    },
  );
}
