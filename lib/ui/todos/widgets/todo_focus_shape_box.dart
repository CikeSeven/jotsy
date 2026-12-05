import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../../app/theme/expressive_motion.dart';
import '../models/todo_focus_settings.dart';
import 'todo_focus_shapes.dart';

/// 一块有机形状的实色底（今天视图专注卡的图标底与开始按钮），形状取专注
/// 页同一套 [TodoFocusShapes]。
///
/// [shape] 或 [color] 变了时从此刻的样子形变过去：逐点插值半径、顺势转小半
/// 圈落稳，颜色同步渐变；曲线是 [ExpressiveMotion.spatial]（略带过冲）。
/// 形变途中再换目标时从当前插值出发，不跳变。减少动画时直接换。
class TodoFocusShapeBox extends StatefulWidget {
  const TodoFocusShapeBox({
    super.key,
    required this.shape,
    required this.color,
    required this.size,
    this.child,
  });

  final TodoFocusShape shape;
  final Color color;
  final double size;

  /// 画在形状中间（图标）。
  final Widget? child;

  @override
  State<TodoFocusShapeBox> createState() => _TodoFocusShapeBoxState();
}

class _TodoFocusShapeBoxState extends State<TodoFocusShapeBox>
    with SingleTickerProviderStateMixin {
  late final AnimationController _morph = AnimationController(
    vsync: this,
    value: 1,
  );
  late Float32List _from = TodoFocusShapes.radiiOf(widget.shape);
  late Float32List _to = _from;
  late Color _fromColor = widget.color;

  @override
  void didUpdateWidget(covariant TodoFocusShapeBox oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.shape == widget.shape && oldWidget.color == widget.color) {
      return;
    }
    final t = _progress;
    _from = _lerpRadii(_from, _to, t);
    _fromColor = Color.lerp(_fromColor, oldWidget.color, t.clamp(0, 1))!;
    _to = TodoFocusShapes.radiiOf(widget.shape);
    final duration = ExpressiveMotion.duration(context, ExpressiveMotion.long);
    if (duration == Duration.zero) {
      _morph.value = 1;
      return;
    }
    _morph
      ..duration = duration
      ..forward(from: 0);
  }

  @override
  void dispose() {
    _morph.dispose();
    super.dispose();
  }

  double get _progress => ExpressiveMotion.spatial.transform(_morph.value);

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: widget.size,
      child: CustomPaint(
        painter: _ShapePainter(state: this),
        child: Center(child: widget.child),
      ),
    );
  }
}

Float32List _lerpRadii(Float32List a, Float32List b, double t) {
  if (identical(a, b)) return a;
  final out = Float32List(kFocusShapeSamples);
  for (var i = 0; i < kFocusShapeSamples; i++) {
    out[i] = a[i] + (b[i] - a[i]) * t;
  }
  return out;
}

class _ShapePainter extends CustomPainter {
  _ShapePainter({required this.state}) : super(repaint: state._morph);

  final _TodoFocusShapeBoxState state;

  @override
  void paint(Canvas canvas, Size size) {
    final t = state._progress;
    final radii = _lerpRadii(state._from, state._to, t);
    final color = Color.lerp(
      state._fromColor,
      state.widget.color,
      t.clamp(0, 1),
    )!;
    // 形变时顺势转小半圈落稳：形状像被“拧”过去，而不是原地鼓胀。
    final rotation = (1 - t) * -0.6;
    final path = TodoFocusShapes.buildPath(
      radii,
      cx: size.width / 2,
      cy: size.height / 2,
      radius: size.shortestSide / 2,
      rotation: rotation,
    );
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant _ShapePainter oldDelegate) => true;
}
