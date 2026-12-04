import 'package:flutter/widgets.dart';

import '../../../core/services/live_photo_parser.dart';
import '../../../core/services/live_photo_service.dart';

/// 探测本地图片是否为实况照片，状态变化时重建 [builder]。
///
/// 已缓存的结果在首帧同步给出（正文里看过的图进入看图页时不会闪现角标）；
/// 未缓存时先以 null 构建，探测完成后再 `setState`。[enabled] 为 false
/// （离屏媒体）时只复用缓存，不发起新的磁盘读取。
class LivePhotoSourceBuilder extends StatefulWidget {
  const LivePhotoSourceBuilder({
    super.key,
    required this.source,
    required this.builder,
    this.enabled = true,
  });

  final String source;
  final bool enabled;
  final Widget Function(BuildContext context, LivePhotoMetadata? metadata)
  builder;

  @override
  State<LivePhotoSourceBuilder> createState() => _LivePhotoSourceBuilderState();
}

class _LivePhotoSourceBuilderState extends State<LivePhotoSourceBuilder> {
  LivePhotoMetadata? _metadata;

  @override
  void initState() {
    super.initState();
    _resolve(synchronousOnly: false);
  }

  @override
  void didUpdateWidget(LivePhotoSourceBuilder oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.source != widget.source) {
      _metadata = null;
      _resolve(synchronousOnly: false);
    } else if (!oldWidget.enabled && widget.enabled) {
      _resolve(synchronousOnly: false);
    }
  }

  void _resolve({required bool synchronousOnly}) {
    final source = widget.source;
    if (LivePhotoService.isResolved(source)) {
      _metadata = LivePhotoService.peek(source);
      return;
    }
    if (!widget.enabled || synchronousOnly) return;
    LivePhotoService.resolve(
      source,
      isStillNeeded: () => mounted && widget.enabled && source == widget.source,
    ).then((LivePhotoMetadata? result) {
      if (!mounted || source != widget.source) return;
      if (!LivePhotoService.isResolved(source)) return;
      if (result != _metadata) {
        setState(() => _metadata = result);
      }
    });
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _metadata);
}
