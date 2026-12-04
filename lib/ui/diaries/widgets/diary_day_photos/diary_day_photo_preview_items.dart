import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../../app/theme/app_spacing.dart';
import '../../../widgets/double_tap_zoom_viewer.dart';
import '../../../widgets/expressive_image_frame.dart';
import '../../../widgets/image_viewer_hero.dart';
import '../../../widgets/live_photo/live_photo_playback_controller.dart';
import '../../../widgets/live_photo/live_photo_video_overlay.dart';
import '../../controllers/diary_video_player_controller.dart';
import '../diary_video_controls.dart';
import '../diary_video_surface.dart';

// “这天的照片”预览页的单页：图片（双击 / 捏合缩放）与视频（封面帧 + 播放）。
// 翻页、勾选与插入在 DiaryDayPhotoPreviewPage。

/// 预览页的一张图片：整张 contain 居中，双击 / 捏合缩放（[DoubleTapZoomViewer]）。
///
/// 初始页带共享元素 [hero] 时沿用看图页的做法（[ImageViewerHeroTarget]）：
/// 原图比例的盒子里先显示缩略图画面，大图解码后淡入覆盖；放大后关闭 Hero，
/// 返回只淡出。宿主据 [onZoomChanged] 在放大时锁住翻页与下拉关闭。
class DiaryDayPhotoPreviewImage extends StatefulWidget {
  const DiaryDayPhotoPreviewImage({
    super.key,
    required this.image,
    required this.onZoomChanged,
    this.hero,
    this.active = true,
    this.isLivePhotoHint = false,
    this.probeLivePhoto,
    this.loadLiveVideoSource,
    this.onLiveControllerChanged,
    this.onLiveControllerDisposed,
    this.livePhotoPlayerFactory,
  });

  final ImageProvider image;
  final ValueChanged<bool> onZoomChanged;
  final ImageViewerHero? hero;

  /// 是否为当前页：翻离时立即停止并释放实况播放器；未激活页不主动探测实况。
  final bool active;

  /// 相册已知其为实况照片（如 iOS subtype）；Android 通过 [probeLivePhoto]
  /// 异步只读探测元信息，不提前提取视频。
  final bool isLivePhotoHint;

  /// 只读探测当前照片是否为实况照片（不触发视频提取写盘）。
  final Future<bool> Function()? probeLivePhoto;

  /// 按需获取实况照片的视频路径（仅在用户请求播放时调用）；非实况或读不到时返回 null。
  final Future<String?> Function()? loadLiveVideoSource;
  final ValueChanged<LivePhotoPlaybackController?>? onLiveControllerChanged;
  final ValueChanged<LivePhotoPlaybackController>? onLiveControllerDisposed;
  final LivePhotoVideoPlayerFactory? livePhotoPlayerFactory;

  @override
  State<DiaryDayPhotoPreviewImage> createState() =>
      _DiaryDayPhotoPreviewImageState();
}

class _DiaryDayPhotoPreviewImageState extends State<DiaryDayPhotoPreviewImage> {
  bool _zoomed = false;
  LivePhotoPlaybackController? _liveController;
  String? _resolvedLiveVideo;
  bool _probedLive = false;

  @override
  void initState() {
    super.initState();
    _initLivePhoto();
  }

  @override
  void didUpdateWidget(DiaryDayPhotoPreviewImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active && !widget.active) {
      unawaited(_liveController?.stop(releasePlayer: true));
    } else if (!oldWidget.active && widget.active) {
      _probeLiveIfNeeded();
    }
  }

  @override
  void dispose() {
    final controller = _liveController;
    _liveController = null;
    if (controller != null) {
      widget.onLiveControllerDisposed?.call(controller);
      controller.dispose();
    }
    super.dispose();
  }

  void _initLivePhoto() {
    if (widget.loadLiveVideoSource == null) return;
    if (widget.isLivePhotoHint) {
      _attachLiveController(synchronous: true);
      return;
    }
    if (widget.active) {
      _probeLiveIfNeeded();
    }
  }

  void _probeLiveIfNeeded() {
    if (_probedLive || _liveController != null) return;
    final probe = widget.probeLivePhoto;
    if (probe == null || widget.loadLiveVideoSource == null) return;
    _probedLive = true;
    unawaited(
      probe()
          .then((bool isLive) {
            if (!mounted || !isLive) return;
            _attachLiveController(synchronous: false);
          })
          .catchError((Object error) {
            debugPrint('Day photo live probe failed: $error');
          }),
    );
  }

  void _attachLiveController({required bool synchronous}) {
    if (_liveController != null) return;
    final loader = widget.loadLiveVideoSource;
    if (loader == null) return;
    final controller = LivePhotoPlaybackController(
      resolveVideoPath: () async {
        if (_resolvedLiveVideo != null) return _resolvedLiveVideo;
        final path = await loader();
        _resolvedLiveVideo = path;
        return path;
      },
      playerFactory: widget.livePhotoPlayerFactory,
    );
    _liveController = controller;
    if (synchronous) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && identical(_liveController, controller)) {
          widget.onLiveControllerChanged?.call(controller);
        }
      });
    } else {
      setState(() {});
      widget.onLiveControllerChanged?.call(controller);
    }
  }

  void _handleZoomChanged(bool zoomed) {
    if (mounted && zoomed != _zoomed) setState(() => _zoomed = zoomed);
    widget.onZoomChanged(zoomed);
  }

  Future<void> _startHoldPlay() async {
    final controller = _liveController;
    if (!widget.active || controller == null) return;
    unawaited(HapticFeedback.lightImpact());
    await controller.play(holdMode: true);
  }

  void _endHoldPlay() {
    _liveController?.endHold();
  }

  Widget _image(BoxFit fit) => Image(
    image: widget.image,
    fit: fit,
    frameBuilder: expressiveImageFrameBuilder,
    // 有共享元素时缩略图画面垫在下面，读不出大图也保持它，不再叠失败图标。
    errorBuilder: (BuildContext context, _, _) => widget.hero != null
        ? const SizedBox.shrink()
        : _PreviewUnavailable(
            icon: FontAwesomeIcons.image,
            message: context.l10n.diaryDayPhotosPreviewFailed,
          ),
  );

  @override
  Widget build(BuildContext context) {
    final hero = widget.hero;
    final live = _liveController;
    Widget content;
    if (hero == null) {
      content = Center(child: _image(BoxFit.contain));
      if (live != null) {
        content = LivePhotoVideoOverlay(
          controller: live,
          fit: BoxFit.contain,
          child: content,
        );
      }
    } else {
      Widget fullImage = _image(BoxFit.cover);
      if (live != null) {
        fullImage = LivePhotoVideoOverlay(
          controller: live,
          fit: BoxFit.cover,
          child: fullImage,
        );
      }
      content = HeroMode(
        enabled: !_zoomed,
        child: ImageViewerHeroTarget(hero: hero, fullImage: fullImage),
      );
    }
    Widget viewer = DoubleTapZoomViewer(
      onZoomChanged: _handleZoomChanged,
      child: content,
    );
    if (live != null) {
      viewer = Semantics(
        onLongPressHint: context.l10n.livePhotoLongPressHint,
        child: GestureDetector(
          onLongPressStart: (_) => unawaited(_startHoldPlay()),
          onLongPressEnd: (_) => _endHoldPlay(),
          onLongPressCancel: _endHoldPlay,
          child: viewer,
        ),
      );
    }
    return viewer;
  }
}

/// 预览页的一段视频：封面帧垫底，播放器就绪后叠上画面；下方一行播放 /
/// 暂停与进度（[DiaryVideoProgressBar]，与正文播放器同一套）。画面可捏合
/// 放大（[DiaryVideoSurface.zoomable]），放大态经 [onZoomChanged] 交给宿主
/// 锁住翻页与下拉关闭。
///
/// 时序：挂载后经 [loadSource] 取播放地址（相册原文件，不复制），取到才建
/// [DiaryVideoPlayerController] 并初始化；不自动播放。页面翻走时 PageView
/// 卸载本页，播放器随之释放；翻页时宿主另行暂停正在播放的视频
/// （[DiaryVideoPlayerController.pauseActive]）。取不到地址或初始化失败时
/// 封面帧上显示“无法播放”。
class DiaryDayPhotoPreviewVideo extends StatefulWidget {
  const DiaryDayPhotoPreviewVideo({
    super.key,
    required this.poster,
    required this.aspectRatio,
    required this.loadSource,
    required this.onZoomChanged,
    this.active = true,
  });

  final ImageProvider poster;
  final ValueChanged<bool> onZoomChanged;

  /// 是否处于当前可见页：非当前页不初始化原生解码器，滑走时立即释放，避免
  /// 相邻页同时持有多个原生 ExoPlayer / MediaCodec 缓冲（30–90 MiB）。
  final bool active;

  /// 视频画面的宽高比（相册记录的尺寸）；未知时为 null，封面帧按自身比例。
  final double? aspectRatio;
  final Future<String?> Function() loadSource;

  @override
  State<DiaryDayPhotoPreviewVideo> createState() =>
      _DiaryDayPhotoPreviewVideoState();
}

class _DiaryDayPhotoPreviewVideoState extends State<DiaryDayPhotoPreviewVideo> {
  DiaryVideoPlayerController? _player;
  bool _unavailable = false;
  int _generation = 0;
  // 保存稳定回调引用供租约控制器用 identical 比对，避免每次 tear-off 生成新闭包
  // 导致离页摘除失效、返页时误触发自释放而卡在封面。
  late final Future<void> Function() _leaseReleaser = _releasePlayer;

  @override
  void initState() {
    super.initState();
    if (widget.active) {
      unawaited(_activate());
    }
  }

  @override
  void didUpdateWidget(covariant DiaryDayPhotoPreviewVideo oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active == oldWidget.active) return;
    if (widget.active) {
      unawaited(_activate());
    } else {
      unawaited(_releasePlayer());
    }
  }

  Future<void> _activate() async {
    final generation = ++_generation;
    await DiaryVideoPlayerController.acquireInlineLease(_leaseReleaser);
    if (!mounted || !widget.active || generation != _generation) return;
    String? source;
    try {
      source = await widget.loadSource();
    } catch (error) {
      debugPrint('Day photo video source failed: $error');
    }
    if (!mounted || !widget.active || generation != _generation) return;
    if (source == null) {
      DiaryVideoPlayerController.detachInlineLease(_leaseReleaser);
      setState(() => _unavailable = true);
      return;
    }
    final player = DiaryVideoPlayerController(source: source);
    setState(() {
      _unavailable = false;
      _player = player;
    });
    unawaited(player.initialize());
  }

  Future<void> _releasePlayer() async {
    _generation++;
    DiaryVideoPlayerController.detachInlineLease(_leaseReleaser);
    final player = _player;
    if (player == null) return;
    if (mounted) {
      setState(() => _player = null);
    } else {
      _player = null;
    }
    // 严格等待原生播放器异步释放完成后再把全局租约交给下一段视频，避免快速
    // 滑页时多个 ExoPlayer / MediaCodec 缓冲重叠（docs/rules/media.md）。
    await player.disposeAsync();
  }

  @override
  void dispose() {
    _generation++;
    DiaryVideoPlayerController.detachInlineLease(_leaseReleaser);
    final player = _player;
    _player = null;
    player?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final player = _player;
    if (player == null) return _buildFrame(context, null);
    return AnimatedBuilder(
      animation: player,
      builder: (BuildContext context, _) => _buildFrame(context, player),
    );
  }

  Widget _buildFrame(BuildContext context, DiaryVideoPlayerController? player) {
    final failed = _unavailable || (player?.hasFailed ?? false);
    final ratio = widget.aspectRatio;
    final poster = Image(
      image: widget.poster,
      fit: BoxFit.contain,
      frameBuilder: expressiveImageFrameBuilder,
      errorBuilder: (_, _, _) => const SizedBox.shrink(),
    );
    return Column(
      children: <Widget>[
        Expanded(
          child: Stack(
            fit: StackFit.expand,
            children: <Widget>[
              Center(
                child: ratio == null
                    ? poster
                    : AspectRatio(aspectRatio: ratio, child: poster),
              ),
              // 读取中由 DiaryVideoSurface 自己显示延迟出现的等待指示，封面帧
              // 留在下面；就绪后画面盖住封面帧，点按播放 / 暂停。
              if (player != null && !failed)
                DiaryVideoSurface(
                  controller: player,
                  zoomable: true,
                  onZoomChanged: widget.onZoomChanged,
                ),
              if (failed)
                _PreviewUnavailable(
                  icon: FontAwesomeIcons.film,
                  message: context.l10n.videoPlaybackFailed,
                ),
            ],
          ),
        ),
        DiaryVideoPlaybackBar(player: failed ? null : player),
      ],
    );
  }
}

/// 读不出图片或放不了视频：居中的图标 + 一行说明。
class _PreviewUnavailable extends StatelessWidget {
  const _PreviewUnavailable({required this.icon, required this.message});

  final FaIconData icon;
  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return Center(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colorScheme.surfaceContainerHigh.withValues(alpha: 0.92),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.l,
            vertical: AppSpacing.m,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              FaIcon(icon, size: 16, color: colorScheme.onSurfaceVariant),
              const SizedBox(width: AppSpacing.s),
              Flexible(
                child: Text(
                  message,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
