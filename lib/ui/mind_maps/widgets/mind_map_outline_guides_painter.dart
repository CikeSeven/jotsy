import 'package:flutter/material.dart';

/// 大纲视图中一行左侧的层级引导竖线几何描述与绘制器。
///
/// 输入：当前行深度 [depth]、前一行深度 [previousDepth]、后一行深度
/// [nextDepth]、线条颜色 [color] 以及与 `MindMapOutlineRow` 共用的缩进 /
/// 留白常量。输出：为每一列祖先层级 `1 .. depth - 1` 计算并绘制垂直引导线，
/// 使深层嵌套时同一层级的节点与各自所属分支一目了然。
///
/// 规则：
/// - 中心主题（depth 0）唯一且涵盖整棵树，不在第 0 列画贯穿全文的竖线；
///   竖线从一级主题（level = 1）的行首图标中心下方起画；
/// - 在前序遍历的可见行序列中，某行处于 `level` 层祖先的子树内当且仅当
///   `1 <= level < depth`；
/// - `level >= previousDepth` 表示该列竖线在本行起点开始（顶部内缩并圆角）；
///   `level >= nextDepth` 表示该列竖线在本行终点收束（底部内缩并圆角）；
/// - 跨行衔接的端点在颜色不透明时微幅重叠（0.5dp），消除小数倍率屏上的
///   子像素断缝；半透明颜色不重叠以避免接缝变深。
@immutable
final class MindMapOutlineGuideSegment {
  const MindMapOutlineGuideSegment({
    required this.level,
    required this.x,
    required this.top,
    required this.bottom,
    required this.starts,
    required this.ends,
  });

  /// 该竖线对应的祖先层级（>= 1）。
  final int level;

  /// 竖线水平中心坐标（对齐该层祖先的行首折叠箭头 / 圆点中心）。
  final double x;

  /// 竖线顶部 y 坐标。
  final double top;

  /// 竖线底部 y 坐标。
  final double bottom;

  /// 是否在本行起始（决定顶部是否圆角收口）。
  final bool starts;

  /// 是否在本行结束（决定底部是否圆角收口）。
  final bool ends;

  @override
  bool operator ==(Object other) =>
      other is MindMapOutlineGuideSegment &&
      other.level == level &&
      other.x == x &&
      other.top == top &&
      other.bottom == bottom &&
      other.starts == starts &&
      other.ends == ends;

  @override
  int get hashCode => Object.hash(level, x, top, bottom, starts, ends);

  @override
  String toString() =>
      'MindMapOutlineGuideSegment(level: $level, x: $x, '
      'top: $top, bottom: $bottom, starts: $starts, ends: $ends)';
}

/// 大纲单行左侧层级竖线的 [CustomPainter]。
class MindMapOutlineGuidesPainter extends CustomPainter {
  const MindMapOutlineGuidesPainter({
    required this.depth,
    required this.previousDepth,
    required this.nextDepth,
    required this.color,
    this.indentStep = defaultIndentStep,
    this.leadingCenterOffset = defaultLeadingCenterOffset,
    this.strokeWidth = defaultStrokeWidth,
    this.startInset = defaultStartInset,
    this.endInset = defaultEndInset,
  });

  static const double defaultIndentStep = 22;
  static const double defaultLeadingCenterOffset = 18;
  static const double defaultStrokeWidth = 1.5;
  static const double defaultStartInset = 2;
  static const double defaultEndInset = 4;

  /// 不透明竖线在跨行衔接端点的重叠量，用于消除非整数 DPR 下的 1px 断缝。
  static const double _opaqueSeamOverlap = 0.5;

  final int depth;
  final int previousDepth;
  final int nextDepth;
  final Color color;
  final double indentStep;
  final double leadingCenterOffset;
  final double strokeWidth;
  final double startInset;
  final double endInset;

  /// 计算 [level] 层祖先对应的竖线中心 X 坐标。
  double guideX(int level) => level * indentStep + leadingCenterOffset;

  /// 计算本行在 [size] 范围内应绘制的所有竖线段（纯计算，供绘制与测试共用）。
  List<MindMapOutlineGuideSegment> computeSegments(Size size) {
    if (depth < 2 || size.isEmpty || strokeWidth <= 0) {
      return const <MindMapOutlineGuideSegment>[];
    }
    final halfWidth = strokeWidth / 2;
    // 仅在不透明时微幅重叠跨行接缝；半透明颜色若重叠会导致接缝处叠色变深。
    final overlap = color.a >= 0.999 ? _opaqueSeamOverlap : 0.0;
    final segments = <MindMapOutlineGuideSegment>[];
    for (var level = 1; level < depth; level++) {
      final x = guideX(level);
      if (x + halfWidth > size.width) break;
      final starts = level >= previousDepth;
      final ends = level >= nextDepth;
      final top = starts ? startInset : -overlap;
      final bottom = ends ? size.height - endInset : size.height + overlap;
      if (bottom <= top) continue;
      segments.add(
        MindMapOutlineGuideSegment(
          level: level,
          x: x,
          top: top,
          bottom: bottom,
          starts: starts,
          ends: ends,
        ),
      );
    }
    return segments;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final segments = computeSegments(size);
    if (segments.isEmpty) return;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;
    final halfWidth = strokeWidth / 2;
    final cap = Radius.circular(halfWidth);
    for (final segment in segments) {
      final rect = RRect.fromLTRBAndCorners(
        segment.x - halfWidth,
        segment.top,
        segment.x + halfWidth,
        segment.bottom,
        topLeft: segment.starts ? cap : Radius.zero,
        topRight: segment.starts ? cap : Radius.zero,
        bottomLeft: segment.ends ? cap : Radius.zero,
        bottomRight: segment.ends ? cap : Radius.zero,
      );
      canvas.drawRRect(rect, paint);
    }
  }

  @override
  bool shouldRepaint(MindMapOutlineGuidesPainter oldDelegate) =>
      oldDelegate.depth != depth ||
      oldDelegate.previousDepth != previousDepth ||
      oldDelegate.nextDepth != nextDepth ||
      oldDelegate.color != color ||
      oldDelegate.indentStep != indentStep ||
      oldDelegate.leadingCenterOffset != leadingCenterOffset ||
      oldDelegate.strokeWidth != strokeWidth ||
      oldDelegate.startInset != startInset ||
      oldDelegate.endInset != endInset;
}
