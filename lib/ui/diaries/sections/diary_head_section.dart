import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../app/theme/app_radii.dart';
import '../../../app/theme/app_spacing.dart';
import '../../../app/theme/expressive_motion.dart';
import '../../../app/theme/expressive_surfaces.dart';
import '../../app_surface/widgets/app_glass_field.dart';
import '../../home/widgets/home_bar/home_chrome_scope.dart';
import '../../widgets/expressive_menu/expressive_menu.dart';
import '../../widgets/floating_top_bar/floating_island.dart';
import '../../widgets/floating_top_bar/floating_island_button.dart';
import '../../widgets/glass/glass_reveal.dart';
import '../../widgets/page_header.dart';
import '../../widgets/select_all_button.dart';
import 'diary_view_options_menu.dart';
import '../widgets/draft_count_badge.dart';

/// 日记列表布局模式。
enum DiaryLayoutMode { list, waterfall, timeline }

/// 日记页顶部头部区块。
///
/// 布局职责：
/// - 普通态：搜索条占满左侧，右侧依次为 AI 助手（可用时）、草稿箱（有草稿时
///   带份数角标）与“更多”菜单（归档日记、排序方式 / 显示布局两个二级菜单与
///   设置，见 [DiaryViewOptionsMenuButton]）；
/// - 多选态：取消 · 全选开关（勾选框 + 已选数量） · 收进日记本 · 归档 ·
///   删除 · 更多（置顶或取消置顶、设置标签、导出；在普通日记本里另有“从
///   本日记本移出”“移动到…”，最多 5 项、都是单行动作，仍用弹出菜单而不是
///   底部面板）。全选开关不另占一个图标按钮位（320dp 宽时放不下第 6 个
///   按钮），而是把“已选数量”整块做成开关，点按在全选 / 取消全选之间切换；
///   全选的范围与“已全选”的判断由页面给出（见 DiariesSelectAllController）。
///   取消全选后选中为 0、仍在多选，此时批量操作停用。
class DiaryHeadSection extends StatelessWidget {
  // ==================== 头部过渡动画常量 ====================
  static const double _headerContentHeight = 52;
  static const double _searchPreviewHeight = 40;

  /// 搜索条底边到整个刊头底边的距离：52dp 内容行内垂直居中 40dp 搜索条，
  /// 下方留白 6dp（日记本卡组按它换算搜索栏底边）。
  static const double searchBarBottomInset =
      (_headerContentHeight - _searchPreviewHeight) / 2;

  const DiaryHeadSection({
    super.key,
    required this.isSelectionMode,
    required this.selectedCount,
    required this.onCancelSelection,
    required this.allSelected,
    required this.onToggleSelectAll,
    required this.isPinActionUnpin,
    required this.onPinSelected,
    required this.onArchiveSelected,
    required this.onSetTagsSelected,
    required this.onExportSelected,
    required this.onDeleteSelected,
    this.onAddToNotebookSelected,
    this.onRemoveFromNotebookSelected,
    this.onMoveToNotebookSelected,
    required this.onOpenDrafts,
    this.draftCount = 0,
    required this.viewOptions,
    required this.onOpenSearchPage,
    this.searchHint,
    this.onOpenAi,
  });

  final bool isSelectionMode;
  final int selectedCount;
  final VoidCallback onCancelSelection;

  /// 当前列表的全部日记（含还没分页加载的）都已选中：全选开关为实心。
  final bool allSelected;

  /// 点按全选开关：已全选时取消全选（留在多选），否则全选。
  final VoidCallback onToggleSelectAll;
  final bool isPinActionUnpin;
  final VoidCallback onPinSelected;
  final VoidCallback onArchiveSelected;

  /// 给所选日记批量加上或去掉标签（三态标签面板）。
  final VoidCallback onSetTagsSelected;
  final VoidCallback onExportSelected;
  final VoidCallback onDeleteSelected;

  /// 收进日记本（三态选择器）；为 null 时（日记本功能关闭）不显示这个按钮。
  final VoidCallback? onAddToNotebookSelected;

  /// 从当前日记本移出 / 移动到另一本：只在普通日记本里提供，否则为 null，
  /// 菜单里不出现这两项。
  final VoidCallback? onRemoveFromNotebookSelected;
  final VoidCallback? onMoveToNotebookSelected;

  /// 打开草稿箱页（顶栏图标按钮）。
  final VoidCallback onOpenDrafts;

  /// 草稿份数：大于 0 时草稿箱图标带份数角标。
  final int draftCount;

  /// “更多”菜单的当前值与回调（归档、排序、布局、卡片样式、设置），由页面
  /// 控制器组装。
  final DiaryViewMenuOptions viewOptions;
  final VoidCallback onOpenSearchPage;

  /// 搜索条占位文字；null 时用默认文案（在日记本里时为“在「旅行」中搜索”）。
  final String? searchHint;

  /// 打开 AI 助手主页；AI 不可用（或对话、回顾都关闭）时为 null，不显示。
  final VoidCallback? onOpenAi;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.l,
        AppSpacing.xs,
        AppSpacing.l,
        0,
      ),
      child: SizedBox(
        height: _headerContentHeight,
        child: HomeHeaderActions.resolve(context, (native) {
          final row = isSelectionMode
              ? _buildSelectionRow(context, native: native)
              : _buildDefaultRow(context, native: native);
          // 单独切换整行，原生菜单和操作按钮不进入 FadeTransition；退出多选时
          // 旧按钮随行销毁，不能在新一轮选择里响应上一次删除的触摸。
          if (native) {
            return TweenAnimationBuilder<double>(
              key: ValueKey(isSelectionMode),
              duration: ExpressiveMotion.duration(
                context,
                ExpressiveMotion.standard,
              ),
              curve: ExpressiveMotion.spatial,
              tween: Tween(begin: 0.96, end: 1),
              builder: (context, scale, child) =>
                  Transform.scale(scale: scale, child: child),
              child: row,
            );
          }
          return AnimatedSwitcher(
            duration: ExpressiveMotion.duration(context, ExpressiveMotion.fast),
            switchInCurve: ExpressiveMotion.effects,
            switchOutCurve: ExpressiveMotion.exit,
            layoutBuilder: (currentChild, previousChildren) => Stack(
              alignment: Alignment.centerLeft,
              children: <Widget>[...previousChildren, ?currentChild],
            ),
            transitionBuilder: (child, animation) => FadeTransition(
              opacity: animation,
              child: SlideTransition(
                position: Tween<Offset>(
                  begin: const Offset(0, 0.12),
                  end: Offset.zero,
                ).animate(animation),
                child: child,
              ),
            ),
            child: row,
          );
        }),
      ),
    );
  }

  /// 多选态：取消 + 全选开关（已选数量） + 常用批量操作，其余收进“更多”
  /// 菜单。
  ///
  /// 与改版前同样是 5 个图标按钮 + 数量，320dp 宽也放得下；数量文字放不下
  /// 时按比例缩小而不是省略（“已选择 1…”读不出数量）。一篇都没选（取消
  /// 全选后）时批量操作停用。
  Widget _buildSelectionRow(BuildContext context, {required bool native}) {
    final l10n = context.l10n;
    final colorScheme = Theme.of(context).colorScheme;
    final hasSelection = selectedCount > 0;
    final onRemove = onRemoveFromNotebookSelected;
    final onMove = onMoveToNotebookSelected;
    Widget group(List<FloatingIslandButton> buttons, {bool leading = false}) {
      Widget fallback(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [for (final button in buttons) button.flutterButton()],
      );
      if (!native) return fallback(context);
      return IosGlassButtons(
        buttons: buttons,
        back: leading,
        fallback: fallback,
      );
    }

    const more = FaIcon(FontAwesomeIcons.ellipsisVertical, size: 18);
    return Row(
      key: const ValueKey<String>('head_selection'),
      children: [
        group([
          FloatingIslandButton(
            id: 'cancel',
            tooltip: l10n.commonCancel,
            onPressed: onCancelSelection,
            icon: const FaIcon(FontAwesomeIcons.xmark, size: 18),
          ),
        ], leading: true),
        Expanded(
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: _SelectAllCount(
              selectedCount: selectedCount,
              allSelected: allSelected,
              onToggle: onToggleSelectAll,
            ),
          ),
        ),
        group([
          if (onAddToNotebookSelected case final onAddToNotebook?)
            FloatingIslandButton(
              id: 'notebook',
              tooltip: l10n.notebookPickerTitle,
              onPressed: hasSelection ? onAddToNotebook : null,
              icon: const FaIcon(FontAwesomeIcons.bookBookmark, size: 18),
            ),
          FloatingIslandButton(
            id: 'archive',
            tooltip: l10n.autoT0140,
            onPressed: hasSelection ? onArchiveSelected : null,
            icon: const FaIcon(FontAwesomeIcons.boxArchive, size: 18),
          ),
          FloatingIslandButton(
            id: 'delete',
            tooltip: l10n.commonDelete,
            onPressed: hasSelection ? onDeleteSelected : null,
            // 停用时不用错误色，交给 IconButton 的停用色。
            icon: FaIcon(
              FontAwesomeIcons.trashCan,
              size: 18,
              color: hasSelection ? colorScheme.error : null,
            ),
          ),
          if (!hasSelection)
            FloatingIslandButton(
              id: 'more',
              tooltip: l10n.notebookSelectionMore,
              icon: more,
              onPressed: null,
            )
          else
            FloatingIslandButton.menu(
              id: 'more',
              tooltip: l10n.notebookSelectionMore,
              icon: more,
              items: <Widget>[
                // 选中项全部已置顶时为“取消置顶”。
                ExpressiveMenuItem(
                  leadingIcon: FaIcon(
                    isPinActionUnpin
                        ? FontAwesomeIcons.thumbtackSlash
                        : FontAwesomeIcons.thumbtack,
                  ),
                  onPressed: onPinSelected,
                  child: Text(
                    isPinActionUnpin
                        ? l10n.diaryUnpinSelected
                        : l10n.diaryPinSelected,
                  ),
                ),
                ExpressiveMenuItem(
                  leadingIcon: const FaIcon(FontAwesomeIcons.tags),
                  onPressed: onSetTagsSelected,
                  child: Text(l10n.diaryTagBatchAction),
                ),
                ExpressiveMenuItem(
                  leadingIcon: const FaIcon(FontAwesomeIcons.fileExport),
                  onPressed: onExportSelected,
                  child: Text(l10n.diaryExportSelected),
                ),
                if (onRemove != null)
                  ExpressiveMenuItem(
                    leadingIcon: const FaIcon(FontAwesomeIcons.folderMinus),
                    onPressed: onRemove,
                    child: Text(l10n.notebookRemoveFromCurrent),
                  ),
                if (onMove != null)
                  ExpressiveMenuItem(
                    leadingIcon: const FaIcon(FontAwesomeIcons.rightLeft),
                    onPressed: onMove,
                    child: Text(l10n.notebookMoveTo),
                  ),
              ],
            ),
        ]),
      ],
    );
  }

  /// 普通态：搜索预览占满左侧，右侧为操作区。
  Widget _buildDefaultRow(BuildContext context, {required bool native}) {
    final search = _SearchPreview(
      key: const ValueKey<String>('search_preview'),
      height: _searchPreviewHeight,
      onTap: onOpenSearchPage,
      hint: searchHint,
    );
    return Row(
      key: const ValueKey<String>('head_default'),
      children: [
        Expanded(
          child: native
              ? Builder(
                  // 只有搜索预览随启动进度淡入，不逐帧重建原生菜单快照。
                  builder: (context) =>
                      Opacity(opacity: GlassReveal.of(context), child: search),
                )
              : search,
        ),
        const SizedBox(width: AppSpacing.s),
        DiaryViewOptionsMenuButton(
          options: viewOptions,
          leadingActions: [
            if (onOpenAi != null)
              FloatingIslandButton(
                id: 'ai',
                tooltip: context.l10n.aiHubTooltip,
                onPressed: onOpenAi,
                icon: const FaIcon(
                  FontAwesomeIcons.wandMagicSparkles,
                  size: 18,
                ),
              ),
            FloatingIslandButton(
              id: 'drafts',
              tooltip: native && draftCount > 0
                  ? context.l10n.exploreDraftsCount(draftCount)
                  : context.l10n.diaryDraftsTitle,
              onPressed: onOpenDrafts,
              icon: const FaIcon(FontAwesomeIcons.filePen, size: 18),
              // 0 份时也保留新建页收回的落点，只有角标随份数变化。
              badge: (icon) => DraftCountBadge(
                key: const ValueKey<String>('diary_head_draft_count'),
                count: draftCount,
                maxLabelWidth: native ? 28 : null,
                child: icon,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// 多选顶栏的全选开关：勾选框图形（与草稿箱、回收站的全选按钮同一套，
/// 见 [SelectAllIcon]）+ 已选数量，整块可点。
///
/// 数量文字放不下时按比例缩小（FittedBox）而不是省略。勾选框占去了原本
/// 给数量的一截宽度：窄窗口（360dp 宽且多选栏有 5 个按钮时只剩约 55dp）里
/// “已选择 N 项”要缩到不足原字号的 [_minTextScale]、几乎读不出来，这时改为
/// 只显示数字（“☑ 25”）。按哪种显示只看可用宽度（以三位数的文案量），不随
/// 数量位数来回切换；读屏的值始终是完整的“已选择 N 项”。触控区高度至少
/// 48dp。读屏为按钮：标签是“全选 / 取消全选”，值是已选数量。
class _SelectAllCount extends StatelessWidget {
  const _SelectAllCount({
    required this.selectedCount,
    required this.allSelected,
    required this.onToggle,
  });

  static const double _minTouchExtent = 48;

  /// 勾选框图形的宽度（[SelectAllIcon] 为 18dp 的图标）。
  static const double _iconExtent = 18;
  static const double _minTextScale = 0.5;

  final int selectedCount;
  final bool allSelected;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final action = allSelected ? l10n.commonDeselectAll : l10n.commonSelectAll;
    final countText = l10n.autoT0099(selectedCount.toString());
    final style = theme.textTheme.titleLarge?.copyWith(
      fontSize: 22,
      fontWeight: FontWeight.w700,
    );
    return Tooltip(
      message: action,
      excludeFromSemantics: true,
      child: Semantics(
        button: true,
        label: action,
        value: countText,
        onTap: onToggle,
        excludeSemantics: true,
        child: InkWell(
          key: const ValueKey<String>('head_select_all'),
          onTap: onToggle,
          borderRadius: BorderRadius.circular(AppRadii.nav),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: _minTouchExtent),
            child: Padding(
              padding: const EdgeInsetsDirectional.symmetric(
                horizontal: AppSpacing.xs,
              ),
              child: LayoutBuilder(
                builder: (BuildContext context, BoxConstraints constraints) {
                  final budget =
                      constraints.maxWidth - _iconExtent - AppSpacing.s;
                  final shown =
                      _fitsAtReadableSize(
                        context,
                        l10n.autoT0099('000'),
                        style,
                        budget: budget,
                      )
                      ? countText
                      : selectedCount.toString();
                  return Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      SelectAllIcon(
                        allSelected: allSelected,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: AppSpacing.s),
                      Flexible(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: AlignmentDirectional.centerStart,
                          child: Text(shown, style: style, maxLines: 1),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// [text] 缩放到 [budget] 宽时是否仍不小于原字号的 [_minTextScale]。
  static bool _fitsAtReadableSize(
    BuildContext context,
    String text,
    TextStyle? style, {
    required double budget,
  }) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width <= 0 || budget >= width * _minTextScale;
  }
}

class _SearchPreview extends StatelessWidget {
  const _SearchPreview({
    super.key,
    required this.height,
    required this.onTap,
    this.hint,
  });

  final double height;
  final VoidCallback onTap;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isLight = colorScheme.brightness == Brightness.light;

    // “控件”为玻璃时与点开后的搜索页输入框同一材质（玻璃底色 + 玻璃描边）。
    // 否则：玻璃顶栏上不透明的卡片色会挖出一块实心色块、遮住后面透出的
    // 内容，改成在玻璃上轻轻压一层前景色，保留描边勾出胶囊轮廓。
    final glassField = AppGlassField.of(context);
    final glassTopBars = HomeChromeScope.glassTopBarsOf(context);
    final barStyle = HomeChromeScope.maybeStyleOf(context);
    final Color fill;
    if (barStyle != null && barStyle.topBarFades) {
      // 顶栏自上而下渐变时，胶囊背后的玻璃会变薄：换上栏自己的颜色、几乎
      // 不透明的底，不然它跟着玻璃一起看不见（见 topBarControlFill）。
      fill = barStyle.topBarControlFill;
    } else if (glassField != null) {
      fill = glassField.fill;
    } else if (glassTopBars) {
      fill = colorScheme.onSurface.withValues(alpha: isLight ? 0.05 : 0.08);
    } else {
      fill = isLight
          ? ExpressiveSurfaces.cardColor(colorScheme)
          : colorScheme.surfaceContainerHigh;
    }
    final glassSide = glassField?.border;

    // 未进入搜索页时展示的“可点击搜索预览条”，采用 Expressive 柔和胶囊风格。
    return Container(
      height: height,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppRadii.nav),
        color: fill,
        border: glassField != null
            ? (glassSide == null ? null : Border.fromBorderSide(glassSide))
            : Border.all(
                color: ExpressiveSurfaces.cardBorderColor(colorScheme),
                width: 0.8,
              ),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(AppRadii.nav),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              children: [
                FaIcon(
                  FontAwesomeIcons.magnifyingGlass,
                  size: 14,
                  color: colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    hint ?? context.l10n.diarySearchPreviewHint,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
