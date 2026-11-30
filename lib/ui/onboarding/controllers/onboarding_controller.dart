// 欢迎页业务流程控制器：
//
// 负责管理引导页步骤状态机与所有真实设置的即时落盘（主题、卡片样式、布局、
// 导航栏样式、功能与 AI 记忆、AI 服务商真实连接测试与保存、应用锁/密码设置、
// 自动定位与更新开关、待办通知权限以及完成态写入）。

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/ai/ai_provider_config.dart';
import '../../../core/services/ai/ai_provider_presets.dart';
import '../../../core/services/app_features.dart';
import '../../../core/services/app_passcode/app_passcode_store.dart';
import '../../../core/services/app_platform.dart';
import '../../../core/services/http_cancel_token.dart';
import '../../../core/services/onboarding_preferences.dart';
import '../../../core/services/settings_service.dart';
import '../../../l10n/app_localizations.dart';
import '../../ai/models/ai_ids.dart';
import '../../ai/models/ai_preference_parts.dart';
import '../../ai/providers/ai_providers.dart';
import '../../ai/viewmodels/ai_labels.dart';
import '../../app_lock/controllers/identity_verifier.dart';
import '../../app_lock/models/app_lock_options.dart';
import '../../app_lock/pages/passcode_setup_page.dart';
import '../../app_lock/providers/app_lock_options_provider.dart';
import '../../diaries/models/diary_card_style/diary_card_style_presets.dart';
import '../../diaries/models/diary_card_style/diary_card_style_settings.dart';
import '../../diaries/models/diary_create_prefs.dart';
import '../../diaries/providers/diary_card_style_provider.dart';
import '../../diaries/providers/diary_create_prefs_provider.dart';
import '../../diaries/sections/diary_head_section.dart';
import '../../home/models/home_bar_style/home_bar_presets.dart';
import '../../home/models/home_bar_style/home_bar_settings.dart';
import '../../home/providers/home_bar_settings_provider.dart';
import '../../home/widgets/home_hint_visibility_scope.dart';
import '../../settings/controllers/app_update_controller.dart';
import '../../settings/providers/app_features_provider.dart';
import '../../todos/providers/todo_reminder_providers.dart';
import '../models/onboarding_state.dart';
import '../sections/onboarding_features_step.dart';

/// 引导页流程控制器。
class OnboardingController extends ChangeNotifier {
  OnboardingController({
    required this.ref,
    required this.settings,
    OnboardingScreen initialScreen = OnboardingScreen.splash,
  }) : _state = OnboardingDraftState(
         screen: initialScreen,
         cardPreset:
             DiaryCardPresets.match(
               DiaryCardStyleSettings.decode(
                 settings.diaryCardStyleRaw,
               ).current,
             ) ??
             DiaryCardPresetId.classic,
         layoutMode: settings.diaryLayoutModeRaw == DiaryLayoutMode.list.name
             ? DiaryLayoutMode.list
             : DiaryLayoutMode.waterfall,
         navPreset:
             HomeBarPreset.matching(
               HomeBarSettings.decode(settings.homeBarStyleRaw).current,
             ) ??
             HomeBarPreset.glass,
         lockMethod: AppPlatform.supportsDeviceAuth
             ? AppVerificationMethod.system
             : AppVerificationMethod.passcode,
         lockAfterLeaving: AppLockOptions.decode(
           settings.appLockOptionsRawNotifier.value,
         ).afterLeaving,
       );

  final WidgetRef ref;
  final SettingsService settings;

  OnboardingDraftState _state;
  OnboardingDraftState get state => _state;

  Timer? _tipTimer;
  HttpCancelToken? _aiCancelToken;
  AiProviderConfig? _testedAiConfig;
  bool _disposed = false;

  void _emit(OnboardingDraftState next) {
    if (_disposed) return;
    _state = next;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _tipTimer?.cancel();
    _aiCancelToken?.cancel();
    super.dispose();
  }

  void enterWelcome() {
    if (_state.screen != OnboardingScreen.splash) return;
    _emit(_state.copyWith(screen: OnboardingScreen.welcome, direction: 1));
  }

  void goToTerms({OnboardingRestoreSource? restoreSource}) {
    _emit(
      _state.copyWith(
        screen: OnboardingScreen.terms,
        direction: 1,
        restoreSource: restoreSource,
        clearRestoreSource: restoreSource == null,
        showAgreeTip: false,
      ),
    );
  }

  void backToWelcome() {
    _emit(
      _state.copyWith(
        screen: OnboardingScreen.welcome,
        direction: -1,
        showAgreeTip: false,
      ),
    );
  }

  void toggleAgreed() {
    _tipTimer?.cancel();
    _emit(_state.copyWith(agreed: !_state.agreed, showAgreeTip: false));
  }

  void acceptTerms() {
    if (!_state.agreed) {
      _tipTimer?.cancel();
      _emit(
        _state.copyWith(shakeTick: _state.shakeTick + 1, showAgreeTip: true),
      );
      _tipTimer = Timer(const Duration(milliseconds: 2200), () {
        if (!_disposed) {
          _emit(_state.copyWith(showAgreeTip: false));
        }
      });
      return;
    }
    if (_state.isRestoreIntent) {
      _emit(_state.copyWith(screen: OnboardingScreen.done, direction: 1));
    } else {
      _emit(
        _state.copyWith(
          screen: OnboardingScreen.setup,
          stepIndex: 0,
          direction: 1,
        ),
      );
    }
  }

  void prevSetupStep() {
    if (_state.stepIndex > 0) {
      _emit(_state.copyWith(stepIndex: _state.stepIndex - 1, direction: -1));
    } else {
      _emit(_state.copyWith(screen: OnboardingScreen.terms, direction: -1));
    }
  }

  void skipSetup() {
    _aiCancelToken?.cancel();
    _emit(_state.copyWith(screen: OnboardingScreen.done, direction: 1));
  }

  Future<void> setLocale(Locale locale) => settings.setAppLocale(locale);
  Future<void> setThemeMode(ThemeMode mode) => settings.setThemeMode(mode);
  Future<void> setSeedColor(Color color) => settings.setThemeSeedColor(color);
  Future<void> setFontScale(double scale) => settings.setFontScale(scale);

  Future<void> setCardPreset(DiaryCardPresetId preset) async {
    _emit(_state.copyWith(cardPreset: preset));
    final current = DiaryCardStyleSettings.decode(settings.diaryCardStyleRaw);
    await saveDiaryCardStyleSettings(
      settings,
      current.withCurrent(DiaryCardPresets.styleOf(preset)),
    );
  }

  Future<void> setLayoutMode(DiaryLayoutMode mode) async {
    _emit(_state.copyWith(layoutMode: mode));
    await settings.setDiaryLayoutModeRaw(mode.name);
  }

  Future<void> setNavPreset(HomeBarPreset preset) async {
    _emit(_state.copyWith(navPreset: preset));
    final current = HomeBarSettings.decode(settings.homeBarStyleRaw);
    await saveHomeBarSettings(settings, current.withCurrent(preset.style));
  }

  Future<void> applyFeaturePreset(OnboardingFeaturePreset preset) async {
    final (features, memoryOn) = switch (preset) {
      OnboardingFeaturePreset.recommended => (AppFeatures.defaults, false),
      OnboardingFeaturePreset.minimal => (kOnboardingMinimalFeatures, false),
      OnboardingFeaturePreset.all => (kOnboardingAllFeatures, true),
    };
    await saveAppFeatures(settings, features);
    await updateAiPreferences(
      ref,
      (p) => p.withModule(AiModule.memory, memoryOn),
    );
  }

  Future<void> setFeatures(AppFeatures features) =>
      saveAppFeatures(settings, features);

  Future<void> setAiMemoryEnabled(bool enabled) =>
      updateAiPreferences(ref, (p) => p.withModule(AiModule.memory, enabled));

  void setAiGroup(AiPresetGroup group) {
    _emit(_state.copyWith(aiGroup: group));
  }

  void selectAiPreset(AiProviderPreset preset) {
    _aiCancelToken?.cancel();
    _testedAiConfig = null;
    _emit(
      _state.copyWith(
        selectedAiPresetId: preset.id,
        aiUrl: preset.baseUrl,
        aiKey: '',
        aiShowKey: false,
        aiStatus: OnboardingAiStatus.idle,
        aiError: '',
        aiLoadedModelCount: 0,
      ),
    );
  }

  void clearAiPreset() {
    _aiCancelToken?.cancel();
    _testedAiConfig = null;
    _emit(
      _state.copyWith(
        clearSelectedAiPreset: true,
        aiStatus: OnboardingAiStatus.idle,
        aiError: '',
        aiLoadedModelCount: 0,
      ),
    );
  }

  void setAiUrl(String value) {
    _testedAiConfig = null;
    _emit(
      _state.copyWith(
        aiUrl: value,
        aiStatus: OnboardingAiStatus.idle,
        aiError: '',
      ),
    );
  }

  void setAiKey(String value) {
    _testedAiConfig = null;
    _emit(
      _state.copyWith(
        aiKey: value,
        aiStatus: OnboardingAiStatus.idle,
        aiError: '',
      ),
    );
  }

  void toggleAiShowKey() {
    _emit(_state.copyWith(aiShowKey: !_state.aiShowKey));
  }

  /// 调用真实 `AiService.listModels` 验证接口与密钥，并在成功时缓存待保存配置。
  Future<bool> testAiConnection(BuildContext context) async {
    final preset = aiProviderPresetById(_state.selectedAiPresetId);
    if (preset == null || _state.aiStatus == OnboardingAiStatus.testing) {
      return false;
    }
    final l10n = context.l10n;
    final url =
        (preset.group == AiPresetGroup.custom ? _state.aiUrl : preset.baseUrl)
            .trim();
    final uri = Uri.tryParse(url);
    if (uri == null ||
        !(uri.scheme == 'http' || uri.scheme == 'https') ||
        uri.host.isEmpty) {
      _emit(
        _state.copyWith(
          aiStatus: OnboardingAiStatus.fail,
          aiError: l10n.onboardingAiUrlInvalid,
        ),
      );
      return false;
    }
    final key = _state.aiKey.trim();
    if (preset.needsKey && key.isEmpty) {
      _emit(
        _state.copyWith(
          aiStatus: OnboardingAiStatus.fail,
          aiError: l10n.onboardingAiKeyRequired,
        ),
      );
      return false;
    }

    _aiCancelToken?.cancel();
    final token = HttpCancelToken();
    _aiCancelToken = token;
    _testedAiConfig = null;
    _emit(
      _state.copyWith(
        aiStatus: OnboardingAiStatus.testing,
        aiError: '',
        aiLoadedModelCount: 0,
      ),
    );

    final label = aiPresetLabel(l10n, preset);
    final draft = preset
        .create(id: newAiLocalId('provider'), name: label)
        .copyWith(baseUrl: url, apiKey: key);

    try {
      final service = await ref.read(aiServiceProvider.future);
      final remote = await service.listModels(draft, cancelToken: token);
      if (_disposed || token.isCancelled) return false;
      final models = <AiModelConfig>[
        for (final m in remote)
          AiModelConfig(
            id: m.id,
            name: m.displayName,
            vision: m.supportsVision,
            contextWindow: m.contextWindow,
            maxOutputTokens: m.maxOutputTokens,
          ),
      ];
      _testedAiConfig = draft.copyWith(models: models);
      _emit(
        _state.copyWith(
          aiStatus: OnboardingAiStatus.ok,
          aiLoadedModelCount: models.length,
          aiError: '',
        ),
      );
      return true;
    } catch (error) {
      if (_disposed || token.isCancelled) return false;
      _emit(
        _state.copyWith(
          aiStatus: OnboardingAiStatus.fail,
          aiError: aiErrorMessage(l10n, error),
        ),
      );
      return false;
    }
  }

  Future<void> aiAddLater(BuildContext context) async {
    _aiCancelToken?.cancel();
    final l10n = context.l10n;
    _emit(
      _state.copyWith(
        clearSavedAiProvider: true,
        stepIndex: _state.stepIndex + 1,
        direction: 1,
      ),
    );
    if (!context.mounted) return;
    unawaited(
      HomeHintVisibilityScope.showTrackedSnackBar(
        context: context,
        snackBar: SnackBar(content: Text(l10n.onboardingAiLaterToast)),
      ),
    );
  }

  Future<void> nextSetupStep(BuildContext context) async {
    final aiEnabled = ref.read(appFeaturesProvider).ai;
    final steps = _state.steps(aiEnabled: aiEnabled);
    final current = _state.currentStep(aiEnabled: aiEnabled);
    if (current == OnboardingSetupStep.ai) {
      if (!_state.isAiConfigView) {
        if (context.mounted) {
          unawaited(
            HomeHintVisibilityScope.showTrackedSnackBar(
              context: context,
              snackBar: SnackBar(
                content: Text(context.l10n.onboardingAiSelectFirstToast),
              ),
            ),
          );
        }
        return;
      }
      if (_state.aiStatus == OnboardingAiStatus.testing) return;
      if (_state.aiStatus != OnboardingAiStatus.ok || _testedAiConfig == null) {
        final ok = await testAiConnection(context);
        if (!ok || _disposed) return;
      }
      final config = _testedAiConfig;
      if (config != null) {
        final store = await ref.read(aiProviderStoreProvider.future);
        await store.saveProvider(config);
        if (_disposed) return;
        _emit(_state.copyWith(savedAiProviderName: config.name));
      }
    }

    if (_state.stepIndex < steps.length - 1) {
      _emit(_state.copyWith(stepIndex: _state.stepIndex + 1, direction: 1));
    } else {
      _emit(_state.copyWith(screen: OnboardingScreen.done, direction: 1));
    }
  }

  Future<void> setAppLockEnabled(BuildContext context, bool enabled) async {
    if (!enabled) {
      await settings.setAppLockEnabled(false);
      return;
    }
    final passcode = ref.read(appPasscodeConfigProvider);
    final verifier = ref.read(identityVerifierProvider);
    // 设备不支持系统验证（如 Linux）或已选应用密码且未设密码时，引导先设应用密码。
    final needsPasscode =
        !AppPlatform.supportsDeviceAuth ||
        _state.lockMethod == AppVerificationMethod.passcode;
    if (needsPasscode && !passcode.hasPasscode) {
      final created = await PasscodeSetupPage.open(context);
      if (!created || _disposed) return;
      _emit(_state.copyWith(lockMethod: AppVerificationMethod.passcode));
    } else if (!needsPasscode) {
      final supported = await verifier.systemSupported();
      if (!supported) {
        if (!context.mounted) return;
        final created = await PasscodeSetupPage.open(context);
        if (!created || _disposed) return;
        _emit(_state.copyWith(lockMethod: AppVerificationMethod.passcode));
      }
    }
    await settings.setAppLockEnabled(true);
  }

  Future<void> setLockMethod(
    BuildContext context,
    AppVerificationMethod method,
  ) async {
    if (method == AppVerificationMethod.system &&
        !AppPlatform.supportsDeviceAuth) {
      return;
    }
    if (method == AppVerificationMethod.passcode) {
      final passcode = ref.read(appPasscodeConfigProvider);
      if (!passcode.hasPasscode) {
        final created = await PasscodeSetupPage.open(context);
        if (!created || _disposed) return;
      }
      _emit(_state.copyWith(lockMethod: AppVerificationMethod.passcode));
      return;
    }
    // 切回系统验证：先确认系统验证可用，再清除刚创建的本地应用密码。
    final verifier = ref.read(identityVerifierProvider);
    if (!await verifier.systemSupported()) {
      if (context.mounted) {
        unawaited(
          HomeHintVisibilityScope.showTrackedSnackBar(
            context: context,
            snackBar: SnackBar(content: Text(context.l10n.appLockNotSupported)),
          ),
        );
      }
      return;
    }
    if (ref.read(appPasscodeConfigProvider).hasPasscode) {
      final store = await ref.read(appPasscodeStoreProvider.future);
      await store.clear();
    }
    if (_disposed) return;
    _emit(_state.copyWith(lockMethod: AppVerificationMethod.system));
  }

  Future<void> setLockAfterLeaving(AppLockAfterLeaving value) async {
    _emit(_state.copyWith(lockAfterLeaving: value));
    final current = AppLockOptions.decode(
      settings.appLockOptionsRawNotifier.value,
    );
    await saveAppLockOptions(settings, current.copyWith(afterLeaving: value));
  }

  Future<void> setAutoLocation(bool enabled) async {
    final current = DiaryCreatePrefs.decode(settings.diaryCreatePrefsRaw);
    await saveDiaryCreatePrefs(
      settings,
      current.copyWith(autoLocation: enabled),
    );
  }

  Future<void> setAutoUpdate(bool enabled) =>
      ref.read(appUpdateControllerProvider.notifier).setAutoCheck(enabled);

  Future<void> requestTodoNotifications() async {
    final scheduler = ref.read(todoReminderSchedulerProvider);
    await scheduler?.ensurePermission();
    ref.invalidate(todoReminderSystemStatusProvider);
    if (!_disposed) {
      _emit(_state.copyWith(notifRequested: true));
    }
  }

  /// 持久化引导完成态并返回结果。
  Future<OnboardingCompletionResult> finish(OnboardingPostAction action) async {
    await settings.setOnboardingRaw(
      OnboardingPreferences.markCompleted().encode(),
    );
    return OnboardingCompletionResult(postAction: action);
  }
}
