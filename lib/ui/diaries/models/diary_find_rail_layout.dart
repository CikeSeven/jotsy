import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../../app/theme/app_breakpoints.dart';
import 'diary_toc.dart';

/// 右侧全文比例关键词定位条的纯几何计算结果（#504）。
///
/// 水平位置规则与 [DiaryTocLayout] 细条保持一致：宽屏留白足够时贴正文列外侧，
/// 窄屏贴右缘且编辑态收窄触控宽度避免抢占行尾光标点按；纵向覆盖浮岛下缘至
/// 底部查找栏上缘之间的可用阅读区，完整表达 0%..100% 全文位置分布。
@immutable
class DiaryFindRailLayout {
  const DiaryFindRailLayout({
    required this.visible,
    required this.placedOutsideColumn,
    required this.railBoxLeft,
    required this.railRightEdge,
    required this.trackTop,
    required this.trackHeight,
    required this.hitRect,
  });

  static const double minTrackHeight = 48.0;
  static const double verticalInset = 12.0;

  final bool visible;
  final bool placedOutsideColumn;
  final double railBoxLeft;
  final double railRightEdge;
  final double trackTop;
  final double trackHeight;
  final Rect hitRect;

  factory DiaryFindRailLayout.compute({
    required Size viewportSize,
    required double topCover,
    required double bottomAvoid,
    required double? contentMaxWidth,
    double contentHorizontalPadding = 16,
    required bool editing,
  }) {
    final w = viewportSize.width;
    final h = viewportSize.height;
    final hasColumnGutter = contentMaxWidth != null && w > contentMaxWidth;
    final rightSpace = hasColumnGutter ? (w - contentMaxWidth) / 2 : 0.0;
    final columnRight = hasColumnGutter
        ? (w + contentMaxWidth) / 2
        : math.max(0.0, w - contentHorizontalPadding);

    final screenSize = AppBreakpoints.classOf(w);
    final placedOutsideColumn =
        screenSize != AppWindowClass.compact &&
        rightSpace >= DiaryTocLayout.minOutsideColumnSpace;

    final double railBoxLeft;
    final double railRightEdge;
    final double hitLeft;
    final double hitWidth;
    if (placedOutsideColumn) {
      railBoxLeft = math.min(
        columnRight + DiaryTocLayout.outsideColumnGap,
        math.max(0.0, w - DiaryTocLayout.railBoxWidth - 8.0),
      );
      railRightEdge = railBoxLeft + DiaryTocLayout.railBoxWidth;
      hitWidth = 36.0;
      hitLeft = (railBoxLeft - 10.0).clamp(0.0, math.max(0.0, w - hitWidth));
    } else {
      railRightEdge = math.max(
        DiaryTocLayout.railBoxWidth,
        w - DiaryTocLayout.edgeRightInset,
      );
      railBoxLeft = railRightEdge - DiaryTocLayout.railBoxWidth;
      hitWidth = editing ? 16.0 : 26.0;
      hitLeft = math.max(0.0, w - hitWidth);
    }

    final trackTop = topCover + verticalInset;
    final trackBottom = h - bottomAvoid - verticalInset;
    final trackHeight = math.max(0.0, trackBottom - trackTop);
    final visible = w > 0 && trackHeight >= minTrackHeight;
    final hitTop = (trackTop - 12.0).clamp(topCover, h);
    final hitBottom = (trackTop + trackHeight + 12.0).clamp(hitTop, h);

    return DiaryFindRailLayout(
      visible: visible,
      placedOutsideColumn: placedOutsideColumn,
      railBoxLeft: railBoxLeft,
      railRightEdge: railRightEdge,
      trackTop: trackTop,
      trackHeight: trackHeight,
      hitRect: Rect.fromLTRB(hitLeft, hitTop, hitLeft + hitWidth, hitBottom),
    );
  }

  /// 将覆盖层局部纵坐标 [overlayY] 换算为全文归一化比例 `0.0..1.0`。
  double fractionForOverlayY(double overlayY) {
    if (trackHeight <= 0) return 0.0;
    return ((overlayY - trackTop) / trackHeight).clamp(0.0, 1.0);
  }
}
