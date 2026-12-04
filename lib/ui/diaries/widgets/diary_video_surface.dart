import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/diaries/controllers/diary_video_player_controller.dart';
import 'package:node_diary/ui/widgets/delayed_loading_indicator.dart';
import 'package:node_diary/ui/widgets/double_tap_zoom_viewer.dart';
import 'package:node_diary/ui/widgets/expressive_icon_swap.dart';
import 'package:node_diary/ui/widgets/expressive_image_frame.dart';
import 'package:node_diary/ui/widgets/long_image/long_image_policy.dart';
import 'package:node_diary/ui/widgets/width_layout_builder.dart';
import 'package:video_player/video_player.dart';

/// 视频画面：按视频比例 contain 居中，点按画面播放 / 暂停，暂停时中央有大
/// 播放按钮。
///
/// [zoomable] 为 true 时（全屏页、“这天的照片”预览、存储管理预览）画面可
/// 双指捏合放大、放大后单指平移，与看图页同一个 [DoubleTapZoomViewer]（#252）；
/// 未放大时不响应双击，单击立即播放 / 暂停，放大后双击复原（此时单击要等
/// 双击判定）。播放按钮叠在缩放层之上，不随画面放大。[onZoomChanged] 报告
/// 放大态，宿主据此锁住翻页与下拉关闭。正文里的视频卡片不开启：它在滚动
/// 的正文里，捏合会与页面滚动冲突，要放大先进全屏。
///
/// [onTap] 取代“点按画面播放 / 暂停”（全屏页用来显示 / 隐藏上下栏），此时
/// 播放 / 暂停只经中央的按钮；[showPauseButton] 为 true 时播放中也显示
/// 中央按钮（换成暂停），全屏页随上下栏一起出现与隐藏。
class DiaryVideoSurface extends StatelessWidget {
  const DiaryVideoSurface({
    super.key,
    required this.controller,
    this.posterPath,
    this.posterRevision = 0,
    this.onPosterError,
    this.onPosterLoaded,
    this.zoomable = false,
    this.onZoomChanged,
    this.onTap,
    this.showPauseButton = false,
  });
  final DiaryVideoPlayerController controller;

  /// 播放器初始化期间垫在加载态下方的封面帧路径，避免点击播放瞬间闪白。
  final String? posterPath;
  final int posterRevision;
  final VoidCallback? onPosterError;
  final VoidCallback? onPosterLoaded;
  final bool zoomable;
  final ValueChanged<bool>? onZoomChanged;
  final VoidCallback? onTap;
  final bool showPauseButton;

  @override
  Widget build(BuildContext context) {
    // 本地视频通常很快就绪：超过 300ms 才出现等待指示，避免每张视频卡闪一下；
    // 已有封面帧时在初始化期间保留封面画面，防止点击播放到首帧就绪之间出现白屏。
    if (controller.isLoading) {
      final loading = DelayedLoadingIndicator(
        semanticLabel: context.l10n.videoLoading,
      );
      final poster = posterPath;
      if (poster == null) return loading;
      return ColoredBox(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        child: Stack(
          fit: StackFit.expand,
          children: [
            _VideoPosterImage(
              posterPath: poster,
              revision: posterRevision,
              onError: onPosterError,
              onLoaded: onPosterLoaded,
            ),
            loading,
          ],
        ),
      );
    }
    final value = controller.player.value;
    final ratio = value.aspectRatio.isFinite && value.aspectRatio > 0
        ? value.aspectRatio
        : 16 / 9;
    final picture = Center(
      child: AspectRatio(
        aspectRatio: ratio,
        child: VideoPlayer(controller.player),
      ),
    );
    final playing = value.isPlaying;
    final showButton = !playing || showPauseButton;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap ?? () => unawaited(controller.toggle()),
      child: Stack(
        alignment: Alignment.center,
        fit: StackFit.expand,
        children: [
          if (zoomable)
            DoubleTapZoomViewer(
              doubleTapZoomsIn: false,
              onZoomChanged: onZoomChanged,
              child: picture,
            )
          else
            picture,
          // 暂停时的大播放按钮缩放淡入、开始播放时淡出，而不是硬切；全屏页
          // 显示上下栏时播放中换成暂停按钮。
          ExpressiveIconSwap(
            switchKey: showButton ? playing : 'hidden',
            child: showButton
                ? Center(
                    child: IconButton.filledTonal(
                      tooltip: playing
                          ? context.l10n.videoPause
                          : context.l10n.videoPlay,
                      onPressed: () => unawaited(controller.toggle()),
                      icon: FaIcon(
                        playing
                            ? FontAwesomeIcons.pause
                            : FontAwesomeIcons.play,
                        size: 24,
                      ),
                    ),
                  )
                : const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }
}

/// 正文视频卡片尚未激活播放时的轻量封面画面：不创建原生播放器，只在视口附近
/// 解码缓存的封面帧；点按画面或中央播放按钮后由外层申请租约并开始播放。
class DiaryVideoIdleSurface extends StatelessWidget {
  const DiaryVideoIdleSurface({
    super.key,
    required this.posterPath,
    required this.onPlay,
    this.posterRevision = 0,
    this.onPosterError,
    this.onPosterLoaded,
  });

  final String? posterPath;
  final VoidCallback? onPlay;
  final int posterRevision;
  final VoidCallback? onPosterError;
  final VoidCallback? onPosterLoaded;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final poster = posterPath;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onPlay,
      child: ColoredBox(
        color: colors.surfaceContainerHighest,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (poster != null)
              _VideoPosterImage(
                posterPath: poster,
                revision: posterRevision,
                onError: onPosterError,
                onLoaded: onPosterLoaded,
              ),
            Center(
              child: IconButton.filledTonal(
                tooltip: context.l10n.videoPlay,
                onPressed: onPlay,
                icon: const FaIcon(FontAwesomeIcons.play, size: 24),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 视频封面帧图片：按宽度与像素比缓存 [boundedImageProvider]，仅在无界约束时
/// 读取屏宽（避免在 [WidthLayoutBuilder] 内订阅视口高度变化），并在缓存文件被
/// 系统清理或损坏时通知宿主失效重试。
class _VideoPosterImage extends StatefulWidget {
  const _VideoPosterImage({
    required this.posterPath,
    required this.revision,
    this.onError,
    this.onLoaded,
  });

  final String posterPath;
  final int revision;
  final VoidCallback? onError;
  final VoidCallback? onLoaded;

  @override
  State<_VideoPosterImage> createState() => _VideoPosterImageState();
}

class _VideoPosterImageState extends State<_VideoPosterImage> {
  ImageProvider? _provider;
  String? _providerPath;
  int _providerDecodeWidth = 0;
  int _providerRevision = -1;
  bool _reportedError = false;
  bool _reportedLoaded = false;

  @override
  void didUpdateWidget(_VideoPosterImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.posterPath != widget.posterPath ||
        oldWidget.revision != widget.revision) {
      _provider = null;
      _providerPath = null;
      _providerDecodeWidth = 0;
      _providerRevision = -1;
      _reportedError = false;
      _reportedLoaded = false;
    }
  }

  ImageProvider _resolveProvider(int decodeWidth) {
    final existing = _provider;
    if (existing != null &&
        _providerPath == widget.posterPath &&
        _providerDecodeWidth == decodeWidth &&
        _providerRevision == widget.revision) {
      return existing;
    }
    _providerPath = widget.posterPath;
    _providerDecodeWidth = decodeWidth;
    _providerRevision = widget.revision;
    return _provider = boundedImageProvider(
      FileImage(File(widget.posterPath)),
      width: decodeWidth,
    );
  }

  void _reportError(ImageProvider failedProvider) {
    if (_reportedError) return;
    _reportedError = true;
    unawaited(failedProvider.evict());
    final callback = widget.onError;
    if (callback == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) callback();
    });
  }

  void _reportLoaded() {
    if (_reportedLoaded) return;
    _reportedLoaded = true;
    widget.onLoaded?.call();
  }

  @override
  Widget build(BuildContext context) {
    return WidthLayoutBuilder(
      builder: (context, width) {
        final logicalWidth = width.isFinite && width > 0
            ? width
            : MediaQuery.sizeOf(context).width;
        final decodeWidth =
            (logicalWidth * MediaQuery.devicePixelRatioOf(context)).ceil();
        final provider = _resolveProvider(decodeWidth);
        return Image(
          key: ValueKey<(String, int)>((widget.posterPath, widget.revision)),
          image: provider,
          fit: BoxFit.contain,
          gaplessPlayback: true,
          frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
            if (frame != null || wasSynchronouslyLoaded) {
              _reportLoaded();
            }
            return expressiveImageFrameBuilder(
              context,
              child,
              frame,
              wasSynchronouslyLoaded,
            );
          },
          errorBuilder: (_, _, _) {
            _reportError(provider);
            return const SizedBox.shrink();
          },
        );
      },
    );
  }
}
