import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:node_diary/core/services/long_image_tile_service.dart';
import 'package:node_diary/ui/widgets/expressive_image_frame.dart';
import 'package:node_diary/ui/widgets/long_image/long_image_policy.dart';
import 'package:node_diary/ui/widgets/long_image/long_image_tile_cache.dart';
import 'package:node_diary/ui/widgets/long_image/long_image_tile_window.dart';

ImageProvider _fileImage(String path) => FileImage(File(path));

/// 把长图分片按原图比例拼回一整张，铺满自身盒子（盒子比例应等于原图比例）。
///
/// 只构建落在可见范围内的分片，其余分片不解码：
/// - 当调用方给出 [visibleTileRange]（如 [LongImageTiledViewport]）时直接按
///   分片下标区间渲染，零重复计算；
/// - 否则用 $O(\log N)$ 二分查找把 [visibleStart]～[visibleEnd] 换算成分片下标
///   区间（正文折叠、看图页等沿用此口径）。
///
/// 极致性能措施：
/// - 按 `(tile.path, effectiveDecodeWidth)` 复用缓存的 [ImageProvider] 实例，
///   滚动或切换相邻分片时零重复分配 `File` / `FileImage` / `ResizeImage`；
/// - 对 [decodeWidth] 向上量化至 64 像素档位并截断到原图宽，缩放窗口不反复
///   产生新缓存键；
/// - 通过 [LongImageTileCache] 维护长图分片的有界纹理 LRU（默认 48 MB），
///   既保回滚同步命中，又防止多张超长图挤爆应用全局 `ImageCache`；
/// - 1:1 附近显示时使用 [FilterQuality.low] 跳过 GPU mipmap 生成，省去约
///   33% 显存与纹理上传开销；仅在大幅缩小时启用 [FilterQuality.medium]；
/// - 内部分片关闭语义节点（`excludeFromSemantics: true`），避免滚动换片时
///   频繁重建无障碍树；
/// - 分片文件若被系统清理缓存误删，通过 [onTileLoadError] 通知外层触发自愈重切。
class LongImageTilesView extends StatefulWidget {
  const LongImageTilesView({
    super.key,
    required this.tiles,
    required this.decodeWidth,
    this.visibleStart = 0,
    this.visibleEnd = 1,
    this.visibleTileRange,
    this.providerOf = _fileImage,
    this.onTileLoadError,
  });

  final LongImageTiles tiles;
  final int decodeWidth;
  final double visibleStart;
  final double visibleEnd;

  /// 预计算好的可见分片闭区间；传入时优先于 [visibleStart] / [visibleEnd]。
  final LongImageTileRange? visibleTileRange;

  /// 分片路径到图片来源；整张退路的“分片”可能是 `data:` URI，由调用方解析。
  final ImageProvider Function(String path) providerOf;

  /// 某张已切分的磁盘分片加载失败时触发一次（用于系统清理缓存后的自愈重切）。
  final VoidCallback? onTileLoadError;

  @override
  State<LongImageTilesView> createState() => _LongImageTilesViewState();
}

class _LongImageTilesViewState extends State<LongImageTilesView> {
  final Map<String, ImageProvider> _providers = <String, ImageProvider>{};
  final Set<ImageProvider> _activeProviders = <ImageProvider>{};
  late int _effectiveDecodeWidth;
  late LongImageTileRange _range;
  bool _reportedError = false;

  /// 当可见分片下标区间、解码宽度与设备像素比都未变时复用上一次构建的
  /// `LayoutBuilder` 实例，父级（如看图页的 `DoubleTapZoomViewer`）逐帧传入
  /// 微小变化的 `visibleStart / visibleEnd` 时框架在 O(1) 止步，零子树比对。
  Widget? _cachedView;
  double? _cachedDpr;
  bool? _cachedDisableAnimations;

  @override
  void initState() {
    super.initState();
    _effectiveDecodeWidth = _computeDecodeWidth();
    _range = _computeRange();
    _syncActiveTiles();
  }

  @override
  void didUpdateWidget(LongImageTilesView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final nextDecodeWidth = _computeDecodeWidth();
    final resetProviders =
        !identical(oldWidget.tiles, widget.tiles) ||
        nextDecodeWidth != _effectiveDecodeWidth ||
        oldWidget.providerOf != widget.providerOf;
    if (resetProviders) {
      _releaseAllActive();
      _providers.clear();
      _reportedError = false;
      _cachedView = null;
    }
    _effectiveDecodeWidth = nextDecodeWidth;
    final nextRange = _computeRange();
    if (resetProviders || nextRange != _range) {
      _range = nextRange;
      _cachedView = null;
      _syncActiveTiles();
    }
  }

  @override
  void dispose() {
    _releaseAllActive();
    _providers.clear();
    super.dispose();
  }

  int _computeDecodeWidth() => quantizeLongImageDecodeWidth(
    widget.decodeWidth,
    sourceWidth: widget.tiles.width,
  );

  LongImageTileRange _computeRange() {
    final explicit = widget.visibleTileRange;
    if (explicit != null) {
      if (explicit.isEmpty || widget.tiles.tiles.isEmpty) {
        return LongImageTileRange.empty;
      }
      final maxIndex = widget.tiles.tiles.length - 1;
      final start = explicit.start.clamp(0, maxIndex);
      final end = explicit.end.clamp(0, maxIndex);
      return start <= end
          ? LongImageTileRange(start, end)
          : LongImageTileRange.empty;
    }
    return longImageTilesInNormalizedRange(
      widget.tiles,
      widget.visibleStart,
      widget.visibleEnd,
    );
  }

  ImageProvider _providerFor(LongImageTile tile) {
    return _providers.putIfAbsent(
      tile.path,
      () => boundedImageProvider(
        widget.providerOf(tile.path),
        width: _effectiveDecodeWidth,
      ),
    );
  }

  void _syncActiveTiles() {
    final nextActive = <ImageProvider>{};
    final cache = LongImageTileCache.instance;
    if (!_range.isEmpty) {
      final list = widget.tiles.tiles;
      for (var i = _range.start; i <= _range.end; i += 1) {
        final tile = list[i];
        final provider = _providerFor(tile);
        nextActive.add(provider);
        if (!_activeProviders.contains(provider)) {
          cache.markActive(
            provider,
            estimatedBytes: estimateLongImageTileBytes(
              sourceWidth: widget.tiles.width,
              sourceHeight: tile.height,
              decodeWidth: _effectiveDecodeWidth,
            ),
          );
        }
      }
    }
    for (final provider in _activeProviders) {
      if (!nextActive.contains(provider)) {
        cache.markInactive(provider);
      }
    }
    _activeProviders
      ..clear()
      ..addAll(nextActive);
  }

  void _releaseAllActive() {
    final cache = LongImageTileCache.instance;
    for (final provider in _activeProviders) {
      cache.markInactive(provider);
    }
    _activeProviders.clear();
  }

  void _handleTileError(ImageProvider provider) {
    LongImageTileCache.instance.evict(provider);
    if (_reportedError || !widget.tiles.isSliced) {
      return;
    }
    final callback = widget.onTileLoadError;
    if (callback == null) {
      return;
    }
    _reportedError = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        callback();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_range.isEmpty) {
      _cachedView = null;
      return const SizedBox.shrink();
    }
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1.0;
    final disableAnimations =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final cached = _cachedView;
    if (cached != null &&
        _cachedDpr == dpr &&
        _cachedDisableAnimations == disableAnimations) {
      return cached;
    }
    _cachedDpr = dpr;
    _cachedDisableAnimations = disableAnimations;
    final range = _range;
    final tiles = widget.tiles;
    final decodeWidth = _effectiveDecodeWidth;
    return _cachedView = LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final height = constraints.maxHeight;
        final total = tiles.height.toDouble();
        final list = tiles.tiles;
        // 1:1 附近渲染时关闭 mipmap（FilterQuality.low）可省 33% GPU 显存并消除
        // 上传生成 mipmap 的卡顿；仅当显示尺寸缩到解码宽度一半以下时启用 medium。
        final displayPixels = constraints.maxWidth * dpr;
        final quality =
            displayPixels.isFinite &&
                displayPixels > 0 &&
                displayPixels * 2 < decodeWidth
            ? FilterQuality.medium
            : FilterQuality.low;
        final children = <Widget>[];
        for (var i = range.start; i <= range.end; i += 1) {
          final tile = list[i];
          final tileEnd = tile.top + tile.height;
          final nextTop = i + 1 < list.length ? list[i + 1].top : null;
          final drawEnd = nextTop != null
              ? math.min(tileEnd, nextTop)
              : tileEnd;
          if (drawEnd <= tile.top) {
            continue;
          }
          final top = height * (tile.top / total);
          final drawBottom = height * (drawEnd / total);
          final drawHeight = drawBottom - top;
          final fullHeight = height * (tile.height / total);
          final hasOverlap = drawEnd < tileEnd;
          final provider = _providerFor(tile);
          Widget tileChild = Image(
            image: provider,
            fit: BoxFit.fill,
            filterQuality: quality,
            gaplessPlayback: true,
            excludeFromSemantics: true,
            frameBuilder: expressiveImageFrameBuilder,
            errorBuilder: (_, _, _) {
              _handleTileError(provider);
              return const SizedBox.shrink();
            },
          );
          if (hasOverlap) {
            // 切片底部保留了 2px 重叠像素供双线性插值消除细缝，绘制时裁剪到下一片
            // 起点，确保每一行像素只由一个分片负责，半透明长图接缝处不会被叠加两次。
            tileChild = ClipRect(
              child: OverflowBox(
                alignment: Alignment.topCenter,
                minHeight: fullHeight,
                maxHeight: fullHeight,
                child: tileChild,
              ),
            );
          }
          children.add(
            Positioned(
              key: ValueKey<String>(tile.path),
              left: 0,
              right: 0,
              top: top,
              height: drawHeight,
              child: tileChild,
            ),
          );
        }
        return Stack(clipBehavior: Clip.none, children: children);
      },
    );
  }
}
