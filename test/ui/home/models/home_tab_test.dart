import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/services/app_features.dart';
import 'package:node_diary/ui/home/models/home_bar_style/home_bar_style_enums.dart';
import 'package:node_diary/ui/home/models/home_tab.dart';

const _bar = HomeBarSettingsPlacement.bar;
const _menu = HomeBarSettingsPlacement.moreMenu;

void main() {
  group('visibleHomeTabs keeps a fixed order', () {
    test('all five tabs read diaries, to-dos, calendar, explore, settings', () {
      expect(
        visibleHomeTabs(const AppFeatures(todos: true), settings: _bar),
        <HomeTab>[
          HomeTab.diaries,
          HomeTab.todos,
          HomeTab.calendar,
          HomeTab.explore,
          HomeTab.settings,
        ],
      );
    });

    test('the default four tabs drop to-dos without moving the rest', () {
      expect(visibleHomeTabs(const AppFeatures(), settings: _bar), <HomeTab>[
        HomeTab.diaries,
        HomeTab.calendar,
        HomeTab.explore,
        HomeTab.settings,
      ]);
    });

    test('turning a tab off removes it and keeps diaries first and settings '
        'last', () {
      expect(
        visibleHomeTabs(
          const AppFeatures(todos: true, explore: false),
          settings: _bar,
        ),
        <HomeTab>[
          HomeTab.diaries,
          HomeTab.todos,
          HomeTab.calendar,
          HomeTab.settings,
        ],
      );
      expect(
        visibleHomeTabs(
          const AppFeatures(todos: true, calendar: false),
          settings: _bar,
        ),
        <HomeTab>[
          HomeTab.diaries,
          HomeTab.todos,
          HomeTab.explore,
          HomeTab.settings,
        ],
      );
      expect(
        visibleHomeTabs(const AppFeatures(explore: false), settings: _bar),
        <HomeTab>[HomeTab.diaries, HomeTab.calendar, HomeTab.settings],
      );
    });

    test('with every switchable tab off diaries and settings remain', () {
      expect(
        visibleHomeTabs(
          const AppFeatures(calendar: false, explore: false),
          settings: _bar,
        ),
        <HomeTab>[HomeTab.diaries, HomeTab.settings],
      );
    });

    test('settings in the more menu leaves the bar', () {
      expect(visibleHomeTabs(const AppFeatures(), settings: _menu), <HomeTab>[
        HomeTab.diaries,
        HomeTab.calendar,
        HomeTab.explore,
      ]);
      // 设置在菜单里、其余都关：只剩日记（首页不画底栏）。
      expect(
        visibleHomeTabs(
          const AppFeatures(calendar: false, explore: false),
          settings: _menu,
        ),
        <HomeTab>[HomeTab.diaries],
      );
    });

    test('the settings preview uses the five-tab order', () {
      expect(
        allHomeTabsInBarOrder,
        visibleHomeTabs(const AppFeatures(todos: true), settings: _bar),
      );
    });
  });

  group('custom navigation bar order and initial tab', () {
    test('normalizeHomeTabOrder deduplicates and appends missing tabs', () {
      expect(normalizeHomeTabOrder(null), same(allHomeTabsInBarOrder));
      expect(
        normalizeHomeTabOrder(allHomeTabsInBarOrder),
        same(allHomeTabsInBarOrder),
      );
      expect(
        normalizeHomeTabOrder(const <HomeTab>[
          HomeTab.calendar,
          HomeTab.calendar,
          HomeTab.explore,
        ]),
        <HomeTab>[
          HomeTab.calendar,
          HomeTab.explore,
          HomeTab.diaries,
          HomeTab.todos,
          HomeTab.settings,
        ],
      );
    });

    test(
      'visibleHomeTabs follows custom order and normalizes partial lists',
      () {
        const customOrder = <HomeTab>[
          HomeTab.calendar,
          HomeTab.settings,
          HomeTab.todos,
          HomeTab.explore,
          HomeTab.diaries,
        ];
        expect(
          visibleHomeTabs(
            const AppFeatures(todos: true),
            settings: _bar,
            order: customOrder,
          ),
          customOrder,
        );
        expect(
          visibleHomeTabs(
            const AppFeatures(),
            settings: _bar,
            order: customOrder,
          ),
          <HomeTab>[
            HomeTab.calendar,
            HomeTab.settings,
            HomeTab.explore,
            HomeTab.diaries,
          ],
        );
        expect(
          visibleHomeTabs(
            const AppFeatures(),
            settings: _menu,
            order: const <HomeTab>[HomeTab.explore],
          ),
          <HomeTab>[HomeTab.explore, HomeTab.diaries, HomeTab.calendar],
        );
      },
    );

    test('reorderVisibleHomeTabs moves visible items while preserving hidden '
        'slots', () {
      // 待办关闭（位于下标 1）：拖动日历到日记之前，待办保持在下标 1。
      final visible = visibleHomeTabs(const AppFeatures(), settings: _bar);
      final moved = reorderVisibleHomeTabs(
        allHomeTabsInBarOrder,
        visible,
        1,
        0,
      );
      expect(moved, <HomeTab>[
        HomeTab.calendar,
        HomeTab.todos,
        HomeTab.diaries,
        HomeTab.explore,
        HomeTab.settings,
      ]);
      // 拖回原位应精确还原默认顺序。
      final restored = reorderVisibleHomeTabs(
        moved,
        visibleHomeTabs(const AppFeatures(), settings: _bar, order: moved),
        0,
        1,
      );
      expect(restored, allHomeTabsInBarOrder);

      // 越界或无变动返回规整后的原顺序。
      expect(reorderVisibleHomeTabs(moved, visible, -1, 0), moved);
      expect(reorderVisibleHomeTabs(moved, visible, 1, 1), moved);
      expect(
        reorderVisibleHomeTabs(moved, const <HomeTab>[HomeTab.diaries], 0, 0),
        moved,
      );
    });

    test(
      'selectableInitialHomeTabs excludes settings and resolveInitialHomeTab '
      'falls back to diaries',
      () {
        const customVisible = <HomeTab>[
          HomeTab.settings,
          HomeTab.calendar,
          HomeTab.explore,
          HomeTab.diaries,
        ];
        expect(selectableInitialHomeTabs(customVisible), <HomeTab>[
          HomeTab.calendar,
          HomeTab.explore,
          HomeTab.diaries,
        ]);
        expect(
          resolveInitialHomeTab(HomeTab.calendar, customVisible),
          HomeTab.calendar,
        );
        expect(
          resolveInitialHomeTab(HomeTab.todos, customVisible),
          HomeTab.diaries,
        );
        expect(
          resolveInitialHomeTab(HomeTab.settings, customVisible),
          HomeTab.diaries,
        );
      },
    );
  });
}
