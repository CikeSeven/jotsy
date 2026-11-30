// 启动欢迎页与首次引导流程的状态与动作模型。
//
// 仅承载不可变值对象与枚举，不耦合页面布局与外部服务调用。

import 'package:flutter/foundation.dart';

import '../../../core/services/ai/ai_provider_presets.dart';
import '../../../core/services/app_passcode/app_passcode_config.dart';
import '../../app_lock/models/app_lock_options.dart';
import '../../diaries/models/diary_card_style/diary_card_style_presets.dart';
import '../../diaries/sections/diary_head_section.dart';
import '../../home/models/home_bar_style/home_bar_presets.dart';

/// 引导流程的一级阶段。
enum OnboardingScreen { splash, welcome, terms, setup, done }

/// 个性化配置的步骤身份（开启 AI 助手时在 [features] 后插入 [ai]）。
enum OnboardingSetupStep { look, home, features, ai, security }

/// 欢迎页“已有日记？从备份恢复”选择的恢复来源。
enum OnboardingRestoreSource { backupFile, cloud, lanSync, otherApp }

/// 协议页可展开查看的法律文档类型。
enum OnboardingLegalDoc { terms, privacy }

/// AI 服务商连接测试状态。
enum OnboardingAiStatus { idle, testing, ok, fail }

/// 引导结束后进入首页时要紧接着执行的一次性后续动作。
enum OnboardingPostAction {
  none,
  writeFirstDiary,
  restoreBackupFile,
  restoreCloud,
  restoreLanSync,
  restoreOtherApp,
}

/// 引导页完成时交回应用根部的回调载荷。
@immutable
class OnboardingCompletionResult {
  const OnboardingCompletionResult({
    this.postAction = OnboardingPostAction.none,
  });

  final OnboardingPostAction postAction;
}

/// 引导页预设字号档位（对应 SettingsService 的 fontScale 区间 0.85–1.25）。
enum OnboardingFontSizePreset {
  small(0.90),
  standard(1.00),
  large(1.15);

  const OnboardingFontSizePreset(this.scale);

  final double scale;

  static OnboardingFontSizePreset nearest(double scale) {
    if (scale <= 0.94) return small;
    if (scale >= 1.08) return large;
    return standard;
  }
}

/// 引导页内存草稿状态（与 SettingsService 同步落盘的设置共同构成完整画面）。
@immutable
class OnboardingDraftState {
  const OnboardingDraftState({
    this.screen = OnboardingScreen.splash,
    this.stepIndex = 0,
    this.direction = 1,
    this.restoreSource,
    this.agreed = false,
    this.shakeTick = 0,
    this.showAgreeTip = false,
    this.cardPreset = DiaryCardPresetId.classic,
    this.layoutMode = DiaryLayoutMode.waterfall,
    this.navPreset = HomeBarPreset.glass,
    this.aiGroup = AiPresetGroup.china,
    this.selectedAiPresetId,
    this.aiUrl = '',
    this.aiKey = '',
    this.aiShowKey = false,
    this.aiStatus = OnboardingAiStatus.idle,
    this.aiError = '',
    this.aiLoadedModelCount = 0,
    this.savedAiProviderName,
    this.lockMethod = AppVerificationMethod.system,
    this.lockAfterLeaving = AppLockAfterLeaving.never,
    this.notifRequested = false,
  });

  final OnboardingScreen screen;
  final int stepIndex;

  /// 转场方向：1 为前进（左推），-1 为返回（右推）。
  final int direction;

  /// 非空表示用户从“已有日记？从备份恢复”进入，同意协议后跳过个性化。
  final OnboardingRestoreSource? restoreSource;

  final bool agreed;
  final int shakeTick;
  final bool showAgreeTip;

  final DiaryCardPresetId cardPreset;
  final DiaryLayoutMode layoutMode;
  final HomeBarPreset navPreset;

  final AiPresetGroup aiGroup;
  final String? selectedAiPresetId;
  final String aiUrl;
  final String aiKey;
  final bool aiShowKey;
  final OnboardingAiStatus aiStatus;
  final String aiError;
  final int aiLoadedModelCount;
  final String? savedAiProviderName;

  final AppVerificationMethod lockMethod;
  final AppLockAfterLeaving lockAfterLeaving;
  final bool notifRequested;

  bool get isRestoreIntent => restoreSource != null;

  bool get isAiConfigView => selectedAiPresetId != null;

  /// 根据是否开启 AI 助手算出当前个性化步骤列表。
  List<OnboardingSetupStep> steps({required bool aiEnabled}) => aiEnabled
      ? const <OnboardingSetupStep>[
          OnboardingSetupStep.look,
          OnboardingSetupStep.home,
          OnboardingSetupStep.features,
          OnboardingSetupStep.ai,
          OnboardingSetupStep.security,
        ]
      : const <OnboardingSetupStep>[
          OnboardingSetupStep.look,
          OnboardingSetupStep.home,
          OnboardingSetupStep.features,
          OnboardingSetupStep.security,
        ];

  OnboardingSetupStep currentStep({required bool aiEnabled}) {
    final list = steps(aiEnabled: aiEnabled);
    final idx = stepIndex.clamp(0, list.length - 1);
    return list[idx];
  }

  OnboardingPostAction get restorePostAction => switch (restoreSource) {
    OnboardingRestoreSource.backupFile =>
      OnboardingPostAction.restoreBackupFile,
    OnboardingRestoreSource.cloud => OnboardingPostAction.restoreCloud,
    OnboardingRestoreSource.lanSync => OnboardingPostAction.restoreLanSync,
    OnboardingRestoreSource.otherApp => OnboardingPostAction.restoreOtherApp,
    null => OnboardingPostAction.none,
  };

  OnboardingDraftState copyWith({
    OnboardingScreen? screen,
    int? stepIndex,
    int? direction,
    OnboardingRestoreSource? restoreSource,
    bool clearRestoreSource = false,
    bool? agreed,
    int? shakeTick,
    bool? showAgreeTip,
    DiaryCardPresetId? cardPreset,
    DiaryLayoutMode? layoutMode,
    HomeBarPreset? navPreset,
    AiPresetGroup? aiGroup,
    String? selectedAiPresetId,
    bool clearSelectedAiPreset = false,
    String? aiUrl,
    String? aiKey,
    bool? aiShowKey,
    OnboardingAiStatus? aiStatus,
    String? aiError,
    int? aiLoadedModelCount,
    String? savedAiProviderName,
    bool clearSavedAiProvider = false,
    AppVerificationMethod? lockMethod,
    AppLockAfterLeaving? lockAfterLeaving,
    bool? notifRequested,
  }) {
    return OnboardingDraftState(
      screen: screen ?? this.screen,
      stepIndex: stepIndex ?? this.stepIndex,
      direction: direction ?? this.direction,
      restoreSource: clearRestoreSource
          ? null
          : (restoreSource ?? this.restoreSource),
      agreed: agreed ?? this.agreed,
      shakeTick: shakeTick ?? this.shakeTick,
      showAgreeTip: showAgreeTip ?? this.showAgreeTip,
      cardPreset: cardPreset ?? this.cardPreset,
      layoutMode: layoutMode ?? this.layoutMode,
      navPreset: navPreset ?? this.navPreset,
      aiGroup: aiGroup ?? this.aiGroup,
      selectedAiPresetId: clearSelectedAiPreset
          ? null
          : (selectedAiPresetId ?? this.selectedAiPresetId),
      aiUrl: aiUrl ?? this.aiUrl,
      aiKey: aiKey ?? this.aiKey,
      aiShowKey: aiShowKey ?? this.aiShowKey,
      aiStatus: aiStatus ?? this.aiStatus,
      aiError: aiError ?? this.aiError,
      aiLoadedModelCount: aiLoadedModelCount ?? this.aiLoadedModelCount,
      savedAiProviderName: clearSavedAiProvider
          ? null
          : (savedAiProviderName ?? this.savedAiProviderName),
      lockMethod: lockMethod ?? this.lockMethod,
      lockAfterLeaving: lockAfterLeaving ?? this.lockAfterLeaving,
      notifRequested: notifRequested ?? this.notifRequested,
    );
  }
}
