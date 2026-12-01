// 启动欢迎页与首次引导主页面壳。
//
// 仅做装配：承载背景、提示条避让、返回拦截、宽窗口居中、开场 ↔ 欢迎共享品牌
// 图形转场，以及各步骤区与底部固定操作栏；所有业务编排与设置写入均委托给
// [OnboardingController]。

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../app/theme/app_breakpoints.dart';
import '../../../app/theme/expressive_motion.dart';
import '../../../core/services/app_exit_service.dart';
import '../../../core/services/app_passcode/app_passcode_store.dart';
import '../../../core/services/app_platform.dart';
import '../../../core/services/settings_service.dart';
import '../../../l10n/app_localizations.dart';
import '../../ai/models/ai_preference_parts.dart';
import '../../ai/providers/ai_providers.dart';
import '../../app_lock/models/app_lock_options.dart';
import '../../app_lock/providers/app_lock_options_provider.dart';
import '../../app_surface/models/app_surface_enums.dart';
import '../../app_surface/widgets/app_page_background.dart';
import '../../diaries/providers/diary_create_prefs_provider.dart';
import '../../settings/controllers/app_update_controller.dart';
import '../../settings/providers/app_features_provider.dart';
import '../../widgets/expressive_loading_indicator.dart';
import '../../widgets/snack_bar_clearance.dart';
import '../../widgets/width_layout_builder.dart';
import '../controllers/onboarding_controller.dart';
import '../models/onboarding_state.dart';
import '../sections/onboarding_ai_step.dart';
import '../sections/onboarding_done_section.dart';
import '../sections/onboarding_features_step.dart';
import '../sections/onboarding_home_step.dart';
import '../sections/onboarding_legal_sheet.dart';
import '../sections/onboarding_look_step.dart';
import '../sections/onboarding_restore_sheet.dart';
import '../sections/onboarding_security_step.dart';
import '../sections/onboarding_terms_section.dart';
import '../sections/onboarding_welcome_section.dart';
import '../widgets/onboarding_brand_stage.dart';
import '../widgets/onboarding_common_widgets.dart';

/// 启动欢迎页与首次引导流程页。
class OnboardingPage extends ConsumerStatefulWidget {
  const OnboardingPage({
    super.key,
    required this.settings,
    required this.onCompleted,
    this.initialScreen = OnboardingScreen.splash,
    this.autoplaySplash = true,
  });

  final SettingsService settings;
  final ValueChanged<OnboardingCompletionResult> onCompleted;

  /// 测试与分镜预览可直接跳到指定阶段。
  final OnboardingScreen initialScreen;
  final bool autoplaySplash;

  @override
  ConsumerState<OnboardingPage> createState() => _OnboardingPageState();
}

class _OnboardingPageState extends ConsumerState<OnboardingPage>
    with SingleTickerProviderStateMixin {
  static const double _contentMaxWidth = 520;

  late final OnboardingController _controller = OnboardingController(
    ref: ref,
    settings: widget.settings,
    initialScreen: widget.initialScreen,
  )..addListener(_onControllerChanged);

  late final AnimationController _splashAnim = AnimationController(
    vsync: this,
    duration: ExpressiveMotion.onboardingSplashTimeline,
  );

  Timer? _autoAdvanceTimer;
  bool _splashStarted = false;

  @override
  void initState() {
    super.initState();
    unawaited(ref.read(appUpdateControllerProvider.notifier).loadPreferences());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_splashStarted) return;
    _splashStarted = true;
    final reduce = ExpressiveMotion.reduceMotion(context);
    if (_controller.state.screen != OnboardingScreen.splash) {
      _splashAnim.value = 1;
      return;
    }
    if (reduce) {
      _splashAnim.value = 1;
      if (widget.autoplaySplash) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _controller.enterWelcome();
        });
      }
      return;
    }
    _splashAnim.forward().whenComplete(() {
      if (!mounted || !widget.autoplaySplash) return;
      _autoAdvanceTimer = Timer(
        ExpressiveMotion.onboardingSplashAutoAdvance,
        () {
          if (mounted) _controller.enterWelcome();
        },
      );
    });
  }

  @override
  void dispose() {
    _autoAdvanceTimer?.cancel();
    _splashAnim.dispose();
    _controller
      ..removeListener(_onControllerChanged)
      ..dispose();
    super.dispose();
  }

  void _onControllerChanged() {
    if (mounted) setState(() {});
  }

  void _skipSplash() {
    _autoAdvanceTimer?.cancel();
    _splashAnim.value = 1;
    _controller.enterWelcome();
  }

  Future<void> _handleOpenRestore() async {
    final source = await showOnboardingRestoreSourceSheet(context);
    if (!mounted || source == null) return;
    _controller.goToTerms(restoreSource: source);
  }

  Future<void> _handleDecline() async {
    final confirmed = await showOnboardingDeclineDialog(context);
    if (!mounted || !confirmed) return;
    await ref.read(appExitActionProvider)();
  }

  Future<void> _complete(OnboardingPostAction action) async {
    final result = await _controller.finish(action);
    if (!mounted) return;
    widget.onCompleted(result);
  }

  bool get _canPopRoot =>
      _controller.state.screen == OnboardingScreen.splash ||
      _controller.state.screen == OnboardingScreen.welcome;

  void _handleSystemBack() {
    switch (_controller.state.screen) {
      case OnboardingScreen.splash:
      case OnboardingScreen.welcome:
        return;
      case OnboardingScreen.terms:
        _controller.backToWelcome();
      case OnboardingScreen.setup:
        _controller.prevSetupStep();
      case OnboardingScreen.done:
        if (_controller.state.isRestoreIntent) {
          _controller.goToTerms(restoreSource: _controller.state.restoreSource);
        } else {
          _controller.prevSetupStep();
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    final st = _controller.state;
    final aiPrefs = ref.watch(aiPreferencesProvider);
    final aiMemoryEnabled = aiPrefs.isModuleEnabled(AiModule.memory);
    final autoLocation = ref.watch(
      diaryCreatePrefsProvider.select((p) => p.autoLocation),
    );
    final autoUpdate = ref.watch(
      appUpdateControllerProvider.select((s) => s.preferences.autoCheck),
    );
    final passcodeConfig = ref.watch(appPasscodeConfigProvider);
    final lockMethod = passcodeConfig.hasPasscode
        ? AppVerificationMethod.passcode
        : (AppPlatform.supportsDeviceAuth
              ? AppVerificationMethod.system
              : AppVerificationMethod.passcode);
    final lockAfterLeaving = ref.watch(
      appLockOptionsProvider.select((o) => o.afterLeaving),
    );

    return ValueListenableBuilder<bool>(
      valueListenable: widget.settings.appLockEnabledNotifier,
      builder: (BuildContext context, bool appLockEnabled, Widget? child) {
        return PopScope(
          canPop: _canPopRoot,
          onPopInvokedWithResult: (bool didPop, Object? result) {
            if (!didPop) _handleSystemBack();
          },
          child: AppPageBackground(
            area: AppBackgroundArea.other,
            child: Builder(
              builder: (BuildContext context) {
                return SnackBarClearanceHost(
                  child: Scaffold(
                    backgroundColor: AppPageBackdrop.pageColorOf(context),
                    body: SafeArea(
                      child: WidthLayoutBuilder(
                        builder: (BuildContext context, double width) {
                          final isWide = AppBreakpoints.classOf(width).isWide;
                          final content = AnimatedSwitcher(
                            duration: ExpressiveMotion.duration(
                              context,
                              ExpressiveMotion.onboardingStepTransition,
                            ),
                            switchInCurve: ExpressiveMotion.effects,
                            switchOutCurve: ExpressiveMotion.exit,
                            child: _buildScreen(
                              context,
                              st: st,
                              aiMemoryEnabled: aiMemoryEnabled,
                              autoLocation: autoLocation,
                              autoUpdate: autoUpdate,
                              appLockEnabled: appLockEnabled,
                              lockMethod: lockMethod,
                              lockAfterLeaving: lockAfterLeaving,
                            ),
                          );
                          if (!isWide) return content;
                          return Center(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(
                                maxWidth: _contentMaxWidth,
                              ),
                              child: content,
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        );
      },
    );
  }

  Widget _buildScreen(
    BuildContext context, {
    required OnboardingDraftState st,
    required bool aiMemoryEnabled,
    required bool autoLocation,
    required bool autoUpdate,
    required bool appLockEnabled,
    required AppVerificationMethod lockMethod,
    required AppLockAfterLeaving lockAfterLeaving,
  }) {
    final l10n = context.l10n;
    switch (st.screen) {
      case OnboardingScreen.splash:
      case OnboardingScreen.welcome:
        return KeyedSubtree(
          key: const ValueKey<String>('onboarding_intro'),
          child: OnboardingIntroStage(
            isWelcome: st.screen == OnboardingScreen.welcome,
            splashAnimation: _splashAnim,
            splashSubtitle: l10n.onboardingSplashSubtitle,
            skipLabel: l10n.onboardingSkipSplash,
            onSkipSplash: _skipSplash,
            welcomeBuilder: (_) => OnboardingWelcomeSection(
              currentLocaleCode: widget.settings.appLocaleCode,
              onSelectLocale: (Locale locale) =>
                  unawaited(_controller.setLocale(locale)),
              onGetStarted: () => _controller.goToTerms(),
              onOpenRestore: () => unawaited(_handleOpenRestore()),
              topBrandSpacer: 118,
            ),
          ),
        );
      case OnboardingScreen.terms:
        return KeyedSubtree(
          key: const ValueKey<OnboardingScreen>(OnboardingScreen.terms),
          child: OnboardingTermsSection(
            restoreIntent: st.isRestoreIntent,
            agreed: st.agreed,
            shakeTick: st.shakeTick,
            showAgreeTip: st.showAgreeTip,
            onBack: _controller.backToWelcome,
            onToggleAgree: _controller.toggleAgreed,
            onOpenLegal: (OnboardingLegalDoc doc) =>
                unawaited(showOnboardingLegalSheet(context, doc: doc)),
            onAccept: _controller.acceptTerms,
            onDecline: () => unawaited(_handleDecline()),
          ),
        );
      case OnboardingScreen.setup:
        return KeyedSubtree(
          key: const ValueKey<OnboardingScreen>(OnboardingScreen.setup),
          child: _buildSetupShell(
            context,
            st: st,
            aiMemoryEnabled: aiMemoryEnabled,
            autoLocation: autoLocation,
            autoUpdate: autoUpdate,
            appLockEnabled: appLockEnabled,
            lockMethod: lockMethod,
            lockAfterLeaving: lockAfterLeaving,
          ),
        );
      case OnboardingScreen.done:
        final summary = buildOnboardingDoneSummary(
          l10n: l10n,
          state: st,
          themeMode: widget.settings.themeModeNotifier.value,
          seedColorValue: widget.settings.themeSeedColorValue,
          features: ref.watch(appFeaturesProvider),
          aiMemoryEnabled: aiMemoryEnabled,
          appLockEnabled: appLockEnabled,
          lockMethod: lockMethod,
        );
        return KeyedSubtree(
          key: const ValueKey<OnboardingScreen>(OnboardingScreen.done),
          child: OnboardingDoneSection(
            isRestoreFlow: st.isRestoreIntent,
            summary: summary,
            onPrimaryAction: () => unawaited(
              _complete(
                st.isRestoreIntent
                    ? st.restorePostAction
                    : OnboardingPostAction.writeFirstDiary,
              ),
            ),
            onGoHome: () => unawaited(_complete(OnboardingPostAction.none)),
          ),
        );
    }
  }

  Widget _buildSetupShell(
    BuildContext context, {
    required OnboardingDraftState st,
    required bool aiMemoryEnabled,
    required bool autoLocation,
    required bool autoUpdate,
    required bool appLockEnabled,
    required AppVerificationMethod lockMethod,
    required AppLockAfterLeaving lockAfterLeaving,
  }) {
    final l10n = context.l10n;
    final features = ref.watch(appFeaturesProvider);
    final steps = st.steps(aiEnabled: features.ai);
    final current = st.currentStep(aiEnabled: features.ai);
    final stepNo = st.stepIndex.clamp(0, steps.length - 1) + 1;
    final isLast = stepNo >= steps.length;
    final isAi = current == OnboardingSetupStep.ai;
    final isAiBusy = isAi && st.aiStatus == OnboardingAiStatus.testing;
    final nextLabel = switch (current) {
      OnboardingSetupStep.ai when isAiBusy => l10n.onboardingAiTesting,
      OnboardingSetupStep.ai
          when st.isAiConfigView && st.aiStatus == OnboardingAiStatus.ok =>
        l10n.onboardingAiSaveAndContinue,
      OnboardingSetupStep.ai when st.isAiConfigView =>
        l10n.onboardingAiTestAndContinue,
      _ => isLast ? l10n.onboardingFinishSetup : l10n.onboardingNextStep,
    };

    final Widget stepBody = switch (current) {
      OnboardingSetupStep.look => OnboardingLookStep(
        key: const ValueKey<OnboardingSetupStep>(OnboardingSetupStep.look),
        stepNumber: stepNo,
        themeMode: widget.settings.themeModeNotifier.value,
        seedColor: widget.settings.themeSeedColorNotifier.value,
        fontScale: widget.settings.fontScaleValue,
        layoutMode: st.layoutMode,
        onThemeModeChanged: (ThemeMode m) =>
            unawaited(_controller.setThemeMode(m)),
        onSeedColorChanged: (Color c) => unawaited(_controller.setSeedColor(c)),
        onFontScaleChanged: (double s) =>
            unawaited(_controller.setFontScale(s)),
      ),
      OnboardingSetupStep.home => OnboardingHomeStep(
        key: const ValueKey<OnboardingSetupStep>(OnboardingSetupStep.home),
        stepNumber: stepNo,
        cardPreset: st.cardPreset,
        layoutMode: st.layoutMode,
        navPreset: st.navPreset,
        features: features,
        onCardPresetChanged: (p) => unawaited(_controller.setCardPreset(p)),
        onLayoutModeChanged: (m) => unawaited(_controller.setLayoutMode(m)),
        onNavPresetChanged: (p) => unawaited(_controller.setNavPreset(p)),
      ),
      OnboardingSetupStep.features => OnboardingFeaturesStep(
        key: const ValueKey<OnboardingSetupStep>(OnboardingSetupStep.features),
        stepNumber: stepNo,
        features: features,
        aiMemoryEnabled: aiMemoryEnabled,
        navPreset: st.navPreset,
        onApplyPreset: (p) => unawaited(_controller.applyFeaturePreset(p)),
        onFeaturesChanged: (f) => unawaited(_controller.setFeatures(f)),
        onAiMemoryChanged: (v) => unawaited(_controller.setAiMemoryEnabled(v)),
      ),
      OnboardingSetupStep.ai => OnboardingAiStep(
        key: const ValueKey<OnboardingSetupStep>(OnboardingSetupStep.ai),
        stepNumber: stepNo,
        group: st.aiGroup,
        selectedPresetId: st.selectedAiPresetId,
        url: st.aiUrl,
        apiKey: st.aiKey,
        showKey: st.aiShowKey,
        status: st.aiStatus,
        errorText: st.aiError,
        loadedModelCount: st.aiLoadedModelCount,
        onGroupChanged: _controller.setAiGroup,
        onSelectPreset: _controller.selectAiPreset,
        onChangePreset: _controller.clearAiPreset,
        onUrlChanged: _controller.setAiUrl,
        onKeyChanged: _controller.setAiKey,
        onToggleShowKey: _controller.toggleAiShowKey,
        onTestConnection: () =>
            unawaited(_controller.testAiConnection(context)),
      ),
      OnboardingSetupStep.security => OnboardingSecurityStep(
        key: const ValueKey<OnboardingSetupStep>(OnboardingSetupStep.security),
        stepNumber: stepNo,
        appLockEnabled: appLockEnabled,
        lockMethod: lockMethod,
        lockAfterLeaving: lockAfterLeaving,
        autoLocationEnabled: autoLocation,
        autoUpdateEnabled: autoUpdate,
        showTodoNotificationCard:
            features.todos && AppPlatform.supportsBackgroundReminders,
        notifRequested: st.notifRequested,
        onAppLockChanged: (v) =>
            unawaited(_controller.setAppLockEnabled(context, v)),
        onLockMethodChanged: (m) =>
            unawaited(_controller.setLockMethod(context, m)),
        onLockAfterLeavingChanged: (d) =>
            unawaited(_controller.setLockAfterLeaving(context, d)),
        onAutoLocationChanged: (v) => unawaited(_controller.setAutoLocation(v)),
        onAutoUpdateChanged: (v) => unawaited(_controller.setAutoUpdate(v)),
        onRequestNotifications: () =>
            unawaited(_controller.requestTodoNotifications()),
      ),
    };

    return Column(
      children: <Widget>[
        SizedBox(
          height: 52,
          child: Stack(
            alignment: Alignment.center,
            children: <Widget>[
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: IconButton(
                    tooltip: l10n.commonBack,
                    onPressed: _controller.prevSetupStep,
                    icon: const FaIcon(FontAwesomeIcons.angleLeft, size: 18),
                  ),
                ),
              ),
              OnboardingProgressDots(
                count: steps.length,
                currentIndex: stepNo - 1,
                semanticLabel: l10n.onboardingProgressLabel,
              ),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: TextButton(
                    onPressed: _controller.skipSetup,
                    style: TextButton.styleFrom(
                      foregroundColor: Theme.of(
                        context,
                      ).colorScheme.onSurfaceVariant,
                    ),
                    child: Text(l10n.onboardingSkipSetup),
                  ),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: AnimatedSwitcher(
            duration: ExpressiveMotion.duration(
              context,
              ExpressiveMotion.medium,
            ),
            switchInCurve: ExpressiveMotion.effects,
            switchOutCurve: ExpressiveMotion.exit,
            child: stepBody,
          ),
        ),
        SnackBarClearanceArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
            child: Row(
              children: <Widget>[
                if (isAi) ...<Widget>[
                  Expanded(
                    flex: 10,
                    child: OnboardingTonalButton(
                      label: l10n.onboardingAiAddLater,
                      onPressed: isAiBusy
                          ? null
                          : () => unawaited(_controller.aiAddLater(context)),
                    ),
                  ),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  flex: 16,
                  child: OnboardingPrimaryButton(
                    label: nextLabel,
                    dimmed: isAi && !st.isAiConfigView,
                    leading: isAiBusy
                        ? const ExpressiveLoadingIndicator(size: 20)
                        : null,
                    trailing: isAiBusy
                        ? null
                        : const FaIcon(FontAwesomeIcons.arrowRight, size: 16),
                    onPressed: isAiBusy
                        ? null
                        : () => unawaited(_controller.nextSetupStep(context)),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
