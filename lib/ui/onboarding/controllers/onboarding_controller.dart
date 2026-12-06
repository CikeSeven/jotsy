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
import '../../app_lock/controllers/app_lock_settings_flow.dart';
import '../../app_lock/controllers/identity_verifier.dart';
import '../../app_lock/models/app_lock_options.dart';
import '../../app_lock/providers/app_lock_options_provider.dart';
import '../../diaries/models/diary_card_style/diary_card_style_presets.dart';
import '../../diaries/models/diary_card_style/diary_card_style_settings.dart';
import '../../diaries/models/diary_create_prefs.dart';
import '../../diaries/providers/diary_card_style_provider.dart';
import '../../diaries/providers/diary_create_prefs_provider.dart';
import '../../diaries/sections/diary_head_section.dart';
import '../../diaries/viewmodels/diary_view_preferences.dart';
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
         layoutMode: DiaryViewPreferences.fromRaw(
           sortRaw: settings.diarySortModeRaw,
           layoutRaw: settings.diaryLayoutModeRaw,
         ).layoutMode,
         navPreset:
             HomeBarPreset.matching(
               HomeBarSettings.decode(settings.homeBarStyleRaw).current,
             ) ??
             HomeBarPreset.glass,
       );

  final WidgetRef ref;
  final SettingsService settings;
  late final AppLockSettingsFlow _appLockFlow = AppLockSettingsFlow(ref);

  OnboardingDraftState _state;
  OnboardingDraftState get state => _state;

  Timer? _tipTimer;
  HttpCancelToken? _aiCancelToken;
  AiProviderConfig? _testedAiConfig;
  String? _savedAiProviderId;
  int _aiRequestEpoch = 0;
  bool _lockActionBusy = false;
  bool _disposed = false;

  void _emit(OnboardingDraftState next) {
    if (_disposed) return;
    _state = next;
    notifyListeners();
  }

  /// 取消在途 AI 连接测试、推进请求世代并清空已验证配置，防止修改输入或离开
  /// AI 步骤后过期结果写回或继续保存推进。
  void _invalidateAiTest({bool resetStatus = false}) {
    _aiRequestEpoch += 1;
    _aiCancelToken?.cancel();
    _aiCancelToken = null;
    _testedAiConfig = null;
    if (resetStatus &&
        !_disposed &&
        (_state.aiStatus != OnboardingAiStatus.idle ||
            _state.aiError.isNotEmpty ||
            _state.aiLoadedModelCount != 0)) {
      _emit(
        _state.copyWith(
          aiStatus: OnboardingAiStatus.idle,
          aiError: '',
          aiLoadedModelCount: 0,
        ),
      );
    }
  }

  Future<void> _runLockAction(Future<void> Function() action) async {
    if (_lockActionBusy || _disposed) return;
    _lockActionBusy = true;
    try {
      await action();
    } finally {
      _lockActionBusy = false;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _tipTimer?.cancel();
    _invalidateAiTest();
    super.dispose();
  }

  void enterWelcome() {
    if (_state.screen != OnboardingScreen.splash) return;
    _emit(_state.copyWith(screen: OnboardingScreen.welcome, direction: 1));
  }

  void goToTerms({OnboardingRestoreSource? restoreSource}) {
    _invalidateAiTest(resetStatus: true);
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
    _invalidateAiTest(resetStatus: true);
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
    _invalidateAiTest(resetStatus: true);
    if (_state.stepIndex > 0) {
      _emit(_state.copyWith(stepIndex: _state.stepIndex - 1, direction: -1));
    } else {
      _emit(_state.copyWith(screen: OnboardingScreen.terms, direction: -1));
    }
  }

  void skipSetup() {
    _invalidateAiTest(resetStatus: true);
    _emit(_state.copyWith(screen: OnboardingScreen.done, direction: 1));
  }

  /// 从完成页返回：恢复路径回到协议页；普通配置路径回到进入完成页前所在的步骤。
  void backFromDone() {
    if (_state.screen != OnboardingScreen.done) return;
    if (_state.isRestoreIntent) {
      goToTerms(restoreSource: _state.restoreSource);
      return;
    }
    final aiEnabled = ref.read(appFeaturesProvider).ai;
    final steps = _state.steps(aiEnabled: aiEnabled);
    final clampedIndex = _state.stepIndex.clamp(0, steps.length - 1);
    _emit(
      _state.copyWith(
        screen: OnboardingScreen.setup,
        stepIndex: clampedIndex,
        direction: -1,
      ),
    );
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
    if (!features.ai) {
      _invalidateAiTest(resetStatus: true);
    }
    await saveAppFeatures(settings, features);
    await updateAiPreferences(
      ref,
      (p) => p.withModule(AiModule.memory, memoryOn),
    );
  }

  Future<void> setFeatures(AppFeatures features) {
    if (!features.ai) {
      _invalidateAiTest(resetStatus: true);
    }
    return saveAppFeatures(settings, features);
  }

  Future<void> setAiMemoryEnabled(bool enabled) =>
      updateAiPreferences(ref, (p) => p.withModule(AiModule.memory, enabled));

  void setAiGroup(AiPresetGroup group) {
    _invalidateAiTest(resetStatus: true);
    _emit(_state.copyWith(aiGroup: group));
  }

  void selectAiPreset(AiProviderPreset preset) {
    _invalidateAiTest();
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
    _invalidateAiTest();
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
    _invalidateAiTest();
    _emit(
      _state.copyWith(
        aiUrl: value,
        aiStatus: OnboardingAiStatus.idle,
        aiError: '',
        aiLoadedModelCount: 0,
      ),
    );
  }

  void setAiKey(String value) {
    _invalidateAiTest();
    _emit(
      _state.copyWith(
        aiKey: value,
        aiStatus: OnboardingAiStatus.idle,
        aiError: '',
        aiLoadedModelCount: 0,
      ),
    );
  }

  void toggleAiShowKey() {
    _emit(_state.copyWith(aiShowKey: !_state.aiShowKey));
  }

  bool _isAiStepActive() =>
      _state.screen == OnboardingScreen.setup &&
      _state.currentStep(aiEnabled: ref.read(appFeaturesProvider).ai) ==
          OnboardingSetupStep.ai;

  /// 调用真实 `AiService.listModels` 验证接口与密钥，并在成功时缓存待保存配置。
  Future<bool> testAiConnection(BuildContext context) async {
    final preset = aiProviderPresetById(_state.selectedAiPresetId);
    if (preset == null || _state.aiStatus == OnboardingAiStatus.testing) {
      return false;
    }
    final l10n = context.l10n;
    final editableUrl =
        preset.group == AiPresetGroup.custom ||
        preset.group == AiPresetGroup.local;
    final url = (editableUrl ? _state.aiUrl : preset.baseUrl).trim();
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

    _invalidateAiTest();
    final epoch = _aiRequestEpoch;
    final token = HttpCancelToken();
    _aiCancelToken = token;
    _emit(
      _state.copyWith(
        aiStatus: OnboardingAiStatus.testing,
        aiError: '',
        aiLoadedModelCount: 0,
      ),
    );

    final label = aiPresetLabel(l10n, preset);
    // 同一次引导中若已保存过服务商，返回修改后再保存时复用原 ID，避免产生重复配置。
    final providerId = _savedAiProviderId ?? newAiLocalId('provider');
    final draft = preset
        .create(id: providerId, name: label)
        .copyWith(baseUrl: url, apiKey: key);

    bool isStale() =>
        _disposed ||
        token.isCancelled ||
        epoch != _aiRequestEpoch ||
        !_isAiStepActive();

    try {
      final service = await ref.read(aiServiceProvider.future);
      if (isStale()) return false;
      final remote = await service.listModels(draft, cancelToken: token);
      if (isStale()) return false;
      final fetched = <AiModelConfig>[
        for (final m in remote)
          AiModelConfig(
            id: m.id,
            name: m.displayName,
            vision: m.supportsVision,
            contextWindow: m.contextWindow,
            maxOutputTokens: m.maxOutputTokens,
          ),
      ];
      // 把明显的非对话端点（embedding/whisper/tts/dall-e/moderation/rerank）排到后面，
      // 避免默认路由落到不能聊天的模型上；接口返回空表时保留预设默认模型。
      final chatLike = <AiModelConfig>[];
      final otherLike = <AiModelConfig>[];
      for (final m in fetched) {
        if (_looksNonChatModelId(m.id)) {
          otherLike.add(m);
        } else {
          chatLike.add(m);
        }
      }
      final models = fetched.isEmpty
          ? draft.models
          : <AiModelConfig>[...chatLike, ...otherLike];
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
      if (isStale()) return false;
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
    _invalidateAiTest(resetStatus: true);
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
    final startStepIndex = _state.stepIndex;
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
        if (!ok ||
            _disposed ||
            !_isAiStepActive() ||
            _state.stepIndex != startStepIndex) {
          return;
        }
      }
      final config = _testedAiConfig;
      final epochBeforeSave = _aiRequestEpoch;
      if (config != null) {
        final store = await ref.read(aiProviderStoreProvider.future);
        if (_disposed ||
            epochBeforeSave != _aiRequestEpoch ||
            !_isAiStepActive() ||
            _state.stepIndex != startStepIndex) {
          return;
        }
        await store.saveProvider(config);
        _savedAiProviderId = config.id;
        if (_disposed ||
            epochBeforeSave != _aiRequestEpoch ||
            !_isAiStepActive() ||
            _state.stepIndex != startStepIndex) {
          return;
        }
        _emit(_state.copyWith(savedAiProviderName: config.name));
      }
    }

    if (_state.stepIndex < steps.length - 1) {
      _emit(_state.copyWith(stepIndex: _state.stepIndex + 1, direction: 1));
    } else {
      _emit(_state.copyWith(screen: OnboardingScreen.done, direction: 1));
    }
  }

  /// 开关应用锁：复用 [AppLockSettingsFlow]，关闭时必须先验证当前身份；
  /// 开启前若本机尚未可用任何验证方式（如 Linux 或未设系统锁屏），先走
  /// 应用密码设置流程，再启用应用锁。
  Future<void> setAppLockEnabled(BuildContext context, bool enabled) =>
      _runLockAction(() async {
        if (!enabled) {
          await _appLockFlow.setAppLockEnabled(context, settings, false);
          return;
        }
        final verifier = ref.read(identityVerifierProvider);
        if (!await verifier.isAvailable()) {
          if (!context.mounted || _disposed) return;
          await _appLockFlow.switchToPasscode(context);
          if (!context.mounted || _disposed || !await verifier.isAvailable()) {
            return;
          }
        }
        if (!context.mounted || _disposed) return;
        await _appLockFlow.setAppLockEnabled(context, settings, true);
      });

  /// 切换验证方式：统一经 [AppLockSettingsFlow] 先按当前方式验身再修改或清除密码。
  Future<void> setLockMethod(
    BuildContext context,
    AppVerificationMethod method,
  ) => _runLockAction(() async {
    final hasPasscode = ref.read(appPasscodeConfigProvider).hasPasscode;
    if (method == AppVerificationMethod.passcode) {
      if (hasPasscode) return;
      await _appLockFlow.switchToPasscode(context);
      return;
    }
    if (!AppPlatform.supportsDeviceAuth || !hasPasscode) return;
    await _appLockFlow.switchToSystem(context);
  });

  /// 调整离开应用后上锁时机：复用 [AppLockSettingsFlow.updateOptions]，
  /// 开启应用锁期间放宽保护时先验证当前身份。
  Future<void> setLockAfterLeaving(
    BuildContext context,
    AppLockAfterLeaving value,
  ) => _runLockAction(() async {
    final current = ref.read(appLockOptionsProvider);
    await _appLockFlow.updateOptions(
      context,
      settings,
      current.copyWith(afterLeaving: value),
    );
  });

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
    if (_disposed) return;
    ref.invalidate(todoReminderSystemStatusProvider);
    _emit(_state.copyWith(notifRequested: true));
  }

  /// 持久化引导完成态并返回结果。
  Future<OnboardingCompletionResult> finish(OnboardingPostAction action) async {
    await settings.setOnboardingRaw(
      OnboardingPreferences.markCompleted().encode(),
    );
    return OnboardingCompletionResult(postAction: action);
  }
}

final RegExp _kNonChatModelPattern = RegExp(
  r'(?:^|[-_/.])(?:embed|embedding|whisper|tts|dall-?e|moderation|rerank|'
  r'transcribe|speech|audio|realtime|imagen|sora|veo|babbage|davinci)(?:$|[-_/.])',
  caseSensitive: false,
);

bool _looksNonChatModelId(String id) => _kNonChatModelPattern.hasMatch(id);
