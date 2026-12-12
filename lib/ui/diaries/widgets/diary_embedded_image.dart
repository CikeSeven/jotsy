import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:node_diary/app/theme/app_radii.dart';
import 'package:node_diary/app/theme/expressive_surfaces.dart';
import 'package:node_diary/core/services/live_photo_service.dart';
import 'package:node_diary/core/services/long_image_tile_service.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/diaries/models/diary_image_embed_data.dart';
import 'package:node_diary/ui/diaries/models/diary_thumbnail_rows.dart';
import 'package:node_diary/ui/diaries/widgets/diary_ai/diary_image_ai_overlay.dart';
import 'package:node_diary/ui/diaries/widgets/diary_image_fallback.dart';
import 'package:node_diary/ui/diaries/widgets/diary_image_thumbnail.dart';
import 'package:node_diary/ui/diaries/widgets/diary_long_image_fold.dart';
import 'package:node_diary/ui/diaries/widgets/diary_media_viewport_gate.dart';
import 'package:node_diary/ui/home/widgets/home_hint_visibility_scope.dart';
import 'package:node_diary/ui/widgets/expressive_image_frame.dart';
import 'package:node_diary/ui/widgets/image_viewer_hero.dart';
import 'package:node_diary/ui/widgets/live_photo/live_photo_badge.dart';
import 'package:node_diary/ui/widgets/live_photo/live_photo_playback_controller.dart';
import 'package:node_diary/ui/widgets/live_photo/live_photo_source_builder.dart';
import 'package:node_diary/ui/widgets/live_photo/live_photo_video_overlay.dart';
import 'package:node_diary/ui/widgets/long_image/long_image_capture_scope.dart';
import 'package:node_diary/ui/widgets/long_image/long_image_policy.dart';
import 'package:node_diary/ui/widgets/long_image/long_image_source_builder.dart';
import 'package:node_diary/ui/widgets/width_layout_builder.dart';

/// 正文图片本体。provider 按来源缓存在 State 中：编辑器每次改动都会重建
/// 文本行，若每次构建新 provider，base64 图片会反复解码并闪烁。
///
/// 先经 [LongImageSourceBuilder] 读出原图尺寸（只读文件头）再决定怎么显示：
/// 长图折叠（[DiaryLongImageFold]），其余按可用列宽保持比例解码
/// （[boundedImageProvider]）——不再把几千像素的原图整张解码，超过纹理上限的
/// 一边也不会被引擎单独压扁。
///
/// 尺寸未读出前与离屏时都保留非零占位高度，已读出尺寸后在解码完成前也按精确
/// 显示尺寸占位：避免虚拟列表因 0 高度塌陷把整篇几十张图片和视频一齐挂载，
/// 同时离开视口或路由被遮挡时经 [DiaryMediaViewportGate] 释放活着的 `Image`
/// 监听，防止大量原图解码纹理常驻内存导致卡死或 OOM。
/// 设为小图时整个交给 [DiaryImageThumbnail]（方格，不走长图分片；边长见
/// [diaryThumbnailExtentFor]）。
class DiaryEmbeddedImage extends StatefulWidget {
  const DiaryEmbeddedImage({
    super.key,
    required this.source,
    this.bounds = const BoxConstraints(),
    this.heroTag,
    this.foldLongImages = true,
    this.thumbnail = false,
    this.allowInlineLivePlayback = false,
    this.livePhotoPlayerFactory,
    this.aiDescribing = false,
  });

  final String source;
  final BoxConstraints bounds;

  /// 看图页共享元素标签；为 null（编辑页）时不建立 Hero。
  final Object? heroTag;

  /// 长图折叠（默认）还是完整展开。
  final bool foldLongImages;

  /// 以方形小图显示（[DiaryImageThumbnail]）：优先于 [bounds] 与长图的
  /// 折叠 / 完整显示，两者都不生效。
  final bool thumbnail;

  /// 正文大图（只读正文与编辑页）允许原位长按播放实况；小图保持 false，
  /// 长按留给小图拖动排序。只有读出是实况照片时才挂长按识别器，普通图片
  /// 的长按不受影响。
  final bool allowInlineLivePlayback;

  /// 测试用实况视频播放器工厂。
  final LivePhotoVideoPlayerFactory? livePhotoPlayerFactory;

  /// 正在由 AI 描述这张图片：叠放柔和微描边与居中加载徽章（导出长图时忽略）。
  final bool aiDescribing;

  @override
  State<DiaryEmbeddedImage> createState() => _DiaryEmbeddedImageState();
}

class _DiaryEmbeddedImageState extends State<DiaryEmbeddedImage> {
  /// 尺寸未知时的默认占位高上限（逻辑像素），与一张普通 4:3 照片相近，既能让
  /// 虚拟列表只挂视口附近几项，也不会把短图撑得过高。
  static const double _maxDefaultPlaceholderHeight = 320;
  static const double _defaultPlaceholderAspect = 4 / 3;

  late ImageProvider _provider = resolveDiaryImageProvider(widget.source);
  ImageProvider? _boundedProvider;
  int _boundedDecodeWidth = 0;
  LivePhotoPlaybackController? _liveController;

  /// 系统清理缓存导致分片缺失时至多重切一次，避免损坏文件死循环。
  int _tileRetryCount = 0;

  /// 离屏长图捕获预布局阶段若该图尚未读出尺寸（例如预热提前超时），记录
  /// 当时用于锁定整篇高度的默认占位盒尺寸；进入分带激活阶段后即使重新测出
  /// 原图尺寸，也把画面严密限制在该盒内，防止中途撑高正文导致后续条带错位。
  Size? _captureLockedPlaceholderSize;

  @override
  void didUpdateWidget(DiaryEmbeddedImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.source != widget.source) {
      _provider = resolveDiaryImageProvider(widget.source);
      _boundedProvider = null;
      _boundedDecodeWidth = 0;
      _tileRetryCount = 0;
      _captureLockedPlaceholderSize = null;
      _disposeLiveController();
    } else if (oldWidget.allowInlineLivePlayback &&
        !widget.allowInlineLivePlayback) {
      _disposeLiveController();
    }
  }

  @override
  void dispose() {
    _disposeLiveController();
    super.dispose();
  }

  LivePhotoPlaybackController _ensureLiveController() =>
      _liveController ??= LivePhotoPlaybackController(
        resolveVideoPath: () => LivePhotoService.extractVideo(widget.source),
        playerFactory: widget.livePhotoPlayerFactory,
      );

  void _disposeLiveController() {
    final controller = _liveController;
    if (controller == null) return;
    _liveController = null;
    controller.dispose();
  }

  Future<void> _startInlineLivePlay() async {
    if (!widget.allowInlineLivePlayback) return;
    final controller = _ensureLiveController();
    unawaited(HapticFeedback.lightImpact());
    final ok = await controller.play(holdMode: true);
    if (!ok && mounted) {
      HomeHintVisibilityScope.showTrackedSnackBar(
        context: context,
        snackBar: SnackBar(
          content: Text(context.l10n.livePhotoPlaybackFailed),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }

  void _endInlineLivePlay() {
    _liveController?.endHold();
  }

  void _handleTileLoadError() {
    if (!mounted || _tileRetryCount >= 1) {
      return;
    }
    LongImageTileService.instance.invalidate(widget.source);
    setState(() => _tileRetryCount += 1);
  }

  /// 分片路径到 provider；整张退路的“分片”就是来源本身，复用缓存的 provider。
  ImageProvider _providerOf(String path) =>
      path == widget.source ? _provider : FileImage(File(path));

  /// 解码宽度（物理像素）：优先使用正文可用列宽，仅在无界约束时兜底屏宽，
  /// 避免在 [WidthLayoutBuilder] 内无谓订阅高度变化。
  ///
  /// 不跟缩放菜单的宽度上限走：拖动滑条时上限逐帧变化，解码尺寸跟着变就是
  /// 每帧一个新的缓存键，新尺寸解码完成前图片一直是空白，只偶尔闪出一帧。
  int _decodeWidth(BuildContext context, double columnWidth) {
    return (columnWidth * MediaQuery.devicePixelRatioOf(context)).ceil();
  }

  Size _defaultPlaceholderSize(double columnWidth) {
    final width = math.min(
      columnWidth,
      widget.bounds.maxWidth.isFinite ? widget.bounds.maxWidth : columnWidth,
    );
    final safeWidth = width.isFinite && width > 0 ? width : 240.0;
    final maxHeight = widget.bounds.maxHeight.isFinite
        ? math.min(widget.bounds.maxHeight, _maxDefaultPlaceholderHeight)
        : _maxDefaultPlaceholderHeight;
    final height = (safeWidth / _defaultPlaceholderAspect)
        .clamp(1.0, math.max(1.0, maxHeight))
        .toDouble();
    return Size(safeWidth, height);
  }

  /// 计算离屏或占位期间保留的盒尺寸：已读出原图尺寸时与真实显示完全一致，
  /// 离开视口释放纹理后正文高度不变，回滚不跳动。
  Size _reservedSize({
    required Size? size,
    required bool isLong,
    required double columnWidth,
  }) {
    if (size == null) return _defaultPlaceholderSize(columnWidth);
    if (isLong && !widget.foldLongImages) {
      final width = math.min(
        columnWidth,
        math.min(widget.bounds.maxWidth, size.width),
      );
      return Size(width, width * size.height / size.width);
    }
    if (isLong) {
      final maxWidth = math.min(
        columnWidth,
        math.min(widget.bounds.maxWidth, size.width),
      );
      final height = widget.bounds.maxHeight.isFinite
          ? math.min(
              maxWidth * DiaryLongImageFold.foldHeightFactor,
              widget.bounds.maxHeight,
            )
          : maxWidth * DiaryLongImageFold.foldHeightFactor;
      return Size(height / DiaryLongImageFold.foldHeightFactor, height);
    }
    return _fittedImageSize(
      size,
      maxWidth: math.min(columnWidth, widget.bounds.maxWidth),
      maxHeight: widget.bounds.maxHeight,
    );
  }

  Widget _maybeWrapAiOverlay(
    Widget child, {
    required bool capturing,
    required BorderRadius borderRadius,
    required bool compact,
  }) {
    if (!widget.aiDescribing || capturing) return child;
    return DiaryImageAiOverlay(
      borderRadius: borderRadius,
      compact: compact,
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    final capturing = LongImageCaptureScope.maybeOf(context) != null;
    if (widget.thumbnail) {
      Widget thumbnail(double extent) => _maybeWrapAiOverlay(
        DiaryImageThumbnail(
          source: widget.source,
          provider: _provider,
          extent: extent,
          heroTag: widget.heroTag,
        ),
        capturing: capturing,
        borderRadius: BorderRadius.circular(kDiaryImageThumbnailRadius),
        compact: true,
      );
      // 并排时用整排算好的边长；单独一张时按自己的可用宽度算同一个边长，
      // 与并排的几张大小一致。
      final rowExtent = DiaryThumbnailExtent.maybeOf(context);
      if (rowExtent != null) return thumbnail(rowExtent);
      return WidthLayoutBuilder(
        builder: (context, width) => thumbnail(diaryThumbnailExtentFor(width)),
      );
    }
    return WidthLayoutBuilder(
      builder: (context, availableWidth) {
        final columnWidth = availableWidth.isFinite && availableWidth > 0
            ? availableWidth
            : MediaQuery.sizeOf(context).width;
        final decodeWidth = _decodeWidth(context, columnWidth);
        final capture = LongImageCaptureScope.maybeOf(context);
        final capturing = capture != null;
        return DiaryMediaViewportGate(
          builder: (BuildContext context, bool active) {
            if (!active && _liveController != null) {
              // 离屏时立即停止并归还原生播放器，遵守视口内存与解码器上限。
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) {
                  unawaited(_liveController?.stop(releasePlayer: true));
                }
              });
            }
            return LongImageSourceBuilder(
              key: ValueKey<(String, int)>((widget.source, _tileRetryCount)),
              source: widget.source,
              enabled: active,
              builder: (BuildContext context, LongImageSnapshot snapshot) {
                final size = snapshot.size;
                // 预布局阶段（band == null）记录是否按未解析占位盒锁定了高度；
                // 若在预布局内已完成解析（所有被钉住的预热图片均首帧命中），则
                // 清除锁定标记并按真实尺寸渲染。
                if (capture != null && capture.band == null) {
                  _captureLockedPlaceholderSize = snapshot.sizeResolved
                      ? null
                      : _defaultPlaceholderSize(columnWidth);
                }
                // 离屏长图捕获中：若尺寸已探测但无法获知（损坏/缺失文件或
                // 网络图），在预布局阶段即挂载真实组件以锁定高度（如占位错误
                // 卡），避免分带激活时高度跳变导致后续内容错位。
                final forcePlainForCapture =
                    capturing && snapshot.sizeResolved && size == null;
                final lockedPlaceholder =
                    capture != null && capture.band != null
                    ? _captureLockedPlaceholderSize
                    : null;
                if (!active && !forcePlainForCapture) {
                  return _buildPlaceholder(
                    context,
                    lockedPlaceholder ??
                        _reservedSize(
                          size: size,
                          isLong: snapshot.isLong,
                          columnWidth: columnWidth,
                        ),
                  );
                }
                if (!snapshot.sizeResolved) {
                  return _buildPlaceholder(
                    context,
                    lockedPlaceholder ?? _defaultPlaceholderSize(columnWidth),
                  );
                }
                // 极端回退：若该图在预布局时因预热超时未拿到尺寸而锁定了占位盒，
                // 分带激活与失活时均把尺寸严格锁在已锁定盒内，绝不中途推高正文。
                if (lockedPlaceholder != null) {
                  final fitted = size == null
                      ? lockedPlaceholder
                      : _fittedImageSize(
                          size,
                          maxWidth: lockedPlaceholder.width,
                          maxHeight: lockedPlaceholder.height,
                        );
                  return SizedBox(
                    width: lockedPlaceholder.width,
                    height: lockedPlaceholder.height,
                    child: Center(
                      child: _buildPlain(
                        context,
                        decodeWidth,
                        fitted,
                        isLivePhoto: false,
                        capturing: capturing,
                      ),
                    ),
                  );
                }
                if (size != null && snapshot.isLong && !widget.foldLongImages) {
                  return _maybeWrapAiOverlay(
                    DiaryLongImageFull(
                      size: size,
                      tiles: snapshot.tiles,
                      decodeWidth: decodeWidth,
                      providerOf: _providerOf,
                      bounds: widget.bounds,
                      onTileLoadError: _handleTileLoadError,
                    ),
                    capturing: capturing,
                    borderRadius: BorderRadius.circular(AppRadii.input),
                    compact: false,
                  );
                }
                if (size != null && snapshot.isLong) {
                  return _maybeWrapAiOverlay(
                    DiaryLongImageFold(
                      size: size,
                      tiles: snapshot.tiles,
                      decodeWidth: decodeWidth,
                      providerOf: _providerOf,
                      bounds: widget.bounds,
                      heroTag: widget.heroTag,
                      onTileLoadError: _handleTileLoadError,
                    ),
                    capturing: capturing,
                    borderRadius: BorderRadius.circular(AppRadii.input),
                    compact: false,
                  );
                }
                final displaySize = size == null
                    ? null
                    : _fittedImageSize(
                        size,
                        maxWidth: math.min(columnWidth, widget.bounds.maxWidth),
                        maxHeight: widget.bounds.maxHeight,
                      );
                // 离屏导出静态长图时不探测实况也不叠放交互角标，避免额外后台
                // 探测任务且保持静态导图画面干净。
                if (capturing) {
                  return _buildPlain(
                    context,
                    decodeWidth,
                    displaySize,
                    isLivePhoto: false,
                    capturing: true,
                  );
                }
                return LivePhotoSourceBuilder(
                  source: widget.source,
                  enabled: active,
                  builder: (BuildContext context, metadata) =>
                      _maybeWrapAiOverlay(
                        _buildPlain(
                          context,
                          decodeWidth,
                          displaySize,
                          isLivePhoto: metadata != null,
                          capturing: false,
                        ),
                        capturing: false,
                        borderRadius: BorderRadius.circular(AppRadii.input),
                        compact: false,
                      ),
                );
              },
            );
          },
        );
      },
    );
  }

  Widget _buildPlaceholder(BuildContext context, Size size) {
    final colors = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(AppRadii.input);
    return SizedBox(
      width: size.width,
      height: size.height,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.surfaceContainerHighest,
          borderRadius: radius,
          border: Border.fromBorderSide(
            ExpressiveSurfaces.cardBorderSide(colors),
          ),
        ),
      ),
    );
  }

  Widget _buildPlain(
    BuildContext context,
    int decodeWidth,
    Size? displaySize, {
    required bool isLivePhoto,
    required bool capturing,
  }) {
    final colors = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(AppRadii.input);
    final live = !capturing && isLivePhoto && widget.allowInlineLivePlayback
        ? _ensureLiveController()
        : null;
    Widget content = ImageViewerHeroSource(
      tag: widget.heroTag,
      borderRadius: BorderRadius.circular(AppRadii.input),
      child: _buildImage(
        colors,
        radius,
        decodeWidth,
        displaySize,
        isLivePhoto: !capturing && isLivePhoto,
        liveController: live,
        capturing: capturing,
      ),
    );
    if (live != null) {
      content = Semantics(
        onLongPressHint: context.l10n.livePhotoLongPressHint,
        child: GestureDetector(
          onLongPressStart: (_) => unawaited(_startInlineLivePlay()),
          onLongPressEnd: (_) => _endInlineLivePlay(),
          onLongPressCancel: _endInlineLivePlay,
          child: content,
        ),
      );
    }
    return ConstrainedBox(constraints: widget.bounds, child: content);
  }

  ImageProvider _resolveBoundedProvider(int decodeWidth) {
    final cached = _boundedProvider;
    if (cached != null && _boundedDecodeWidth == decodeWidth) {
      return cached;
    }
    _boundedDecodeWidth = decodeWidth;
    return _boundedProvider = boundedImageProvider(
      _provider,
      width: decodeWidth,
    );
  }

  Widget _buildImage(
    ColorScheme colors,
    BorderRadius radius,
    int decodeWidth,
    Size? displaySize, {
    required bool isLivePhoto,
    required LivePhotoPlaybackController? liveController,
    required bool capturing,
  }) {
    return Image(
      image: _resolveBoundedProvider(decodeWidth),
      // 已测出原图尺寸时直接给 Image 指定贴合原比例的宽高：像素解码完成前
      // 不会塌成 0×0，失败时 errorBuilder 仍按整宽展开而不受此尺寸约束。
      width: displaySize?.width,
      height: displaySize?.height,
      fit: displaySize == null ? null : BoxFit.contain,
      // 换解码尺寸（转屏、分屏改变屏宽）时保留旧画面，直到新尺寸解码完成。
      gaplessPlayback: true,
      frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
        Widget visual = child;
        if (liveController != null) {
          visual = LivePhotoVideoOverlay(
            controller: liveController,
            fit: BoxFit.cover,
            subtleZoom: false,
            child: visual,
          );
        }
        if (isLivePhoto) {
          visual = Stack(
            fit: StackFit.passthrough,
            children: <Widget>[
              visual,
              PositionedDirectional(
                start: 8,
                top: 8,
                child: IgnorePointer(
                  child: liveController == null
                      ? const LivePhotoBadge()
                      : ListenableBuilder(
                          listenable: liveController,
                          builder: (BuildContext context, Widget? _) =>
                              LivePhotoBadge(playing: liveController.isActive),
                        ),
                ),
              ),
            ],
          );
        }
        final framed = ClipRRect(
          borderRadius: radius,
          child: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              borderRadius: radius,
              border: Border.fromBorderSide(
                ExpressiveSurfaces.cardBorderSide(colors),
              ),
            ),
            child: visual,
          ),
        );
        // 已在缓存中的图片直接显示；首次解码时淡入，避免尺寸确定瞬间硬切。
        return expressiveImageFrameBuilder(
          context,
          framed,
          frame,
          wasSynchronouslyLoaded,
        );
      },
      errorBuilder: (context, error, stackTrace) {
        final fallback = DiaryImageFallback(source: widget.source);
        // 离屏长图捕获中：若预布局已按 displaySize 锁定高度，但分带像素解码
        // 失败（例如文件头可读、像素数据截断），将错误占位固定在 displaySize
        // 盒子内居中展示，绝不中途缩短文档高度导致后续条带错位。
        if (capturing && displaySize != null) {
          return SizedBox(
            width: displaySize.width,
            height: displaySize.height,
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: SizedBox(width: displaySize.width, child: fallback),
              ),
            ),
          );
        }
        return fallback;
      },
    );
  }

  /// 按 `BoxFit.scaleDown` 计算原图在最大宽高约束内的贴合尺寸（不放大）。
  /// 在受限轴上直接取约束值，避免 `width * (maxWidth / width)` 的浮点尾差。
  static Size _fittedImageSize(
    Size natural, {
    required double maxWidth,
    required double maxHeight,
  }) {
    if (natural.width <= 0 || natural.height <= 0) return Size.zero;
    final fitsWidth = !maxWidth.isFinite || natural.width <= maxWidth;
    final fitsHeight = !maxHeight.isFinite || natural.height <= maxHeight;
    if (fitsWidth && fitsHeight) return natural;
    final widthRatio = maxWidth.isFinite
        ? maxWidth / natural.width
        : double.infinity;
    final heightRatio = maxHeight.isFinite
        ? maxHeight / natural.height
        : double.infinity;
    if (widthRatio <= heightRatio) {
      return Size(maxWidth, natural.height * maxWidth / natural.width);
    }
    return Size(natural.width * maxHeight / natural.height, maxHeight);
  }
}
