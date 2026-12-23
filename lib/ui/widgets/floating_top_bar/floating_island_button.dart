import 'package:flutter/material.dart';

import '../expressive_menu/expressive_menu.dart';

/// 同一份动作既能生成原版 Flutter 按钮，也能描述 UIKit 按钮。id 在一颗岛内
/// 唯一且稳定，不使用下标或翻译后的文字，避免动态插入按钮时错发动作。
@immutable
class FloatingIslandButton {
  const FloatingIslandButton({
    required this.id,
    required this.tooltip,
    required this.icon,
    required this.onPressed,
    this.visible,
    this.badge,
    this.selected,
  }) : items = null;

  const FloatingIslandButton.menu({
    required this.id,
    required this.tooltip,
    required this.icon,
    required List<Widget> this.items,
    this.badge,
  }) : onPressed = null,
       selected = null,
       visible = null;

  final String id;
  final String tooltip;
  final Widget icon;
  final VoidCallback? onPressed;
  final bool? selected;

  /// 仅装饰图标。原生组传入带外沿的占位，保留角标动画和落点，不重复绘制图标。
  final Widget Function(Widget icon)? badge;

  /// null 为常驻按钮；显式传入布尔值时在 Flutter 路径中保留伸缩槽位。
  final bool? visible;
  final List<Widget>? items;

  bool get enabled => items?.isNotEmpty ?? (onPressed != null);

  Widget flutterButton() {
    final menu = items;
    final decorated = badge?.call(icon) ?? icon;
    if (menu != null && menu.isNotEmpty) {
      return ExpressiveMenuButton(
        tooltip: tooltip,
        icon: decorated,
        items: menu,
      );
    }
    // 设置预览的空菜单保留正常图标，但不弹面板。
    return IconButton(
      tooltip: tooltip,
      icon: decorated,
      isSelected: selected,
      onPressed: menu == null ? onPressed : () {},
    );
  }
}
