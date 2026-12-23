// 常驻行提供布局、图标和动作，外壳独占平台视图。内联面板仍由 Flutter 排布、
// 命中和管理输入；原生事件只按当前挂载的这一行分派，不保存旧业务闭包。
import 'package:flutter/foundation.dart' show Factory;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../home/widgets/home_bar/ios_native_home_platform_view.dart';
import '../expressive_menu/ios_expressive_menu.dart';
import 'glass_reveal.dart';
import 'ios_liquid_glass_surface.dart';

@immutable
class IosGlassToolbarItem {
  const IosGlassToolbarItem({
    required this.id,
    required this.label,
    required this.icon,
    required this.size,
    required this.color,
    required this.centerX,
    required this.extent,
    required this.onPressed,
    this.menu,
    this.selected = false,
    required this.selectedColor,
    this.dotColor,
    this.value,
  }) : assert(menu == null || onPressed == null);

  final String id;
  final String label;
  final FaIconData icon;
  final double size;
  final Color color;

  /// 相对整块外壳左缘的逻辑坐标；RTL 由 UIKit 镜像。
  final double centerX;
  final double extent;

  /// 直接动作与菜单互斥。没有动作也没有菜单时，UIKit 和 Flutter 都不命中。
  final VoidCallback? onPressed;
  final IosExpressiveMenu? menu;
  bool get _enabled => onPressed != null || menu != null;

  final bool selected;
  final Color selectedColor;
  final Color? dotColor;
  final String? value;

  Map<String, Object> _encode() => {
    'id': id,
    'label': label,
    'fontFamily': icon.fontFamily!,
    'codePoint': icon.codePoint,
    'size': size,
    'color': color.toARGB32(),
    'centerX': centerX,
    'extent': extent,
    'enabled': _enabled,
    'menu': ?menu?.rows,
    'selected': selected,
    'selectedColor': selectedColor.toARGB32(),
    'dotColor': ?dotColor?.toARGB32(),
    'value': ?value,
  };
}

/// 仅用于工具栏最底部一行。没有原生外壳或不能完整表达时整行回退，不能混排。
class IosLiquidGlassToolbarRow extends StatefulWidget {
  const IosLiquidGlassToolbarRow({
    super.key,
    required this.height,
    required this.items,
    required this.fallback,
  });

  final double height;
  final List<IosGlassToolbarItem> items;
  final Widget fallback;

  /// 业务侧先判断再订阅编辑选区和生成快照。外壳切换时会重新构建调用方。
  static bool available(BuildContext context) =>
      _ToolbarScope.of(context) != null;

  bool get _supported {
    if (!height.isFinite || height <= 0 || items.isEmpty) return false;
    final ids = <String>{};
    for (final item in items) {
      if (item.id.isEmpty ||
          !ids.add(item.id) ||
          item.label.isEmpty ||
          item.menu?.rows.isEmpty == true ||
          item.icon.fontPackage != 'font_awesome_flutter' ||
          item.icon.fontFamily == null ||
          !item.size.isFinite ||
          item.size <= 0 ||
          item.size > 48 ||
          !item.centerX.isFinite ||
          item.centerX < 0 ||
          !item.extent.isFinite ||
          item.extent <= 0 ||
          item.extent > height) {
        return false;
      }
    }
    return true;
  }

  @override
  State<IosLiquidGlassToolbarRow> createState() => _ToolbarRowState();
}

// 每次挂载单独分配身份。外壳不保留行的 State、BuildContext 或回退控件，
// 同一行更新选区时沿用通道，离开再回来即使动作 ID 相同也不能复用旧通道。
typedef _RowSnapshot = ({
  Object owner,
  double height,
  List<IosGlassToolbarItem> items,
  List<Map<String, Object>> encoded,
});

class _ToolbarRowState extends State<IosLiquidGlassToolbarRow> {
  _ToolbarSurfaceState? _host;
  Object? _owner;

  void _detach() {
    final host = _host;
    if (host != null && host._row?.owner == _owner) host._register(null);
    _host = null;
    _owner = null;
  }

  @override
  void deactivate() {
    // 段落选择、收键盘以及 GlobalKey 移植都先撤销旧注册，不等 dispose。
    _detach();
    super.deactivate();
  }

  @override
  Widget build(BuildContext context) {
    final host = _ToolbarScope.of(context);
    if (host == null || !widget._supported) {
      _detach();
      return widget.fallback;
    }
    if (_host != host) _detach();
    _host = host;
    host._register((
      owner: _owner ??= Object(),
      height: widget.height,
      items: widget.items,
      // 面板伸缩每帧只改变外壳高度，复用同一个列表，避免通道逐帧深比较。
      encoded: [for (final item in widget.items) item._encode()],
    ));
    // 不挂 Flutter 按钮、监听器或读屏副本，点击穿过透明 Material 到底下的 UIKit。
    return SizedBox(width: double.infinity, height: widget.height);
  }
}

class _ToolbarScope extends InheritedWidget {
  const _ToolbarScope({required this.host, required super.child});

  final _ToolbarSurfaceState? host;

  static _ToolbarSurfaceState? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_ToolbarScope>()?.host;

  @override
  bool updateShouldNotify(_ToolbarScope oldWidget) => host != oldWidget.host;
}

/// 只由已通过平台、偏好和高对比度门控的工具栏外壳创建。
class IosLiquidGlassToolbarSurface extends StatefulWidget {
  const IosLiquidGlassToolbarSurface({
    super.key,
    required this.cornerRadius,
    required this.allowRow,
    required this.child,
  });

  final double cornerRadius;
  final bool allowRow;
  final Widget child;

  @override
  State<IosLiquidGlassToolbarSurface> createState() => _ToolbarSurfaceState();
}

class _ToolbarSurfaceState extends State<IosLiquidGlassToolbarSurface> {
  static final _gestures = <Factory<OneSequenceGestureRecognizer>>{
    Factory<EagerGestureRecognizer>(EagerGestureRecognizer.new),
  };
  _RowSnapshot? _row;
  bool _pending = false;

  void _register(_RowSnapshot? row) {
    _row = row;
    // 选区变化可只重建常驻行，且发生在 LayoutBuilder 内，不能同步标脏祖先。
    // 若同帧稍后的背景布局已经消费了最新快照，就不再刷新。外壳独立重建时
    // 复用完全相同的前景 widget，不能反过来触发行注册。
    if (_pending) return;
    _pending = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _pending) setState(() {});
    });
  }

  Widget _background(BuildContext context, Widget passive) {
    _pending = false;
    final row = _row;
    if (!widget.allowRow || row == null) return passive;
    final (:owner, :height, :items, :encoded) = row;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final reveal = GlassReveal.of(context);
    final route = ModalRoute.of(context);
    final interactive = reveal > 0 && route?.isCurrent != false;
    final radius = BorderRadius.circular(widget.cornerRadius);
    return IosNativeHomeHitRegion(
      contains: (position, size) {
        if (_row?.owner != owner ||
            !interactive ||
            position.dy < size.height - height ||
            !radius.toRRect(Offset.zero & size).contains(position)) {
          return false;
        }
        final x = rtl ? size.width - position.dx : position.dx;
        final y = position.dy - (size.height - height / 2);
        return items.any(
          (item) =>
              item._enabled &&
              (x - item.centerX).abs() <= item.extent / 2 &&
              y.abs() <= item.extent / 2,
        );
      },
      child: IosNativeHomePlatformView(
        key: ObjectKey(owner),
        viewType: 'jotsy/ios_liquid_glass_buttons',
        gestureRecognizers: _gestures,
        state: {
          'dark': Theme.of(context).brightness == Brightness.dark,
          'rtl': rtl,
          'back': false,
          'toolbar': true,
          'interactive': interactive,
          'barHeight': height,
          'items': encoded,
        },
        onNativeCall: (call) {
          final current = _row;
          final id = call.arguments;
          if (id is! String ||
              !mounted ||
              !widget.allowRow ||
              current == null ||
              current.owner != owner ||
              reveal == 0 ||
              route?.isCurrent == false) {
            return;
          }
          // 只查当前行：普通按钮按工具 ID，菜单按版本化动作 ID 分派。
          // 即使 updateState 尚未送达，已撤销的菜单也不能打开选择器。
          for (final item in current.items) {
            final callback = switch (call.method) {
              'onAction' when item.id == id => item.onPressed,
              'onMenuAction' => item.menu?.actionFor(id),
              _ => null,
            };
            if (callback == null) continue;
            callback();
            return;
          }
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) => IosLiquidGlassSurface(
    cornerRadius: widget.cornerRadius,
    backgroundBuilder: _background,
    child: _ToolbarScope(
      host: widget.allowRow ? this : null,
      child: widget.child,
    ),
  );
}
