import 'package:flutter/foundation.dart' show Factory;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../app/theme/app_effects.dart';
import '../../../app/theme/expressive_surfaces.dart';
import '../../../l10n/app_localizations.dart';
import '../../app_surface/widgets/app_glass_scope.dart';
import '../../app_surface/widgets/app_glass_surface.dart';
import '../../home/widgets/home_bar/ios_native_home_platform_view.dart';
import '../expressive_icon_swap.dart';
import '../expressive_menu/ios_expressive_menu.dart';
import '../glass/glass_reveal.dart';
import '../glass/ios_liquid_glass_surface.dart';
import 'floating_island_button.dart';

part 'ios_liquid_glass_buttons.dart';

/// 浮岛顶栏里的一颗“岛”：48 高的胶囊表面，内容由调用方给出（返回圆、
/// 动作胶囊、标题胶囊都是它）。
///
/// 支持且开启 iOS 液态玻璃时，按钮岛交给 UIKit，标题等自定义岛只替换
/// 外壳。其余情况（含高对比度）
/// 跟随组件材质里的顶栏（[AppGlassComponent.topBars]）：
/// - 玻璃：[AppGlassSurface]，总是模糊（岛浮在头图与正文上，下面是文字与
///   图片），投影只画在外侧；
/// - 经典：浮起表面色（亮 `surfaceContainerLowest` / 暗 `surfaceContainerHigh`，
///   与对话框、面板同一层级）+ 0.8dp 微边框 + 单层 softShadow。
///
/// Flutter 按钮在内容下垫一层 Material，按钮的状态层与水波纹画在岛上、被
/// 胶囊形裁切。玻璃时禁止把岛放进 Opacity / FadeTransition（模糊会采不到
/// 下面的页面），淡入淡出经 `GlassReveal`（[FloatingTopBar] 已处理）。
class FloatingIsland extends StatelessWidget {
  const FloatingIsland({
    super.key,
    required this.child,
    this.padding = EdgeInsets.zero,
    this.buttons,
    this.back = false,
  });

  /// 岛的高度；里面的图标按钮是主题的 48 × 48，正好放下一行。
  static const double height = 48;

  static const BorderRadius radius = BorderRadius.all(
    Radius.circular(height / 2),
  );

  /// 岛与内容之间的内边距（动作胶囊两端留一点，文字胶囊左右留白）。
  final EdgeInsetsGeometry padding;
  final Widget child;

  /// 有动作描述时，原生路径不挂载 [child]，避免按钮重复响应或读屏两次。
  final List<FloatingIslandButton>? buttons;
  final bool back;

  /// 经典材质的岛底色（标题胶囊等需要同色的地方也取它）。
  static Color classicFill(ColorScheme colors) =>
      colors.brightness == Brightness.light
      ? colors.surfaceContainerLowest
      : colors.surfaceContainerHigh;

  @override
  Widget build(BuildContext context) {
    final content = SizedBox(
      height: height,
      child: Padding(padding: padding, child: child),
    );
    return IosLiquidGlassScope.resolve(context, (native) {
      if (native) {
        final actions = buttons;
        if (actions == null) return IosLiquidGlassSurface(child: content);
        return _IosGlassButtons(
          buttons: actions,
          back: back,
          fallback: (context) => _flutterSurface(context, content),
        );
      }
      return _flutterSurface(context, content);
    });
  }

  Widget _flutterSurface(BuildContext context, Widget content) {
    if (AppGlass.of(context).isGlass(AppGlassComponent.topBars)) {
      return AppGlassSurface(
        component: AppGlassComponent.topBars,
        borderRadius: radius,
        blur: AppGlassBlur.always,
        shadow: true,
        child: content,
      );
    }
    final colors = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: ShapeDecoration(
        shape: const StadiumBorder(),
        shadows: AppEffects.softShadow(colors),
      ),
      child: Material(
        color: classicFill(colors),
        shape: StadiumBorder(side: ExpressiveSurfaces.cardBorderSide(colors)),
        clipBehavior: Clip.antiAlias,
        child: content,
      ),
    );
  }
}

/// 整行与标题岛共用同一显隐规则。即使顶栏设置为经典，原生材质也不能
/// 随整行进入 Flutter 的透明度层；嵌套显隐的进度由 GlassReveal 相乘。
class FloatingIslandReveal extends StatelessWidget {
  const FloatingIslandReveal({
    super.key,
    required this.progress,
    required this.child,
  });

  final double progress;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final glass = AppGlass.of(context).isGlass(AppGlassComponent.topBars);
    return IosLiquidGlassScope.resolve(
      context,
      (native) => native || glass
          ? GlassReveal(progress: progress, child: child)
          : Opacity(opacity: progress, child: child),
    );
  }
}

/// 左侧的返回圆岛（`angleLeft`，18）；[onPressed] 为 null 时返回上一页。
class FloatingBackIsland extends StatelessWidget {
  const FloatingBackIsland({super.key, this.onPressed});

  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final action = FloatingIslandButton(
      id: 'back',
      tooltip: context.l10n.commonBack,
      onPressed: onPressed ?? () => Navigator.of(context).maybePop(),
      icon: const FaIcon(FontAwesomeIcons.angleLeft, size: 18),
    );
    return FloatingIsland(
      back: true,
      buttons: [action],
      child: action.flutterButton(),
    );
  }
}
