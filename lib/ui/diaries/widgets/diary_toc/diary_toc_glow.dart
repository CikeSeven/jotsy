import 'dart:async';

import 'package:appflowy_editor/appflowy_editor.dart' as af;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../../app/theme/expressive_motion.dart';
import '../../../../core/services/app_platform.dart';

/// 标题目录跳转到达后的标题微光控制句柄（#406 §4）。
///
/// 由页面级 [DiaryTocGlowHost] 持有并驱动动画，目录控制器只需调用 [flash] /
/// [clear]。节点微光本身经 [InheritedModel] 定点下发，只有当前发光的标题块
/// 挂载画笔，动画期间通过 `CustomPaint.repaint` 直接重绘，整篇正文零重建。
class DiaryTocGlowController {
  void Function(af.Node node, {required bool reduced})? _onFlash;
  VoidCallback? _onClear;

  void _attach({
    required void Function(af.Node node, {required bool reduced}) onFlash,
    required VoidCallback onClear,
  }) {
    _onFlash = onFlash;
    _onClear = onClear;
  }

  void _detach() {
    _onFlash = null;
    _onClear = null;
  }

  /// 在 [node] 背后触发一次落点微光（[reduced] 为系统减弱动画）。
  void flash(af.Node node, {required bool reduced}) =>
      _onFlash?.call(node, reduced: reduced);

  /// 立刻清除当前微光。
  void clear() => _onClear?.call();
}

/// 驱动标题落点微光动画的宿主，包在正文区域外侧。
///
/// 正常动效：`160ms effects` 亮起 → `420ms` 停留 → `900ms fastOutSlowIn` 淡出；
/// 减弱动画：直接亮起 → 停留 `420ms` → 直接消失，不渐变。
class DiaryTocGlowHost extends StatefulWidget {
  const DiaryTocGlowHost({
    super.key,
    required this.controller,
    required this.child,
  });

  final DiaryTocGlowController controller;
  final Widget child;

  @override
  State<DiaryTocGlowHost> createState() => _DiaryTocGlowHostState();
}

class _DiaryTocGlowHostState extends State<DiaryTocGlowHost>
    with SingleTickerProviderStateMixin {
  static final Duration _totalDuration =
      ExpressiveMotion.tocGlowIn +
      ExpressiveMotion.tocGlowHold +
      ExpressiveMotion.tocGlowOut;

  static final double _inEnd =
      ExpressiveMotion.tocGlowIn.inMilliseconds / _totalDuration.inMilliseconds;
  static final double _holdEnd =
      (ExpressiveMotion.tocGlowIn.inMilliseconds +
          ExpressiveMotion.tocGlowHold.inMilliseconds) /
      _totalDuration.inMilliseconds;

  late final AnimationController _anim =
      AnimationController(vsync: this, duration: _totalDuration)
        ..addListener(_syncOpacity)
        ..addStatusListener(_onStatus);

  final ValueNotifier<double> _opacity = ValueNotifier<double>(0);
  af.Node? _activeNode;
  Timer? _reducedHoldTimer;

  @override
  void initState() {
    super.initState();
    widget.controller._attach(onFlash: _flash, onClear: _clear);
  }

  @override
  void didUpdateWidget(DiaryTocGlowHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller._detach();
      widget.controller._attach(onFlash: _flash, onClear: _clear);
    }
  }

  @override
  void dispose() {
    widget.controller._detach();
    _reducedHoldTimer?.cancel();
    _anim.dispose();
    _opacity.dispose();
    super.dispose();
  }

  void _flash(af.Node node, {required bool reduced}) {
    _reducedHoldTimer?.cancel();
    _reducedHoldTimer = null;
    _anim.stop();

    if (_activeNode != node) {
      setState(() => _activeNode = node);
    }

    if (reduced) {
      _opacity.value = 1;
      _reducedHoldTimer = Timer(ExpressiveMotion.tocGlowHold, () {
        _reducedHoldTimer = null;
        _clear();
      });
      return;
    }

    _opacity.value = 0;
    _anim.forward(from: 0);
  }

  void _clear() {
    _reducedHoldTimer?.cancel();
    _reducedHoldTimer = null;
    _anim.stop();
    _opacity.value = 0;
    if (_activeNode != null && mounted) {
      setState(() => _activeNode = null);
    }
  }

  void _syncOpacity() {
    final t = _anim.value;
    if (t <= _inEnd) {
      final p = (t / _inEnd).clamp(0.0, 1.0);
      _opacity.value = ExpressiveMotion.effects.transform(p);
    } else if (t <= _holdEnd) {
      _opacity.value = 1.0;
    } else {
      final p = ((t - _holdEnd) / (1.0 - _holdEnd)).clamp(0.0, 1.0);
      _opacity.value = 1.0 - Curves.fastOutSlowIn.transform(p);
    }
  }

  void _onStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed) {
      _clear();
    }
  }

  @override
  Widget build(BuildContext context) {
    return DiaryTocGlowScope(
      activeNode: _activeNode,
      opacity: _opacity,
      child: widget.child,
    );
  }
}

/// 按节点定点通知的 [InheritedModel]：只有目标节点与上一个发光节点重建，
/// 其余标题块完全不受影响。
class DiaryTocGlowScope extends InheritedModel<af.Node> {
  const DiaryTocGlowScope({
    super.key,
    required this.activeNode,
    required this.opacity,
    required super.child,
  });

  final af.Node? activeNode;
  final ValueListenable<double> opacity;

  /// 只在 [node] 成为或离开当前发光节点时建立依赖并通知。
  static ValueListenable<double>? watchForNode(
    BuildContext context,
    af.Node node,
  ) {
    final scope = InheritedModel.inheritFrom<DiaryTocGlowScope>(
      context,
      aspect: node,
    );
    if (scope == null || !identical(scope.activeNode, node)) return null;
    return scope.opacity;
  }

  @override
  bool updateShouldNotify(DiaryTocGlowScope oldWidget) =>
      !identical(oldWidget.activeNode, activeNode) ||
      oldWidget.opacity != opacity;

  @override
  bool updateShouldNotifyDependent(
    DiaryTocGlowScope oldWidget,
    Set<af.Node> dependencies,
  ) {
    final prev = oldWidget.activeNode;
    final next = activeNode;
    if (prev != null && dependencies.contains(prev)) return true;
    if (next != null && dependencies.contains(next)) return true;
    return false;
  }
}

/// 永久挂在标题文字背后的微光绘制容器：闲置时 painter 为 null，零额外开销；
/// 发光时在文字后方外扩画圆角 `primaryContainer` 胶囊（不改变标题几何，也
/// 不会重建或卸载内部的 `AppFlowyRichText`）。
class DiaryHeadingGlowBackdrop extends StatelessWidget {
  const DiaryHeadingGlowBackdrop({
    super.key,
    required this.node,
    required this.child,
  });

  final af.Node node;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final opacity = DiaryTocGlowScope.watchForNode(context, node);
    final CustomPainter? painter;
    if (opacity == null) {
      painter = null;
    } else {
      final theme = Theme.of(context);
      final isDark = theme.brightness == Brightness.dark;
      final baseColor = theme.colorScheme.primaryContainer.withValues(
        alpha: isDark ? 0.72 : 0.78,
      );
      painter = _HeadingGlowPainter(
        opacity: opacity,
        color: baseColor,
        horizontalOutset: AppPlatform.isDesktop ? 12 : 10,
        verticalOutset: 6,
        radius: 14,
      );
    }
    return CustomPaint(painter: painter, child: child);
  }
}

class _HeadingGlowPainter extends CustomPainter {
  _HeadingGlowPainter({
    required this.opacity,
    required this.color,
    required this.horizontalOutset,
    required this.verticalOutset,
    required this.radius,
  }) : super(repaint: opacity);

  final ValueListenable<double> opacity;
  final Color color;
  final double horizontalOutset;
  final double verticalOutset;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final alpha = opacity.value.clamp(0.0, 1.0);
    if (alpha <= 0.001 || size.isEmpty) return;
    final rect = Rect.fromLTRB(
      -horizontalOutset,
      -verticalOutset,
      size.width + horizontalOutset,
      size.height + verticalOutset,
    );
    final paint = Paint()
      ..color = color.withValues(alpha: color.a * alpha)
      ..style = PaintingStyle.fill;
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, Radius.circular(radius)),
      paint,
    );
  }

  @override
  bool shouldRepaint(_HeadingGlowPainter oldDelegate) =>
      oldDelegate.opacity != opacity ||
      oldDelegate.color != color ||
      oldDelegate.horizontalOutset != horizontalOutset ||
      oldDelegate.verticalOutset != verticalOutset ||
      oldDelegate.radius != radius;
}
