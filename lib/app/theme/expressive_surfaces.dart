import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app_radii.dart';

/// 为容器、导航、输入与弹层提供同一组 Expressive 表面 token。
/// 只依赖传入的 ColorScheme，因此种子色、暗色与高对比度入口不会分叉。
abstract final class ExpressiveSurfaces {
  /// 页面画布底色（Scaffold、底部导航、侧边导航共用）。
  ///
  /// 统一取 `colorScheme.surface`：默认种子色下约为 #F6FAFE，与早期固定的
  /// #F7F9FC 肉眼无差；换成暖色/绿色等种子色时底栏与页面不再出现
  /// “冷灰蓝底栏 + 带色调页面”的接缝。白色卡片（surfaceContainerLowest）
  /// 仍在其上清晰浮起。
  static Color pageBackground(ColorScheme colors) => colors.surface;

  /// 首页翻页途中，缩成卡片的两页之间露出的“舞台”底色：页面底色向 scrim
  /// 压暗一档，卡片在它上面浮得起来。只在区域没有背景图时由 `HomeTabDepth`
  /// 铺在缩小的页面后面；静止时被页面整个盖住，不影响任何静态画面。暗色底色
  /// 本身已很深，压暗控制在 24%（接近 surfaceContainerLowest），保留层次又不
  /// 至于露出死黑边缘。
  static Color tabStage(ColorScheme colors) => Color.alphaBlend(
    colors.scrim.withValues(
      alpha: colors.brightness == Brightness.light ? 0.14 : 0.24,
    ),
    pageBackground(colors),
  );

  /// 模态底部面板的默认遮罩色：
  /// - 亮色取 Material 3 标准的 32% scrim，替代框架遗留的 54% 纯黑；
  /// - 暗色页面本身已很深，取 24% scrim，明确模态焦点而不把整屏压成死黑。
  static Color bottomSheetBarrierColor(ColorScheme colors) => colors.scrim
      .withValues(alpha: colors.brightness == Brightness.light ? 0.32 : 0.24);

  /// 卡片纯净表面底色：
  /// - 亮色模式下使用纯白 (surfaceContainerLowest)，彻底消除发灰与脏感；
  /// - 暗色模式下使用温和深灰 (surfaceContainerLow)，与深色底形成舒适层次。
  static Color cardColor(ColorScheme colors) =>
      colors.brightness == Brightness.light
      ? colors.surfaceContainerLowest
      : colors.surfaceContainerLow;

  /// 卡片边框颜色：带有细腻的低不透明度，在明暗主题下均显轻盈精致。
  static Color cardBorderColor(ColorScheme colors) => colors.outlineVariant
      .withValues(alpha: colors.brightness == Brightness.light ? 0.35 : 0.2);

  /// 卡片统一微边框。
  static BorderSide cardBorderSide(ColorScheme colors) =>
      BorderSide(color: cardBorderColor(colors), width: 0.8);

  /// 卡片统一样式。
  static OutlinedBorder cardShape(ColorScheme colors) => RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(AppRadii.card),
    side: cardBorderSide(colors),
  );

  static ThemeData apply(ThemeData theme) {
    final colors = theme.colorScheme;
    final text = theme.textTheme;
    final isLight = colors.brightness == Brightness.light;
    final cardShape = ExpressiveSurfaces.cardShape(colors);
    final dialogShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppRadii.dialog),
    );
    final inputBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(AppRadii.input),
      borderSide: BorderSide.none,
    );
    return theme.copyWith(
      appBarTheme: AppBarThemeData(
        backgroundColor: colors.surface,
        foregroundColor: colors.onSurface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        toolbarHeight: 64,
        systemOverlayStyle: SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: isLight ? Brightness.dark : Brightness.light,
          statusBarBrightness: isLight ? Brightness.light : Brightness.dark,
          systemNavigationBarColor: Colors.transparent,
          systemNavigationBarIconBrightness: isLight
              ? Brightness.dark
              : Brightness.light,
        ),
        titleTextStyle: text.titleLarge?.copyWith(
          fontSize: 20,
          fontWeight: FontWeight.w700,
          color: colors.onSurface,
        ),
      ),
      cardTheme: CardThemeData(
        color: cardColor(colors),
        elevation: 0,
        shape: cardShape,
        clipBehavior: Clip.antiAlias,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: isLight
            ? colors.surfaceContainerLowest
            : colors.surfaceContainerHigh,
        shape: dialogShape,
        elevation: 0,
        titleTextStyle: text.headlineSmall?.copyWith(
          fontWeight: FontWeight.w700,
        ),
        contentTextStyle: text.bodyMedium,
        actionsPadding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      ),
      listTileTheme: ListTileThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        iconColor: colors.onSurfaceVariant,
        textColor: colors.onSurface,
        titleTextStyle: text.titleMedium?.copyWith(
          fontWeight: FontWeight.w600,
          fontSize: 16.5,
          color: colors.onSurface,
        ),
        subtitleTextStyle: text.bodyMedium?.copyWith(
          color: colors.onSurfaceVariant,
          fontSize: 13.5,
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        // 暗色面板用 surfaceContainer：比页面底色与卡片高一档（不再与深黑遮罩
        // 糊成一片），同时仍低于面板内常用的 surfaceContainerHigh 分组/胶囊色。
        backgroundColor: isLight
            ? colors.surfaceContainerLowest
            : colors.surfaceContainer,
        modalBackgroundColor: isLight
            ? colors.surfaceContainerLowest
            : colors.surfaceContainer,
        modalBarrierColor: bottomSheetBarrierColor(colors),
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        dragHandleColor: colors.onSurfaceVariant,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(32)),
        ),
        clipBehavior: Clip.antiAlias,
      ),
      inputDecorationTheme: InputDecorationThemeData(
        filled: true,
        fillColor: isLight
            ? colors.surfaceContainerLow.withValues(alpha: 0.6)
            : colors.surfaceContainerHighest,
        border: inputBorder,
        enabledBorder: inputBorder,
        disabledBorder: inputBorder,
        focusedBorder: inputBorder.copyWith(
          borderSide: BorderSide(color: colors.primary, width: 2),
        ),
        errorBorder: inputBorder.copyWith(
          borderSide: BorderSide(color: colors.error),
        ),
        focusedErrorBorder: inputBorder.copyWith(
          borderSide: BorderSide(color: colors.error, width: 2),
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 12,
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 80,
        backgroundColor: isLight
            ? pageBackground(colors)
            : colors.surfaceContainer,
        elevation: 0,
        indicatorColor: colors.secondaryContainer,
        indicatorShape: const StadiumBorder(),
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => text.labelMedium?.copyWith(
            color: colors.onSurface,
            fontWeight: states.contains(WidgetState.selected)
                ? FontWeight.w700
                : FontWeight.w500,
          ),
        ),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: isLight
            ? pageBackground(colors)
            : colors.surfaceContainer,
        indicatorColor: colors.secondaryContainer,
        indicatorShape: const StadiumBorder(),
      ),
      navigationDrawerTheme: NavigationDrawerThemeData(
        backgroundColor: isLight
            ? colors.surfaceContainerLowest
            : colors.surfaceContainerLow,
        indicatorColor: colors.secondaryContainer,
        indicatorShape: const StadiumBorder(),
      ),
      dividerTheme: DividerThemeData(
        color: colors.outlineVariant,
        thickness: 1,
        space: 24,
      ),
      menuTheme: MenuThemeData(
        style: MenuStyle(
          backgroundColor: WidgetStatePropertyAll(colors.surfaceContainer),
          shape: WidgetStatePropertyAll(cardShape),
          padding: const WidgetStatePropertyAll(EdgeInsets.all(8)),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: colors.surfaceContainer,
        shape: cardShape,
        textStyle: text.labelLarge,
      ),
      dropdownMenuTheme: DropdownMenuThemeData(
        textStyle: text.bodyLarge,
        menuStyle: MenuStyle(
          backgroundColor: WidgetStatePropertyAll(colors.surfaceContainer),
          shape: WidgetStatePropertyAll(cardShape),
        ),
      ),
      searchBarTheme: SearchBarThemeData(
        backgroundColor: WidgetStatePropertyAll(colors.surfaceContainerHigh),
        elevation: const WidgetStatePropertyAll(0),
        shape: const WidgetStatePropertyAll(StadiumBorder()),
      ),
      searchViewTheme: SearchViewThemeData(
        backgroundColor: colors.surfaceContainerHigh,
        shape: dialogShape,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: colors.inverseSurface,
        contentTextStyle: text.bodyMedium?.copyWith(
          color: colors.onInverseSurface,
        ),
        actionTextColor: colors.inversePrimary,
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        insetPadding: const EdgeInsets.all(16),
      ),
      datePickerTheme: DatePickerThemeData(
        backgroundColor: colors.surfaceContainerHigh,
        headerBackgroundColor: colors.surfaceContainerHigh,
        headerForegroundColor: colors.onSurface,
        shape: dialogShape,
      ),
      timePickerTheme: TimePickerThemeData(
        backgroundColor: colors.surfaceContainerHigh,
        shape: dialogShape,
        hourMinuteShape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
        ),
        dayPeriodShape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
        ),
      ),
      tabBarTheme: TabBarThemeData(
        labelStyle: text.titleSmall,
        unselectedLabelStyle: text.titleSmall,
        labelColor: colors.primary,
        unselectedLabelColor: colors.onSurfaceVariant,
        dividerColor: Colors.transparent,
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: colors.inverseSurface,
          borderRadius: BorderRadius.circular(12),
        ),
        textStyle: text.bodySmall?.copyWith(color: colors.onInverseSurface),
      ),
    );
  }
}
