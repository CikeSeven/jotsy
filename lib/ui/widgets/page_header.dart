import 'package:flutter/material.dart';

import '../../app/theme/app_radii.dart';
import '../../app/theme/app_spacing.dart';
import '../../app/theme/expressive_motion.dart';
import '../app_surface/widgets/app_page_backdrop.dart';
import '../home/widgets/home_bar/home_top_bar_surface.dart';
import 'expressive_menu/expressive_menu.dart';
import 'floating_top_bar/floating_island.dart';
import 'floating_top_bar/floating_island_button.dart';
import 'glass/glass_reveal.dart';
import 'glass/ios_liquid_glass_surface.dart';
import 'launch_reveal.dart';

/// 首页同侧操作作为一组交给 UIKit，不能编码时整组恢复原布局。系统菜单需要
/// 完整的选项快照，Flutter 菜单则可以挂载自行维护选择状态的子页面。
class HomeHeaderActions extends StatelessWidget {
  const HomeHeaderActions({super.key, required this.buttons, this.fallback});

  final List<FloatingIslandButton> Function(bool native) buttons;
  final WidgetBuilder? fallback;

  static Widget resolve(BuildContext context, Widget Function(bool) builder) =>
      IosLiquidGlassScope.resolve(
        context,
        (enabled) =>
            builder(enabled && !ExpressiveMenuSurface.solidOf(context)),
      );

  @override
  Widget build(BuildContext context) {
    Widget original(BuildContext context) =>
        fallback?.call(context) ??
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final button in buttons(false)) button.flutterButton(),
          ],
        );
    return resolve(
      context,
      (native) => native
          ? IosGlassButtons(
              buttons: buttons(true),
              back: false,
              fallback: original,
            )
          : original(context),
    );
  }
}

/// 首页 Tab（日历、探索、待办）的顶栏：铺到状态栏的标题栏，作为页面 Stack 的直接
/// 子项叠在内容之上（因此根节点必须是 [Positioned]）。
///
/// 标题左右固定 16、不随页面内容列内收：首页各 Tab 的标题在任何宽度下都
/// 停在同一位置，切换 Tab 不跳动（#308）。二级页随内容列内收的标题栏用
/// `AppTopBar(contentMaxWidth:)`。
///
/// 底由 [HomeTopBarSurface] 画：实色时与原来的 surface 色块完全一致；首页
/// 顶栏用玻璃时换成玻璃，下方滚动的内容从顶栏后透出并被模糊。
class PageHeader extends StatelessWidget {
  const PageHeader({
    super.key,
    required this.title,
    this.actions = const <Widget>[],
    this.titleTrailing,
    this.onTitleTap,
    this.titleTooltip,
    this.titleChild,
    this.contentKey,
  });

  // 与日记列表页头部体感高度对齐，避免 Explore/Settings 看起来偏高。
  static const double contentHeight = 64;

  final String title;

  /// 标题右侧的操作按钮（如探索页的“自定义”）。为空时与原来完全一致。
  final List<Widget> actions;

  /// 紧跟标题文字的小部件（如待办页“今天 ▾”的箭头）。为 null 时与原来完全
  /// 一致。
  final Widget? titleTrailing;

  /// 点按标题（连同 [titleTrailing]）时的回调，如待办页弹出视图面板。为 null
  /// 时标题不可点、与原来完全一致。
  final VoidCallback? onTitleTap;

  /// 可点标题的读屏说明与悬停提示。
  final String? titleTooltip;

  /// 代替 [title] 文字的标题部件（如日历页随翻月方向滑动的月份）。它继承
  /// 标题的字样与单行省略（经 DefaultTextStyle），点按与 [titleTrailing]
  /// 照常；为 null 时显示 [title]，与原来完全一致。
  final Widget? titleChild;

  /// 页头内容（标题行与右侧按钮）的身份：变化时新旧内容交叉淡入
  /// （`medium`），原生模式只淡入标题，底板（实色 / 玻璃）不动——同一处页头换成另一套内容
  /// （如进入多选）时用；为 null 时直接换。
  final Object? contentKey;

  /// 标题字样：各 Tab 的页头标题同一字号字重。
  static TextStyle? titleStyleOf(BuildContext context) =>
      Theme.of(context).textTheme.headlineSmall?.copyWith(
        fontSize: 25,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.5,
      );

  @override
  Widget build(BuildContext context) {
    final topSafeInset = MediaQuery.paddingOf(context).top;

    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: HomeTopBarSurface(
        fixedHeaderHeight: topSafeInset + contentHeight,
        // 实色顶栏：区域设了纯色背景时与背景同色，图片背景时仍是 surface。
        solidColor: AppPageBackdrop.solidBarColorOf(context),
        child: Column(
          children: [
            SizedBox(height: topSafeInset),
            SizedBox(
              height: contentHeight,
              // 左右固定 16：首页各 Tab 的标题在任何宽度下都停在同一位置，
              // 不随各自的内容列内收（#308）。
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.l,
                  AppSpacing.xs,
                  AppSpacing.l,
                  AppSpacing.s,
                ),
                child: HomeHeaderActions.resolve(
                  context,
                  // 原生按钮只跟随启动位移，不能放进整行的透明度层。
                  (native) => native
                      ? LaunchReveal.builder(
                          slot: LaunchRevealSlot.masthead,
                          builder: (context, opacity, child) =>
                              GlassReveal(progress: opacity, child: child!),
                          child: _buildTitleRow(
                            context,
                            switchTitleOnly: contentKey != null,
                          ),
                        )
                      : LaunchReveal(
                          slot: LaunchRevealSlot.masthead,
                          child: _switchContent(
                            context,
                            _buildTitleRow(context),
                          ),
                        ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _switchContent(BuildContext context, Widget row) {
    final key = contentKey;
    if (key == null) return row;
    return AnimatedSwitcher(
      duration: ExpressiveMotion.duration(context, ExpressiveMotion.medium),
      switchInCurve: ExpressiveMotion.effects,
      switchOutCurve: ExpressiveMotion.exit,
      child: KeyedSubtree(key: ValueKey<Object>(key), child: row),
    );
  }

  Widget _buildTitleRow(BuildContext context, {bool switchTitleOnly = false}) {
    final style = titleStyleOf(context);
    final custom = titleChild;
    Widget text = custom == null
        ? Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: style,
          )
        : DefaultTextStyle.merge(
            style: style,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            child: custom,
          );
    text = _decorateTitle(context, text);
    if (actions.isEmpty) {
      return Align(alignment: Alignment.centerLeft, child: text);
    }
    // 让两种标题在各自的起始边对齐，再交叉淡入；右侧胶囊留在切换器外，
    // 进出多选都复用同一个平台视图。
    if (switchTitleOnly || onTitleTap != null || titleTrailing != null) {
      text = Align(alignment: AlignmentDirectional.centerStart, child: text);
    }
    return Row(
      children: <Widget>[
        Expanded(child: switchTitleOnly ? _switchContent(context, text) : text),
        ...actions,
      ],
    );
  }

  /// 给标题加上 [titleTrailing] 与点按：都没有时原样返回（像素不变）。
  Widget _decorateTitle(BuildContext context, Widget text) {
    final trailing = titleTrailing;
    final onTap = onTitleTap;
    if (trailing == null && onTap == null) return text;
    Widget child = trailing == null
        ? text
        : Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Flexible(child: text),
              const SizedBox(width: AppSpacing.s),
              trailing,
            ],
          );
    if (onTap == null) return child;
    child = Semantics(
      button: true,
      label: titleTooltip,
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadii.input),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsetsDirectional.only(
            end: AppSpacing.s,
            top: AppSpacing.xs,
            bottom: AppSpacing.xs,
          ),
          child: child,
        ),
      ),
    );
    final tooltip = titleTooltip;
    return tooltip == null ? child : Tooltip(message: tooltip, child: child);
  }
}
