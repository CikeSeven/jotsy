// 个性化第 2 步 · 首页：日记卡片样式（经典 / 杂志 / 极简 / 便签）、列表布局与导航栏样式。

import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../app/theme/expressive_motion.dart';
import '../../../core/services/app_features.dart';
import '../../../l10n/app_localizations.dart';
import '../../diaries/models/diary_card_style/diary_card_style_presets.dart';
import '../../diaries/sections/diary_head_section.dart';
import '../../home/models/home_bar_style/home_bar_presets.dart';
import '../../settings/sections/diary_card_style/diary_card_style_labels.dart';
import '../../settings/sections/home_bar_style/home_bar_style_labels.dart';
import '../../widgets/expressive_button_group.dart';
import '../widgets/onboarding_common_widgets.dart';
import '../widgets/onboarding_home_preview.dart';

/// 第 2 步 · 首页。
class OnboardingHomeStep extends StatelessWidget {
  const OnboardingHomeStep({
    super.key,
    required this.stepNumber,
    required this.cardPreset,
    required this.layoutMode,
    required this.navPreset,
    required this.features,
    required this.onCardPresetChanged,
    required this.onLayoutModeChanged,
    required this.onNavPresetChanged,
  });

  static const List<DiaryCardPresetId> _featuredCardPresets =
      <DiaryCardPresetId>[
        DiaryCardPresetId.classic,
        DiaryCardPresetId.magazine,
        DiaryCardPresetId.minimal,
        DiaryCardPresetId.sticky,
      ];

  static const List<HomeBarPreset> _featuredNavPresets = <HomeBarPreset>[
    HomeBarPreset.glass,
    HomeBarPreset.tinted,
    HomeBarPreset.compact,
  ];

  final int stepNumber;
  final DiaryCardPresetId cardPreset;
  final DiaryLayoutMode layoutMode;
  final HomeBarPreset navPreset;
  final AppFeatures features;
  final ValueChanged<DiaryCardPresetId> onCardPresetChanged;
  final ValueChanged<DiaryLayoutMode> onLayoutModeChanged;
  final ValueChanged<HomeBarPreset> onNavPresetChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 12, 24, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          OnboardingEyebrow(
            l10n.onboardingStepLabel(stepNumber, l10n.onboardingStepHomeName),
          ),
          const SizedBox(height: 8),
          Text(
            l10n.onboardingHomeTitle,
            style: theme.textTheme.headlineMedium?.copyWith(
              fontSize: 28,
              height: 1.2,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            l10n.onboardingHomeSubtitle,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontSize: 14.5,
              height: 1.55,
              color: scheme.onSurfaceVariant,
            ),
          ),
          OnboardingSectionLabel(l10n.diaryCardStyleTitle),
          // 两行两列按真实文字高度自适应（IntrinsicHeight 同行等高），避免
          // 较大字号或俄/英双行副标题在固定高度网格里溢出。
          for (
            var row = 0;
            row < _featuredCardPresets.length;
            row += 2
          ) ...<Widget>[
            if (row > 0) const SizedBox(height: 12),
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  for (var col = 0; col < 2; col += 1) ...<Widget>[
                    if (col > 0) const SizedBox(width: 12),
                    Expanded(
                      child: _OptionCard(
                        selected: cardPreset == _featuredCardPresets[row + col],
                        title: diaryCardPresetName(
                          l10n,
                          _featuredCardPresets[row + col],
                        ),
                        subtitle: diaryCardPresetDescription(
                          l10n,
                          _featuredCardPresets[row + col],
                        ),
                        previewHeight: 84,
                        preview: OnboardingCardStylePreview(
                          preset: _featuredCardPresets[row + col],
                        ),
                        onTap: () => onCardPresetChanged(
                          _featuredCardPresets[row + col],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
          const SizedBox(height: 10),
          Text(
            l10n.onboardingCardStyleMoreHint,
            style: theme.textTheme.bodySmall?.copyWith(
              height: 1.5,
              color: scheme.onSurfaceVariant,
            ),
          ),
          OnboardingSectionLabel(l10n.onboardingLayoutLabel),
          Row(
            children: <Widget>[
              Expanded(
                child: _OptionCard(
                  selected: layoutMode == DiaryLayoutMode.list,
                  title: l10n.onboardingLayoutSingle,
                  previewHeight: 72,
                  preview: const _LayoutPreview(mode: DiaryLayoutMode.list),
                  onTap: () => onLayoutModeChanged(DiaryLayoutMode.list),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _OptionCard(
                  selected: layoutMode == DiaryLayoutMode.waterfall,
                  title: l10n.onboardingLayoutWaterfall,
                  previewHeight: 72,
                  preview: const _LayoutPreview(
                    mode: DiaryLayoutMode.waterfall,
                  ),
                  onTap: () => onLayoutModeChanged(DiaryLayoutMode.waterfall),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _OptionCard(
                  selected: layoutMode == DiaryLayoutMode.timeline,
                  title: l10n.onboardingLayoutTimelineTitle,
                  previewHeight: 72,
                  preview: const _LayoutPreview(mode: DiaryLayoutMode.timeline),
                  onTap: () => onLayoutModeChanged(DiaryLayoutMode.timeline),
                ),
              ),
            ],
          ),
          OnboardingSectionLabel(l10n.onboardingNavStyleLabel),
          ExpressiveButtonGroup<HomeBarPreset>(
            minSegmentWidth: 92,
            selected: <HomeBarPreset>{navPreset},
            onSelectionChanged: (Set<HomeBarPreset> next) {
              final value = next.firstOrNull;
              if (value != null) onNavPresetChanged(value);
            },
            segments: <ButtonSegment<HomeBarPreset>>[
              for (final preset in _featuredNavPresets)
                ButtonSegment<HomeBarPreset>(
                  value: preset,
                  label: Text(homeBarPresetName(l10n, preset)),
                ),
            ],
          ),
          const SizedBox(height: 12),
          OnboardingNavBarPreview(navPreset: navPreset, features: features),
        ],
      ),
    );
  }
}

class _OptionCard extends StatelessWidget {
  const _OptionCard({
    required this.selected,
    required this.title,
    this.subtitle,
    required this.previewHeight,
    required this.preview,
    required this.onTap,
  });

  final bool selected;
  final String title;
  final String? subtitle;
  final double previewHeight;
  final Widget preview;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final duration = ExpressiveMotion.duration(
      context,
      ExpressiveMotion.medium,
    );
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: AnimatedContainer(
            duration: duration,
            curve: ExpressiveMotion.effects,
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: selected
                    ? scheme.primary
                    : scheme.outlineVariant.withValues(alpha: 0.5),
                width: selected ? 2 : 0.8,
              ),
            ),
            child: Stack(
              children: <Widget>[
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Container(
                      height: previewHeight,
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: scheme.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: preview,
                    ),
                    const SizedBox(height: 10),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (subtitle != null) ...<Widget>[
                      const SizedBox(height: 2),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Text(
                          subtitle!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontSize: 11.5,
                            height: 1.35,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                if (selected)
                  Positioned(
                    top: 4,
                    right: 4,
                    child: Container(
                      width: 22,
                      height: 22,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: scheme.primary,
                        shape: BoxShape.circle,
                      ),
                      child: FaIcon(
                        FontAwesomeIcons.check,
                        size: 11,
                        color: scheme.onPrimary,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _LayoutPreview extends StatelessWidget {
  const _LayoutPreview({required this.mode});

  final DiaryLayoutMode mode;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final boxColor = theme.brightness == Brightness.dark
        ? scheme.surfaceContainerLow
        : scheme.surfaceContainerLowest;
    final border = scheme.outlineVariant.withValues(alpha: 0.5);

    Widget block(double h) => Container(
      height: h,
      decoration: BoxDecoration(
        color: boxColor,
        borderRadius: BorderRadius.circular(5),
        border: Border.all(color: border, width: 0.8),
      ),
    );

    if (mode == DiaryLayoutMode.timeline) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: Row(
          children: <Widget>[
            SizedBox(
              width: 12,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: scheme.primary,
                      shape: BoxShape.circle,
                    ),
                  ),
                  Container(
                    width: 1.5,
                    height: 14,
                    color: scheme.primary.withValues(alpha: 0.45),
                  ),
                  Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: scheme.tertiary,
                      shape: BoxShape.circle,
                    ),
                  ),
                  Container(
                    width: 1.5,
                    height: 12,
                    color: scheme.outlineVariant,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 4),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  block(18),
                  const SizedBox(height: 5),
                  block(16),
                ],
              ),
            ),
          ],
        ),
      );
    }

    if (mode == DiaryLayoutMode.list) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            block(13),
            const SizedBox(height: 4),
            block(13),
            const SizedBox(height: 4),
            block(13),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Expanded(
            child: Column(
              children: <Widget>[
                block(26),
                const SizedBox(height: 5),
                block(17),
              ],
            ),
          ),
          const SizedBox(width: 5),
          Expanded(
            child: Column(
              children: <Widget>[
                block(15),
                const SizedBox(height: 5),
                block(28),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
