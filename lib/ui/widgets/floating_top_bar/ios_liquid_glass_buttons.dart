// 一颗返回圆岛 / 动作胶囊对应一个 UIKit 视图。Flutter 只传按钮与菜单快照，
// 不在上面叠加可点击控件；原生激活事件只按当前快照中的 ID 执行业务回调。
part of 'floating_island.dart';

/// 由浮岛与二级页顶栏共用，调用方先经 [IosLiquidGlassScope.resolve] 门控。
/// 不能整组编码时交还调用方原有的 Flutter 布局，不强制加上浮岛外壳。
class IosGlassButtons extends StatefulWidget {
  const IosGlassButtons({
    super.key,
    required this.buttons,
    required this.back,
    required this.fallback,
    this.nativePadding,
  });

  final List<FloatingIslandButton> buttons;
  final bool back;
  final WidgetBuilder fallback;

  /// 只对成功编码的原生组留白，回退时不能改变原 Flutter 按钮的布局。
  final EdgeInsetsGeometry? nativePadding;

  @override
  State<IosGlassButtons> createState() => _IosGlassButtonsState();
}

typedef _NativeAction = ({
  FloatingIslandButton button,
  FaIcon icon,
  IosExpressiveMenu? menu,
  int? activation,
});

class _IosGlassButtonsState extends State<IosGlassButtons> {
  static final _gestures = <Factory<OneSequenceGestureRecognizer>>{
    Factory<EagerGestureRecognizer>(EagerGestureRecognizer.new),
  };
  late Map<String, _NativeAction>? _actions = _resolve(null);
  int _nextActivation = 0;
  bool _wasInteractive = false;

  @override
  void didUpdateWidget(IosGlassButtons oldWidget) {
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
      // 同一按钮可换回调而不换身份；停用、移除或整组暂停后重新启用才换代，
      // 防止上一次按压的迟到事件命中复用的 ID。
      final activation = button.onPressed == null
          ? null
          : previous?[button.id]?.activation ?? ++_nextActivation;
      actions[button.id] = (
        button: button,
        icon: icon,
        menu: menu,
        activation: activation,
      );
    }
    return actions;
  }

  static Map<String, Object> _item(_NativeAction action, ColorScheme colors) {
    final (:button, :icon, :menu, :activation) = action;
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
      'activation': ?activation,
      'selected': ?button.selected,
      'codePoint': glyph.codePoint,
      'fontFamily': glyph.fontFamily!,
      'size': icon.size ?? 16.0,
      'color': color.toARGB32(),
      if (menu != null) 'menu': menu.rows,
    };
  }

  void _activate(MethodCall call) {
    final actions = _actions;
    if (!mounted || actions == null) return;
    if (call.method == 'onAction') {
      if (call.arguments case {
        'id': final String id,
        'activation': final int activation,
      }) {
        final action = actions[id];
        if (action?.activation == activation) action?.button.onPressed?.call();
      }
    } else if (call.arguments case final String id
        when call.method == 'onMenuAction') {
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

  // 与 UIKit 按相同顺序等分可见按钮。角标只画前景，点击、焦点与读屏全部
  // 留给 UIButton；按动作 ID 保留草稿角标的状态，插入 AI 时不重播动画。
  Widget _withBadges(Iterable<_NativeAction> actions, Widget view) {
    if (!actions.any((action) => action.button.badge != null)) return view;
    return Stack(
      fit: StackFit.expand,
      clipBehavior: Clip.none,
      children: [
        view,
        IgnorePointer(
          child: ExcludeFocus(
            child: ExcludeSemantics(
              child: Row(
                children: [
                  for (final action in actions)
                    Expanded(
                      key: ValueKey(action.button.id),
                      child: Center(
                        child: action.button.badge?.call(
                          // 给角标留出图标外沿的 5pt，不让 99+ 挡住笔尖，
                          // 日历筛选圆点也不会和竖向省略号连在一起。
                          SizedBox.square(
                            dimension: (action.icon.size ?? 16) + 10,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final reveal = GlassReveal.of(context);
    final route = ModalRoute.of(context);
    final interactive = reveal >= 0.05 && route?.isCurrent != false;
    if (_wasInteractive && !interactive && _actions != null) {
      // UIKit 会取消按压和菜单，但已发出的回调仍可能在恢复可见后抵达。
      // 撤销旧动作与菜单版本，原生按钮实例和读屏焦点顺序继续复用。
      _actions = _resolve(null);
    }
    _wasInteractive = interactive;
    final actions = _actions;
    if (actions == null) return widget.fallback(context);
    if (actions.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final view = SizedBox(
      width: FloatingIsland.height * actions.length,
      height: FloatingIsland.height,
      // 顶栏已有位移；完全隐藏才停画。不能给原生玻璃及祖先套透明度层。
      child: Offstage(
        offstage: reveal == 0,
        child: _withBadges(
          actions.values,
          IosNativeHomeHitRegion(
            contains: (position, size) =>
                interactive && _contains(position, size),
            child: IosTopBarGlassFrame(
              child: IosNativeHomePlatformView(
                viewType: 'jotsy/ios_liquid_glass_buttons',
                gestureRecognizers: _gestures,
                state: {
                  'topBarOutset': IosTopBarGlassFrame.outset,
                  'interactive': interactive,
                  'dark': theme.brightness == Brightness.dark,
                  'rtl': Directionality.of(context) == TextDirection.rtl,
                  'back': widget.back,
                  'items': [
                    for (final action in actions.values)
                      _item(action, theme.colorScheme),
                  ],
                },
                onNativeCall: (call) {
                  if (!interactive || route?.isCurrent == false) return;
                  _activate(call);
                },
              ),
            ),
          ),
        ),
      ),
    );
    final padding = widget.nativePadding;
    return padding == null ? view : Padding(padding: padding, child: view);
  }
}
