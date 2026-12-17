import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;

import '../../../app/theme/expressive_motion.dart';
import '../../widgets/route_entrance_waiter.dart';

/// 设置搜索落点定位作用域：由搜索跳转打开目标设置页时包在目标页外层。
///
/// 内部只消费一次 [targetId]：对应 [SettingsSpotlightTarget] 在路由入场结束后
/// 自动滚入视口并播放一次克制的 `primaryContainer` 呼吸微光，随后标记已消费，
/// 避免用户滚动返回或设置状态更新重建时反复闪烁。
class SettingsSpotlightScope extends StatefulWidget {
  const SettingsSpotlightScope({
    super.key,
    required this.targetId,
    required this.child,
  });

  final String targetId;
  final Widget child;

  static _SettingsSpotlightController? _maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<_SettingsSpotlightInherited>()
      ?.controller;

  /// 当页面带着搜索定位目标打开时，适当扩大列表预建范围，确保位于页面下方的
  /// 目标项能首帧挂载并平滑滚入视口；普通进入页面返回 null（沿用默认行为）。
  static ScrollCacheExtent? scrollCacheExtentOf(BuildContext context) =>
      _maybeOf(context) != null ? const ScrollCacheExtent.pixels(2400) : null;

  @override
  State<SettingsSpotlightScope> createState() => _SettingsSpotlightScopeState();
}

class _SettingsSpotlightScopeState extends State<SettingsSpotlightScope> {
  late final _SettingsSpotlightController _controller =
      _SettingsSpotlightController(widget.targetId);

  @override
  Widget build(BuildContext context) {
    return _SettingsSpotlightInherited(
      controller: _controller,
      child: widget.child,
    );
  }
}

class _SettingsSpotlightController {
  _SettingsSpotlightController(this.targetId);

  final String targetId;
  bool _consumed = false;

  /// 若 [id] 匹配且尚未消费则认领本次定位，返回 true。
  bool claim(String id) {
    if (_consumed || id != targetId) return false;
    _consumed = true;
    return true;
  }
}

class _SettingsSpotlightInherited extends InheritedWidget {
  const _SettingsSpotlightInherited({
    required this.controller,
    required super.child,
  });

  final _SettingsSpotlightController controller;

  @override
  bool updateShouldNotify(_SettingsSpotlightInherited oldWidget) =>
      oldWidget.controller != controller;
}

/// 可被设置搜索定位高亮的设置项包装。
///
/// 平时不在 [SettingsSpotlightScope] 内（或 [id] 不匹配）时直接原样返回
/// [child]，不插入任何额外绘制或状态对象，保证普通打开设置页零额外开销。
///
/// 行内控件（如 `ListTile` / `SwitchListTile`）默认 [foreground] 为 false，
/// 微光铺在行后方、文字完全清晰；包裹自带不透明底色的整张卡片时传
/// `foreground: true`，改以轻柔前景描边与薄光晕提示。
class SettingsSpotlightTarget extends StatelessWidget {
  const SettingsSpotlightTarget({
    super.key,
    required this.id,
    required this.child,
    this.borderRadius = 16,
    this.foreground = false,
  });

  final String id;
  final Widget child;
  final double borderRadius;
  final bool foreground;

  @override
  Widget build(BuildContext context) {
    final controller = SettingsSpotlightScope._maybeOf(context);
    if (controller == null || controller.targetId != id) {
      return child;
    }
    return _SettingsSpotlightHighlight(
      id: id,
      controller: controller,
      borderRadius: borderRadius,
      foreground: foreground,
      child: child,
    );
  }
}

class _SettingsSpotlightHighlight extends StatefulWidget {
  const _SettingsSpotlightHighlight({
    required this.id,
    required this.controller,
    required this.borderRadius,
    required this.foreground,
    required this.child,
  });

  final String id;
  final _SettingsSpotlightController controller;
  final double borderRadius;
  final bool foreground;
  final Widget child;

  @override
  State<_SettingsSpotlightHighlight> createState() =>
      _SettingsSpotlightHighlightState();
}

class _SettingsSpotlightHighlightState
    extends State<_SettingsSpotlightHighlight>
    with SingleTickerProviderStateMixin {
  final RouteEntranceWaiter _entranceWaiter = RouteEntranceWaiter();
  AnimationController? _glow;
  Timer? _holdTimer;
  bool _claimed = false;

  @override
  void initState() {
    super.initState();
    if (widget.controller.claim(widget.id)) {
      _claimed = true;
      _entranceWaiter.schedule(this, _runSpotlight);
    }
  }

  @override
  void dispose() {
    _holdTimer?.cancel();
    _entranceWaiter.dispose();
    _glow?.dispose();
    super.dispose();
  }

  Future<void> _runSpotlight() async {
    if (!mounted) return;
    final reduced = ExpressiveMotion.reduceMotion(context);
    final scrollDuration = ExpressiveMotion.duration(
      context,
      ExpressiveMotion.standard,
    );
    await Scrollable.ensureVisible(
      context,
      alignment: 0.28,
      duration: scrollDuration,
      curve: ExpressiveMotion.spatial,
    );
    if (!mounted) return;

    final controller = AnimationController(
      vsync: this,
      duration: ExpressiveMotion.tocGlowIn,
      reverseDuration: ExpressiveMotion.tocGlowOut,
    );
    setState(() => _glow = controller);

    if (reduced) {
      controller.value = 1;
      _holdTimer = Timer(ExpressiveMotion.tocGlowHold, () {
        if (mounted) controller.value = 0;
      });
      return;
    }

    await controller.animateTo(
      1,
      duration: ExpressiveMotion.tocGlowIn,
      curve: ExpressiveMotion.effects,
    );
    if (!mounted) return;
    _holdTimer = Timer(ExpressiveMotion.tocGlowHold, () {
      if (!mounted) return;
      unawaited(
        controller.animateBack(
          0,
          duration: ExpressiveMotion.tocGlowOut,
          curve: ExpressiveMotion.exit,
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final glow = _glow;
    if (!_claimed || glow == null) return widget.child;
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final fillAlpha = widget.foreground
        ? (dark ? 0.22 : 0.26)
        : (dark ? 0.50 : 0.62);
    final color = theme.colorScheme.primaryContainer.withValues(
      alpha: fillAlpha,
    );
    return AnimatedBuilder(
      animation: glow,
      builder: (BuildContext context, Widget? child) {
        final alpha = glow.value.clamp(0.0, 1.0);
        if (alpha <= 0.001) return child!;
        final painter = _SpotlightPainter(
          color: color.withValues(alpha: color.a * alpha),
          borderColor: theme.colorScheme.primary.withValues(
            alpha: (dark ? 0.45 : 0.34) * alpha,
          ),
          radius: widget.borderRadius,
        );
        return CustomPaint(
          painter: widget.foreground ? null : painter,
          foregroundPainter: widget.foreground ? painter : null,
          child: child,
        );
      },
      child: widget.child,
    );
  }
}

class _SpotlightPainter extends CustomPainter {
  const _SpotlightPainter({
    required this.color,
    required this.borderColor,
    required this.radius,
  });

  final Color color;
  final Color borderColor;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(
      rect.deflate(2),
      Radius.circular(radius),
    );
    canvas.drawRRect(rrect, Paint()..color = color);
    canvas.drawRRect(
      rrect,
      Paint()
        ..color = borderColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );
  }

  @override
  bool shouldRepaint(_SpotlightPainter oldDelegate) =>
      oldDelegate.color != color ||
      oldDelegate.borderColor != borderColor ||
      oldDelegate.radius != radius;
}
