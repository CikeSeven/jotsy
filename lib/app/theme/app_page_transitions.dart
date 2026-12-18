import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import 'expressive_motion.dart';
import 'expressive_surfaces.dart';

/// 应用的页面转场配置。
///
/// - Android / Windows / Linux 统一使用 [NoPredictiveBackPageTransitionsBuilder]：
///   上下两页全程不放进 `FadeTransition` / `Opacity`、始终保持 100% 不透明，
///   上层页面从侧边完整滑入、下层页面同步做 22% 视口宽的轻微水平视差退让
///   （返回时反向），既彻底避免暗色模式整屏闪黑，又保证玻璃顶栏 / 浮岛 /
///   卡片的 `BackdropFilter` 在进出场全程不被离屏透明度层破坏（AGENTS.md §6）；
///   Android 同时关闭预测性返回跟手预览（松手后才返回，系统级返回预览由
///   AndroidManifest 的 `enableOnBackInvokedCallback="false"` 关闭）；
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

/// 无黑闪、无透明度包装、无预测性返回预览的横向页面转场（Android / Windows /
/// Linux 共用）。
///
/// 职责与设计要点：
/// - 进场与退场均不包裹 `FadeTransition` / `Opacity`：页面内的玻璃顶栏、浮岛、
///   卡片与工具栏在任意转场帧都无透明度祖先，背景模糊采样正常生效；
/// - 进场（`animation` 0 → 1）：上层从 `Offset(1, 0)` 经临界阻尼弹簧
///   [ExpressiveMotion.containerSpring] 平滑滑入至 `Offset.zero`，下层同步向
///   `Offset(-0.22, 0)` 视差退让；任意进度 `p ∈ [0, 1]` 均有 `1 - p ≤ 1 - 0.22p`，
///   上下两张不透明页面严密重叠覆盖整屏，绝不露出暗色底或黑闪；
/// - 退场（`animation` 1 → 0）：上层屏蔽误点并经 [ExpressiveMotion.effects]
///   滑回 `Offset(1, 0)`，下层同步归位；
/// - 转场移动期间在进入/退出页的起始边缘绘制 0.8dp 微边框（与卡片边框同口径、
///   不用渐变），静止时为空装饰、无额外合成开销；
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
    begin: const Offset(1, 0),
    end: Offset.zero,
  ).chain(CurveTween(curve: ExpressiveMotion.containerSpring));

  static final Animatable<Offset> _primaryReverseSlide = Tween<Offset>(
    begin: Offset.zero,
    end: const Offset(1, 0),
  ).chain(CurveTween(curve: ExpressiveMotion.effects));

  static final Animatable<Offset> _secondaryForwardSlide = Tween<Offset>(
    begin: const Offset(-0.22, 0),
    end: Offset.zero,
  ).chain(CurveTween(curve: ExpressiveMotion.effects));

  static final Animatable<Offset> _secondaryReverseSlide = Tween<Offset>(
    begin: Offset.zero,
    end: const Offset(-0.22, 0),
  ).chain(CurveTween(curve: ExpressiveMotion.containerSpring));

  @override
  Widget build(BuildContext context) {
    final textDirection = Directionality.of(context);
    final isOpaque = ModalRoute.opaqueOf(context) ?? true;
    final colors = Theme.of(context).colorScheme;

    // 下层页面只做轻微视差位移、永不淡出；通过自定义渲染节点在转场移动期间按需绘制
    // 底层 surface 兜底（防止中途打断露出暗底）与上层起始 0.8dp 微边框（不用渐变），
    // 静止时零绘制开销，也不在页面外包裹 DecoratedBox / ColoredBox 干扰树查找。
    final Widget framed = _SlideTransitionFrame(
      animation: animation,
      secondaryAnimation: secondaryAnimation,
      isOpaque: isOpaque,
      surfaceColor: colors.surface,
      startBorderSide: ExpressiveSurfaces.cardBorderSide(colors),
      textDirection: textDirection,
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
            return SlideTransition(
              position: _primaryForwardSlide.animate(anim),
              textDirection: textDirection,
              child: child,
            );
          },
      reverseBuilder:
          (BuildContext context, Animation<double> anim, Widget? child) {
            return IgnorePointer(
              ignoring: anim.status == AnimationStatus.forward,
              child: SlideTransition(
                position: _primaryReverseSlide.animate(anim),
                textDirection: textDirection,
                child: child,
              ),
            );
          },
      child: framed,
    );
  }
}

/// 仅在转场动画进行中绘制底层 surface 兜底与起始侧微边框，静止时直接透传子节点。
class _SlideTransitionFrame extends SingleChildRenderObjectWidget {
  const _SlideTransitionFrame({
    required this.animation,
    required this.secondaryAnimation,
    required this.isOpaque,
    required this.surfaceColor,
    required this.startBorderSide,
    required this.textDirection,
    super.child,
  });

  final Animation<double> animation;
  final Animation<double> secondaryAnimation;
  final bool isOpaque;
  final Color surfaceColor;
  final BorderSide startBorderSide;
  final TextDirection textDirection;

  @override
  _RenderSlideTransitionFrame createRenderObject(BuildContext context) {
    return _RenderSlideTransitionFrame(
      animation,
      secondaryAnimation,
      isOpaque,
      surfaceColor,
      startBorderSide,
      textDirection,
    );
  }

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderSlideTransitionFrame renderObject,
  ) {
    renderObject
      ..animation = animation
      ..secondaryAnimation = secondaryAnimation
      ..isOpaque = isOpaque
      ..surfaceColor = surfaceColor
      ..startBorderSide = startBorderSide
      ..textDirection = textDirection;
  }
}

class _RenderSlideTransitionFrame extends RenderProxyBox {
  _RenderSlideTransitionFrame(
    this._animation,
    this._secondaryAnimation,
    this._isOpaque,
    this._surfaceColor,
    this._startBorderSide,
    this._textDirection,
  );

  Animation<double> _animation;
  set animation(Animation<double> value) {
    if (_animation == value) return;
    if (attached) _animation.removeStatusListener(_handlePrimaryStatus);
    _animation = value;
    if (attached) _animation.addStatusListener(_handlePrimaryStatus);
    markNeedsPaint();
  }

  Animation<double> _secondaryAnimation;
  set secondaryAnimation(Animation<double> value) {
    if (_secondaryAnimation == value) return;
    if (attached) {
      _secondaryAnimation.removeStatusListener(_handleSecondaryStatus);
    }
    _secondaryAnimation = value;
    if (attached) {
      _secondaryAnimation.addStatusListener(_handleSecondaryStatus);
    }
    markNeedsPaint();
  }

  bool _isOpaque;
  set isOpaque(bool value) {
    if (_isOpaque == value) return;
    _isOpaque = value;
    markNeedsPaint();
  }

  Color _surfaceColor;
  set surfaceColor(Color value) {
    if (_surfaceColor == value) return;
    _surfaceColor = value;
    markNeedsPaint();
  }

  BorderSide _startBorderSide;
  set startBorderSide(BorderSide value) {
    if (_startBorderSide == value) return;
    _startBorderSide = value;
    markNeedsPaint();
  }

  TextDirection _textDirection;
  set textDirection(TextDirection value) {
    if (_textDirection == value) return;
    _textDirection = value;
    markNeedsPaint();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _animation.addStatusListener(_handlePrimaryStatus);
    _secondaryAnimation.addStatusListener(_handleSecondaryStatus);
  }

  @override
  void detach() {
    _animation.removeStatusListener(_handlePrimaryStatus);
    _secondaryAnimation.removeStatusListener(_handleSecondaryStatus);
    super.detach();
  }

  void _handlePrimaryStatus(AnimationStatus _) => markNeedsPaint();

  void _handleSecondaryStatus(AnimationStatus _) => markNeedsPaint();

  @override
  void paint(PaintingContext context, Offset offset) {
    if (_isOpaque && _secondaryAnimation.isAnimating) {
      context.canvas.drawRect(offset & size, Paint()..color = _surfaceColor);
    }
    if (child != null) {
      context.paintChild(child!, offset);
    }
    if (_isOpaque &&
        _animation.isAnimating &&
        _startBorderSide.style != BorderStyle.none &&
        _startBorderSide.width > 0) {
      final width = _startBorderSide.width;
      final dx = _textDirection == TextDirection.rtl
          ? offset.dx + size.width - width
          : offset.dx;
      context.canvas.drawRect(
        Rect.fromLTWH(dx, offset.dy, width, size.height),
        Paint()..color = _startBorderSide.color,
      );
    }
  }
}
