import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/mind_map/mind_map_document.dart';
import 'package:node_diary/core/database/mind_map/mind_map_text.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/mind_maps/pages/mind_map_editor_page.dart';
import 'package:node_diary/ui/mind_maps/pages/mind_map_viewer_page.dart';
import 'package:node_diary/ui/mind_maps/widgets/mind_map_canvas.dart';
import 'package:node_diary/ui/mind_maps/widgets/mind_map_outline_view.dart';
import 'package:node_diary/ui/mind_maps/widgets/mind_map_view_switch.dart';
import 'package:node_diary/ui/widgets/floating_top_bar/floating_action_island.dart';
import 'package:node_diary/ui/widgets/floating_top_bar/floating_island.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/expressive_test_theme.dart';

/// 导图页的浮岛顶栏：不显示导图名，中间是“画布 / 大纲”两个图标的切换岛；
/// 拖动画布时顶栏收起、点空白处浮出；窄到中间放不下切换岛时改进“更多”。
void main() {
  final map = MindMapDocument.blank().copyWith(
    root: mindMapNodeFromOutline('Plan\n  Work\n  Rest')!,
  );

  Future<void> pumpPage(
    WidgetTester tester,
    Widget page, {
    double width = 400,
  }) async {
    tester.view.physicalSize = Size(width, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues(const <String, Object>{});
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: expressiveTestTheme(Brightness.light),
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: page,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Widget editor() => MindMapEditorPage(document: map, onChanged: (_) {});

  /// 返回岛的上沿：收起时整行移出屏幕（< 0）。
  double backIslandTop(WidgetTester tester) =>
      tester.getTopLeft(find.byType(FloatingBackIsland)).dy;

  testWidgets('the top bar has a two-icon view switch and no map title', (
    tester,
  ) async {
    await pumpPage(tester, editor());
    expect(find.byType(MindMapViewSwitch), findsOneWidget);
    // 岛就是两格的宽度，不被中间的空位撑开。
    expect(
      tester.getSize(find.byType(MindMapViewSwitch)).width,
      MindMapViewSwitch.width,
    );
    // 与右边的动作胶囊之间留着空隙，不贴在一起。
    expect(
      tester.getTopLeft(find.byType(FloatingActionIsland)).dx -
          tester.getTopRight(find.byType(MindMapViewSwitch)).dx,
      greaterThanOrEqualTo(8),
    );
    expect(find.byType(FloatingIslandLabel), findsNothing);
    // 导图名（中心主题）不再以文字出现在顶栏里（画布上的字是画出来的）。
    expect(find.text('Plan'), findsNothing);
    expect(find.byType(MindMapCanvas), findsOneWidget);

    await tester.tap(find.byTooltip('Outline'));
    await tester.pumpAndSettle();
    expect(find.byType(MindMapOutlineView), findsOneWidget);
    expect(find.byType(MindMapCanvas), findsNothing);

    await tester.tap(find.byTooltip('Map'));
    await tester.pumpAndSettle();
    expect(find.byType(MindMapCanvas), findsOneWidget);
  });

  testWidgets('dragging the canvas past threshold hides the top bar and '
      'tapping blank space brings it back', (tester) async {
    await pumpPage(tester, editor());
    expect(backIslandTop(tester), greaterThan(0));

    // 小幅拖动（50 < 72）：顶栏不收起。
    await tester.drag(find.byType(MindMapCanvas), const Offset(0, 50));
    await tester.pumpAndSettle();
    expect(backIslandTop(tester), greaterThan(0));

    // 拖过阈值（120 >= 72）：顶栏收起。
    await tester.drag(find.byType(MindMapCanvas), const Offset(0, 120));
    await tester.pumpAndSettle();
    expect(backIslandTop(tester), lessThan(0));

    // 左边缘、画面中部：导图在中间往右长，这里是空白。
    await tester.tapAt(const Offset(16, 300));
    await tester.pumpAndSettle();
    expect(backIslandTop(tester), greaterThan(0));
  });

  testWidgets('pinching the canvas only hides the top bar after meaningful '
      'zoom change', (tester) async {
    await pumpPage(tester, editor());
    expect(backIslandTop(tester), greaterThan(0));

    // 双指微幅缩放（间距 200 -> 208，仅 4% < 10%）：顶栏保持显示。
    final p1 = await tester.startGesture(const Offset(100, 400));
    final p2 = await tester.startGesture(const Offset(300, 400));
    await p1.moveTo(const Offset(96, 400));
    await p2.moveTo(const Offset(304, 400));
    await p1.up();
    await p2.up();
    await tester.pumpAndSettle();
    expect(backIslandTop(tester), greaterThan(0));

    // 双指明显放大（间距 200 -> 260，30% >= 10%）：顶栏收起。
    final p3 = await tester.startGesture(const Offset(100, 400));
    final p4 = await tester.startGesture(const Offset(300, 400));
    await p3.moveTo(const Offset(70, 400));
    await p4.moveTo(const Offset(330, 400));
    await p3.up();
    await p4.up();
    await tester.pumpAndSettle();
    expect(backIslandTop(tester), lessThan(0));

    await tester.tapAt(const Offset(16, 300));
    await tester.pumpAndSettle();
    expect(backIslandTop(tester), greaterThan(0));
  });

  testWidgets('desktop wheel on canvas accumulates past threshold before '
      'hiding and resets after idle window', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    await pumpPage(tester, editor());
    final center = tester.getCenter(find.byType(MindMapCanvas));
    final pointer = TestPointer(1, PointerDeviceKind.mouse);

    // 轻微滚轮（40 < 72）：不收起。
    await tester.sendEventToBinding(
      pointer.hover(center, timeStamp: const Duration(milliseconds: 100)),
    );
    await tester.sendEventToBinding(
      pointer.scroll(
        const Offset(0, 40),
        timeStamp: const Duration(milliseconds: 120),
      ),
    );
    await tester.pumpAndSettle();
    expect(backIslandTop(tester), greaterThan(0));

    // 间隔超过累计窗口（> 400ms）再来一次 40：旧累计已清零，仍不收起。
    await tester.sendEventToBinding(
      pointer.scroll(
        const Offset(0, 40),
        timeStamp: const Duration(milliseconds: 700),
      ),
    );
    await tester.pumpAndSettle();
    expect(backIslandTop(tester), greaterThan(0));

    // 窗口内继续滚 40（累计 80 >= 72）：顶栏收起。
    await tester.sendEventToBinding(
      pointer.scroll(
        const Offset(0, 40),
        timeStamp: const Duration(milliseconds: 800),
      ),
    );
    await tester.pumpAndSettle();
    expect(backIslandTop(tester), lessThan(0));

    // 点空白处浮出顶栏。
    await tester.tapAt(const Offset(16, 300));
    await tester.pumpAndSettle();
    expect(backIslandTop(tester), greaterThan(0));

    // Ctrl + 滚轮微幅缩放不收起，累计超过 10% 后收起。
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    addTearDown(() => tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft));
    await tester.sendEventToBinding(
      pointer.scroll(
        const Offset(0, -10),
        timeStamp: const Duration(milliseconds: 1000),
      ),
    );
    await tester.pumpAndSettle();
    expect(backIslandTop(tester), greaterThan(0));

    await tester.sendEventToBinding(
      pointer.scroll(
        const Offset(0, -30),
        timeStamp: const Duration(milliseconds: 1050),
      ),
    );
    await tester.pumpAndSettle();
    expect(backIslandTop(tester), lessThan(0));
  });

  testWidgets('outline view requires scrolling past threshold before hiding '
      'the top bar', (tester) async {
    final lines = <String>['Plan', for (var i = 1; i <= 30; i++) '  Topic $i'];
    final longMap = MindMapDocument.blank().copyWith(
      root: mindMapNodeFromOutline(lines.join('\n'))!,
    );
    await pumpPage(
      tester,
      MindMapEditorPage(document: longMap, onChanged: (_) {}),
    );

    await tester.tap(find.byTooltip('Outline'));
    await tester.pumpAndSettle();
    expect(find.byType(MindMapOutlineView), findsOneWidget);
    expect(backIslandTop(tester), greaterThan(0));

    double outlinePixels() => tester
        .state<ScrollableState>(
          find.descendant(
            of: find.byType(MindMapOutlineView),
            matching: find.byType(Scrollable),
          ),
        )
        .position
        .pixels;

    // 大纲行自带点按手势，每次 drag 会先消耗 20dp 的 touch slop，余量才是实际滚动量。
    // 轻微下滑（实际滚约 30 < 72）：顶栏不收起。
    await tester.drag(find.byType(MindMapOutlineView), const Offset(0, -50));
    await tester.pumpAndSettle();
    expect(outlinePixels(), greaterThan(0));
    expect(outlinePixels(), lessThan(72));
    expect(backIslandTop(tester), greaterThan(0));

    // 继续下滑（实际再滚约 70，累计约 100 > 72）：顶栏收起。
    await tester.drag(find.byType(MindMapOutlineView), const Offset(0, -90));
    await tester.pumpAndSettle();
    expect(outlinePixels(), greaterThan(72));
    expect(backIslandTop(tester), lessThan(0));

    // 往回轻滑（实际回滚约 16 < 24）：顶栏保持收起。
    final hiddenPixels = outlinePixels();
    await tester.drag(find.byType(MindMapOutlineView), const Offset(0, 36));
    await tester.pumpAndSettle();
    expect(hiddenPixels - outlinePixels(), greaterThan(0));
    expect(hiddenPixels - outlinePixels(), lessThan(24));
    expect(backIslandTop(tester), lessThan(0));

    // 继续往回滑（实际再回滚约 16，累计约 32 > 24）：顶栏浮出。
    await tester.drag(find.byType(MindMapOutlineView), const Offset(0, 36));
    await tester.pumpAndSettle();
    expect(hiddenPixels - outlinePixels(), greaterThan(24));
    expect(backIslandTop(tester), greaterThan(0));
  });

  testWidgets('the read-only viewer has the switch but no undo or redo', (
    tester,
  ) async {
    await pumpPage(tester, MindMapViewerPage(document: map));
    expect(find.byType(MindMapViewSwitch), findsOneWidget);
    expect(find.byTooltip('Undo'), findsNothing);
  });

  testWidgets('a bar too narrow for the switch moves it into the more menu', (
    tester,
  ) async {
    await pumpPage(tester, editor(), width: 300);
    expect(find.byType(MindMapViewSwitch), findsNothing);

    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Outline'));
    await tester.pumpAndSettle();
    expect(find.byType(MindMapOutlineView), findsOneWidget);

    // 菜单里那一项跟着当前视图变成“回到画布”。
    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    expect(find.text('Outline'), findsNothing);
    await tester.tap(find.text('Map'));
    await tester.pumpAndSettle();
    expect(find.byType(MindMapCanvas), findsOneWidget);
  });
}
