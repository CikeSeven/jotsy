import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'ios_native_home_platform_view.dart';

/// 首页顶栏背后的单层 UIKit 模糊。标题和按钮仍由 Flutter 画在上面。
class IosHomeTopBarBlur extends StatelessWidget {
  const IosHomeTopBarBlur({
    super.key,
    required this.fill,
    required this.fadeFraction,
    required this.overhang,
    required this.visibleOverhang,
  });

  final Color fill;
  final double fadeFraction;
  final double overhang;
  final ValueListenable<double>? visibleOverhang;

  @override
  Widget build(BuildContext context) {
    final blur = ExcludeSemantics(
      child: IosNativeHomePlatformView(
        viewType: 'com.jotsy.diary/ios_top_bar_blur',
        state: {
          'brightness': Theme.of(context).brightness.name,
          'fill': fill.toARGB32(),
          'fadeFraction': fadeFraction,
        },
      ),
    );
    final visible = visibleOverhang;
    if (visible == null || overhang == 0) return blur;
    return Flow(
      clipBehavior: Clip.none,
      delegate: _VisibleBlur(overhang, visible),
      children: [blur],
    );
  }
}

/// 刊头在布局时才报出高度。绘制时把整片材质压到实际可见区，下缘锚定
/// 标签栏底部。这样遮罩与滚动在同一帧合成，无需逐帧重建或发通道消息。
class _VisibleBlur extends FlowDelegate {
  _VisibleBlur(this.overhang, this.visible) : super(repaint: visible);

  final double overhang;
  final ValueListenable<double> visible;

  @override
  void paintChildren(FlowPaintingContext context) {
    final height = context.size.height;
    final top = overhang - visible.value.clamp(0.0, overhang);
    if (top >= height) return;
    context.paintChild(
      0,
      transform: Matrix4.diagonal3Values(1, (height - top) / height, 1)
        ..setTranslationRaw(0, top, 0),
    );
  }

  @override
  bool shouldRepaint(_VisibleBlur oldDelegate) =>
      overhang != oldDelegate.overhang || visible != oldDelegate.visible;
}
