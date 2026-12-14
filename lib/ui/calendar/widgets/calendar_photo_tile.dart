import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../../../app/theme/expressive_motion.dart';
import '../../widgets/expressive_image_frame.dart';
import '../../widgets/long_image/long_image_capture_scope.dart';
import '../../widgets/long_image/long_image_cover_alignment.dart';
import '../../widgets/long_image/long_image_policy.dart';
import 'calendar_cell_head.dart';
import 'calendar_photo_luminance.dart';

export 'calendar_photo_luminance.dart';

// 照片样式日期格（CalendarCellPhotoTile）。
// 输入：代表图来源、月外标记、可见圆角形状、头部构建器与解码失败回退组件；
// 输出：全幅照片 + 均匀黑色压暗层 + 0.5dp 发丝边 + 叠在照片上的数字组。
// 副作用：持有当前格的图片流监听，并在解码后写入一次路径亮度缓存。

enum _PhotoPhase { loading, ready, failed }

/// 照片样式的日期格内容：全幅照片铺满内层圆角卡片，按上半部平均亮度叠一层均匀
/// 黑色压暗，加 0.5dp 发丝边，[CalendarCellHead] 直接叠在照片之上。
///
/// 生命周期：
/// - 解码前：显示 `surfaceContainerHighest` 底与普通数字色；
/// - 解码完成且亮度就绪：照片、压暗层与白字描影一起以 `fast` 淡入（命中缓存时
///   同步直接呈现，不闪烁）；
/// - 解码失败：退回 [fallback]（圆点格）；
/// - 月外日期：照片与压暗层（含发丝边）降到 40% 不透明度，文字由 [headBuilder]
///   按 80% / 70% 白绘制。
class CalendarCellPhotoTile extends StatefulWidget {
  const CalendarCellPhotoTile({
    super.key,
    required this.image,
    required this.borderRadius,
    required this.isOutside,
    required this.topInset,
    required this.bounds,
    required this.headBuilder,
    required this.fallback,
  });

  final String image;
  final BorderRadius borderRadius;
  final bool isOutside;

  /// 数字组顶边相对本组件顶边的距离（描边形态下为 3.5dp，距外层格子顶 8dp）。
  final double topInset;

  /// 内层照片卡片的可见形状（圆角 10.5dp）。
  final CalendarCellBounds bounds;

  /// 按照片淡入进度（0 = 解码前普通色，1 = 解码后白字与描影）构建数字组。
  final Widget Function(
    BuildContext context,
    double photoProgress,
    CalendarCellBounds headBounds,
  )
  headBuilder;

  /// 图片解码失败时退回的圆点日期格内容。
  final Widget fallback;

  /// 底部保留边距（与外层 4.5dp 合计 7dp，对称于其他样式的底部节奏）。
  static const double bottomInset = 2.5;

  @override
  State<CalendarCellPhotoTile> createState() => _CalendarCellPhotoTileState();
}

class _CalendarCellPhotoTileState extends State<CalendarCellPhotoTile>
    with SingleTickerProviderStateMixin {
  late final DisposableBuildContext<_CalendarCellPhotoTileState>
  _scrollContext = DisposableBuildContext<_CalendarCellPhotoTileState>(this);
  late final AnimationController _fadeController = AnimationController(
    vsync: this,
    duration: ExpressiveMotion.fast,
  );
  late final Animation<double> _fadeAnimation = CurvedAnimation(
    parent: _fadeController,
    curve: ExpressiveMotion.effects,
  );

  ImageStream? _stream;
  late final ImageStreamListener _listener = ImageStreamListener(
    _handleImage,
    onError: _handleError,
  );
  bool _listening = false;
  bool _attaching = false;
  int _resolveGeneration = 0;

  _PhotoPhase _phase = _PhotoPhase.loading;
  double? _luminance;
  bool _wasSynchronouslyReady = false;

  @override
  void initState() {
    super.initState();
    _luminance = CalendarPhotoLuminanceCache.get(widget.image);
  }

  @override
  void didUpdateWidget(CalendarCellPhotoTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.image != widget.image) {
      _resolveGeneration++;
      _stopListening();
      _phase = _PhotoPhase.loading;
      _luminance = CalendarPhotoLuminanceCache.get(widget.image);
      _wasSynchronouslyReady = false;
      _fadeController.value = 0;
    }
  }

  @override
  void dispose() {
    _resolveGeneration++;
    _scrollContext.dispose();
    _stopListening();
    _fadeController.dispose();
    super.dispose();
  }

  ImageProvider _resolveProvider(double width, double height, double dpr) {
    final cacheWidth = (width * dpr).round().clamp(32, 256);
    final cacheHeight = (height * dpr).round().clamp(32, 256);
    final uri = Uri.tryParse(widget.image);
    final isRemote =
        uri != null && (uri.scheme == 'http' || uri.scheme == 'https');
    return boundedImageProvider(
      isRemote ? NetworkImage(widget.image) : FileImage(File(widget.image)),
      width: cacheWidth,
      height: cacheHeight,
      cover: true,
    );
  }

  void _ensureListening(BuildContext context, ImageProvider provider) {
    final stream = ScrollAwareImageProvider(
      context: _scrollContext,
      imageProvider: provider,
    ).resolve(createLocalImageConfiguration(context));
    if (stream.key == _stream?.key) {
      return;
    }
    _stopListening();
    _stream = stream;
    _listening = true;
    _attaching = true;
    try {
      stream.addListener(_listener);
    } finally {
      _attaching = false;
    }
  }

  void _stopListening() {
    if (_listening) {
      _stream?.removeListener(_listener);
      _listening = false;
    }
    _stream = null;
  }

  void _handleImage(ImageInfo info, bool synchronousCall) {
    if (_phase == _PhotoPhase.ready) {
      info.dispose();
      return;
    }
    final source = widget.image;
    final cached = CalendarPhotoLuminanceCache.get(source);
    if (cached != null) {
      info.dispose();
      _finishReady(cached, synchronous: synchronousCall || _attaching);
      return;
    }
    // 尚未缓存该路径亮度：保留本次解码帧直至缩略图上半部回读结束，随后释放。
    final generation = _resolveGeneration;
    unawaited(_computeAndCacheLuminance(info, source, generation));
  }

  Future<void> _computeAndCacheLuminance(
    ImageInfo info,
    String source,
    int generation,
  ) async {
    try {
      final luminance = await CalendarPhotoLuminance.computeUpperHalf(
        info.image,
      );
      CalendarPhotoLuminanceCache.put(source, luminance);
      if (!mounted || generation != _resolveGeneration) {
        return;
      }
      _finishReady(luminance, synchronous: false);
    } catch (_) {
      if (!mounted || generation != _resolveGeneration) {
        return;
      }
      _finishReady(CalendarPhotoLuminance.defaultLuminance, synchronous: false);
    } finally {
      info.dispose();
    }
  }

  void _finishReady(double luminance, {required bool synchronous}) {
    if (!mounted) {
      return;
    }
    final instant =
        synchronous ||
        LongImageCaptureScope.isCapturingOf(context) ||
        ExpressiveMotion.reduceMotion(context);
    void apply() {
      _luminance = luminance;
      _phase = _PhotoPhase.ready;
      if (instant) {
        _wasSynchronouslyReady = true;
        _fadeController.value = 1;
      } else {
        _wasSynchronouslyReady = false;
        _fadeController.duration = ExpressiveMotion.duration(
          context,
          ExpressiveMotion.fast,
        );
        unawaited(_fadeController.forward(from: 0));
      }
    }

    if (_attaching) {
      apply();
    } else {
      setState(apply);
    }
  }

  void _handleError(Object error, StackTrace? stackTrace) {
    if (!mounted || _phase == _PhotoPhase.failed) {
      return;
    }
    if (_attaching) {
      _phase = _PhotoPhase.failed;
    } else {
      setState(() => _phase = _PhotoPhase.failed);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_phase == _PhotoPhase.failed) {
      return widget.fallback;
    }
    final colorScheme = Theme.of(context).colorScheme;
    final isLight = colorScheme.brightness == Brightness.light;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final headBounds = widget.bounds.insetBy(
      top: widget.topInset,
      bottom: CalendarCellPhotoTile.bottomInset,
    );

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final width = constraints.maxWidth.isFinite ? constraints.maxWidth : 48;
        final height = constraints.maxHeight.isFinite
            ? constraints.maxHeight
            : width;
        final provider = _resolveProvider(
          width.toDouble(),
          height.toDouble(),
          dpr,
        );
        _ensureListening(context, provider);
        if (_phase == _PhotoPhase.failed) {
          return widget.fallback;
        }

        final photoImage = CoverCroppedImage(
          image: provider,
          frameBuilder:
              (
                BuildContext context,
                Widget child,
                int? frame,
                bool wasSynchronouslyLoaded,
              ) {
                return expressiveImageFrameBuilder(
                  context,
                  child,
                  _phase == _PhotoPhase.ready ? frame : null,
                  _wasSynchronouslyReady && wasSynchronouslyLoaded,
                );
              },
          errorBuilder: (_, __, ___) => const SizedBox.shrink(),
        );

        final outsideFactor = widget.isOutside ? 0.4 : 1.0;
        final hairlineBase = colorScheme.outlineVariant.withValues(
          alpha: isLight ? 0.28 : 0.22,
        );

        return ClipRRect(
          borderRadius: widget.borderRadius,
          child: AnimatedBuilder(
            animation: _fadeAnimation,
            child: photoImage,
            builder: (BuildContext context, Widget? imageChild) {
              final t = _phase == _PhotoPhase.ready
                  ? _fadeAnimation.value
                  : 0.0;
              final settled = _phase == _PhotoPhase.ready && t >= 1.0;
              final veilAlpha = _luminance == null
                  ? 0.0
                  : CalendarPhotoLuminance.veilAlpha(
                      _luminance!,
                      colorScheme.brightness,
                    );

              Widget mediaLayer = Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  ?imageChild,
                  if (_phase == _PhotoPhase.ready && veilAlpha > 0)
                    ColoredBox(
                      color: Colors.black.withValues(alpha: veilAlpha * t),
                    ),
                ],
              );
              if (widget.isOutside) {
                mediaLayer = Opacity(opacity: 0.4, child: mediaLayer);
              }

              return Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  if (!settled)
                    ColoredBox(
                      color: colorScheme.surfaceContainerHighest.withValues(
                        alpha: widget.isOutside ? 0.4 * (1 - t) : 1.0,
                      ),
                    ),
                  mediaLayer,
                  IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: widget.borderRadius,
                        border: Border.all(
                          color: hairlineBase.withValues(
                            alpha: hairlineBase.a * outsideFactor,
                          ),
                          width: 0.5,
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    left: 0,
                    right: 0,
                    top: widget.topInset,
                    bottom: CalendarCellPhotoTile.bottomInset,
                    child: widget.headBuilder(context, t, headBounds),
                  ),
                ],
              );
            },
          ),
        );
      },
    );
  }
}
