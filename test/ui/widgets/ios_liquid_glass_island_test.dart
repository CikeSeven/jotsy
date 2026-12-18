import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/core/database/mind_map/mind_map_document.dart';
import 'package:node_diary/core/services/app_service.dart';
import 'package:node_diary/core/services/ios_liquid_glass_platform.dart';
import 'package:node_diary/ui/ai/sections/chat/ai_chat_top_bar.dart';
import 'package:node_diary/ui/app_surface/models/app_glass_style.dart';
import 'package:node_diary/ui/app_surface/models/app_surface_enums.dart';
import 'package:node_diary/ui/mind_maps/controllers/mind_map_editing_controller.dart';
import 'package:node_diary/ui/mind_maps/widgets/mind_map_view_switch.dart';
import 'package:node_diary/ui/widgets/floating_top_bar/floating_action_island.dart';
import 'package:node_diary/ui/widgets/floating_top_bar/floating_island.dart';
import 'package:node_diary/ui/widgets/floating_top_bar/floating_top_bar.dart';
import 'package:node_diary/ui/widgets/floating_top_bar/floating_top_bar_host.dart';
import 'package:node_diary/ui/widgets/glass/glass_surface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/ios_liquid_glass_harness.dart';

const _glass = AppGlassStyle(mode: AppGlassMode.glass);
const _label = FloatingIslandLabel(child: Text('Archived'));
final _ios = TargetPlatformVariant.only(TargetPlatform.iOS);
final _native = find.byType(UiKitView);

void main() {
  late GlassIslandHarness harness;
  setUp(() {
    harness = GlassIslandHarness()..install();
  });
  tearDown(IosLiquidGlassPlatform.debugReset);

  for (final brightness in Brightness.values) {
    testWidgets('返回圆岛与单颗三键胶囊保留按钮语义和空隙穿透（${brightness.name}）', (tester) async {
      final taps = <String>[];
      const actions = ['Source', 'Publish', 'Share'];
      await pumpGlassIsland(
        tester,
        FloatingTopBarHost(
          leading: FloatingBackIsland(onPressed: () => taps.add('Back')),
          trailing: FloatingActionIsland.buttons(
            buttons: [
              for (final label in actions)
                FloatingIslandButton(
                  id: label.toLowerCase(),
                  tooltip: label,
                  onPressed: () => taps.add(label),
                  icon: const FaIcon(FontAwesomeIcons.pen, size: 16),
                ),
            ],
          ),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => taps.add('page'),
            child: const SizedBox.expand(),
          ),
        ),
        brightness: brightness,
      );
      expect(harness.backgrounds, isEmpty);
      expect(harness.buttons, hasLength(2));
      final left = harness.buttons.singleWhere((v) => v.state['back'] == true);
      final right = harness.buttons.singleWhere(
        (v) => v.state['back'] == false,
      );
      for (final group in harness.buttons) {
        expect(group.initial['dark'], brightness == Brightness.dark);
        expect(group.initial['rtl'], isFalse);
        for (final item in group.items) {
          expect(item['enabled'], isTrue);
          expect(
            item['color'],
            isA<int>().having((v) => v >>> 24, 'alpha', greaterThan(0)),
          );
          expect(item['size'], isA<double>());
          expect(item['fontFamily'], endsWith('FontAwesomeSolid'));
        }
      }
      expect(
        left.items.single['codePoint'],
        FontAwesomeIcons.angleLeft.codePoint,
      );
      expect(left.items.single['size'], 18);
      expect(left.items.single['label'], 'Back');
      expect(right.items.map((e) => e['label']), actions);
      expect(
        right.items.map((e) => e['id']),
        actions.map((s) => s.toLowerCase()),
      );
      expect(right.items.map((e) => e['size']), everyElement(16));
      expect(_native, findsNWidgets(2));
      final back = find.byType(FloatingBackIsland);
      final actionsIsland = find.byType(FloatingActionIsland);
      expect(tester.getSize(back), const Size.square(48));
      expect(tester.getSize(actionsIsland), const Size(144, 48));
      for (final island in [back, actionsIsland]) {
        final material = find.descendant(of: island, matching: _native);
        expect(topBarGlassRect(tester, material), tester.getRect(island));
        expect(
          tester
              .getRect(material)
              .contains(tester.getBottomLeft(island) + const Offset(12, 4)),
          isTrue,
        );
      }
      // 按钮交互和语义都交给原生视图，Flutter 不能再覆盖可点击控件。
      expect(
        find.semantics.byPredicate((node) => node.platformViewId != null),
        findsNWidgets(2),
      );
      expect(find.byType(IconButton), findsNothing);
      expect(find.byType(FaIcon), findsNothing);
      await tester.tap(back);
      await tester.tap(actionsIsland);
      expect(taps, isEmpty);
      await left.send('onAction', left.items.single['id']);
      for (final item in right.items) {
        await right.send('onAction', item['id']);
      }
      // 两颗岛的外接矩形角落和中间空白都属于页面，不能被平台视图盖住。
      final circle = tester.getRect(back);
      final capsule = tester.getRect(actionsIsland);
      await tester.tapAt(circle.topLeft + const Offset(1, 1));
      await tester.tapAt(capsule.topRight + const Offset(-1, 1));
      await tester.tapAt(capsule.bottomCenter + const Offset(0, 6));
      await tester.tapAt((circle.centerRight + capsule.centerLeft) / 2);
      expect(taps, ['Back', ...actions, 'page', 'page', 'page', 'page']);
    }, variant: _ios);

    testWidgets('原生岛中途反向不穿过状态栏、不重建视图（${brightness.name}）', (tester) async {
      final reveal = ValueNotifier<double>(1);
      addTearDown(reveal.dispose);
      const safe = EdgeInsets.only(top: 62);
      await pumpGlassIsland(
        tester,
        MediaQuery(
          data: const MediaQueryData(padding: safe, viewPadding: safe),
          child: Align(
            alignment: Alignment.topCenter,
            child: FloatingTopBar(
              leading: const FloatingBackIsland(),
              middle: _label,
              reveal: Animation.fromValueListenable(reveal),
            ),
          ),
        ),
        brightness: brightness,
      );
      final clip = find
          .descendant(
            of: find.byType(FloatingTopBar),
            matching: find.byType(ClipRect),
          )
          .first;
      final button = find.byType(FloatingBackIsland);
      final rest = tester.getRect(button);
      expect(rest.top, safe.top + FloatingTopBar.islandGap);
      for (final progress in [0.6, 0.2, 0.7, 0.0, 0.5, 1.0]) {
        reveal.value = progress;
        await tester.pump();
        final shape = tester
            .widget<ClipRect>(clip)
            .clipper!
            .getClip(tester.getSize(clip));
        expect(shape.top, safe.top);
        expect(shape.bottom, greaterThan(rest.bottom));
        if (progress == 0.5) {
          final clipped = tester.getRect(button).center;
          expect(clipped.dy, lessThan(safe.top));
          expect(button.hitTestable(), findsNothing);
        }
      }
      expect(tester.getRect(button), rest);
      expect(harness.buttons, hasLength(1));
      expect(harness.backgrounds, hasLength(1));
    }, variant: _ios);
  }

  testWidgets('顶栏显隐不重建平台视图、不打断输入法，收起后标题退出读屏', (tester) async {
    final focus = FocusNode();
    final controller = TextEditingController();
    addTearDown(focus.dispose);
    addTearDown(controller.dispose);
    await pumpGlassIsland(
      tester,
      FloatingTopBarHost(
        hideOnScroll: true,
        title: 'Diary',
        onTitleTap: () {},
        child: Center(
          child: TextField(focusNode: focus, controller: controller),
        ),
      ),
    );
    final field = find.byType(TextField);
    final title = find.semantics.byLabel('Diary');
    final rest = tester.getRect(_native);
    await tester.showKeyboard(field);
    const composing = TextEditingValue(
      text: '今天shi',
      selection: TextSelection.collapsed(offset: 5),
      composing: TextRange(start: 2, end: 5),
    );
    tester.testTextInput.updateEditingValue(composing);
    await tester.pump();
    expect(title, findsOne);
    for (final visible in [false, true]) {
      FloatingTopBarRevealNotification(
        revealed: visible,
      ).dispatch(tester.element(field));
      await tester.pumpAndSettle();
      expect(title, visible ? findsOne : findsNothing);
      expect(focus.hasPrimaryFocus, isTrue);
      expect(tester.testTextInput.isVisible, isTrue);
      expect(controller.value, composing);
      if (!visible) {
        expect(
          tester.getRect(find.byType(FloatingIsland)).bottom,
          lessThanOrEqualTo(0),
        );
      }
    }
    expect(tester.getRect(_native), rest);
    expect(harness.backgrounds, hasLength(1));
  }, variant: _ios);

  testWidgets('导图切换岛保留内边距，换明暗只重建原生背景、不重挂前景', (tester) async {
    final controller = MindMapEditingController(MindMapDocument.blank());
    addTearDown(controller.dispose);
    final island = MindMapViewSwitch(controller: controller);
    await pumpGlassIsland(tester, island, style: _glass);
    expect(
      topBarGlassRect(tester, _native).size,
      const Size(MindMapViewSwitch.width, 48),
    );
    expect(find.byType(BackdropFilter), findsNothing);
    final outline = find.byTooltip('Outline');
    final foreground = tester.element(outline);
    await tester.tap(outline);
    await tester.pumpAndSettle();
    expect(controller.outlineView, isTrue);
    expect(harness.backgrounds.single['dark'], isFalse);

    await pumpGlassIsland(
      tester,
      island,
      style: _glass,
      brightness: Brightness.dark,
    );
    expect(harness.backgrounds.map((params) => params['dark']), [false, true]);
    expect(_native, findsOneWidget);
    expect(tester.element(outline), same(foreground));
    await tester.tap(find.byTooltip('Map'));
    await tester.pumpAndSettle();
    expect(controller.outlineView, isFalse);
  }, variant: _ios);

  testWidgets('运行中获得系统能力和切换总开关时，就地切换标题岛与原 Flutter 玻璃', (tester) async {
    IosLiquidGlassPlatform.debugAvailableOverride = null;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('com.jotsy.diary/ios_liquid_glass'),
      (call) async => call.method == 'isAvailable',
    );
    var taps = 0;
    await pumpGlassIsland(
      tester,
      FloatingTitleChip(
        title: 'Diary',
        visible: true,
        semanticsLabel: 'Entry 3 of 7',
        onTap: () => taps++,
      ),
      style: _glass,
    );
    final original = tester.getRect(find.byType(FloatingIsland));
    final settings = await ProviderScope.containerOf(
      tester.element(find.byType(FloatingIsland)),
      listen: false,
    ).read(settingsServiceProvider.future);
    expect(harness.backgrounds, isEmpty);
    expect(tester.widget<GlassSurface>(find.byType(GlassSurface)).blur, isTrue);

    await IosLiquidGlassPlatform.initialize();
    await tester.pumpAndSettle();
    expect(topBarGlassRect(tester, _native), original);
    expect(find.byType(GlassSurface), findsNothing);
    await tester.tap(find.bySemanticsLabel('Entry 3 of 7'));
    expect(taps, 1);

    await settings.setIosLiquidGlassEnabled(false);
    await tester.pumpAndSettle();
    expect(_native, findsNothing);
    expect(tester.widget<GlassSurface>(find.byType(GlassSurface)).blur, isTrue);
    await settings.setIosLiquidGlassEnabled(true);
    await tester.pumpAndSettle();
    expect(topBarGlassRect(tester, _native), original);
    expect(harness.backgrounds, hasLength(2));
  }, variant: _ios);

  testWidgets('AI 操作岛原地伸缩，收起新对话后忽略迟到点击', (tester) async {
    var started = 0;
    Widget actions(bool blank) => AiChatActionsIsland(
      docked: false,
      blank: blank,
      onHistory: () {},
      onNewChat: () => started++,
      onSettings: () {},
    );
    await pumpGlassIsland(tester, actions(true));
    expect(topBarGlassRect(tester, _native).size, const Size.square(48));
    await pumpGlassIsland(tester, actions(false));
    expect(topBarGlassRect(tester, _native).size, const Size(96, 48));
    final group = harness.buttons.single;
    final newChat = group.items.singleWhere(
      (item) => item['label'] == 'New chat',
    );
    final oldNewChat = group.actionEvent(newChat['id'] as String);
    await group.send('onAction', oldNewChat);
    expect(started, 1);
    await pumpGlassIsland(tester, actions(true));
    expect(topBarGlassRect(tester, _native).size, const Size.square(48));
    expect(group.items, hasLength(1));
    expect(group.items.single['id'], isNot(newChat['id']));
    await group.send('onAction', oldNewChat);
    expect(started, 1);
    await pumpGlassIsland(tester, actions(false));
    await group.send('onAction', oldNewChat);
    expect(started, 1);
    await group.send('onAction', newChat['id']);
    expect(started, 2);
    expect(harness.buttons.single, same(group));
    expect(harness.backgrounds, isEmpty);
  }, variant: _ios);

  testWidgets('已关闭总开关时首帧不会短暂创建原生岛，经典样式仍然生效', (tester) async {
    SharedPreferences.setMockInitialValues({
      'app.settings.ios_liquid_glass': '{"enabled":false}',
    });
    await pumpGlassIsland(tester, _label);
    expect(harness.backgrounds, isEmpty);
    final material = tester.widget<Material>(
      find.descendant(
        of: find.byType(FloatingIsland),
        matching: find.byType(Material),
      ),
    );
    expect(material.shape, isA<StadiumBorder>());
    expect(material.color?.a, 1);
  }, variant: _ios);

  testWidgets('高对比度时封存标题岛不模糊，保留不透明底色', (tester) async {
    await pumpGlassIsland(tester, _label, style: _glass, highContrast: true);
    expect(harness.backgrounds, isEmpty);
    expect(_native, findsNothing);
    final glass = tester.widget<GlassSurface>(find.byType(GlassSurface));
    expect(glass.blur, isFalse);
    expect(glass.fill.a, 1);
  }, variant: _ios);

  testWidgets('没有 ProviderScope 的独立浮岛仍可使用原版材质', (tester) async {
    await pumpGlassIsland(tester, _label, withScope: false);
    expect(find.text('Archived'), findsOneWidget);
    expect(_native, findsNothing);
    expect(harness.backgrounds, isEmpty);
  }, variant: _ios);

  testWidgets('非 iOS 平台即使探测为支持也不创建原生浮岛', (tester) async {
    await pumpGlassIsland(tester, _label, style: _glass);
    expect(harness.buttons, isEmpty);
    expect(harness.backgrounds, isEmpty);
    expect(_native, findsNothing);
    expect(tester.widget<GlassSurface>(find.byType(GlassSurface)).blur, isTrue);
    await pumpGlassIsland(tester, const FloatingBackIsland());
    expect(find.byTooltip('Back'), findsOneWidget);
    expect(harness.buttons, isEmpty);
    expect(harness.backgrounds, isEmpty);
  }, variant: TargetPlatformVariant.all(excluding: {TargetPlatform.iOS}));
}
