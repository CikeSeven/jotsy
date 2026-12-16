import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/app/theme/expressive_motion.dart';
import 'package:node_diary/core/services/app_service.dart';
import 'package:node_diary/core/services/ios_liquid_glass_platform.dart';
import 'package:node_diary/ui/app_surface/models/app_glass_style.dart';
import 'package:node_diary/ui/app_surface/widgets/app_glass_scope.dart';
import 'package:node_diary/ui/app_surface/widgets/on_glass.dart';
import 'package:node_diary/ui/widgets/app_modal/app_modal_bottom_sheet.dart';
import 'package:node_diary/ui/widgets/glass/glass_surface.dart';
import 'package:node_diary/ui/widgets/glass/ios_liquid_glass_surface.dart';
import 'package:node_diary/ui/widgets/keyboard_visibility.dart';

import '../../../support/expressive_test_theme.dart';
import '../../../support/ios_liquid_glass_harness.dart';
import 'app_modal_test_harness.dart';

final _ios = TargetPlatformVariant.only(TargetPlatform.iOS);
final _native = find.byType(UiKitView);
final _handle = find.byType(AppGlassSheetDragHandle);
final _sheet = find.byType(BottomSheet);
final _flutter = find.byType(GlassSurface);

void main() {
  late GlassIslandHarness harness;
  late ValueNotifier<bool> contrast;
  late ValueNotifier<bool> allowed;
  late Future<String?> result;

  setUp(() {
    harness = GlassIslandHarness()..install();
    contrast = ValueNotifier(false);
    allowed = ValueNotifier(true);
  });
  tearDown(() {
    contrast.dispose();
    allowed.dispose();
    IosLiquidGlassPlatform.debugReset();
  });

  // 设置、对比度和材质均在 Navigator 之上。只模拟平台视图通道，走真实
  // MaterialApp、路由、平台视图创建参数、手势和系统输入连接。
  Future<void> open(
    WidgetTester tester, {
    Brightness brightness = Brightness.light,
    AppGlassStyle style = AppGlassStyle.defaults,
    bool enabled = true,
    bool lockable = false,
    bool enableDrag = true,
    bool isDismissible = true,
    bool? showDragHandle,
    WidgetBuilder? builder,
    bool settle = true,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 800);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: expressiveTestTheme(brightness),
          builder: (_, child) => ValueListenableBuilder(
            valueListenable: contrast,
            child: AppGlassScope(style: style, child: child!),
            builder: (context, value, navigator) => MediaQuery(
              data: MediaQuery.of(context).copyWith(highContrast: value),
              child: navigator!,
            ),
          ),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () {
                  result = showAppModalBottomSheet<String>(
                    context: context,
                    isScrollControlled: true,
                    useSafeArea: true,
                    showDragHandle: showDragHandle,
                    enableDrag: enableDrag,
                    isDismissible: isDismissible,
                    canDismiss: lockable ? allowed : null,
                    builder:
                        builder ??
                        (context) => SizedBox(
                          height: 220,
                          child: Center(
                            child: TextButton(
                              onPressed: () =>
                                  Navigator.of(context).pop('picked'),
                              child: const Text('pick'),
                            ),
                          ),
                        ),
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    final container = ProviderScope.containerOf(
      tester.element(find.text('open')),
      listen: false,
    );
    final settings = await container.read(settingsServiceProvider.future);
    if (!enabled) await settings.setIosLiquidGlassEnabled(false);
    await tester.pumpAndSettle();
    await tester.tap(find.text('open'));
    await tester.pump();
    if (settle) await tester.pumpAndSettle();
  }

  for (final brightness in Brightness.values) {
    testWidgets('单层 UIKit 只圆上沿，前景可点并返回结果（${brightness.name}）', (tester) async {
      final dark = brightness == Brightness.dark;
      await open(
        tester,
        brightness: brightness,
        style: dark ? kGlassStyle : AppGlassStyle.defaults,
        settle: false,
      );
      await tester.pump(const Duration(milliseconds: 90));
      expect(_native, findsOneWidget);
      expect(hasOpacityAncestor(_native), isFalse);
      await tester.pumpAndSettle();
      expect(harness.backgrounds, [
        {'dark': dark, 'cornerRadius': 32.0, 'topCornersOnly': true},
      ]);
      expect(_native, findsOneWidget);
      expect(_flutter, findsNothing);
      expect(find.byType(BackdropFilter), findsNothing);
      expect(
        find.semantics.byPredicate((node) => node.platformViewId != null),
        findsNothing,
      );
      final sheet = tester.widget<BottomSheet>(_sheet);
      expect(sheet.backgroundColor, Colors.transparent);
      expect(sheet.elevation, 0);
      expect(sheet.showDragHandle, isFalse);
      final surface = find.byType(IosLiquidGlassSurface);
      final rect = tester.getRect(surface);
      expect(tester.getRect(_native), rect);
      final foreground = find
          .descendant(of: surface, matching: find.byType(Material))
          .first;
      expect(
        (tester.widget<Material>(foreground).shape! as RoundedRectangleBorder)
            .borderRadius,
        const BorderRadius.vertical(top: Radius.circular(32)),
      );
      expect(
        tester.getRect(_handle),
        Rect.fromCenter(
          center: rect.topCenter + const Offset(0, 24),
          width: 48,
          height: 48,
        ),
      );
      expect(
        tester.getSize(
          find.descendant(of: _handle, matching: find.byType(Container)),
        ),
        const Size(32, 4),
      );
      expect(OnGlass.of(tester.element(find.text('pick'))), isTrue);
      await tester.tap(find.text('pick'));
      await tester.pumpAndSettle();
      expect(await result, 'picked');
      expect(_sheet, findsNothing);
    }, variant: _ios);
  }

  testWidgets('自定义原生玻璃面板轻遮罩，落稳前只向上回弹不露底缝', (tester) async {
    await open(tester, settle: false);
    final route = topRoute(tester, _native)! as ModalBottomSheetRoute<String>;
    expect(route.barrierColor.a, lessThan(0.2));
    await tester.pump(ExpressiveMotion.long * 0.7);
    final peak = tester.getRect(_native);
    await tester.pumpAndSettle();
    final rest = tester.getRect(_native);
    expect(peak.top, lessThan(rest.top));
    expect(peak.bottom, greaterThanOrEqualTo(rest.bottom));
    Navigator.pop(tester.element(_native));
    await tester.pumpAndSettle();
  }, variant: _ios);

  testWidgets('减少动态效果时原生面板不播放进出场动画', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await open(tester);
    final route = topRoute(tester, _native)! as ModalBottomSheetRoute<String>;
    expect(route.transitionDuration, Duration.zero);
    expect(route.reverseTransitionDuration, Duration.zero);
    Navigator.pop(tester.element(_native));
    await tester.pumpAndSettle();
    expect(await result, isNull);
  }, variant: _ios);

  for (final scenario in [
    (name: '不支持', available: false, enabled: true, high: false),
    (name: '开关关闭', available: true, enabled: false, high: false),
    (name: '高对比度', available: true, enabled: true, high: true),
  ]) {
    for (final glass in [false, true]) {
      testWidgets('${scenario.name}：不创建 UIKit，按面板设置回退（glass=$glass）', (
        tester,
      ) async {
        IosLiquidGlassPlatform.debugAvailableOverride = scenario.available;
        contrast.value = scenario.high;
        await open(
          tester,
          enabled: scenario.enabled,
          style: glass ? kGlassStyle : AppGlassStyle.defaults,
        );
        expect(harness.backgrounds, isEmpty);
        expect(_native, findsNothing);
        expect(_flutter, glass ? findsOneWidget : findsNothing);
        if (glass) {
          expect(
            tester.widget<BackdropFilter>(find.byType(BackdropFilter)).enabled,
            !scenario.high,
          );
        } else {
          expect(tester.widget<BottomSheet>(_sheet).showDragHandle, isTrue);
        }
        await tester.tapAt(const Offset(10, 100));
        await tester.pumpAndSettle();
        expect(_sheet, findsNothing);
      }, variant: _ios);
    }
  }

  for (final glass in [false, true]) {
    testWidgets('键盘、锁定和高对比度往返保留焦点和组字（glass=$glass）', (tester) async {
      await open(
        tester,
        style: glass ? kGlassStyle : AppGlassStyle.defaults,
        lockable: true,
        builder: (_) => const KeyboardInsetPadding(child: TextField()),
      );
      final field = find.byType(TextField);
      final input = tester.state<EditableTextState>(find.byType(EditableText));
      await tester.tap(field);
      await tester.pumpAndSettle();
      const composing = TextEditingValue(
        text: 'ni',
        selection: TextSelection.collapsed(offset: 2),
        composing: TextRange(start: 0, end: 2),
      );
      tester.testTextInput.updateEditingValue(composing);
      for (final bottom in [100.0, 300.0]) {
        tester.view.viewInsets = FakeViewPadding(bottom: bottom);
        await tester.pumpAndSettle();
        expect(tester.getRect(field).bottom, 800 - bottom);
        expect(tester.getRect(_native).bottom, 800);
      }
      expect(harness.backgrounds, hasLength(1));
      for (final high in [true, false]) {
        contrast.value = high;
        await tester.pumpAndSettle();
        expect(_native, high ? findsNothing : findsOneWidget);
        expect(_flutter, high && glass ? findsOneWidget : findsNothing);
        if (high && glass) {
          expect(tester.widget<GlassSurface>(_flutter).fill.a, 1);
          expect(
            tester.widget<BackdropFilter>(find.byType(BackdropFilter)).enabled,
            isFalse,
          );
        } else if (high) {
          expect(tester.widget<BottomSheet>(_sheet).backgroundColor!.a, 1);
          expect(tester.widget<BottomSheet>(_sheet).showDragHandle, isTrue);
        }
        for (final unlocked in [false, true]) {
          allowed.value = unlocked;
          await tester.pumpAndSettle();
          expect(tester.state(find.byType(EditableText)), same(input));
          expect(input.widget.focusNode.hasPrimaryFocus, isTrue);
          expect(input.widget.controller.value, composing);
          expect(tester.testTextInput.isVisible, isTrue);
        }
      }
    }, variant: _ios);
  }

  testWidgets('拖动中上锁回弹，蒙层和下拉均锁定，解锁后可从拖动条下拉关闭', (tester) async {
    await open(tester, lockable: true);
    final drag = await tester.startGesture(tester.getCenter(_handle));
    await drag.moveBy(const Offset(0, 48));
    await drag.moveBy(const Offset(0, 40));
    await tester.pump();
    expect(tester.getRect(_native).bottom, greaterThan(800));
    allowed.value = false;
    await tester.pump();
    await drag.up();
    await tester.pumpAndSettle();
    expect(_handle, findsNothing);
    expect(tester.getRect(_native).bottom, 800);
    await tester.fling(find.text('pick'), const Offset(0, 350), 1200);
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(10, 100));
    await tester.pumpAndSettle();
    expect(_native, findsOneWidget);
    allowed.value = true;
    await tester.pumpAndSettle();
    await tester.fling(_handle, const Offset(0, 350), 1200);
    await tester.pumpAndSettle();
    expect(_sheet, findsNothing);
  }, variant: _ios);

  testWidgets('解锁不覆盖调用方禁用拖动和蒙层关闭的设置', (tester) async {
    allowed.value = false;
    await open(tester, lockable: true, enableDrag: false, isDismissible: false);
    allowed.value = true;
    await tester.pumpAndSettle();
    expect(_handle, findsNothing);
    await tester.fling(find.text('pick'), const Offset(0, 350), 1200);
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(10, 100));
    await tester.pumpAndSettle();
    expect(_native, findsOneWidget);
    await tester.tap(find.text('pick'));
    await tester.pumpAndSettle();
    expect(await result, 'picked');
  }, variant: _ios);

  testWidgets('隐藏拖动条，列表调节高度时玻璃跟随，锁定后缩至最小不关闭', (tester) async {
    allowed.value = false;
    await open(
      tester,
      lockable: true,
      showDragHandle: false,
      builder: (_) => DraggableScrollableSheet(
        expand: false,
        minChildSize: 0.3,
        builder: (_, controller) => ListView.builder(
          controller: controller,
          itemExtent: 48,
          itemBuilder: (_, i) => Text('row $i'),
        ),
      ),
    );
    expect(tester.getRect(_native).height, 400);
    await tester.drag(find.text('row 1'), const Offset(0, -150));
    await tester.pumpAndSettle();
    expect(tester.getRect(_native).height, greaterThan(400));
    await tester.drag(find.text('row 1'), const Offset(0, 600));
    await tester.pumpAndSettle();
    expect(tester.getRect(_native).height, closeTo(240, 0.1));
    allowed.value = true;
    await tester.pumpAndSettle();
    expect(_handle, findsNothing);
    expect(harness.backgrounds, hasLength(1));
    await tester.tapAt(const Offset(10, 100));
    await tester.pumpAndSettle();
    expect(_sheet, findsNothing);
  }, variant: _ios);

  for (final semantics in [false, true]) {
    testWidgets('全高面板避开安全区，拖动条可${semantics ? '读屏' : '触摸'}关闭', (tester) async {
      tester.view.padding = const FakeViewPadding(
        top: 44,
        left: 12,
        right: 12,
        bottom: 20,
      );
      await open(tester, builder: (_) => const SizedBox.expand());
      expect(tester.getRect(_native), const Rect.fromLTRB(12, 44, 388, 800));
      if (semantics) {
        final node = tester.getSemantics(_handle);
        expect(
          node.label,
          MaterialLocalizations.of(
            tester.element(_handle),
          ).modalBarrierDismissLabel,
        );
        node.owner!.performAction(node.id, SemanticsAction.tap);
      } else {
        await tester.tap(_handle);
      }
      await tester.pumpAndSettle();
      expect(_sheet, findsNothing);
      expect(await result, isNull);
    }, variant: _ios);
  }
}
