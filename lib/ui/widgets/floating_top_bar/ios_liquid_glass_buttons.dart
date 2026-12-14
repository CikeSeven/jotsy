// 一颗返回圆岛 / 动作胶囊对应一个 UIKit 视图。Flutter 只传按钮与菜单快照，
// 不在上面叠加可点击控件；原生激活事件只按当前快照中的 ID 执行业务回调。
part of 'floating_island.dart';

class _IosGlassButtons extends StatefulWidget {
  const _IosGlassButtons({
    required this.buttons,
    required this.back,
    required this.fallback,
  });

  final List<FloatingIslandButton> buttons;
  final bool back;
  final WidgetBuilder fallback;

  @override
  State<_IosGlassButtons> createState() => _IosGlassButtonsState();
}

typedef _NativeAction = ({
  FloatingIslandButton button,
  FaIcon icon,
  IosExpressiveMenu? menu,
});

class _IosGlassButtonsState extends State<_IosGlassButtons> {
  static final _gestures = <Factory<OneSequenceGestureRecognizer>>{
    Factory<EagerGestureRecognizer>(EagerGestureRecognizer.new),
  };
  late Map<String, _NativeAction>? _actions = _resolve(null);

  @override
  void didUpdateWidget(_IosGlassButtons oldWidget) {
    super.didUpdateWidget(oldWidget);
    _actions = _resolve(_actions);
  }

  // 不以 Widget 树反推按钮；只解包明确支持的图标配置。不能表达的控件整岛
  // 回到 Flutter，避免漏掉某一格、改变顺序或丢失菜单操作。
  Map<String, _NativeAction>? _resolve(Map<String, _NativeAction>? previous) {
    final actions = <String, _NativeAction>{};
    for (final button in widget.buttons) {
      if (button.visible == false) continue;
      if (button.id.isEmpty || actions.containsKey(button.id)) return null;
      final raw = button.icon;
      final icon = raw is ExpressiveIconSwap ? raw.child : raw;
      if (icon is! FaIcon || icon.icon?.fontFamily == null) return null;
      final size = icon.size ?? 16.0;
      if (!size.isFinite || size <= 0 || size > FloatingIsland.height) {
        return null;
      }
      IosExpressiveMenu? menu;
      final items = button.items;
      if (items != null) {
        menu = IosExpressiveMenu.tryCreate(
          items,
          previous: previous?[button.id]?.menu,
        );
        if (menu == null) return null;
      }
      actions[button.id] = (button: button, icon: icon, menu: menu);
    }
    return actions;
  }

  static Map<String, Object> _item(_NativeAction action, ColorScheme colors) {
    final (:button, :icon, :menu) = action;
    final glyph = icon.icon!;
    // 停用的“已保存”仍显示主色对勾；只有未指定颜色时才使用主题停用色。
    final color =
        icon.color ??
        (button.enabled
            ? colors.onSurfaceVariant
            : colors.onSurface.withValues(alpha: 0.38));
    return {
      'id': button.id,
      'label': button.tooltip,
      'enabled': button.enabled,
      'codePoint': glyph.codePoint,
      'fontFamily': glyph.fontFamily!,
      'size': icon.size ?? 16.0,
      'color': color.toARGB32(),
      if (menu != null) 'menu': menu.rows,
    };
  }

  void _activate(MethodCall call) {
    final id = call.arguments;
    final actions = _actions;
    if (!mounted || actions == null || id is! String) return;
    if (call.method == 'onAction') {
      // 菜单按钮无 onPressed；禁用、已移除及未知按钮也不执行。
      actions[id]?.button.onPressed?.call();
    } else if (call.method == 'onMenuAction') {
      for (final action in actions.values) {
        final callback = action.menu?.actionFor(id);
        if (callback == null) continue;
        callback();
        return;
      }
    }
  }

  static bool _contains(Offset position, Size size) =>
      FloatingIsland.radius.toRRect(Offset.zero & size).contains(position);

  @override
  Widget build(BuildContext context) {
    final actions = _actions;
    if (actions == null) return widget.fallback(context);
    if (actions.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final reveal = GlassReveal.of(context);
    final route = ModalRoute.of(context);
    return SizedBox(
      width: FloatingIsland.height * actions.length,
      height: FloatingIsland.height,
      // 顶栏已有位移；完全隐藏才停画。不能给原生玻璃及祖先套透明度层。
      child: Offstage(
        offstage: reveal == 0,
        child: IosNativeHomeHitRegion(
          contains: _contains,
          child: IosNativeHomePlatformView(
            viewType: 'jotsy/ios_liquid_glass_buttons',
            gestureRecognizers: _gestures,
            state: {
              'dark': theme.brightness == Brightness.dark,
              'rtl': Directionality.of(context) == TextDirection.rtl,
              'back': widget.back,
              'items': [
                for (final action in actions.values)
                  _item(action, theme.colorScheme),
              ],
            },
            onNativeCall: (call) {
              if (reveal < 0.05 || route?.isCurrent == false) return;
              _activate(call);
            },
          ),
        ),
      ),
    );
  }
}
