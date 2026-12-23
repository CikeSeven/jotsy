// 只转换 AppTopBar 收到的标准按钮配置，左右独立回退。不要挂载隐藏的 Flutter
// 按钮或调用业务 builder 探测内容；菜单编码、通道状态和事件校验复用浮岛。
part of '../app_top_bar.dart';

class _IosAppTopBarButtons {
  const _IosAppTopBarButtons(this.foreground, this.theme);

  final Color foreground;
  final AppBarThemeData theme;

  Widget? leading(Widget? source) {
    final child = source is ExpressiveIconSwap ? source.child : source;
    if (child is! IconButton || source?.key is GlobalKey) return null;
    final button = _iconButton(child, leading: true);
    if (button == null) return null;
    // 即使主题留了更宽的 leading 槽，圆钮也从内容列的起始边对齐。
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: IosGlassButtons(
        buttons: [button],
        back: button.id == 'back',
        nativePadding: const EdgeInsetsDirectional.only(start: AppSpacing.l),
        fallback: (_) => source!,
      ),
    );
  }

  List<Widget>? actions(
    BuildContext context,
    List<Widget>? source,
    TextDirection direction,
  ) {
    if (source == null || source.isEmpty) return null;
    final buttons = <FloatingIslandButton>[];
    final last = source.last;
    // 一些顶栏在最后单独留白。它不是可点击的格子，原样留在胶囊外面。
    final hasGap =
        last is SizedBox &&
        last.child == null &&
        last.width != null &&
        last.height == null;
    final originals = hasGap ? source.sublist(0, source.length - 1) : source;
    if (originals.isEmpty) return null;
    for (final child in _actionSlots(originals)) {
      final button = switch (child) {
        SelectAllButton() when child.key is! GlobalKey => child.islandButton(
          context,
        ),
        IconButton() => _iconButton(child),
        ExpressiveMenuButton() => _menuButton(child),
        _ => null,
      };
      if (button == null) return null;
      buttons.add(button);
    }
    if (buttons.isEmpty) return null;
    // AppBar 已计入主题内边距，显式尾距仍在胶囊外。只给成功编码的原生组补差额。
    final padding = theme.actionsPadding?.resolve(direction) ?? EdgeInsets.zero;
    final end = direction == TextDirection.ltr ? padding.right : padding.left;
    final missing = AppSpacing.l - end - (hasGap ? last.width! : 0);
    return [
      IosGlassButtons(
        back: false,
        buttons: buttons,
        nativePadding: EdgeInsetsDirectional.only(
          end: missing > 0 ? missing : 0,
        ),
        fallback: (_) =>
            Row(mainAxisSize: MainAxisSize.min, children: originals),
      ),
      if (hasGap) last,
    ];
  }

  // 草稿箱和回收站用同一个显隐动画包住当前操作。只展开标准紧凑行，
  // 有自定义排布或需要保留身份的控件仍交还原布局，不能把动画套到 UIKit 上。
  Iterable<Widget> _actionSlots(List<Widget> originals) sync* {
    for (final widget in originals) {
      if (widget is! ExpressiveIconSwap ||
          widget.runtimeType != ExpressiveIconSwap ||
          widget.key is GlobalKey) {
        yield widget;
        continue;
      }
      final child = widget.child;
      if (child is Row &&
          child.runtimeType == Row &&
          child.key is! GlobalKey &&
          child.mainAxisSize == MainAxisSize.min &&
          child.mainAxisAlignment == MainAxisAlignment.start &&
          child.crossAxisAlignment == CrossAxisAlignment.center &&
          child.textDirection == null &&
          child.spacing == 0) {
        yield* child.children;
      } else {
        yield child;
      }
    }
  }

  FloatingIslandButton? _iconButton(IconButton button, {bool leading = false}) {
    // 通道没有长按、焦点、选中语义或自定义布局；不能只取 onPressed。
    if (button.runtimeType != IconButton ||
        button.key is GlobalKey ||
        button.onLongPress != null ||
        button.onHover != null ||
        button.focusNode != null ||
        button.autofocus ||
        button.statesController != null ||
        button.isSelected != null ||
        button.selectedIcon != null ||
        button.style != null ||
        button.constraints != null ||
        button.visualDensity != null ||
        button.padding != null ||
        button.alignment != null ||
        button.enableFeedback == false) {
      return null;
    }
    final tooltip = button.tooltip;
    if (tooltip == null || tooltip.trim().isEmpty) return null;
    final icon = _icon(
      button.icon,
      leading: leading,
      color: button.onPressed == null ? button.disabledColor : button.color,
      size: button.iconSize,
      enabled: button.onPressed != null,
    );
    if (icon == null) return null;
    final glyph = icon.icon!;
    // 不按位置或文案分派。回收站进入多选时注销 back，旧点击不能变成取消
    // 或退栈；右侧同组图标重复而无法区分时由 IosGlassButtons 整组回退。
    final String id;
    if (!leading) {
      id = 'action:${glyph.fontFamily}:${glyph.codePoint}';
    } else if (glyph == FontAwesomeIcons.angleLeft.data) {
      id = 'back';
    } else if (glyph == FontAwesomeIcons.xmark.data) {
      id = 'cancel';
    } else {
      return null;
    }
    return FloatingIslandButton(
      id: id,
      tooltip: tooltip,
      icon: icon,
      onPressed: button.onPressed,
    );
  }

  FloatingIslandButton? _menuButton(ExpressiveMenuButton menu) {
    if (menu.runtimeType != ExpressiveMenuButton ||
        menu.key is GlobalKey ||
        menu.placement != ExpressiveMenuPlacement.end ||
        !menu.takesFocus ||
        menu.tooltip.trim().isEmpty ||
        menu.items.isEmpty) {
      return null;
    }
    final icon = _icon(menu.icon, enabled: menu.enabled);
    if (icon?.icon != FontAwesomeIcons.ellipsisVertical.data) return null;
    return FloatingIslandButton.menu(
      id: 'more',
      tooltip: menu.tooltip,
      icon: icon!,
      // 空快照同时禁用 UIKit 入口并撤销旧菜单项的回调；重新启用会换版本。
      items: menu.enabled ? menu.items : const [],
    );
  }

  FaIcon? _icon(
    Widget raw, {
    required bool enabled,
    bool leading = false,
    double? size,
    Color? color,
  }) {
    final icon = raw is ExpressiveIconSwap ? raw.child : raw;
    if (icon is! FaIcon ||
        icon.runtimeType != FaIcon ||
        raw.key is GlobalKey ||
        icon.key is GlobalKey ||
        icon.icon?.fontPackage != 'font_awesome_flutter' ||
        icon.semanticLabel != null ||
        icon.applyTextScaling == true ||
        icon.shadows != null ||
        icon.blendMode != null ||
        icon.fill != null ||
        icon.weight != null ||
        icon.grade != null ||
        icon.opticalSize != null ||
        icon.fontWeight != null) {
      return null;
    }
    final defaults = leading ? theme.iconTheme : theme.actionsIconTheme;
    final iconSize = icon.size ?? size ?? defaults?.size ?? 24.0;
    // 超出原生格子的图标会回退，须在 AppBar 为 leading 扩槽前识别。
    if (leading && !(iconSize > 0 && iconSize <= FloatingIsland.height)) {
      return null;
    }
    return FaIcon(
      FaIconData(icon.icon!),
      size: iconSize,
      // 未指定停用色时复用浮岛的主题停用色，保留显式图标色。
      color:
          icon.color ??
          color ??
          (enabled ? defaults?.color ?? foreground : null),
    );
  }
}
