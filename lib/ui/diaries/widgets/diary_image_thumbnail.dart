import 'package:flutter/material.dart';
import 'package:node_diary/app/theme/expressive_surfaces.dart';
import 'package:node_diary/core/services/image_dimensions.dart';
import 'package:node_diary/ui/diaries/models/diary_image_embed_data.dart';
import 'package:node_diary/ui/diaries/widgets/diary_image_fallback.dart';
import 'package:node_diary/ui/diaries/widgets/diary_media_viewport_gate.dart';
import 'package:node_diary/ui/widgets/expressive_image_frame.dart';
import 'package:node_diary/ui/widgets/image_viewer_hero.dart';
import 'package:node_diary/ui/widgets/live_photo/live_photo_badge.dart';
import 'package:node_diary/ui/widgets/live_photo/live_photo_source_builder.dart';
import 'package:node_diary/ui/widgets/long_image/long_image_capture_scope.dart';
import 'package:node_diary/ui/widgets/long_image/long_image_cover_alignment.dart';
import 'package:node_diary/ui/widgets/long_image/long_image_policy.dart';

/// 正文图片的小图显示（图片块 `data.thumbnail == true`）：[extent] 见方
/// （由 [DiaryEmbeddedImage] 按正文列宽或所在那排给出，最大
/// [kDiaryImageThumbnailExtent]，一排三张放得下）、cover 裁切（长图顶部
/// 对齐，经 [CoverCroppedImage]），圆角与微边框同正文图片。点按由外层媒体块
/// 处理，与普通图片相同（只读正文进看图页，编辑页弹出图片菜单）。
///
/// 尺寸固定：一开始就占好方格，解码完成后画面淡入，不会在尺寸读出时把正文
/// 往下推。长图不折叠、不切片——小格子里只露出开头，整张解码一次即可。
///
/// 解码器从编码头取得原图尺寸后按短边铺满方格，不再先额外读取文件头。
/// 横图与竖图都只解码一次，长图仍受统一的边长与像素预算限制。
class DiaryImageThumbnail extends StatefulWidget {
  const DiaryImageThumbnail({
    super.key,
    required this.source,
    required this.provider,
    this.extent = kDiaryImageThumbnailExtent,
    this.heroTag,
  });

  final String source;

  /// 方格边长（逻辑像素）。
  final double extent;

  /// 来源的原始 provider，由 [DiaryEmbeddedImage] 按来源缓存后传入，正文
  /// 重建时缓存键不变，不会重新解码。
  final ImageProvider provider;

  /// 看图页共享元素标签；为 null（编辑页）时不建立 Hero。
  final Object? heroTag;

  @override
  State<DiaryImageThumbnail> createState() => _DiaryImageThumbnailState();
}

class _DiaryImageThumbnailState extends State<DiaryImageThumbnail> {
  ImageProvider? _cachedProvider;
  ImageProvider? _cachedSourceProvider;
  int _cachedPixels = -1;
  String? _cachedSource;

  ImageProvider _resolveBoundedProvider(int pixels) {
    if (_cachedProvider != null &&
        identical(_cachedSourceProvider, widget.provider) &&
        _cachedPixels == pixels &&
        _cachedSource == widget.source) {
      return _cachedProvider!;
    }
    _cachedSourceProvider = widget.provider;
    _cachedPixels = pixels;
    _cachedSource = widget.source;
    final source = widget.source;
    return _cachedProvider = boundedImageProvider(
      widget.provider,
      width: pixels,
      height: pixels,
      cover: true,
      onIntrinsicSize: (size) => ImageDimensions.remember(source, size),
    );
  }

  @override
  Widget build(BuildContext context) {
    final source = widget.source;
    final extent = widget.extent;
    final heroTag = widget.heroTag;
    final colors = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(kDiaryImageThumbnailRadius);
    final pixels = (extent * MediaQuery.devicePixelRatioOf(context)).ceil();
    final capture = LongImageCaptureScope.maybeOf(context);
    final capturing = capture != null;
    // 离屏长图捕获中：若小图预热探测已确认无法读取文件头（缺失 / 损坏 / 桌面
    // HEIF / 网络图），在预布局阶段即挂载真实组件锁定高度（与 DiaryEmbeddedImage
    // 的 forcePlainForCapture 对齐），避免分带激活时切入错误卡撑高后续条带。
    // 优先读取本次捕获会话钉住的尺寸表，避免超 512 图日记命中全局 LRU 淘汰。
    final forcePlainForCapture =
        capturing &&
        (capture.isImageDimensionPinned(source)
            ? capture.pinnedImageDimension(source) == null
            : ImageDimensions.isResolved(source) &&
                  ImageDimensions.peek(source) == null);
    return DiaryMediaViewportGate(
      builder: (context, active) {
        if (!active && !forcePlainForCapture) {
          return SizedBox.square(
            dimension: extent,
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
        final bounded = _resolveBoundedProvider(pixels);
        Widget buildThumbnail({required bool isLive}) => ImageViewerHeroSource(
          tag: heroTag,
          borderRadius: radius,
          child: CoverCroppedImage(
            image: bounded,
            width: extent,
            height: extent,
            // 原图在小格子里缩得很多，low 档的采样会出锯齿。
            filterQuality: FilterQuality.medium,
            // 裁切与描边只包画面：失败时的说明占位按原样铺开，不被挤进小方格。
            frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
              Widget visual = child;
              if (isLive) {
                visual = Stack(
                  fit: StackFit.passthrough,
                  children: <Widget>[
                    visual,
                    const PositionedDirectional(
                      start: 6,
                      bottom: 6,
                      child: IgnorePointer(
                        child: LivePhotoBadge(compact: true),
                      ),
                    ),
                  ],
                );
              }
              return expressiveImageFrameBuilder(
                context,
                ClipRRect(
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
                ),
                frame,
                wasSynchronouslyLoaded,
              );
            },
            errorBuilder: (context, error, stackTrace) {
              final fallback = DiaryImageFallback(source: source);
              // 预布局已按方格高度锁定时（例如文件头可读但像素截断导致分带解码
              // 失败），将错误占位严密锁在 extent × extent 内，绝不改变文档高度。
              if (capturing && !forcePlainForCapture) {
                return SizedBox.square(
                  dimension: extent,
                  child: ClipRRect(
                    borderRadius: radius,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: SizedBox(width: extent * 1.6, child: fallback),
                    ),
                  ),
                );
              }
              return fallback;
            },
          ),
        );
        if (capturing) return buildThumbnail(isLive: false);
        return LivePhotoSourceBuilder(
          source: source,
          enabled: active,
          builder: (BuildContext context, metadata) =>
              buildThumbnail(isLive: metadata != null),
        );
      },
    );
  }
}

/// 并排的一排小图给出的方格边长（见 `DiaryThumbnailRowView`）：一排的几张
/// 各占一格，按整排的宽度算好后经这里交给每张小图。不在一排里时
/// [DiaryEmbeddedImage] 按自己的可用宽度算出同一个边长。
class DiaryThumbnailExtent extends InheritedWidget {
  const DiaryThumbnailExtent({
    super.key,
    required this.extent,
    required super.child,
  });

  final double extent;

  static double? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<DiaryThumbnailExtent>()
      ?.extent;

  @override
  bool updateShouldNotify(DiaryThumbnailExtent oldWidget) =>
      oldWidget.extent != extent;
}
