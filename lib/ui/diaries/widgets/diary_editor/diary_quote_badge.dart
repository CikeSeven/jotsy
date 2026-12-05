/// 正文引用评论句尾角标（“评论图钉”）的排版几何与绘制。
///
/// 造型：圆润气泡收尖一角，尖角正指引用句尾；单条内绘三点（与选区菜单
/// 「引用评论」的 `commentDots` 同义），多条显示数字。没有描边与光环，只靠
/// 极轻投影从正文里浮起来。
///
/// 定位（段落局部坐标，只读排版结果，不改正文偏移）：
/// - 句尾后面是空白（段尾、换行符前、下一字已折行）且右侧放得下：贴着句尾
///   做上标，不压任何字；
/// - 行中紧挨下文：抬进行间留白，尖角落在两字交界处，只轻擦下一字左上角；
/// - 右侧放不下：镜像为右下尖角，悬在最后一个字的右上方；
/// - 全角句末标点（。，、；：！？）墨迹在左半格，图钉内收进右半格空白。
library;

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// 单个聚类后的句尾角标绘制规格（段落局部坐标）。
@immutable
class DiaryQuoteBadgeSpec {
  const DiaryQuoteBadgeSpec({
    required this.rect,
    required this.count,
    required this.inline,
    required this.mirrored,
    required this.active,
    required this.glowBoost,
  });

  /// 图钉外框；尖角为 [rect] 的左下角（[mirrored] 时为右下角）。
  final Rect rect;
  final int count;

  /// 句尾后有余白、作为上标紧贴句尾；否则为抬高的行中角标。
  final bool inline;

  /// 右侧放不下时尖角改到右下，图钉向左展开。
  final bool mirrored;
  final bool active;
  final double glowBoost;

  /// 尖角锚点：引用句尾在图钉上的落点。
  Offset get tip => mirrored ? rect.bottomRight : rect.bottomLeft;
}

/// 全角句末 / 句中标点：墨迹集中在字格左下，右半格可让图钉内收。
const Set<int> _tuckablePunctuation = <int>{
  0x3002, // 。
  0xFF0C, // ，
  0x3001, // 、
  0xFF1B, // ；
  0xFF1A, // ：
  0xFF01, // ！
  0xFF1F, // ？
  0xFF0E, // ．
};

/// 按句尾所在行的排版结果计算图钉位置与形态。
///
/// [lastBox] 是该条引用最后一行合并后的紧致字框，[endOffset] 为引用终点。
DiaryQuoteBadgeSpec layoutDiaryQuoteBadge({
  required RenderParagraph paragraph,
  required String plainText,
  required int endOffset,
  required Rect lastBox,
  required int count,
  required bool active,
  required double glowBoost,
}) {
  final lineWidth = diaryQuoteLineWidthOf(paragraph);
  // 图钉高度随字号走（紧致字框约为 1.2 倍字号），设置里调大字号时同比放大。
  final h = (lastBox.height * 0.66).clamp(11.0, 16.0);
  final w = _pinWidth(h, count);

  final tipX =
      lastBox.right - _punctuationTuck(paragraph, plainText, endOffset);
  final trailingRoom = _hasTrailingSpace(
    paragraph: paragraph,
    plainText: plainText,
    endOffset: endOffset,
    lastBox: lastBox,
  );

  // 右侧可越过行宽一点点：编辑器两侧还有页边距，尖角紧贴句尾比强行镜像好看。
  const overflowAllowance = 4.0;
  final double tipY;
  final double left;
  final bool inline;
  final bool mirrored;
  if (trailingRoom && tipX + 1.0 + w <= lineWidth + overflowAllowance) {
    // 上标位：图钉中线约与字身上缘齐平，像书里的脚注号。
    inline = true;
    mirrored = false;
    tipY = lastBox.top + lastBox.height * 0.5;
    left = tipX + 1.0;
  } else if (tipX - 0.5 + w <= lineWidth + overflowAllowance) {
    // 行中：尽量抬进行间留白，尖角落在两字交界，只擦到下一字左上角。
    inline = false;
    mirrored = false;
    tipY = lastBox.top + lastBox.height * 0.3;
    left = tipX - 0.5;
  } else {
    inline = false;
    mirrored = true;
    tipY = lastBox.top + lastBox.height * 0.3;
    left = math.max(0.0, tipX + 0.5 - w);
  }

  return DiaryQuoteBadgeSpec(
    rect: Rect.fromLTWH(left, tipY - h, w, h),
    count: count,
    inline: inline,
    mirrored: mirrored,
    active: active,
    glowBoost: glowBoost,
  );
}

/// 段落一行的可用宽度。
///
/// 短段落的 [RenderParagraph] 会收缩到文字宽度，只看 `size.width` 会误判
/// “行尾没有余白”，因此优先取布局约束的最大宽度。
double diaryQuoteLineWidthOf(RenderParagraph paragraph) {
  final constraints = paragraph.constraints;
  if (constraints.hasBoundedWidth) {
    return math.max(constraints.maxWidth, paragraph.size.width);
  }
  return paragraph.size.width;
}

/// 绘制一枚句尾图钉；[origin] 为段落在画布上的偏移。
void paintDiaryQuoteBadge(
  Canvas canvas,
  Offset origin,
  DiaryQuoteBadgeSpec spec, {
  required Color fill,
  required Color foreground,
  required Color ring,
  required Color shadow,
  required TextStyle labelStyle,
}) {
  final tip = spec.tip + origin;
  var rect = spec.rect.shift(origin);
  // 激活与定位微光时以尖角为原点放大，图钉像从句尾“冒”出来，尖角不离位。
  final grow = (spec.active ? 1.08 : 1.0) + 0.1 * spec.glowBoost.clamp(0, 1);
  if (grow != 1.0) {
    rect = Rect.fromPoints(
      tip + (rect.topLeft - tip) * grow,
      tip + (rect.bottomRight - tip) * grow,
    );
  }
  final body = _pinPath(rect, mirrored: spec.mirrored);

  if (spec.active) {
    // M3 状态层式的柔和外圈，代替旧的描边光环。
    final halo = _pinPath(rect.inflate(2.4), mirrored: spec.mirrored);
    canvas.drawPath(
      halo,
      Paint()
        ..color = ring
        ..isAntiAlias = true,
    );
  } else {
    canvas.drawShadow(body, shadow, 1.2, false);
  }

  canvas.drawPath(
    body,
    Paint()
      ..color = fill
      ..isAntiAlias = true,
  );

  final center = rect.center;
  if (spec.count <= 1) {
    _paintDots(canvas, center, rect.height, foreground);
  } else {
    _paintCount(
      canvas,
      center,
      rect.height,
      spec.count,
      foreground,
      labelStyle,
    );
  }
}

double _pinWidth(double h, int count) {
  if (count > 9) return h * 1.62;
  return h * 1.16;
}

double _punctuationTuck(
  RenderParagraph paragraph,
  String plainText,
  int endOffset,
) {
  if (endOffset <= 0 || endOffset > plainText.length) return 0;
  final unit = plainText.codeUnitAt(endOffset - 1);
  if (!_tuckablePunctuation.contains(unit)) return 0;
  final boxes = paragraph.getBoxesForSelection(
    TextSelection(baseOffset: endOffset - 1, extentOffset: endOffset),
    boxHeightStyle: ui.BoxHeightStyle.tight,
  );
  if (boxes.isEmpty) return 0;
  final glyph = boxes.last.toRect();
  // 只有全角字格才内收；半角标点本身就窄，内收会压到墨迹。
  if (glyph.width < glyph.height * 0.6) return 0;
  return glyph.width * 0.42;
}

bool _hasTrailingSpace({
  required RenderParagraph paragraph,
  required String plainText,
  required int endOffset,
  required Rect lastBox,
}) {
  if (endOffset >= plainText.length) return true;
  if (plainText.codeUnitAt(endOffset) == 0x0A) return true;
  // 紧跟在引用后面的字若已折到下一行，当前行尾就是空白。
  final nextBoxes = paragraph.getBoxesForSelection(
    TextSelection(baseOffset: endOffset, extentOffset: endOffset + 1),
    boxHeightStyle: ui.BoxHeightStyle.tight,
  );
  if (nextBoxes.isEmpty) return true;
  return nextBoxes.first.toRect().top >= lastBox.bottom - 2.0;
}

/// 圆润气泡收尖一角：三个角取半高圆角，尖角只留极小圆角免得发刺。
Path _pinPath(Rect r, {required bool mirrored}) {
  final round = Radius.circular(r.height / 2);
  final tip = Radius.circular(r.height * 0.14);
  return Path()..addRRect(
    RRect.fromRectAndCorners(
      r,
      topLeft: round,
      topRight: round,
      bottomLeft: mirrored ? round : tip,
      bottomRight: mirrored ? tip : round,
    ),
  );
}

void _paintDots(Canvas canvas, Offset center, double h, Color color) {
  final paint = Paint()
    ..color = color
    ..isAntiAlias = true;
  final r = h * 0.085;
  final gap = h * 0.235;
  for (var i = -1; i <= 1; i++) {
    canvas.drawCircle(center + Offset(gap * i, 0), r, paint);
  }
}

void _paintCount(
  Canvas canvas,
  Offset center,
  double h,
  int count,
  Color color,
  TextStyle labelStyle,
) {
  final tp = TextPainter(
    text: TextSpan(
      text: count > 9 ? '9+' : '$count',
      style: labelStyle.copyWith(
        color: color,
        fontSize: h * 0.68,
        fontWeight: FontWeight.w700,
        height: 1.0,
        leadingDistribution: TextLeadingDistribution.even,
        fontFeatures: const <ui.FontFeature>[ui.FontFeature.tabularFigures()],
      ),
    ),
    textDirection: TextDirection.ltr,
    textScaler: TextScaler.noScaling,
  )..layout();
  tp.paint(canvas, center - Offset(tp.width / 2, tp.height / 2));
  tp.dispose();
}
