// 通过平台视图的真实编码与实例通道检查返回、布局和门控，不直接调用闭包。
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show PlatformViewLayer;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/app/theme/app_breakpoints.dart';
import 'package:node_diary/core/services/app_service.dart';
import 'package:node_diary/core/services/ios_liquid_glass_platform.dart';
import 'package:node_diary/ui/app_surface/models/app_glass_style.dart';
import 'package:node_diary/ui/app_surface/models/app_surface_enums.dart';
import 'package:node_diary/ui/app_surface/widgets/app_page_backdrop.dart';
import 'package:node_diary/ui/diaries/sections/diary_drafts_top_bar.dart';
import 'package:node_diary/ui/settings/pages/recycle_bin_page.dart';
import 'package:node_diary/ui/widgets/app_top_bar.dart';
import 'package:node_diary/ui/widgets/glass/glass_surface.dart';

import '../../support/diary_drafts_harness.dart';
import '../../support/ios_liquid_glass_harness.dart';

final _ios = TargetPlatformVariant.only(TargetPlatform.iOS);
const _glass = AppGlassStyle(mode: AppGlassMode.glass);

IconButton _back(VoidCallback? onPressed) => IconButton(
  tooltip: 'Leave',
  onPressed: onPressed,
  icon: const FaIcon(FontAwesomeIcons.angleLeft, size: 18),
);

void main() {
  late GlassIslandHarness harness;
  setUp(() => harness = GlassIslandHarness()..install());
  tearDown(IosLiquidGlassPlatform.debugReset);

  testWidgets('根页和关闭自动返回的路由不添按钮，自动返回仍经 maybePop', (tester) async {
    await pumpGlassIsland(tester, const Scaffold(appBar: AppTopBar()));
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    var blocked = false;
    void push(bool imply) {
      unawaited(
        navigator.push<void>(
          MaterialPageRoute(
            builder: (_) => PopScope<void>(
              canPop: !imply,
              onPopInvokedWithResult: (didPop, _) => blocked = !didPop,
              child: Scaffold(
                appBar: AppTopBar(automaticallyImplyLeading: imply),
              ),
            ),
          ),
        ),
      );
    }

    push(false);
    await tester.pumpAndSettle();
    expect(harness.buttons, isEmpty);
    push(true);
    await tester.pumpAndSettle();
    final back = harness.buttons.single;
    expect(back.state['back'], isTrue);
    expect(back.items.single['label'], 'Back');
    await back.send('onAction', back.items.single['id']);
    await tester.pumpAndSettle();
    expect(blocked, isTrue);
    expect(find.byType(UiKitView), findsOneWidget);
  }, variant: _ios);

  testWidgets('显式返回只执行当前回调，忙碌和总开关关闭时拒绝旧点击', (tester) async {
    final log = <String>[];
    Future<void> pump(VoidCallback? onPressed) => pumpGlassIsland(
      tester,
      Scaffold(appBar: AppTopBar(leading: _back(onPressed))),
    );
    await pump(() => log.add('first'));
    final view = harness.buttons.single;
    final id = view.items.single['id'];
    expect(view.items.single['label'], 'Leave');
    await view.send('onAction', id);
    await pump(null);
    expect(view.items.single['enabled'], isFalse);
    await view.send('onAction', id);
    await pump(() => log.add('second'));
    await view.send('onAction', id);
    expect(log, ['first', 'second']);
    final settings = await ProviderScope.containerOf(
      tester.element(find.byType(AppTopBar)),
      listen: false,
    ).read(settingsServiceProvider.future);
    await settings.setIosLiquidGlassEnabled(false);
    await tester.pumpAndSettle();
    expect(find.byType(UiKitView), findsNothing);
    await tester.tap(find.byTooltip('Leave'));
    await settings.setIosLiquidGlassEnabled(true);
    await tester.pumpAndSettle();
    expect(harness.buttons, hasLength(2));
    await view.send('onAction', id);
    expect(log, ['first', 'second', 'second']);
  }, variant: _ios);

  testWidgets('回收站全选后原生返回变取消，迟到的返回与取消均不影响新状态', (tester) async {
    final h = await DiaryDraftsHarness.create(tester);
    await tester.runAsync(() async {
      final id = await h.database.createDiary(
        title: '回收站',
        contentDocJson: '',
        contentText: '',
        metadataJson: '{}',
      );
      await h.database.softDeleteDiary(id);
    });
    await h.pump(const Scaffold());
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    unawaited(
      navigator.push<void>(
        MaterialPageRoute(builder: (_) => const RecycleBinPage()),
      ),
    );
    await h.settle();
    await tester.pumpAndSettle();
    final view = harness.buttons.singleWhere((v) => v.state['back'] == true);
    final actions = harness.buttons.singleWhere(
      (v) => v.state['back'] == false,
    );
    final backId = view.items.single['id'];
    expect(view.items.single['label'], h.l10n.commonBack);
    expect(actions.item('selectAll')['label'], h.l10n.commonSelectAll);
    await actions.send('onAction', 'selectAll');
    await tester.pumpAndSettle();
    final cancel = view.items.single;
    expect(cancel['label'], h.l10n.commonCancel);
    expect(cancel['codePoint'], FontAwesomeIcons.xmark.codePoint);
    expect(cancel['id'], isNot(backId));
    await view.send('onAction', backId);
    await tester.pumpAndSettle();
    expect(actions.item('selectAll')['label'], h.l10n.commonDeselectAll);
    expect(actions.item('selectAll')['selected'], true);
    await view.send('onAction', cancel['id']);
    await tester.pumpAndSettle();
    await view.send('onAction', cancel['id']);
    await tester.pumpAndSettle();
    expect(actions.item('selectAll')['label'], h.l10n.commonSelectAll);
    expect(actions.item('selectAll')['selected'], false);
    await view.send('onAction', view.items.single['id']);
    await tester.pumpAndSettle();
    expect(find.byType(RecycleBinPage), findsNothing);
    await h.unmount();
  }, variant: _ios);

  testWidgets('草稿箱全选与删除共用一颗原生胶囊，停用后拒绝删除', (tester) async {
    var deleted = 0;
    Future<void> pump(bool selected) => pumpGlassIsland(
      tester,
      Scaffold(
        appBar: DiaryDraftsTopBar(
          selectionMode: true,
          selectedCount: selected ? 3 : 0,
          allSelected: selected,
          onCancelSelection: () {},
          onEnterSelection: null,
          onToggleSelectAll: () {},
          onDelete: selected ? () => deleted++ : null,
        ),
      ),
    );
    await pump(true);
    final group = harness.buttons.singleWhere((view) => view.items.length == 2);
    expect(group.items.first['selected'], isTrue);
    expect(group.items.last['codePoint'], FontAwesomeIcons.trashCan.codePoint);
    expect(
      topBarGlassRect(tester, topBarGlassGroup(leading: false)).size,
      const Size(96, 48),
    );
    final id = group.items.last['id'];
    await group.send('onAction', id);
    await pump(false);
    expect(group.items.first['selected'], isFalse);
    expect(group.items.last['enabled'], isFalse);
    await group.send('onAction', id);
    expect(deleted, 1);
  }, variant: _ios);

  testWidgets('iOS 推页时先画标题再合成原生返回键，文字操作不占用原生视图', (tester) async {
    const title = RepaintBoundary(child: Text('Customize Explore'));
    await pumpGlassIsland(tester, const Scaffold(appBar: AppTopBar()));
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    unawaited(
      navigator.push<void>(
        MaterialPageRoute(
          builder: (_) => const Scaffold(
            appBar: AppTopBar(
              title: title,
              actions: [TextButton(onPressed: null, child: Text('Reset'))],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pump();
    expect(topBarGlassGroup(leading: true), findsOneWidget);
    final layers = tester.layers;
    final titleLayer = tester.layerListOf(find.byWidget(title)).first;
    final backLayer = layers.whereType<PlatformViewLayer>().single;
    expect(
      layers.indexOf(titleLayer),
      inInclusiveRange(0, layers.indexOf(backLayer) - 1),
    );
    expect(find.text('Reset'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(harness.buttons, hasLength(1));
  }, variant: _ios);

  for (final brightness in Brightness.values) {
    testWidgets('保留栏高、状态栏、底部、限宽和多按钮时的标题对齐（$brightness）', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1200, 600);
      addTearDown(tester.view.reset);
      const tint = Color(0xff8c5890);
      const bottom = PreferredSize(
        preferredSize: Size.fromHeight(32),
        child: SizedBox(height: 32),
      );
      final bar = AppTopBar(
        leading: _back(() {}),
        title: Text('Long title ' * 20),
        actions: [
          for (final glyph in [FontAwesomeIcons.paste, FontAwesomeIcons.plus])
            IconButton(
              tooltip: 'Action',
              icon: FaIcon(glyph, size: 16),
              onPressed: () {},
            ),
        ],
        toolbarHeight: 72,
        bottom: bottom,
        contentMaxWidth: AppContentWidth.form,
        foregroundColor: tint,
        systemOverlayStyle: SystemUiOverlayStyle.light,
      );
      await pumpGlassIsland(
        tester,
        MediaQuery(
          data: const MediaQueryData(
            padding: EdgeInsets.only(top: 24),
            textScaler: TextScaler.linear(2),
          ),
          child: Scaffold(appBar: bar, body: const SizedBox.expand()),
        ),
        brightness: brightness,
        style: _glass,
      );
      final appBar = tester.widget<AppBar>(find.byType(AppBar));
      expect(appBar.clipBehavior, Clip.none);
      expect(
        tester.widget<GlassSurface>(find.byType(GlassSurface)).clipForeground,
        isFalse,
      );
      expect(appBar.bottom, same(bottom));
      expect(appBar.systemOverlayStyle, SystemUiOverlayStyle.light);
      expect(appBar.backgroundColor, Colors.transparent);
      expect(appBar.foregroundColor, tint);
      expect(bar.preferredSize.height, 104);
      expect(
        tester.getSize(find.byType(AppBar)),
        Size(AppContentWidth.form + 32, 128),
      );
      expect(
        tester
            .widget<NavigationToolbar>(find.byType(NavigationToolbar))
            .centerMiddle,
        isFalse,
      );
      expect(find.byType(GlassSurface), findsOneWidget);
      expect(find.byType(IconButton), findsNothing);
      final bounds = tester.getRect(find.byType(AppBar));
      final back = topBarGlassRect(tester, topBarGlassGroup(leading: true));
      final group = topBarGlassRect(tester, topBarGlassGroup(leading: false));
      final title = tester.getRect(find.byWidget(bar.title!));
      expect(back.size, const Size.square(48));
      expect(group.size, const Size(96, 48));
      expect(back.left - bounds.left, 16);
      expect(bounds.right - group.right, 16);
      expect(title.left, greaterThanOrEqualTo(back.right));
      expect(title.right, lessThanOrEqualTo(group.left));
      expect(harness.buttons, hasLength(2));
      for (final view in harness.buttons) {
        expect(view.state['dark'], brightness == Brightness.dark);
        expect(
          view.items.map((i) => i['color']),
          everyElement(tint.toARGB32()),
        );
      }
    }, variant: _ios);
  }

  testWidgets('能力不可用、无设置环境、高对比度、矮栏与自定义底色不创建原生按钮', (tester) async {
    final leading = _back(() {});
    final page = Scaffold(
      appBar: AppTopBar(leading: leading, actions: [leading]),
    );
    IosLiquidGlassPlatform.debugAvailableOverride = false;
    await pumpGlassIsland(tester, page);
    IosLiquidGlassPlatform.debugAvailableOverride = true;
    await pumpGlassIsland(tester, page, withScope: false);
    await pumpGlassIsland(tester, page, highContrast: true);
    await pumpGlassIsland(
      tester,
      Scaffold(appBar: AppTopBar(leading: leading, toolbarHeight: 44)),
    );
    await pumpGlassIsland(
      tester,
      Scaffold(
        appBar: AppTopBar(
          leading: leading,
          backgroundColor: const Color(0xff345678),
        ),
      ),
    );
    expect(harness.buttons, isEmpty);
    expect(find.byWidget(leading), findsOneWidget);
  }, variant: _ios);

  testWidgets('图片上的玻璃栏维持单层模糊，保留原始 Flutter 按钮', (tester) async {
    const color = Color(0xff345678);
    await pumpGlassIsland(
      tester,
      AppPageBackdropScope(
        backdrop: const AppPageBackdrop(
          area: null,
          hasBackground: true,
          hasImage: true,
          pageColor: color,
          solidBarColor: color,
          estimatedColor: color,
        ),
        child: Scaffold(appBar: AppTopBar(leading: _back(() {}))),
      ),
      style: _glass,
    );
    expect(find.byType(GlassSurface), findsOneWidget);
    expect(
      tester.widget<GlassSurface>(find.byType(GlassSurface)).clipForeground,
      isTrue,
    );
    expect(tester.widget<AppBar>(find.byType(AppBar)).clipBehavior, isNull);
    expect(find.byTooltip('Leave'), findsOneWidget);
    expect(harness.buttons, isEmpty);
  }, variant: _ios);

  testWidgets('非 iOS 平台即使探测为真也保留 Flutter', (tester) async {
    await pumpGlassIsland(
      tester,
      Scaffold(appBar: AppTopBar(leading: _back(() {}))),
    );
    expect(find.byTooltip('Leave'), findsOneWidget);
    expect(harness.buttons, isEmpty);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));
}
