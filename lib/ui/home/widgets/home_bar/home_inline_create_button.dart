import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../app_surface/widgets/app_glass_fab.dart';
import '../../../app_surface/widgets/app_glass_scope.dart';
import '../../../widgets/glass/glass_reveal.dart';
import '../../../widgets/glass/outer_shadow_painter.dart';
import '../../models/home_bar_style/home_bar_resolved_style.dart';

/// 与悬浮底栏并排的新建按钮：边长为栏高的方块，圆角与胶囊相同（完整胶囊
/// 时就是直径为栏高的圆，与胶囊两端的半圆同一弧度），主色容器底色 + 加号
/// 图标，投影与胶囊同源。
///
/// “小控件”为玻璃时与全局 FAB 同一外壳（[AppGlassFab]：主色玻璃、玻璃
/// 描边与投影，浮在列表上总是模糊），否则为实色。
///
/// [label] 用作提示与读屏文字（如“新建”“写进「旅行」”“新待办”），按钮
/// 本身只有图标；给了 [onLongPress] 时（待办 Tab 长按展开切换视图面板），
/// 触控长按交给该回调（Tooltip 仅保留鼠标悬停，不弹出气泡），并把
/// [longPressHint] 作为读屏的长按说明。[progress] 为显现进度：实色按钮直接
/// 按比例淡入；玻璃按钮不能放进透明度层，改经 [GlassReveal] 由玻璃自己淡入
/// （调用方的入场同理，见 [isGlass]）。
class HomeInlineCreateButton extends StatelessWidget {
  const HomeInlineCreateButton({
    super.key,
    required this.style,
    required this.label,
    required this.onPressed,
    this.onLongPress,
    this.longPressHint,
    this.progress = 1,
  });

  static const double iconSize = 20;

  final HomeBarResolvedStyle style;
  final String label;
  final VoidCallback onPressed;
  final VoidCallback? onLongPress;
  final String? longPressHint;
  final double progress;

  /// 当前材质下按钮是否为玻璃：调用方据此在入场时用 [GlassReveal] 代替
  /// Opacity。
  static bool isGlass(BuildContext context) =>
      AppGlass.of(context).isGlass(AppGlassComponent.controls);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final side = style.barHeight;
    final radius = BorderRadius.circular(style.cornerRadius);
    final longPress = onLongPress;
    void handleLongPress() {
      // Android 上 InkWell 已自动经 Feedback.forLongPress 震动；iOS 补一次
      // 中等触觉，避免 Android 震两次。
      if (Theme.of(context).platform == TargetPlatform.iOS) {
        unawaited(HapticFeedback.mediumImpact());
      }
      longPress!();
    }

    final surface = isGlass(context)
        ? GlassReveal(
            progress: progress.clamp(0.0, 1.0),
            child: AppGlassFab(
              borderRadius: radius,
              child: SizedBox.square(
                dimension: side,
                child: InkWell(
                  onTap: onPressed,
                  onLongPress: longPress == null ? null : handleLongPress,
                  child: Center(
                    child: FaIcon(
                      FontAwesomeIcons.plus,
                      size: iconSize,
                      color: AppGlassFab.foregroundOf(context),
                    ),
                  ),
                ),
              ),
            ),
          )
        : Opacity(
            opacity: progress.clamp(0.0, 1.0),
            child: CustomPaint(
              painter: OuterShadowPainter(
                color: style.shadowColor,
                borderRadius: radius,
              ),
              child: SizedBox.square(
                dimension: side,
                child: Material(
                  color: scheme.primaryContainer,
                  shape: RoundedRectangleBorder(borderRadius: radius),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: onPressed,
                    onLongPress: longPress == null ? null : handleLongPress,
                    child: Center(
                      child: FaIcon(
                        FontAwesomeIcons.plus,
                        size: iconSize,
                        color: scheme.onPrimaryContainer,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
    return Semantics(
      container: true,
      button: true,
      label: label,
      onLongPressHint: longPress == null ? null : longPressHint,
      child: Tooltip(
        message: label,
        excludeFromSemantics: true,
        // 有自定义长按动作时关闭触控长按触发 Tooltip，避免长按弹出残留
        // 气泡；鼠标悬停仍照常显示（见 RawTooltip.triggerMode）。
        triggerMode: longPress == null ? null : TooltipTriggerMode.manual,
        child: surface,
      ),
    );
  }
}
