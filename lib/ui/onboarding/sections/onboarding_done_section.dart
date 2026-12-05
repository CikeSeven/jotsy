// 引导完成页：普通完成（配置摘要 + 写第一篇 / 去首页）与恢复完成（开始恢复 / 去首页）。

import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../core/services/app_features.dart';
import '../../../core/services/app_passcode/app_passcode_config.dart';
import '../../../core/services/app_platform.dart';
import '../../../l10n/app_localizations.dart';
import '../../diaries/sections/diary_head_section.dart';
import '../../settings/sections/diary_card_style/diary_card_style_labels.dart';
import '../../widgets/color_palette_families.dart';
import '../../widgets/snack_bar_clearance.dart';
import '../models/onboarding_state.dart';
import '../widgets/onboarding_common_widgets.dart';
import '../widgets/onboarding_shapes.dart';
import 'onboarding_features_step.dart';
import 'onboarding_look_step.dart';

/// 按当前设置拼出完成页的配置摘要。
OnboardingDoneSummary buildOnboardingDoneSummary({
  required AppLocalizations l10n,
  required OnboardingDraftState state,
  required ThemeMode themeMode,
  required int seedColorValue,
  required AppFeatures features,
  required bool aiMemoryEnabled,
  required bool appLockEnabled,
  required AppVerificationMethod lockMethod,
}) {
  final seedSelection = resolveColorPaletteSelection(
    initialColor: seedColorValue,
    fallbackFamilyIndex: 6,
    fallbackColorIndex: 5,
    preserveUnknownColor: false,
    families: kThemeColorPaletteFamilies,
  );
  final colorName = onboardingThemeFamilyLabel(l10n, seedSelection.familyIndex);
  final modeName = switch (themeMode) {
    ThemeMode.system => l10n.autoT0046,
    ThemeMode.light => l10n.autoT0047,
    ThemeMode.dark => l10n.autoT0048,
  };
  final layoutName = switch (state.layoutMode) {
    DiaryLayoutMode.list => l10n.onboardingLayoutSingle,
    DiaryLayoutMode.waterfall => l10n.onboardingLayoutWaterfall,
    DiaryLayoutMode.timeline => l10n.onboardingLayoutTimelineTitle,
  };
  final cardName = diaryCardPresetName(l10n, state.cardPreset);
  final enabledCount = countOnboardingEnabledFeatures(
    features,
    aiMemoryEnabled: aiMemoryEnabled,
  );
  final methodLabel =
      lockMethod == AppVerificationMethod.passcode ||
          !AppPlatform.supportsDeviceAuth
      ? l10n.appLockMethodPasscode
      : l10n.appLockMethodSystem;
  final lockText = appLockEnabled
      ? l10n.onboardingSummaryLockOn(methodLabel)
      : l10n.onboardingSummaryLockOff;
  final aiBase = state.savedAiProviderName ?? l10n.onboardingAiAddLater;
  final aiText = !features.ai
      ? null
      : (aiMemoryEnabled
            ? '$aiBase · ${l10n.onboardingSummaryMemoryOn}'
            : aiBase);

  return OnboardingDoneSummary(
    themeText: '$colorName · $modeName',
    homeText: '$cardName · $layoutName',
    featuresText: l10n.onboardingSummaryFeatures(enabledCount),
    lockText: lockText,
    aiText: aiText,
  );
}

/// 完成页配置摘要文本载体。
class OnboardingDoneSummary {
  const OnboardingDoneSummary({
    required this.themeText,
    required this.homeText,
    required this.featuresText,
    required this.lockText,
    this.aiText,
  });

  final String themeText;
  final String homeText;
  final String featuresText;
  final String lockText;
  final String? aiText;
}

/// 引导完成页内容区。
class OnboardingDoneSection extends StatelessWidget {
  const OnboardingDoneSection({
    super.key,
    required this.isRestoreFlow,
    required this.summary,
    required this.onPrimaryAction,
    required this.onGoHome,
  });

  final bool isRestoreFlow;
  final OnboardingDoneSummary summary;
  final VoidCallback onPrimaryAction;
  final VoidCallback onGoHome;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Column(
      children: <Widget>[
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 56, 24, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: <Widget>[
                const OnboardingCelebrationBadge(),
                const SizedBox(height: 24),
                Text(
                  isRestoreFlow
                      ? l10n.onboardingDoneRestoreTitle
                      : l10n.onboardingDoneTitle,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.headlineMedium?.copyWith(
                    fontSize: 30,
                    height: 1.24,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  isRestoreFlow
                      ? l10n.onboardingDoneRestoreSubtitle
                      : l10n.onboardingDoneSubtitle,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontSize: 14.5,
                    height: 1.55,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                if (!isRestoreFlow) ...<Widget>[
                  const SizedBox(height: 24),
                  OnboardingCard(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Column(
                      children: <Widget>[
                        _SummaryRow(
                          label: l10n.onboardingStepLookName,
                          value: summary.themeText,
                          leadingSwatch: scheme.primary,
                        ),
                        _SummaryRow(
                          label: l10n.onboardingStepHomeName,
                          value: summary.homeText,
                        ),
                        _SummaryRow(
                          label: l10n.onboardingStepFeaturesName,
                          value: summary.featuresText,
                        ),
                        _SummaryRow(
                          label: l10n.onboardingSecurityLockGroup,
                          value: summary.lockText,
                        ),
                        if (summary.aiText != null)
                          _SummaryRow(
                            label: l10n.settingsFeaturesAi,
                            value: summary.aiText!,
                          ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        SnackBarClearanceArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                OnboardingPrimaryButton(
                  label: isRestoreFlow
                      ? l10n.onboardingDoneStartRestore
                      : l10n.onboardingDoneWriteFirst,
                  leading: FaIcon(
                    isRestoreFlow
                        ? FontAwesomeIcons.clockRotateLeft
                        : FontAwesomeIcons.penNib,
                    size: 16,
                  ),
                  onPressed: onPrimaryAction,
                ),
                const SizedBox(height: 6),
                TextButton(
                  onPressed: onGoHome,
                  style: TextButton.styleFrom(
                    minimumSize: const Size(0, 44),
                    foregroundColor: scheme.primary,
                    textStyle: theme.textTheme.labelLarge?.copyWith(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  child: Text(l10n.onboardingDoneGoHome),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _SummaryRow extends StatelessWidget {
  const _SummaryRow({
    required this.label,
    required this.value,
    this.leadingSwatch,
  });

  final String label;
  final String value;
  final Color? leadingSwatch;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Flexible(
            flex: 2,
            child: Text(
              label,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            flex: 3,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: <Widget>[
                if (leadingSwatch != null) ...<Widget>[
                  Container(
                    width: 12,
                    height: 12,
                    decoration: BoxDecoration(
                      color: leadingSwatch,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                Flexible(
                  child: Text(
                    value,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.end,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
