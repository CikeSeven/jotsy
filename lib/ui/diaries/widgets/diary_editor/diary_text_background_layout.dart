/// 正文文字背景（用户背景色、行内代码底色、查找高亮）的纯几何排版算法。
///
/// - 输入：合并前的背景区段、段落纯文本、视觉行带（`BoxHeightStyle.max`）、
///   各区段紧密字框查询回调（`BoxHeightStyle.tight`）、首行缩进参数、可选的
///   字形簇边界查询、内容区最大宽度与可见窗口范围；
/// - 输出：可直接交给 Canvas 绘制、互不重叠、接缝齐平、不溢出内容区且高度与
///   PDF 排版一致的 [DiaryTextBackgroundRect] 列表；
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
/// 极小（如 1.0）导致相邻行水平重叠的色块物理相交时仅对相交组在中线截断，
/// 避免半透明高亮叠深且不误裁同行独立色块。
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

  /// 是否在对应边与同行邻接色块、上下紧贴行或内容区裁切边相接：相接的角不
  /// 画圆角（防止接缝出现三角缺口），且共享边在绘制时对齐设备像素网格。
  final bool touchesLeft;
  final bool touchesRight;
  final bool touchesTop;
  final bool touchesBottom;

  /// 行内代码圆角半径（略小于 PDF 3pt，避免紧贴首尾字母边角），自动夹到短边 1/4。
  static const double inlineCodeRadius = 2.5;

  /// 计算平移到 [origin] 后用于落画布的矩形；对存在邻接关系的共享边按
  /// [devicePixelRatio]（及可选的纵向 [devicePixelRatioY] 与外层合成层全局
  /// 平移差 [globalDelta]）对齐屏幕物理像素边界，消除抗锯齿圆角块与非抗锯齿
  /// 直角块交界处的小数像素浅色竖线或微缝（即便 `RepaintBoundary` 外层存在
  /// 分数像素 `Transform.translate` 平移）。
  ui.Rect snappedPaintRect({
    ui.Offset origin = ui.Offset.zero,
    double devicePixelRatio = 1.0,
    double? devicePixelRatioY,
    ui.Offset globalDelta = ui.Offset.zero,
  }) {
    var left = origin.dx + rect.left;
    var top = origin.dy + rect.top;
    var right = origin.dx + rect.right;
    var bottom = origin.dy + rect.bottom;
    final dprX = devicePixelRatio;
    final dprY = devicePixelRatioY ?? devicePixelRatio;
    if (dprX > 0 && dprX.isFinite) {
      double snapX(double v) =>
          ((v + globalDelta.dx) * dprX).roundToDouble() / dprX - globalDelta.dx;
      if (touchesLeft) left = snapX(left);
      if (touchesRight) right = snapX(right);
    }
    if (dprY > 0 && dprY.isFinite) {
      double snapY(double v) =>
          ((v + globalDelta.dy) * dprY).roundToDouble() / dprY - globalDelta.dy;
      if (touchesTop) top = snapY(top);
      if (touchesBottom) bottom = snapY(bottom);
    }
    if (right < left) right = left;
    if (bottom < top) bottom = top;
    return ui.Rect.fromLTRB(left, top, right, bottom);
  }

  /// 当 [rounded] 为 true 且存在至少一个自由外角时返回圆角矩形；否则为 null
  /// （调用方直接画直角矩形）。
  ui.RRect? toRRect({
    ui.Offset offset = ui.Offset.zero,
    double devicePixelRatio = 0,
  }) {
    final target = devicePixelRatio > 0
        ? snappedPaintRect(origin: offset, devicePixelRatio: devicePixelRatio)
        : (offset == ui.Offset.zero ? rect : rect.shift(offset));
    return toRRectFor(target);
  }

  /// 基于已经平移/对齐好的 [paintRect] 构建圆角矩形；无自由外角时返回 null。
  ui.RRect? toRRectFor(ui.Rect paintRect) {
    if (!rounded) return null;
    final r = math.min(
      inlineCodeRadius,
      math.min(paintRect.width, paintRect.height) * 0.25,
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
      paintRect,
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

/// 当 UTF-16 偏移 [offset] 严格落在某个多码元字形簇内部时，返回包含它的完整
/// 字形簇范围 `(start, end)`；若 [offset] 已在字形簇边界上则返回 null。
typedef MidGraphemeClusterFinder = (int start, int end)? Function(int offset);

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

/// 把跨字形簇边界（如 `e` + `\u0301` 分别设不同底色，或仅附加符带底色）的
/// 背景区间对齐到完整字形簇边界，防止 `TextPainter.getBoxesForSelection` 因
/// 选区未完整包含字形簇而丢掉整个字形的背景。
///
/// 当提供与 [plainText] 等长的文档原文 [rawText] 时，对于首行缩进占位范围
/// `[0, indentReplacedLength)` 边界也基于 [rawText] 判断字形簇，确保段首
/// `e`（被缩进改为 `\uFFFC`）与其后的组合附标 `\u0301` 仍保持归属关系；
/// 其余位置（如上下标占位）的 `\uFFFC` 保持独立安全边界。
///
/// 归属优先级稳定且唯一（严格 O(C + R) 线性时间）：
/// 1. 优先归属于覆盖字形簇起点（基字符）的区段；
/// 2. 若基字符无背景色，归属于与该字形簇相交的第一个背景区段。
List<DiaryTextBackgroundRun> alignDiaryBackgroundRunsToGraphemeClusters(
  List<DiaryTextBackgroundRun> runs,
  String plainText,
  MidGraphemeClusterFinder? findMidCluster, {
  String? rawText,
  int indentReplacedLength = 0,
}) {
  if (runs.isEmpty || plainText.isEmpty || findMidCluster == null) {
    return runs;
  }
  final length = plainText.length;
  final useRawText = rawText != null && rawText.length == length;
  final clusterSource = useRawText ? rawText : plainText;
  List<(int, int)>? splitClusters;

  bool hasNonIndentPlaceholderAt(int offset) {
    if (offset > indentReplacedLength &&
        plainText.codeUnitAt(offset - 1) == 0xFFFC) {
      return true;
    }
    if (offset >= indentReplacedLength &&
        plainText.codeUnitAt(offset) == 0xFFFC) {
      return true;
    }
    return false;
  }

  void checkBoundary(int offset) {
    if (offset <= 0 || offset >= length) return;
    if (hasNonIndentPlaceholderAt(offset)) return;
    if (_isSafeClusterBoundary(clusterSource, offset)) return;
    final cluster = findMidCluster(offset);
    if (cluster == null) return;
    final cStart = cluster.$1.clamp(0, length);
    final cEnd = cluster.$2.clamp(cStart, length);
    if (cEnd <= cStart) return;
    final list = splitClusters ??= <(int, int)>[];
    if (list.isEmpty || list.last != (cStart, cEnd)) {
      list.add((cStart, cEnd));
    }
  }

  for (final run in runs) {
    final s = run.start.clamp(0, length);
    final e = run.end.clamp(0, length);
    if (e <= s) continue;
    checkBoundary(s);
    checkBoundary(e);
  }
  if (splitClusters == null || splitClusters!.isEmpty) return runs;

  splitClusters!.sort((a, b) => a.$1.compareTo(b.$1));
  // 去重并确保不重叠。
  final clusters = <(int, int)>[];
  for (final c in splitClusters!) {
    if (clusters.isNotEmpty && c.$1 < clusters.last.$2) {
      if (c.$2 > clusters.last.$2) {
        clusters[clusters.length - 1] = (clusters.last.$1, c.$2);
      }
      continue;
    }
    if (clusters.isEmpty || clusters.last != c) clusters.add(c);
  }

  // 为每个跨边界字形簇确定唯一胜出 run：runs 与 clusters 均按起点升序，用单调
  // 指针在线性时间内扫描，避免万级组合字素退化为 O(C * R)。
  final overrides = <DiaryTextBackgroundRun>[];
  var runIdx = 0;
  for (final (cStart, cEnd) in clusters) {
    while (runIdx < runs.length && runs[runIdx].end <= cStart) {
      runIdx++;
    }
    DiaryTextBackgroundRun? winner;
    for (var k = runIdx; k < runs.length; k++) {
      final run = runs[k];
      if (run.start >= cEnd) break;
      if (run.start <= cStart && run.end > cStart) {
        winner = run;
        break;
      }
      winner ??= run;
    }
    if (winner != null) {
      overrides.add(
        DiaryTextBackgroundRun(
          start: cStart,
          end: cEnd,
          color: winner.color,
          rounded: winner.rounded,
        ),
      );
    }
  }

  // 归并原 runs（挖除受影响字形簇区间）与 overrides（唯一归属的完整字形簇）。
  final rebuilt = <DiaryTextBackgroundRun>[];
  var ci = 0;
  var emittedEnd = 0;
  for (final run in runs) {
    var cursor = math.max(run.start.clamp(0, length), emittedEnd);
    final end = run.end.clamp(0, length);
    if (end <= cursor) continue;
    while (ci < overrides.length && overrides[ci].end <= cursor) {
      rebuilt.add(overrides[ci]);
      emittedEnd = math.max(emittedEnd, overrides[ci].end);
      ci++;
    }
    while (ci < overrides.length && overrides[ci].start < end) {
      final ov = overrides[ci];
      if (ov.start > cursor) {
        rebuilt.add(
          DiaryTextBackgroundRun(
            start: cursor,
            end: ov.start,
            color: run.color,
            rounded: run.rounded,
          ),
        );
      }
      rebuilt.add(ov);
      emittedEnd = math.max(emittedEnd, ov.end);
      cursor = math.max(cursor, ov.end);
      ci++;
    }
    if (cursor < end) {
      rebuilt.add(
        DiaryTextBackgroundRun(
          start: cursor,
          end: end,
          color: run.color,
          rounded: run.rounded,
        ),
      );
      emittedEnd = math.max(emittedEnd, end);
    }
  }
  while (ci < overrides.length) {
    rebuilt.add(overrides[ci]);
    ci++;
  }
  return mergeAdjacentDiaryBackgroundRuns(rebuilt);
}

/// 根据已排版好的段落几何，计算所有背景区段的最终绘制矩形。
///
/// 关键约束：
/// - [fullLineMaxBoxes]：全段落（或可见窗口内）按 `BoxHeightStyle.max` 查询
///   得到的行盒，用于可靠划分视觉行（即便同一行混排 `small` 与 `huge` 字号，
///   它们的 `max` 行盒纵坐标仍一致）；
/// - [tightBoxesForRange]：按 `BoxHeightStyle.tight` 查询指定 UTF-16 区间的
///   字框；
/// - [scaledFirstLineIndent] > 0 且 [firstGraphemeLength] > 0 时，偏移 0 的
///   首字占位会在 [indentDirection] 起始侧裁掉缩进宽度，且只跳过实际被缩进
///   改写替换掉的 [firstGraphemeLength] 个码元；
/// - [maxWidth] 非空时将背景水平夹紧在 `[0, maxWidth]` 内，防止表格行尾空格
///   或两端对齐造成的字框溢出涂穿网格线；
/// - [windowStart] / [windowEnd] 用于超长段落的视口切片，仅处理落入该 UTF-16
///   窗口的区段与普通文字纵坐标，保持帧时间与总行数无关。
List<DiaryTextBackgroundRect> computeDiaryTextBackgroundRects({
  required List<DiaryTextBackgroundRun> runs,
  required String plainText,
  required List<ui.TextBox> fullLineMaxBoxes,
  required TightBoxesQuery tightBoxesForRange,
  String? rawText,
  double scaledFirstLineIndent = 0,
  int firstGraphemeLength = 0,
  ui.TextDirection indentDirection = ui.TextDirection.ltr,
  double placeholderSnapTolerance = 1.0,
  double? maxWidth,
  MidGraphemeClusterFinder? findMidGraphemeCluster,
  int? windowStart,
  int? windowEnd,
}) {
  if (runs.isEmpty || plainText.isEmpty) {
    return const <DiaryTextBackgroundRect>[];
  }
  final length = plainText.length;
  final winStart = (windowStart ?? 0).clamp(0, length);
  final winEnd = (windowEnd ?? length).clamp(winStart, length);
  if (winEnd <= winStart) return const <DiaryTextBackgroundRect>[];

  // 先提取与当前窗口相交的区段（长段落用二分定位起点，避免 O(N) 扫描）。
  final windowedRuns = _sliceRunsForWindow(runs, winStart, winEnd);
  if (windowedRuns.isEmpty) return const <DiaryTextBackgroundRect>[];

  final alignedRuns = alignDiaryBackgroundRunsToGraphemeClusters(
    windowedRuns,
    plainText,
    findMidGraphemeCluster,
    rawText: rawText,
    indentReplacedLength: scaledFirstLineIndent > 0 ? firstGraphemeLength : 0,
  );
  if (alignedRuns.isEmpty) return const <DiaryTextBackgroundRect>[];

  final visualLines = _extractVisualLines(fullLineMaxBoxes);
  final placeholderIndex = plainText.indexOf('\uFFFC', winStart);
  final hasPlaceholders = placeholderIndex >= 0 && placeholderIndex < winEnd;
  if (hasPlaceholders && visualLines.isNotEmpty) {
    _populateNormalTextVerticals(
      plainText: plainText,
      rangeStart: winStart,
      rangeEnd: winEnd,
      visualLines: visualLines,
      tightBoxesForRange: tightBoxesForRange,
    );
  }

  final byLine = <int, List<_MutableBand>>{};

  for (final run in alignedRuns) {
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

    final runPerLine = <int, List<_RawBox>>{};
    for (final box in rawBoxes) {
      final clipped = _clipRawBoxHorizontally(box, maxWidth);
      if (clipped == null) continue;
      final lineIndex = _findVisualLineIndex(
        clipped.top,
        clipped.bottom,
        visualLines,
      );
      final snapped =
          clipped.isPlaceholder &&
              lineIndex >= 0 &&
              lineIndex < visualLines.length
          ? _snapPlaceholderBox(
              clipped,
              visualLines[lineIndex].textVerticals,
              placeholderSnapTolerance,
            )
          : clipped;
      (runPerLine[lineIndex] ??= <_RawBox>[]).add(snapped);
    }

    // 同一视觉行内，把水平相接或轻微重叠的同色框合成唯一一块连续条带；
    // 双向文字（BiDi）在逻辑连续但视觉断开处会保留为各自独立的条带。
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
          last.touchesLeft = last.touchesLeft || box.clippedLeft;
          last.touchesRight = last.touchesRight || box.clippedRight;
        } else {
          mergedLine.add(
            _MutableBand(
              left: box.left,
              top: box.top,
              right: box.right,
              bottom: box.bottom,
              color: run.color,
              rounded: run.rounded,
              touchesLeft: box.clippedLeft,
              touchesRight: box.clippedRight,
            ),
          );
        }
      }
      (byLine[entry.key] ??= <_MutableBand>[]).addAll(mergedLine);
    }
  }

  if (byLine.isEmpty) return const <DiaryTextBackgroundRect>[];

  final sortedLineKeys = byLine.keys.toList()..sort();
  // 先按视觉横坐标排序并合并 BiDi 重排后视觉相邻的同色同策略条带，再处理
  // 不同色接缝与跨行垂直防重叠。
  _mergeVisualAdjacentBands(byLine, sortedLineKeys);
  _resolveHorizontalNeighbors(byLine, sortedLineKeys);
  _resolveVerticalNeighbors(byLine, sortedLineKeys);

  final out = <DiaryTextBackgroundRect>[];
  for (final key in sortedLineKeys) {
    for (final band in byLine[key]!) {
      var left = band.left;
      var right = band.right;
      var touchesLeft = band.touchesLeft;
      var touchesRight = band.touchesRight;
      if (maxWidth != null) {
        if (left < 0) {
          left = 0;
          touchesLeft = true;
        }
        if (right > maxWidth) {
          right = maxWidth;
          touchesRight = true;
        }
      }
      if (right <= left + _kMinExtent ||
          band.bottom <= band.top + _kMinExtent) {
        continue;
      }
      out.add(
        DiaryTextBackgroundRect(
          rect: ui.Rect.fromLTRB(left, band.top, right, band.bottom),
          color: band.color,
          rounded: band.rounded,
          touchesLeft: touchesLeft,
          touchesRight: touchesRight,
          touchesTop: band.touchesTop,
          touchesBottom: band.touchesBottom,
        ),
      );
    }
  }
  return out;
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
    this.clippedLeft = false,
    this.clippedRight = false,
  });

  final double left;
  final double top;
  final double right;
  final double bottom;
  final bool isPlaceholder;
  final bool clippedLeft;
  final bool clippedRight;
}

class _MutableBand {
  _MutableBand({
    required this.left,
    required this.top,
    required this.right,
    required this.bottom,
    required this.color,
    required this.rounded,
    this.touchesLeft = false,
    this.touchesRight = false,
  });

  double left;
  double top;
  double right;
  double bottom;
  final ui.Color color;
  final bool rounded;
  bool touchesLeft;
  bool touchesRight;
  bool touchesTop = false;
  bool touchesBottom = false;
}

bool _isSafeClusterBoundary(String text, int offset) {
  if (offset <= 0 || offset >= text.length) return true;
  final prev = text.codeUnitAt(offset - 1);
  final next = text.codeUnitAt(offset);
  if (prev == 0xFFFC || next == 0xFFFC) return true;
  final prevSafe =
      (prev >= 0x20 && prev <= 0x7E) || (prev >= 0x4E00 && prev <= 0x9FFF);
  final nextSafe =
      (next >= 0x20 && next <= 0x7E) ||
      (next >= 0x4E00 && next <= 0x9FFF) ||
      next == 0x0A;
  return prevSafe && nextSafe;
}

List<DiaryTextBackgroundRun> _sliceRunsForWindow(
  List<DiaryTextBackgroundRun> runs,
  int winStart,
  int winEnd,
) {
  if (winStart == 0 && runs.last.end <= winEnd) return runs;
  // runs 按 start 升序互不重叠：二分找到第一个 end > winStart 的区段。
  var lo = 0;
  var hi = runs.length;
  while (lo < hi) {
    final mid = (lo + hi) >> 1;
    if (runs[mid].end <= winStart) {
      lo = mid + 1;
    } else {
      hi = mid;
    }
  }
  if (lo >= runs.length || runs[lo].start >= winEnd) {
    return const <DiaryTextBackgroundRun>[];
  }
  final out = <DiaryTextBackgroundRun>[];
  for (var i = lo; i < runs.length; i++) {
    final run = runs[i];
    if (run.start >= winEnd) break;
    final s = math.max(run.start, winStart);
    final e = math.min(run.end, winEnd);
    if (e > s) {
      out.add(
        DiaryTextBackgroundRun(
          start: s,
          end: e,
          color: run.color,
          rounded: run.rounded,
        ),
      );
    }
  }
  return out;
}

_RawBox? _clipRawBoxHorizontally(_RawBox box, double? maxWidth) {
  if (box.bottom <= box.top + _kMinExtent) return null;
  var left = box.left;
  var right = box.right;
  var clippedLeft = box.clippedLeft;
  var clippedRight = box.clippedRight;
  if (maxWidth != null) {
    if (right <= _kMinExtent || left >= maxWidth - _kMinExtent) return null;
    if (left < 0) {
      left = 0;
      clippedLeft = true;
    }
    if (right > maxWidth) {
      right = maxWidth;
      clippedRight = true;
    }
  }
  if (right <= left + _kMinExtent) return null;
  if (left == box.left &&
      right == box.right &&
      clippedLeft == box.clippedLeft &&
      clippedRight == box.clippedRight) {
    return box;
  }
  return _RawBox(
    left: left,
    top: box.top,
    right: right,
    bottom: box.bottom,
    isPlaceholder: box.isPlaceholder,
    clippedLeft: clippedLeft,
    clippedRight: clippedRight,
  );
}

/// 同一视觉行内按横坐标排序，合并 BiDi 重排后视觉紧贴且颜色、圆角策略一致的
/// 相邻条带（逻辑区间可能不连续，视觉上紧接时应呈一块完整平整的背景带）。
void _mergeVisualAdjacentBands(
  Map<int, List<_MutableBand>> byLine,
  List<int> sortedLineKeys,
) {
  for (final key in sortedLineKeys) {
    final bands = byLine[key]!;
    if (bands.length <= 1) continue;
    bands.sort((a, b) => a.left.compareTo(b.left));
    final merged = <_MutableBand>[bands.first];
    for (var i = 1; i < bands.length; i++) {
      final curr = bands[i];
      final prev = merged.last;
      if (curr.left <= prev.right + _kHorizontalMergeEpsilon &&
          prev.color.toARGB32() == curr.color.toARGB32() &&
          prev.rounded == curr.rounded) {
        prev.left = math.min(prev.left, curr.left);
        prev.right = math.max(prev.right, curr.right);
        prev.top = math.min(prev.top, curr.top);
        prev.bottom = math.max(prev.bottom, curr.bottom);
        prev.touchesLeft = prev.touchesLeft || curr.touchesLeft;
        prev.touchesRight = prev.touchesRight || curr.touchesRight;
      } else {
        merged.add(curr);
      }
    }
    byLine[key] = merged;
  }
}

/// 同行不同色（或不同圆角策略）条带修正微小重叠或浮点细缝并标记相邻边。
void _resolveHorizontalNeighbors(
  Map<int, List<_MutableBand>> byLine,
  List<int> sortedLineKeys,
) {
  for (final key in sortedLineKeys) {
    final bands = byLine[key]!;
    if (bands.length <= 1) continue;
    bands.sort((a, b) => a.left.compareTo(b.left));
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

/// 跨行垂直防重叠：只在相邻两行真正满足 2D 矩形相交（水平相交且
/// `u.bottom > l.top`）的色块对之间建边并划分连通分量，每个重叠分量独立算
/// 中线并只裁切该分量内的矩形；从未与下一行相交的色块（即便通过未重叠的
/// 中间色块水平间接相连）完全不受影响。行距充裕时完全不动。
void _resolveVerticalNeighbors(
  Map<int, List<_MutableBand>> byLine,
  List<int> sortedLineKeys,
) {
  for (var i = 0; i + 1 < sortedLineKeys.length; i++) {
    final upper = byLine[sortedLineKeys[i]]!;
    final lower = byLine[sortedLineKeys[i + 1]]!;
    if (upper.isEmpty || lower.isEmpty) continue;

    // 两行均按 left 升序，用双指针线性扫描出所有水平投影相交的 (u, l) 对。
    Map<int, List<int>>? upperAdj;
    Map<int, List<int>>? lowerAdj;
    var firstLower = 0;
    for (var uiIdx = 0; uiIdx < upper.length; uiIdx++) {
      final u = upper[uiIdx];
      while (firstLower < lower.length &&
          lower[firstLower].right <= u.left + _kMinExtent) {
        firstLower++;
      }
      for (var liIdx = firstLower; liIdx < lower.length; liIdx++) {
        final l = lower[liIdx];
        if (l.left >= u.right - _kMinExtent) break;
        final gap = l.top - u.bottom;
        if (gap < 0) {
          ((upperAdj ??= <int, List<int>>{})[uiIdx] ??= <int>[]).add(liIdx);
          ((lowerAdj ??= <int, List<int>>{})[liIdx] ??= <int>[]).add(uiIdx);
        } else if (gap < _kVerticalTouchEpsilon) {
          u.touchesBottom = true;
          l.touchesTop = true;
        }
      }
    }
    if (upperAdj == null || lowerAdj == null) continue;

    // 对真实 2D 相交二分图求连通分量，每组独立求中线并只裁切组内矩形。
    final visitedUpper = List<bool>.filled(upper.length, false);
    final visitedLower = List<bool>.filled(lower.length, false);
    for (final startU in upperAdj.keys) {
      if (visitedUpper[startU]) continue;
      final groupUpper = <_MutableBand>[];
      final groupLower = <_MutableBand>[];
      final uQueue = <int>[startU];
      final lQueue = <int>[];
      visitedUpper[startU] = true;

      while (uQueue.isNotEmpty || lQueue.isNotEmpty) {
        while (uQueue.isNotEmpty) {
          final uiIdx = uQueue.removeLast();
          groupUpper.add(upper[uiIdx]);
          final neighbors = upperAdj[uiIdx];
          if (neighbors == null) continue;
          for (final liIdx in neighbors) {
            if (!visitedLower[liIdx]) {
              visitedLower[liIdx] = true;
              lQueue.add(liIdx);
            }
          }
        }
        while (lQueue.isNotEmpty) {
          final liIdx = lQueue.removeLast();
          groupLower.add(lower[liIdx]);
          final neighbors = lowerAdj[liIdx];
          if (neighbors == null) continue;
          for (final uiIdx in neighbors) {
            if (!visitedUpper[uiIdx]) {
              visitedUpper[uiIdx] = true;
              uQueue.add(uiIdx);
            }
          }
        }
      }

      var overlapBottom = -double.infinity;
      var overlapTop = double.infinity;
      for (final u in groupUpper) {
        for (final l in groupLower) {
          if (u.right <= l.left + _kMinExtent ||
              l.right <= u.left + _kMinExtent) {
            continue;
          }
          if (u.bottom > l.top) {
            if (u.bottom > overlapBottom) overlapBottom = u.bottom;
            if (l.top < overlapTop) overlapTop = l.top;
          }
        }
      }
      if (overlapBottom <= overlapTop) continue;
      final mid = (overlapBottom + overlapTop) / 2;
      for (final band in groupUpper) {
        if (band.bottom > mid) {
          band.bottom = math.max(band.top + 1.0, mid);
          band.touchesBottom = true;
        }
      }
      for (final band in groupLower) {
        if (band.top < mid) {
          band.top = math.min(band.bottom - 1.0, mid);
          band.touchesTop = true;
        }
      }
    }
  }
}

/// 从 `BoxHeightStyle.max` 行盒中线性提取按纵坐标升序排列的视觉行列表。
/// 先按 `top` 排序后只与末尾活跃行比对，时间复杂度 O(L log L)（对自然有序
/// 输入近似 O(L)），避免长段落 O(L²) 卡顿。
List<_VisualLine> _extractVisualLines(List<ui.TextBox> maxBoxes) {
  if (maxBoxes.isEmpty) return const <_VisualLine>[];
  final valid = <ui.TextBox>[];
  var sorted = true;
  var prevTop = -double.infinity;
  for (final box in maxBoxes) {
    if (box.bottom - box.top <= _kMinExtent) continue;
    if (box.top < prevTop) sorted = false;
    prevTop = box.top;
    valid.add(box);
  }
  if (valid.isEmpty) return const <_VisualLine>[];
  if (!sorted) {
    valid.sort((a, b) => a.top.compareTo(b.top));
  }

  final lines = <_VisualLine>[];
  for (final box in valid) {
    final h = box.bottom - box.top;
    _VisualLine? matched;
    for (var i = lines.length - 1; i >= 0; i--) {
      final line = lines[i];
      if (line.maxBottom < box.top - 1.0) break;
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
  return lines;
}

/// 收集窗口内所有非占位普通文字的紧密纵坐标，供同行占位（缩进首字 / 上下标）
/// 吸附对齐，消除 `RenderParagraph` 对子组件高度向上取整带来的 0.2px 微差。
void _populateNormalTextVerticals({
  required String plainText,
  required int rangeStart,
  required int rangeEnd,
  required List<_VisualLine> visualLines,
  required TightBoxesQuery tightBoxesForRange,
}) {
  var cursor = rangeStart;
  while (cursor < rangeEnd) {
    while (cursor < rangeEnd && plainText.codeUnitAt(cursor) == 0xFFFC) {
      cursor++;
    }
    if (cursor >= rangeEnd) break;
    final start = cursor;
    while (cursor < rangeEnd && plainText.codeUnitAt(cursor) != 0xFFFC) {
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

  // 区间内不含占位符与软换行（绝大多数段落）：一次查询即可。
  var hasSpecial = false;
  for (var i = cursor; i < end; i++) {
    final unit = plainText.codeUnitAt(i);
    if (unit == 0xFFFC || unit == 0x0A || unit == 0x0D) {
      hasSpecial = true;
      break;
    }
  }
  if (!hasSpecial) {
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

  // 含占位符（上下标）或软换行：跳过 \n / \r（防止 Skia 为空行换行符画出
  // 非零宽选区尾巴），并按占位边界分段查询以准确标记占位框。
  while (cursor < end) {
    final unit = plainText.codeUnitAt(cursor);
    if (unit == 0x0A || unit == 0x0D) {
      cursor++;
      continue;
    }
    final isPlaceholder = unit == 0xFFFC;
    final segStart = cursor;
    cursor++;
    if (!isPlaceholder) {
      while (cursor < end) {
        final next = plainText.codeUnitAt(cursor);
        if (next == 0xFFFC || next == 0x0A || next == 0x0D) break;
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

/// 二分定位字框 `[top, bottom]` 所属的视觉行下标（O(log L)）。
int _findVisualLineIndex(double top, double bottom, List<_VisualLine> lines) {
  if (lines.isEmpty) return 0;
  final cy = (top + bottom) / 2;

  // 找第一个 maxTop > cy 的下标。
  var lo = 0;
  var hi = lines.length;
  while (lo < hi) {
    final mid = (lo + hi) >> 1;
    if (lines[mid].maxTop <= cy) {
      lo = mid + 1;
    } else {
      hi = mid;
    }
  }

  // 优先检查 cy 落在 [maxTop, maxBottom] 内的行（从 lo - 1 向左扫描活跃行）。
  var bestIndex = -1;
  var bestDistance = double.infinity;
  for (var i = lo - 1; i >= 0; i--) {
    final line = lines[i];
    if (line.maxBottom < top - 1.0 && line.maxBottom < cy) break;
    if (cy >= line.maxTop && cy <= line.maxBottom) {
      final dist = (cy - line.center).abs();
      if (dist < bestDistance) {
        bestDistance = dist;
        bestIndex = i;
      }
    }
  }
  if (bestIndex >= 0) return bestIndex;

  // 兜底：若字框中心落在两行之间的微缝，只考察 lo 附近的极少数候选行。
  final scanStart = math.max(0, lo - 2);
  final scanEnd = math.min(lines.length - 1, lo + 1);
  var maxOverlap = -double.infinity;
  for (var i = scanStart; i <= scanEnd; i++) {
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
  for (var i = scanStart; i <= scanEnd; i++) {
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
    clippedLeft: box.clippedLeft,
    clippedRight: box.clippedRight,
  );
}
