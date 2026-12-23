// 通过实际菜单浮层和平台视图创建通道验证材质、形变与交互。UIKit 像素由真机验收。
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/core/services/app_service.dart';
import 'package:node_diary/core/services/ios_liquid_glass_platform.dart';
import 'package:node_diary/ui/widgets/expressive_menu/expressive_menu.dart';
import 'package:node_diary/ui/widgets/expressive_menu/expressive_menu_layout.dart';
import 'package:node_diary/ui/widgets/expressive_menu/expressive_menu_panel.dart';
import 'package:node_diary/ui/widgets/glass/glass_surface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/ios_liquid_glass_harness.dart';

final _ios = TargetPlatformVariant.only(TargetPlatform.iOS);
final _trigger = find.byTooltip('More');
final _native = find.byType(UiKitView);
final _panels = find.byType(ExpressiveMenuPanel);

Widget _button({List<Widget>? items}) => ExpressiveMenuButton(
  tooltip: 'More',
  icon: const FaIcon(FontAwesomeIcons.ellipsisVertical),
  items:
      items ??
      [ExpressiveMenuItem(onPressed: () {}, child: const Text('Edit'))],
);

Future<void> _open(WidgetTester tester) async {
  await tester.tap(_trigger);
  await tester.pumpAndSettle();
}

void _expectSingleLayer(WidgetTester tester) {
  expect(_native, findsOneWidget);
  expect(find.byType(GlassSurface), findsNothing);
  expect(find.byType(BackdropFilter), findsNothing);
  expect(
    tester.widget<UiKitView>(_native).hitTestBehavior,
    PlatformViewHitTestBehavior.transparent,
  );
  expect(
    find.semantics.byPredicate((node) => node.platformViewId != null),
    findsNothing,
  );
  // 菜单是 RenderObject 直接 pushOpacity，检查实际图层才能发现误包了背景的情况。
  final view = tester.layers.whereType<PlatformViewLayer>().single;
  for (var layer = view.parent; layer != null; layer = layer.parent) {
    expect(layer, isNot(isA<ImageFilterLayer>()));
    if (layer is OpacityLayer) expect(layer.alpha, 255);
  }
}

void main() {
  late GlassIslandHarness harness;
  setUp(() => harness = GlassIslandHarness()..install());
  tearDown(IosLiquidGlassPlatform.debugReset);

  for (final brightness in Brightness.values) {
    testWidgets('$brightness 列表更多从按钮长成单层 UIKit，保留选中、禁用与危险动作', (tester) async {
      final log = <String>[];
      await pumpGlassIsland(
        tester,
        _button(
          items: [
            ExpressiveMenuItem(
              selected: true,
              closeOnActivate: false,
              onPressed: () => log.add('pin'),
              child: const Text('Pin'),
            ),
            const ExpressiveMenuItem(onPressed: null, child: Text('Locked')),
            const ExpressiveMenuDivider(),
            ExpressiveMenuItem(
              destructive: true,
              onPressed: () => log.add('delete'),
              child: const Text('Delete'),
            ),
          ],
        ),
        brightness: brightness,
      );
      expect(_native, findsNothing);
      await tester.tap(_trigger);
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 85));
      _expectSingleLayer(tester);
      final growing = tester.getRect(_native);
      await tester.pumpAndSettle();
      final panel = tester.getRect(_panels);
      expect(growing.width, inExclusiveRange(40, panel.width));
      expect(tester.getRect(_native), panel);
      expect(harness.backgrounds, [
        {'dark': brightness == Brightness.dark, 'cornerRadius': 22.0},
      ]);
      expect(harness.buttons, isEmpty);
      final colors = Theme.of(tester.element(_panels)).colorScheme;
      Color? color(String label) => tester
          .renderObject<RenderParagraph>(find.text(label))
          .text
          .style!
          .color;
      expect(color('Pin'), colors.primary);
      expect(color('Delete'), colors.error);
      expect(color('Locked')!.a, closeTo(0.38, 0.01));
      expect(
        tester.getSemantics(find.text('Pin')),
        isSemantics(isButton: true, isSelected: true, hasSelectedState: true),
      );
      expect(
        tester.getSemantics(find.text('Locked')),
        isSemantics(isButton: true, hasEnabledState: true, isEnabled: false),
      );
      await tester.tap(find.text('Locked'));
      await tester.tap(find.text('Pin'));
      await tester.pumpAndSettle();
      expect(log, ['pin']);
      _expectSingleLayer(tester);
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      expect(log, ['pin', 'delete']);
      expect(_native, findsNothing);
      expect(_panels, findsNothing);
    }, variant: _ios);
  }

  testWidgets('二级菜单从触发行展开，收回和重开不再创建玻璃，选择只执行一次', (tester) async {
    var picks = 0;
    await pumpGlassIsland(
      tester,
      _button(
        items: [
          ExpressiveMenuItem(onPressed: () {}, child: const Text('Root')),
          ExpressiveSubmenuItem(
            menuChildren: [
              ExpressiveMenuItem(
                onPressed: () => picks++,
                child: const Text('Large'),
              ),
              ExpressiveMenuItem(onPressed: () {}, child: const Text('Small')),
            ],
            child: const Text('Size'),
          ),
        ],
      ),
      brightness: Brightness.dark,
    );
    await _open(tester);
    final primary = tester.getRect(_native);
    await tester.tap(find.text('Size'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 70));
    _expectSingleLayer(tester);
    final cascade = tester.renderObject<RenderExpressiveMenuCascade>(
      find.byType(ExpressiveMenuCascade),
    );
    expect(
      tester.getRect(_native).height,
      inExclusiveRange(
        cascade.submenuPillRect!.height,
        cascade.submenuRect!.height,
      ),
    );
    await tester.pumpAndSettle();
    _expectSingleLayer(tester);
    expect(
      tester.getRect(_native),
      rectMoreOrLessEquals(tester.getRect(_panels.last), epsilon: 0.01),
    );
    expect(
      tester.getRect(_panels.first).width,
      closeTo(primary.width * 0.95, 0.01),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(_panels, findsOneWidget);
    expect(tester.getRect(_native), primary);
    await tester.tap(find.text('Size'));
    await tester.pumpAndSettle();
    expect(harness.backgrounds, hasLength(1));
    await tester.tap(find.text('Large'));
    await tester.pumpAndSettle();
    expect(picks, 1);
    expect(_panels, findsNothing);
    expect(_native, findsNothing);
  }, variant: _ios);

  testWidgets('iPad 右下角长按 openAt 翻到上方，避开安全区，点外部不穿透', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1194, 834);
    tester.view.padding = const FakeViewPadding(right: 24, bottom: 20);
    addTearDown(tester.view.reset);
    final log = <String>[];
    final anchor = ExpressiveMenuAnchor(
      onOpen: () => log.add('open'),
      onClose: () => log.add('close'),
      menuChildren: [
        ExpressiveMenuItem(
          onPressed: () => log.add('edit'),
          child: const Text('Edit'),
        ),
      ],
      builder: (context, menu, _) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onLongPressStart: (details) => menu.openAt(details.globalPosition),
        child: const SizedBox(width: 240, height: 80),
      ),
    );
    await pumpGlassIsland(
      tester,
      GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => log.add('body'),
        child: Align(alignment: Alignment.bottomRight, child: anchor),
      ),
    );
    const point = Offset(1168, 810);
    await tester.longPressAt(point);
    await tester.pumpAndSettle();
    _expectSingleLayer(tester);
    final panel = tester.getRect(_native);
    expect(panel, tester.getRect(_panels));
    expect(panel.bottom, point.dy);
    expect(panel.right, lessThanOrEqualTo(1194 - 24 - 8));
    await tester.tapAt(const Offset(100, 100));
    await tester.pumpAndSettle();
    expect(log, ['open', 'close']);
    await tester.longPressAt(point);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
    expect(log, ['open', 'close', 'open', 'edit', 'close']);
  }, variant: _ios);

  testWidgets('关闭总开关冷启动不创建原生视图，菜单开着时切换不换掉前景', (tester) async {
    SharedPreferences.setMockInitialValues({
      'app.settings.ios_liquid_glass': '{"enabled":false}',
    });
    await pumpGlassIsland(tester, _button());
    await _open(tester);
    expect(harness.backgrounds, isEmpty);
    expect(tester.widget<GlassSurface>(find.byType(GlassSurface)).blur, isTrue);
    final content = tester.element(_panels);
    final settings = await ProviderScope.containerOf(
      content,
      listen: false,
    ).read(settingsServiceProvider.future);
    await settings.setIosLiquidGlassEnabled(true);
    await tester.pumpAndSettle();
    _expectSingleLayer(tester);
    expect(tester.element(_panels), same(content));
    await settings.setIosLiquidGlassEnabled(false);
    await tester.pumpAndSettle();
    expect(_native, findsNothing);
    expect(tester.element(_panels), same(content));
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
    expect(_panels, findsNothing);
  }, variant: _ios);

  for (final (scenario, platform) in [
    ('旧 iOS', TargetPlatform.iOS),
    ('其他平台', TargetPlatform.android),
    ('高对比度', TargetPlatform.iOS),
    ('减少动态效果', TargetPlatform.iOS),
  ]) {
    testWidgets('$scenario 不创建 UIKit，保留可操作的 Flutter 回退', (tester) async {
      final reduced = scenario == '减少动态效果';
      final contrast = scenario == '高对比度';
      if (scenario == '旧 iOS') {
        IosLiquidGlassPlatform.debugAvailableOverride = false;
      }
      await pumpGlassIsland(
        tester,
        MediaQuery(
          data: MediaQueryData(
            disableAnimations: reduced,
            highContrast: contrast,
          ),
          child: _button(),
        ),
      );
      await tester.tap(_trigger);
      if (reduced) {
        await tester.pump();
      } else {
        await tester.pumpAndSettle();
      }
      expect(harness.backgrounds, isEmpty);
      final glass = tester.widget<GlassSurface>(find.byType(GlassSurface));
      expect(glass.blur, !(contrast || reduced));
      if (contrast || reduced) expect(glass.fill.a, 1);
      if (reduced) expect(glass.progress, 1);
      await tester.tap(find.text('Edit'));
      if (reduced) {
        await tester.pump();
        expect(_panels, findsNothing);
      }
      await tester.pumpAndSettle();
      expect(_panels, findsNothing);
    }, variant: TargetPlatformVariant.only(platform));
  }
}
