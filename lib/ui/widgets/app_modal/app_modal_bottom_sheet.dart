import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../app_surface/widgets/app_glass_scope.dart';
import '../../app_surface/widgets/app_glass_surface.dart';
import '../../app_surface/widgets/app_page_backdrop.dart';
import '../../diaries/viewmodels/diary_card_colors.dart';

/// 全应用打开模态底部面板的唯一入口（`test/ui/widgets/app_modal_source_test.dart`
/// 源码检查兜底：本目录之外不得直接调用 `showModalBottomSheet`）。
///
/// 输入：与 [showModalBottomSheet] 同名同义的参数（只收仓库实际用到的那些，
/// 原样透传）；输出：面板关闭时的返回值。材质取自调用处的
/// `AppGlass.of(context).isGlass(AppGlassComponent.sheets)`：
///
/// - 经典：原样调用 [showModalBottomSheet]，行为与像素和接入前完全相同；
/// - 玻璃：面板本身（BottomSheet 的 Material）改为透明、无投影、不画 SDK
///   拖动条，[builder] 的内容外面包一块 [AppGlassSurface]（总是模糊——面板
///   下面是页面内容，不模糊上面的文字没法读），圆角只取主题面板形状的上方
///   两角。原本会显示拖动条时，在玻璃**里面**顶部按 SDK `_DragHandle` 的
///   尺寸、颜色与上下间距自己画一个：SDK 的拖动条画在 BottomSheet 的
///   Material 上、玻璃之外，会被玻璃盖住或浮在玻璃外面。拖动手势仍由
///   BottomSheet 本身负责（整块面板可拖），与经典一致。
///
/// 路由仍是 [ModalBottomSheetRoute]：入场是位移（`_BottomSheetLayoutWithSizeListener`
/// 按动画值摆放），没有 Opacity / FadeTransition 祖先，玻璃的背景模糊可以
/// 正常采样页面；`isScrollControlled`、`useSafeArea`、`constraints`、键盘避让
/// （调用方自己按 viewInsets 留白）与 [DraggableScrollableSheet] 内容都不受
/// 影响——玻璃只是包在内容外面、随内容尺寸伸缩。
/// 若传入 [canDismiss]，当其值为 false 时动态锁定点击蒙层、下拉拖拽关闭与拖动条，
/// 用于写库提交等不可中途打断的阶段（Flutter 底部面板的拖拽关闭直接调用
/// `Navigator.pop`，不受 `PopScope.canPop` 约束）。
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
}) {
  final glass = AppGlass.of(context);
  if (!glass.isGlass(AppGlassComponent.sheets)) {
    if (canDismiss == null) {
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
    return _pushDismissLockedBottomSheet<T>(
      context: context,
      builder: builder,
      canDismiss: canDismiss,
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
  final theme = Theme.of(context);
  final sheetTheme = theme.bottomSheetTheme;
  // 与 BottomSheet 判断要不要画拖动条的口径一致：调用方显式给出时以它为准，
  // 否则可拖且主题打开拖动条时才画。
  final handle =
      showDragHandle ?? (enableDrag && (sheetTheme.showDragHandle ?? false));
  final radius = appSheetTopRadius(
    sheetTheme.shape,
    Directionality.of(context),
  );
  // 底部面板位于独立路由，不在调用页的 AppPageBackdropScope 之下：在推入路由
  // 前读取调用处下层估计底色，供遮罩自适应与面板前景对比度兜底使用。
  final callerBackdrop = _callerBackdropColor(context);
  final effectiveBarrierColor =
      barrierColor ??
      appGlassSheetBarrierColor(context, glass, backdropColor: callerBackdrop);
  final sheetBackdrop = Color.alphaBlend(
    effectiveBarrierColor,
    Color.alphaBlend(callerBackdrop, theme.colorScheme.surface),
  );
  Widget glassBuilder(BuildContext sheetContext) => AppGlassSurface(
    component: AppGlassComponent.sheets,
    blur: AppGlassBlur.always,
    borderRadius: radius,
    backdropColor: sheetBackdrop,
    ensureForegroundContrast: true,
    // 内容放进 Builder：builder 拿到的 context 在玻璃之内，对比度不足时
    // 读到的是玻璃换过前景色的主题。
    child: !handle
        ? Builder(builder: builder)
        : canDismiss == null
        ? Stack(
            alignment: Alignment.topCenter,
            children: <Widget>[
              const AppGlassSheetDragHandle(),
              Padding(
                // 与 BottomSheet 给拖动条让出的高度一致（SDK 同样用
                // kMinInteractiveDimension）。
                padding: const EdgeInsets.only(top: kMinInteractiveDimension),
                child: Builder(builder: builder),
              ),
            ],
          )
        : ValueListenableBuilder<bool>(
            valueListenable: canDismiss,
            child: Builder(builder: builder),
            builder: (BuildContext _, bool allowed, Widget? content) => allowed
                ? Stack(
                    alignment: Alignment.topCenter,
                    children: <Widget>[
                      const AppGlassSheetDragHandle(),
                      Padding(
                        padding: const EdgeInsets.only(
                          top: kMinInteractiveDimension,
                        ),
                        child: content,
                      ),
                    ],
                  )
                : content!,
          ),
  );

  if (canDismiss != null) {
    return _pushDismissLockedBottomSheet<T>(
      context: context,
      builder: glassBuilder,
      canDismiss: canDismiss,
      backgroundColor: Colors.transparent,
      elevation: 0,
      showDragHandle: false,
      constraints: constraints,
      barrierColor: effectiveBarrierColor,
      barrierLabel: barrierLabel,
      isScrollControlled: isScrollControlled,
      useRootNavigator: useRootNavigator,
      isDismissible: isDismissible,
      enableDrag: enableDrag,
      useSafeArea: useSafeArea,
      routeSettings: routeSettings,
      sheetAnimationStyle: sheetAnimationStyle,
      requestFocus: requestFocus,
    );
  }

  return showModalBottomSheet<T>(
    context: context,
    // 面板底色、投影与拖动条都交给玻璃：留着 Material 的底色会在玻璃下面
    // 再垫一层不透明表面（双层表面），模糊也就看不出来。
    backgroundColor: Colors.transparent,
    elevation: 0,
    showDragHandle: false,
    constraints: constraints,
    barrierColor: effectiveBarrierColor,
    barrierLabel: barrierLabel,
    isScrollControlled: isScrollControlled,
    useRootNavigator: useRootNavigator,
    isDismissible: isDismissible,
    enableDrag: enableDrag,
    useSafeArea: useSafeArea,
    routeSettings: routeSettings,
    sheetAnimationStyle: sheetAnimationStyle,
    requestFocus: requestFocus,
    builder: glassBuilder,
  );
}

/// 暗色玻璃面板为满足文字对比度自动抬升遮罩时的上限（与经典黑遮罩同档）。
const double _kDarkGlassSheetMaxBarrierAlpha = 0.54;

/// 正文与副文最低对比度（与 [AppGlassResolved.foregroundFor] 同口径）。
const double _kMinSheetBodyContrast = 4.5;
const double _kMinSheetSecondaryContrast = 3.0;

/// 读取调用处页面的下层估计色：优先取 `AppPageBackdropScope`，未接入页面背景
/// （如独立测试或豁免页）时回退到最近 `Scaffold.backgroundColor`，再回退主题
/// `surface`。
Color _callerBackdropColor(BuildContext context) {
  final backdrop = AppPageBackdrop.maybeOf(context);
  if (backdrop != null) {
    return backdrop.estimatedColor;
  }
  final surface = Theme.of(context).colorScheme.surface;
  final scaffoldBg = Scaffold.maybeOf(context)?.widget.backgroundColor;
  if (scaffoldBg != null && scaffoldBg.a > 0) {
    return Color.alphaBlend(scaffoldBg, surface);
  }
  return surface;
}

/// 玻璃底部面板的默认遮罩色。
///
/// 玻璃面板已靠背景模糊与描边拉开层次，遮罩过重会把上方页面以及面板自身透过
/// 模糊采样的底层画面一起压黑：
/// - 不能模糊（高对比度或模糊半径为 0）时退回主题里的经典底部面板遮罩色；
/// - 亮色能模糊时取 scrim 24%（与玻璃对话框同口径）；
/// - 暗色能模糊时默认取 scrim 18%；当玻璃不透明度较低且下层背景偏浅（如浅色
///   图片背景）导致正文 / 副文对比度不足 4.5 / 3.0 时，在 `[0.18, 0.54]` 区间内
///   求取刚好满足可读性的最小遮罩强度；若抬升至 0.54 仍无法满足（极低不透明度 +
///   极亮背景，接近中灰低对比带），则保持 0.18 轻遮罩并由面板内
///   [AppGlassForegroundTheme] 切换为高对比度深色文字。
Color appGlassSheetBarrierColor(
  BuildContext context,
  AppGlassResolved glass, {
  Color? backdropColor,
}) {
  final theme = Theme.of(context);
  final colors = theme.colorScheme;
  final isLight = colors.brightness == Brightness.light;
  if (!glass.canBlur) {
    return theme.bottomSheetTheme.modalBarrierColor ??
        colors.scrim.withValues(alpha: isLight ? 0.32 : 0.24);
  }
  if (isLight) {
    return colors.scrim.withValues(alpha: 0.24);
  }
  const baseAlpha = 0.18;
  final under = Color.alphaBlend(
    backdropColor ?? _callerBackdropColor(context),
    colors.surface,
  );
  bool readableWithThemeForeground(double alpha) {
    final dimmed = Color.alphaBlend(
      colors.scrim.withValues(alpha: alpha),
      under,
    );
    final effective = Color.alphaBlend(glass.fill, dimmed);
    return DiaryCardColors.contrastRatio(colors.onSurface, effective) >=
            _kMinSheetBodyContrast &&
        DiaryCardColors.contrastRatio(colors.onSurfaceVariant, effective) >=
            _kMinSheetSecondaryContrast;
  }

  if (readableWithThemeForeground(baseAlpha)) {
    return colors.scrim.withValues(alpha: baseAlpha);
  }
  if (!readableWithThemeForeground(_kDarkGlassSheetMaxBarrierAlpha)) {
    // 抬到 54% 仍不足（如 20% 极低不透明度 + 纯白底）时，不强行压暗成低对比中灰，
    // 保留轻遮罩，让面板内前景兜底换为高对比度深色前景。
    final baseDimmed = Color.alphaBlend(
      colors.scrim.withValues(alpha: baseAlpha),
      under,
    );
    final baseEffective = Color.alphaBlend(glass.fill, baseDimmed);
    final bestOnBase = DiaryCardColors.bestContrast(<Color>[
      colors.onSurface,
      colors.surface,
    ], baseEffective);
    if (DiaryCardColors.contrastRatio(bestOnBase, baseEffective) >=
        _kMinSheetBodyContrast) {
      return colors.scrim.withValues(alpha: baseAlpha);
    }
    return colors.scrim.withValues(alpha: _kDarkGlassSheetMaxBarrierAlpha);
  }
  // 二分求满足 WCAG AA 的最小遮罩不透明度（12 步精度 < 0.0001）。
  var lo = baseAlpha;
  var hi = _kDarkGlassSheetMaxBarrierAlpha;
  for (var i = 0; i < 12; i++) {
    final mid = (lo + hi) / 2;
    if (readableWithThemeForeground(mid)) {
      hi = mid;
    } else {
      lo = mid;
    }
  }
  return colors.scrim.withValues(alpha: hi);
}

Future<T?> _pushDismissLockedBottomSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  required ValueListenable<bool> canDismiss,
  Color? backgroundColor,
  double? elevation,
  BoxConstraints? constraints,
  Color? barrierColor,
  String? barrierLabel,
  required bool isScrollControlled,
  required bool useRootNavigator,
  required bool isDismissible,
  required bool enableDrag,
  bool? showDragHandle,
  required bool useSafeArea,
  RouteSettings? routeSettings,
  AnimationStyle? sheetAnimationStyle,
  bool? requestFocus,
}) {
  final navigator = Navigator.of(context, rootNavigator: useRootNavigator);
  final localizations = MaterialLocalizations.of(context);
  return navigator.push(
    _DismissibleModalBottomSheetRoute<T>(
      builder: builder,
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
      backgroundColor: backgroundColor,
      elevation: elevation,
      constraints: constraints,
      isDismissible: isDismissible,
      modalBarrierColor:
          barrierColor ?? Theme.of(context).bottomSheetTheme.modalBarrierColor,
      enableDrag: enableDrag,
      showDragHandle: showDragHandle,
      settings: routeSettings,
      useSafeArea: useSafeArea,
      sheetAnimationStyle: sheetAnimationStyle,
      requestFocus: requestFocus,
    ),
  );
}

class _DismissibleModalBottomSheetRoute<T> extends ModalBottomSheetRoute<T> {
  _DismissibleModalBottomSheetRoute({
    required super.builder,
    required this.canDismiss,
    super.capturedThemes,
    super.barrierLabel,
    super.barrierOnTapHint,
    super.backgroundColor,
    super.elevation,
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

  final ValueListenable<bool> canDismiss;

  void _onCanDismissChanged() {
    if (!isActive) return;
    if (!canDismiss.value &&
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
    canDismiss.addListener(_onCanDismissChanged);
  }

  @override
  void dispose() {
    canDismiss.removeListener(_onCanDismissChanged);
    super.dispose();
  }

  @override
  bool get isDismissible => super.isDismissible && canDismiss.value;

  @override
  bool get enableDrag => super.enableDrag && canDismiss.value;

  @override
  bool? get showDragHandle => canDismiss.value ? super.showDragHandle : false;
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

/// 画在玻璃面板里面的拖动条，尺寸、颜色、上下间距与语义都照搬 SDK 的
/// `_DragHandle`：48×48 的可点区域里居中一条（主题尺寸，缺省 32×4）全圆角
/// 小条；读屏可点按关闭。
///
/// 颜色：主题的 `dragHandleColor`（缺省 onSurfaceVariant）。玻璃用自定义
/// 底色时改取玻璃里换过的 onSurfaceVariant——主题里的颜色是按实色面板烤
/// 好的，叠在用户的颜色上可能看不清。悬停态不单独处理：主题给的是普通
/// 颜色而不是 WidgetStateColor，SDK 那里悬停同样不变色。
class AppGlassSheetDragHandle extends StatelessWidget {
  const AppGlassSheetDragHandle({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final sheetTheme = theme.bottomSheetTheme;
    final size = sheetTheme.dragHandleSize ?? const Size(32, 4);
    final themed = WidgetStateProperty.resolveAs<Color?>(
      sheetTheme.dragHandleColor,
      const <WidgetState>{},
    );
    final color = AppGlass.of(context).customTint
        ? theme.colorScheme.onSurfaceVariant
        : themed ?? theme.colorScheme.onSurfaceVariant;
    return Semantics(
      label: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      container: true,
      button: true,
      // SDK 的拖动条点按即 BottomSheet.onClosing：面板路由在栈顶时关闭。
      onTap: () {
        if (ModalRoute.of(context)?.isCurrent ?? false) {
          Navigator.of(context).pop();
        }
      },
      child: SizedBox(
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
      ),
    );
  }
}
