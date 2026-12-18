import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/core/services/ios_liquid_glass_platform.dart';
import 'package:node_diary/ui/calendar/widgets/calendar_header.dart';
import 'package:node_diary/ui/home/widgets/home_tab_depth.dart';
import 'package:node_diary/ui/todos/models/todo_settings.dart';
import 'package:node_diary/ui/todos/models/todo_view.dart';
import 'package:node_diary/ui/todos/providers/todo_providers.dart';
import 'package:node_diary/ui/todos/sections/todos_page_header.dart';
import 'package:node_diary/ui/widgets/expressive_menu/expressive_menu.dart';
import 'package:node_diary/ui/widgets/floating_top_bar/floating_island_button.dart';
import 'package:node_diary/ui/widgets/page_header.dart';

import '../../support/ios_liquid_glass_harness.dart';

final _ios = TargetPlatformVariant.only(TargetPlatform.iOS);

void main() {
  late GlassIslandHarness harness;
  setUp(() => harness = GlassIslandHarness()..install());
  tearDown(IosLiquidGlassPlatform.debugReset);

  for (final brightness in Brightness.values) {
    testWidgets('日历的今天、更多和可选翻页键在同一组，筛选标记跟随末格（$brightness）', (tester) async {
      final log = <String>[];
      Future<void> pump({required bool arrows, required bool rtl}) =>
          pumpGlassIsland(
            tester,
            Directionality(
              textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
              child: Stack(
                children: [
                  CalendarHeader(
                    title: 'December',
                    onJumpToToday: () => log.add('today'),
                    onPreviousMonth: () => log.add('prev'),
                    onNextMonth: () => log.add('next'),
                    onPickDate: () => log.add('month'),
                    onOpenFilter: () => log.add('filter'),
                    filterActive: true,
                    showArrows: arrows,
                  ),
                ],
              ),
            ),
            brightness: brightness,
          );
      await pump(arrows: false, rtl: false);
      final view = harness.buttons.single;
      final capsule = find.byType(UiKitView);
      expect(view.items.map((e) => e['id']), ['calendarToday', 'calendarMore']);
      expect(topBarGlassRect(tester, capsule).size, const Size(96, 48));
      expect(find.byType(IconButton), findsNothing);
      final badge = find.byType(Badge);
      expect(tester.widget<Badge>(badge).isLabelVisible, isTrue);
      expect(
        tester.getCenter(badge).dx,
        topBarGlassRect(tester, capsule).right - 24,
      );
      final filter = view.item('calendarMore')['menu'][0];
      expect(filter['selected'], true);
      await view.send('onAction', 'calendarToday');
      await view.send('onMenuAction', filter['id']);
      await tester.tap(find.text('December'));
      await pump(arrows: true, rtl: true);
      expect(harness.buttons.single, same(view));
      expect(view.state['rtl'], isTrue);
      expect(topBarGlassRect(tester, capsule).size, const Size(192, 48));
      expect(
        tester.getCenter(badge).dx,
        topBarGlassRect(tester, capsule).left + 24,
      );
      await view.send('onAction', 'calendarPrevious');
      await view.send('onAction', 'calendarNext');
      await view.send('onMenuAction', filter['id']);
      expect(log, ['today', 'filter', 'month', 'prev', 'next']);
    }, variant: _ios);
  }

  testWidgets('日历切页时原生按钮不经过非矩形裁切，回到原页复用原视图', (tester) async {
    final position = ValueNotifier<double>(0);
    addTearDown(position.dispose);
    await pumpGlassIsland(
      tester,
      HomeTabDepth(
        index: 0,
        position: position,
        enabled: true,
        snapshot: true,
        stageColor: const Color(0xffd0d0d0),
        scrimColor: const Color(0xff101010),
        child: Stack(
          children: [
            CalendarHeader(
              title: 'December',
              onJumpToToday: () {},
              onPreviousMonth: () {},
              onNextMonth: () {},
              onPickDate: () {},
              onOpenFilter: () {},
            ),
          ],
        ),
      ),
    );
    for (final distance in [0.25, 0.5, 0.75, 0.0]) {
      position.value = distance;
      await tester.pump();
      final view = tester.layers.whereType<PlatformViewLayer>().single;
      for (var layer = view.parent; layer != null; layer = layer.parent) {
        expect(layer, isNot(isA<ClipRRectLayer>()));
        expect(layer, isNot(isA<ClipPathLayer>()));
      }
    }
    expect(harness.buttons, hasLength(1));
  }, variant: _ios);

  testWidgets('待办搜索、排序与多选复用一个平台视图，切换后不响应旧菜单', (tester) async {
    var toggles = 0;
    Future<void> pump({required bool selection}) => pumpGlassIsland(
      tester,
      Stack(
        children: [
          Consumer(
            builder: (_, ref, _) => TodosPageHeader(
              view: TodoView.today,
              title: 'Today',
              narrow: true,
              wideShell: false,
              settings: ref.watch(todoSettingsProvider),
              completedInView: 0,
              list: null,
              onOpenViews: () {},
              onCreate: () {},
              selection: selection
                  ? TodosHeaderSelection(
                      count: 1,
                      allSelected: true,
                      onToggleAll: () => toggles++,
                      onClose: () {},
                    )
                  : null,
            ),
          ),
        ],
      ),
    );
    await pump(selection: false);
    final group = harness.buttons.single;
    expect(group.items.map((e) => e['id']), ['todoSearch', 'todoMore']);
    List choices() => group.item('todoMore')['menu'][0]['children'] as List;
    expect(choices()[TodoSortMode.priority.index]['selected'], true);
    expect(choices()[TodoSortMode.due.index]['closeOnActivate'], false);
    await group.send('onMenuAction', choices()[TodoSortMode.due.index]['id']);
    await tester.pumpAndSettle();
    expect(choices()[TodoSortMode.due.index]['selected'], true);
    final old = choices().first['id'];
    await pump(selection: true);
    expect(harness.buttons.single, same(group));
    final selected = find.descendant(
      of: find.byType(PageHeader),
      matching: find.byType(RichText),
    );
    expect(tester.getTopLeft(selected.first).dx, 16);
    expect(group.items.map((e) => e['id']), ['selectAll', 'todoExitSelection']);
    expect(group.item('selectAll')['selected'], true);
    expect(
      find.ancestor(
        of: find.byType(UiKitView),
        matching: find.descendant(
          of: find.byType(PageHeader),
          matching: find.byType(FadeTransition),
        ),
      ),
      findsNothing,
    );
    await group.send('onAction', 'selectAll');
    await group.send('onMenuAction', old);
    await pump(selection: false);
    expect(choices()[TodoSortMode.due.index]['selected'], true);
    await group.send('onAction', 'selectAll');
    expect(toggles, 1);
  }, variant: _ios);

  testWidgets('高对比度、减少动画或无法编码时保留整排 Flutter 控件', (tester) async {
    for (final mode in ['contrast', 'reduce', 'unsupported']) {
      await pumpGlassIsland(
        tester,
        MediaQuery(
          data: MediaQueryData(
            highContrast: mode == 'contrast',
            disableAnimations: mode == 'reduce',
          ),
          child: HomeHeaderActions(
            buttons: (native) => [
              FloatingIslandButton(
                id: 'first',
                tooltip: 'First',
                icon: const FaIcon(FontAwesomeIcons.plus, size: 18),
                onPressed: () {},
              ),
              FloatingIslandButton.menu(
                id: 'menu',
                tooltip: 'Menu',
                icon: mode == 'unsupported'
                    ? const SizedBox.shrink()
                    : const FaIcon(FontAwesomeIcons.ellipsisVertical, size: 18),
                items: [
                  ExpressiveMenuItem(
                    onPressed: () {},
                    child: const Text('Action'),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
      expect(harness.buttons, isEmpty);
      expect(find.byTooltip('First'), findsOneWidget);
      expect(find.byTooltip('Menu'), findsOneWidget);
    }
  }, variant: _ios);
}
