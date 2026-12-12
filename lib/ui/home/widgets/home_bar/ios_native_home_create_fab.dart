// 底栏上方的新建胶囊只在首页的 Flutter 图层中挂载。UIKit 负责绘制、触觉和
// 读屏，Flutter 保留当前 Tab 的业务回调以及 FAB 的位置和显隐。

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../widgets/launch_reveal.dart';
import 'ios_native_home_platform_view.dart';

class IosNativeHomeCreateFab extends StatelessWidget {
  const IosNativeHomeCreateFab({
    super.key,
    required this.label,
    required this.interactive,
    required this.onPressed,
    this.onLongPress,
    this.longPressHint,
  });

  static const _viewType = 'com.jotsy.diary/ios_native_create_fab';
  static final _gestures = <Factory<OneSequenceGestureRecognizer>>{
    Factory<TapGestureRecognizer>(TapGestureRecognizer.new),
    Factory<LongPressGestureRecognizer>(LongPressGestureRecognizer.new),
  };

  final String label;
  final bool interactive;
  final VoidCallback onPressed;
  final VoidCallback? onLongPress;
  final String? longPressHint;

  static double _fontSizeOf(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(15);

  static double heightOf(BuildContext context) =>
      math.max(56, (_fontSizeOf(context) * 1.25).ceilToDouble() + 20);

  static bool _contains(Offset point, Size size) => RRect.fromRectAndRadius(
    Offset.zero & size,
    Radius.circular(size.height / 2),
  ).contains(point);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final textDirection = Directionality.of(context);
    final fontSize = _fontSizeOf(context);
    final canPress = interactive && (ModalRoute.isCurrentOf(context) ?? true);
    final labelWidth = TextPainter.computeWidth(
      text: TextSpan(
        text: label,
        style: theme.textTheme.labelLarge?.copyWith(
          fontSize: fontSize,
          fontWeight: FontWeight.w600,
        ),
      ),
      textDirection: textDirection,
      maxLines: 1,
    );
    // 预留原生按钮的图标、图文间距及内边距。极大字号时 UIKit 单行截断，
    // 读屏仍使用未截断的标签。
    final preferredWidth = math.max(56.0, labelWidth.ceilToDouble() + 72);
    return LayoutBuilder(
      builder: (context, constraints) => SizedBox(
        width: math.min(preferredWidth, constraints.maxWidth),
        height: heightOf(context),
        child: LaunchReveal.builder(
          slot: LaunchRevealSlot.action,
          // 玻璃依靠 UIKit 取样，启动时只用 LaunchReveal 的缩放。
          builder: (context, progress, child) =>
              Offstage(offstage: progress == 0, child: child),
          child: IgnorePointer(
            ignoring: !canPress,
            child: IosNativeHomeHitRegion(
              contains: _contains,
              child: IosNativeHomePlatformView(
                viewType: _viewType,
                state: {
                  'accentColor': theme.colorScheme.primary.toARGB32(),
                  'brightness': theme.brightness.name,
                  'fontSize': fontSize,
                  'highContrast': MediaQuery.highContrastOf(context),
                  'interactive': canPress,
                  'label': label,
                  'longPressHint': longPressHint,
                  'rtl': textDirection == TextDirection.rtl,
                },
                onNativeCall: (call) {
                  if (!canPress) return;
                  switch (call.method) {
                    case 'onCreateTap':
                      onPressed();
                    case 'onCreateLongPress':
                      onLongPress?.call();
                    default:
                      throw MissingPluginException(call.method);
                  }
                },
                gestureRecognizers: _gestures,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
