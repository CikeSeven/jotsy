import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../app/theme/app_spacing.dart';
import '../app_surface/widgets/app_glass_field.dart';
import 'expressive_state_blend.dart';

/// 图标单选网格：44dp 圆形格子，选中的格子底色与图标补间到 [selectedFill] /
/// [selectedForeground]、描边补间到 primary（[ExpressiveStateBlend]）。未选
/// 中格子的底色与描边按 [AppGlassField] 跟随“控件”材质。日记本、待办打卡
/// 各自的图标集合共用这一套外观。
class AccentIconGrid<T> extends StatelessWidget {
  const AccentIconGrid({
    super.key,
    required this.items,
    required this.iconOf,
    required this.labelOf,
    required this.selected,
    required this.selectedFill,
    required this.selectedForeground,
    required this.onSelected,
  });

  final List<T> items;
  final FaIconData Function(T item) iconOf;

  /// 读屏念的名字。
  final String Function(T item) labelOf;
  final T selected;
  final Color selectedFill;
  final Color selectedForeground;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final glassField = AppGlassField.of(context);
    final restingFill = glassField?.fill ?? scheme.surfaceContainerHigh;
    // 经典时是透明的 2dp primary 描边，补间到不透明；玻璃时从玻璃描边起步。
    final restingSide =
        glassField?.border ??
        BorderSide(color: scheme.primary.withValues(alpha: 0), width: 2);
    final selectedSide = BorderSide(color: scheme.primary, width: 2);
    return Wrap(
      spacing: AppSpacing.s,
      runSpacing: AppSpacing.s,
      children: <Widget>[
        for (final item in items)
          Semantics(
            button: true,
            selected: item == selected,
            label: labelOf(item),
            child: InkResponse(
              onTap: () => onSelected(item),
              radius: 24,
              child: ExpressiveStateBlend(
                active: item == selected,
                builder: (BuildContext context, double t, Widget? child) {
                  return Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Color.lerp(restingFill, selectedFill, t),
                      border: Border.fromBorderSide(
                        BorderSide.lerp(restingSide, selectedSide, t),
                      ),
                    ),
                    child: Center(
                      child: FaIcon(
                        iconOf(item),
                        size: 18,
                        color: Color.lerp(
                          scheme.onSurfaceVariant,
                          selectedForeground,
                          t,
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
      ],
    );
  }
}
