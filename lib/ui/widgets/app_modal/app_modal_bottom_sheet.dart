import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../app/theme/expressive_motion.dart';
import '../../app_surface/widgets/app_glass_scope.dart';
import '../../app_surface/widgets/app_glass_surface.dart';
import '../glass/ios_liquid_glass_surface.dart';
import 'ios_system_modal.dart';

/// 全应用打开模态底部面板的唯一入口（`test/ui/widgets/app_modal_source_test.dart`
/// 源码检查兜底：本目录之外不得直接调用 `showModalBottomSheet`）。
///
/// 输入、返回值与 [showModalBottomSheet] 一致。打开时读取 iOS 原生玻璃开关；
/// 不支持、未启用或高对比度下按原有设置使用经典面板或 Flutter 玻璃。
/// 有完整 [iosSheet] 配置时由 UIKit 呈现。自定义 Flutter 内容保留路由的
/// 拖动、滚动和安全区，键盘留白仍由调用方负责。
///
/// [canDismiss] 为 false 时锁定蒙层、拖动关闭与拖动条。SDK 的拖动关闭直调
/// `Navigator.pop`，单靠 `PopScope.canPop` 拦不住。
Future<T?> showAppModalBottomSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  BoxConstraints? constraints,
  Color? barrierColor,
  String? barrierLabel,
  bool isScrollControlled = false,
  bool useRootNavigator = false,
  bool isDismissible = true,
  bool enableDrag = true,
  bool? showDragHandle,
  bool useSafeArea = false,
  RouteSettings? routeSettings,
  AnimationStyle? sheetAnimationStyle,
  bool? requestFocus,
  ValueListenable<bool>? canDismiss,
  IosSheet<T>? iosSheet,
}) {
  final native = IosLiquidGlassScope.enabledForOverlay(context);
  final flutterGlass = AppGlass.of(context).isGlass(AppGlassComponent.sheets);
  if (!native && !flutterGlass && canDismiss == null) {
    return showModalBottomSheet<T>(
      context: context,
      builder: builder,
      constraints: constraints,
      barrierColor: barrierColor,
      barrierLabel: barrierLabel,
      isScrollControlled: isScrollControlled,
      useRootNavigator: useRootNavigator,
      isDismissible: isDismissible,
      enableDrag: enableDrag,
      showDragHandle: showDragHandle,
      useSafeArea: useSafeArea,
      routeSettings: routeSettings,
      sheetAnimationStyle: sheetAnimationStyle,
      requestFocus: requestFocus,
    );
  }

  final navigator = Navigator.of(context, rootNavigator: useRootNavigator);
  final localizations = MaterialLocalizations.of(context);
  final theme = Theme.of(context);
  final motion = !native
      ? sheetAnimationStyle
      : ExpressiveMotion.reduceMotion(context)
      ? AnimationStyle.noAnimation
      : sheetAnimationStyle ??
            const AnimationStyle(
              duration: ExpressiveMotion.long,
              reverseDuration: ExpressiveMotion.medium,
              curve: ExpressiveMotion.containerSpring,
              reverseCurve: ExpressiveMotion.effects,
            );
  final route = _AppModalBottomSheetRoute<T>(
    builder: builder,
    nativeOnOpen: native,
    flutterGlass: flutterGlass,
    canDismiss: canDismiss,
    capturedThemes: InheritedTheme.capture(
      from: context,
      to: navigator.context,
    ),
    isScrollControlled: isScrollControlled,
    barrierLabel: barrierLabel ?? localizations.scrimLabel,
    barrierOnTapHint: localizations.scrimOnTapHint(
      localizations.bottomSheetLabel,
    ),
    constraints: constraints,
    isDismissible: isDismissible,
    modalBarrierColor:
        barrierColor ??
        (native
            ? theme.colorScheme.scrim.withValues(
                alpha: theme.brightness == Brightness.light ? 0.12 : 0.2,
              )
            : theme.bottomSheetTheme.modalBarrierColor),
    enableDrag: enableDrag,
    showDragHandle: showDragHandle,
    settings: routeSettings,
    useSafeArea: useSafeArea,
    sheetAnimationStyle: motion,
    requestFocus: requestFocus,
  );
  if (native &&
      iosSheet != null &&
      canDismiss == null &&
      isDismissible &&
      enableDrag &&
      barrierColor == null) {
    final caller = ModalRoute.of(context);
    return presentIosSheet<T>(
      navigator: navigator,
      sheet: iosSheet,
      fallback: () => context.mounted && (caller?.isCurrent ?? true)
          ? navigator.push(route)
          : Future<T?>.value(),
      settings: routeSettings,
      requestFocus: requestFocus,
    );
  }
  return navigator.push(route);
}

class _AppModalBottomSheetRoute<T> extends ModalBottomSheetRoute<T> {
  _AppModalBottomSheetRoute({
    required super.builder,
    required this.nativeOnOpen,
    required this.flutterGlass,
    required this.canDismiss,
    super.capturedThemes,
    super.barrierLabel,
    super.barrierOnTapHint,
    super.constraints,
    super.modalBarrierColor,
    super.isDismissible = true,
    super.enableDrag = true,
    super.showDragHandle,
    required super.isScrollControlled,
    super.settings,
    super.useSafeArea = false,
    super.sheetAnimationStyle,
    super.requestFocus,
  });

  final bool nativeOnOpen;
  final bool flutterGlass;
  final ValueListenable<bool>? canDismiss;
  bool get _allowed => canDismiss?.value ?? true;

  // 高对比度可以在面板打开后改变。让 SDK 构造 BottomSheet 时同步切换底色、
  // 投影、拖动条与内容，回退到经典时不另仿一套 Material，也不重推路由。
  bool _native = false;
  bool get _glass => _native || flutterGlass;

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    _native = nativeOnOpen && AppGlass.of(context).translucent;
    return super.buildPage(context, animation, secondaryAnimation);
  }

  @override
  Color? get backgroundColor =>
      _glass ? Colors.transparent : super.backgroundColor;

  @override
  double? get elevation => _glass ? 0 : super.elevation;

  @override
  bool? get showDragHandle =>
      _glass || !_allowed ? false : super.showDragHandle;

  // SDK 在显隐拖动条时会插拔 Stack，材质切换也会改变内容的祖先。每条路由
  // 只创建一个前景，跨外壳移植，保留输入焦点、组字、滚动位置与业务状态。
  late final _content = Builder(
    key: GlobalKey(debugLabel: 'appSheetContent'),
    builder: super.builder,
  );

  @override
  WidgetBuilder get builder => _buildSheet;

  Widget _buildSheet(BuildContext context) {
    Widget child = _content;
    if (canDismiss != null) {
      // DraggableScrollableSheet 缩到最小时会绕过 enableDrag 直接触发
      // BottomSheet.onClosing；只吞掉锁定时的关闭通知，不干扰内部滚动。
      child = NotificationListener<DraggableScrollableNotification>(
        onNotification: (notice) =>
            !_allowed &&
            notice.shouldCloseOnMinExtent &&
            notice.extent == notice.minExtent,
        child: child,
      );
    }
    if (!_glass) return child;

    final theme = Theme.of(context).bottomSheetTheme;
    final radius = appSheetTopRadius(theme.shape, Directionality.of(context));
    final handle =
        super.showDragHandle ?? (enableDrag && (theme.showDragHandle ?? false));
    if (_allowed && handle) {
      child = Stack(
        alignment: Alignment.topCenter,
        children: [
          AppGlassSheetDragHandle(native: _native, canDismiss: canDismiss),
          Padding(
            padding: const EdgeInsets.only(top: kMinInteractiveDimension),
            child: child,
          ),
        ],
      );
    }
    if (_native) {
      final surface = IosLiquidGlassSurface(
        cornerRadius: radius.topLeft.x,
        topCornersOnly: true,
        child: child,
      );
      if (sheetAnimationStyle?.curve != ExpressiveMotion.containerSpring) {
        return surface;
      }
      // 位移必须停在屏幕底边。只在上行落稳时向上轻弹，避免整块过冲露出底缝；
      // 下拉跟手、关闭和减少动画不经过这层拉伸。
      return AnimatedBuilder(
        animation: animation!,
        child: surface,
        builder: (context, child) {
          final a = animation!;
          final stretch =
              controller!.isAnimating && a.status == AnimationStatus.forward
              ? ExpressiveMotion.sheetLanding
                    .transform(a.value)
                    .clamp(1.0, 1.03)
              : 1.0;
          return Transform.scale(
            alignment: Alignment.bottomCenter,
            scaleY: stretch,
            child: child,
          );
        },
      );
    }
    return AppGlassSurface(
      component: AppGlassComponent.sheets,
      blur: AppGlassBlur.always,
      borderRadius: radius,
      child: child,
    );
  }

  void _onCanDismissChanged() {
    if (!isActive) return;
    if (!_allowed &&
        isCurrent &&
        controller != null &&
        controller!.value < 1.0) {
      controller!.forward();
    }
    // changedInternalState() 只重建蒙层不重建 buildPage，必须调用
    // changedExternalState() 才能把最新 enableDrag / showDragHandle 同步给 BottomSheet。
    changedExternalState();
  }

  @override
  void install() {
    super.install();
    canDismiss?.addListener(_onCanDismissChanged);
  }

  @override
  void dispose() {
    canDismiss?.removeListener(_onCanDismissChanged);
    super.dispose();
  }

  @override
  bool get isDismissible => super.isDismissible && _allowed;

  @override
  bool get enableDrag => super.enableDrag && _allowed;
}

/// 玻璃面板的圆角：只取主题面板形状的上方两角（面板贴着屏幕底边，下方
/// 不圆）。主题不是圆角矩形时退回 M3 默认的上方 28。
BorderRadius appSheetTopRadius(ShapeBorder? shape, TextDirection direction) {
  if (shape is RoundedRectangleBorder) {
    final resolved = shape.borderRadius.resolve(direction);
    return BorderRadius.only(
      topLeft: resolved.topLeft,
      topRight: resolved.topRight,
    );
  }
  return const BorderRadius.vertical(top: Radius.circular(28));
}

/// 在玻璃内保留 SDK 的拖动条尺寸与 48dp 触控区域。原生材质使用随明暗
/// 调整的前景叠色，不受 Flutter 自定义玻璃底色影响。
class AppGlassSheetDragHandle extends StatelessWidget {
  const AppGlassSheetDragHandle({
    super.key,
    this.native = false,
    this.canDismiss,
  });

  final bool native;
  final ValueListenable<bool>? canDismiss;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final sheetTheme = theme.bottomSheetTheme;
    final size = sheetTheme.dragHandleSize ?? const Size(32, 4);
    final themed = WidgetStateProperty.resolveAs<Color?>(
      sheetTheme.dragHandleColor,
      const <WidgetState>{},
    );
    final color = native
        ? theme.colorScheme.onSurface.withValues(
            alpha: theme.brightness == Brightness.dark ? 0.48 : 0.38,
          )
        : AppGlass.of(context).customTint
        ? theme.colorScheme.onSurfaceVariant
        : themed ?? theme.colorScheme.onSurfaceVariant;
    final bar = SizedBox(
      width: size.width < kMinInteractiveDimension
          ? kMinInteractiveDimension
          : size.width,
      height: size.height < kMinInteractiveDimension
          ? kMinInteractiveDimension
          : size.height,
      child: Center(
        child: Container(
          width: size.width,
          height: size.height,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(size.height / 2),
            color: color,
          ),
        ),
      ),
    );

    void close() {
      // 锁可能在触点按下后、当前帧重建前生效。
      if ((canDismiss?.value ?? true) &&
          (ModalRoute.isCurrentOf(context) ?? false)) {
        Navigator.of(context).pop();
      }
    }

    return Semantics(
      label: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      container: true,
      button: true,
      onTap: close,
      child: native
          ? GestureDetector(
              behavior: HitTestBehavior.opaque,
              excludeFromSemantics: true,
              onTap: close,
              child: bar,
            )
          : bar,
    );
  }
}
