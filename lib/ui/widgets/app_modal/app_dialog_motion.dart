// 两种玻璃共用进退场曲线和路由生命周期，但材质与淡入层互斥。
part of 'app_dialog.dart';

mixin _DialogMotion<T> on RawDialogRoute<T> {
  CurvedAnimation? _fade;
  CurvedAnimation? _scale;

  /// 曲线动画挂在路由上、随路由释放：带 reverseCurve 的 CurvedAnimation 会
  /// 监听父动画的状态，每次 build 新建会漏掉监听。
  void _bind(Animation<double> animation) {
    if (_fade?.parent == animation) return;
    _fade?.dispose();
    _scale?.dispose();
    _fade = CurvedAnimation(
      parent: animation,
      curve: ExpressiveMotion.effects,
      reverseCurve: ExpressiveMotion.exit,
    );
    _scale = CurvedAnimation(
      parent: animation,
      curve: ExpressiveMotion.spatial,
      reverseCurve: ExpressiveMotion.exit,
    );
  }

  static final Animatable<double> _scaleTween = Tween<double>(
    begin: 0.95,
    end: 1,
  );

  Widget _glassTransition(
    Animation<double> animation,
    Widget child, {
    bool native = false,
  }) {
    _bind(animation);
    final card = ScaleTransition(
      scale: _scaleTween.animate(_scale!),
      child: child,
    );
    // UIKit 背景不能进透明度层，GlassReveal 只淡入玻璃上的 Flutter 内容。
    if (native) return GlassRevealTransition(progress: _fade!, child: card);
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        AppGlassDialogBackdrop(animation: animation),
        FadeTransition(opacity: _fade!, child: card),
      ],
    );
  }

  @override
  void dispose() {
    _fade?.dispose();
    _scale?.dispose();
    super.dispose();
  }
}
