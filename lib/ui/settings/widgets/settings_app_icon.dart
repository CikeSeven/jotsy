import 'package:flutter/material.dart';

import '../../../core/services/app_platform.dart';
import '../../widgets/expressive_image_frame.dart';
import '../../widgets/long_image/long_image_policy.dart';

/// 关于与软件更新共用的应用图标，保留各自卡片的尺寸和留白。
class SettingsAppIcon extends StatelessWidget {
  const SettingsAppIcon.about({super.key})
    : _size = 92,
      _radius = 28,
      _iconSize = 72,
      _iconRadius = 20;

  const SettingsAppIcon.update({super.key})
    : _size = 56,
      _radius = 18,
      _iconSize = 42,
      _iconRadius = 12;

  final double _size;
  final double _radius;
  final double _iconSize;
  final double _iconRadius;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final apple = AppPlatform.isIOS || AppPlatform.isMacOS;
    final asset = !apple
        ? 'assets/app_icon/mingcute_icon.png'
        : theme.brightness == Brightness.dark
        ? 'assets/app_icon/apple/dark.png'
        : 'assets/app_icon/apple/default.png';
    final pixels = (_iconSize * MediaQuery.devicePixelRatioOf(context)).round();
    final icon = Image(
      image: boundedImageProvider(
        AssetImage(asset),
        width: pixels,
        height: pixels,
        cover: true,
      ),
      width: _iconSize,
      height: _iconSize,
      fit: BoxFit.cover,
      frameBuilder: expressiveImageFrameBuilder,
    );
    return Container(
      width: _size,
      height: _size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(_radius),
      ),
      // Icon Composer 已合成透明圆角和边缘高光，不能再按旧图标的半径裁剪。
      child: apple
          ? icon
          : ClipRRect(
              borderRadius: BorderRadius.circular(_iconRadius),
              child: icon,
            ),
    );
  }
}
