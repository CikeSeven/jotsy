import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../core/database/app_database.dart';
import '../../notebooks/viewmodels/notebook_labels.dart';
import '../../widgets/expressive_menu/expressive_menu.dart';
import '../../widgets/floating_top_bar/floating_island_button.dart';
import '../../widgets/page_header.dart';
import 'diary_head_section.dart';

/// 首页顶栏“更多”菜单需要的当前值与回调，由页面控制器组装。
@immutable
class DiaryViewMenuOptions {
  const DiaryViewMenuOptions({
    required this.onOpenArchived,
    required this.sortMode,
    required this.layoutMode,
    required this.onSortModeChanged,
    required this.onLayoutModeChanged,
    required this.onOpenCardStyle,
    this.notebookSort,
    this.allowBookOrder = false,
    this.onNotebookSortChanged,
    this.onOpenSettings,
  });

  /// 打开归档日记页。
  final VoidCallback onOpenArchived;

  final DiarySortMode sortMode;
  final DiaryLayoutMode layoutMode;
  final ValueChanged<DiarySortMode> onSortModeChanged;
  final ValueChanged<DiaryLayoutMode> onLayoutModeChanged;

  /// 进入卡片样式页（预览并编辑当前所用的布局）。
  final VoidCallback onOpenCardStyle;

  /// 在日记本里时为本子当前的排序：“排序方式”换成日记本排序，经
  /// [onNotebookSortChanged] 写回本子；null 为全部日记（全局排序偏好）。
  final NotebookSort? notebookSort;

  /// 本子排序是否提供“书序”（只有普通日记本有）。
  final bool allowBookOrder;
  final ValueChanged<NotebookSort>? onNotebookSortChanged;

  /// 切到设置 Tab；null 时不显示“设置”。
  final VoidCallback? onOpenSettings;
}

/// 首页顶栏的“更多”（⋮）：弹出菜单，分三组——
/// - 归档日记：跳转页面（原先是顶栏上的图标按钮，收进来让搜索条更宽；草稿箱
///   常用、要看份数角标，留在顶栏，见 DiaryHeadSection）；
/// - 排序方式 ›、显示布局 ›：从所在那一行展开二级菜单（miuix 的级联变形）；
/// - 设置：切到首页的设置 Tab（与点底栏的设置相同）。
///
/// 二级菜单里的单选项点了不关菜单：排序依据与方向常常要连着调，列表在菜单
/// 后方淡出、换序、淡入，效果看得见；点外部或返回关闭。Flutter 选中态由二级菜单页
/// 自己维护（初值取展开时的页面状态）：二级菜单的内容在展开时取定、不随页面
/// 重建刷新，打开期间排序与布局只能经由这个菜单修改，本地状态不会与页面分叉。
/// 归档日记、“卡片样式”“设置”是跳转，点按先关菜单。
class DiaryViewOptionsMenuButton extends StatelessWidget {
  const DiaryViewOptionsMenuButton({
    super.key,
    required this.options,
    this.leadingActions = const [],
  });

  final DiaryViewMenuOptions options;
  final List<FloatingIslandButton> leadingActions;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    const icon = FaIcon(FontAwesomeIcons.ellipsisVertical, size: 18);
    // 将完整的子菜单交给同一个 UIButton。UIKit 连续更新选中项，展开时
    // 不再搬动平台视图，也不会在后方重画一层实色主菜单和黑色遮罩。
    return HomeHeaderActions(
      buttons: (native) => [
        ...leadingActions,
        FloatingIslandButton.menu(
          id: 'diaryViewOptions',
          tooltip: l10n.autoT0125,
          icon: icon,
          items: _items(context, native: native),
        ),
      ],
    );
  }

  List<Widget> _items(BuildContext context, {required bool native}) {
    final l10n = context.l10n;
    return <Widget>[
      ExpressiveMenuItem(
        leadingIcon: const FaIcon(FontAwesomeIcons.boxArchive),
        onPressed: options.onOpenArchived,
        child: Text(l10n.autoT0100),
      ),
      const ExpressiveMenuDivider(),
      ExpressiveSubmenuItem(
        leadingIcon: const FaIcon(FontAwesomeIcons.arrowDownWideShort),
        menuChildren: native
            ? _sortItems(
                context,
                options,
                options.sortMode,
                options.notebookSort,
                options.onSortModeChanged,
                options.onNotebookSortChanged,
                native: true,
              )
            : <Widget>[_SortMenuPage(options: options)],
        child: Text(l10n.autoT0141),
      ),
      ExpressiveSubmenuItem(
        leadingIcon: const FaIcon(FontAwesomeIcons.tableCellsLarge),
        menuChildren: native
            ? _layoutItems(
                context,
                options,
                options.layoutMode,
                options.onLayoutModeChanged,
              )
            : <Widget>[_LayoutMenuPage(options: options)],
        child: Text(l10n.autoT0145),
      ),
      if (options.onOpenSettings case final openSettings?) ...<Widget>[
        const ExpressiveMenuDivider(),
        ExpressiveMenuItem(
          leadingIcon: const FaIcon(FontAwesomeIcons.gear),
          onPressed: openSettings,
          child: Text(l10n.navSettings),
        ),
      ],
    ];
  }
}

/// “排序方式”二级菜单：全部日记为排序依据 + 方向两组；在日记本里为本子的
/// 排序（智能日记本没有“书序”）。
///
/// 方向不写“正序 / 倒序”：它对时间字段有歧义，直接写出当前依据下的实际效果
/// （如“最近更新的在前”），随依据切换。
class _SortMenuPage extends StatefulWidget {
  const _SortMenuPage({required this.options});

  final DiaryViewMenuOptions options;

  @override
  State<_SortMenuPage> createState() => _SortMenuPageState();
}

class _SortMenuPageState extends State<_SortMenuPage> {
  late DiarySortMode _sortMode = widget.options.sortMode;
  late NotebookSort? _notebookSort = widget.options.notebookSort;

  void _selectSortMode(DiarySortMode mode) {
    if (mode == _sortMode) return;
    setState(() => _sortMode = mode);
    widget.options.onSortModeChanged(mode);
  }

  void _selectNotebookSort(NotebookSort sort) {
    if (sort == _notebookSort) return;
    setState(() => _notebookSort = sort);
    widget.options.onNotebookSortChanged?.call(sort);
  }

  @override
  Widget build(BuildContext context) => ListBody(
    children: _sortItems(
      context,
      widget.options,
      _sortMode,
      _notebookSort,
      _selectSortMode,
      _selectNotebookSort,
      native: false,
    ),
  );
}

List<Widget> _sortItems(
  BuildContext context,
  DiaryViewMenuOptions options,
  DiarySortMode sortMode,
  NotebookSort? notebookSort,
  ValueChanged<DiarySortMode> selectSortMode,
  ValueChanged<NotebookSort>? selectNotebookSort, {
  required bool native,
}) {
  final l10n = context.l10n;
  final theme = Theme.of(context);
  final isTimeline = options.layoutMode == DiaryLayoutMode.timeline;
  return notebookSort != null
      ? <Widget>[
          for (final sort in NotebookSort.values)
            if (sort != NotebookSort.book || options.allowBookOrder)
              ExpressiveMenuItem(
                closeOnActivate: false,
                selected: notebookSort == sort,
                onPressed: () => selectNotebookSort?.call(sort),
                child: Text(notebookSortLabel(l10n, sort)),
              ),
        ]
      : <Widget>[
          if (isTimeline) ...<Widget>[
            if (native)
              ExpressiveMenuItem(
                onPressed: null,
                child: Text(l10n.diaryTimelineSortNotice),
              )
            else
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
                child: Text(
                  l10n.diaryTimelineSortNotice,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            const ExpressiveMenuDivider(),
          ],
          for (final field in DiarySortField.values)
            if (!isTimeline || field != DiarySortField.title)
              ExpressiveMenuItem(
                closeOnActivate: false,
                selected: sortMode.field == field,
                // 换排序依据时保留当前方向。
                onPressed: () => selectSortMode(sortMode.withField(field)),
                child: Text(_sortFieldLabel(l10n, field)),
              ),
          const ExpressiveMenuDivider(),
          for (final direction in const <DiarySortDirection>[
            DiarySortDirection.descending,
            DiarySortDirection.ascending,
          ])
            ExpressiveMenuItem(
              closeOnActivate: false,
              selected: sortMode.direction == direction,
              onPressed: () =>
                  selectSortMode(sortMode.withDirection(direction)),
              child: Text(
                _sortEffectLabel(
                  l10n,
                  (isTimeline && sortMode.field == DiarySortField.title
                          ? DiarySortMode.createdDesc
                          : sortMode)
                      .withDirection(direction),
                ),
              ),
            ),
        ];
}

/// “显示布局”二级菜单：列表 / 瀑布流，分隔线下是卡片样式页入口。
class _LayoutMenuPage extends StatefulWidget {
  const _LayoutMenuPage({required this.options});

  final DiaryViewMenuOptions options;

  @override
  State<_LayoutMenuPage> createState() => _LayoutMenuPageState();
}

class _LayoutMenuPageState extends State<_LayoutMenuPage> {
  late DiaryLayoutMode _layoutMode = widget.options.layoutMode;

  void _select(DiaryLayoutMode mode) {
    if (mode == _layoutMode) return;
    setState(() => _layoutMode = mode);
    widget.options.onLayoutModeChanged(mode);
  }

  @override
  Widget build(BuildContext context) => ListBody(
    children: _layoutItems(context, widget.options, _layoutMode, _select),
  );
}

List<Widget> _layoutItems(
  BuildContext context,
  DiaryViewMenuOptions options,
  DiaryLayoutMode layoutMode,
  ValueChanged<DiaryLayoutMode> select,
) {
  final l10n = context.l10n;
  return <Widget>[
    ExpressiveMenuItem(
      closeOnActivate: false,
      leadingIcon: const FaIcon(FontAwesomeIcons.list),
      selected: layoutMode == DiaryLayoutMode.list,
      onPressed: () => select(DiaryLayoutMode.list),
      child: Text(l10n.autoT0146),
    ),
    ExpressiveMenuItem(
      closeOnActivate: false,
      leadingIcon: const FaIcon(FontAwesomeIcons.tableColumns),
      selected: layoutMode == DiaryLayoutMode.waterfall,
      onPressed: () => select(DiaryLayoutMode.waterfall),
      child: Text(l10n.autoT0147),
    ),
    ExpressiveMenuItem(
      closeOnActivate: false,
      leadingIcon: const FaIcon(FontAwesomeIcons.timeline),
      selected: layoutMode == DiaryLayoutMode.timeline,
      onPressed: () => select(DiaryLayoutMode.timeline),
      child: Text(l10n.diaryLayoutTimeline),
    ),
    const ExpressiveMenuDivider(),
    ExpressiveMenuItem(
      leadingIcon: const FaIcon(FontAwesomeIcons.palette),
      onPressed: options.onOpenCardStyle,
      child: Text(l10n.diaryCardStyleSheetSection),
    ),
  ];
}

String _sortFieldLabel(AppLocalizations l10n, DiarySortField field) {
  return switch (field) {
    DiarySortField.updatedAt => l10n.diarySortFieldUpdated,
    DiarySortField.createdAt => l10n.diarySortFieldPublished,
    DiarySortField.title => l10n.diarySortFieldTitle,
  };
}

/// 一种排序组合的实际效果，用作方向选项的文字。
String _sortEffectLabel(AppLocalizations l10n, DiarySortMode mode) {
  return switch (mode) {
    DiarySortMode.updatedDesc => l10n.diarySortHintUpdatedDesc,
    DiarySortMode.updatedAsc => l10n.diarySortHintUpdatedAsc,
    DiarySortMode.createdDesc => l10n.diarySortHintPublishedDesc,
    DiarySortMode.createdAsc => l10n.diarySortHintPublishedAsc,
    DiarySortMode.titleAsc => l10n.diarySortHintTitleAsc,
    DiarySortMode.titleDesc => l10n.diarySortHintTitleDesc,
  };
}
