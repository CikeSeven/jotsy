import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/app/node_diary_app.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/services/app_service.dart';
import 'package:node_diary/core/services/onboarding_preferences.dart';
import 'package:node_diary/core/services/settings_service.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/calendar/pages/calendar_page.dart';
import 'package:node_diary/ui/diaries/pages/diaries_page.dart';
import 'package:node_diary/ui/diaries/widgets/diary_card/diary_card.dart';
import 'package:node_diary/ui/explore/pages/explore_page.dart';
import 'package:node_diary/ui/home/pages/home_page.dart';
import 'package:node_diary/ui/home/models/home_bar_style/home_bar_style_enums.dart';
import 'package:node_diary/ui/home/models/home_bar_style/home_bar_settings.dart';
import 'package:node_diary/ui/home/models/home_bar_style/home_bar_behavior.dart';
import 'package:node_diary/ui/home/models/home_tab.dart';
import 'package:node_diary/ui/home/widgets/home_bar/home_floating_bar.dart';
import 'package:node_diary/ui/home/widgets/home_tab_depth.dart';
import 'package:node_diary/ui/home_widgets/providers/home_widget_providers.dart';
import 'package:node_diary/ui/settings/pages/settings_page.dart';
import 'package:node_diary/ui/widgets/expressive_menu/expressive_menu_item.dart';
import 'package:node_diary/ui/todos/pages/todos_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/fake_home_widget_gateway.dart';

/// 挂载完整应用并停在首页；[appFeaturesRaw] 为功能管理开关的设置原文
/// （null 即全部开启）。返回真实的 [SettingsService]，测试可在运行中改开关。
Future<SettingsService> _pumpHome(
  WidgetTester tester, {
  int diaryCount = 0,
  String? appFeaturesRaw,
  FakeHomeWidgetGateway? widgetGateway,
  HomeBarSettingsPlacement settingsPlacement = HomeBarSettingsPlacement.bar,
  HomeBarBehavior? behavior,
}) async {
  tester.view.physicalSize = const Size(400, 860);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final resolvedBehavior =
      behavior ?? HomeBarBehavior(settingsPlacement: settingsPlacement);
  SharedPreferences.setMockInitialValues(<String, Object>{
    SettingsService.onboardingKey: OnboardingPreferences.completedCurrent
        .encode(),
    'app.settings.app_features': ?appFeaturesRaw,
    'app.settings.home_bar_style': ?(resolvedBehavior.isDefault
        ? null
        : HomeBarSettings(behavior: resolvedBehavior).encode()),
  });
  final database = AppDatabase.forTesting(NativeDatabase.memory());
  addTearDown(database.close);
  final settings = await SettingsService.create();
  await tester.runAsync(() async {
    for (var i = 0; i < diaryCount; i++) {
      await database.createDiary(
        title: 'Diary $i',
        contentDocJson: '[{"insert":"content $i\\n"}]',
        contentText: 'content $i',
        metadataJson: '{}',
      );
    }
  });
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(database),
        if (widgetGateway != null)
          homeWidgetLaunchGatewayProvider.overrideWithValue(widgetGateway),
        settingsServiceProvider.overrideWith((ref) async => settings),
      ],
      child: const NodeDiaryApp(),
    ),
  );
  await tester.pump(const Duration(milliseconds: 1500));
  await tester.pumpAndSettle();
  return settings;
}

/// 只改设置入口位置的导航栏设置；默认（导航栏）不写键。
String? _placementRaw(HomeBarSettingsPlacement placement) =>
    placement == HomeBarSettingsPlacement.bar
    ? null
    : HomeBarSettings(
        behavior: HomeBarBehavior(settingsPlacement: placement),
      ).encode();

/// 日记页“更多”菜单里的“设置”一项。
Finder _menuSettings(AppLocalizations l10n) => find.descendant(
  of: find.byType(ExpressiveMenuItem),
  matching: find.text(l10n.navSettings),
);

/// 底栏当前的各项文案（按顺序）。
List<String> _navLabels(WidgetTester tester) => tester
    .widget<HomeFloatingBar>(find.byType(HomeFloatingBar))
    .items
    .map((item) => item.label)
    .toList();

/// 底栏高亮项的文案。
String _selectedNavLabel(WidgetTester tester) {
  final nav = tester.widget<HomeFloatingBar>(find.byType(HomeFloatingBar));
  return nav.items[nav.selectedIndex].label;
}

Finder _navItem(String label) => find.descendant(
  of: find.byType(HomeFloatingBar),
  matching: find.text(label),
);

double _homePage(WidgetTester tester) => tester
    .widget<PageView>(
      find
          .descendant(
            of: find.byType(HomePage),
            matching: find.byType(PageView),
          )
          .first,
    )
    .controller!
    .page!;

/// [page] 所在的 Tab 此刻是否露在屏幕上（可见区间里的页才开着 HeroMode；
/// TickerMode 在按快照切页的途中会暂停，不能用来判断）；还没构建过的页
/// 同样算不可见。
bool _tabShown(WidgetTester tester, Type page) {
  final finder = find.byType(page, skipOffstage: false);
  if (finder.evaluate().isEmpty) return false;
  return tester
      .widget<HeroMode>(
        find
            .ancestor(
              of: finder,
              matching: find.byType(HeroMode, skipOffstage: false),
            )
            .first,
      )
      .enabled;
}

bool _tickersEnabled(WidgetTester tester, Type page) => TickerMode.valuesOf(
  tester.element(find.byType(page, skipOffstage: false)),
).enabled;

/// 日记页主列表。切到其他 Tab 后日记页仍被保活，只是不在可见视口里。
Finder _diariesList() => find
    .descendant(
      of: find.byType(DiariesPage, skipOffstage: false),
      matching: find.byType(Scrollable, skipOffstage: false),
    )
    .first;

ScrollPosition _diariesListPosition(WidgetTester tester) =>
    tester.state<ScrollableState>(_diariesList()).position;

Future<void> _unmount(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(Duration.zero);
}

/// 全局“新建”FAB 是否可见且可点（显隐由外层 AnimatedOpacity 与
/// IgnorePointer 决定，FAB 本身一直挂在树上）。
bool _createFabShown(WidgetTester tester) {
  final fab = find.byType(FloatingActionButton);
  final opacity = tester.widget<AnimatedOpacity>(
    find.ancestor(of: fab, matching: find.byType(AnimatedOpacity)).first,
  );
  final pointer = tester.widget<IgnorePointer>(
    find.ancestor(of: fab, matching: find.byType(IgnorePointer)).first,
  );
  return opacity.opacity == 1 && !pointer.ignoring;
}

void main() {
  testWidgets(
    'a WidgetKit launch received before the home page opens selects to-dos once',
    (tester) async {
      final gateway = FakeHomeWidgetGateway()
        ..launchUri = Uri.parse('jotsy-widget://open/todos?homeWidget=1');
      await _pumpHome(
        tester,
        appFeaturesRaw: '{"todos":true}',
        widgetGateway: gateway,
      );
      expect(_tabShown(tester, TodosPage), isTrue);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(HomePage)),
        listen: false,
      );
      expect(container.read(homeWidgetLaunchRequestProvider), isNull);
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );

  testWidgets('the create FAB belongs to the diaries tab only', (tester) async {
    await _pumpHome(tester);
    final l10n = tester.element(find.byType(HomePage)).l10n;
    expect(_createFabShown(tester), isTrue);

    // 日历页在长按日期的菜单里新建，不再显示全局 FAB。
    // 默认三个 Tab 为 日记(0) · 日历(1) · 探索(2)，启动落在日记。
    expect(_homePage(tester), 0);
    await tester.tap(find.text(l10n.navCalendar));
    await tester.pumpAndSettle();
    expect(_homePage(tester), 1);
    expect(_createFabShown(tester), isFalse);

    await tester.tap(find.text(l10n.navDiaries));
    await tester.pumpAndSettle();
    expect(_createFabShown(tester), isTrue);
    await _unmount(tester);
  });

  testWidgets('jumping across tabs never shows the tabs in between', (
    tester,
  ) async {
    await _pumpHome(tester, appFeaturesRaw: '{"todos":true}');
    final l10n = tester.element(find.byType(HomePage)).l10n;
    // 日记 · 待办 · 日历 · 探索，启动在日记(0)。
    expect(_homePage(tester), 0);

    await tester.tap(_navItem(l10n.navExplore));
    await tester.pump();
    var sawMotion = false;
    for (var frame = 0; frame < 30; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
      // 日记(0) -> 探索(3)：探索临时排到日记隔壁，只滑一页，待办(1)与
      // 日历(2)一帧都不露出来。
      expect(_tabShown(tester, TodosPage), isFalse, reason: '$frame');
      expect(_tabShown(tester, CalendarPage), isFalse, reason: '$frame');
      final page = _homePage(tester);
      if (page > 0 && page < 1) {
        sawMotion = true;
        expect(_tabShown(tester, DiariesPage), isTrue, reason: '$frame');
        expect(_tabShown(tester, ExplorePage), isTrue, reason: '$frame');
      }
    }
    // 是滑过去的，不是跳过去的。
    expect(sawMotion, isTrue);
    await tester.pumpAndSettle();
    // 停稳后换回底栏顺序。
    expect(_homePage(tester), 3);
    expect(_selectedNavLabel(tester), l10n.navExplore);
    expect(find.byType(ExplorePage), findsOneWidget);

    // 换回底栏顺序后，往右滑一页是日历。
    await tester.drag(find.byType(ExplorePage), const Offset(300, 0));
    await tester.pumpAndSettle();
    expect(_homePage(tester), 2);
    expect(_selectedNavLabel(tester), l10n.navCalendar);
    expect(tester.takeException(), isNull);
    await _unmount(tester);
  });

  testWidgets('tapping another tab mid-switch redirects without stopping', (
    tester,
  ) async {
    await _pumpHome(tester, appFeaturesRaw: '{"todos":true}');
    final l10n = tester.element(find.byType(HomePage)).l10n;
    // 日记 · 待办 · 日历 · 探索，启动在日记(0)。
    await tester.tap(_navItem(l10n.navTodos));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 64));
    final before = _homePage(tester);
    expect(before, inExclusiveRange(0, 1));

    // 还没到待办就改点日历：同向带着速度继续走，不倒退、不停顿。
    await tester.tap(_navItem(l10n.navCalendar));
    await tester.pump();
    var previous = before;
    for (var frame = 0; frame < 12; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
      final page = _homePage(tester);
      expect(page, greaterThanOrEqualTo(previous), reason: '$frame');
      previous = page;
    }
    await tester.pumpAndSettle();
    expect(_homePage(tester), 2);
    expect(_selectedNavLabel(tester), l10n.navCalendar);
    expect(find.byType(CalendarPage), findsOneWidget);
    await _unmount(tester);
  });

  testWidgets('a finger can catch the page mid-switch', (tester) async {
    await _pumpHome(tester);
    final l10n = tester.element(find.byType(HomePage)).l10n;
    // 日记(0) · 日历(1) · 探索(2)：点日历后立刻用手指把页面拖回日记。
    await tester.tap(_navItem(l10n.navCalendar));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 48));
    expect(_homePage(tester), inExclusiveRange(0, 1));

    final gesture = await tester.startGesture(const Offset(200, 400));
    await tester.pump();
    final caught = _homePage(tester);
    // 按下即停住，不再被弹簧拉走。
    await tester.pump(const Duration(milliseconds: 48));
    expect(_homePage(tester), caught);
    // 往回拖一小段、停稳再松手（没有甩动速度），按位置吸附回日记。
    await gesture.moveBy(const Offset(30, 0));
    await tester.pump(const Duration(milliseconds: 16));
    await gesture.moveBy(const Offset(30, 0));
    await tester.pump(const Duration(milliseconds: 200));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(_homePage(tester), 0);
    expect(_selectedNavLabel(tester), l10n.navDiaries);
    expect(tester.takeException(), isNull);
    await _unmount(tester);
  });

  testWidgets('reduce motion switches tabs without animating', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await _pumpHome(tester);
    final l10n = tester.element(find.byType(HomePage)).l10n;

    await tester.tap(_navItem(l10n.navExplore));
    await tester.pump();
    expect(_homePage(tester), 2);
    await tester.pumpAndSettle();
    await _unmount(tester);
  });

  testWidgets('settings defaults to the last tab and leaves the diaries more '
      'menu', (tester) async {
    await _pumpHome(tester);
    final l10n = tester.element(find.byType(HomePage)).l10n;

    expect(_navLabels(tester), <String>[
      l10n.navDiaries,
      l10n.navCalendar,
      l10n.navExplore,
      l10n.navSettings,
    ]);
    // 设置在导航栏时，日记页“更多”菜单里不再列它。
    await tester.tap(find.byTooltip(l10n.autoT0125));
    await tester.pumpAndSettle();
    expect(find.byType(ExpressiveMenuItem), findsWidgets);
    expect(_menuSettings(l10n), findsNothing);
    await tester.tapAt(const Offset(200, 500));
    await tester.pumpAndSettle();

    await tester.tap(_navItem(l10n.navSettings));
    await tester.pumpAndSettle();
    expect(_homePage(tester), 3);
    expect(_selectedNavLabel(tester), l10n.navSettings);
    expect(find.byType(SettingsPage), findsOneWidget);

    // 返回键先回到日记页，而不是退出应用。
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(_homePage(tester), 0);
    expect(_selectedNavLabel(tester), l10n.navDiaries);
    expect(tester.takeException(), isNull);
    await _unmount(tester);
  });

  testWidgets(
    'settings in the more menu opens a pushed page instead of a tab',
    (tester) async {
      await _pumpHome(
        tester,
        settingsPlacement: HomeBarSettingsPlacement.moreMenu,
      );
      final l10n = tester.element(find.byType(HomePage)).l10n;

      expect(_navLabels(tester), <String>[
        l10n.navDiaries,
        l10n.navCalendar,
        l10n.navExplore,
      ]);
      expect(find.byType(SettingsPage, skipOffstage: false), findsNothing);

      await tester.tap(find.byTooltip(l10n.autoT0125));
      await tester.pumpAndSettle();
      await tester.tap(_menuSettings(l10n));
      // 菜单项的 onPressed 在点按后的下一帧才执行，推入页面再晚一帧。
      await tester.pump();
      await tester.pumpAndSettle();

      // 推入的二级页：标准顶栏带返回按钮，盖住首页与底栏。
      expect(find.byType(SettingsRoutePage), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(SettingsRoutePage),
          matching: find.byTooltip(l10n.commonBack),
        ),
        findsOneWidget,
      );
      expect(_navItem(l10n.navDiaries), findsNothing);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(SettingsRoutePage), findsNothing);
      expect(_homePage(tester), 0);
      expect(_selectedNavLabel(tester), l10n.navDiaries);
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    },
  );

  testWidgets('moving settings to the menu while on its tab lands on diaries', (
    tester,
  ) async {
    final settings = await _pumpHome(tester);
    final l10n = tester.element(find.byType(HomePage)).l10n;
    await tester.tap(_navItem(l10n.navSettings));
    await tester.pumpAndSettle();
    expect(find.byType(SettingsPage), findsOneWidget);

    unawaited(
      settings.setHomeBarStyleRaw(
        _placementRaw(HomeBarSettingsPlacement.moreMenu),
      ),
    );
    await tester.pumpAndSettle();
    // 设置 Tab 没了：按“当前 Tab 被关闭”回到日记，菜单里多出“设置”。
    expect(_navLabels(tester), <String>[
      l10n.navDiaries,
      l10n.navCalendar,
      l10n.navExplore,
    ]);
    expect(_selectedNavLabel(tester), l10n.navDiaries);
    expect(find.byType(SettingsPage, skipOffstage: false), findsNothing);
    await tester.tap(find.byTooltip(l10n.autoT0125));
    await tester.pumpAndSettle();
    expect(_menuSettings(l10n), findsOneWidget);
    await tester.tapAt(const Offset(200, 500));
    await tester.pumpAndSettle();

    // 改回导航栏：设置回到末尾，菜单里又没有了。
    unawaited(settings.setHomeBarStyleRaw(null));
    await tester.pumpAndSettle();
    expect(_navLabels(tester).last, l10n.navSettings);
    await tester.tap(find.byTooltip(l10n.autoT0125));
    await tester.pumpAndSettle();
    expect(_menuSettings(l10n), findsNothing);
    await tester.tapAt(const Offset(200, 500));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await _unmount(tester);
  });

  testWidgets('tapping the current tab scrolls its list back to the top', (
    tester,
  ) async {
    await _pumpHome(tester, diaryCount: 18);
    final l10n = tester.element(find.byType(HomePage)).l10n;

    await tester.drag(_diariesList(), const Offset(0, -1200));
    await tester.pumpAndSettle();
    final scrolled = _diariesListPosition(tester).pixels;
    expect(scrolled, greaterThan(0));

    await tester.tap(find.text(l10n.navDiaries));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    // 平滑滚动而不是一帧跳到顶。
    expect(_diariesListPosition(tester).pixels, inExclusiveRange(0, scrolled));
    await tester.pumpAndSettle();
    expect(_diariesListPosition(tester).pixels, 0);
    await _unmount(tester);
  });

  testWidgets('each tab keeps its own primary scroll controller', (
    tester,
  ) async {
    await _pumpHome(tester, diaryCount: 18, appFeaturesRaw: '{"todos":true}');
    final l10n = tester.element(find.byType(HomePage)).l10n;
    await tester.drag(_diariesList(), const Offset(0, -600));
    await tester.pumpAndSettle();
    final diariesOffset = _diariesListPosition(tester).pixels;

    // 切到待办页再点一次待办：只有待办页回到顶部，日记列表位置保持不变。
    // （探索、日历页在 400dp 宽的测试字体与 18 篇日记下本身就会横向溢出，
    // 与这里要验证的滚动控制器无关，不用它们。）
    final todosNav = _navItem(l10n.navTodos);
    await tester.tap(todosNav);
    await tester.pumpAndSettle();
    await tester.tap(todosNav);
    await tester.pumpAndSettle();

    expect(_diariesListPosition(tester).pixels, diariesOffset);
    expect(tester.takeException(), isNull);
    await _unmount(tester);
  });

  testWidgets('only the settled tab keeps its tickers running', (tester) async {
    await _pumpHome(tester);
    final l10n = tester.element(find.byType(HomePage)).l10n;

    // 页面第一次出现在可见区间时才创建：此时探索页尚未构建。
    expect(_tickersEnabled(tester, DiariesPage), isTrue);
    expect(find.byType(ExplorePage, skipOffstage: false), findsNothing);

    await tester.tap(_navItem(l10n.navExplore));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    // 日记页显示过，按快照画、ticker 暂停（画面冻结在起步那一刻，落位时
    // 不会跳一下）；探索第一次显示，内容与入场动画要在途中出现：实时绘制、
    // ticker 照常跑。
    expect(_tabShown(tester, DiariesPage), isTrue);
    expect(_tabShown(tester, ExplorePage), isTrue);
    expect(_tickersEnabled(tester, DiariesPage), isFalse);
    expect(_tickersEnabled(tester, ExplorePage), isTrue);
    await tester.pumpAndSettle();

    // 落位、收尾的动画停下后放开快照：只有落定的页开着。
    expect(_tickersEnabled(tester, ExplorePage), isTrue);
    expect(_tickersEnabled(tester, DiariesPage), isFalse);

    // 两页都显示过：再切回日记时两页都按快照画，途中都暂停。
    await tester.tap(_navItem(l10n.navDiaries));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(_tabShown(tester, DiariesPage), isTrue);
    expect(_tabShown(tester, ExplorePage), isTrue);
    expect(_tickersEnabled(tester, DiariesPage), isFalse);
    expect(_tickersEnabled(tester, ExplorePage), isFalse);
    await tester.pumpAndSettle();
    expect(_tickersEnabled(tester, DiariesPage), isTrue);
    expect(_tickersEnabled(tester, ExplorePage), isFalse);
    await _unmount(tester);
  });

  testWidgets('a tab shown for the first time is painted live, not frozen', (
    tester,
  ) async {
    await _pumpHome(tester);
    final l10n = tester.element(find.byType(HomePage)).l10n;
    RenderHomeTabDepth depthOf(Type page) =>
        tester.renderObject<RenderHomeTabDepth>(
          find.ancestor(
            of: find.byType(page, skipOffstage: false),
            matching: find.byType(HomeTabDepth, skipOffstage: false),
          ),
        );

    await tester.tap(_navItem(l10n.navExplore));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    // 第一次显示的探索页刚创建、数据还在加载：不拍快照，途中实时绘制；
    // 显示过的日记页按快照画。
    expect(depthOf(DiariesPage).debugHasSnapshot, isTrue);
    expect(depthOf(ExplorePage).debugHasSnapshot, isFalse);
    await tester.pumpAndSettle();

    // 显示过之后再切走：探索也按快照画。
    await tester.tap(_navItem(l10n.navDiaries));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(depthOf(ExplorePage).debugHasSnapshot, isTrue);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await _unmount(tester);
  });

  testWidgets('with reduced motion both sliding tabs keep their tickers', (
    tester,
  ) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await _pumpHome(tester);

    // 减少动画没有景深、实时绘制：手指拖动途中两侧页面都启用，不会冻结
    // 半露出的内容（日记左滑露出右边的日历）。
    final gesture = await tester.startGesture(const Offset(200, 400));
    await gesture.moveBy(const Offset(-20, 0));
    await tester.pump();
    await gesture.moveBy(const Offset(-100, 0));
    await tester.pump();
    expect(_tickersEnabled(tester, DiariesPage), isTrue);
    expect(_tickersEnabled(tester, CalendarPage), isTrue);
    await gesture.up();
    await tester.pumpAndSettle();
    await _unmount(tester);
  });

  group('feature toggles hide home tabs', () {
    testWidgets('with every switchable tab off diaries and settings remain', (
      tester,
    ) async {
      await _pumpHome(
        tester,
        appFeaturesRaw: '{"calendar":false,"explore":false}',
      );
      final l10n = tester.element(find.byType(HomePage)).l10n;

      // 设置在导航栏时不能关：导航行至少两项，底栏与新建 FAB 照常。
      expect(find.byType(HomeFloatingBar), findsOneWidget);
      expect(_navLabels(tester), <String>[l10n.navDiaries, l10n.navSettings]);
      expect(_createFabShown(tester), isTrue);

      await tester.tap(_navItem(l10n.navSettings));
      await tester.pumpAndSettle();
      expect(_selectedNavLabel(tester), l10n.navSettings);
      expect(find.byType(SettingsPage), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });

    testWidgets('only diaries left with settings in the menu hides the bottom '
        'bar but keeps the FAB', (tester) async {
      await _pumpHome(
        tester,
        appFeaturesRaw: '{"calendar":false,"explore":false}',
        settingsPlacement: HomeBarSettingsPlacement.moreMenu,
      );
      final l10n = tester.element(find.byType(HomePage)).l10n;

      // 一项的导航行没有意义：底栏整个不显示，新建入口仍是全局 FAB。
      expect(find.byType(HomeFloatingBar), findsNothing);
      expect(find.text(l10n.navDiaries), findsNothing);
      expect(_createFabShown(tester), isTrue);
      final fabBottom = tester
          .getRect(find.byType(FloatingActionButton))
          .bottom;
      // 内容止于屏幕底部，FAB 离底 10dp（测试视图没有手势条）。
      expect(fabBottom, closeTo(860 - 10, 0.01));

      // 设置照样从日记页顶栏“更多”进入。
      await tester.tap(find.byTooltip(l10n.autoT0125));
      await tester.pumpAndSettle();
      await tester.tap(_menuSettings(l10n));
      await tester.pump();
      await tester.pumpAndSettle();
      expect(find.byType(SettingsRoutePage), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });

    testWidgets('to-dos are off by default and sit second when on', (
      tester,
    ) async {
      await _pumpHome(tester, appFeaturesRaw: '{"todos":true}');
      final l10n = tester.element(find.byType(HomePage)).l10n;

      // 五个 Tab 时固定为日记、待办、日历、探索、设置，启动落在日记。
      expect(_navLabels(tester), <String>[
        l10n.navDiaries,
        l10n.navTodos,
        l10n.navCalendar,
        l10n.navExplore,
        l10n.navSettings,
      ]);
      expect(_selectedNavLabel(tester), l10n.navDiaries);
      expect(_homePage(tester), 0);
      await tester.tap(_navItem(l10n.navTodos));
      await tester.pumpAndSettle();
      expect(find.byType(TodosPage), findsOneWidget);
      // 待办页上 FAB 新建待办。
      expect(find.text(l10n.todoNew), findsOneWidget);
      await _unmount(tester);

      await _pumpHome(tester);
      expect(_navItem(l10n.navTodos), findsNothing);
      await _unmount(tester);
    });

    testWidgets('only explore off keeps the others in order', (tester) async {
      await _pumpHome(tester, appFeaturesRaw: '{"explore":false}');
      final l10n = tester.element(find.byType(HomePage)).l10n;

      expect(_navLabels(tester), <String>[
        l10n.navDiaries,
        l10n.navCalendar,
        l10n.navSettings,
      ]);
      await _unmount(tester);
    });

    testWidgets('hiding a tab at runtime keeps the explore tab selected', (
      tester,
    ) async {
      final settings = await _pumpHome(tester);
      final l10n = tester.element(find.byType(HomePage)).l10n;

      await tester.tap(_navItem(l10n.navExplore));
      await tester.pumpAndSettle();
      expect(_homePage(tester), 2);
      final exploreElement = tester.element(find.byType(ExplorePage));

      unawaited(settings.setAppFeaturesRaw('{"calendar":false}'));
      await tester.pump();
      // 本帧就落在新下标上：探索页仍在屏幕上，没有闪到别的页。
      expect(_homePage(tester), 1);
      expect(find.byType(ExplorePage), findsOneWidget);
      await tester.pumpAndSettle();

      expect(_navLabels(tester), <String>[
        l10n.navDiaries,
        l10n.navExplore,
        l10n.navSettings,
      ]);
      expect(_selectedNavLabel(tester), l10n.navExplore);
      expect(_homePage(tester), 1);
      expect(find.byType(ExplorePage), findsOneWidget);
      // 下标前移不重建探索页。
      expect(tester.element(find.byType(ExplorePage)), same(exploreElement));
      expect(tester.takeException(), isNull);

      // 返回键仍先回到日记页。
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(_homePage(tester), 0);
      expect(_selectedNavLabel(tester), l10n.navDiaries);
      expect(_createFabShown(tester), isTrue);
      await _unmount(tester);
    });

    testWidgets('hiding a tab mid-switch lands on the target in the new list', (
      tester,
    ) async {
      final settings = await _pumpHome(
        tester,
        appFeaturesRaw: '{"todos":true}',
      );
      final l10n = tester.element(find.byType(HomePage)).l10n;
      // 日记(0) → 探索(3) 折叠途中关掉待办：探索在新列表里是 2。
      await tester.tap(_navItem(l10n.navExplore));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 64));

      unawaited(settings.setAppFeaturesRaw('{"todos":false}'));
      await tester.pumpAndSettle();
      expect(_navLabels(tester), <String>[
        l10n.navDiaries,
        l10n.navCalendar,
        l10n.navExplore,
        l10n.navSettings,
      ]);
      expect(_selectedNavLabel(tester), l10n.navExplore);
      expect(_homePage(tester), 2);
      expect(find.byType(ExplorePage), findsOneWidget);
      expect(_tabShown(tester, DiariesPage), isFalse);

      // 之后照常滑动：往右是日历。
      await tester.drag(find.byType(ExplorePage), const Offset(300, 0));
      await tester.pumpAndSettle();
      expect(_homePage(tester), 1);
      expect(_selectedNavLabel(tester), l10n.navCalendar);
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });

    testWidgets('re-enabling a tab brings it back in its original slot', (
      tester,
    ) async {
      final settings = await _pumpHome(
        tester,
        appFeaturesRaw: '{"calendar":false}',
      );
      final l10n = tester.element(find.byType(HomePage)).l10n;
      await tester.tap(_navItem(l10n.navExplore));
      await tester.pumpAndSettle();
      expect(_homePage(tester), 1);
      final exploreElement = tester.element(find.byType(ExplorePage));

      unawaited(settings.setAppFeaturesRaw(null));
      await tester.pump();
      expect(_homePage(tester), 2);
      expect(find.byType(ExplorePage), findsOneWidget);
      await tester.pumpAndSettle();

      // 日历回到日记与探索之间。
      expect(_navLabels(tester), <String>[
        l10n.navDiaries,
        l10n.navCalendar,
        l10n.navExplore,
        l10n.navSettings,
      ]);
      expect(_selectedNavLabel(tester), l10n.navExplore);
      expect(tester.element(find.byType(ExplorePage)), same(exploreElement));
      // 重新开启的日历页还没访问过，不提前构建。
      expect(find.byType(CalendarPage, skipOffstage: false), findsNothing);

      await tester.tap(_navItem(l10n.navCalendar));
      await tester.pumpAndSettle();
      expect(_homePage(tester), 1);
      expect(find.byType(CalendarPage), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });

    testWidgets('diaries tab keeps its state when other tabs are hidden', (
      tester,
    ) async {
      final settings = await _pumpHome(
        tester,
        diaryCount: 18,
        appFeaturesRaw: '{"todos":true}',
      );
      final l10n = tester.element(find.byType(HomePage)).l10n;
      await tester.drag(_diariesList(), const Offset(0, -600));
      await tester.pumpAndSettle();
      final diariesOffset = _diariesListPosition(tester).pixels;
      expect(diariesOffset, greaterThan(0));
      final diariesState = tester.state(
        find.byType(DiariesPage, skipOffstage: false),
      );

      // 停在待办页时关掉日历与探索（两页在测试字体与 18 篇日记下本身会
      // 横向溢出，不切过去）。
      await tester.tap(_navItem(l10n.navTodos));
      await tester.pumpAndSettle();
      unawaited(
        settings.setAppFeaturesRaw(
          '{"todos":true,"calendar":false,"explore":false}',
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(_navItem(l10n.navDiaries));
      await tester.pumpAndSettle();
      expect(_homePage(tester), 0);
      expect(
        tester.state(find.byType(DiariesPage, skipOffstage: false)),
        same(diariesState),
      );
      expect(_diariesListPosition(tester).pixels, diariesOffset);
      await _unmount(tester);
    });

    testWidgets('hiding the current tab falls back to diaries', (tester) async {
      final settings = await _pumpHome(tester);
      final l10n = tester.element(find.byType(HomePage)).l10n;
      await tester.tap(_navItem(l10n.navCalendar));
      await tester.pumpAndSettle();
      expect(find.byType(CalendarPage), findsOneWidget);
      expect(_createFabShown(tester), isFalse);

      unawaited(settings.setAppFeaturesRaw('{"calendar":false}'));
      await tester.pump();
      expect(_homePage(tester), 0);
      await tester.pumpAndSettle();

      expect(_selectedNavLabel(tester), l10n.navDiaries);
      expect(_homePage(tester), 0);
      // 被关闭的日历页随之销毁，不再在后台保活。
      expect(find.byType(CalendarPage, skipOffstage: false), findsNothing);
      expect(find.byType(DiariesPage), findsOneWidget);
      expect(_createFabShown(tester), isTrue);
      expect(tester.takeException(), isNull);

      // 底栏点击与左右滑动仍按新的下标工作。
      await tester.tap(_navItem(l10n.navExplore));
      await tester.pumpAndSettle();
      expect(_homePage(tester), 1);
      expect(_selectedNavLabel(tester), l10n.navExplore);
      await _unmount(tester);
    });

    testWidgets(
      're-enabling explore from features page keeps settings painted on return',
      (tester) async {
        await _pumpHome(tester);
        final l10n = tester.element(find.byType(HomePage)).l10n;
        RenderHomeTabDepth settingsDepth() =>
            tester.renderObject<RenderHomeTabDepth>(
              find.ancestor(
                of: find.byType(SettingsPage, skipOffstage: false),
                matching: find.byType(HomeTabDepth, skipOffstage: false),
              ),
            );

        await tester.tap(_navItem(l10n.navSettings));
        await tester.pumpAndSettle();
        expect(_homePage(tester), 3);
        expect(settingsDepth().debugSpec, same(HomeTabDepthSpec.identity));

        // 第一次进入功能管理关闭探索页，返回设置页。
        await tester.tap(find.text(l10n.settingsFeaturesTitle));
        await tester.pumpAndSettle();
        await tester.tap(find.text(l10n.navExplore));
        await tester.pumpAndSettle();
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(_homePage(tester), 2);
        expect(settingsDepth().debugSpec, same(HomeTabDepthSpec.identity));

        // 再次进入功能管理重新打开探索页，返回设置页：设置页下标超出旧的
        // maxScrollExtent，景深距离仍须为 0，不能跳过绘制变成空白页。
        await tester.tap(find.text(l10n.settingsFeaturesTitle));
        await tester.pumpAndSettle();
        await tester.tap(find.text(l10n.navExplore));
        await tester.pumpAndSettle();
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();

        expect(_navLabels(tester), <String>[
          l10n.navDiaries,
          l10n.navCalendar,
          l10n.navExplore,
          l10n.navSettings,
        ]);
        expect(_selectedNavLabel(tester), l10n.navSettings);
        expect(_homePage(tester), 3);
        expect(settingsDepth().position.value, 3);
        expect(settingsDepth().debugSpec, same(HomeTabDepthSpec.identity));

        // 随后往右滑动仍能正常切到探索页。
        await tester.drag(find.byType(SettingsPage), const Offset(300, 0));
        await tester.pumpAndSettle();
        expect(_homePage(tester), 2);
        expect(_selectedNavLabel(tester), l10n.navExplore);
        expect(tester.takeException(), isNull);
        await _unmount(tester);
      },
    );

    testWidgets(
      'enabling multiple tabs at once while on settings keeps settings '
      'centered on the very first frame',
      (tester) async {
        final settings = await _pumpHome(
          tester,
          appFeaturesRaw: '{"calendar":false,"explore":false}',
        );
        final l10n = tester.element(find.byType(HomePage)).l10n;
        RenderHomeTabDepth settingsDepth() =>
            tester.renderObject<RenderHomeTabDepth>(
              find.ancestor(
                of: find.byType(SettingsPage, skipOffstage: false),
                matching: find.byType(HomeTabDepth, skipOffstage: false),
              ),
            );

        await tester.tap(_navItem(l10n.navSettings));
        await tester.pumpAndSettle();
        expect(_homePage(tester), 1);

        // 同时开启待办、日历、探索：设置从 1 跳到 4（远超旧 maxScrollExtent）。
        unawaited(
          settings.setAppFeaturesRaw(
            '{"todos":true,"calendar":true,"explore":true}',
          ),
        );
        await tester.pump();
        expect(settingsDepth().position.value, 4);
        expect(settingsDepth().debugSpec, same(HomeTabDepthSpec.identity));
        await tester.pumpAndSettle();

        expect(_homePage(tester), 4);
        expect(_selectedNavLabel(tester), l10n.navSettings);
        expect(settingsDepth().position.value, 4);
        expect(settingsDepth().debugSpec, same(HomeTabDepthSpec.identity));
        expect(tester.takeException(), isNull);
        await _unmount(tester);
      },
    );
  });

  group('custom tab order and initial home tab', () {
    testWidgets('custom order arranges the bar and keeps tab state on runtime '
        'reorder', (tester) async {
      final settings = await _pumpHome(
        tester,
        diaryCount: 18,
        behavior: const HomeBarBehavior(
          tabOrder: <HomeTab>[
            HomeTab.calendar,
            HomeTab.diaries,
            HomeTab.todos,
            HomeTab.explore,
            HomeTab.settings,
          ],
        ),
      );
      final l10n = tester.element(find.byType(HomePage)).l10n;
      expect(_navLabels(tester), <String>[
        l10n.navCalendar,
        l10n.navDiaries,
        l10n.navExplore,
        l10n.navSettings,
      ]);
      // 默认应用首页仍是日记（现在位于下标 1）。
      expect(_selectedNavLabel(tester), l10n.navDiaries);
      expect(_homePage(tester), 1);

      await tester.drag(_diariesList(), const Offset(0, -500));
      await tester.pumpAndSettle();
      final offset = _diariesListPosition(tester).pixels;
      expect(offset, greaterThan(0));
      final diariesState = tester.state(find.byType(DiariesPage));

      // 运行时把日记挪到下标 2：日记页保持选中、不重建、滚动位置不丢。
      unawaited(
        settings.setHomeBarStyleRaw(
          const HomeBarSettings(
            behavior: HomeBarBehavior(
              tabOrder: <HomeTab>[
                HomeTab.calendar,
                HomeTab.explore,
                HomeTab.diaries,
                HomeTab.todos,
                HomeTab.settings,
              ],
            ),
          ).encode(),
        ),
      );
      await tester.pumpAndSettle();
      expect(_navLabels(tester), <String>[
        l10n.navCalendar,
        l10n.navExplore,
        l10n.navDiaries,
        l10n.navSettings,
      ]);
      expect(_selectedNavLabel(tester), l10n.navDiaries);
      expect(_homePage(tester), 2);
      expect(tester.state(find.byType(DiariesPage)), same(diariesState));
      expect(_diariesListPosition(tester).pixels, offset);
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });

    testWidgets('cold start opens the configured initial tab and falls back '
        'to diaries if disabled', (tester) async {
      await _pumpHome(
        tester,
        appFeaturesRaw: '{"todos":true}',
        behavior: const HomeBarBehavior(initialTab: HomeTab.todos),
      );
      final l10n = tester.element(find.byType(HomePage)).l10n;
      expect(_selectedNavLabel(tester), l10n.navTodos);
      expect(find.byType(TodosPage), findsOneWidget);
      expect(find.byType(DiariesPage, skipOffstage: false), findsNothing);
      await _unmount(tester);

      // 待办关闭时回退到日记页。
      await _pumpHome(
        tester,
        behavior: const HomeBarBehavior(initialTab: HomeTab.todos),
      );
      final l10nFallback = tester.element(find.byType(HomePage)).l10n;
      expect(_selectedNavLabel(tester), l10nFallback.navDiaries);
      expect(find.byType(DiariesPage), findsOneWidget);
      await _unmount(tester);
    });

    testWidgets('back returns to configured initial tab and respects diaries '
        'internal state first', (tester) async {
      final settings = await _pumpHome(
        tester,
        diaryCount: 2,
        behavior: const HomeBarBehavior(initialTab: HomeTab.calendar),
      );
      final l10n = tester.element(find.byType(HomePage)).l10n;
      expect(_selectedNavLabel(tester), l10n.navCalendar);
      expect(find.byType(CalendarPage), findsOneWidget);

      // 切到探索页再按返回：回到配置的应用首页（日历）。
      await tester.tap(_navItem(l10n.navExplore));
      await tester.pumpAndSettle();
      expect(_selectedNavLabel(tester), l10n.navExplore);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(_selectedNavLabel(tester), l10n.navCalendar);

      // 切到日记页并长按进入多选：第一次返回先退出多选、停在日记页；
      // 第二次返回才切回日历页。
      await tester.tap(_navItem(l10n.navDiaries));
      await tester.pumpAndSettle();
      expect(find.byType(DiariesPage), findsOneWidget);

      await tester.longPress(find.byType(DiaryCard).first);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('head_selection')),
        findsOneWidget,
      );

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(_selectedNavLabel(tester), l10n.navDiaries);
      expect(
        find.byKey(const ValueKey<String>('head_selection')),
        findsNothing,
      );

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(_selectedNavLabel(tester), l10n.navCalendar);

      // 停在探索页时关闭探索：回退到配置的应用首页（日历），而不是日记。
      await tester.tap(_navItem(l10n.navExplore));
      await tester.pumpAndSettle();
      unawaited(settings.setAppFeaturesRaw('{"explore":false}'));
      await tester.pumpAndSettle();
      expect(_selectedNavLabel(tester), l10n.navCalendar);
      expect(find.byType(CalendarPage), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });
  });
}
