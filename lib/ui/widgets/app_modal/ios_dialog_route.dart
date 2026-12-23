// 在路由内拿到一次真实 builder 结果后，再决定整块卡片及其转场。
// 不能在调用页预构建：业务闭包使用的是对话框自己的 Navigator / Theme / Focus。
part of 'app_dialog.dart';

class _IosDialogRoute<T> extends DialogRoute<T> with _DialogMotion<T> {
  _IosDialogRoute({
    required super.context,
    required WidgetBuilder builder,
    required super.themes,
    required Color? barrierColor,
    required Color fallbackBarrierColor,
    required super.barrierDismissible,
    required super.barrierLabel,
    required super.settings,
    required super.anchorPoint,
    required super.traversalEdgeBehavior,
    required super.requestFocus,
    required bool useSafeArea,
    required Color? flutterBackdrop,
    required Duration duration,
  }) : super(
         barrierColor: barrierColor ?? Colors.transparent,
         animationStyle: AnimationStyle(duration: duration),
         // 整页磨砂要铺到安全区以外，只给卡片留白。
         useSafeArea: false,
         builder: (context) {
           final padding = useSafeArea
               ? MediaQuery.paddingOf(context)
               : EdgeInsets.zero;
           final body = Builder(
             builder: (context) {
               final original = builder(context);
               final native = _nativeDialog(context, original);
               Widget card = native ?? original;
               if (native == null && flutterBackdrop != null) {
                 card = AppGlassDialogTheme(
                   backdropColor: flutterBackdrop,
                   child: card,
                 );
               }
               if (useSafeArea) card = Padding(padding: padding, child: card);
               // 路由状态变化（子路由覆盖、返回等）只刷新转场，不重跑业务 builder。
               final fallback = Builder(
                 builder: (context) {
                   final route = ModalRoute.of(context)! as _IosDialogRoute<T>;
                   final transition = native == null && flutterBackdrop == null
                       ? route._classicTransition(context, card)
                       : route._glassTransition(
                           route.animation!,
                           card,
                           native: native != null,
                         );
                   if (barrierColor != null) return transition;
                   // 系统警告框有自己的暗幕，只为 Flutter 卡片补画。显式遮罩仍由路由处理。
                   final theme = Theme.of(context);
                   final color = native == null
                       ? fallbackBarrierColor
                       : theme.colorScheme.scrim.withValues(
                           alpha: theme.brightness == Brightness.light
                               ? 0.15
                               : 0.22,
                         );
                   return Stack(
                     fit: StackFit.expand,
                     children: [
                       IgnorePointer(
                         child: FadeTransition(
                           opacity: route.animation!,
                           child: ColoredBox(color: color),
                         ),
                       ),
                       transition,
                     ],
                   );
                 },
               );
               if (barrierColor == null &&
                   native != null &&
                   original is AlertDialog) {
                 return _systemAlert(context, original, fallback) ?? fallback;
               }
               return fallback;
             },
           );
           if (!useSafeArea) return body;
           // removePadding 依赖完整 MediaQuery；键盘逐帧改变 viewInsets 时复用 body。
           return Builder(
             builder: (context) => MediaQuery.removePadding(
               context: context,
               removeLeft: true,
               removeTop: true,
               removeRight: true,
               removeBottom: true,
               child: body,
             ),
           );
         },
       );

  // SDK 在整个页面外层放 FadeTransition。将它推迟到已确认是经典内容的分支，
  // 原生路径只让前景淡入，UIKit 背景与卡片一起做空间运动。
  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => child;

  Widget _classicTransition(BuildContext context, Widget child) =>
      super.buildTransitions(context, animation!, secondaryAnimation!, child);
}
