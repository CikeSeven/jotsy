import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/app/theme/theme.dart';
import 'package:node_diary/core/services/ai/ai_models.dart';
import 'package:node_diary/core/services/ai/ai_provider_config.dart';
import 'package:node_diary/core/services/ai/ai_provider_store.dart';
import 'package:node_diary/core/services/ai/ai_service.dart';
import 'package:node_diary/core/services/app_exit_service.dart';
import 'package:node_diary/core/services/app_features.dart';
import 'package:node_diary/core/services/app_passcode/app_passcode_store.dart';
import 'package:node_diary/core/services/http_cancel_token.dart';
import 'package:node_diary/core/services/onboarding_preferences.dart';
import 'package:node_diary/core/services/settings_service.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/ai/models/ai_preference_parts.dart';
import 'package:node_diary/ui/ai/models/ai_preferences.dart';
import 'package:node_diary/ui/ai/providers/ai_providers.dart';
import 'package:node_diary/ui/app_lock/models/app_lock_options.dart';
import 'package:node_diary/ui/app_lock/widgets/passcode_keypad.dart';
import 'package:node_diary/ui/diaries/models/diary_card_style/diary_card_style_presets.dart';
import 'package:node_diary/ui/diaries/models/diary_card_style/diary_card_style_settings.dart';
import 'package:node_diary/ui/diaries/models/diary_create_prefs.dart';
import 'package:node_diary/ui/diaries/sections/diary_head_section.dart';
import 'package:node_diary/ui/home/models/home_bar_style/home_bar_presets.dart';
import 'package:node_diary/ui/home/models/home_bar_style/home_bar_settings.dart';
import 'package:node_diary/ui/home/widgets/home_hint_visibility_scope.dart';
import 'package:node_diary/ui/onboarding/models/onboarding_state.dart';
import 'package:node_diary/ui/onboarding/pages/onboarding_page.dart';
import 'package:node_diary/ui/settings/sections/diary_card_style/diary_card_style_labels.dart';
import 'package:node_diary/ui/todos/controllers/todo_reminder_scheduler.dart';
import 'package:node_diary/ui/todos/providers/todo_reminder_providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../app_lock/app_lock_test_support.dart';

class _FakeAiService extends Fake implements AiService {
  _FakeAiService({
    this.models = const <AiRemoteModel>[],
    this.error,
    this.onListModels,
  });

  final List<AiRemoteModel> models;
  final Object? error;
  final Future<List<AiRemoteModel>> Function(
    AiProviderConfig provider,
    HttpCancelToken? cancelToken,
  )?
  onListModels;
  int listModelsCalls = 0;

  @override
  Future<List<AiRemoteModel>> listModels(
    AiProviderConfig provider, {
    HttpCancelToken? cancelToken,
  }) async {
    listModelsCalls += 1;
    if (onListModels != null) {
      return onListModels!(provider, cancelToken);
    }
    if (error != null) throw error!;
    return models;
  }
}

class _FakeTodoReminderScheduler extends Fake implements TodoReminderScheduler {
  _FakeTodoReminderScheduler(this._completer);

  final Completer<bool> _completer;

  @override
  Future<bool> ensurePermission() => _completer.future;
}

class _TestOnboardingHarness {
  _TestOnboardingHarness({
    required this.settings,
    required this.aiStore,
    required this.aiService,
    required this.hintController,
    required this.auth,
  });

  final SettingsService settings;
  final AiProviderStore aiStore;
  final _FakeAiService aiService;
  final HomeHintVisibilityController hintController;
  final FakeBiometricAuth auth;
  final List<OnboardingCompletionResult> completions =
      <OnboardingCompletionResult>[];
  int exitCalls = 0;
}

Future<_TestOnboardingHarness> _pumpOnboarding(
  WidgetTester tester, {
  OnboardingScreen initialScreen = OnboardingScreen.welcome,
  Locale locale = const Locale('zh'),
  ThemeMode initialThemeMode = ThemeMode.light,
  Size viewport = const Size(390, 844),
  _FakeAiService? aiService,
  FakeBiometricAuth? auth,
  TodoReminderScheduler? reminderScheduler,
  double? textScaleOverride,
  Map<String, Object> extraPrefs = const <String, Object>{},
}) async {
  tester.view.physicalSize = viewport;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  SharedPreferences.setMockInitialValues(<String, Object>{
    ...extraPrefs,
    'app.settings.locale_code': locale.languageCode,
    'app.settings.theme_mode': initialThemeMode.name,
  });
  final settings = await SettingsService.create();
  await settings.setAppLocale(locale);
  await settings.setThemeMode(initialThemeMode);
  final aiStore = await AiProviderStore.create();
  final fakeAuth = auth ?? FakeBiometricAuth(supported: true);
  final fakeAi =
      aiService ??
      _FakeAiService(
        models: const <AiRemoteModel>[
          AiRemoteModel(id: 'deepseek-chat', displayName: 'DeepSeek Chat'),
          AiRemoteModel(
            id: 'deepseek-reasoner',
            displayName: 'DeepSeek Reasoner',
          ),
        ],
      );
  final hintController = HomeHintVisibilityController();
  addTearDown(hintController.dispose);

  final harness = _TestOnboardingHarness(
    settings: settings,
    aiStore: aiStore,
    aiService: fakeAi,
    hintController: hintController,
    auth: fakeAuth,
  );

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        ...appLockOverrides(
          auth: fakeAuth,
          clock: TestClock(),
          settings: settings,
        ),
        aiProviderStoreProvider.overrideWith((ref) async => aiStore),
        aiServiceProvider.overrideWith((ref) async => fakeAi),
        if (reminderScheduler != null)
          todoReminderSchedulerProvider.overrideWithValue(reminderScheduler),
        appExitActionProvider.overrideWithValue(() async {
          harness.exitCalls += 1;
        }),
      ],
      child: ValueListenableBuilder<ThemeMode>(
        valueListenable: settings.themeModeNotifier,
        builder: (BuildContext context, ThemeMode mode, Widget? child) {
          return ValueListenableBuilder<Locale>(
            valueListenable: settings.localeNotifier,
            builder: (BuildContext context, Locale loc, Widget? child) {
              return ValueListenableBuilder<Color>(
                valueListenable: settings.themeSeedColorNotifier,
                builder: (BuildContext context, Color seed, Widget? child) {
                  return ValueListenableBuilder<double>(
                    valueListenable: settings.fontScaleNotifier,
                    builder: (BuildContext context, double scale, Widget? _) {
                      return MaterialApp(
                        locale: loc,
                        supportedLocales: AppLocalizations.supportedLocales,
                        localizationsDelegates:
                            const <LocalizationsDelegate<dynamic>>[
                              AppLocalizations.delegate,
                              GlobalMaterialLocalizations.delegate,
                              GlobalWidgetsLocalizations.delegate,
                              GlobalCupertinoLocalizations.delegate,
                            ],
                        themeMode: mode,
                        theme: buildSeededAppTheme(seed, Brightness.light),
                        darkTheme: buildSeededAppTheme(seed, Brightness.dark),
                        builder: (BuildContext context, Widget? child) {
                          return MediaQuery(
                            data: MediaQuery.of(context).copyWith(
                              textScaler: TextScaler.linear(
                                textScaleOverride ?? scale,
                              ),
                            ),
                            child: HomeHintVisibilityScope(
                              controller: hintController,
                              child: child!,
                            ),
                          );
                        },
                        home: OnboardingPage(
                          settings: settings,
                          initialScreen: initialScreen,
                          autoplaySplash: false,
                          onCompleted: harness.completions.add,
                        ),
                      );
                    },
                  );
                },
              );
            },
          );
        },
      ),
    ),
  );
  await tester.pumpAndSettle();
  return harness;
}

Future<void> _scrollAndTap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  final zh = lookupAppLocalizations(const Locale('zh'));

  testWidgets(
    'welcome copy, language switch, terms validation, legal sheets, and decline exit work',
    (tester) async {
      final harness = await _pumpOnboarding(tester);

      // 验证更新后的欢迎页主标题文案（不再使用「把xxx，xxx」句式）。
      expect(find.text('打开就能写，\n只留给自己。'), findsOneWidget);

      // 切换语言：中文 → English → 中文。
      await tester.tap(find.text('中文'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('English'));
      await tester.pumpAndSettle();
      expect(harness.settings.localeNotifier.value, const Locale('en'));
      expect(find.text('Get started'), findsOneWidget);

      await tester.tap(find.text('English'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('中文'));
      await tester.pumpAndSettle();
      expect(harness.settings.localeNotifier.value, const Locale('zh'));

      // 进入协议页。
      await tester.tap(find.text(zh.onboardingGetStarted));
      await tester.pumpAndSettle();

      // 未勾选时点「同意并继续」应停留在协议页并给出勾选提示。
      await tester.tap(find.text(zh.onboardingAcceptContinue));
      await tester.pumpAndSettle();
      expect(find.text(zh.onboardingAgreeTip), findsOneWidget);

      // 打开用户协议面板，验证完整 6 章与生效日期。
      await tester.tap(find.text('《用户协议》'));
      await tester.pumpAndSettle();
      expect(find.textContaining('生效日期 2026-11-30'), findsOneWidget);
      expect(find.text('1. 服务说明'), findsOneWidget);
      await tester.tap(find.text(zh.onboardingSheetGotIt));
      await tester.pumpAndSettle();

      // 打开隐私政策摘要面板。
      await tester.tap(find.text('《隐私政策》'));
      await tester.pumpAndSettle();
      expect(find.textContaining('生效日期 2026-11-29'), findsOneWidget);
      await tester.tap(find.text(zh.onboardingSheetGotIt));
      await tester.pumpAndSettle();

      // 不同意 → 确认退出触发 appExitActionProvider。
      await tester.tap(find.text(zh.onboardingDecline));
      await tester.pumpAndSettle();
      expect(find.text(zh.onboardingDeclineDialogTitle), findsOneWidget);
      await tester.tap(find.text(zh.onboardingDeclineExit));
      await tester.pumpAndSettle();
      expect(harness.exitCalls, 1);
    },
  );

  testWidgets(
    'full 5-step setup persists appearance, home style, AI + memory toggle, mocked AI connection, and security',
    (tester) async {
      final harness = await _pumpOnboarding(tester);

      // 欢迎页 → 协议页 → 勾选同意 → 第 1 步外观。
      await tester.tap(find.text(zh.onboardingGetStarted));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('onboarding_terms_checkbox')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(zh.onboardingAcceptContinue));
      await tester.pumpAndSettle();

      // 第 1 步：切换深色模式 + 大字号。
      expect(find.text(zh.onboardingLookTitle), findsOneWidget);
      await _scrollAndTap(tester, find.text(zh.autoT0048));
      expect(harness.settings.themeModeNotifier.value, ThemeMode.dark);
      await _scrollAndTap(tester, find.text(zh.onboardingFontSizeLarge));
      expect(harness.settings.fontScaleValue, closeTo(1.15, 0.001));

      // 第 2 步：首页样式（便签 + 单列 + 着色导航栏）。
      await tester.tap(find.text(zh.onboardingNextStep));
      await tester.pumpAndSettle();
      expect(find.text(zh.onboardingHomeTitle), findsOneWidget);
      await _scrollAndTap(
        tester,
        find.text(diaryCardPresetName(zh, DiaryCardPresetId.sticky)),
      );
      expect(
        DiaryCardPresets.match(
          DiaryCardStyleSettings.decode(
            harness.settings.diaryCardStyleRaw,
          ).current,
        ),
        DiaryCardPresetId.sticky,
      );
      await _scrollAndTap(tester, find.text(zh.onboardingLayoutSingle));
      expect(harness.settings.diaryLayoutModeRaw, DiaryLayoutMode.list.name);
      await _scrollAndTap(tester, find.text(zh.homeBarStylePresetTinted));
      expect(
        HomeBarPreset.matching(
          HomeBarSettings.decode(harness.settings.homeBarStyleRaw).current,
        ),
        HomeBarPreset.tinted,
      );

      // 第 3 步：功能（开启待办 → 展开专注计时；开启 AI 助手 → 展开记忆子开关）。
      await tester.tap(find.text(zh.onboardingNextStep));
      await tester.pumpAndSettle();
      expect(find.text(zh.onboardingFeaturesTitle), findsOneWidget);

      await _scrollAndTap(tester, find.text(zh.navTodos));
      expect(AppFeatures.decode(harness.settings.appFeaturesRaw).todos, isTrue);
      expect(find.text(zh.settingsFeaturesTodoFocus), findsOneWidget);

      // 打开 AI 助手：记忆子开关默认关闭，且不展示多余的「下一步连接你的 AI 服务」提示。
      await _scrollAndTap(tester, find.text(zh.settingsFeaturesAi));
      expect(AppFeatures.decode(harness.settings.appFeaturesRaw).ai, isTrue);
      expect(find.textContaining('下一步连接你的 AI 服务'), findsNothing);
      expect(find.text('记忆'), findsOneWidget);
      expect(
        AiPreferences.decode(
          harness.settings.aiPrefsRaw,
        ).isModuleEnabled(AiModule.memory),
        isFalse,
      );

      // 开启记忆子开关。
      await _scrollAndTap(tester, find.text('记忆'));
      expect(
        AiPreferences.decode(
          harness.settings.aiPrefsRaw,
        ).isModuleEnabled(AiModule.memory),
        isTrue,
      );

      // 进入动态插入的第 4 步：连接 AI 服务。
      await tester.tap(find.text(zh.onboardingNextStep));
      await tester.pumpAndSettle();
      expect(find.text(zh.onboardingAiTitle), findsOneWidget);

      // 选择 DeepSeek。
      await _scrollAndTap(tester, find.text('DeepSeek'));
      // 不填 Key 直接测试连接：给出必填校验提示。
      await _scrollAndTap(tester, find.text(zh.onboardingAiTestAction));
      expect(find.text(zh.onboardingAiKeyRequired), findsOneWidget);

      // 填写 Key 并测试连接成功。
      await tester.enterText(find.byType(TextField).last, 'sk-test-123456');
      await tester.pumpAndSettle();
      await _scrollAndTap(tester, find.text(zh.onboardingAiTestAction));
      expect(harness.aiService.listModelsCalls, 1);
      expect(find.text(zh.onboardingAiConnectOkTitle), findsOneWidget);

      // 保存并继续 → 写入本机 AiProviderStore 并进入第 5 步安全与联网。
      await tester.tap(find.text(zh.onboardingAiSaveAndContinue));
      await tester.pumpAndSettle();
      expect(harness.aiStore.config.providers.length, 1);
      expect(harness.aiStore.config.providers.first.apiKey, 'sk-test-123456');
      expect(find.text(zh.onboardingSecurityTitle), findsOneWidget);

      // Android 上显示自动获取地点与天气及通知权限入口；关闭自动定位落盘。
      await _scrollAndTap(tester, find.text(zh.settingsAutoLocation));
      expect(
        DiaryCreatePrefs.decode(
          harness.settings.diaryCreatePrefsRaw,
        ).autoLocation,
        isFalse,
      );
      expect(find.text(zh.onboardingSecurityNotifTitle), findsOneWidget);

      // 完成 → 汇总页显示「记忆已开」（太阳徽章持续缓转，不用 pumpAndSettle）。
      await tester.tap(find.text(zh.onboardingFinishSetup));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text(zh.onboardingDoneTitle), findsOneWidget);
      expect(find.textContaining('记忆已开'), findsOneWidget);

      // 先去首页看看。
      await tester.tap(find.text(zh.onboardingDoneGoHome));
      await tester.pump(const Duration(milliseconds: 200));
      expect(
        OnboardingPreferences.decode(harness.settings.onboardingRaw).completed,
        isTrue,
      );
      expect(harness.completions, hasLength(1));
      expect(harness.completions.single.postAction, OnboardingPostAction.none);
    },
  );

  testWidgets(
    'AI connect step surfaces connection error and allows adding provider later',
    (tester) async {
      final harness = await _pumpOnboarding(
        tester,
        aiService: _FakeAiService(error: Exception('connection refused')),
      );

      await tester.tap(find.text(zh.onboardingGetStarted));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('onboarding_terms_checkbox')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(zh.onboardingAcceptContinue));
      await tester.pumpAndSettle();

      // 外观 → 首页 → 功能，打开 AI 助手后进入第 4 步。
      await tester.tap(find.text(zh.onboardingNextStep));
      await tester.pumpAndSettle();
      await tester.tap(find.text(zh.onboardingNextStep));
      await tester.pumpAndSettle();
      await _scrollAndTap(tester, find.text(zh.settingsFeaturesAi));
      await tester.tap(find.text(zh.onboardingNextStep));
      await tester.pumpAndSettle();

      expect(find.text(zh.onboardingAiTitle), findsOneWidget);
      await _scrollAndTap(tester, find.text('DeepSeek'));
      await tester.enterText(find.byType(TextField).last, 'sk-invalid');
      await tester.pumpAndSettle();
      await _scrollAndTap(tester, find.text(zh.onboardingAiTestAction));
      expect(find.text(zh.onboardingAiConnectFailTitle), findsOneWidget);

      await tester.tap(find.text(zh.onboardingAiAddLater));
      await tester.pumpAndSettle();

      expect(harness.aiStore.config.providers, isEmpty);
      expect(find.text(zh.onboardingSecurityTitle), findsOneWidget);
    },
  );

  testWidgets(
    'restore flow skips setup steps and routes directly to restore action',
    (tester) async {
      final harness = await _pumpOnboarding(tester);

      await tester.tap(find.text(zh.onboardingRestoreEntry));
      await tester.pumpAndSettle();
      expect(find.text(zh.onboardingRestoreFileTitle), findsOneWidget);
      expect(find.text(zh.onboardingRestoreCloudTitle), findsOneWidget);
      expect(find.text(zh.onboardingRestoreLanTitle), findsOneWidget);
      expect(find.text(zh.onboardingRestoreOtherTitle), findsOneWidget);

      await tester.tap(find.text(zh.onboardingRestoreCloudTitle));
      await tester.pumpAndSettle();

      // 协议页展示恢复意向条。
      expect(find.text(zh.onboardingRestoreIntentBanner), findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey<String>('onboarding_terms_checkbox')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(zh.onboardingAcceptContinue));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));

      // 直接跳过个性化步骤，来到恢复完成态。
      expect(find.text(zh.onboardingDoneRestoreTitle), findsOneWidget);
      await tester.tap(find.text(zh.onboardingDoneStartRestore));
      await tester.pump(const Duration(milliseconds: 200));

      expect(harness.completions, hasLength(1));
      expect(
        harness.completions.single.postAction,
        OnboardingPostAction.restoreCloud,
      );
      expect(
        OnboardingPreferences.decode(harness.settings.onboardingRaw).completed,
        isTrue,
      );
    },
  );

  testWidgets(
    'desktop Linux wide layout gates mobile-only toggles cleanly in dark mode',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      try {
        await _pumpOnboarding(
          tester,
          initialThemeMode: ThemeMode.dark,
          viewport: const Size(1080, 820),
        );

        // 恢复面板在桌面不显示云端笔记网页登录描述。
        await tester.tap(find.text(zh.onboardingRestoreEntry));
        await tester.pumpAndSettle();
        expect(find.text(zh.onboardingRestoreOtherDescDesktop), findsOneWidget);
        await tester.tapAt(const Offset(20, 20));
        await tester.pumpAndSettle();

        // 走完欢迎 → 协议 → 外观 → 首页 → 功能 → 安全，校验桌面隐藏项与无溢出。
        await tester.tap(find.text(zh.onboardingGetStarted));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey<String>('onboarding_terms_checkbox')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text(zh.onboardingAcceptContinue));
        await tester.pumpAndSettle();

        await tester.tap(find.text(zh.onboardingNextStep));
        await tester.pumpAndSettle();
        await tester.tap(find.text(zh.onboardingNextStep));
        await tester.pumpAndSettle();

        // 桌面端隐藏侧滑归档。
        expect(find.text(zh.settingsFeaturesSwipeArchive), findsNothing);

        await tester.tap(find.text(zh.onboardingNextStep));
        await tester.pumpAndSettle();

        // 桌面端隐藏自动定位与通知权限入口。
        expect(find.text(zh.settingsAutoLocation), findsNothing);
        expect(find.text(zh.onboardingSecurityNotifTitle), findsNothing);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    },
  );

  testWidgets(
    'editing AI input or leaving AI step during in-flight connection test discards stale result',
    (tester) async {
      final firstCompleter = Completer<List<AiRemoteModel>>();
      final secondCompleter = Completer<List<AiRemoteModel>>();
      final capturedTokens = <HttpCancelToken?>[];
      final capturedKeys = <String>[];

      final harness = await _pumpOnboarding(
        tester,
        aiService: _FakeAiService(
          onListModels: (provider, cancelToken) {
            capturedKeys.add(provider.apiKey);
            capturedTokens.add(cancelToken);
            return capturedKeys.length == 1
                ? firstCompleter.future
                : secondCompleter.future;
          },
        ),
      );

      // 进入第 4 步：AI 连接配置页。
      await tester.tap(find.text(zh.onboardingGetStarted));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('onboarding_terms_checkbox')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(zh.onboardingAcceptContinue));
      await tester.pumpAndSettle();
      await tester.tap(find.text(zh.onboardingNextStep));
      await tester.pumpAndSettle();
      await tester.tap(find.text(zh.onboardingNextStep));
      await tester.pumpAndSettle();
      await _scrollAndTap(tester, find.text(zh.settingsFeaturesAi));
      await tester.tap(find.text(zh.onboardingNextStep));
      await tester.pumpAndSettle();
      await _scrollAndTap(tester, find.text('DeepSeek'));

      // 场景 A：测试 sk-old 在途时改为 sk-new，旧请求被取消且晚到结果被丢弃。
      await tester.enterText(find.byType(TextField).last, 'sk-old');
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text(zh.onboardingAiTestAction));
      await tester.tap(find.text(zh.onboardingAiTestAction));
      await tester.pump();
      expect(capturedKeys, <String>['sk-old']);
      expect(capturedTokens.first?.isCancelled, isFalse);

      await tester.enterText(find.byType(TextField).last, 'sk-new');
      await tester.pump();
      expect(capturedTokens.first?.isCancelled, isTrue);

      firstCompleter.complete(const <AiRemoteModel>[
        AiRemoteModel(id: 'deepseek-chat', displayName: 'DeepSeek Chat'),
      ]);
      await tester.pumpAndSettle();

      // 旧结果不得把当前表单标为连接成功，也不得保存旧密钥。
      expect(find.text(zh.onboardingAiConnectOkTitle), findsNothing);
      expect(find.text(zh.onboardingAiSaveAndContinue), findsNothing);
      expect(harness.aiStore.config.providers, isEmpty);

      // 场景 B：点「测试并继续」后在途期间点返回，离开 AI 步骤后旧请求晚到不得保存或推进。
      await tester.tap(find.text(zh.onboardingAiTestAndContinue));
      await tester.pump();
      expect(capturedKeys, <String>['sk-old', 'sk-new']);

      await tester.tap(find.byTooltip(zh.commonBack));
      await tester.pumpAndSettle();
      expect(find.text(zh.onboardingFeaturesTitle), findsOneWidget);
      expect(capturedTokens[1]?.isCancelled, isTrue);

      secondCompleter.complete(const <AiRemoteModel>[
        AiRemoteModel(id: 'deepseek-chat', displayName: 'DeepSeek Chat'),
      ]);
      await tester.pumpAndSettle();

      // 仍停留在功能步骤且未写入任何 AI 服务商。
      expect(find.text(zh.onboardingFeaturesTitle), findsOneWidget);
      expect(harness.aiStore.config.providers, isEmpty);
    },
  );

  testWidgets(
    'weakening app lock protection in onboarding verifies current identity via AppLockSettingsFlow',
    (tester) async {
      final preset = await presetPin('2580', appLock: true);
      final auth = FakeBiometricAuth(
        supported: true,
        results: <bool>[false, true],
      );
      final harness = await _pumpOnboarding(
        tester,
        auth: auth,
        extraPrefs: <String, Object>{
          ...preset,
          'app.settings.app_lock_options': const AppLockOptions(
            afterLeaving: AppLockAfterLeaving.immediately,
          ).encode(),
        },
      );

      // 进入最后一步安全与联网。
      await tester.tap(find.text(zh.onboardingGetStarted));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('onboarding_terms_checkbox')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(zh.onboardingAcceptContinue));
      await tester.pumpAndSettle();
      for (var i = 0; i < 3; i++) {
        await tester.tap(find.text(zh.onboardingNextStep));
        await tester.pumpAndSettle();
      }
      expect(find.text(zh.onboardingSecurityTitle), findsOneWidget);
      expect(harness.settings.isAppLockEnabled, isTrue);

      // 1) 尝试放宽「离开应用后上锁」（立刻 → 从不），取消密码验证时保持立刻上锁。
      await _scrollAndTap(tester, find.text(zh.appLockAfterLeavingNever));
      expect(find.byType(PasscodeKeypad), findsOneWidget);
      await tester.tap(find.byTooltip(zh.commonBack).last);
      await tester.pumpAndSettle();
      expect(
        AppLockOptions.decode(
          harness.settings.appLockOptionsRawNotifier.value,
        ).afterLeaving,
        AppLockAfterLeaving.immediately,
      );

      // 2) 尝试切回系统验证，取消应用密码验证时不清除已设应用密码。
      await _scrollAndTap(tester, find.text(zh.appLockMethodSystem));
      expect(find.byType(PasscodeKeypad), findsOneWidget);
      await tester.tap(find.byTooltip(zh.commonBack).last);
      await tester.pumpAndSettle();
      final storeAfterCancel = await AppPasscodeStore.create();
      expect(storeAfterCancel.config.hasPasscode, isTrue);

      // 再次切回系统验证并输入正确应用密码 2580 → 清除应用密码并切到系统验证。
      await _scrollAndTap(tester, find.text(zh.appLockMethodSystem));
      expect(find.byType(PasscodeKeypad), findsOneWidget);
      await tapDigits(tester, '2580');
      await tester.pumpAndSettle();
      final storeAfterVerify = await AppPasscodeStore.create();
      expect(storeAfterVerify.config.hasPasscode, isFalse);

      // 3) 切到系统验证后尝试关闭应用锁：系统验证失败时不关闭，验证通过后才关闭。
      await _scrollAndTap(tester, find.text(zh.onboardingSecurityLockDesc));
      expect(auth.reasons, hasLength(1));
      expect(harness.settings.isAppLockEnabled, isTrue);

      await _scrollAndTap(tester, find.text(zh.onboardingSecurityLockDesc));
      expect(auth.reasons, hasLength(2));
      expect(harness.settings.isAppLockEnabled, isFalse);
    },
  );

  testWidgets(
    'system back from done screen returns once to the previous setup step',
    (tester) async {
      await _pumpOnboarding(tester);

      // 进入第 2 步（首页）后直接跳过到完成页。
      await tester.tap(find.text(zh.onboardingGetStarted));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('onboarding_terms_checkbox')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(zh.onboardingAcceptContinue));
      await tester.pumpAndSettle();
      await tester.tap(find.text(zh.onboardingNextStep));
      await tester.pumpAndSettle();
      expect(find.text(zh.onboardingHomeTitle), findsOneWidget);

      await tester.tap(find.text(zh.onboardingSkipSetup));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text(zh.onboardingDoneTitle), findsOneWidget);

      // 一次系统返回必须回到跳过前所在的第 2 步（首页），而不是卡在完成页。
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text(zh.onboardingHomeTitle), findsOneWidget);

      // 继续走到最后一步并正常完成进入完成页。
      await tester.tap(find.text(zh.onboardingNextStep));
      await tester.pumpAndSettle();
      await tester.tap(find.text(zh.onboardingNextStep));
      await tester.pumpAndSettle();
      expect(find.text(zh.onboardingSecurityTitle), findsOneWidget);
      await tester.tap(find.text(zh.onboardingFinishSetup));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text(zh.onboardingDoneTitle), findsOneWidget);

      // 一次系统返回回到安全页。
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text(zh.onboardingSecurityTitle), findsOneWidget);
    },
  );

  testWidgets(
    'local AI preset edits baseUrl and returning to AI step updates the saved provider ID in place',
    (tester) async {
      final requestedUrls = <String>[];
      final harness = await _pumpOnboarding(
        tester,
        aiService: _FakeAiService(
          onListModels: (provider, cancelToken) async {
            requestedUrls.add(provider.baseUrl);
            return const <AiRemoteModel>[
              AiRemoteModel(id: 'qwen3:8b', displayName: 'Qwen3 8B'),
            ];
          },
        ),
      );

      // 进入第 4 步：切换本地分组并选中 Ollama。
      await tester.tap(find.text(zh.onboardingGetStarted));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('onboarding_terms_checkbox')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(zh.onboardingAcceptContinue));
      await tester.pumpAndSettle();
      await tester.tap(find.text(zh.onboardingNextStep));
      await tester.pumpAndSettle();
      await tester.tap(find.text(zh.onboardingNextStep));
      await tester.pumpAndSettle();
      await _scrollAndTap(tester, find.text(zh.settingsFeaturesAi));
      await tester.tap(find.text(zh.onboardingNextStep));
      await tester.pumpAndSettle();

      await _scrollAndTap(tester, find.text(zh.aiPresetGroupLocal));
      await _scrollAndTap(tester, find.text('Ollama'));

      // 本地预设必须显示可编辑的地址输入框，且使用用户修改后的局域网地址测试与保存。
      final urlField = find.byType(TextField).first;
      expect(
        tester.widget<TextField>(urlField).controller?.text,
        'http://localhost:11434/v1',
      );
      await tester.enterText(urlField, 'http://192.168.1.50:11434/v1');
      await tester.pumpAndSettle();
      await tester.tap(find.text(zh.onboardingAiTestAndContinue));
      await tester.pumpAndSettle();

      expect(requestedUrls, <String>['http://192.168.1.50:11434/v1']);
      expect(harness.aiStore.config.providers, hasLength(1));
      final firstId = harness.aiStore.config.providers.first.id;
      expect(
        harness.aiStore.config.providers.first.baseUrl,
        'http://192.168.1.50:11434/v1',
      );
      expect(find.text(zh.onboardingSecurityTitle), findsOneWidget);

      // 从安全页返回 AI 步骤修改地址并再次保存：必须复用原 ID 覆盖更新，不得产生重复服务商。
      await tester.tap(find.byTooltip(zh.commonBack));
      await tester.pumpAndSettle();
      expect(find.text(zh.onboardingAiTitle), findsOneWidget);

      await tester.enterText(
        find.byType(TextField).first,
        'http://192.168.1.99:11434/v1',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(zh.onboardingAiTestAndContinue));
      await tester.pumpAndSettle();

      expect(harness.aiStore.config.providers, hasLength(1));
      expect(harness.aiStore.config.providers.first.id, firstId);
      expect(
        harness.aiStore.config.providers.first.baseUrl,
        'http://192.168.1.99:11434/v1',
      );
    },
  );

  testWidgets(
    'narrow 320dp Russian layout with enlarged text wraps restore banner and app lock method without overflow',
    (tester) async {
      final ru = lookupAppLocalizations(const Locale('ru'));
      final preset = await presetPin('2580', appLock: true);
      await _pumpOnboarding(
        tester,
        locale: const Locale('ru'),
        viewport: const Size(320, 720),
        textScaleOverride: 1.3,
        extraPrefs: preset,
      );

      // 恢复路径进入协议页：320dp 俄语大字号下恢复意向提示条可换行且零溢出。
      await _scrollAndTap(tester, find.text(ru.onboardingRestoreEntry));
      await _scrollAndTap(tester, find.text(ru.onboardingRestoreCloudTitle));
      final bannerFinder = find.text(ru.onboardingRestoreIntentBanner);
      expect(bannerFinder, findsOneWidget);
      expect(tester.getRect(bannerFinder).right, lessThanOrEqualTo(320));
      expect(tester.takeException(), isNull);

      // 返回欢迎页改走完整 5 步设置（含全开预设的 5 Tab 导航预览、AI 页、开启应用锁与通知卡的安全页、完成页），
      // 验证 320dp 俄语 1.3x 大字号全程零溢出，且应用锁验证方式纵向堆叠不截断。
      await tester.tap(find.byTooltip(ru.commonBack));
      await tester.pumpAndSettle();
      await _scrollAndTap(tester, find.text(ru.onboardingGetStarted));
      await _scrollAndTap(
        tester,
        find.byKey(const ValueKey<String>('onboarding_terms_checkbox')),
      );
      await tester.tap(find.text(ru.onboardingAcceptContinue));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull); // Look

      await tester.tap(find.text(ru.onboardingNextStep));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull); // Home

      await tester.tap(find.text(ru.onboardingNextStep));
      await tester.pumpAndSettle();
      await _scrollAndTap(tester, find.text(ru.onboardingPresetAll));
      expect(tester.takeException(), isNull); // Features (5 tabs + todos + AI)

      await tester.tap(find.text(ru.onboardingNextStep));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull); // AI picker
      await _scrollAndTap(tester, find.text(ru.aiPresetGroupLocal));
      await _scrollAndTap(tester, find.text('Ollama'));
      expect(tester.takeException(), isNull); // AI local config view

      await tester.tap(find.text(ru.onboardingAiAddLater));
      await tester.pumpAndSettle();
      expect(find.text(ru.onboardingSecurityTitle), findsOneWidget);
      final systemMethodFinder = find.text(ru.appLockMethodSystem);
      final passcodeMethodFinder = find.text(ru.appLockMethodPasscode);
      expect(systemMethodFinder, findsOneWidget);
      expect(passcodeMethodFinder, findsOneWidget);
      final systemRect = tester.getRect(systemMethodFinder);
      final passcodeRect = tester.getRect(passcodeMethodFinder);
      expect(systemRect.right, lessThanOrEqualTo(320));
      expect(passcodeRect.right, lessThanOrEqualTo(320));
      expect(passcodeRect.top, greaterThanOrEqualTo(systemRect.bottom));
      expect(tester.takeException(), isNull); // Security

      await tester.tap(find.text(ru.onboardingFinishSetup));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text(ru.onboardingDoneTitle), findsOneWidget);
      expect(tester.takeException(), isNull); // Done
    },
  );

  testWidgets(
    'notification permission completing after OnboardingPage is unmounted does not throw',
    (tester) async {
      final permissionCompleter = Completer<bool>();
      await _pumpOnboarding(
        tester,
        reminderScheduler: _FakeTodoReminderScheduler(permissionCompleter),
        extraPrefs: const <String, Object>{
          'app.settings.app_features': '{"todos":true}',
        },
      );

      await tester.tap(find.text(zh.onboardingGetStarted));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('onboarding_terms_checkbox')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(zh.onboardingAcceptContinue));
      await tester.pumpAndSettle();
      for (var i = 0; i < 3; i++) {
        await tester.tap(find.text(zh.onboardingNextStep));
        await tester.pumpAndSettle();
      }
      expect(find.text(zh.onboardingSecurityNotifAllow), findsOneWidget);

      // 触发权限请求后未等返回即卸载引导页，再让权限回调完成，不得抛出已卸载 ref 异常。
      await _scrollAndTap(tester, find.text(zh.onboardingSecurityNotifAllow));
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      permissionCompleter.complete(true);
      await tester.pump();
      expect(tester.takeException(), isNull);
    },
  );
}
