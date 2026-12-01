part of 'onboarding_home_preview.dart';

/// 第 2 / 3 步共用的悬浮导航栏预览（随样式与功能开关实时变化）。
class OnboardingNavBarPreview extends StatelessWidget {
  const OnboardingNavBarPreview({
    super.key,
    required this.navPreset,
    required this.features,
    this.showBackdropCards = true,
  });

  final HomeBarPreset navPreset;
  final AppFeatures features;
  final bool showBackdropCards;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isTinted = navPreset == HomeBarPreset.tinted;
    final isCompact = navPreset == HomeBarPreset.compact;
    final tabs = visibleHomeTabs(
      features,
      settings: HomeBarSettingsPlacement.bar,
    );
    final barBg = isTinted
        ? scheme.primaryContainer.withValues(alpha: 0.92)
        : scheme.surface.withValues(alpha: 0.84);
    final border = scheme.outlineVariant.withValues(alpha: 0.5);
    final skelCard = theme.brightness == Brightness.dark
        ? scheme.surfaceContainerLow
        : scheme.surfaceContainerLowest;

    return Container(
      height: showBackdropCards ? 102 : 84,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(20),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        alignment: Alignment.bottomCenter,
        children: <Widget>[
          if (showBackdropCards)
            Positioned(
              left: 16,
              right: 16,
              top: 12,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Container(
                    height: 24,
                    decoration: BoxDecoration(
                      color: skelCard,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: border, width: 0.8),
                    ),
                  ),
                  const SizedBox(height: 6),
                  FractionallySizedBox(
                    widthFactor: 0.76,
                    child: Container(
                      height: 30,
                      decoration: BoxDecoration(
                        color: skelCard,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: border, width: 0.8),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.only(bottom: 12, left: 10, right: 10),
            child: LayoutBuilder(
              builder: (BuildContext context, BoxConstraints constraints) {
                final maxItemSlot = tabs.isEmpty
                    ? 54.0
                    : ((constraints.maxWidth - 14) / tabs.length) - 2;
                final itemWidth = math.min(
                  isCompact ? 46.0 : 54.0,
                  math.max(32.0, maxItemSlot),
                );
                return AnimatedContainer(
                  duration: ExpressiveMotion.duration(
                    context,
                    ExpressiveMotion.medium,
                  ),
                  curve: ExpressiveMotion.spatial,
                  constraints: BoxConstraints(minHeight: isCompact ? 48 : 60),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: barBg,
                    borderRadius: BorderRadius.circular(isCompact ? 24 : 30),
                    border: Border.all(color: border, width: 0.8),
                    boxShadow: <BoxShadow>[
                      BoxShadow(
                        color: scheme.shadow.withValues(alpha: 0.14),
                        blurRadius: 18,
                        offset: const Offset(0, 5),
                      ),
                    ],
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        for (final tab in tabs)
                          _PreviewNavItem(
                            label: tab.label(l10n),
                            icon: tab.icon,
                            selected: tab == HomeTab.diaries,
                            tinted: isTinted,
                            compact: isCompact,
                            width: itemWidth,
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _PreviewNavItem extends StatelessWidget {
  const _PreviewNavItem({
    required this.label,
    required this.icon,
    required this.selected,
    required this.tinted,
    required this.compact,
    required this.width,
  });

  final String label;
  final FaIconData icon;
  final bool selected;
  final bool tinted;
  final bool compact;
  final double width;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final pillColor = !selected
        ? Colors.transparent
        : (tinted ? scheme.primary : scheme.secondaryContainer);
    final iconColor = !selected
        ? scheme.onSurfaceVariant
        : (tinted ? scheme.onPrimary : scheme.onSecondaryContainer);
    return AnimatedContainer(
      duration: ExpressiveMotion.duration(context, ExpressiveMotion.medium),
      curve: ExpressiveMotion.spatial,
      width: width,
      margin: const EdgeInsets.symmetric(horizontal: 1),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          Container(
            width: math.min(42, width),
            height: compact ? 34 : 26,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: pillColor,
              borderRadius: BorderRadius.circular(compact ? 17 : 13),
            ),
            child: FaIcon(icon, size: 15, color: iconColor),
          ),
          if (!compact) ...<Widget>[
            const SizedBox(height: 3),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelSmall?.copyWith(
                fontSize: 10,
                fontWeight: FontWeight.w600,
                height: 1,
                color: selected ? scheme.onSurface : scheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
