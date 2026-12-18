import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/services/ios_liquid_glass_platform.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/diaries/sections/diary_head_section.dart';
import 'package:node_diary/ui/diaries/sections/diary_view_options_menu.dart';
import 'package:node_diary/ui/home/models/home_bar_style/home_bar_resolved_style.dart';
import 'package:node_diary/ui/home/models/home_bar_style/home_bar_style.dart';
import 'package:node_diary/ui/home/widgets/home_bar/home_chrome_scope.dart';

import '../../../support/ios_liquid_glass_harness.dart';

Widget _host({
  required bool selection,
  int count = 3,
  bool inManualNotebook = false,
  VoidCallback? onAddToNotebook,
  VoidCallback? onSetTags,
  VoidCallback? onDelete,
  VoidCallback? onOpenAi,
  VoidCallback? onOpenDrafts,
  int draftCount = 0,
  Brightness brightness = Brightness.light,
  VoidCallback? onOpenArchived,
  HomeBarResolvedStyle? bar,
}) => MaterialApp(
  locale: const Locale('zh'),
  theme: ThemeData(brightness: brightness),
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  builder: (BuildContext context, Widget? child) =>
      bar == null ? child! : HomeChromeScope(style: bar, child: child!),
  home: Scaffold(
    body: DiaryHeadSection(
      isSelectionMode: selection,
      selectedCount: count,
      onCancelSelection: () {},
      allSelected: false,
      onToggleSelectAll: () {},
      isPinActionUnpin: false,
      onPinSelected: () {},
      onArchiveSelected: () {},
      onSetTagsSelected: onSetTags ?? () {},
      onExportSelected: () {},
      onDeleteSelected: onDelete ?? () {},
      onAddToNotebookSelected: onAddToNotebook ?? () {},
      onRemoveFromNotebookSelected: inManualNotebook ? () {} : null,
      onMoveToNotebookSelected: inManualNotebook ? () {} : null,
      onOpenDrafts: onOpenDrafts ?? () {},
      draftCount: draftCount,
      viewOptions: DiaryViewMenuOptions(
        onOpenArchived: onOpenArchived ?? () {},
        sortMode: DiarySortMode.updatedDesc,
        layoutMode: DiaryLayoutMode.list,
        onSortModeChanged: (_) {},
        onLayoutModeChanged: (_) {},
        onOpenCardStyle: () {},
      ),
      onOpenSearchPage: () {},
      onOpenAi: onOpenAi,
    ),
  ),
);

/// 搜索胶囊的底色。
Color _searchFill(WidgetTester tester) {
  final box = tester.widget<Container>(
    find
        .descendant(
          of: find.byKey(const ValueKey<String>('search_preview')),
          matching: find.byType(Container),
        )
        .first,
  );
  return (box.decoration! as BoxDecoration).color!;
}

void main() {
  for (final brightness in Brightness.values) {
    testWidgets('iOS 窄屏的草稿、更多与动态 AI 共用一颗胶囊并保留角标落点（$brightness）', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final harness = GlassIslandHarness()..install();
      addTearDown(IosLiquidGlassPlatform.debugReset);
      final calls = <String>[];
      final badge = find.byKey(const ValueKey('diary_head_draft_count'));
      final capsule = find.byType(UiKitView);
      Future<void> pump({required bool ai, required int count}) async {
        await tester.pumpWidget(
          ProviderScope(
            child: _host(
              brightness: brightness,
              selection: false,
              onOpenAi: ai ? () => calls.add('ai') : null,
              onOpenDrafts: () => calls.add('drafts'),
              onOpenArchived: () => calls.add('archive'),
              draftCount: count,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(capsule, findsOneWidget);
        expect(topBarGlassRect(tester, capsule).size, Size(ai ? 144 : 96, 48));
        expect(find.byType(IconButton), findsNothing);
        expect(
          tester.getSize(find.byKey(const ValueKey('search_preview'))).width,
          greaterThan(100),
        );
        expect(
          tester.getCenter(badge).dx,
          topBarGlassRect(tester, capsule).right - 72,
        );
      }

      await pump(ai: false, count: 0);
      final view = harness.buttons.single;
      final landing = tester.state(badge);
      expect(view.state['dark'], brightness == Brightness.dark);
      expect(view.items.map((e) => e['id']), ['drafts', 'diaryViewOptions']);
      await pump(ai: true, count: 120);
      expect(harness.buttons.single, same(view));
      expect(tester.state(badge), same(landing));
      expect(find.text('99+'), findsOneWidget);
      final number = tester.getRect(
        find.descendant(of: badge, matching: find.byType(FittedBox)),
      );
      expect(number.left, greaterThan(tester.getCenter(badge).dx));
      expect(number.center.dy, lessThan(tester.getCenter(badge).dy));
      expect(number.right, lessThan(tester.getRect(capsule).right - 32));
      expect(view.items.map((e) => e['id']), [
        'ai',
        'drafts',
        'diaryViewOptions',
      ]);
      expect(
        view.item('drafts')['label'],
        tester.element(badge).l10n.exploreDraftsCount(120),
      );
      await view.send('onAction', 'ai');
      await view.send('onAction', 'drafts');
      await view.send(
        'onMenuAction',
        view.item('diaryViewOptions')['menu'][0]['id'],
      );
      await pump(ai: false, count: 1);
      await view.send('onAction', 'ai');
      expect(calls, ['ai', 'drafts', 'archive']);
      expect(tester.takeException(), isNull);
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
  }

  testWidgets('iOS 多选栏复用原生动作组，取消全选后忽略旧的删除触摸', (tester) async {
    final harness = GlassIslandHarness()..install();
    addTearDown(IosLiquidGlassPlatform.debugReset);
    var calls = 0;
    Future<void> pump(int count) async {
      await tester.pumpWidget(
        ProviderScope(
          child: _host(selection: true, count: count, onDelete: () => calls++),
        ),
      );
      await tester.pumpAndSettle();
    }

    await pump(1);
    final actions = harness.buttons.singleWhere(
      (view) => view.state['back'] == false,
    );
    expect(actions.item('delete')['enabled'], isTrue);
    expect(find.byType(IconButton), findsNothing);
    await actions.send('onAction', 'delete');
    expect(calls, 1);
    await pump(0);
    expect(actions.item('delete')['enabled'], isFalse);
    await actions.send('onAction', 'delete');
    expect(calls, 1);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('the search pill sits on a solid body over a fading top bar', (
    tester,
  ) async {
    HomeBarResolvedStyle resolve(HomeBarStyle style) =>
        HomeBarResolvedStyle.resolve(style, ThemeData().colorScheme);

    // 顶栏下半截渐变：胶囊背后的玻璃会变薄，换上栏自己的颜色、几乎不透明
    // 的底，不跟着玻璃一起看不见。
    final fading = resolve(HomeBarStyle.defaults);
    await tester.pumpWidget(_host(selection: false, bar: fading));
    expect(_searchFill(tester), fading.topBarControlFill);
    expect(_searchFill(tester).a, greaterThanOrEqualTo(0.9));

    // 打开分隔线（顶栏均匀）时照旧是压在磨砂上的一层淡前景色。
    final uniform = resolve(const HomeBarStyle(topBarHairline: true));
    await tester.pumpWidget(_host(selection: false, bar: uniform));
    expect(_searchFill(tester).a, lessThan(0.2));
  });

  testWidgets('selection header shows the selected count and cross-fades', (
    tester,
  ) async {
    await tester.pumpWidget(_host(selection: false));
    expect(find.byKey(const ValueKey<String>('head_default')), findsOneWidget);

    await tester.pumpWidget(_host(selection: true));
    await tester.pump(const Duration(milliseconds: 60));
    // 过渡中两态同时存在（交叉淡入），而不是硬切。
    expect(find.byKey(const ValueKey<String>('head_default')), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('head_selection')),
      findsOneWidget,
    );

    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('head_default')), findsNothing);
    expect(find.text('已选择 3 项'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('reduce motion switches the header immediately', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpWidget(_host(selection: false));
    await tester.pumpWidget(_host(selection: true));
    await tester.pump();
    expect(find.byKey(const ValueKey<String>('head_default')), findsNothing);
  });
  testWidgets('the header has no title and searches "in Jotsy"', (
    tester,
  ) async {
    await tester.pumpWidget(_host(selection: false));
    expect(find.text('Jotsy'), findsNothing);
    expect(find.text('在 Jotsy 中搜索'), findsOneWidget);
  });

  testWidgets('drafts sits in the top bar, archive stays in the more menu', (
    tester,
  ) async {
    final l10n = lookupAppLocalizations(const Locale('zh'));
    var opened = 0;
    await tester.pumpWidget(
      _host(selection: false, onOpenDrafts: () => opened++),
    );
    // AI 不可用时顶栏为搜索条 + 草稿箱 + “更多”。
    expect(find.byType(IconButton), findsNWidgets(2));
    expect(find.byTooltip(l10n.autoT0100), findsNothing);
    final drafts = tester.getCenter(find.byTooltip(l10n.diaryDraftsTitle)).dx;
    final more = tester.getCenter(find.byTooltip(l10n.autoT0125)).dx;
    expect(drafts, lessThan(more));

    await tester.tap(find.byTooltip(l10n.diaryDraftsTitle));
    expect(opened, 1);

    await tester.tap(find.byTooltip(l10n.autoT0125));
    await tester.pumpAndSettle();
    expect(find.text(l10n.autoT0100), findsOneWidget);
    expect(find.text(l10n.diaryDraftsTitle), findsNothing);
  });

  testWidgets('with AI on, drafts sits right of the AI button', (tester) async {
    final l10n = lookupAppLocalizations(const Locale('zh'));
    await tester.pumpWidget(_host(selection: false, onOpenAi: () {}));
    final ai = tester.getCenter(find.byTooltip(l10n.aiHubTooltip)).dx;
    final drafts = tester.getCenter(find.byTooltip(l10n.diaryDraftsTitle)).dx;
    final more = tester.getCenter(find.byTooltip(l10n.autoT0125)).dx;
    expect(ai, lessThan(drafts));
    expect(drafts, lessThan(more));
  });

  testWidgets('the drafts button shows the draft count only when non-zero', (
    tester,
  ) async {
    const countKey = ValueKey<String>('diary_head_draft_count');
    Finder label(String text) =>
        find.descendant(of: find.byKey(countKey), matching: find.text(text));

    await tester.pumpWidget(_host(selection: false));
    expect(find.byKey(countKey), findsOneWidget);
    // 0 份时胶囊不显示：没有可见的数字。
    expect(
      find.descendant(
        of: find.byKey(countKey),
        matching: find.byWidgetPredicate(
          (widget) => widget is Visibility && widget.visible,
        ),
      ),
      findsNothing,
    );

    await tester.pumpWidget(_host(selection: false, draftCount: 3));
    await tester.pumpAndSettle();
    expect(label('3'), findsOneWidget);
    // 主色底而不是默认的错误色：草稿是“还没写完”，不是警告。
    final colors = Theme.of(tester.element(find.byKey(countKey))).colorScheme;
    final pill = tester.widget<Container>(
      find.descendant(
        of: find.byKey(countKey),
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is Container &&
              widget.decoration is ShapeDecoration &&
              (widget.decoration! as ShapeDecoration).shape is StadiumBorder,
        ),
      ),
    );
    expect((pill.decoration! as ShapeDecoration).color, colors.primary);
    expect(
      tester.widget<Text>(label('3')).style?.color ??
          DefaultTextStyle.of(tester.element(label('3'))).style.color,
      colors.onPrimary,
    );

    await tester.pumpWidget(_host(selection: false, draftCount: 120));
    await tester.pumpAndSettle();
    expect(label('99+'), findsOneWidget);
  });

  testWidgets('a 320dp top bar with AI and drafts still fits', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _host(selection: false, onOpenAi: () {}, draftCount: 120),
    );
    expect(tester.takeException(), isNull);
    final search = tester.getSize(
      find.byKey(const ValueKey<String>('search_preview')),
    );
    expect(search.width, greaterThan(100));
  });

  testWidgets('selection bar fits 320dp with a large count', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _host(selection: true, count: 1234, inManualNotebook: true),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    // 勾选框占去一截宽度后“已选择 N 项”读不清：只显示完整数字（不省略），
    // 读屏仍是完整的“已选择 N 项”。
    expect(find.text('1234'), findsOneWidget);
    expect(find.text('已选择 1234 项'), findsNothing);
    expect(
      tester.getSemantics(
        find.byKey(const ValueKey<String>('head_select_all')),
      ),
      matchesSemantics(
        isButton: true,
        hasTapAction: true,
        label: '全选',
        value: '已选择 1234 项',
      ),
    );
    expect(find.byTooltip('收进日记本'), findsOneWidget);
    expect(find.byTooltip('归档'), findsOneWidget);
    expect(find.byTooltip('删除'), findsOneWidget);
  });

  testWidgets('a wide selection bar keeps the full count beside the box', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(600, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_host(selection: true, count: 1234));
    await tester.pumpAndSettle();
    expect(find.text('已选择 1234 项'), findsOneWidget);
    expect(find.byTooltip('全选'), findsOneWidget);
  });

  testWidgets('add to notebook calls back from the selection bar', (
    tester,
  ) async {
    var tapped = 0;
    await tester.pumpWidget(
      _host(selection: true, onAddToNotebook: () => tapped++),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('收进日记本'));
    expect(tapped, 1);
  });

  testWidgets('remove / move only appear in the more menu of a manual '
      'notebook', (tester) async {
    await tester.pumpWidget(_host(selection: true));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('更多操作'));
    await tester.pumpAndSettle();
    expect(find.text('置顶'), findsOneWidget);
    expect(find.text('设置标签'), findsOneWidget);
    expect(find.text('导出'), findsOneWidget);
    expect(find.text('从本日记本移出'), findsNothing);
    expect(find.text('移动到…'), findsNothing);

    await tester.tapAt(const Offset(5, 500));
    await tester.pumpAndSettle();
    await tester.pumpWidget(_host(selection: true, inManualNotebook: true));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('更多操作'));
    await tester.pumpAndSettle();
    expect(find.text('从本日记本移出'), findsOneWidget);
    expect(find.text('移动到…'), findsOneWidget);
  });

  testWidgets('set tags sits between pin and export in the more menu', (
    tester,
  ) async {
    var tapped = 0;
    await tester.pumpWidget(
      _host(selection: true, inManualNotebook: true, onSetTags: () => tapped++),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('更多操作'));
    await tester.pumpAndSettle();
    final pin = tester.getTopLeft(find.text('置顶')).dy;
    final tags = tester.getTopLeft(find.text('设置标签')).dy;
    final export = tester.getTopLeft(find.text('导出')).dy;
    expect(pin < tags && tags < export, isTrue);
    // 普通日记本里菜单为 5 项，仍放得下。
    expect(find.text('移动到…'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('设置标签'));
    await tester.pumpAndSettle();
    expect(tapped, 1);
  });

  testWidgets('the AI button appears only when AI can be opened', (
    tester,
  ) async {
    final l10n = lookupAppLocalizations(const Locale('zh'));
    await tester.pumpWidget(_host(selection: false));
    expect(find.byTooltip(l10n.aiHubTooltip), findsNothing);
    var opened = 0;
    await tester.pumpWidget(_host(selection: false, onOpenAi: () => opened++));
    await tester.tap(find.byTooltip(l10n.aiHubTooltip));
    expect(opened, 1);
  });
}
