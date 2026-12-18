// 用实际悬浮入场、编辑器与内联面板验证 UIKit 材质接入。只模拟平台通道，
// 不用假工具栏替代焦点、组字或面板高度的真实状态机。
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart'
    show PlatformViewHitTestBehavior, RenderUiKitView;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/services/app_service.dart';
import 'package:node_diary/core/services/diary_media_storage_service.dart';
import 'package:node_diary/core/services/ios_liquid_glass_platform.dart';
import 'package:node_diary/ui/app_surface/models/app_glass_style.dart';
import 'package:node_diary/ui/app_surface/models/app_surface_enums.dart';
import 'package:node_diary/ui/diaries/widgets/diary_color_panel/diary_color_hex_input.dart';
import 'package:node_diary/ui/diaries/widgets/diary_floating_toolbar_surface.dart';
import 'package:node_diary/ui/diaries/widgets/diary_mobile_toolbar.dart';
import 'package:node_diary/ui/settings/sections/app_surface/app_surface_preview_parts.dart';
import 'package:node_diary/ui/widgets/glass/glass_surface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../support/diary_color_panel_harness.dart';
import '../../../support/ios_liquid_glass_harness.dart';

const _glass = AppGlassStyle(mode: AppGlassMode.glass);
const _sample = DiaryFloatingToolbarSurface(child: Text('Toolbar'));
final _ios = TargetPlatformVariant.only(TargetPlatform.iOS);
final _surface = find.byType(DiaryFloatingToolbarSurface);
final _native = find.byType(UiKitView);

void main() {
  setUpAll(loadColorPanelFonts);
  late GlassIslandHarness harness;
  setUp(() {
    harness = GlassIslandHarness()..install();
  });
  tearDown(IosLiquidGlassPlatform.debugReset);

  testWidgets('非编辑行的原生外壳仅提供 18 dp 背景，不拦截触摸或增加读屏节点', (tester) async {
    await pumpGlassIsland(tester, _sample);
    final view = tester.widget<UiKitView>(_native);
    expect(view.viewType, glassIslandType);
    expect(view.hitTestBehavior, PlatformViewHitTestBehavior.transparent);
    expect(
      find.semantics.byPredicate((node) => node.platformViewId != null),
      findsNothing,
    );
    expect(
      tester
          .hitTestOnBinding(tester.getCenter(_native))
          .path
          .any((entry) => entry.target is RenderUiKitView),
      isFalse,
    );
    expect(harness.backgrounds, [
      {'dark': false, 'cornerRadius': 18.0},
    ]);
    expect(harness.backgrounds.single['cornerRadius'], isA<double>());
    expect(harness.buttons, isEmpty);
  }, variant: _ios);

  testWidgets('探测迟到与总开关切换保留已展开的自定义颜色面板、焦点和组字', (tester) async {
    IosLiquidGlassPlatform.debugAvailableOverride = null;
    final reply = Completer<bool>();
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('com.jotsy.diary/ios_liquid_glass'),
      (call) async {
        expect(call.method, 'isAvailable');
        return reply.future;
      },
    );
    final probe = IosLiquidGlassPlatform.initialize();
    final panel = await pumpColorPanel(
      tester,
      wrapToolbar: withDiaryToolbarPresence,
    );
    final settings = await ProviderScope.containerOf(
      tester.element(_surface),
      listen: false,
    ).read(settingsServiceProvider.future);
    panel.editorFocus.requestFocus();
    await tester.pump();
    await openTextColorPanel(tester);
    await tester.tap(find.text('自定义'));
    await tester.pumpAndSettle();
    final field = find.descendant(
      of: find.byType(DiaryColorHexField),
      matching: find.byType(TextField),
    );
    await tester.tap(field);
    await tester.pumpAndSettle();
    const composing = TextEditingValue(
      text: 'a1ni',
      selection: TextSelection.collapsed(offset: 4),
      composing: TextRange(start: 2, end: 4),
    );
    tester.testTextInput.updateEditingValue(composing);
    await tester.pump();
    final input = tester.widget<TextField>(field);
    final toolbar = tester.state(find.byType(DiaryFloatingToolbar));
    final expanded = tester.getRect(_surface);
    expect(input.controller!.value, composing);
    expect(input.focusNode!.hasPrimaryFocus, isTrue);
    expect(harness.buttons, isEmpty);
    expect(_native, findsNothing);
    tester.testTextInput.log.clear();

    Future<void> checkInput({required bool native}) async {
      await tester.pumpAndSettle();
      expect(_native, native ? findsOneWidget : findsNothing);
      expect(
        find.byTooltip(colorPanelTextTool),
        native ? findsNothing : findsOneWidget,
      );
      if (native) {
        expect(tester.widget<UiKitView>(_native).viewType, glassButtonsType);
        expect(harness.buttons.last.item('text_color')['selected'], isTrue);
      }
      expect(tester.state(find.byType(DiaryFloatingToolbar)), same(toolbar));
      expect(tester.getRect(_surface), expanded);
      expect(field, findsOneWidget);
      expect(input.focusNode!.hasPrimaryFocus, isTrue);
      expect(tester.testTextInput.isVisible, isTrue);
      expect(input.controller!.value, composing);
      expect(panel.edits, 0);
    }

    reply.complete(true);
    await probe;
    await checkInput(native: true);
    for (final native in [false, true]) {
      await settings.setIosLiquidGlassEnabled(native);
      await checkInput(native: native);
    }
    expect(harness.buttons.where((view) => view.isToolbar), hasLength(2));
    expect(
      tester.testTextInput.log.map((call) => call.method),
      isNot(
        anyOf(
          contains('TextInput.clearClient'),
          contains('TextInput.setClient'),
          contains('TextInput.hide'),
        ),
      ),
    );
  }, variant: _ios);

  testWidgets('图片移入更多后撤销旧原生菜单，常驻行仍用 UIKit，面板内用 Flutter 选来源', (tester) async {
    final picked = <DiaryMediaKind>[];
    final captured = <DiaryMediaKind>[];
    final panel = await pumpColorPanel(
      tester,
      order: const [DiaryToolbarItem.image],
      onCameraPressed: captured.add,
      onMediaPressed: picked.add,
      wrapToolbar: withDiaryToolbarPresence,
    );
    final row = harness.buttons.single;
    final oldCapture = (row.item('image')['menu'] as List).last['id'];
    await pumpColorPanel(
      tester,
      reuse: panel,
      order: kDefaultDiaryToolbarOrder,
      onCameraPressed: captured.add,
      onMediaPressed: picked.add,
      wrapToolbar: withDiaryToolbarPresence,
    );
    expect(tester.widget<UiKitView>(_native).viewType, glassButtonsType);
    expect(harness.buttons.single, same(row));
    expect(row.items.map((item) => item['id']), isNot(contains('image')));
    expect(row.item('more').containsKey('menu'), isFalse);
    await row.send('onMenuAction', oldCapture);
    await row.send('onAction', 'more');
    await tester.pumpAndSettle();
    expect(captured, isEmpty);
    await tester.tap(find.byTooltip('插入图片'));
    await tester.pumpAndSettle();
    expect(find.text('从相册选择'), findsOneWidget);
    await tester.tap(find.text('拍照'));
    await tester.pumpAndSettle();
    expect(captured, [DiaryMediaKind.image]);
    expect(picked, isEmpty);
  }, variant: _ios);

  testWidgets('明暗切换只替换 UIKit 背景，不叠加用户设置的 Flutter 玻璃', (tester) async {
    await pumpGlassIsland(tester, _sample, style: _glass);
    final foreground = tester.element(find.text('Toolbar'));
    await pumpGlassIsland(
      tester,
      _sample,
      style: _glass,
      brightness: Brightness.dark,
    );
    expect(tester.element(find.text('Toolbar')), same(foreground));
    expect(find.byType(GlassSurface), findsNothing);
    expect(harness.backgrounds, [
      {'dark': false, 'cornerRadius': 18.0},
      {'dark': true, 'cornerRadius': 18.0},
    ]);
  }, variant: _ios);

  testWidgets('设置里的工具栏样条按经典或 Flutter 玻璃预览，不创建平台视图', (tester) async {
    const preview = AppSurfacePreviewToolbar();
    await pumpGlassIsland(tester, preview);
    final material = tester.widget<Material>(
      find.descendant(of: _surface, matching: find.byType(Material)),
    );
    expect(material.elevation, 8);
    expect(material.borderRadius, BorderRadius.circular(18));
    await pumpGlassIsland(tester, preview, style: _glass);
    expect(tester.widget<GlassSurface>(find.byType(GlassSurface)).blur, isTrue);
    expect(harness.backgrounds, isEmpty);
    expect(harness.buttons, isEmpty);
  }, variant: _ios);

  testWidgets('高对比度保留不透明无模糊的 Flutter 工具栏', (tester) async {
    await pumpGlassIsland(tester, _sample, style: _glass, highContrast: true);
    final glass = tester.widget<GlassSurface>(find.byType(GlassSurface));
    expect(glass.blur, isFalse);
    expect(glass.fill.a, 1);
    expect(harness.backgrounds, isEmpty);
  }, variant: _ios);

  testWidgets('总开关已关闭时首帧也不创建原生背景', (tester) async {
    SharedPreferences.setMockInitialValues({
      'app.settings.ios_liquid_glass': '{"enabled":false}',
    });
    await pumpColorPanel(tester, wrapToolbar: withDiaryToolbarPresence);
    expect(harness.buttons, isEmpty);
    expect(harness.backgrounds, isEmpty);
    await openTextColorPanel(tester);
    expect(find.text('自定义'), findsOneWidget);
    expect(harness.buttons, isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
    await pumpGlassIsland(tester, _sample, style: _glass);
    expect(tester.widget<GlassSurface>(find.byType(GlassSurface)).blur, isTrue);
    expect(harness.backgrounds, isEmpty);
  }, variant: _ios);

  testWidgets('无 ProviderScope 或系统不支持时仍可使用经典工具栏', (tester) async {
    await pumpGlassIsland(tester, _sample, withScope: false);
    expect(find.text('Toolbar'), findsOneWidget);
    IosLiquidGlassPlatform.debugAvailableOverride = false;
    await pumpGlassIsland(tester, _sample);
    expect(find.text('Toolbar'), findsOneWidget);
    expect(harness.backgrounds, isEmpty);
  }, variant: _ios);

  testWidgets('非 iOS 平台继续使用 Flutter 玻璃', (tester) async {
    await pumpGlassIsland(tester, _sample, style: _glass);
    expect(tester.widget<GlassSurface>(find.byType(GlassSurface)).blur, isTrue);
    expect(harness.backgrounds, isEmpty);
  }, variant: TargetPlatformVariant.all(excluding: {TargetPlatform.iOS}));
}
