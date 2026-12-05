/// 正文引用评论标注的纯画布绘制算法与几何热区计算。
///
/// 视觉设计（对齐 DESIGN.md 出版物式克制美学）：
/// - 文字下方：极轻的主题色底纹微晕（重叠评论适度加深一档），跳转定位时平滑
///   浮现 `primaryContainer` 呼吸微光；
/// - 基线下方：圆头虚线下划线（重叠区间先并集再画，不叠画、不错位）；
/// - 句尾角标：自适应排版——行尾/段尾有余白时画成紧邻句尾的精致圆角批注胶囊
///   （单条为矢量气泡标，多条显示数字），行中紧挨下文时自动收敛为带表面光环的
///   右上角标，绝不遮挡正文阅读。
///
/// 不修改文档文本与 UTF-16 偏移，也不触发任何编辑器重建。
library;

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../controllers/diary_comment_quote_anchor.dart';
import '../../controllers/diary_quote_annotation_controller.dart';

/// 引用标注在不同主题与编辑态下的语义配色快照（全部取自 `ColorScheme`）。
@immutable
class DiaryQuotePaintPalette {
  const DiaryQuotePaintPalette({
    required this.tintColor,
    required this.overlapTintColor,
    required this.hoverTintColor,
    required this.glowTintColor,
    required this.underlineColor,
    required this.underlineActiveColor,
    required this.badgeFill,
    required this.badgeBorder,
    required this.badgeForeground,
    required this.badgeActiveFill,
    required this.badgeActiveForeground,
    required this.badgeHalo,
  });

  factory DiaryQuotePaintPalette.of(ColorScheme scheme, {bool subtle = false}) {
    final dark = scheme.brightness == Brightness.dark;
    return DiaryQuotePaintPalette(
      tintColor: scheme.primary.withValues(
        alpha: dark ? (subtle ? 0.075 : 0.13) : (subtle ? 0.048 : 0.085),
      ),
      overlapTintColor: scheme.primary.withValues(
        alpha: dark ? (subtle ? 0.125 : 0.20) : (subtle ? 0.088 : 0.145),
      ),
      hoverTintColor: scheme.primaryContainer.withValues(
        alpha: dark ? 0.42 : 0.54,
      ),
      glowTintColor: scheme.primaryContainer.withValues(
        alpha: dark ? 0.72 : 0.80,
      ),
      underlineColor: scheme.primary.withValues(
        alpha: dark ? (subtle ? 0.48 : 0.72) : (subtle ? 0.42 : 0.64),
      ),
      underlineActiveColor: scheme.primary,
      badgeFill: scheme.primaryContainer,
      badgeBorder: scheme.primary.withValues(alpha: dark ? 0.54 : 0.44),
      badgeForeground: scheme.onPrimaryContainer,
      badgeActiveFill: scheme.primary,
      badgeActiveForeground: scheme.onPrimary,
      badgeHalo: scheme.surface,
    );
  }

  final Color tintColor;
  final Color overlapTintColor;
  final Color hoverTintColor;
  final Color glowTintColor;
  final Color underlineColor;
  final Color underlineActiveColor;
  final Color badgeFill;
  final Color badgeBorder;
  final Color badgeForeground;
  final Color badgeActiveFill;
  final Color badgeActiveForeground;
  final Color badgeHalo;

  @override
  bool operator ==(Object other) =>
      other is DiaryQuotePaintPalette &&
      other.tintColor == tintColor &&
      other.overlapTintColor == overlapTintColor &&
      other.hoverTintColor == hoverTintColor &&
      other.glowTintColor == glowTintColor &&
      other.underlineColor == underlineColor &&
      other.underlineActiveColor == underlineActiveColor &&
      other.badgeFill == badgeFill &&
      other.badgeBorder == badgeBorder &&
      other.badgeForeground == badgeForeground &&
      other.badgeActiveFill == badgeActiveFill &&
      other.badgeActiveForeground == badgeActiveForeground &&
      other.badgeHalo == badgeHalo;

  @override
  int get hashCode => Object.hash(
    tintColor,
    overlapTintColor,
    hoverTintColor,
    glowTintColor,
    underlineColor,
    underlineActiveColor,
    badgeFill,
    badgeBorder,
    badgeForeground,
    badgeActiveFill,
    badgeActiveForeground,
    badgeHalo,
  );
}

/// 节点上已解析的引用几何结果（供底层微晕、顶层虚线角标与热区登记共用）。
class DiaryQuoteNodeLayout {
  const DiaryQuoteNodeLayout({
    required this.underlayIntervals,
    required this.underlineRects,
    required this.activeUnderlineRects,
    required this.glowRects,
    required this.badges,
    required this.hitRegions,
  });

  final List<({Rect rect, Color color})> underlayIntervals;
  final List<Rect> underlineRects;
  final List<Rect> activeUnderlineRects;
  final List<Rect> glowRects;
  final List<DiaryQuoteBadgeSpec> badges;
  final List<DiaryQuoteHitRegion> hitRegions;
}

/// 单个聚类后的句尾批注角标绘制规格（段落局部坐标）。
@immutable
class DiaryQuoteBadgeSpec {
  const DiaryQuoteBadgeSpec({
    required this.rect,
    required this.count,
    required this.inline,
    required this.active,
    required this.glowBoost,
  });

  final Rect rect;
  final int count;
  final bool inline;
  final bool active;
  final double glowBoost;
}

/// 计算单块全部引用标注的绘制几何与点击热区（段落局部坐标）。
DiaryQuoteNodeLayout computeDiaryQuoteNodeLayout({
  required RenderParagraph paragraph,
  required String plainText,
  required List<DiaryQuoteNodeSpan> spans,
  required DiaryQuotePaintPalette palette,
  required double scaledFirstLineIndent,
  required TextDirection indentDirection,
  required Set<String> hoveredCommentIds,
  required String? glowingCommentId,
  required double glowOpacity,
}) {
  final length = plainText.length;
  final maxW = paragraph.size.width;
  final clampedSpans = <DiaryQuoteNodeSpan>[
    for (final span in spans)
      if (span.start < length && span.end > span.start)
        DiaryQuoteNodeSpan(
          commentId: span.commentId,
          node: span.node,
          start: span.start.clamp(0, length),
          end: span.end.clamp(0, length),
          isEndOfQuote: span.isEndOfQuote,
        ),
  ];
  if (clampedSpans.isEmpty) {
    return const DiaryQuoteNodeLayout(
      underlayIntervals: <({Rect rect, Color color})>[],
      underlineRects: <Rect>[],
      activeUnderlineRects: <Rect>[],
      glowRects: <Rect>[],
      badges: <DiaryQuoteBadgeSpec>[],
      hitRegions: <DiaryQuoteHitRegion>[],
    );
  }

  List<Rect> boxesOf(int start, int end) {
    final raw = paragraph.getBoxesForSelection(
      TextSelection(baseOffset: start, extentOffset: end),
      boxHeightStyle: ui.BoxHeightStyle.tight,
    );
    final rects = <Rect>[];
    for (var i = 0; i < raw.length; i++) {
      var rect = raw[i].toRect();
      // 段首首行缩进占位：从第一个字框起始边裁掉缩进宽度，使下划线与底纹
      // 严丝合缝从首字开始。
      if (start == 0 && i == 0 && scaledFirstLineIndent > 0) {
        if (indentDirection == TextDirection.rtl) {
          final nextRight = rect.right - scaledFirstLineIndent;
          if (nextRight > rect.left) {
            rect = Rect.fromLTRB(rect.left, rect.top, nextRight, rect.bottom);
          }
        } else {
          final nextLeft = rect.left + scaledFirstLineIndent;
          if (nextLeft < rect.right) {
            rect = Rect.fromLTRB(nextLeft, rect.top, rect.right, rect.bottom);
          }
        }
      }
      final clippedLeft = rect.left.clamp(0.0, maxW);
      final clippedRight = rect.right.clamp(clippedLeft, maxW);
      if (clippedRight - clippedLeft <= 0.1 || rect.height <= 0.1) continue;
      rects.add(
        Rect.fromLTRB(clippedLeft, rect.top, clippedRight, rect.bottom),
      );
    }
    return _mergeSameLineRects(rects);
  }

  // 1. 切分无重叠原子区间用于底纹微晕（避免重叠区间重复叠绘导致边缘发花）。
  final points = <int>{};
  for (final s in clampedSpans) {
    points
      ..add(s.start)
      ..add(s.end);
  }
  final sortedPoints = points.toList()..sort();

  final underlayIntervals = <({Rect rect, Color color})>[];
  final unionRanges = <(int, int)>[];
  for (var i = 0; i + 1 < sortedPoints.length; i++) {
    final a = sortedPoints[i];
    final b = sortedPoints[i + 1];
    if (b <= a) continue;
    var depth = 0;
    var hovered = false;
    for (final s in clampedSpans) {
      if (s.start <= a && s.end >= b) {
        depth++;
        if (hoveredCommentIds.contains(s.commentId)) hovered = true;
      }
    }
    if (depth == 0) continue;
    if (unionRanges.isNotEmpty && unionRanges.last.$2 == a) {
      unionRanges.last = (unionRanges.last.$1, b);
    } else {
      unionRanges.add((a, b));
    }
    final color = hovered
        ? palette.hoverTintColor
        : (depth >= 2 ? palette.overlapTintColor : palette.tintColor);
    for (final rect in boxesOf(a, b)) {
      underlayIntervals.add((rect: rect, color: color));
    }
  }

  // 2. 合并后的统一虚线下划线区域。
  final underlineRects = <Rect>[
    for (final (a, b) in unionRanges) ...boxesOf(a, b),
  ];

  // 3. 逐条收集每段引用几何，并按需产出悬停/微光强调与句尾角标。
  final spanBoxes = <DiaryQuoteNodeSpan, List<Rect>>{};
  final activeUnderlineRects = <Rect>[];
  final glowRects = <Rect>[];

  for (final span in clampedSpans) {
    final rects = boxesOf(span.start, span.end);
    spanBoxes[span] = rects;
    final isGlowing = glowingCommentId == span.commentId && glowOpacity > 0.001;
    final isHovered = hoveredCommentIds.contains(span.commentId);
    if (isGlowing) {
      glowRects.addAll(rects);
    }
    if (isGlowing || isHovered) {
      activeUnderlineRects.addAll(rects);
    }
  }

  // 4. 句尾批注角标聚类：终点相同或相距 <= 2 码元的引用合并成一个计数角标。
  final endSpans = <DiaryQuoteNodeSpan>[
    for (final span in clampedSpans)
      if (span.isEndOfQuote && (spanBoxes[span]?.isNotEmpty ?? false)) span,
  ]..sort((a, b) => a.end.compareTo(b.end));

  final badgeGroups = <List<DiaryQuoteNodeSpan>>[];
  for (final span in endSpans) {
    if (badgeGroups.isNotEmpty &&
        (span.end - badgeGroups.last.last.end).abs() <= 2) {
      badgeGroups.last.add(span);
    } else {
      badgeGroups.add(<DiaryQuoteNodeSpan>[span]);
    }
  }

  final badges = <DiaryQuoteBadgeSpec>[];
  final badgeRectByCommentId = <String, Rect>{};
  final badgeRegionByGroup = <DiaryQuoteHitRegion>[];

  for (final group in badgeGroups) {
    final anchor = group.last;
    final rects = spanBoxes[anchor]!;
    final lastBox = rects.last;
    final ids = <String>[
      for (final s in group)
        if (s.commentId.isNotEmpty) s.commentId,
    ];
    final count = ids.length;
    final hasGlow = glowingCommentId != null && ids.contains(glowingCommentId);
    final hasHover = ids.any(hoveredCommentIds.contains);
    final active = (hasGlow && glowOpacity > 0.05) || hasHover;

    final inlineFits = _hasInlineTrailingRoom(
      paragraph: paragraph,
      plainText: plainText,
      endOffset: anchor.end,
      lastBox: lastBox,
      count: count,
      maxWidth: maxW,
    );
    final badgeRect = _computeBadgeRect(
      lastBox: lastBox,
      count: count,
      inline: inlineFits,
      maxWidth: maxW,
    );
    badges.add(
      DiaryQuoteBadgeSpec(
        rect: badgeRect,
        count: count,
        inline: inlineFits,
        active: active,
        glowBoost: hasGlow ? glowOpacity : 0.0,
      ),
    );
    for (final id in ids) {
      badgeRectByCommentId[id] = badgeRect;
    }
    badgeRegionByGroup.add(
      DiaryQuoteHitRegion(
        commentIds: List<String>.unmodifiable(ids),
        textRects: const <Rect>[],
        badgeRect: badgeRect,
      ),
    );
  }

  final hitRegions = <DiaryQuoteHitRegion>[
    ...badgeRegionByGroup,
    for (final span in clampedSpans)
      if (spanBoxes[span] case final rects? when rects.isNotEmpty)
        DiaryQuoteHitRegion(
          commentIds: <String>[span.commentId],
          textRects: rects,
          badgeRect: span.isEndOfQuote
              ? badgeRectByCommentId[span.commentId]
              : null,
        ),
  ];

  return DiaryQuoteNodeLayout(
    underlayIntervals: underlayIntervals,
    underlineRects: underlineRects,
    activeUnderlineRects: activeUnderlineRects,
    glowRects: glowRects,
    badges: badges,
    hitRegions: hitRegions,
  );
}

/// 在文字下方绘制柔和底纹微晕与定位到达时的呼吸微光。
void paintDiaryQuoteUnderlay(
  Canvas canvas,
  Offset origin,
  DiaryQuoteNodeLayout layout,
  DiaryQuotePaintPalette palette, {
  required double glowOpacity,
}) {
  if (layout.underlayIntervals.isEmpty && layout.glowRects.isEmpty) return;

  final fillPaint = Paint()..isAntiAlias = true;
  for (final item in layout.underlayIntervals) {
    final shifted = item.rect.shift(origin);
    fillPaint.color = item.color;
    canvas.drawRRect(
      RRect.fromRectAndRadius(shifted, const Radius.circular(3)),
      fillPaint,
    );
  }

  if (layout.glowRects.isNotEmpty && glowOpacity > 0.001) {
    final glowColor = palette.glowTintColor.withValues(
      alpha: palette.glowTintColor.a * glowOpacity.clamp(0.0, 1.0),
    );
    fillPaint.color = glowColor;
    for (final rect in layout.glowRects) {
      final inflated = Rect.fromLTRB(
        rect.left - 1.5,
        rect.top - 1.0,
        rect.right + 1.5,
        rect.bottom + 1.0,
      ).shift(origin);
      canvas.drawRRect(
        RRect.fromRectAndRadius(inflated, const Radius.circular(4.5)),
        fillPaint,
      );
    }
  }
}

/// 在文字前景绘制虚线下划线与句尾批注角标。
void paintDiaryQuoteOverlay(
  Canvas canvas,
  Offset origin,
  Size paragraphSize,
  DiaryQuoteNodeLayout layout,
  DiaryQuotePaintPalette palette,
) {
  if (layout.underlineRects.isEmpty && layout.badges.isEmpty) return;

  final baseLinePaint = Paint()
    ..color = palette.underlineColor
    ..strokeWidth = 1.35
    ..strokeCap = StrokeCap.round
    ..style = PaintingStyle.stroke
    ..isAntiAlias = true;

  for (final rect in layout.underlineRects) {
    final y = origin.dy + math.min(rect.bottom + 1.6, paragraphSize.height + 2);
    _drawDashedLine(
      canvas,
      startX: origin.dx + rect.left + 0.5,
      endX: origin.dx + rect.right - 0.5,
      y: y,
      paint: baseLinePaint,
      dash: 3.2,
      gap: 2.5,
    );
  }

  if (layout.activeUnderlineRects.isNotEmpty) {
    final activeLinePaint = Paint()
      ..color = palette.underlineActiveColor
      ..strokeWidth = 1.65
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke
      ..isAntiAlias = true;
    for (final rect in layout.activeUnderlineRects) {
      final y =
          origin.dy + math.min(rect.bottom + 1.6, paragraphSize.height + 2);
      _drawDashedLine(
        canvas,
        startX: origin.dx + rect.left + 0.5,
        endX: origin.dx + rect.right - 0.5,
        y: y,
        paint: activeLinePaint,
        dash: 3.2,
        gap: 2.5,
      );
    }
  }

  for (final badge in layout.badges) {
    _paintBadge(canvas, origin, badge, palette);
  }
}

void _drawDashedLine(
  Canvas canvas, {
  required double startX,
  required double endX,
  required double y,
  required Paint paint,
  required double dash,
  required double gap,
}) {
  if (endX <= startX) return;
  var x = startX;
  while (x < endX) {
    final next = math.min(x + dash, endX);
    canvas.drawLine(Offset(x, y), Offset(next, y), paint);
    x += dash + gap;
  }
}

void _paintBadge(
  Canvas canvas,
  Offset origin,
  DiaryQuoteBadgeSpec spec,
  DiaryQuotePaintPalette palette,
) {
  var rect = spec.rect.shift(origin);
  if (spec.glowBoost > 0.01) {
    final expand = 0.8 * spec.glowBoost;
    rect = rect.inflate(expand);
  }
  final radius = Radius.circular(rect.height / 2);
  final rrect = RRect.fromRectAndRadius(rect, radius);

  // 行中右上角标描一圈极细表面光环，干净脱离邻字笔画。
  if (!spec.inline) {
    final haloPaint = Paint()
      ..color = palette.badgeHalo
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..isAntiAlias = true;
    canvas.drawRRect(rrect.inflate(0.5), haloPaint);
  }

  final fillPaint = Paint()
    ..color = spec.active ? palette.badgeActiveFill : palette.badgeFill
    ..style = PaintingStyle.fill
    ..isAntiAlias = true;
  canvas.drawRRect(rrect, fillPaint);

  if (!spec.active) {
    final borderPaint = Paint()
      ..color = palette.badgeBorder
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.85
      ..isAntiAlias = true;
    canvas.drawRRect(rrect, borderPaint);
  }

  final fg = spec.active
      ? palette.badgeActiveForeground
      : palette.badgeForeground;

  if (spec.count <= 1) {
    _paintMicroBubbleIcon(canvas, rect.center, rect.height, fg);
  } else {
    final label = spec.count > 9 ? '9+' : '${spec.count}';
    final tp = TextPainter(
      text: TextSpan(
        text: label,
        style: TextStyle(
          color: fg,
          fontSize: spec.inline ? 9.5 : 8.5,
          fontWeight: FontWeight.w700,
          height: 1.0,
          fontFeatures: const <ui.FontFeature>[ui.FontFeature.tabularFigures()],
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(
      canvas,
      Offset(rect.center.dx - tp.width / 2, rect.center.dy - tp.height / 2),
    );
  }
}

/// 在角标中心手绘一枚极简圆润对话气泡矢量标（零字体依赖，全平台像素锐利）。
void _paintMicroBubbleIcon(
  Canvas canvas,
  Offset center,
  double badgeHeight,
  Color color,
) {
  final s = badgeHeight * 0.44;
  final w = s * 1.15;
  final h = s * 0.84;
  final body = RRect.fromRectAndRadius(
    Rect.fromCenter(
      center: Offset(center.dx, center.dy - h * 0.08),
      width: w,
      height: h,
    ),
    Radius.circular(h * 0.38),
  );
  final paint = Paint()
    ..color = color
    ..style = PaintingStyle.fill
    ..isAntiAlias = true;
  canvas.drawRRect(body, paint);

  // 左下角精致小尖尾。
  final tail = Path()
    ..moveTo(body.left + w * 0.24, body.bottom - 0.5)
    ..lineTo(body.left + w * 0.14, body.bottom + h * 0.30)
    ..lineTo(body.left + w * 0.52, body.bottom - 0.5)
    ..close();
  canvas.drawPath(tail, paint);
}

bool _hasInlineTrailingRoom({
  required RenderParagraph paragraph,
  required String plainText,
  required int endOffset,
  required Rect lastBox,
  required int count,
  required double maxWidth,
}) {
  final neededWidth = _badgeWidth(count: count, inline: true);
  if (lastBox.right + 4.0 + neededWidth > maxWidth + 6.0) {
    return false;
  }
  if (endOffset >= plainText.length) return true;
  if (plainText.codeUnitAt(endOffset) == 0x0A) return true;

  // 若紧跟在引用后面的下一个字符已经折到下一行，说明当前行尾是空白，可放行内角标。
  final nextBoxes = paragraph.getBoxesForSelection(
    TextSelection(baseOffset: endOffset, extentOffset: endOffset + 1),
    boxHeightStyle: ui.BoxHeightStyle.tight,
  );
  if (nextBoxes.isEmpty) return true;
  final nextRect = nextBoxes.first.toRect();
  return nextRect.top >= lastBox.bottom - 2.0;
}

double _badgeWidth({required int count, required bool inline}) {
  final h = inline ? 15.0 : 12.5;
  if (count <= 1) return h;
  if (count <= 9) return inline ? 16.5 : 14.0;
  return inline ? 21.0 : 18.0;
}

Rect _computeBadgeRect({
  required Rect lastBox,
  required int count,
  required bool inline,
  required double maxWidth,
}) {
  final h = inline ? 15.0 : 12.5;
  final w = _badgeWidth(count: count, inline: inline);
  if (inline) {
    final left = lastBox.right + 4.0;
    final top = lastBox.center.dy - h / 2;
    return Rect.fromLTWH(left, top, w, h);
  }
  // 行中紧挨后字时作为右上角标悬置，避免覆盖右侧字形。
  final maxLeft = math.max(0.0, maxWidth - w);
  final left = (lastBox.right - w * 0.42).clamp(0.0, maxLeft);
  final top = lastBox.top - h * 0.38;
  return Rect.fromLTWH(left, top, w, h);
}

/// 合并同一视觉行内相邻或轻微相交的字框，避免虚线在字形簇或 BiDi 切分处
/// 断续重启。
List<Rect> _mergeSameLineRects(List<Rect> rects) {
  if (rects.length <= 1) return rects;
  final out = <Rect>[rects.first];
  for (var i = 1; i < rects.length; i++) {
    final next = rects[i];
    final prev = out.last;
    final sameLine =
        (prev.top - next.top).abs() <= 4.0 &&
        (prev.bottom - next.bottom).abs() <= 4.0;
    final touching = next.left <= prev.right + 1.5 && next.right >= prev.left;
    if (sameLine && touching) {
      out.last = Rect.fromLTRB(
        math.min(prev.left, next.left),
        math.min(prev.top, next.top),
        math.max(prev.right, next.right),
        math.max(prev.bottom, next.bottom),
      );
    } else {
      out.add(next);
    }
  }
  return out;
}
