import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:node_diary/core/services/long_image_tile_service.dart';
import 'package:node_diary/ui/widgets/long_image/long_image_policy.dart';

/// 长图分片解码宽度的量化步长（物理像素）。
///
/// 窗口缩放或预览/编辑页边距相差几个像素时，按步长向上取整到同一档，避免
/// `ResizeImage` 生成一串仅差几像素的重复缓存键而反复解码与挤爆 `ImageCache`。
const int kLongImageDecodeWidthStep = 64;

/// 连续高速度甩动滚动的判定阈值（逻辑像素 / 秒）。
///
/// 超过该速度时说明用户正在快速划过长图：暂停视口外预取分片，只解码真正
/// 落在视口内的分片，避免一串只闪过 30ms 的中间分片挤占解码线程与 GPU 上传
/// 带宽；减速或停稳后立刻补齐方向预取。
const double kLongImageFlingVelocityThreshold = 2800;

/// 将期望的物理像素解码宽度规整为稳定的缓存档位：
/// - 不超过安全纹理上限 [kSafeImageDecodeExtent]；
/// - 当原图宽 [sourceWidth] 已知且不超过安全上限时，不超出原图宽（`ResizeImage`
///   本来也不放大小图，截断到原图宽可让大窗口继续拖动时保持同一个缓存键）；
/// - 低于原图宽时向上对齐到 [kLongImageDecodeWidthStep] 的倍数。
int quantizeLongImageDecodeWidth(
  int requestedWidth, {
  required int sourceWidth,
}) {
  final cap = sourceWidth > 0
      ? math.min(sourceWidth, kSafeImageDecodeExtent)
      : kSafeImageDecodeExtent;
  final clamped = requestedWidth.clamp(1, cap);
  if (clamped >= cap) {
    return cap;
  }
  final quantized =
      ((clamped + kLongImageDecodeWidthStep - 1) ~/ kLongImageDecodeWidthStep) *
      kLongImageDecodeWidthStep;
  return math.min(quantized, cap);
}

/// 连续可见分片的下标区间（闭区间 `[start, end]`）；无可见分片时为 [empty]。
@immutable
class LongImageTileRange {
  const LongImageTileRange(this.start, this.end);

  static const LongImageTileRange empty = LongImageTileRange(-1, -1);

  final int start;
  final int end;

  bool get isEmpty => start < 0 || end < start;

  int get count => isEmpty ? 0 : end - start + 1;

  bool contains(int index) => !isEmpty && index >= start && index <= end;

  @override
  bool operator ==(Object other) =>
      other is LongImageTileRange && other.start == start && other.end == end;

  @override
  int get hashCode => Object.hash(start, end);

  @override
  String toString() =>
      isEmpty ? 'LongImageTileRange.empty' : 'LongImageTileRange($start..$end)';
}

/// 用 $O(\log N)$ 二分查找算出与归一化区间 `[visibleStart, visibleEnd]`（0 为顶、
/// 1 为底）相交的分片下标范围。
///
/// 前提：`tiles.tiles` 按 `top` 递增且 `top + height` 非递减（原生与后台切片
/// 均保证这一点）。超长图即使切出上百片，单次查询也在亚微秒内完成。
LongImageTileRange longImageTilesInNormalizedRange(
  LongImageTiles tiles,
  double visibleStart,
  double visibleEnd,
) {
  final list = tiles.tiles;
  if (list.isEmpty || tiles.height <= 0 || visibleEnd < visibleStart) {
    return LongImageTileRange.empty;
  }
  final total = tiles.height.toDouble();
  final minY = visibleStart * total;
  final maxY = visibleEnd * total;

  // 第一个满足 tile.top + tile.height >= minY 的下标。
  var lo = 0;
  var hi = list.length;
  while (lo < hi) {
    final mid = (lo + hi) >> 1;
    final tile = list[mid];
    if (tile.top + tile.height < minY) {
      lo = mid + 1;
    } else {
      hi = mid;
    }
  }
  final first = lo;
  if (first >= list.length) {
    return LongImageTileRange.empty;
  }

  // 最后一个满足 tile.top <= maxY 的下标。
  lo = first;
  hi = list.length;
  while (lo < hi) {
    final mid = (lo + hi) >> 1;
    if (list[mid].top <= maxY) {
      lo = mid + 1;
    } else {
      hi = mid;
    }
  }
  final last = lo - 1;
  if (last < first) {
    return LongImageTileRange.empty;
  }
  return LongImageTileRange(first, last);
}

/// 根据长图相对视口的位置、滚动方向与甩动速度，结合滞回区间计算下一帧应当
/// 挂载的分片下标范围（纯计算，零分配）。
///
/// - **方向预取**：向下滚动（[scrollDirection] > 0）时在下方多预取
///   [forwardMargin] 屏、上方只按 [backwardMargin] 屏激活；向上滚动时镜像；
///   静止 / 首次定位按 [symmetricMargin] 对称预取。相比对称各 1 屏，同等的
///   前向不白屏余量下显存占用降低约 30%。
/// - **滞回保活**：已挂载在 [previous] 里的分片只要仍落在 [deactivateMargin]
///   屏范围内就不卸载，消除在分片接缝附近轻微回拉时的反复卸载与重解码。
/// - **高速甩动抑制**：[flinging] 为 true 时停止视口外预取（只激活视口内分片），
///   并收紧后方回收边距至 [flingDeactivateMargin]，防止快速甩过十几屏长图时
///   排队解码大量一闪而过的分片。
LongImageTileRange computeLongImageTileWindow({
  required LongImageTiles tiles,
  required double boxTop,
  required double boxHeight,
  required double viewportHeight,
  required LongImageTileRange previous,
  double scrollDirection = 0,
  bool flinging = false,
  double forwardMargin = 0.75,
  double backwardMargin = 0.25,
  double symmetricMargin = 0.5,
  double deactivateMargin = 1.25,
  double flingDeactivateMargin = 0.35,
}) {
  if (tiles.tiles.isEmpty ||
      tiles.height <= 0 ||
      boxHeight <= 0 ||
      viewportHeight <= 0) {
    return LongImageTileRange.empty;
  }

  final double topActivate;
  final double bottomActivate;
  if (flinging) {
    topActivate = 0;
    bottomActivate = 0;
  } else if (scrollDirection > 0) {
    topActivate = viewportHeight * backwardMargin;
    bottomActivate = viewportHeight * forwardMargin;
  } else if (scrollDirection < 0) {
    topActivate = viewportHeight * forwardMargin;
    bottomActivate = viewportHeight * backwardMargin;
  } else {
    topActivate = viewportHeight * symmetricMargin;
    bottomActivate = viewportHeight * symmetricMargin;
  }

  final keepMargin =
      viewportHeight * (flinging ? flingDeactivateMargin : deactivateMargin);
  final outerTop = math.max(topActivate, keepMargin);
  final outerBottom = math.max(bottomActivate, keepMargin);
  if (boxTop + boxHeight < -outerTop || boxTop > viewportHeight + outerBottom) {
    return LongImageTileRange.empty;
  }

  final rawActStart = (-boxTop - topActivate) / boxHeight;
  final rawActEnd = (-boxTop + viewportHeight + bottomActivate) / boxHeight;
  final activate = rawActEnd < 0 || rawActStart > 1
      ? LongImageTileRange.empty
      : longImageTilesInNormalizedRange(
          tiles,
          rawActStart.clamp(0.0, 1.0),
          rawActEnd.clamp(0.0, 1.0),
        );

  if (previous.isEmpty) {
    return activate;
  }

  final rawKeepStart = (-boxTop - keepMargin) / boxHeight;
  final rawKeepEnd = (-boxTop + viewportHeight + keepMargin) / boxHeight;
  final keep = rawKeepEnd < 0 || rawKeepStart > 1
      ? LongImageTileRange.empty
      : longImageTilesInNormalizedRange(
          tiles,
          rawKeepStart.clamp(0.0, 1.0),
          rawKeepEnd.clamp(0.0, 1.0),
        );

  if (keep.isEmpty) {
    return activate;
  }

  final clampedPrevStart = previous.start.clamp(0, tiles.tiles.length - 1);
  final clampedPrevEnd = previous.end.clamp(0, tiles.tiles.length - 1);
  final retainedStart = math.max(clampedPrevStart, keep.start);
  final retainedEnd = math.min(clampedPrevEnd, keep.end);
  final retained = retainedStart <= retainedEnd
      ? LongImageTileRange(retainedStart, retainedEnd)
      : LongImageTileRange.empty;

  if (activate.isEmpty) {
    return retained;
  }
  if (retained.isEmpty) {
    return activate;
  }
  return LongImageTileRange(
    math.min(activate.start, retained.start),
    math.max(activate.end, retained.end),
  );
}
