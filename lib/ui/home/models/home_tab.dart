// 首页底栏的 Tab 身份。
//
// 职责：给每个 Tab 一个与位置无关的身份（文案、图标），并按功能管理开关、
// 设置入口位置与用户自定义的排列顺序推出当前可见的 Tab 列表，以及解析应用
// 首页（启动默认落点与返回键归位目标）。待办、日历、探索可在设置 → 功能管理
// 中关闭，设置可改放到日记页的“更多”菜单，顺序也可在导航栏样式 → 行为中
// 自定义，之后各 Tab 的下标都会变，所以首页一律按身份而不是下标判断“当前
// 是哪一页”。

import 'package:flutter/foundation.dart' show listEquals;
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../core/services/app_features.dart';
import '../../../l10n/app_localizations.dart';
import '../../app_surface/models/app_surface_enums.dart';
import 'home_bar_style/home_bar_style_enums.dart';

/// 首页 Tab。默认底栏顺序由 [allHomeTabsInBarOrder] 决定，不依赖声明顺序。
enum HomeTab {
  diaries,
  todos,
  calendar,
  explore,
  settings;

  /// 底栏文案。
  String label(AppLocalizations l10n) => switch (this) {
    HomeTab.diaries => l10n.navDiaries,
    HomeTab.todos => l10n.navTodos,
    HomeTab.calendar => l10n.navCalendar,
    HomeTab.explore => l10n.navExplore,
    HomeTab.settings => l10n.navSettings,
  };

  /// 底栏图标。
  FaIconData get icon => switch (this) {
    HomeTab.diaries => FontAwesomeIcons.solidRectangleList,
    HomeTab.todos => FontAwesomeIcons.solidSquareCheck,
    HomeTab.calendar => FontAwesomeIcons.solidCalendar,
    HomeTab.explore => FontAwesomeIcons.solidCompass,
    HomeTab.settings => FontAwesomeIcons.gear,
  };

  /// iOS 原生底栏使用的 SF Symbol。
  String get iosSymbolName => switch (this) {
    HomeTab.diaries => 'list.bullet.rectangle.fill',
    HomeTab.todos => 'checkmark.square.fill',
    HomeTab.calendar => 'calendar',
    HomeTab.explore => 'safari.fill',
    HomeTab.settings => 'gearshape.fill',
  };

  /// 是否有首页的“新建”FAB（玻璃底栏时为并排按钮）：日记页新建日记，
  /// 待办页新建待办；其余 Tab 没有。
  bool get hasCreateFab => this == HomeTab.diaries || this == HomeTab.todos;

  /// 是否可以设为应用首页（启动默认打开的页面）：设置是配置页，且放到
  /// “更多”菜单时不在导航栏里，不能设为首页。
  bool get canBeInitialTab => this != HomeTab.settings;

  /// 这个 Tab 的背景区域（“背景与材质”里可以单独设置）。
  AppBackgroundArea get backgroundArea => switch (this) {
    HomeTab.diaries => AppBackgroundArea.diaries,
    HomeTab.todos => AppBackgroundArea.todos,
    HomeTab.calendar => AppBackgroundArea.calendar,
    HomeTab.explore => AppBackgroundArea.explore,
    HomeTab.settings => AppBackgroundArea.settings,
  };
}

/// 全部 Tab 都开启时的默认底栏（宽窗口为侧边栏）顺序：日记、待办、日历、
/// 探索、设置。
const List<HomeTab> allHomeTabsInBarOrder = <HomeTab>[
  HomeTab.diaries,
  HomeTab.todos,
  HomeTab.calendar,
  HomeTab.explore,
  HomeTab.settings,
];

/// 把任意 Tab 列表规整为包含全部 [HomeTab] 且无重复的完整顺序：保留 [raw]
/// 中首次出现的相对顺序，缺失项按 [allHomeTabsInBarOrder] 补在末尾。
/// 与默认完全相同时直接返回 [allHomeTabsInBarOrder]。
List<HomeTab> normalizeHomeTabOrder(Iterable<HomeTab>? raw) {
  if (raw == null) {
    return allHomeTabsInBarOrder;
  }
  final result = <HomeTab>[];
  final seen = <HomeTab>{};
  for (final tab in raw) {
    if (seen.add(tab)) {
      result.add(tab);
    }
  }
  for (final tab in allHomeTabsInBarOrder) {
    if (seen.add(tab)) {
      result.add(tab);
    }
  }
  if (listEquals(result, allHomeTabsInBarOrder)) {
    return allHomeTabsInBarOrder;
  }
  return List<HomeTab>.unmodifiable(result);
}

/// 在完整顺序 [fullOrder] 上，把可见列表 [visibleTabs] 里的第 [oldIndex] 项
/// 拖到 [newIndex]（`onReorderItem` 语义：[newIndex] 已扣除被移走的项）。
///
/// 当前未显示的 Tab（在功能管理中关闭，或设置已移至“更多”菜单）留在各自原有
/// 的槽位，避免用户仅调整可见项时丢失已关闭 Tab 的记忆位置。
List<HomeTab> reorderVisibleHomeTabs(
  List<HomeTab> fullOrder,
  List<HomeTab> visibleTabs,
  int oldIndex,
  int newIndex,
) {
  final normalized = normalizeHomeTabOrder(fullOrder);
  if (visibleTabs.length <= 1 ||
      oldIndex < 0 ||
      oldIndex >= visibleTabs.length ||
      newIndex < 0 ||
      newIndex >= visibleTabs.length ||
      oldIndex == newIndex) {
    return normalized;
  }
  final reorderedVisible = List<HomeTab>.of(visibleTabs);
  final moved = reorderedVisible.removeAt(oldIndex);
  reorderedVisible.insert(newIndex, moved);
  final visibleSet = reorderedVisible.toSet();
  var cursor = 0;
  final merged = <HomeTab>[
    for (final tab in normalized)
      if (visibleSet.contains(tab)) reorderedVisible[cursor++] else tab,
  ];
  return normalizeHomeTabOrder(merged);
}

/// 按功能开关、设置入口的位置 [settings] 与排列顺序 [order] 推出可见的 Tab，
/// 即底栏（宽窗口为侧边栏）从左到右（从上到下）的顺序。
///
/// 关闭的 Tab 直接去掉，其余保持在 [order] 中的相对顺序。日记始终可见；设置
/// 在导航栏时始终可见（不能关：它是重新打开功能的入口），放到日记页“更多”
/// 菜单时不在这里。设置不在导航栏、待办日历探索又都关闭时只剩日记一项，首页
/// 不显示底栏（见 `HomePage`）。
List<HomeTab> visibleHomeTabs(
  AppFeatures features, {
  required HomeBarSettingsPlacement settings,
  List<HomeTab> order = allHomeTabsInBarOrder,
}) {
  final normalized = identical(order, allHomeTabsInBarOrder)
      ? allHomeTabsInBarOrder
      : normalizeHomeTabOrder(order);
  return <HomeTab>[
    for (final tab in normalized)
      if (_isVisible(tab, features, settings)) tab,
  ];
}

/// 可选作应用首页的 Tab（按当前可见顺序排列，排除设置）。
List<HomeTab> selectableInitialHomeTabs(List<HomeTab> visibleTabs) => <HomeTab>[
  for (final tab in visibleTabs)
    if (tab.canBeInitialTab) tab,
];

/// 解析当前生效的应用首页：配置项 [configured] 可作首页且处于可见列表
/// [visibleTabs] 中时返回它；否则回退到始终可见的 [HomeTab.diaries]。
HomeTab resolveInitialHomeTab(HomeTab configured, List<HomeTab> visibleTabs) {
  if (configured.canBeInitialTab && visibleTabs.contains(configured)) {
    return configured;
  }
  return HomeTab.diaries;
}

bool _isVisible(
  HomeTab tab,
  AppFeatures features,
  HomeBarSettingsPlacement settings,
) => switch (tab) {
  HomeTab.diaries => true,
  HomeTab.todos => features.todos,
  HomeTab.calendar => features.calendar,
  HomeTab.explore => features.explore,
  HomeTab.settings => settings == HomeBarSettingsPlacement.bar,
};
