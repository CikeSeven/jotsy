import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// 目录浮动卡片与宽窗口常驻侧栏共用的背景画笔（#406 §3）：
/// - 左侧 2dp 纵向轨道（`outlineVariant`）；
/// - 随滚动同步滑动的 3×18 `primary` 当前段短条；
/// - 悬停 / 滑选 / 键盘聚焦时的高亮胶囊（零水波纹，与弹出菜单同款）。
///
/// 全部在单层 `CustomPaint` 里完成并通过 `repaint` 监听滚动与弹簧控制器，
/// 滚动、滑选与悬停期间列表行零重建。
class DiaryTocTrackPainter extends CustomPainter {
  DiaryTocTrackPainter({
    required this.scrollOffset,
    required this.markerCenterY,
    required this.hasActiveMarker,
    required this.pillTop,
    required this.pillAlpha,
    required this.rowHeight,
    required this.itemCount,
    required this.trackX,
    required this.trackInset,
    required this.pillHorizontalInsetLeft,
    required this.pillHorizontalInsetRight,
    required this.pillRadius,
    required this.trackColor,
    required this.markerColor,
    required this.pillColor,
    required Listenable repaint,
  }) : super(repaint: repaint);

  final double Function() scrollOffset;
  final ValueListenable<double> markerCenterY;
  final ValueListenable<bool> hasActiveMarker;
  final ValueListenable<double> pillTop;
  final ValueListenable<double> pillAlpha;
  final double rowHeight;
  final int itemCount;
  final double trackX;
  final double trackInset;
  final double pillHorizontalInsetLeft;
  final double pillHorizontalInsetRight;
  final double pillRadius;
  final Color trackColor;
  final Color markerColor;
  final Color pillColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (itemCount <= 0 || size.isEmpty) return;
    final scroll = scrollOffset();

    // 1. 高亮胶囊（底层，画在轨道下面或旁边；侧栏时左缘从轨道外 14dp 起）。
    final pAlpha = pillAlpha.value.clamp(0.0, 1.0);
    if (pAlpha > 0.001) {
      final top = pillTop.value - scroll;
      if (top + rowHeight >= -4 && top <= size.height + 4) {
        final pillRect = Rect.fromLTRB(
          pillHorizontalInsetLeft,
          top,
          math.max(
            pillHorizontalInsetLeft,
            size.width - pillHorizontalInsetRight,
          ),
          top + rowHeight,
        );
        final pillPaint = Paint()
          ..color = pillColor.withValues(alpha: pillColor.a * pAlpha)
          ..style = PaintingStyle.fill;
        canvas.drawRRect(
          RRect.fromRectAndRadius(pillRect, Radius.circular(pillRadius)),
          pillPaint,
        );
      }
    }

    // 2. 左侧 2dp 轨道：从第一行内缩 trackInset 贯通到最后一行底端内缩 trackInset。
    final totalHeight = itemCount * rowHeight;
    final trackTop = trackInset - scroll;
    final trackBottom = totalHeight - trackInset - scroll;
    if (trackBottom > trackTop && trackBottom >= 0 && trackTop <= size.height) {
      final trackRect = Rect.fromLTRB(
        trackX,
        trackTop,
        trackX + 2.0,
        trackBottom,
      );
      final trackPaint = Paint()
        ..color = trackColor
        ..style = PaintingStyle.fill;
      canvas.drawRRect(
        RRect.fromRectAndRadius(trackRect, const Radius.circular(1.0)),
        trackPaint,
      );
    }

    // 3. 当前段 3×18 primary 短条（中心对齐轨道水平中心 trackX + 1.0）。
    if (hasActiveMarker.value) {
      final cy = markerCenterY.value - scroll;
      final markerTop = cy - 9.0;
      if (markerTop + 18.0 >= 0 && markerTop <= size.height) {
        final markerRect = Rect.fromLTWH(trackX - 0.5, markerTop, 3.0, 18.0);
        final markerPaint = Paint()
          ..color = markerColor
          ..style = PaintingStyle.fill;
        canvas.drawRRect(
          RRect.fromRectAndRadius(markerRect, const Radius.circular(1.5)),
          markerPaint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(DiaryTocTrackPainter oldDelegate) =>
      oldDelegate.rowHeight != rowHeight ||
      oldDelegate.itemCount != itemCount ||
      oldDelegate.trackX != trackX ||
      oldDelegate.trackInset != trackInset ||
      oldDelegate.pillHorizontalInsetLeft != pillHorizontalInsetLeft ||
      oldDelegate.pillHorizontalInsetRight != pillHorizontalInsetRight ||
      oldDelegate.pillRadius != pillRadius ||
      oldDelegate.trackColor != trackColor ||
      oldDelegate.markerColor != markerColor ||
      oldDelegate.pillColor != pillColor;
}
