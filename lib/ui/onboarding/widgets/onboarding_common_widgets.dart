// 欢迎页各步骤共用的卡片、图标块、按钮、进度指示与水平错峰动效组件。
//
// 严格遵循 DESIGN.md 与 AGENTS.md §6：颜色全取 colorScheme 语义色，动画时长
// 全取 ExpressiveMotion，tonal 按钮经 AppGlassField.tonalButtonStyle 适配玻璃。

import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../app/theme/app_radii.dart';
import '../../../app/theme/expressive_motion.dart';
import '../../app_surface/widgets/app_card_surface.dart';
import '../../app_surface/widgets/app_glass_field.dart';

/// 引导页统一卡片容器（24dp 圆角 + 0.8dp 细边框 + 玻璃/经典自动适配）。
class OnboardingCard extends StatelessWidget {
  const OnboardingCard({super.key, required this.child, this.padding});

  final Widget child;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final content = padding == null
        ? child
        : Padding(padding: padding!, child: child);
    return AppCardSurface(
      borderRadius: BorderRadius.circular(AppRadii.card),
      clipBehavior: Clip.antiAlias,
      child: content,
    );
  }
}

/// 引导页分组小标题（如“主题模式”、“应用锁”）。
class OnboardingSectionLabel extends StatelessWidget {
  const OnboardingSectionLabel(
    this.text, {
    super.key,
    this.top = 24,
    this.bottom = 10,
  });

  final String text;
  final double top;
  final double bottom;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.only(top: top, bottom: bottom),
      child: Text(
        text,
        style: theme.textTheme.labelLarge?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.4,
        ),
      ),
    );
  }
}

/// 引导页眉标（主色、粗体）。
class OnboardingEyebrow extends StatelessWidget {
  const OnboardingEyebrow(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Text(
      text,
      style: theme.textTheme.labelLarge?.copyWith(
        color: theme.colorScheme.primary,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.4,
      ),
    );
  }
}

/// 40/44dp 语义色圆角图标方块，支持启停态平滑形变（12dp ↔ 圆形）。
class OnboardingIconTile extends StatelessWidget {
  const OnboardingIconTile({
    super.key,
    required this.icon,
    this.size = 40,
    this.iconSize = 18,
    this.active = true,
  });

  final FaIconData icon;
  final double size;
  final double iconSize;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final radius = active ? (size >= 44 ? 14.0 : 12.0) : size / 2;
    return AnimatedContainer(
      duration: ExpressiveMotion.duration(context, ExpressiveMotion.medium),
      curve: ExpressiveMotion.spatial,
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: active
            ? scheme.secondaryContainer
            : scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(radius),
      ),
      child: FaIcon(
        icon,
        size: iconSize,
        color: active ? scheme.onSecondaryContainer : scheme.onSurfaceVariant,
      ),
    );
  }
}

/// 卡片内带左缩进的 1dp 细分隔线。
class OnboardingRowDivider extends StatelessWidget {
  const OnboardingRowDivider({super.key, this.indent = 70});

  final double indent;

  @override
  Widget build(BuildContext context) {
    return Divider(
      height: 1,
      thickness: 0.8,
      indent: indent,
      color: Theme.of(
        context,
      ).colorScheme.outlineVariant.withValues(alpha: 0.5),
    );
  }
}

/// 56dp 胶囊主操作按钮；支持弱化态（仍可点按以触发校验提示）。
class OnboardingPrimaryButton extends StatelessWidget {
  const OnboardingPrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.leading,
    this.trailing,
    this.dimmed = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final Widget? leading;
  final Widget? trailing;
  final bool dimmed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final bg = dimmed
        ? scheme.onSurface.withValues(alpha: 0.12)
        : scheme.primary;
    final fg = dimmed
        ? scheme.onSurface.withValues(alpha: 0.38)
        : scheme.onPrimary;
    return SizedBox(
      height: 54,
      width: double.infinity,
      child: FilledButton(
        onPressed: onPressed,
        style: FilledButton.styleFrom(
          backgroundColor: bg,
          foregroundColor: fg,
          textStyle: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w700,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadii.nav),
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (leading != null) ...<Widget>[
              leading!,
              const SizedBox(width: 8),
            ],
            Flexible(
              child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
            if (trailing != null) ...<Widget>[
              const SizedBox(width: 8),
              trailing!,
            ],
          ],
        ),
      ),
    );
  }
}

/// 54dp 胶囊次操作按钮（经 AppGlassField.tonalButtonStyle 适配玻璃材质）。
class OnboardingTonalButton extends StatelessWidget {
  const OnboardingTonalButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.leading,
    this.height = 54,
  });

  final String label;
  final VoidCallback? onPressed;
  final Widget? leading;
  final double height;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final baseStyle = AppGlassField.tonalButtonStyle(context);
    final style = FilledButton.styleFrom(
      textStyle: theme.textTheme.titleSmall?.copyWith(
        fontSize: 15,
        fontWeight: FontWeight.w700,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(height / 2),
      ),
    ).merge(baseStyle);
    return SizedBox(
      height: height,
      width: double.infinity,
      child: FilledButton.tonal(
        onPressed: onPressed,
        style: style,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (leading != null) ...<Widget>[
              leading!,
              const SizedBox(width: 8),
            ],
            Flexible(
              child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
          ],
        ),
      ),
    );
  }
}

/// 顶栏步骤进度胶囊条（当前步拉宽为 28dp，其余 8dp）。
class OnboardingProgressDots extends StatelessWidget {
  const OnboardingProgressDots({
    super.key,
    required this.count,
    required this.currentIndex,
    required this.semanticLabel,
  });

  final int count;
  final int currentIndex;
  final String semanticLabel;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final duration = ExpressiveMotion.duration(
      context,
      ExpressiveMotion.standard,
    );
    return Semantics(
      label: semanticLabel,
      value: '${currentIndex + 1}/$count',
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          for (var i = 0; i < count; i += 1) ...<Widget>[
            if (i > 0) const SizedBox(width: 6),
            AnimatedContainer(
              duration: duration,
              curve: ExpressiveMotion.spatial,
              width: i == currentIndex ? 28 : 8,
              height: 6,
              decoration: BoxDecoration(
                color: i <= currentIndex
                    ? scheme.primary
                    : scheme.outlineVariant,
                borderRadius: BorderRadius.circular(3),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
