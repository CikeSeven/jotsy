// 个性化第 3 步 · 功能：预设方案、底部导航实时预览与按需开关列表。
//
// - 开启「待办」后在其下方展开「专注计时」子开关；
// - 开启「AI 助手」后直接在其下方展开「记忆」子开关（默认关闭，不附多余下一步提示）；
// - 桌面端按 `AppPlatform.isDesktop` 隐藏「侧滑归档」。

import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../core/services/app_features.dart';
import '../../../core/services/app_platform.dart';
import '../../../l10n/app_localizations.dart';
import '../../home/models/home_bar_style/home_bar_presets.dart';
import '../../home/models/home_tab.dart';
import '../../settings/widgets/settings_reveal.dart';
import '../../widgets/expressive_button_group.dart';
import '../widgets/onboarding_common_widgets.dart';
import '../widgets/onboarding_home_preview.dart';

/// 功能步骤的三档预设。
enum OnboardingFeaturePreset { recommended, minimal, all }

/// 精简方案（与设计稿一致，保留核心日记本与日历）。
const AppFeatures kOnboardingMinimalFeatures = AppFeatures(
  calendar: true,
  todos: false,
  explore: false,
  notebooks: true,
  anniversaries: false,
  templates: false,
  timeCapsules: false,
  swipeArchive: true,
  comments: false,
  ai: false,
  mindMaps: false,
  todoFocus: false,
);

/// 全部开启方案。
const AppFeatures kOnboardingAllFeatures = AppFeatures(
  calendar: true,
  todos: true,
  explore: true,
  notebooks: true,
  anniversaries: true,
  templates: true,
  timeCapsules: true,
  swipeArchive: true,
  comments: true,
  ai: true,
  mindMaps: true,
  todoFocus: true,
);

/// 统计当前可见且已开启的功能项数（隐藏的子开关与桌面端侧滑归档不计入）。
int countOnboardingEnabledFeatures(
  AppFeatures features, {
  required bool aiMemoryEnabled,
}) {
  final flags = <bool>[
    features.calendar,
    features.todos,
    features.todos && features.todoFocus,
    features.explore,
    features.notebooks,
    features.templates,
    features.timeCapsules,
    features.mindMaps,
    features.anniversaries,
    features.comments,
    features.ai,
    features.ai && aiMemoryEnabled,
    if (!AppPlatform.isDesktop) features.swipeArchive,
  ];
  return flags.where((bool v) => v).length;
}

/// 判断当前开关组合是否精确匹配某套预设（忽略父级关闭时隐藏子开关的差异）。
OnboardingFeaturePreset? matchOnboardingFeaturePreset(
  AppFeatures features, {
  required bool aiMemoryEnabled,
}) {
  bool matches(AppFeatures target, bool targetMemory) {
    final swipeEqual =
        AppPlatform.isDesktop || features.swipeArchive == target.swipeArchive;
    final focusEqual =
        (!features.todos && !target.todos) ||
        features.todoFocus == target.todoFocus;
    final memoryEqual =
        (!features.ai && !target.ai) || aiMemoryEnabled == targetMemory;
    return features.calendar == target.calendar &&
        features.todos == target.todos &&
        features.explore == target.explore &&
        features.notebooks == target.notebooks &&
        features.anniversaries == target.anniversaries &&
        features.templates == target.templates &&
        features.timeCapsules == target.timeCapsules &&
        features.comments == target.comments &&
        features.ai == target.ai &&
        features.mindMaps == target.mindMaps &&
        swipeEqual &&
        focusEqual &&
        memoryEqual;
  }

  if (matches(AppFeatures.defaults, false)) {
    return OnboardingFeaturePreset.recommended;
  }
  if (matches(kOnboardingMinimalFeatures, false)) {
    return OnboardingFeaturePreset.minimal;
  }
  if (matches(kOnboardingAllFeatures, true)) {
    return OnboardingFeaturePreset.all;
  }
  return null;
}

/// 第 3 步 · 功能。
class OnboardingFeaturesStep extends StatelessWidget {
  const OnboardingFeaturesStep({
    super.key,
    required this.stepNumber,
    required this.features,
    required this.aiMemoryEnabled,
    required this.navPreset,
    required this.onApplyPreset,
    required this.onFeaturesChanged,
    required this.onAiMemoryChanged,
  });

  final int stepNumber;
  final AppFeatures features;
  final bool aiMemoryEnabled;
  final HomeBarPreset navPreset;
  final ValueChanged<OnboardingFeaturePreset> onApplyPreset;
  final ValueChanged<AppFeatures> onFeaturesChanged;
  final ValueChanged<bool> onAiMemoryChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final matched = matchOnboardingFeaturePreset(
      features,
      aiMemoryEnabled: aiMemoryEnabled,
    );
    final enabledCount = countOnboardingEnabledFeatures(
      features,
      aiMemoryEnabled: aiMemoryEnabled,
    );
    final countText = matched == null
        ? l10n.onboardingFeaturesCustomNote(enabledCount)
        : l10n.onboardingFeaturesEnabledCount(enabledCount);

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 12, 24, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          OnboardingEyebrow(
            l10n.onboardingStepLabel(
              stepNumber,
              l10n.onboardingStepFeaturesName,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            l10n.onboardingFeaturesTitle,
            style: theme.textTheme.headlineMedium?.copyWith(
              fontSize: 28,
              height: 1.2,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            l10n.onboardingFeaturesSubtitle,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontSize: 14.5,
              height: 1.55,
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 20),
          ExpressiveButtonGroup<OnboardingFeaturePreset>(
            minSegmentWidth: 92,
            allowEmpty: true,
            selected: matched == null
                ? const <OnboardingFeaturePreset>{}
                : <OnboardingFeaturePreset>{matched},
            onSelectionChanged: (Set<OnboardingFeaturePreset> next) {
              final value = next.firstOrNull;
              if (value != null) onApplyPreset(value);
            },
            segments: <ButtonSegment<OnboardingFeaturePreset>>[
              ButtonSegment<OnboardingFeaturePreset>(
                value: OnboardingFeaturePreset.recommended,
                label: Text(l10n.onboardingPresetRecommended),
              ),
              ButtonSegment<OnboardingFeaturePreset>(
                value: OnboardingFeaturePreset.minimal,
                label: Text(l10n.onboardingPresetMinimal),
              ),
              ButtonSegment<OnboardingFeaturePreset>(
                value: OnboardingFeaturePreset.all,
                label: Text(l10n.onboardingPresetAll),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Center(
            child: Text(
              countText,
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(height: 12),
          OnboardingNavBarPreview(
            navPreset: navPreset,
            features: features,
            showBackdropCards: false,
          ),
          OnboardingSectionLabel(l10n.settingsFeaturesPagesGroup),
          OnboardingCard(
            child: Column(
              children: <Widget>[
                _FeatureSwitchRow(
                  icon: HomeTab.calendar.icon,
                  title: l10n.navCalendar,
                  subtitle: l10n.settingsFeaturesCalendarSubtitle,
                  value: features.calendar,
                  onChanged: (bool v) =>
                      onFeaturesChanged(features.copyWith(calendar: v)),
                ),
                const OnboardingRowDivider(),
                _FeatureSwitchRow(
                  icon: HomeTab.todos.icon,
                  title: l10n.navTodos,
                  subtitle: l10n.settingsFeaturesTodosSubtitle,
                  value: features.todos,
                  onChanged: (bool v) =>
                      onFeaturesChanged(features.copyWith(todos: v)),
                ),
                SettingsReveal(
                  visible: features.todos,
                  child: _NestedFeatureSwitchRow(
                    icon: FontAwesomeIcons.stopwatch,
                    title: l10n.settingsFeaturesTodoFocus,
                    subtitle: l10n.settingsFeaturesTodoFocusSubtitle,
                    value: features.todoFocus,
                    onChanged: (bool v) =>
                        onFeaturesChanged(features.copyWith(todoFocus: v)),
                  ),
                ),
                const OnboardingRowDivider(),
                _FeatureSwitchRow(
                  icon: HomeTab.explore.icon,
                  title: l10n.navExplore,
                  subtitle: l10n.settingsFeaturesExploreSubtitle,
                  value: features.explore,
                  onChanged: (bool v) =>
                      onFeaturesChanged(features.copyWith(explore: v)),
                ),
              ],
            ),
          ),
          OnboardingSectionLabel(l10n.settingsFeaturesFeaturesGroup),
          OnboardingCard(
            child: Column(
              children: <Widget>[
                _FeatureSwitchRow(
                  icon: FontAwesomeIcons.book,
                  title: l10n.notebookTitle,
                  subtitle: l10n.settingsFeaturesNotebooksSubtitle,
                  value: features.notebooks,
                  onChanged: (bool v) =>
                      onFeaturesChanged(features.copyWith(notebooks: v)),
                ),
                const OnboardingRowDivider(),
                _FeatureSwitchRow(
                  icon: FontAwesomeIcons.layerGroup,
                  title: l10n.settingsFeaturesTemplates,
                  subtitle: l10n.settingsFeaturesTemplatesSubtitle,
                  value: features.templates,
                  onChanged: (bool v) =>
                      onFeaturesChanged(features.copyWith(templates: v)),
                ),
                const OnboardingRowDivider(),
                _FeatureSwitchRow(
                  icon: FontAwesomeIcons.hourglassHalf,
                  title: l10n.settingsFeaturesTimeCapsules,
                  subtitle: l10n.settingsFeaturesTimeCapsulesSubtitle,
                  value: features.timeCapsules,
                  onChanged: (bool v) =>
                      onFeaturesChanged(features.copyWith(timeCapsules: v)),
                ),
                const OnboardingRowDivider(),
                _FeatureSwitchRow(
                  icon: FontAwesomeIcons.diagramProject,
                  title: l10n.settingsFeaturesMindMaps,
                  subtitle: l10n.settingsFeaturesMindMapsSubtitle,
                  value: features.mindMaps,
                  onChanged: (bool v) =>
                      onFeaturesChanged(features.copyWith(mindMaps: v)),
                ),
                const OnboardingRowDivider(),
                _FeatureSwitchRow(
                  icon: FontAwesomeIcons.solidHeart,
                  title: l10n.settingsFeaturesAnniversaries,
                  subtitle: l10n.settingsFeaturesAnniversariesSubtitle,
                  value: features.anniversaries,
                  onChanged: (bool v) => onFeaturesChanged(
                    features.copyWith(
                      anniversaries: v,
                      // 纪念日标在日历上；用户主动开启纪念日时顺带保证日历可见。
                      calendar: v ? true : features.calendar,
                    ),
                  ),
                ),
                const OnboardingRowDivider(),
                _FeatureSwitchRow(
                  icon: FontAwesomeIcons.commentDots,
                  title: l10n.settingsFeaturesComments,
                  subtitle: l10n.settingsFeaturesCommentsSubtitle,
                  value: features.comments,
                  onChanged: (bool v) =>
                      onFeaturesChanged(features.copyWith(comments: v)),
                ),
                const OnboardingRowDivider(),
                _FeatureSwitchRow(
                  icon: FontAwesomeIcons.wandMagicSparkles,
                  title: l10n.settingsFeaturesAi,
                  subtitle: l10n.settingsFeaturesAiSubtitle,
                  value: features.ai,
                  onChanged: (bool v) =>
                      onFeaturesChanged(features.copyWith(ai: v)),
                ),
                SettingsReveal(
                  visible: features.ai,
                  child: _NestedFeatureSwitchRow(
                    icon: FontAwesomeIcons.brain,
                    title: l10n.aiModuleMemory,
                    subtitle: l10n.onboardingAiMemoryDesc,
                    value: aiMemoryEnabled,
                    onChanged: onAiMemoryChanged,
                  ),
                ),
                if (!AppPlatform.isDesktop) ...<Widget>[
                  const OnboardingRowDivider(),
                  _FeatureSwitchRow(
                    icon: FontAwesomeIcons.boxArchive,
                    title: l10n.settingsFeaturesSwipeArchive,
                    subtitle: l10n.settingsFeaturesSwipeArchiveSubtitle,
                    value: features.swipeArchive,
                    onChanged: (bool v) =>
                        onFeaturesChanged(features.copyWith(swipeArchive: v)),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _FeatureSwitchRow extends StatelessWidget {
  const _FeatureSwitchRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final FaIconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return InkWell(
      onTap: () => onChanged(!value),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: <Widget>[
            OnboardingIconTile(icon: icon, active: value),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    title,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontSize: 12.5,
                      height: 1.45,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Switch(value: value, onChanged: onChanged),
          ],
        ),
      ),
    );
  }
}

class _NestedFeatureSwitchRow extends StatelessWidget {
  const _NestedFeatureSwitchRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final FaIconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return InkWell(
      onTap: () => onChanged(!value),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(70, 4, 16, 14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: <Widget>[
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      FaIcon(icon, size: 14, color: scheme.onSurface),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          title,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontSize: 12.5,
                      height: 1.45,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Switch(value: value, onChanged: onChanged),
          ],
        ),
      ),
    );
  }
}
