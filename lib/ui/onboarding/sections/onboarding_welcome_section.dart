// 欢迎页区块：右上角语言菜单、欢迎标题、核心亮点列表与底部入口按钮。
//
// 品牌图标作为开场 ↔ 欢迎的共享元素放在外层 `OnboardingIntroStage` 里绘制，
// 这里只为左上角图标留出对应的顶部间距。

import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../app/theme/expressive_motion.dart';
import '../../../l10n/app_languages.dart';
import '../../../l10n/app_localizations.dart';
import '../../widgets/expressive_menu/expressive_menu.dart';
import '../../widgets/snack_bar_clearance.dart';
import '../widgets/onboarding_common_widgets.dart';

/// 欢迎页内容区（语言切换、主标题、三条核心亮点与“开始使用 / 从备份恢复”）。
class OnboardingWelcomeSection extends StatelessWidget {
  const OnboardingWelcomeSection({
    super.key,
    required this.currentLocaleCode,
    required this.onSelectLocale,
    required this.onGetStarted,
    required this.onOpenRestore,
    required this.topBrandSpacer,
  });

  final String currentLocaleCode;
  final ValueChanged<Locale> onSelectLocale;
  final VoidCallback onGetStarted;
  final VoidCallback onOpenRestore;

  /// 为外层共享品牌图标预留的顶部高度（含状态栏下方留白）。
  final double topBrandSpacer;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final currentLang = appLanguages.firstWhere(
      (AppLanguage lang) => lang.code == currentLocaleCode,
      orElse: () => appLanguages.first,
    );

    return Column(
      children: <Widget>[
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 12, 24, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: _LanguageMenuTrigger(
                    currentLanguage: currentLang,
                    onSelectLocale: onSelectLocale,
                  ),
                ),
                SizedBox(height: topBrandSpacer),
                OnboardingEyebrow(l10n.onboardingWelcomeEyebrow),
                const SizedBox(height: 12),
                Text(
                  l10n.onboardingWelcomeTitle,
                  style: theme.textTheme.displaySmall?.copyWith(
                    fontSize: 38,
                    height: 1.15,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.5,
                  ),
                ),
                const SizedBox(height: 16),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 360),
                  child: Text(
                    l10n.onboardingWelcomeSubtitle,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontSize: 15,
                      height: 1.6,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
                const SizedBox(height: 32),
                _HighlightRow(
                  icon: FontAwesomeIcons.penNib,
                  title: l10n.onboardingHighlightWriteTitle,
                  description: l10n.onboardingHighlightWriteDesc,
                ),
                const SizedBox(height: 20),
                _HighlightRow(
                  icon: FontAwesomeIcons.solidCalendar,
                  title: l10n.onboardingHighlightMoodTitle,
                  description: l10n.onboardingHighlightMoodDesc,
                ),
                const SizedBox(height: 20),
                _HighlightRow(
                  icon: FontAwesomeIcons.shieldHalved,
                  title: l10n.onboardingHighlightPrivateTitle,
                  description: l10n.onboardingHighlightPrivateDesc,
                ),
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
                  label: l10n.onboardingGetStarted,
                  onPressed: onGetStarted,
                  trailing: const FaIcon(FontAwesomeIcons.arrowRight, size: 16),
                ),
                const SizedBox(height: 6),
                TextButton(
                  onPressed: onOpenRestore,
                  style: TextButton.styleFrom(
                    minimumSize: const Size(0, 44),
                    foregroundColor: scheme.primary,
                    textStyle: theme.textTheme.labelLarge?.copyWith(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  child: Text(l10n.onboardingRestoreEntry),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _HighlightRow extends StatelessWidget {
  const _HighlightRow({
    required this.icon,
    required this.title,
    required this.description,
  });

  final FaIconData icon;
  final String title;
  final String description;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: <Widget>[
        OnboardingIconTile(icon: icon, size: 44, iconSize: 18),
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
                description,
                style: theme.textTheme.bodySmall?.copyWith(
                  fontSize: 13,
                  height: 1.45,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _LanguageMenuTrigger extends StatelessWidget {
  const _LanguageMenuTrigger({
    required this.currentLanguage,
    required this.onSelectLocale,
  });

  final AppLanguage currentLanguage;
  final ValueChanged<Locale> onSelectLocale;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return ExpressiveMenuAnchor(
      placement: ExpressiveMenuPlacement.end,
      menuChildren: <Widget>[
        for (final lang in appLanguages)
          ExpressiveMenuItem(
            selected: lang.code == currentLanguage.code,
            onPressed: () => onSelectLocale(lang.locale),
            child: Text(lang.nativeName),
          ),
      ],
      builder:
          (
            BuildContext context,
            ExpressiveMenuAnchorState controller,
            Widget? child,
          ) {
            return Material(
              color: scheme.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(20),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: controller.toggle,
                child: AnimatedContainer(
                  duration: ExpressiveMotion.duration(
                    context,
                    ExpressiveMotion.fast,
                  ),
                  curve: ExpressiveMotion.effects,
                  height: 40,
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 0),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      FaIcon(
                        FontAwesomeIcons.globe,
                        size: 14,
                        color: scheme.onSurface,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        currentLanguage.nativeName,
                        style: theme.textTheme.labelLarge?.copyWith(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: scheme.onSurface,
                        ),
                      ),
                      const SizedBox(width: 6),
                      FaIcon(
                        FontAwesomeIcons.angleDown,
                        size: 12,
                        color: scheme.onSurfaceVariant,
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
    );
  }
}
