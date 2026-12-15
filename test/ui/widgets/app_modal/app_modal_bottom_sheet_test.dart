import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/ui/app_surface/models/app_glass_style.dart';
import 'package:node_diary/ui/app_surface/models/app_surface_enums.dart';
import 'package:node_diary/ui/diaries/viewmodels/diary_card_colors.dart';
import 'package:node_diary/ui/widgets/app_modal/app_modal_bottom_sheet.dart';
import 'package:node_diary/ui/widgets/glass/glass_surface.dart';

import 'app_modal_test_harness.dart';

const _body = SizedBox(height: 200, child: Center(child: Text('body')));

/// 记下 BottomSheet 的关键属性，用来比较两种入口的经典路径是否完全一致。
List<Object?> _sheetProps(WidgetTester tester) {
  final sheet = tester.widget<BottomSheet>(find.byType(BottomSheet));
  final material = tester.widget<Material>(
    find
        .descendant(
          of: find.byType(BottomSheet),
          matching: find.byType(Material),
        )
        .first,
  );
  return <Object?>[
    sheet.backgroundColor,
    sheet.elevation,
    sheet.shape,
    sheet.constraints,
    sheet.showDragHandle,
    material.color,
    material.shape,
    tester.getSize(find.byType(BottomSheet)),
  ];
}

void main() {
  group('经典材质', () {
    testWidgets('与直接调用 showModalBottomSheet 的路由与面板完全一致', (
      WidgetTester tester,
    ) async {
      late List<Object?> viaSdk;
      await tester.pumpWidget(
        modalHarness(
          onOpen: (BuildContext context) => showModalBottomSheet<void>(
            context: context,
            useSafeArea: true,
            showDragHandle: true,
            builder: (_) => _body,
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(
        topRoute(tester, find.text('body')),
        isA<ModalBottomSheetRoute<void>>(),
      );
      viaSdk = _sheetProps(tester);
      Navigator.of(tester.element(find.text('body'))).pop();
      await tester.pumpAndSettle();

      await tester.pumpWidget(
        modalHarness(
          onOpen: (BuildContext context) => showAppModalBottomSheet<void>(
            context: context,
            useSafeArea: true,
            showDragHandle: true,
            builder: (_) => _body,
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(
        topRoute(tester, find.text('body')),
        isA<ModalBottomSheetRoute<void>>(),
      );
      expect(_sheetProps(tester), viaSdk);
      expect(find.byType(GlassSurface), findsNothing);
      expect(find.byType(AppGlassSheetDragHandle), findsNothing);
    });

    testWidgets('返回值经入口原样带回', (WidgetTester tester) async {
      String? result;
      await tester.pumpWidget(
        modalHarness(
          onOpen: (BuildContext context) async {
            result = await showAppModalBottomSheet<String>(
              context: context,
              builder: (BuildContext sheetContext) => TextButton(
                onPressed: () => Navigator.of(sheetContext).pop('picked'),
                child: const Text('pick'),
              ),
            );
          },
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('pick'));
      await tester.pumpAndSettle();
      expect(result, 'picked');
    });

    testWidgets('暗色模式下经典面板采用更轻的遮罩色，避免整屏过暗', (WidgetTester tester) async {
      await tester.pumpWidget(
        modalHarness(
          brightness: Brightness.dark,
          onOpen: (BuildContext context) => showAppModalBottomSheet<void>(
            context: context,
            builder: (_) => _body,
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      final route =
          topRoute(tester, find.text('body'))! as ModalBottomSheetRoute<void>;
      final scheme = Theme.of(tester.element(find.text('open'))).colorScheme;
      expect(route.barrierColor, scheme.scrim.withValues(alpha: 0.24));
      expect(route.barrierColor.a, lessThan(Colors.black54.a));
    });
  });

  group('玻璃材质', () {
    Future<void> openGlass(
      WidgetTester tester, {
      Brightness brightness = Brightness.light,
      bool? showDragHandle,
      bool highContrast = false,
      bool isScrollControlled = false,
      Color? barrierColor,
      WidgetBuilder? builder,
      bool settle = true,
    }) async {
      await tester.pumpWidget(
        modalHarness(
          style: kGlassStyle,
          brightness: brightness,
          highContrast: highContrast,
          onOpen: (BuildContext context) => showAppModalBottomSheet<void>(
            context: context,
            useSafeArea: true,
            showDragHandle: showDragHandle,
            isScrollControlled: isScrollControlled,
            barrierColor: barrierColor,
            builder: builder ?? (_) => _body,
          ),
        ),
      );
      await tester.tap(find.text('open'));
      if (settle) await tester.pumpAndSettle();
    }

    testWidgets('面板透明、内容包在只有上圆角的玻璃里，模糊开启', (WidgetTester tester) async {
      await openGlass(tester);
      expect(
        topRoute(tester, find.text('body')),
        isA<ModalBottomSheetRoute<void>>(),
      );
      final sheet = tester.widget<BottomSheet>(find.byType(BottomSheet));
      expect(sheet.backgroundColor, Colors.transparent);
      expect(sheet.elevation, 0);
      expect(sheet.showDragHandle, isFalse);

      final glassFinder = find.descendant(
        of: find.byType(BottomSheet),
        matching: find.byType(GlassSurface),
      );
      expect(glassFinder, findsOneWidget);
      final glass = tester.widget<GlassSurface>(glassFinder);
      expect(
        glass.borderRadius,
        const BorderRadius.only(
          topLeft: Radius.circular(32),
          topRight: Radius.circular(32),
        ),
      );
      expect(glass.fill, resolvedGlass().fill);
      final filter = tester.widget<BackdropFilter>(
        find.descendant(of: glassFinder, matching: find.byType(BackdropFilter)),
      );
      expect(filter.enabled, isTrue);
      expect(hasOpacityAncestor(glassFinder), isFalse);
      expect(
        find.descendant(of: glassFinder, matching: find.text('body')),
        findsOneWidget,
      );
    });

    testWidgets('入场途中玻璃也没有透明度祖先（面板靠位移入场）', (WidgetTester tester) async {
      await openGlass(tester, settle: false);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      final glassFinder = find.byType(GlassSurface);
      expect(glassFinder, findsOneWidget);
      expect(hasOpacityAncestor(glassFinder), isFalse);
      await tester.pumpAndSettle();
    });

    testWidgets('主题打开拖动条时，拖动条画在玻璃里面、尺寸与间距同 SDK', (WidgetTester tester) async {
      await openGlass(tester);
      final glassFinder = find.byType(GlassSurface);
      final handle = find.byType(AppGlassSheetDragHandle);
      expect(
        find.descendant(of: glassFinder, matching: handle),
        findsOneWidget,
      );
      // 可点区域 48×48，贴着玻璃顶边居中；中间的小条 32×4、onSurfaceVariant。
      final glassRect = tester.getRect(glassFinder);
      final handleRect = tester.getRect(handle);
      expect(handleRect.size, const Size(48, 48));
      expect(handleRect.top, glassRect.top);
      expect(handleRect.center.dx, closeTo(glassRect.center.dx, 0.01));
      final bar = find.descendant(of: handle, matching: find.byType(Container));
      expect(tester.getSize(bar), const Size(32, 4));
      final decoration =
          tester.widget<Container>(bar).decoration! as BoxDecoration;
      final scheme = Theme.of(tester.element(handle)).colorScheme;
      expect(decoration.color, scheme.onSurfaceVariant);
      // 内容从拖动条下方 48 开始，与 SDK 的 Padding 一致。
      expect(
        tester.getTopLeft(find.byWidget(_body)).dy,
        glassRect.top + kMinInteractiveDimension,
      );
    });

    testWidgets('调用方关闭拖动条时不画', (WidgetTester tester) async {
      await openGlass(tester, showDragHandle: false);
      expect(find.byType(AppGlassSheetDragHandle), findsNothing);
      expect(
        tester.getTopLeft(find.byWidget(_body)).dy,
        tester.getRect(find.byType(GlassSurface)).top,
      );
    });

    testWidgets('读屏点按拖动条关闭面板', (WidgetTester tester) async {
      await openGlass(tester);
      final semantics = tester.ensureSemantics();
      final node = tester.getSemantics(find.byType(AppGlassSheetDragHandle));
      node.owner!.performAction(node.id, SemanticsAction.tap);
      await tester.pumpAndSettle();
      expect(find.text('body'), findsNothing);
      semantics.dispose();
    });

    testWidgets('高对比度：仍是玻璃布局，但底色不透明、不模糊', (WidgetTester tester) async {
      await openGlass(tester, highContrast: true);
      final glassFinder = find.byType(GlassSurface);
      final glass = tester.widget<GlassSurface>(glassFinder);
      expect(glass.fill.a, 1);
      expect(glass.fill, resolvedGlass(highContrast: true).solidFill);
      final filter = tester.widget<BackdropFilter>(
        find.descendant(of: glassFinder, matching: find.byType(BackdropFilter)),
      );
      expect(filter.enabled, isFalse);
      final route =
          topRoute(tester, find.text('body'))! as ModalBottomSheetRoute<void>;
      final theme = Theme.of(tester.element(find.text('open')));
      expect(route.barrierColor, theme.bottomSheetTheme.modalBarrierColor);
    });

    testWidgets('玻璃面板在明暗模式下使用更通透的遮罩，显式传入 barrierColor 时优先保留', (
      WidgetTester tester,
    ) async {
      await openGlass(tester, brightness: Brightness.light);
      final lightRoute =
          topRoute(tester, find.text('body'))! as ModalBottomSheetRoute<void>;
      final lightScheme = Theme.of(
        tester.element(find.text('open')),
      ).colorScheme;
      expect(
        lightRoute.barrierColor,
        lightScheme.scrim.withValues(alpha: 0.24),
      );
      Navigator.of(tester.element(find.text('body'))).pop();
      await tester.pumpAndSettle();

      await openGlass(tester, brightness: Brightness.dark);
      final darkRoute =
          topRoute(tester, find.text('body'))! as ModalBottomSheetRoute<void>;
      final darkScheme = Theme.of(
        tester.element(find.text('open')),
      ).colorScheme;
      expect(darkRoute.barrierColor, darkScheme.scrim.withValues(alpha: 0.18));
      expect(darkRoute.barrierColor.a, lessThan(lightRoute.barrierColor.a));
      Navigator.of(tester.element(find.text('body'))).pop();
      await tester.pumpAndSettle();

      const customBarrier = Color(0x29000000);
      await openGlass(
        tester,
        brightness: Brightness.dark,
        barrierColor: customBarrier,
      );
      final customRoute =
          topRoute(tester, find.text('body'))! as ModalBottomSheetRoute<void>;
      expect(customRoute.barrierColor, customBarrier);
      Navigator.of(tester.element(find.text('body'))).pop();
      await tester.pumpAndSettle();

      // 带 canDismiss 的玻璃面板同样使用暗色轻遮罩。
      final canDismiss = ValueNotifier<bool>(true);
      addTearDown(canDismiss.dispose);
      await tester.pumpWidget(
        modalHarness(
          style: kGlassStyle,
          brightness: Brightness.dark,
          onOpen: (BuildContext context) => showAppModalBottomSheet<void>(
            context: context,
            canDismiss: canDismiss,
            builder: (_) => _body,
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      final lockedRoute =
          topRoute(tester, find.text('body'))! as ModalBottomSheetRoute<void>;
      expect(
        lockedRoute.barrierColor,
        darkScheme.scrim.withValues(alpha: 0.18),
      );
    });

    testWidgets('暗色低不透明度玻璃面板在浅色背景上自动保留正文与拖动条对比度', (WidgetTester tester) async {
      const lowOpacityGlass = AppGlassStyle(
        mode: AppGlassMode.glass,
        tintOpacity: 0.35,
      );

      // 1) 浅色图片背景（AppPageBackdropScope 给出白色估计色）+ 35% 暗色玻璃：
      //    遮罩按底层估计色与玻璃不透明度自适应抬升，正文对比度保持 >= 4.5:1。
      await tester.pumpWidget(
        modalHarness(
          style: lowOpacityGlass,
          brightness: Brightness.dark,
          backdropEstimatedColor: Colors.white,
          onOpen: (BuildContext context) => showAppModalBottomSheet<void>(
            context: context,
            showDragHandle: true,
            builder: (_) => const SizedBox(
              height: 160,
              child: Center(child: Text('readable')),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      final imageRoute =
          topRoute(tester, find.text('readable'))!
              as ModalBottomSheetRoute<void>;
      final imageGlass = tester.widget<GlassSurface>(find.byType(GlassSurface));
      expect(imageRoute.barrierColor.a, greaterThan(0.18));
      expect(imageRoute.barrierColor.a, lessThanOrEqualTo(0.54));

      final effectiveOverWhite = Color.alphaBlend(
        imageGlass.fill,
        Color.alphaBlend(imageRoute.barrierColor, Colors.white),
      );
      final sheetTextColor = DefaultTextStyle.of(
        tester.element(find.text('readable')),
      ).style.color!;
      expect(
        DiaryCardColors.contrastRatio(sheetTextColor, effectiveOverWhite),
        greaterThanOrEqualTo(4.5),
      );

      Navigator.of(tester.element(find.text('readable'))).pop();
      await tester.pumpAndSettle();

      // 2) 未接入 AppPageBackdropScope 的纯白 Scaffold 同样识别底层亮度并兜底。
      await tester.pumpWidget(
        modalHarness(
          style: lowOpacityGlass,
          brightness: Brightness.dark,
          scaffoldBackgroundColor: Colors.white,
          onOpen: (BuildContext context) => showAppModalBottomSheet<void>(
            context: context,
            showDragHandle: true,
            builder: (_) => const SizedBox(
              height: 160,
              child: Center(child: Text('scaffold-white')),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      final whiteScaffoldRoute =
          topRoute(tester, find.text('scaffold-white'))!
              as ModalBottomSheetRoute<void>;
      final whiteScaffoldGlass = tester.widget<GlassSurface>(
        find.byType(GlassSurface),
      );
      final effectiveOverScaffold = Color.alphaBlend(
        whiteScaffoldGlass.fill,
        Color.alphaBlend(whiteScaffoldRoute.barrierColor, Colors.white),
      );
      final whiteScaffoldTextColor = DefaultTextStyle.of(
        tester.element(find.text('scaffold-white')),
      ).style.color!;
      expect(
        DiaryCardColors.contrastRatio(
          whiteScaffoldTextColor,
          effectiveOverScaffold,
        ),
        greaterThanOrEqualTo(4.5),
      );

      Navigator.of(tester.element(find.text('scaffold-white'))).pop();
      await tester.pumpAndSettle();

      // 3) 极端场景（20% 极低不透明度 + 纯白背景，且调用方显式指定 16% 浅遮罩）：
      //    面板前景与拖动条通过 AppGlassForegroundTheme 自动换为可读高对比度色。
      const minOpacityGlass = AppGlassStyle(
        mode: AppGlassMode.glass,
        tintOpacity: 0.20,
      );
      await tester.pumpWidget(
        modalHarness(
          style: minOpacityGlass,
          brightness: Brightness.dark,
          backdropEstimatedColor: Colors.white,
          onOpen: (BuildContext context) => showAppModalBottomSheet<void>(
            context: context,
            showDragHandle: true,
            barrierColor: Theme.of(
              context,
            ).colorScheme.scrim.withValues(alpha: 0.16),
            builder: (_) => const SizedBox(
              height: 160,
              child: Center(child: Text('fallback-fg')),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      final extremeRoute =
          topRoute(tester, find.text('fallback-fg'))!
              as ModalBottomSheetRoute<void>;
      final extremeGlass = tester.widget<GlassSurface>(
        find.byType(GlassSurface),
      );
      final extremeEffective = Color.alphaBlend(
        extremeGlass.fill,
        Color.alphaBlend(extremeRoute.barrierColor, Colors.white),
      );
      final fallbackTextColor = DefaultTextStyle.of(
        tester.element(find.text('fallback-fg')),
      ).style.color!;
      expect(
        DiaryCardColors.contrastRatio(fallbackTextColor, extremeEffective),
        greaterThanOrEqualTo(4.5),
      );
      final handleBar = tester.widget<Container>(
        find.descendant(
          of: find.byType(AppGlassSheetDragHandle),
          matching: find.byType(Container),
        ),
      );
      final handleColor = (handleBar.decoration! as BoxDecoration).color!;
      expect(
        DiaryCardColors.contrastRatio(handleColor, extremeEffective),
        greaterThanOrEqualTo(3.0),
      );

      Navigator.of(tester.element(find.text('fallback-fg'))).pop();
      await tester.pumpAndSettle();

      // 4) 极端 20% 不透明度 + 纯白背景在默认遮罩下：保留轻遮罩并切换高对比前景。
      await tester.pumpWidget(
        modalHarness(
          style: minOpacityGlass,
          brightness: Brightness.dark,
          backdropEstimatedColor: Colors.white,
          onOpen: (BuildContext context) => showAppModalBottomSheet<void>(
            context: context,
            showDragHandle: true,
            builder: (_) => const SizedBox(
              height: 160,
              child: Center(child: Text('min-default')),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      final minDefaultRoute =
          topRoute(tester, find.text('min-default'))!
              as ModalBottomSheetRoute<void>;
      final minDefaultGlass = tester.widget<GlassSurface>(
        find.byType(GlassSurface),
      );
      final minDefaultEffective = Color.alphaBlend(
        minDefaultGlass.fill,
        Color.alphaBlend(minDefaultRoute.barrierColor, Colors.white),
      );
      final minDefaultTextColor = DefaultTextStyle.of(
        tester.element(find.text('min-default')),
      ).style.color!;
      expect(
        DiaryCardColors.contrastRatio(minDefaultTextColor, minDefaultEffective),
        greaterThanOrEqualTo(4.5),
      );

      Navigator.of(tester.element(find.text('min-default'))).pop();
      await tester.pumpAndSettle();

      // 5) 普通暗色背景（无浅色底图）下，即使 35% 低不透明度也仍保持 18% 轻遮罩。
      await tester.pumpWidget(
        modalHarness(
          style: lowOpacityGlass,
          brightness: Brightness.dark,
          onOpen: (BuildContext context) => showAppModalBottomSheet<void>(
            context: context,
            builder: (_) => _body,
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      final normalDarkRoute =
          topRoute(tester, find.text('body'))! as ModalBottomSheetRoute<void>;
      final darkScheme = Theme.of(
        tester.element(find.text('open')),
      ).colorScheme;
      expect(
        normalDarkRoute.barrierColor,
        darkScheme.scrim.withValues(alpha: 0.18),
      );
    });

    testWidgets('isScrollControlled + 键盘：内容按 viewInsets 让开，不被遮住', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await openGlass(
        tester,
        isScrollControlled: true,
        builder: (BuildContext context) => Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: const SizedBox(height: 120, child: TextField()),
        ),
      );
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pumpAndSettle();
      final field = tester.getRect(find.byType(TextField));
      expect(field.bottom, lessThanOrEqualTo(800 - 300));
      // 玻璃一直铺到屏幕底边（键盘后面也是面板），而不是只包住输入框。
      expect(tester.getRect(find.byType(GlassSurface)).bottom, 800);
    });

    testWidgets('DraggableScrollableSheet 内容照常显示并可拖动', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await openGlass(
        tester,
        isScrollControlled: true,
        builder: (_) => DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.5,
          minChildSize: 0.3,
          builder: (BuildContext context, ScrollController controller) =>
              ListView(
                controller: controller,
                children: <Widget>[
                  for (var i = 0; i < 40; i++)
                    SizedBox(height: 40, child: Text('row $i')),
                ],
              ),
        ),
      );
      final before = tester.getRect(find.byType(GlassSurface)).height;
      await tester.drag(find.text('row 2'), const Offset(0, -200));
      await tester.pumpAndSettle();
      final after = tester.getRect(find.byType(GlassSurface)).height;
      expect(after, greaterThan(before));
      expect(tester.takeException(), isNull);
    });
  });

  group('动态关闭锁（canDismiss）', () {
    for (final glass in <bool>[false, true]) {
      testWidgets('glass=$glass：canDismiss 为 false 时拦截下拉拖拽与点蒙层，解锁后恢复关闭', (
        WidgetTester tester,
      ) async {
        final canDismiss = ValueNotifier<bool>(true);
        addTearDown(canDismiss.dispose);
        await tester.pumpWidget(
          modalHarness(
            style: glass ? kGlassStyle : AppGlassStyle.defaults,
            onOpen: (BuildContext context) => showAppModalBottomSheet<void>(
              context: context,
              useSafeArea: true,
              showDragHandle: true,
              canDismiss: canDismiss,
              builder: (_) => _body,
            ),
          ),
        );
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
        expect(find.text('body'), findsOneWidget);

        // 锁定后：下拉拖拽与点击顶部蒙层都不得关闭面板。
        canDismiss.value = false;
        await tester.pumpAndSettle();
        await tester.fling(find.text('body'), const Offset(0, 400), 1200);
        await tester.pumpAndSettle();
        expect(find.text('body'), findsOneWidget);

        await tester.tapAt(const Offset(20, 20));
        await tester.pumpAndSettle();
        expect(find.text('body'), findsOneWidget);

        // 解锁后：下拉拖拽恢复可用并顺利关闭。
        canDismiss.value = true;
        await tester.pumpAndSettle();
        await tester.fling(find.text('body'), const Offset(0, 400), 1200);
        await tester.pumpAndSettle();
        expect(find.text('body'), findsNothing);
      });
    }
  });
}
