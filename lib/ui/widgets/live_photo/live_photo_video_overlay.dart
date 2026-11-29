import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../../../app/theme/expressive_motion.dart';
import 'live_photo_playback_controller.dart';

/// 将实况视频叠加在静态照片之上的过渡层。
///
/// 静止态下完全透明且不拦截指针事件（双击缩放、捏合、拖动与点按全部透传给
/// 下层图片）；播放时以 `ExpressiveMotion.fast` 交叉淡入，并附带极轻微的
/// 缩放呼吸感（遵守系统减少动态效果设置）。
class LivePhotoVideoOverlay extends StatelessWidget {
  const LivePhotoVideoOverlay({
    super.key,
    required this.controller,
    required this.child,
    this.fit = BoxFit.contain,
    this.subtleZoom = true,
  });

  final LivePhotoPlaybackController controller;
  final Widget child;
  final BoxFit fit;

  /// 播放时是否叠加轻微的 1.02 倍聚焦放大（遵守减少动画设置）。
  final bool subtleZoom;

  @override
  Widget build(BuildContext context) {
    final fast = ExpressiveMotion.duration(context, ExpressiveMotion.fast);
    final reduce = ExpressiveMotion.reduceMotion(context);
    return ListenableBuilder(
      listenable: controller,
      child: child,
      builder: (BuildContext context, Widget? still) {
        final vc = controller.videoController;
        final playing = controller.isPlaying && vc != null;
        final videoSize = vc?.value.size;
        final hasValidSize =
            videoSize != null && videoSize.width > 0 && videoSize.height > 0;
        final content = Stack(
          fit: StackFit.passthrough,
          alignment: Alignment.center,
          children: <Widget>[
            still!,
            if (vc != null)
              Positioned.fill(
                child: IgnorePointer(
                  child: AnimatedOpacity(
                    opacity: playing ? 1 : 0,
                    duration: fast,
                    curve: ExpressiveMotion.effects,
                    child: ClipRect(
                      child: hasValidSize
                          ? FittedBox(
                              fit: fit,
                              child: SizedBox(
                                width: videoSize.width,
                                height: videoSize.height,
                                child: VideoPlayer(vc),
                              ),
                            )
                          : VideoPlayer(vc),
                    ),
                  ),
                ),
              ),
          ],
        );
        if (!subtleZoom || reduce) return content;
        return AnimatedScale(
          scale: playing ? 1.02 : 1.0,
          duration: fast,
          curve: ExpressiveMotion.effects,
          child: content,
        );
      },
    );
  }
}
