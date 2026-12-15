import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app_surface/widgets/app_glass_scope.dart';
import '../../app_surface/widgets/app_glass_surface.dart';
import '../../widgets/glass/ios_liquid_glass_surface.dart';
import '../../widgets/glass/ios_liquid_glass_toolbar.dart';

/// 悬浮工具栏的卡片外壳：表面色、18dp 圆角与浮起阴影，并固定图标尺寸。
///
/// 工具按 40dp 一格排布（`resolveDiaryToolbarLayout`），系统字号放大会把
/// 「更多」面板里的说明文字撑出格子，所以卡片内关闭文字缩放。日记编辑页与
/// 模板编辑页共用这一层，两处的工具栏外观一致。
///
/// 支持并启用 iOS 原生液态玻璃时，常驻按钮与外壳共用一个平台视图。
/// 没有常驻按钮时仅替换外壳。其他情况按工具栏设置绘制：
/// 组件 [AppGlassComponent.toolbar] 为玻璃时换成 [AppGlassSurface]——
/// 工具栏叠在正文之上，下面是文字与图片，所以总是模糊（[AppGlassBlur.always]），
/// 投影只画在外侧（半透明底下不能用 elevation，会从底色里透出来）。「更多」、
/// 颜色与代码块面板都在这张卡片里，随之一起成为玻璃。经典材质保持原样。
///
/// 玻璃时调用方的淡入淡出必须用 `GlassReveal` / `ExpressiveEntrance(glass:
/// true)`，不能把本组件放进 Opacity / FadeTransition（模糊会采不到正文）。
class DiaryFloatingToolbarSurface extends StatefulWidget {
  const DiaryFloatingToolbarSurface({
    super.key,
    this.forceFlutter = false,
    this.allowNativeRow = true,
    required this.child,
  });

  static const double radius = 18;

  /// 材质设置样条和整页淡入的预览查找栏保留 Flutter 工具栏材质。
  final bool forceFlutter;

  /// 交叉淡出中的旧工具栏还在树上，但不再拥有卡片底部的按钮和回调。
  final bool allowNativeRow;
  final Widget child;

  /// 供实际工具栏外层的入场与离场动画选择 GlassReveal。
  static bool usesGlass(BuildContext context, WidgetRef ref) =>
      AppGlass.of(context).isGlass(AppGlassComponent.toolbar) ||
      IosLiquidGlassScope.watch(context, ref);

  @override
  State<DiaryFloatingToolbarSurface> createState() =>
      _DiaryFloatingToolbarSurfaceState();
}

class _DiaryFloatingToolbarSurfaceState
    extends State<DiaryFloatingToolbarSurface> {
  // 切换开关或探测结果晚到时，跨材质移植同一棵前景子树，保留已展开的
  // 面板、查找框或颜色输入框的焦点与组词状态。
  final _contentKey = GlobalKey(debugLabel: 'diaryFloatingToolbarContent');

  @override
  Widget build(BuildContext context) {
    final content = MediaQuery.withNoTextScaling(
      key: _contentKey,
      child: IconTheme(
        data: const IconThemeData(size: 16),
        child: widget.child,
      ),
    );
    if (widget.forceFlutter) return _flutterSurface(context, content);
    return IosLiquidGlassScope.resolve(
      context,
      (native) => native
          ? IosLiquidGlassToolbarSurface(
              allowRow: widget.allowNativeRow,
              cornerRadius: DiaryFloatingToolbarSurface.radius,
              child: content,
            )
          : _flutterSurface(context, content),
    );
  }

  Widget _flutterSurface(BuildContext context, Widget content) {
    const radius = DiaryFloatingToolbarSurface.radius;
    if (AppGlass.of(context).isGlass(AppGlassComponent.toolbar)) {
      return AppGlassSurface(
        component: AppGlassComponent.toolbar,
        borderRadius: BorderRadius.circular(radius),
        blur: AppGlassBlur.always,
        shadow: true,
        child: content,
      );
    }
    return Material(
      color: Theme.of(context).colorScheme.surface,
      elevation: 8,
      borderRadius: BorderRadius.circular(radius),
      clipBehavior: Clip.antiAlias,
      child: content,
    );
  }
}
