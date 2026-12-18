import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../app_surface/widgets/app_glass_field.dart';
import '../../widgets/expressive_state_blend.dart';

/// 设置搜索页用的胶囊控件（分类筛选、最近搜索共用）。
///
/// 规格与日记搜索页胶囊保持一致（DESIGN.md §5.33）：36 高、12 圆角；
/// 未选中取控件底色（玻璃时经 [AppGlassField]），选中补间到 `secondaryContainer`
/// 实底并支持行尾独立响应的 × 移除按钮。
class SettingsSearchChip extends StatelessWidget {
  const SettingsSearchChip({
    super.key,
    required this.label,
    required this.active,
    this.icon,
    this.onTap,
    this.onRemove,
    this.removeLabel,
  });

  static const double height = 36;
  static const double maxLabelWidth = 168;

  final String label;
  final bool active;
  final FaIconData? icon;
  final VoidCallback? onTap;
  final VoidCallback? onRemove;
  final String? removeLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final glassField = AppGlassField.of(context);
    final idleFill = glassField?.fill ?? scheme.surfaceContainerHigh;
    final idleBorder =
        glassField?.border?.color ??
        scheme.outlineVariant.withValues(alpha: 0.6);
    final activeFill = scheme.secondaryContainer;
    final activeForeground = scheme.onSecondaryContainer;

    return ExpressiveStateBlend(
      active: active,
      builder: (BuildContext context, double t, Widget? _) {
        final foreground = Color.lerp(
          scheme.onSurfaceVariant,
          activeForeground,
          t,
        )!;
        final labelStyle = theme.textTheme.labelLarge?.copyWith(
          color: Color.lerp(scheme.onSurface, activeForeground, t),
          fontWeight: t >= 0.5 ? FontWeight.w600 : FontWeight.w500,
        );
        return Material(
          color: Color.lerp(idleFill, activeFill, t),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(
              color: Color.lerp(idleBorder, activeFill, t)!,
              width: 1,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: height),
              child: Padding(
                padding: EdgeInsetsDirectional.only(
                  start: 12,
                  end: onRemove != null ? 2 : 12,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    if (icon case final icon?) ...<Widget>[
                      FaIcon(icon, size: 12, color: foreground),
                      const SizedBox(width: 6),
                    ],
                    ConstrainedBox(
                      constraints: const BoxConstraints(
                        maxWidth: maxLabelWidth,
                      ),
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: labelStyle,
                      ),
                    ),
                    if (onRemove case final remove?)
                      _ChipRemoveButton(
                        color: foreground,
                        label: removeLabel,
                        onTap: remove,
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _ChipRemoveButton extends StatelessWidget {
  const _ChipRemoveButton({
    required this.color,
    required this.label,
    required this.onTap,
  });

  final Color color;
  final String? label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      button: true,
      label: label,
      child: InkResponse(
        onTap: onTap,
        radius: 16,
        child: SizedBox.square(
          dimension: 32,
          child: Center(
            child: FaIcon(FontAwesomeIcons.xmark, size: 10, color: color),
          ),
        ),
      ),
    );
  }
}
