import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:node_diary/core/services/live_photo_service.dart';
import 'package:node_diary/core/services/long_image_tile_service.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/widgets/double_tap_zoom_viewer.dart';
import 'package:node_diary/ui/widgets/image_viewer_full_image.dart';
import 'package:node_diary/ui/widgets/image_viewer_hero.dart';
import 'package:node_diary/ui/widgets/live_photo/live_photo_playback_controller.dart';
import 'package:node_diary/ui/widgets/live_photo/live_photo_video_overlay.dart';
import 'package:node_diary/ui/widgets/long_image/long_image_policy.dart';
import 'package:node_diary/ui/widgets/long_image/long_image_source_builder.dart';
import 'package:node_diary/ui/widgets/long_image/long_image_tiles_view.dart';

/// 看图页的一页：按图片比例选择普通显示或长图模式，并在实况照片上支持长按播放。
///
/// - 普通图：整张 contain 居中，双击 / 捏合缩放（[DoubleTapZoomViewer]）；
///   实况照片长按开始播放动态视频、松手或播完平滑淡回静态图，非实况图片长按
///   交给宿主（[onNonLiveLongPress]）弹出分享 / 保存面板；
/// - 长图（高 ≥ 宽 × 3，且按屏宽铺满后比视口高）：宽度铺满、从顶部开始，
///   拖动上下滚动，双击在原始大小与 2.5 倍之间切换；只解码可见范围上下各
///   一屏内的分片（[LongImageTilesView]）。
///
/// 初始页带共享元素 [hero] 时：普通图沿用原图比例盒子（[ImageViewerHeroTarget]）；
/// 长图的 Hero 包住整个视口。放大或已离开顶部时关闭 Hero，返回只淡出。
///
/// 输出：[onZoomChanged] 报告放大态；[onTallChanged] 报告长图模式；
/// [onLiveControllerChanged] 向宿主提供本页实况控制器（非实况时为 null），供
/// 宿主在顶层绘制随下拉淡出的实况胶囊与声音开关。
class ImageViewerImagePage extends StatefulWidget {
  const ImageViewerImagePage({
    super.key,
    required this.source,
    this.hero,
    required this.onZoomChanged,
    required this.onTallChanged,
    this.active = true,
    this.busy = false,
    this.onNonLiveLongPress,
    this.onLiveControllerChanged,
    this.onLiveControllerDisposed,
    this.onLivePlaybackFailed,
    this.livePhotoPlayerFactory,
  });

  final String source;
  final ImageViewerHero? hero;
  final ValueChanged<bool> onZoomChanged;
  final ValueChanged<bool> onTallChanged;

  /// 是否为当前停着的页：翻离时立即停止并释放实况原生播放器。
  final bool active;

  /// 宿主正在保存 / 分享时忽略长按与播放触发。
  final bool busy;

  /// 本页不是实况照片时的长按回调（弹出看图页操作面板）。
  final VoidCallback? onNonLiveLongPress;

  /// 实况控制器就绪或清除时回调给宿主（供顶层实况胶囊与锁翻页使用）。
  final ValueChanged<LivePhotoPlaybackController?>? onLiveControllerChanged;

  /// 本页卸载销毁其实况控制器时同步通知宿主摘除引用（宿主不得在此回调里
  /// `setState`）。
  final ValueChanged<LivePhotoPlaybackController>? onLiveControllerDisposed;

  /// 实况播放失败时的回调（由宿主展示统一提示条）。
  final VoidCallback? onLivePlaybackFailed;

  /// 测试用实况视频播放器工厂。
  final LivePhotoVideoPlayerFactory? livePhotoPlayerFactory;

  @override
  State<ImageViewerImagePage> createState() => _ImageViewerImagePageState();
}

class _ImageViewerImagePageState extends State<ImageViewerImagePage> {
  bool _zoomed = false;
  bool _scrolled = false;
  bool? _reportedTall;
  bool _isLivePhoto = false;
  LivePhotoPlaybackController? _liveController;

  @override
  void initState() {
    super.initState();
    _probeLivePhoto(synchronous: true);
  }

  @override
  void didUpdateWidget(ImageViewerImagePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.source != widget.source) {
      _disposeLiveController(notifyHost: true);
      _isLivePhoto = false;
      _probeLivePhoto(synchronous: true);
    } else if (oldWidget.active && !widget.active) {
      unawaited(_liveController?.stop(releasePlayer: true));
    } else if (!oldWidget.busy && widget.busy) {
      unawaited(_liveController?.stop(releasePlayer: false));
    }
  }

  @override
  void dispose() {
    _disposeLiveController(notifyHost: false);
    super.dispose();
  }

  void _probeLivePhoto({required bool synchronous}) {
    final source = widget.source;
    if (LivePhotoService.isResolved(source)) {
      final isLive = LivePhotoService.peek(source) != null;
      _applyLiveStatus(source, isLive, synchronous: synchronous);
      return;
    }
    LivePhotoService.resolve(source).then((metadata) {
      if (!mounted || source != widget.source) return;
      _applyLiveStatus(source, metadata != null, synchronous: false);
    });
  }

  void _applyLiveStatus(
    String source,
    bool isLive, {
    required bool synchronous,
  }) {
    if (isLive == _isLivePhoto) return;
    _isLivePhoto = isLive;
    if (isLive) {
      _liveController = LivePhotoPlaybackController(
        resolveVideoPath: () => LivePhotoService.extractVideo(source),
        playerFactory: widget.livePhotoPlayerFactory,
      );
    } else {
      _disposeLiveController(notifyHost: false);
    }
    final controller = _liveController;
    if (synchronous) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && source == widget.source) {
          widget.onLiveControllerChanged?.call(controller);
        }
      });
    } else {
      setState(() {});
      widget.onLiveControllerChanged?.call(controller);
    }
  }

  void _disposeLiveController({required bool notifyHost}) {
    final controller = _liveController;
    if (controller == null) return;
    _liveController = null;
    if (notifyHost) {
      widget.onLiveControllerChanged?.call(null);
    } else {
      widget.onLiveControllerDisposed?.call(controller);
    }
    controller.dispose();
  }

  void _handleZoomChanged(bool zoomed) {
    if (mounted && zoomed != _zoomed) {
      setState(() => _zoomed = zoomed);
    }
    widget.onZoomChanged(zoomed);
  }

  void _handleScrolledChanged(bool scrolled) {
    if (mounted && scrolled != _scrolled) {
      setState(() => _scrolled = scrolled);
    }
  }

  void _reportTall(bool tall) {
    if (_reportedTall == tall) return;
    _reportedTall = tall;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _reportedTall == tall) {
        widget.onTallChanged(tall);
      }
    });
  }

  double? _tallFactor(LongImageSnapshot snapshot) {
    final size = snapshot.size;
    if (snapshot.sizeResolved) {
      return size != null && snapshot.isLong ? size.height / size.width : null;
    }
    final hero = widget.hero;
    if (hero != null &&
        isLongImageSize(
          Size(
            hero.placeholder.width.toDouble(),
            hero.placeholder.height.toDouble(),
          ),
        )) {
      return 1 / hero.aspectRatio;
    }
    return null;
  }

  Future<void> _startHoldPlay() async {
    final controller = _liveController;
    if (widget.busy || !widget.active || controller == null) return;
    unawaited(HapticFeedback.lightImpact());
    final ok = await controller.play(holdMode: true);
    if (!ok && mounted) {
      widget.onLivePlaybackFailed?.call();
    }
  }

  void _endHoldPlay() {
    _liveController?.endHold();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final body = LongImageSourceBuilder(
      source: widget.source,
      builder: (BuildContext context, LongImageSnapshot snapshot) {
        final factor = _tallFactor(snapshot);
        return LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            final viewport = constraints.biggest;
            final tall =
                factor != null && viewport.width * factor > viewport.height;
            _reportTall(tall);
            return tall
                ? _buildTall(context, factor, snapshot.tiles, viewport)
                : _buildNormal();
          },
        );
      },
    );

    if (_isLivePhoto) {
      return Semantics(
        onLongPressHint: l10n.livePhotoLongPressHint,
        child: GestureDetector(
          onLongPressStart: (_) => unawaited(_startHoldPlay()),
          onLongPressEnd: (_) => _endHoldPlay(),
          onLongPressCancel: _endHoldPlay,
          child: body,
        ),
      );
    }

    return Semantics(
      onLongPressHint: l10n.imageViewerMoreActions,
      child: GestureDetector(
        onLongPress: widget.busy ? null : widget.onNonLiveLongPress,
        child: body,
      ),
    );
  }

  Widget _buildNormal() {
    final hero = widget.hero;
    final live = _liveController;
    if (hero == null) {
      Widget content = Center(
        child: ImageViewerFullImage(
          source: widget.source,
          fit: BoxFit.contain,
          placeholderBehind: false,
        ),
      );
      if (live != null) {
        content = LivePhotoVideoOverlay(
          controller: live,
          fit: BoxFit.contain,
          child: content,
        );
      }
      return DoubleTapZoomViewer(
        onZoomChanged: _handleZoomChanged,
        child: content,
      );
    }
    Widget fullImage = ImageViewerFullImage(
      source: widget.source,
      fit: BoxFit.cover,
      placeholderBehind: true,
    );
    if (live != null) {
      fullImage = LivePhotoVideoOverlay(
        controller: live,
        fit: BoxFit.cover,
        child: fullImage,
      );
    }
    // 放大后返回不做飞行（放大的画面飞回缩略图会先猛地缩一大截），只淡出。
    return DoubleTapZoomViewer(
      onZoomChanged: _handleZoomChanged,
      child: HeroMode(
        enabled: !_zoomed,
        child: ImageViewerHeroTarget(hero: hero, fullImage: fullImage),
      ),
    );
  }

  Widget _buildTall(
    BuildContext context,
    double factor,
    LongImageTiles? tiles,
    Size viewport,
  ) {
    final hero = widget.hero;
    // 看图页长图单宽封顶 2048px（约 6–8 MiB/片），避免 3× 屏宽 × 2 倍导致每片
    // 20 MiB、3 视口同时活跃超过 100 MiB。
    final rawDecodeWidth =
        (viewport.width * MediaQuery.devicePixelRatioOf(context) * 1.5).ceil();
    final decodeWidth = rawDecodeWidth.clamp(1, 2048);
    final placeholder = hero != null && _placeholderFits(hero, tiles)
        ? hero.placeholder
        : null;
    Widget viewer = DoubleTapZoomViewer.tall(
      contentHeightFactor: factor,
      onZoomChanged: _handleZoomChanged,
      onScrolledChanged: _handleScrolledChanged,
      builder: (BuildContext context, Size contentSize, Rect visible) {
        final height = contentSize.height;
        final start = (visible.top - visible.height) / height;
        final end = (visible.bottom + visible.height) / height;
        return Stack(
          fit: StackFit.expand,
          children: <Widget>[
            if (placeholder != null)
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                height:
                    contentSize.width * placeholder.height / placeholder.width,
                child: RawImage(image: placeholder, fit: BoxFit.fill),
              ),
            if (tiles != null)
              Positioned.fill(
                child: LongImageTilesView(
                  tiles: tiles,
                  decodeWidth: decodeWidth,
                  visibleStart: start,
                  visibleEnd: end,
                ),
              ),
          ],
        );
      },
    );
    if (hero != null) {
      viewer = HeroMode(
        enabled: !_zoomed && !_scrolled,
        child: ImageHero(tag: hero.tag, child: viewer),
      );
    }
    final live = _liveController;
    if (live != null) {
      // 长图模式把实况视频叠在当前视口区域，确保滚动到任意位置长按或点按
      // 实况角标都能直接看到播放画面，不会落到长画布视口之外。
      viewer = LivePhotoVideoOverlay(
        controller: live,
        fit: BoxFit.contain,
        subtleZoom: false,
        child: viewer,
      );
    }
    return viewer;
  }

  static bool _placeholderFits(ImageViewerHero hero, LongImageTiles? tiles) {
    if (tiles == null) return true;
    bool close(double a, double b) => (a - b).abs() <= b * 0.02;
    final aspect = hero.aspectRatio;
    final first = tiles.tiles.first;
    return close(aspect, tiles.width / tiles.height) ||
        close(aspect, tiles.width / first.height);
  }
}
