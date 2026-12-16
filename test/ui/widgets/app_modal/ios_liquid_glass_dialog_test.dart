import 'dart:ui' show SemanticsRole;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/app/theme/app_radii.dart';
import 'package:node_diary/app/theme/expressive_motion.dart';
import 'package:node_diary/core/services/app_service.dart';
import 'package:node_diary/core/services/ios_liquid_glass_platform.dart';
import 'package:node_diary/ui/app_surface/models/app_glass_style.dart';
import 'package:node_diary/ui/app_surface/widgets/app_glass_scope.dart';
import 'package:node_diary/ui/widgets/app_modal/app_dialog.dart';
import 'package:node_diary/ui/widgets/glass/ios_liquid_glass_surface.dart';

import '../../../support/expressive_test_theme.dart';
import '../../../support/ios_liquid_glass_harness.dart';
import 'app_modal_test_harness.dart';

final _ios = TargetPlatformVariant.only(TargetPlatform.iOS);
final _native = find.byType(UiKitView);

Future<BuildContext> _host(
  WidgetTester tester, {
  Brightness brightness = Brightness.light,
  AppGlassStyle style = AppGlassStyle.defaults,
  bool highContrast = false,
  bool enabled = true,
  double scale = 1,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        theme: expressiveTestTheme(brightness),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            highContrast: highContrast || MediaQuery.highContrastOf(context),
            textScaler: TextScaler.linear(scale),
          ),
          child: AppGlassScope(style: style, child: child!),
        ),
        home: const Scaffold(body: Text('page')),
      ),
    ),
  );
  final context = tester.element(find.text('page'));
  final settings = await ProviderScope.containerOf(
    context,
    listen: false,
  ).read(settingsServiceProvider.future);
  if (!enabled) await settings.setIosLiquidGlassEnabled(false);
  await tester.pumpAndSettle();
  return context;
}

void main() {
  late GlassIslandHarness harness;
  setUp(() => harness = GlassIslandHarness()..install());
  tearDown(IosLiquidGlassPlatform.debugReset);

  for (final brightness in Brightness.values) {
    testWidgets('单层原生卡片，取消与危险操作分别只返回一次（${brightness.name}）', (tester) async {
      final context = await _host(
        tester,
        brightness: brightness,
        style: brightness == Brightness.dark
            ? kGlassStyle
            : AppGlassStyle.defaults,
      );
      final colors = Theme.of(context).colorScheme;
      final calls = <bool>[];
      const settings = RouteSettings(name: '/delete');
      for (final confirm in [false, true]) {
        final result = showAppDialog<bool>(
          context: context,
          routeSettings: settings,
          barrierDismissible: false,
          barrierLabel: 'dismiss',
          barrierColor: colors.scrim,
          builder: (dialogContext) => AlertDialog(
            title: const Text('Delete entry?'),
            content: const Text('This cannot be undone.'),
            semanticLabel: 'Confirmation',
            actions: [
              for (final danger in [false, true])
                TextButton(
                  style: TextButton.styleFrom(
                    foregroundColor: danger
                        ? colors.error
                        : colors.onSurfaceVariant,
                  ),
                  onPressed: () {
                    calls.add(danger);
                    Navigator.pop(dialogContext, danger);
                  },
                  child: Text(danger ? 'Delete' : 'Cancel'),
                ),
            ],
          ),
        );
        await tester.pump();
        await tester.pump(ExpressiveMotion.medium ~/ 2);
        expect(_native, findsOneWidget);
        expect(hasOpacityAncestor(_native), isFalse);
        await tester.pumpAndSettle();
        expect(find.byType(AppGlassDialogBackdrop), findsNothing);
        expect(find.byType(BackdropFilter), findsNothing);
        expect(find.byType(AppGlassDialogTheme), findsNothing);
        expect(
          tester.getRect(_native),
          tester.getRect(find.byType(IosLiquidGlassSurface)),
        );
        expect(
          tester.getSize(_native).height,
          lessThan(tester.getSize(find.byType(Navigator)).height),
        );
        expect(harness.backgrounds.last['dark'], brightness == Brightness.dark);
        expect(harness.backgrounds.last['cornerRadius'], AppRadii.dialog);
        expect(harness.buttons, isEmpty);
        expect(
          find.semantics.byPredicate((node) => node.platformViewId != null),
          findsNothing,
        );
        expect(find.bySemanticsLabel('Confirmation'), findsOneWidget);
        final card = tester.widget<Dialog>(find.byType(Dialog));
        expect(card.semanticsRole, SemanticsRole.alertDialog);
        expect(card.backgroundColor, Colors.transparent);
        expect(card.elevation, 0);
        final route =
            topRoute(tester, find.text('Delete'))! as DialogRoute<bool>;
        expect(route.settings, same(settings));
        expect(route.barrierLabel, 'dismiss');
        expect(route.barrierColor, colors.scrim);
        expect(route.traversalEdgeBehavior, TraversalEdgeBehavior.closedLoop);
        expect(
          DefaultTextStyle.of(tester.element(find.text('Delete'))).style.color,
          colors.error,
        );
        expect(
          DefaultTextStyle.of(tester.element(find.text('Cancel'))).style.color,
          colors.onSurfaceVariant,
        );
        await tester.tapAt(const Offset(3, 3));
        await tester.pumpAndSettle();
        expect(_native, findsOneWidget);
        await tester.tap(find.text(confirm ? 'Delete' : 'Cancel'));
        await tester.pump();
        await tester.pump(ExpressiveMotion.medium ~/ 2);
        expect(hasOpacityAncestor(_native), isFalse);
        await tester.pumpAndSettle();
        expect(await result, confirm);
        expect(_native, findsNothing);
      }
      expect(calls, [false, true]);
      expect(harness.backgrounds, hasLength(2));
    }, variant: _ios);
  }

  testWidgets('普通信息大字可滚动，点遮罩返回 null', (tester) async {
    tester.view.physicalSize = const Size(360, 500);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final context = await _host(tester, scale: 2);
    final result = showAppDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Notice'),
        content: Text('Long message. ' * 60),
      ),
    );
    await tester.pumpAndSettle();
    expect(_native, findsOneWidget);
    final title = find.text('Notice');
    final before = tester.getTopLeft(title).dy;
    await tester.drag(
      find.byType(SingleChildScrollView),
      const Offset(0, -120),
    );
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(title).dy, lessThan(before));
    await tester.tapAt(const Offset(3, 3));
    await tester.pumpAndSettle();
    expect(await result, isNull);
  }, variant: _ios);

  testWidgets('标准 Dialog 保留焦点、尺寸与输入，键盘升降不重建平台视图', (tester) async {
    final focus = FocusNode();
    addTearDown(focus.dispose);
    addTearDown(tester.view.resetViewInsets);
    final context = await _host(tester);
    var builds = 0;
    final field = TextField(focusNode: focus, autofocus: true);
    showAppDialog<void>(
      context: context,
      builder: (_) {
        builds++;
        return Dialog(
          constraints: const BoxConstraints.tightFor(width: 300),
          insetPadding: const EdgeInsets.all(16),
          child: Padding(padding: const EdgeInsets.all(18), child: field),
        );
      },
    );
    await tester.pumpAndSettle();
    final previous = tester.getRect(_native);
    expect(previous.width, 300);
    expect(focus.hasPrimaryFocus, isTrue);
    await tester.enterText(find.byWidget(field), 'draft');
    tester.view.viewInsets = const FakeViewPadding(bottom: 210);
    await tester.pumpAndSettle();
    expect(tester.getRect(_native).top, lessThan(previous.top));
    expect(harness.backgrounds, hasLength(1));
    expect(focus.hasPrimaryFocus, isTrue);
    expect(find.text('draft'), findsOneWidget);
    expect(builds, 1);
    Navigator.pop(context);
    await tester.pumpAndSettle();
  }, variant: _ios);

  testWidgets('输入中途切换高对比度仅撤下原生底板，保留焦点和组字', (tester) async {
    final context = await _host(tester);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    showAppDialog<void>(
      context: context,
      builder: (_) => const AlertDialog(
        title: Text('Title'),
        content: TextField(autofocus: true),
      ),
    );
    await tester.pumpAndSettle();
    const draft = TextEditingValue(
      text: 'ri',
      selection: TextSelection.collapsed(offset: 2),
      composing: TextRange(start: 0, end: 2),
    );
    tester.testTextInput.updateEditingValue(draft);
    await tester.pump();
    for (final high in [true, false]) {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          FakeAccessibilityFeatures(highContrast: high);
      await tester.pumpAndSettle();
      expect(_native, high ? findsNothing : findsOneWidget);
      final field = tester.widget<EditableText>(find.byType(EditableText));
      expect(field.focusNode.hasPrimaryFocus, isTrue);
      expect(field.controller.value, draft);
    }
    Navigator.pop(context);
    await tester.pumpAndSettle();
  }, variant: _ios);

  testWidgets('不解包自定义布局或覆盖显式背景，保留原 Flutter 整页磨砂', (tester) async {
    final context = await _host(tester, style: kGlassStyle);
    for (final original in const <Widget>[
      PopScope(canPop: false, child: AlertDialog(title: Text('custom'))),
      AlertDialog(backgroundColor: Color(0xFF335577), title: Text('custom')),
      Dialog.fullscreen(child: Text('custom')),
      Dialog(child: Material(child: Text('custom'))),
    ]) {
      showAppDialog<void>(context: context, builder: (_) => original);
      await tester.pumpAndSettle();
      expect(find.byWidget(original), findsOneWidget);
      expect(find.byType(AppGlassDialogTheme), findsOneWidget);
      expect(find.byType(AppGlassDialogBackdrop), findsOneWidget);
      expect(
        tester.widget<BackdropFilter>(find.byType(BackdropFilter)).enabled,
        isTrue,
      );
      expect(hasOpacityAncestor(find.byType(BackdropFilter)), isFalse);
      expect(harness.backgrounds, isEmpty);
      Navigator.pop(context);
      await tester.pumpAndSettle();
    }
  }, variant: _ios);

  testWidgets('经典回退保留 PopScope 与原布局，不预调用根 builder', (tester) async {
    final context = await _host(tester);
    const custom = PopScope<bool>(
      canPop: false,
      child: AlertDialog(title: Text('custom')),
    );
    var builds = 0;
    final result = showAppDialog<bool>(
      context: context,
      builder: (_) {
        builds++;
        return custom;
      },
    );
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(3, 3));
    await tester.pumpAndSettle();
    expect(find.byWidget(custom), findsOneWidget);
    expect(find.byType(AppGlassDialogTheme), findsNothing);
    expect(find.byType(AppGlassDialogBackdrop), findsNothing);
    expect(harness.backgrounds, isEmpty);
    expect(builds, 1);
    Navigator.pop(context, true);
    await tester.pumpAndSettle();
    expect(await result, isTrue);
  }, variant: _ios);

  for (final reason in ['总开关关闭', '不支持', '高对比度']) {
    testWidgets('$reason 时原有经典 / 玻璃路径不创建平台视图', (tester) async {
      if (reason == '不支持') {
        IosLiquidGlassPlatform.debugAvailableOverride = false;
      }
      final contrast = reason == '高对比度';
      final context = await _host(
        tester,
        enabled: reason != '总开关关闭',
        highContrast: contrast,
        style: contrast ? kGlassStyle : AppGlassStyle.defaults,
      );
      showAppDialog<void>(
        context: context,
        builder: (_) => const AlertDialog(title: Text('title')),
      );
      await tester.pumpAndSettle();
      expect(harness.backgrounds, isEmpty);
      expect(find.byType(AlertDialog), findsOneWidget);
      if (contrast) {
        expect(
          tester.widget<BackdropFilter>(find.byType(BackdropFilter)).enabled,
          isFalse,
        );
      } else {
        expect(find.byType(AppGlassDialogBackdrop), findsNothing);
      }
    }, variant: _ios);
  }
}
