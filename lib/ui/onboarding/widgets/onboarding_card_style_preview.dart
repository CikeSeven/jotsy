part of 'onboarding_home_preview.dart';

/// 第 2 步 4 种卡片样式的微缩示意。
class OnboardingCardStylePreview extends StatelessWidget {
  const OnboardingCardStylePreview({super.key, required this.preset});

  final DiaryCardPresetId preset;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final cardBg = theme.brightness == Brightness.dark
        ? scheme.surfaceContainerLow
        : scheme.surfaceContainerLowest;
    final border = scheme.outlineVariant.withValues(alpha: 0.5);
    final bar = scheme.onSurfaceVariant.withValues(alpha: 0.35);
    final titleBar = scheme.onSurface.withValues(alpha: 0.72);

    switch (preset) {
      case DiaryCardPresetId.classic:
        return Container(
          padding: const EdgeInsets.all(7),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: border, width: 0.8),
          ),
          child: Row(
            children: <Widget>[
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: scheme.primaryContainer,
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    _SkelBar(widthFactor: 0.8, height: 6, color: titleBar),
                    const SizedBox(height: 5),
                    _SkelBar(widthFactor: 1.0, height: 4, color: bar),
                    const SizedBox(height: 4),
                    _SkelBar(widthFactor: 0.64, height: 4, color: bar),
                  ],
                ),
              ),
            ],
          ),
        );
      case DiaryCardPresetId.magazine:
        return Container(
          padding: const EdgeInsets.all(5),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: border, width: 0.8),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Container(
                height: 28,
                decoration: BoxDecoration(
                  color: scheme.primaryContainer,
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
              const SizedBox(height: 6),
              _SkelBar(widthFactor: 0.85, height: 6, color: titleBar),
              const SizedBox(height: 4),
              _SkelBar(widthFactor: 0.58, height: 4, color: bar),
            ],
          ),
        );
      case DiaryCardPresetId.minimal:
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              _SkelBar(
                widthFactor: 0.34,
                height: 4,
                color: scheme.primary.withValues(alpha: 0.8),
              ),
              const SizedBox(height: 6),
              _SkelBar(widthFactor: 0.76, height: 6, color: titleBar),
              const SizedBox(height: 5),
              _SkelBar(widthFactor: 1.0, height: 4, color: bar),
              const SizedBox(height: 4),
              _SkelBar(widthFactor: 0.8, height: 4, color: bar),
            ],
          ),
        );
      case DiaryCardPresetId.sticky:
        final stickyStyle = DiaryCardPresets.styleOf(DiaryCardPresetId.sticky);
        final appearance = DiaryCardAppearanceResolver(stickyStyle, scheme)
            .resolve(
              const DiaryCardAppearanceContext(pinned: false, locked: false),
            );
        final paperColor = appearance.surface.color;
        final accentBar = appearance.accentBarColor ?? scheme.primary;
        final ink = appearance.titleColor;
        return Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: paperColor,
            borderRadius: BorderRadius.circular(6),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Container(height: 5, color: accentBar),
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 7, 8, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    _SkelBar(
                      widthFactor: 0.72,
                      height: 6,
                      color: ink.withValues(alpha: 0.72),
                    ),
                    const SizedBox(height: 5),
                    _SkelBar(
                      widthFactor: 0.88,
                      height: 4,
                      color: ink.withValues(alpha: 0.4),
                    ),
                    const SizedBox(height: 4),
                    _SkelBar(
                      widthFactor: 0.54,
                      height: 4,
                      color: ink.withValues(alpha: 0.4),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      default:
        return const SizedBox.shrink();
    }
  }
}
