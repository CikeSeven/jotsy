// 个性化第 1 步 · 外观：实时首页预览、主题模式、11 色系色板与三档界面字号。

import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../app/theme/expressive_motion.dart';
import '../../../l10n/app_localizations.dart';
import '../../diaries/sections/diary_head_section.dart';
import '../../widgets/color_palette_families.dart';
import '../../widgets/expressive_button_group.dart';
import '../models/onboarding_state.dart';
import '../widgets/onboarding_common_widgets.dart';
import '../widgets/onboarding_home_preview.dart';

/// 引导页色板各色系在应用内代表色（除黑白外取各色系第 6 档，默认蓝即 #1E6586）。
Color onboardingThemeFamilySeed(ColorPaletteFamily family) {
  if (family.colors.length > 5) return family.colors[5];
  return family.colors.first;
}

/// 11 个主题色系的本地化短名称。
String onboardingThemeFamilyLabel(AppLocalizations l10n, int index) {
  return switch (index) {
    0 => l10n.diaryColorRed,
    1 => l10n.diaryColorPink,
    2 => l10n.diaryColorOrange,
    3 => l10n.diaryColorYellow,
    4 => l10n.diaryColorGreen,
    5 => l10n.diaryColorCyan,
    6 => l10n.diaryColorBlue,
    7 => l10n.diaryColorPurple,
    8 => l10n.diaryColorBrown,
    9 => l10n.diaryColorGray,
    _ => l10n.onboardingColorMonochrome,
  };
}

/// 第 1 步 · 外观。
class OnboardingLookStep extends StatelessWidget {
  const OnboardingLookStep({
    super.key,
    required this.stepNumber,
    required this.themeMode,
    required this.seedColor,
    required this.fontScale,
    required this.layoutMode,
    required this.onThemeModeChanged,
    required this.onSeedColorChanged,
    required this.onFontScaleChanged,
  });

  final int stepNumber;
  final ThemeMode themeMode;
  final Color seedColor;
  final double fontScale;
  final DiaryLayoutMode layoutMode;
  final ValueChanged<ThemeMode> onThemeModeChanged;
  final ValueChanged<Color> onSeedColorChanged;
  final ValueChanged<double> onFontScaleChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final selection = resolveColorPaletteSelection(
      initialColor: seedColor.toARGB32(),
      fallbackFamilyIndex: 6,
      fallbackColorIndex: 5,
      preserveUnknownColor: false,
      families: kThemeColorPaletteFamilies,
    );
    final selectedSize = OnboardingFontSizePreset.nearest(fontScale);

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 12, 24, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          OnboardingEyebrow(
            l10n.onboardingStepLabel(stepNumber, l10n.onboardingStepLookName),
          ),
          const SizedBox(height: 8),
          Text(
            l10n.onboardingLookTitle,
            style: theme.textTheme.headlineMedium?.copyWith(
              fontSize: 28,
              height: 1.2,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            l10n.onboardingLookSubtitle,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontSize: 14.5,
              height: 1.55,
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 22),
          OnboardingHomePreview(layoutMode: layoutMode),
          OnboardingSectionLabel(l10n.onboardingThemeModeLabel),
          ExpressiveButtonGroup<ThemeMode>(
            minSegmentWidth: 92,
            selected: <ThemeMode>{themeMode},
            onSelectionChanged: (Set<ThemeMode> next) {
              final value = next.firstOrNull;
              if (value != null) onThemeModeChanged(value);
            },
            segments: <ButtonSegment<ThemeMode>>[
              ButtonSegment<ThemeMode>(
                value: ThemeMode.system,
                label: Text(l10n.autoT0046),
                icon: const FaIcon(FontAwesomeIcons.circleHalfStroke, size: 15),
              ),
              ButtonSegment<ThemeMode>(
                value: ThemeMode.light,
                label: Text(l10n.autoT0047),
                icon: const FaIcon(FontAwesomeIcons.sun, size: 15),
              ),
              ButtonSegment<ThemeMode>(
                value: ThemeMode.dark,
                label: Text(l10n.autoT0048),
                icon: const FaIcon(FontAwesomeIcons.moon, size: 15),
              ),
            ],
          ),
          OnboardingSectionLabel(l10n.onboardingThemeColorLabel),
          _ThemeSwatchGrid(
            selectedFamilyIndex: selection.familyIndex,
            onSelectFamily: (int index) {
              final family = kThemeColorPaletteFamilies[index];
              onSeedColorChanged(onboardingThemeFamilySeed(family));
            },
          ),
          OnboardingSectionLabel(l10n.onboardingFontSizeLabel),
          ExpressiveButtonGroup<OnboardingFontSizePreset>(
            minSegmentWidth: 92,
            selected: <OnboardingFontSizePreset>{selectedSize},
            onSelectionChanged: (Set<OnboardingFontSizePreset> next) {
              final value = next.firstOrNull;
              if (value != null) onFontScaleChanged(value.scale);
            },
            segments: <ButtonSegment<OnboardingFontSizePreset>>[
              ButtonSegment<OnboardingFontSizePreset>(
                value: OnboardingFontSizePreset.small,
                label: Text(l10n.onboardingFontSizeSmall),
              ),
              ButtonSegment<OnboardingFontSizePreset>(
                value: OnboardingFontSizePreset.standard,
                label: Text(l10n.onboardingFontSizeNormal),
              ),
              ButtonSegment<OnboardingFontSizePreset>(
                value: OnboardingFontSizePreset.large,
                label: Text(l10n.onboardingFontSizeLarge),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ThemeSwatchGrid extends StatelessWidget {
  const _ThemeSwatchGrid({
    required this.selectedFamilyIndex,
    required this.onSelectFamily,
  });

  final int selectedFamilyIndex;
  final ValueChanged<int> onSelectFamily;

  @override
  Widget build(BuildContext context) {
    final duration = ExpressiveMotion.duration(
      context,
      ExpressiveMotion.medium,
    );

    // 按可用宽度自适应列数（320dp 窄屏 5 列，常规屏 6 列）并按文字真实高度排布，
    // 避免固定网格行高在俄语/大字号下发生底部溢出。
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final columns = constraints.maxWidth < 300 ? 5 : 6;
        final rowCount = (kThemeColorPaletteFamilies.length / columns).ceil();
        return Column(
          children: <Widget>[
            for (var row = 0; row < rowCount; row += 1) ...<Widget>[
              if (row > 0) const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  for (var col = 0; col < columns; col += 1) ...<Widget>[
                    if (col > 0) const SizedBox(width: 4),
                    Expanded(
                      child:
                          row * columns + col <
                              kThemeColorPaletteFamilies.length
                          ? _buildSwatchTile(
                              context,
                              index: row * columns + col,
                              duration: duration,
                            )
                          : const SizedBox.shrink(),
                    ),
                  ],
                ],
              ),
            ],
          ],
        );
      },
    );
  }

  Widget _buildSwatchTile(
    BuildContext context, {
    required int index,
    required Duration duration,
  }) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final family = kThemeColorPaletteFamilies[index];
    final color = onboardingThemeFamilySeed(family);
    final isMono = family.swatchSplit != null;
    final selected = index == selectedFamilyIndex;
    final label = onboardingThemeFamilyLabel(l10n, index);
    final checkColor = isMono
        ? scheme.onPrimary
        : (ThemeData.estimateBrightnessForColor(color) == Brightness.dark
              ? scheme.surfaceContainerLowest
              : scheme.onSurface);

    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => onSelectFamily(index),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              SizedBox(
                width: 44,
                height: 44,
                child: Stack(
                  alignment: Alignment.center,
                  children: <Widget>[
                    AnimatedContainer(
                      duration: duration,
                      curve: ExpressiveMotion.spatial,
                      width: selected ? 44 : 38,
                      height: selected ? 44 : 38,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(selected ? 16 : 22),
                        border: Border.all(
                          color: selected
                              ? scheme.onSurface
                              : Colors.transparent,
                          width: 2,
                        ),
                      ),
                    ),
                    AnimatedContainer(
                      duration: duration,
                      curve: ExpressiveMotion.spatial,
                      width: 36,
                      height: 36,
                      clipBehavior: Clip.antiAlias,
                      decoration: BoxDecoration(
                        color: color,
                        borderRadius: BorderRadius.circular(selected ? 12 : 18),
                        border: Border.all(
                          color: scheme.outlineVariant.withValues(alpha: 0.5),
                          width: 0.8,
                        ),
                      ),
                      child: Stack(
                        alignment: Alignment.center,
                        children: <Widget>[
                          if (isMono)
                            Row(
                              children: <Widget>[
                                Expanded(
                                  child: ColoredBox(
                                    color: scheme.onSurface,
                                    child: const SizedBox.expand(),
                                  ),
                                ),
                                Expanded(
                                  child: ColoredBox(
                                    color: scheme.surfaceContainerLowest,
                                    child: const SizedBox.expand(),
                                  ),
                                ),
                              ],
                            ),
                          if (selected)
                            Container(
                              width: 20,
                              height: 20,
                              alignment: Alignment.center,
                              decoration: isMono
                                  ? BoxDecoration(
                                      color: scheme.primary,
                                      shape: BoxShape.circle,
                                    )
                                  : null,
                              child: FaIcon(
                                FontAwesomeIcons.check,
                                size: 13,
                                color: checkColor,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 4),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: theme.textTheme.labelSmall?.copyWith(
                  fontSize: 11.5,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected ? scheme.onSurface : scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
