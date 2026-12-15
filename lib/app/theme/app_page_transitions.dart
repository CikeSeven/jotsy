import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';

import 'expressive_motion.dart';

/// 应用的页面转场配置。
///
/// - Android / Windows / Linux 统一使用 [NoPredictiveBackPageTransitionsBuilder]：
///   下层页面全程保持不透明、只做轻微水平视差退让，上层页面从侧边轻滑并快速
///   淡入（返回时反向），避免框架默认 `FadeForwardsPageTransitionsBuilder` /
///   `ZoomPageTransitionsBuilder` 在转场中先把旧页淡成 0（或叠重度暗色遮罩）
///   所导致的暗色模式整屏黑闪；Android 同时关闭预测性返回跟手预览（松手后才返回，
///   系统级返回预览由 AndroidManifest 的 `enableOnBackInvokedCallback="false"` 关闭）；
/// - iOS / macOS 保持原生 [CupertinoPageTransitionsBuilder]。
const PageTransitionsTheme appPageTransitionsTheme = PageTransitionsTheme(
  builders: <TargetPlatform, PageTransitionsBuilder>{
    TargetPlatform.android: NoPredictiveBackPageTransitionsBuilder(),
    TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
    TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
    TargetPlatform.windows: NoPredictiveBackPageTransitionsBuilder(),
    TargetPlatform.linux: NoPredictiveBackPageTransitionsBuilder(),
  },
);

/// 无黑闪、无预测性返回预览的横向页面转场（Android / Windows / Linux 共用）。
///
/// 职责与设计要点：
/// - 下层页面（`secondaryAnimation`）全程不放进 `FadeTransition`、始终保持完全
///   不透明，只在水平方向轻微退让（8% 视口宽）：既避免新旧页面之间出现“旧页已
///   归零、新页未淡入”的暗色黑闪空档，也不让下层玻璃表面（`BackdropFilter`）
///   被塞进离屏透明度层而丢失模糊；
/// - 上层页面（`animation`）在完全不透明的旧页之上轻滑（12% 视口宽）并快速
///   淡入，退场时滑回并淡出、直接露出底下已完整不透明的旧页；
/// - [delegatedTransition] 保持为 null：自定义路由（搜索页、看图页等
///   `PageRouteBuilder`）上推入普通页面时，下层自定义页不跟着横移。
class NoPredictiveBackPageTransitionsBuilder extends PageTransitionsBuilder {
  const NoPredictiveBackPageTransitionsBuilder();

  @override
  Duration get transitionDuration => ExpressiveMotion.standard;

  @override
  Duration get reverseTransitionDuration => ExpressiveMotion.medium;

  @override
  DelegatedTransitionBuilder? get delegatedTransition => null;

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    return _ExpressiveSlidePageTransition(
      animation: animation,
      secondaryAnimation: secondaryAnimation,
      child: child,
    );
  }
}

class _ExpressiveSlidePageTransition extends StatelessWidget {
  const _ExpressiveSlidePageTransition({
    required this.animation,
    required this.secondaryAnimation,
    required this.child,
  });

  final Animation<double> animation;
  final Animation<double> secondaryAnimation;
  final Widget child;

  static final Animatable<Offset> _primaryForwardSlide = Tween<Offset>(
    begin: const Offset(0.12, 0),
    end: Offset.zero,
  ).chain(CurveTween(curve: ExpressiveMotion.effects));

  static final Animatable<double> _primaryForwardFade =
      Tween<double>(begin: 0, end: 1).chain(
        CurveTween(
          curve: const Interval(0, 0.45, curve: ExpressiveMotion.effects),
        ),
      );

  static final Animatable<Offset> _primaryReverseSlide = Tween<Offset>(
    begin: Offset.zero,
    end: const Offset(0.12, 0),
  ).chain(CurveTween(curve: ExpressiveMotion.effects));

  static final Animatable<double> _primaryReverseFade =
      Tween<double>(begin: 1, end: 0).chain(
        CurveTween(
          curve: const Interval(0, 0.85, curve: ExpressiveMotion.effects),
        ),
      );

  static final Animatable<Offset> _secondaryForwardSlide = Tween<Offset>(
    begin: const Offset(-0.08, 0),
    end: Offset.zero,
  ).chain(CurveTween(curve: ExpressiveMotion.effects));

  static final Animatable<Offset> _secondaryReverseSlide = Tween<Offset>(
    begin: Offset.zero,
    end: const Offset(-0.08, 0),
  ).chain(CurveTween(curve: ExpressiveMotion.effects));

  @override
  Widget build(BuildContext context) {
    final textDirection = Directionality.of(context);
    final isOpaque = ModalRoute.opaqueOf(context) ?? true;

    // 下层页面只做轻微视差位移、永不淡出；仅在移动中且自身不透明时垫一层
    // surface，兜住位移露出的最窄边缘，静止时透明不绘制且树结构保持恒定。
    final Widget secondary = ColoredBox(
      color: isOpaque && secondaryAnimation.isAnimating
          ? Theme.of(context).colorScheme.surface
          : Colors.transparent,
      child: DualTransitionBuilder(
        animation: ReverseAnimation(secondaryAnimation),
        forwardBuilder:
            (BuildContext context, Animation<double> anim, Widget? child) {
              return SlideTransition(
                position: _secondaryForwardSlide.animate(anim),
                textDirection: textDirection,
                child: child,
              );
            },
        reverseBuilder:
            (BuildContext context, Animation<double> anim, Widget? child) {
              return SlideTransition(
                position: _secondaryReverseSlide.animate(anim),
                textDirection: textDirection,
                child: child,
              );
            },
        child: child,
      ),
    );

    return DualTransitionBuilder(
      animation: animation,
      forwardBuilder:
          (BuildContext context, Animation<double> anim, Widget? child) {
            return FadeTransition(
              opacity: _primaryForwardFade.animate(anim),
              child: SlideTransition(
                position: _primaryForwardSlide.animate(anim),
                textDirection: textDirection,
                child: child,
              ),
            );
          },
      reverseBuilder:
          (BuildContext context, Animation<double> anim, Widget? child) {
            return IgnorePointer(
              ignoring: anim.status == AnimationStatus.forward,
              child: FadeTransition(
                opacity: _primaryReverseFade.animate(anim),
                child: SlideTransition(
                  position: _primaryReverseSlide.animate(anim),
                  textDirection: textDirection,
                  child: child,
                ),
              ),
            );
          },
      child: secondary,
    );
  }
}
