/// 正文文字背景（用户背景色、行内代码底色、查找高亮）的纯几何排版算法。
///
/// - 输入：合并前的背景区段、段落纯文本、视觉行带（`BoxHeightStyle.max`）
///   以及各区段紧密字框查询回调（`BoxHeightStyle.tight`）、首行缩进参数；
/// - 输出：可直接交给 Canvas 绘制、互不重叠、接缝齐平且高度与 PDF 排版一致
///   的 [DiaryTextBackgroundRect] 列表；
/// - 无 Widget 依赖、无副作用，便于做完备的单元测试。
///
/// 为什么放弃 Skia 原生 `TextStyle.backgroundColor`：
/// - 编辑器正文按 `kDiaryTextHeightBehavior` 排版（首行上方与末行下方不加
///   行距，行间均分），原生背景画的是带行距的行盒：多行段落首行背景向下拖
///   出半个行距（文字偏上）、末行向上多出半个行距（文字偏下）、中间各行连
///   成整片色墙；
/// - 单行无空白单样式段落在 Skia 里会走快速路径忽略首末行裁切，背景突然变成
///   整行高；一旦开启首行缩进（首字变为占位），又退出快速路径骤然收紧贴字。
///
/// 这里统一基于 `BoxHeightStyle.tight`（字体自然字框 ascent + descent，与
/// PDF 导出的 `PdfFontMetrics.maxHeight` 同一口径）绘制：首行、中间行、末行
/// 与单行（无论有无缩进与空格）高度完全一致，文字稳定居中于背景带内；行距
/// 极小（如 1.0）导致相邻行字框物理重叠时在中线截断，避免半透明高亮叠深。
library;

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

/// 一段带背景色的 UTF-16 字符区间（半开 `[start, end)`）。
@immutable
class DiaryTextBackgroundRun {
  const DiaryTextBackgroundRun({
    required this.start,
    required this.end,
    required this.color,
    this.rounded = false,
  });

  final int start;
  final int end;
  final ui.Color color;

  /// 是否按行内代码风格绘制微圆角（与 PDF 导出对齐）；用户背景色与查找高亮
  /// 为 false，呈干净的 PDF 矩形带。
  final bool rounded;

  @override
  bool operator ==(Object other) =>
      other is DiaryTextBackgroundRun &&
      other.start == start &&
      other.end == end &&
      other.color == color &&
      other.rounded == rounded;

  @override
  int get hashCode => Object.hash(start, end, color, rounded);

  @override
  String toString() =>
      'DiaryTextBackgroundRun($start..$end, $color, rounded: $rounded)';
}

/// 最终落到画布上的一条单行背景带（段落局部坐标）。
@immutable
class DiaryTextBackgroundRect {
  const DiaryTextBackgroundRect({
    required this.rect,
    required this.color,
    required this.rounded,
    this.touchesLeft = false,
    this.touchesRight = false,
    this.touchesTop = false,
    this.touchesBottom = false,
  });

  final ui.Rect rect;
  final ui.Color color;
  final bool rounded;

  /// 是否在对应边与同行邻接色块或上下紧贴行相接：相接的角不画圆角，防止
  /// 接缝出现三角缺口。
  final bool touchesLeft;
  final bool touchesRight;
  final bool touchesTop;
  final bool touchesBottom;

  /// 行内代码圆角半径（略小于 PDF 3pt，避免紧贴首尾字母边角），自动夹到短边 1/4。
  static const double inlineCodeRadius = 2.5;

  /// 当 [rounded] 为 true 且存在至少一个自由外角时返回圆角矩形；否则为 null
  /// （调用方直接画直角矩形）。可选 [offset] 用于原地平移，避免绘制期额外分配。
  ui.RRect? toRRect({ui.Offset offset = ui.Offset.zero}) {
    if (!rounded) return null;
    final r = math.min(
      inlineCodeRadius,
      math.min(rect.width, rect.height) * 0.25,
    );
    if (r <= 0.25) return null;
    final topLeft = !touchesLeft && !touchesTop
        ? ui.Radius.circular(r)
        : ui.Radius.zero;
    final topRight = !touchesRight && !touchesTop
        ? ui.Radius.circular(r)
        : ui.Radius.zero;
    final bottomLeft = !touchesLeft && !touchesBottom
        ? ui.Radius.circular(r)
        : ui.Radius.zero;
    final bottomRight = !touchesRight && !touchesBottom
        ? ui.Radius.circular(r)
        : ui.Radius.zero;
    if (topLeft == ui.Radius.zero &&
        topRight == ui.Radius.zero &&
        bottomLeft == ui.Radius.zero &&
        bottomRight == ui.Radius.zero) {
      return null;
    }
    return ui.RRect.fromRectAndCorners(
      offset == ui.Offset.zero ? rect : rect.shift(offset),
      topLeft: topLeft,
      topRight: topRight,
      bottomLeft: bottomLeft,
      bottomRight: bottomRight,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is DiaryTextBackgroundRect &&
      other.rect == rect &&
      other.color == color &&
      other.rounded == rounded &&
      other.touchesLeft == touchesLeft &&
      other.touchesRight == touchesRight &&
      other.touchesTop == touchesTop &&
      other.touchesBottom == touchesBottom;

  @override
  int get hashCode => Object.hash(
    rect,
    color,
    rounded,
    touchesLeft,
    touchesRight,
    touchesTop,
    touchesBottom,
  );
}

/// 查询 `[start, end)` 区间紧密字框的回调（对应 `BoxHeightStyle.tight`）。
typedef TightBoxesQuery = List<ui.TextBox> Function(int start, int end);

/// 把按文档顺序排列的相邻同色、同圆角标志区段合并成连续区间，同时滤掉空区间
/// 与完全透明的背景。跨加粗、斜体、链接、盘古之白切分、上下标与首行缩进的
/// 同色片段会合为一段，避免出现内接缝或半透明叠深。
List<DiaryTextBackgroundRun> mergeAdjacentDiaryBackgroundRuns(
  List<DiaryTextBackgroundRun> raw,
) {
  if (raw.isEmpty) return const <DiaryTextBackgroundRun>[];
  final merged = <DiaryTextBackgroundRun>[];
  for (final run in raw) {
    if (run.end <= run.start || run.color.a == 0) continue;
    if (merged.isNotEmpty) {
      final last = merged.last;
      if (last.end == run.start &&
          last.color.toARGB32() == run.color.toARGB32() &&
          last.rounded == run.rounded) {
        merged[merged.length - 1] = DiaryTextBackgroundRun(
          start: last.start,
          end: run.end,
          color: last.color,
          rounded: last.rounded,
        );
        continue;
      }
    }
    merged.add(run);
  }
  return merged;
}

/// 根据已排版好的段落几何，计算所有背景区段的最终绘制矩形。
///
/// 关键约束：
/// - [fullLineMaxBoxes]：全段落按 `BoxHeightStyle.max` 查询得到的行盒，用于
///   可靠划分视觉行（即便同一行混排了 `small` 与 `huge` 字号，它们的 `max`
///   行盒纵坐标仍一致）；
/// - [tightBoxesForRange]：按 `BoxHeightStyle.tight` 查询指定 UTF-16 区间的
///   字框；
/// - [scaledFirstLineIndent] > 0 且 [firstGraphemeLength] > 0 时，偏移 0 的
///   首字占位会在 [indentDirection] 起始侧裁掉缩进宽度，不把缩进空白涂色；
/// - 若段落含占位符（`\uFFFC`，即首行缩进首字或上下标），占位框高度常因
///   `RenderParagraph` 对子组件向上取整而比同行普通文字高 0.2–0.5px；在
///   [placeholderSnapTolerance] 容差内向同行普通文字的紧密字框对齐，保持
///   整行上下沿严丝合缝，同时不误改显式大字号占位的高度。
List<DiaryTextBackgroundRect> computeDiaryTextBackgroundRects({
  required List<DiaryTextBackgroundRun> runs,
  required String plainText,
  required List<ui.TextBox> fullLineMaxBoxes,
  required TightBoxesQuery tightBoxesForRange,
  double scaledFirstLineIndent = 0,
  int firstGraphemeLength = 0,
  ui.TextDirection indentDirection = ui.TextDirection.ltr,
  double placeholderSnapTolerance = 1.0,
}) {
  if (runs.isEmpty || plainText.isEmpty) {
    return const <DiaryTextBackgroundRect>[];
  }
  final length = plainText.length;
  final visualLines = _extractVisualLines(fullLineMaxBoxes);
  final hasPlaceholders = plainText.contains('\uFFFC');
  if (hasPlaceholders && visualLines.isNotEmpty) {
    _populateNormalTextVerticals(
      plainText: plainText,
      visualLines: visualLines,
      tightBoxesForRange: tightBoxesForRange,
    );
  }

  // 按视觉行下标分组收集每个 run 合并后的单行条带。
  final byLine = <int, List<_MutableBand>>{};

  for (final run in runs) {
    final start = run.start.clamp(0, length);
    final end = run.end.clamp(0, length);
    if (end <= start || run.color.a == 0) continue;

    final rawBoxes = _collectRunBoxes(
      start: start,
      end: end,
      plainText: plainText,
      tightBoxesForRange: tightBoxesForRange,
      scaledFirstLineIndent: scaledFirstLineIndent,
      firstGraphemeLength: firstGraphemeLength,
      indentDirection: indentDirection,
    );
    if (rawBoxes.isEmpty) continue;

    // 把同一个 run 落在同一视觉行内的子框分桶，并处理占位高度吸附。
    final runPerLine = <int, List<_RawBox>>{};
    for (final box in rawBoxes) {
      if (box.right <= box.left + _kMinExtent ||
          box.bottom <= box.top + _kMinExtent) {
        continue;
      }
      final lineIndex = _findVisualLineIndex(box.top, box.bottom, visualLines);
      final snapped =
          box.isPlaceholder && lineIndex >= 0 && lineIndex < visualLines.length
          ? _snapPlaceholderBox(
              box,
              visualLines[lineIndex].textVerticals,
              placeholderSnapTolerance,
            )
          : box;
      (runPerLine[lineIndex] ??= <_RawBox>[]).add(snapped);
    }

    // 同一视觉行内，把水平相接或轻微重叠的同色框合成唯一一块连续条带；
    // 双向文字（BiDi）在逻辑连续但视觉断开处会保留为各自独立的条带，不误涂
    // 中间的非高亮文字。
    for (final entry in runPerLine.entries) {
      final lineBoxes = entry.value..sort((a, b) => a.left.compareTo(b.left));
      final mergedLine = <_MutableBand>[];
      for (final box in lineBoxes) {
        if (mergedLine.isNotEmpty &&
            box.left <= mergedLine.last.right + _kHorizontalMergeEpsilon) {
          final last = mergedLine.last;
          last.left = math.min(last.left, box.left);
          last.right = math.max(last.right, box.right);
          last.top = math.min(last.top, box.top);
          last.bottom = math.max(last.bottom, box.bottom);
        } else {
          mergedLine.add(
            _MutableBand(
              left: box.left,
              top: box.top,
              right: box.right,
              bottom: box.bottom,
              color: run.color,
              rounded: run.rounded,
            ),
          );
        }
      }
      (byLine[entry.key] ??= <_MutableBand>[]).addAll(mergedLine);
    }
  }

  if (byLine.isEmpty) return const <DiaryTextBackgroundRect>[];

  final sortedLineKeys = byLine.keys.toList()..sort();
  _resolveHorizontalNeighbors(byLine, sortedLineKeys);
  _resolveVerticalNeighbors(byLine, sortedLineKeys);

  final out = <DiaryTextBackgroundRect>[];
  for (final key in sortedLineKeys) {
    for (final band in byLine[key]!) {
      if (band.right <= band.left + _kMinExtent ||
          band.bottom <= band.top + _kMinExtent) {
        continue;
      }
      out.add(
        DiaryTextBackgroundRect(
          rect: ui.Rect.fromLTRB(band.left, band.top, band.right, band.bottom),
          color: band.color,
          rounded: band.rounded,
          touchesLeft: band.touchesLeft,
          touchesRight: band.touchesRight,
          touchesTop: band.touchesTop,
          touchesBottom: band.touchesBottom,
        ),
      );
    }
  }
  return out;
}

/// 同行不同色条带按左缘排序，修正微小重叠或浮点细缝并标记相邻边。
void _resolveHorizontalNeighbors(
  Map<int, List<_MutableBand>> byLine,
  List<int> sortedLineKeys,
) {
  for (final key in sortedLineKeys) {
    final bands = byLine[key]!..sort((a, b) => a.left.compareTo(b.left));
    for (var i = 0; i + 1 < bands.length; i++) {
      final leftBand = bands[i];
      final rightBand = bands[i + 1];
      final gap = rightBand.left - leftBand.right;
      if (gap < 0) {
        // 负字间距或斜体字偶导致的微小重叠：裁到中线，避免两色叠加脏边。
        if (leftBand.left < rightBand.left &&
            leftBand.right < rightBand.right) {
          final mid = (leftBand.right + rightBand.left) / 2;
          leftBand.right = mid;
          rightBand.left = mid;
          leftBand.touchesRight = true;
          rightBand.touchesLeft = true;
        }
      } else if (gap <= _kHorizontalTouchEpsilon) {
        // 紧贴的两个不同色块：消除亚像素白缝，并将相接端标为直角。
        final mid = (leftBand.right + rightBand.left) / 2;
        leftBand.right = mid;
        rightBand.left = mid;
        leftBand.touchesRight = true;
        rightBand.touchesLeft = true;
      }
    }
  }
}

/// 跨行垂直防重叠：仅当上下相邻两行存在水平投影相交的色块且紧密字框物理
/// 相交（如行距 1.0–1.15 或混排大字号）时，在相交对的中线平齐截断，避免
/// 半透明高亮叠出深色横条，同时不误裁水平完全错开、互不相干的色块；行距
/// 充裕时完全不动，保持各行高度恒定如 PDF 排版。
void _resolveVerticalNeighbors(
  Map<int, List<_MutableBand>> byLine,
  List<int> sortedLineKeys,
) {
  for (var i = 0; i + 1 < sortedLineKeys.length; i++) {
    final upper = byLine[sortedLineKeys[i]]!;
    final lower = byLine[sortedLineKeys[i + 1]]!;
    var overlapBottom = -double.infinity;
    var overlapTop = double.infinity;
    var hasHorizontalOverlap = false;
    var hasVerticalOverlap = false;
    var minGap = double.infinity;

    for (final u in upper) {
      for (final l in lower) {
        if (u.right <= l.left + _kMinExtent ||
            l.right <= u.left + _kMinExtent) {
          continue;
        }
        hasHorizontalOverlap = true;
        final gap = l.top - u.bottom;
        if (gap < minGap) minGap = gap;
        if (u.bottom > l.top) {
          hasVerticalOverlap = true;
          if (u.bottom > overlapBottom) overlapBottom = u.bottom;
          if (l.top < overlapTop) overlapTop = l.top;
        }
      }
    }
    if (!hasHorizontalOverlap) continue;

    if (hasVerticalOverlap) {
      final mid = (overlapBottom + overlapTop) / 2;
      for (final band in upper) {
        if (band.bottom > mid) {
          band.bottom = math.max(band.top + 1.0, mid);
          band.touchesBottom = true;
        }
      }
      for (final band in lower) {
        if (band.top < mid) {
          band.top = math.min(band.bottom - 1.0, mid);
          band.touchesTop = true;
        }
      }
    } else if (minGap < _kVerticalTouchEpsilon) {
      for (final u in upper) {
        for (final l in lower) {
          if (u.right <= l.left + _kMinExtent ||
              l.right <= u.left + _kMinExtent) {
            continue;
          }
          if (l.top - u.bottom < _kVerticalTouchEpsilon) {
            u.touchesBottom = true;
            l.touchesTop = true;
          }
        }
      }
    }
  }
}

const double _kMinExtent = 0.01;
const double _kHorizontalMergeEpsilon = 0.5;
const double _kHorizontalTouchEpsilon = 0.75;
const double _kVerticalTouchEpsilon = 1.0;

class _VisualLine {
  _VisualLine(this.maxTop, this.maxBottom);

  double maxTop;
  double maxBottom;
  final List<(double top, double bottom)> textVerticals = <(double, double)>[];

  double get center => (maxTop + maxBottom) / 2;
}

class _RawBox {
  const _RawBox({
    required this.left,
    required this.top,
    required this.right,
    required this.bottom,
    required this.isPlaceholder,
  });

  final double left;
  final double top;
  final double right;
  final double bottom;
  final bool isPlaceholder;
}

class _MutableBand {
  _MutableBand({
    required this.left,
    required this.top,
    required this.right,
    required this.bottom,
    required this.color,
    required this.rounded,
  });

  double left;
  double top;
  double right;
  double bottom;
  final ui.Color color;
  final bool rounded;
  bool touchesLeft = false;
  bool touchesRight = false;
  bool touchesTop = false;
  bool touchesBottom = false;
}

List<_VisualLine> _extractVisualLines(List<ui.TextBox> maxBoxes) {
  final lines = <_VisualLine>[];
  for (final box in maxBoxes) {
    final h = box.bottom - box.top;
    if (h <= _kMinExtent) continue;
    _VisualLine? matched;
    for (final line in lines) {
      final overlap =
          math.min(line.maxBottom, box.bottom) - math.max(line.maxTop, box.top);
      final minH = math.min(line.maxBottom - line.maxTop, h);
      if (overlap > minH * 0.5 ||
          ((line.maxTop - box.top).abs() < 1.0 &&
              (line.maxBottom - box.bottom).abs() < 1.0)) {
        matched = line;
        break;
      }
    }
    if (matched != null) {
      matched.maxTop = math.min(matched.maxTop, box.top);
      matched.maxBottom = math.max(matched.maxBottom, box.bottom);
    } else {
      lines.add(_VisualLine(box.top, box.bottom));
    }
  }
  lines.sort((a, b) => a.maxTop.compareTo(b.maxTop));
  return lines;
}

/// 收集段落中所有非占位普通文字的紧密纵坐标，供同行占位（缩进首字 / 上下标）
/// 吸附对齐，消除 `RenderParagraph` 对子组件高度向上取整带来的 0.2px 微差。
void _populateNormalTextVerticals({
  required String plainText,
  required List<_VisualLine> visualLines,
  required TightBoxesQuery tightBoxesForRange,
}) {
  final length = plainText.length;
  var cursor = 0;
  while (cursor < length) {
    while (cursor < length && plainText.codeUnitAt(cursor) == 0xFFFC) {
      cursor++;
    }
    if (cursor >= length) break;
    final start = cursor;
    while (cursor < length && plainText.codeUnitAt(cursor) != 0xFFFC) {
      cursor++;
    }
    final boxes = tightBoxesForRange(start, cursor);
    for (final box in boxes) {
      if (box.right <= box.left + _kMinExtent ||
          box.bottom <= box.top + _kMinExtent) {
        continue;
      }
      final idx = _findVisualLineIndex(box.top, box.bottom, visualLines);
      if (idx < 0 || idx >= visualLines.length) continue;
      final verticals = visualLines[idx].textVerticals;
      var duplicate = false;
      for (final existing in verticals) {
        if ((existing.$1 - box.top).abs() < 0.05 &&
            (existing.$2 - box.bottom).abs() < 0.05) {
          duplicate = true;
          break;
        }
      }
      if (!duplicate) verticals.add((box.top, box.bottom));
    }
  }
}

List<_RawBox> _collectRunBoxes({
  required int start,
  required int end,
  required String plainText,
  required TightBoxesQuery tightBoxesForRange,
  required double scaledFirstLineIndent,
  required int firstGraphemeLength,
  required ui.TextDirection indentDirection,
}) {
  final out = <_RawBox>[];
  var cursor = start;

  // 首行缩进段首字：单独查偏移 0 的占位框并在书写起始侧裁掉缩进宽度，
  // 再跳过首字素多出的零宽补位占位（emoji / 组合字符）。即使首字之后紧接
  // 双向文字（BiDi），也不会误裁其他框。
  if (scaledFirstLineIndent > 0 &&
      firstGraphemeLength > 0 &&
      cursor == 0 &&
      plainText.codeUnitAt(0) == 0xFFFC) {
    for (final box in tightBoxesForRange(0, 1)) {
      final double left;
      final double right;
      if (indentDirection == ui.TextDirection.rtl) {
        left = box.left;
        right = math.max(box.right - scaledFirstLineIndent, box.left);
      } else {
        left = math.min(box.left + scaledFirstLineIndent, box.right);
        right = box.right;
      }
      out.add(
        _RawBox(
          left: left,
          top: box.top,
          right: right,
          bottom: box.bottom,
          isPlaceholder: true,
        ),
      );
    }
    cursor = math.min(end, firstGraphemeLength);
  }

  if (cursor >= end) return out;

  // 区间内不含占位符（绝大多数段落）：一次查询即可。
  final firstPlaceholder = plainText.indexOf('\uFFFC', cursor);
  if (firstPlaceholder < 0 || firstPlaceholder >= end) {
    for (final box in tightBoxesForRange(cursor, end)) {
      out.add(
        _RawBox(
          left: box.left,
          top: box.top,
          right: box.right,
          bottom: box.bottom,
          isPlaceholder: false,
        ),
      );
    }
    return out;
  }

  // 含占位符（上下标）：按占位边界分段查询，确保占位框被准确标记用于吸附。
  while (cursor < end) {
    final isPlaceholder = plainText.codeUnitAt(cursor) == 0xFFFC;
    final segStart = cursor;
    cursor++;
    if (!isPlaceholder) {
      while (cursor < end && plainText.codeUnitAt(cursor) != 0xFFFC) {
        cursor++;
      }
    }
    for (final box in tightBoxesForRange(segStart, cursor)) {
      out.add(
        _RawBox(
          left: box.left,
          top: box.top,
          right: box.right,
          bottom: box.bottom,
          isPlaceholder: isPlaceholder,
        ),
      );
    }
  }
  return out;
}

int _findVisualLineIndex(double top, double bottom, List<_VisualLine> lines) {
  if (lines.isEmpty) return 0;
  final cy = (top + bottom) / 2;
  var bestIndex = -1;
  var bestDistance = double.infinity;
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    if (cy >= line.maxTop && cy <= line.maxBottom) {
      final dist = (cy - line.center).abs();
      if (dist < bestDistance) {
        bestDistance = dist;
        bestIndex = i;
      }
    }
  }
  if (bestIndex >= 0) return bestIndex;

  // 兜底：若字框中心落在两行之间的微缝，按最大垂直重叠或最近行中心归属。
  var maxOverlap = -double.infinity;
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    final overlap =
        math.min(line.maxBottom, bottom) - math.max(line.maxTop, top);
    if (overlap > maxOverlap) {
      maxOverlap = overlap;
      bestIndex = i;
    }
  }
  if (maxOverlap > 0 && bestIndex >= 0) return bestIndex;

  bestDistance = double.infinity;
  for (var i = 0; i < lines.length; i++) {
    final dist = (cy - lines[i].center).abs();
    if (dist < bestDistance) {
      bestDistance = dist;
      bestIndex = i;
    }
  }
  return bestIndex < 0 ? 0 : bestIndex;
}

_RawBox _snapPlaceholderBox(
  _RawBox box,
  List<(double top, double bottom)> textVerticals,
  double tolerance,
) {
  if (textVerticals.isEmpty || tolerance <= 0) return box;
  (double, double)? best;
  var bestError = double.infinity;
  for (final target in textVerticals) {
    final topErr = (box.top - target.$1).abs();
    final botErr = (box.bottom - target.$2).abs();
    if (topErr <= tolerance && botErr <= tolerance) {
      final totalErr = topErr + botErr;
      if (totalErr < bestError) {
        bestError = totalErr;
        best = target;
      }
    }
  }
  if (best == null) return box;
  return _RawBox(
    left: box.left,
    top: best.$1,
    right: box.right,
    bottom: best.$2,
    isPlaceholder: box.isPlaceholder,
  );
}
