import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../app/theme/app_breakpoints.dart';
import '../../../app/theme/expressive_motion.dart';
import '../../app_surface/widgets/app_glass_scope.dart';
import '../glass/glass_reveal.dart';
import '../glass/glass_surface.dart';
import '../glass/ios_liquid_glass_surface.dart';
import '../width_layout_builder.dart';
import 'floating_island.dart';

/// 浮岛顶栏的布局：状态栏下方一行，左岛（返回）、居中的标题胶囊、右岛
/// （动作），没有整条底色——页面内容从岛与岛之间露出来。
///
/// - 几何：岛高 48，上下各留 [islandGap]，状态栏下方一共占 [extent]（56，
///   与原来的整条顶栏同高，内容的上边距因此不变）。左右离内容列边缘
///   [edgeInset]：给出 [contentMaxWidth] 时与居中的正文列对齐（宽窗口不贴
///   窗口边），否则离屏幕边 12。
/// - 标题胶囊真正居中（[NavigationToolbar]），放不下时在两岛之间收窄、
///   省略号截断。
/// - 显隐：[reveal]（1 显示、0 隐藏，可略微越过 1 的弹簧过冲）推动整行上移
///   离开屏幕并淡出；玻璃时淡出经 [GlassReveal]，经典时用 Opacity。几乎
///   隐藏时不接收点按、不进读屏。
class FloatingTopBar extends StatelessWidget {
  const FloatingTopBar({
    super.key,
    this.leading,
    this.middle,
    this.trailing,
    this.contentMaxWidth,
    this.reveal = kAlwaysCompleteAnimation,
  });

  /// 岛上下各留的空隙。
  static const double islandGap = 4;

  /// 状态栏下方被浮岛占用的高度：内容在静止时应从这里以下开始（或让头图
  /// 垫在岛下面）。
  static const double extent = FloatingIsland.height + islandGap * 2;

  final Widget? leading;
  final Widget? middle;
  final Widget? trailing;

  /// 正文列的最大宽度（如 `AppContentWidth.reading`），岛与它对齐。
  final double? contentMaxWidth;
  final Animation<double> reveal;

  /// 岛离可用区域左右边缘的距离。
  static double edgeInset(double width, double? contentMaxWidth) {
    if (contentMaxWidth == null || !width.isFinite) {
      return 12;
    }
    // 正文从 gutter 开始；岛比正文再往外 4，图标中心与正文的视觉边缘对齐。
    return math.max(12, AppContentWidth.gutter(width, contentMaxWidth) - 4);
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.viewPaddingOf(context).top;
    final row = WidthLayoutBuilder(
      builder: (BuildContext context, double width) {
        final inset = edgeInset(width, contentMaxWidth);
        return Padding(
          padding: EdgeInsets.fromLTRB(
            inset,
            top + islandGap,
            inset,
            islandGap,
          ),
          child: SizedBox(
            height: FloatingIsland.height,
            child: NavigationToolbar(
              leading: leading,
              middle: middle,
              trailing: trailing,
              middleSpacing: 8,
            ),
          ),
        );
      },
    );
    return IosLiquidGlassScope.resolve(context, (native) {
      final travel = extent + (native ? IosTopBarGlassFrame.outset : top);
      final islands = AnimatedBuilder(
        animation: reveal,
        child: row,
        builder: (BuildContext context, Widget? child) {
          final value = reveal.value;
          final opacity = value.clamp(0.0, 1.0);
          final hidden = opacity < 0.05;
          return IgnorePointer(
            ignoring: hidden,
            child: ExcludeSemantics(
              excluding: hidden,
              child: Transform.translate(
                offset: Offset(0, -travel * (1 - value)),
                child: FloatingIslandReveal(
                  progress: native && hidden ? 0 : opacity,
                  child: child!,
                ),
              ),
            ),
          );
        },
      );
      if (!native) return islands;
      return ClipRect(clipper: _StatusBarClip(top), child: islands);
    });
  }
}

/// UIKit 不随 Flutter 淡出。裁切固定在安全区下沿，不能跟着岛一起平移，
/// 否则按钮会扫过时钟和电池。下方留出玻璃投影和弹簧过冲的空间。
class _StatusBarClip extends CustomClipper<Rect> {
  const _StatusBarClip(this.top);
  final double top;

  @override
  Rect getClip(Size size) => Rect.fromLTRB(
    0,
    top,
    size.width,
    size.height + IosTopBarGlassFrame.outset,
  );

  @override
  bool shouldReclip(_StatusBarClip oldClipper) => oldClipper.top != top;
}

/// 状态栏到浮岛中下部的渐隐带（经 [GlassSurface.fadeToBottom]，`fadeFraction`
/// 为 1）：不保留上半截不透明实体，从屏幕最顶端（含状态栏）即保持半透明并
/// 平滑淡到 0，底边收在状态栏下方 [fadeExtent]（36，较浮岛整行上移 20），
/// 滚上去的内容在浮岛之下柔和隐去，不再在状态栏下沿切出硬边，也不遮挡浮岛
/// 下半截。浮岛画在它之上。
///
/// 只是一次透明度过渡，不模糊：经典时为 [color] 乘以 [classicOpacity]（75%），
/// 玻璃时跟随玻璃材质的不透明度（`AppGlassResolved.fill`，正常态即
/// `glass.tint`，默认 72%）。不模糊既避免彩色标签被糊成色块透入状态栏，也
/// 让压在上面的玻璃浮岛照常模糊（同一区域只有岛这一层模糊）。高对比度时不
/// 渐隐，退回只垫状态栏的不透明实边（经典为不透明 [color]，玻璃为
/// `glass.solidFill`，与首页顶栏一致）。
///
/// 同时决定状态栏图标的明暗：按所在的主题（预览页是这一篇的整页主题）给出
/// [SystemUiOverlayStyle]，浮岛隐藏时也不会回落到应用主题。
class FloatingTopBarStatusStrip extends StatelessWidget {
  const FloatingTopBarStatusStrip({super.key, required this.color});

  final Color color;

  /// 状态栏之下渐隐带的高度：底边落在浮岛中下部（岛占状态栏下 4..52，行底
  /// 为 56），较原先铺满整行上移 20。
  static const double fadeExtent = 36;

  /// 经典材质下渐隐带顶端的起始不透明度：全段（含状态栏）保持通透。
  static const double classicOpacity = 0.75;

  /// 此处是否渐隐（高对比度时不渐隐）。
  static bool fadesOf(BuildContext context) =>
      !MediaQuery.highContrastOf(context);

  /// 按 [theme] 的明暗给出的状态栏样式（主题里设了顶栏样式时用主题的）。
  static SystemUiOverlayStyle overlayStyleOf(ThemeData theme) {
    final isLight = theme.colorScheme.brightness == Brightness.light;
    return theme.appBarTheme.systemOverlayStyle ??
        SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: isLight ? Brightness.dark : Brightness.light,
          statusBarBrightness: isLight ? Brightness.light : Brightness.dark,
          systemNavigationBarColor: Colors.transparent,
          systemNavigationBarIconBrightness: isLight
              ? Brightness.dark
              : Brightness.light,
        );
  }

  @override
  Widget build(BuildContext context) {
    final fades = fadesOf(context);
    final height =
        MediaQuery.viewPaddingOf(context).top + (fades ? fadeExtent : 0);
    final glass = AppGlass.of(context);
    // 正常态全段保持半透明：玻璃跟随 glass.tint（默认 72%），经典按 75%；
    // 高对比度时 fades 与 glass.translucent 均为 false，退回不透明实色。
    final target = glass.isGlass(AppGlassComponent.topBars)
        ? glass.fill
        : (fades ? color.withValues(alpha: color.a * classicOpacity) : color);
    // 翻页换篇时底色随之过渡，不在半途硬切。
    final Widget fill = TweenAnimationBuilder<Color?>(
      tween: ColorTween(end: target),
      duration: ExpressiveMotion.duration(context, ExpressiveMotion.medium),
      curve: ExpressiveMotion.effects,
      builder: (BuildContext context, Color? value, Widget? _) => GlassSurface(
        fill: value ?? target,
        blur: false,
        fadeToBottom: fades,
        fadeFraction: 1,
        child: const SizedBox.expand(),
      ),
    );
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: overlayStyleOf(Theme.of(context)),
      child: IgnorePointer(
        child: SizedBox(width: double.infinity, height: height, child: fill),
      ),
    );
  }
}
