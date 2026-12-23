import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show PlatformViewHitTestBehavior;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/app_platform.dart';
import '../../app_surface/widgets/app_glass_scope.dart';
import '../../app_surface/widgets/on_glass.dart';
import '../../settings/providers/ios_liquid_glass_provider.dart';
import 'glass_reveal.dart';

/// 浮岛、悬浮工具栏与弹层共用原生材质门控。无 ProviderScope 的独立组件不访问
/// 本机设置；能力探测迟到或用户改变开关时由同一个 provider 通知刷新。
class IosLiquidGlassScope extends InheritedWidget {
  const IosLiquidGlassScope._({required this.native, required super.child});

  final bool native;

  static bool _canWatch(BuildContext context) =>
      AppPlatform.isIOS &&
      AppGlass.of(context).translucent &&
      context.findAncestorWidgetOfExactType<UncontrolledProviderScope>() !=
          null;

  /// 弹层在入栈前就要选择路由与遮罩，不能等到 builder 里才决定。只读打开时的
  /// 偏好，避免异步探测迟到时重挂已经在输入的内容；下一次打开会读取最新值。
  static bool enabledForOverlay(BuildContext context) =>
      _canWatch(context) &&
      ProviderScope.containerOf(
        context,
        listen: false,
      ).read(iosLiquidGlassEnabledProvider);

  /// 已有 WidgetRef 的入场动画与实际外壳使用同一判断。
  static bool watch(BuildContext context, WidgetRef ref) =>
      _canWatch(context) && ref.watch(iosLiquidGlassEnabledProvider);

  static Widget resolve(BuildContext context, Widget Function(bool) builder) {
    if (!AppPlatform.isIOS) return builder(false);
    // 整行浮岛只订阅一次，标题的嵌套显隐和每颗岛复用整行的结果。
    final scope = context
        .dependOnInheritedWidgetOfExactType<IosLiquidGlassScope>();
    if (scope != null) return builder(scope.native);
    if (!_canWatch(context)) return builder(false);
    return Consumer(
      builder: (context, ref, _) {
        final native = ref.watch(iosLiquidGlassEnabledProvider);
        return IosLiquidGlassScope._(native: native, child: builder(native));
      },
    );
  }

  @override
  bool updateShouldNotify(IosLiquidGlassScope oldWidget) =>
      native != oldWidget.native;
}

/// Flutter 只在平台视图矩形内合成上层遮罩。把 UIKit 的阴影与按压透镜也
/// 包进这个矩形，原生端再内缩同样的距离；布局、命中和角标仍以原岛为准。
class IosTopBarGlassFrame extends StatelessWidget {
  const IosTopBarGlassFrame({super.key, required this.child});

  static const double outset = 40;
  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    clipBehavior: Clip.none,
    children: [
      Positioned.fill(
        left: -outset,
        top: -outset,
        right: -outset,
        bottom: -outset,
        child: child,
      ),
    ],
  );
}

/// 默认原生玻璃只绘制外壳，不接受触摸、焦点或读屏；内容的尺寸决定平台视图的
/// 大小，面板展开时无需重建视图。未指定圆角时保留顶栏浮岛原有胶囊形状。
class IosLiquidGlassSurface extends StatelessWidget {
  const IosLiquidGlassSurface({
    super.key,
    this.cornerRadius,
    this.topCornersOnly = false,
    this.backgroundBuilder,
    required this.child,
  }) : assert(!topCornersOnly || cornerRadius != null);

  final double? cornerRadius;

  /// 面板贴住底边，原生材质与 Flutter 内容都只裁上沿，避免底部露出两块遮罩。
  final bool topCornersOnly;

  /// 工具栏在前景布局后选择交互式按钮组或原有的被动外壳，二者不叠加。
  final Widget Function(BuildContext, Widget)? backgroundBuilder;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final reveal = GlassReveal.of(context);
    final radius = cornerRadius;
    final passive = IgnorePointer(
      child: ExcludeSemantics(
        child: UiKitView(
          key: ValueKey((dark, radius, topCornersOnly)),
          viewType: 'jotsy/ios_liquid_glass_island',
          creationParams: {
            'dark': dark,
            if (radius == null) 'topBarOutset': IosTopBarGlassFrame.outset,
            'cornerRadius': ?radius,
            if (topCornersOnly) 'topCornersOnly': true,
          },
          creationParamsCodec: const StandardMessageCodec(),
          hitTestBehavior: PlatformViewHitTestBehavior.transparent,
        ),
      ),
    );
    final background = radius == null
        ? IosTopBarGlassFrame(child: passive)
        : passive;
    final builder = backgroundBuilder;
    return Stack(
      fit: StackFit.passthrough,
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          // 平台视图不能抢走编辑器输入连接，也不能放在透明度层里。Stack 先
          // 布局非定位的前景，再布局背景，首帧就能读到工具栏按实际宽度排好的按钮。
          child: ExcludeFocus(
            child: Offstage(
              offstage: reveal == 0,
              child: builder == null
                  ? background
                  : LayoutBuilder(
                      builder: (context, _) => builder(context, background),
                    ),
            ),
          ),
        ),
        // 系统材质跟随本页明暗，不套用 Flutter 自定义玻璃底色的前景反色。
        Material(
          type: MaterialType.transparency,
          shape: radius == null
              ? const StadiumBorder()
              : RoundedRectangleBorder(
                  borderRadius: topCornersOnly
                      ? BorderRadius.vertical(top: Radius.circular(radius))
                      : BorderRadius.circular(radius),
                ),
          clipBehavior: Clip.antiAlias,
          child: Opacity(
            opacity: reveal,
            child: OnGlass(child: child),
          ),
        ),
      ],
    );
  }
}
