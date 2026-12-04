import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/core/services/app_memory_manager.dart';
import 'package:node_diary/core/services/app_platform.dart';
import 'package:node_diary/ui/widgets/delayed_loading_indicator.dart';
import 'package:node_diary/ui/widgets/expressive_image_frame.dart';
import 'package:node_diary/ui/widgets/long_image/long_image_policy.dart';

/// 看图页的原图：本地路径或网络 URL，解码完成后淡入
/// （[expressiveImageFrameBuilder]）。
///
/// 按屏幕物理分辨率动态封顶解码边长（移动端上限 2560px ≈ 25 MiB RGBA，桌面
/// 端上限 3072px ≈ 36 MiB RGBA，不超过 [maxDecodeExtent]），既保证双指放大
/// 清晰度，又避免单张 50MP 照片吃掉 64+ MiB 瞬间冲刷掉整份全局缩略图缓存；
/// 退出该看图页时自动把大图条目从全局 `ImageCache` 逐出并请求原生归还堆页。
///
/// [placeholderBehind] 为 true 时下方已有来源画面垫底（共享元素飞入的初始页）：
/// 不再显示网络加载指示，加载失败也保持来源画面，而不是在画面上再叠一个失败
/// 图标。
class ImageViewerFullImage extends StatefulWidget {
  const ImageViewerFullImage({
    super.key,
    required this.source,
    required this.fit,
    required this.placeholderBehind,
  });

  final String source;
  final BoxFit fit;
  final bool placeholderBehind;

  /// 解码后长边的绝对上限（像素）。
  static const int maxDecodeExtent = 4096;

  @override
  State<ImageViewerFullImage> createState() => _ImageViewerFullImageState();
}

class _ImageViewerFullImageState extends State<ImageViewerFullImage> {
  ImageProvider? _provider;
  String? _providerSource;
  int? _providerExtent;

  int _resolveDecodeExtent(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final platformCap = AppPlatform.isDesktop ? 3072 : 2560;
    final screenBound = (size.longestSide * dpr * 1.5).round();
    final target = screenBound > 0 ? math.max(1920, screenBound) : platformCap;
    return math.min(
      ImageViewerFullImage.maxDecodeExtent,
      math.min(platformCap, target),
    );
  }

  ImageProvider _ensureProvider(
    BuildContext context, {
    required bool isRemote,
  }) {
    final extent = _resolveDecodeExtent(context);
    if (_provider != null &&
        _providerSource == widget.source &&
        _providerExtent == extent) {
      return _provider!;
    }
    final previous = _provider;
    if (previous != null) {
      unawaited(previous.evict());
    }
    final base = isRemote
        ? NetworkImage(widget.source) as ImageProvider
        : FileImage(File(widget.source));
    final next = boundedImageProvider(base, width: extent, height: extent);
    _provider = next;
    _providerSource = widget.source;
    _providerExtent = extent;
    return next;
  }

  @override
  void dispose() {
    final provider = _provider;
    _provider = null;
    if (provider != null) {
      unawaited(provider.evict());
      unawaited(AppMemoryManager.instance.requestNativeTrimAfterHeavyWork());
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final uri = Uri.tryParse(widget.source);
    final isRemote =
        uri != null && (uri.scheme == 'http' || uri.scheme == 'https');
    final provider = _ensureProvider(context, isRemote: isRemote);
    Widget fallback(BuildContext context, Object error, StackTrace? stack) =>
        widget.placeholderBehind
        ? const SizedBox.shrink()
        : const _ImageFallback();
    if (isRemote) {
      return Image(
        image: provider,
        fit: widget.fit,
        frameBuilder: expressiveImageFrameBuilder,
        // 下载中的网络图只在等待超过 300ms 时才出现指示器。
        loadingBuilder: widget.placeholderBehind
            ? null
            : (context, child, loadingProgress) => loadingProgress == null
                  ? child
                  : const DelayedLoadingIndicator(size: 48),
        errorBuilder: fallback,
      );
    }
    return Image(
      image: provider,
      fit: widget.fit,
      frameBuilder: expressiveImageFrameBuilder,
      errorBuilder: fallback,
    );
  }
}

class _ImageFallback extends StatelessWidget {
  const _ImageFallback();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: FaIcon(
        FontAwesomeIcons.image,
        size: 28,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    );
  }
}
