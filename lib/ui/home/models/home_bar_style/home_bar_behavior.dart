import 'package:flutter/foundation.dart';

import '../../../diaries/models/style_library/style_json.dart';
import '../home_tab.dart';
import 'home_bar_style_enums.dart';

/// 首页栏的行为：不属于外观，不随内置预设、样式码与“我的样式”改变（套用
/// 一个预设不该顺手改掉滚动时隐藏底栏、导航顺序或应用首页之类的习惯）。与
/// 外观一起存在单键 `homeBarStyleRaw` 的 `behavior` 里，逐字段容错、稀疏
/// 编码。
@immutable
class HomeBarBehavior {
  const HomeBarBehavior({
    this.hideOnScroll = false,
    this.indicatorFollowsSwipe = false,
    this.settingsPlacement = HomeBarSettingsPlacement.bar,
    this.tabOrder = allHomeTabsInBarOrder,
    this.initialTab = HomeTab.diaries,
  });

  static const HomeBarBehavior defaults = HomeBarBehavior();

  factory HomeBarBehavior.fromJson(Object? raw) {
    final json = StyleJson.map(raw);
    if (json == null) {
      return defaults;
    }
    final parsedInitial = StyleJson.enumByName(
      HomeTab.values,
      json['initialTab'],
      defaults.initialTab,
    );
    return HomeBarBehavior(
      hideOnScroll: StyleJson.boolean(
        json['hideOnScroll'],
        defaults.hideOnScroll,
      ),
      indicatorFollowsSwipe: StyleJson.boolean(
        json['indicatorFollowsSwipe'],
        defaults.indicatorFollowsSwipe,
      ),
      settingsPlacement: StyleJson.enumByName(
        HomeBarSettingsPlacement.values,
        json['settingsPlacement'],
        defaults.settingsPlacement,
      ),
      tabOrder: _decodeTabOrder(json['tabOrder']),
      initialTab: parsedInitial.canBeInitialTab
          ? parsedInitial
          : defaults.initialTab,
    );
  }

  static List<HomeTab> _decodeTabOrder(Object? raw) {
    if (raw is! List) {
      return defaults.tabOrder;
    }
    final byName = HomeTab.values.asNameMap();
    final parsed = <HomeTab>[];
    for (final item in raw) {
      if (item is String) {
        final tab = byName[item];
        if (tab != null) {
          parsed.add(tab);
        }
      }
    }
    return normalizeHomeTabOrder(parsed);
  }

  /// 往下滚动内容时收起底栏，往回滚即出现。
  final bool hideOnScroll;

  /// 左右滑动切换 Tab 时，选中指示器跟着手指在两项之间移动（而不是松手后
  /// 才跳到新的一项）。
  final bool indicatorFollowsSwipe;

  /// 设置的入口：默认是导航栏中的“设置”Tab；改放到日记页顶栏的“更多”菜单
  /// 时不占导航栏（#310）。两处不会同时出现。
  final HomeBarSettingsPlacement settingsPlacement;

  /// 全部 Tab 的完整排列顺序（底栏从左到右、宽窗口侧边栏从上到下）；关闭
  /// 的 Tab 仅隐藏，顺序仍保留。
  final List<HomeTab> tabOrder;

  /// 应用首页（启动默认落点与非首页 Tab 按返回键时的归位目标）；对应功能
  /// 关闭时运行时回退到日记页，设置本身保留。
  final HomeTab initialTab;

  /// 设置是不是导航栏里的一个 Tab。
  bool get settingsInBar => settingsPlacement == HomeBarSettingsPlacement.bar;

  /// 当前导航栏顺序是否与默认顺序完全一致。
  bool get isDefaultTabOrder =>
      listEquals(normalizeHomeTabOrder(tabOrder), allHomeTabsInBarOrder);

  bool get isDefault => this == defaults;

  Map<String, Object> toJson() {
    final json = <String, Object>{};
    StyleJson.put(json, 'hideOnScroll', hideOnScroll, defaults.hideOnScroll);
    StyleJson.put(
      json,
      'indicatorFollowsSwipe',
      indicatorFollowsSwipe,
      defaults.indicatorFollowsSwipe,
    );
    StyleJson.putEnum(
      json,
      'settingsPlacement',
      settingsPlacement,
      defaults.settingsPlacement,
    );
    final normalizedOrder = normalizeHomeTabOrder(tabOrder);
    if (!listEquals(normalizedOrder, defaults.tabOrder)) {
      json['tabOrder'] = <String>[for (final tab in normalizedOrder) tab.name];
    }
    final effectiveInitial = initialTab.canBeInitialTab
        ? initialTab
        : defaults.initialTab;
    StyleJson.putEnum(
      json,
      'initialTab',
      effectiveInitial,
      defaults.initialTab,
    );
    return json;
  }

  HomeBarBehavior copyWith({
    bool? hideOnScroll,
    bool? indicatorFollowsSwipe,
    HomeBarSettingsPlacement? settingsPlacement,
    List<HomeTab>? tabOrder,
    HomeTab? initialTab,
  }) {
    final nextInitial = initialTab ?? this.initialTab;
    return HomeBarBehavior(
      hideOnScroll: hideOnScroll ?? this.hideOnScroll,
      indicatorFollowsSwipe:
          indicatorFollowsSwipe ?? this.indicatorFollowsSwipe,
      settingsPlacement: settingsPlacement ?? this.settingsPlacement,
      tabOrder: tabOrder == null
          ? this.tabOrder
          : normalizeHomeTabOrder(tabOrder),
      initialTab: nextInitial.canBeInitialTab
          ? nextInitial
          : defaults.initialTab,
    );
  }

  @override
  bool operator ==(Object other) {
    return other is HomeBarBehavior &&
        other.hideOnScroll == hideOnScroll &&
        other.indicatorFollowsSwipe == indicatorFollowsSwipe &&
        other.settingsPlacement == settingsPlacement &&
        listEquals(other.tabOrder, tabOrder) &&
        other.initialTab == initialTab;
  }

  @override
  int get hashCode => Object.hash(
    hideOnScroll,
    indicatorFollowsSwipe,
    settingsPlacement,
    Object.hashAll(tabOrder),
    initialTab,
  );
}
