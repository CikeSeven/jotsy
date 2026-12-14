import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../../l10n/app_localizations.dart';
import '../../../app_surface/widgets/app_card_surface.dart';
import '../../../app_surface/widgets/app_page_backdrop.dart';
import '../../../home/models/home_bar_style/home_bar_style_enums.dart';
import '../../../home/models/home_tab.dart';
import '../../../widgets/expressive_button_group.dart';
import '../../../widgets/expressive_reorder_proxy.dart';
import '../../../widgets/reorder_handle.dart';
import '../../controllers/home_bar_style_editor_controller.dart';
import '../../providers/app_features_provider.dart';
import '../../widgets/settings_card_group.dart';
import '../../widgets/settings_option_tiles.dart';

/// “行为”标签页：应用首页、导航栏顺序、设置入口位置、下滑收起底栏与指示器
/// 跟随滑动（栏的行为，不随预设与样式码改变，经 `setBehavior` 写入）。
///
/// 整页共用一条 `CustomScrollView`（继承 `SnapPanelScrollScope` 下发的
/// `PrimaryScrollController`），把可拖动排序的导航项作为 `SliverReorderableList`
/// 直接嵌入，不出现嵌套滚动；松手即持久化并刷新上方预览。
class HomeBarStyleBehaviorTab extends ConsumerWidget {
  const HomeBarStyleBehaviorTab({
    super.key,
    required this.controller,
    required this.native,
  });

  final HomeBarStyleEditorController controller;
  final bool native;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final textTheme = theme.textTheme;
    final features = ref.watch(appFeaturesProvider);
    final behavior = controller.behavior;
    final visibleTabs = visibleHomeTabs(
      features,
      settings: behavior.settingsPlacement,
      order: behavior.tabOrder,
    );
    final selectableInitial = selectableInitialHomeTabs(visibleTabs);
    final effectiveInitial = resolveInitialHomeTab(
      behavior.initialTab,
      visibleTabs,
    );
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return CustomScrollView(
      slivers: <Widget>[
        const SliverToBoxAdapter(child: SizedBox(height: 16)),
        SliverToBoxAdapter(
          child: SettingsCardGroup(
            title: l10n.homeBarStyleInitialTab,
            footer: l10n.homeBarStyleInitialTabFooter,
            children: <Widget>[
              if (selectableInitial.length > 1)
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: ExpressiveButtonGroup<HomeTab>(
                    minSegmentWidth: 76,
                    segments: <ButtonSegment<HomeTab>>[
                      for (final tab in selectableInitial)
                        ButtonSegment<HomeTab>(
                          value: tab,
                          label: Text(tab.label(l10n)),
                        ),
                    ],
                    selected: <HomeTab>{effectiveInitial},
                    onSelectionChanged: (Set<HomeTab> value) =>
                        controller.setBehavior(
                          controller.behavior.copyWith(
                            initialTab: value.single,
                          ),
                        ),
                  ),
                )
              else
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 4,
                  ),
                  leading: const _TabIconBadge(
                    tab: HomeTab.diaries,
                    highlighted: true,
                  ),
                  title: Text(HomeTab.diaries.label(l10n)),
                  subtitle: Text(l10n.homeBarStyleInitialTabOnlyDiaries),
                ),
            ],
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(28, 16, 16, 4),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    l10n.homeBarStyleTabOrderGroup,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppPageBackdrop.onBackgroundTextStyle(
                      context,
                      textTheme.titleMedium?.copyWith(
                        fontSize: 16,
                        color: colorScheme.primary,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.1,
                      ),
                    ),
                  ),
                ),
                TextButton.icon(
                  onPressed: behavior.isDefaultTabOrder
                      ? null
                      : () => controller.setBehavior(
                          controller.behavior.copyWith(
                            tabOrder: allHomeTabsInBarOrder,
                          ),
                        ),
                  icon: const FaIcon(
                    FontAwesomeIcons.arrowRotateLeft,
                    size: 13,
                  ),
                  label: Text(l10n.homeBarStyleTabOrderReset),
                ),
              ],
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          sliver: SliverReorderableList(
            itemCount: visibleTabs.length,
            proxyDecorator: cardRowReorderProxyDecorator,
            onReorderStart: (_) => unawaited(HapticFeedback.mediumImpact()),
            onReorderItem: (int oldIndex, int newIndex) {
              final nextOrder = reorderVisibleHomeTabs(
                controller.behavior.tabOrder,
                visibleTabs,
                oldIndex,
                newIndex,
              );
              unawaited(
                controller.setBehavior(
                  controller.behavior.copyWith(tabOrder: nextOrder),
                ),
              );
            },
            itemBuilder: (BuildContext context, int index) {
              final tab = visibleTabs[index];
              final label = tab.label(l10n);
              final isHome = tab == effectiveInitial;
              return Padding(
                key: ValueKey<HomeTab>(tab),
                padding: const EdgeInsets.only(bottom: 8),
                child: AppCardSurface(
                  borderRadius: BorderRadius.circular(16),
                  child: ListTile(
                    contentPadding: const EdgeInsetsDirectional.only(
                      start: 16,
                      end: 4,
                    ),
                    leading: _TabIconBadge(tab: tab, highlighted: isHome),
                    title: Text(label),
                    subtitle: isHome
                        ? Text(l10n.homeBarStyleInitialTabBadge)
                        : null,
                    trailing: ReorderHandle(
                      index: index,
                      enabled: visibleTabs.length > 1,
                      semanticLabel: l10n.homeBarStyleDragHandle(label),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(28, 0, 28, 16),
            child: Text(
              visibleTabs.length > 1
                  ? l10n.homeBarStyleTabOrderFooter
                  : l10n.homeBarStyleTabOrderSingleFooter,
              style: AppPageBackdrop.onBackgroundTextStyle(
                context,
                textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: SettingsCardGroup(
            footer: l10n.homeBarStyleSettingsEntryFooter,
            children: <Widget>[
              SettingsChoiceTile(
                title: l10n.homeBarStyleSettingsEntry,
                child: ExpressiveButtonGroup<HomeBarSettingsPlacement>(
                  minSegmentWidth: 96,
                  segments: <ButtonSegment<HomeBarSettingsPlacement>>[
                    ButtonSegment<HomeBarSettingsPlacement>(
                      value: HomeBarSettingsPlacement.bar,
                      label: Text(l10n.homeBarStyleSettingsInBar),
                    ),
                    ButtonSegment<HomeBarSettingsPlacement>(
                      value: HomeBarSettingsPlacement.moreMenu,
                      label: Text(l10n.homeBarStyleSettingsInMenu),
                    ),
                  ],
                  selected: <HomeBarSettingsPlacement>{
                    behavior.settingsPlacement,
                  },
                  onSelectionChanged: (Set<HomeBarSettingsPlacement> v) =>
                      controller.setBehavior(
                        controller.behavior.copyWith(
                          settingsPlacement: v.single,
                        ),
                      ),
                ),
              ),
            ],
          ),
        ),
        const SliverToBoxAdapter(child: SizedBox(height: 16)),
        SliverToBoxAdapter(
          child: SettingsCardGroup(
            footer: native ? null : l10n.homeBarStyleBehaviorFooter,
            children: <Widget>[
              SettingsSwitchTile(
                title: l10n.homeBarStyleHideOnScroll,
                value: behavior.hideOnScroll,
                onChanged: (bool v) => controller.setBehavior(
                  controller.behavior.copyWith(hideOnScroll: v),
                ),
              ),
              if (!native)
                SettingsSwitchTile(
                  title: l10n.homeBarStyleIndicatorFollows,
                  value: behavior.indicatorFollowsSwipe,
                  onChanged: (bool v) => controller.setBehavior(
                    controller.behavior.copyWith(indicatorFollowsSwipe: v),
                  ),
                ),
            ],
          ),
        ),
        SliverToBoxAdapter(child: SizedBox(height: 24 + bottomInset)),
      ],
    );
  }
}

class _TabIconBadge extends StatelessWidget {
  const _TabIconBadge({required this.tab, required this.highlighted});

  final HomeTab tab;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: 32,
      height: 32,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: highlighted
            ? scheme.primaryContainer
            : scheme.secondaryContainer,
        borderRadius: BorderRadius.circular(10),
      ),
      child: FaIcon(
        tab.icon,
        size: 14,
        color: highlighted
            ? scheme.onPrimaryContainer
            : scheme.onSecondaryContainer,
      ),
    );
  }
}
