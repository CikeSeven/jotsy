import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/ui/app_surface/models/app_glass_style.dart';
import 'package:node_diary/ui/app_surface/models/app_surface_enums.dart';
import 'package:node_diary/ui/app_surface/widgets/app_glass_scope.dart';
import 'package:node_diary/ui/app_surface/widgets/app_glass_snack_bar_theme.dart';
import 'package:node_diary/ui/home/widgets/home_hint_visibility_scope.dart';
import 'package:node_diary/ui/widgets/snack_bar_clearance.dart';

import '../../support/expressive_test_theme.dart';

void main() {
  Finder snackBarCard() => find
      .descendant(of: find.byType(SnackBar), matching: find.byType(Material))
      .first;

  Future<void> pumpFor(WidgetTester tester, Duration total) async {
    const step = Duration(milliseconds: 50);
    for (var elapsed = Duration.zero; elapsed < total; elapsed += step) {
      await tester.pump(step);
    }
  }

  for (final brightness in Brightness.values) {
    testWidgets(
      '$brightness floating SnackBar clears in-body bottom bar and passes taps through',
      (tester) async {
        tester.view.physicalSize = const Size(400, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        var barTapped = 0;
        late BuildContext pageContext;
        await tester.pumpWidget(
          MaterialApp(
            theme: expressiveTestTheme(brightness),
            home: SnackBarClearanceHost(
              child: Scaffold(
                body: Builder(
                  builder: (context) {
                    pageContext = context;
                    return Stack(
                      children: <Widget>[
                        Positioned(
                          left: 12,
                          right: 12,
                          bottom: 8,
                          child: SnackBarClearanceArea(
                            child: SizedBox(
                              key: const ValueKey<String>('floating-bar'),
                              height: 52,
                              child: FilledButton(
                                onPressed: () => barTapped++,
                                child: const Text('Bar Action'),
                              ),
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        unawaited(
          HomeHintVisibilityScope.showTrackedSnackBar(
            context: pageContext,
            snackBar: const SnackBar(
              content: Text('Copied'),
              duration: Duration(seconds: 3),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final barRect = tester.getRect(
          find.byKey(const ValueKey<String>('floating-bar')),
        );
        final snackRect = tester.getRect(snackBarCard());
        expect(
          snackRect.bottom,
          closeTo(barRect.top - SnackBarClearanceHost.defaultGap, 1.0),
        );

        await tester.tap(find.text('Bar Action'));
        await tester.pump();
        expect(barTapped, 1);

        await pumpFor(tester, const Duration(seconds: 4));
      },
    );
  }

  testWidgets(
    'gesture bar viewPadding is not double-counted and keyboard stays aligned',
    (tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      tester.view.viewPadding = const FakeViewPadding(bottom: 24);
      addTearDown(tester.view.reset);

      late BuildContext pageContext;
      await tester.pumpWidget(
        MaterialApp(
          theme: expressiveTestTheme(Brightness.light),
          home: SnackBarClearanceHost(
            child: Scaffold(
              body: Builder(
                builder: (context) {
                  pageContext = context;
                  return Stack(
                    children: <Widget>[
                      Positioned(
                        left: 12,
                        right: 12,
                        bottom: 0,
                        child: SafeArea(
                          top: false,
                          minimum: const EdgeInsets.only(bottom: 8),
                          child: SnackBarClearanceArea(
                            child: Container(
                              key: const ValueKey<String>('toolbar'),
                              height: 44,
                            ),
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      unawaited(
        HomeHintVisibilityScope.showTrackedSnackBar(
          context: pageContext,
          snackBar: const SnackBar(
            content: Text('Saved'),
            duration: Duration(seconds: 5),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final barClosed = tester.getRect(
        find.byKey(const ValueKey<String>('toolbar')),
      );
      final snackClosed = tester.getRect(snackBarCard());
      expect(
        snackClosed.bottom,
        closeTo(barClosed.top - SnackBarClearanceHost.defaultGap, 1.0),
      );

      // 键盘弹起时 SafeArea 落回 minimum 8dp，提示条依然贴在工具栏上方 16dp。
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pumpAndSettle();
      final barKeyboard = tester.getRect(
        find.byKey(const ValueKey<String>('toolbar')),
      );
      final snackKeyboard = tester.getRect(snackBarCard());
      expect(
        snackKeyboard.bottom,
        closeTo(barKeyboard.top - SnackBarClearanceHost.defaultGap, 1.0),
      );

      await pumpFor(tester, const Duration(seconds: 6));
    },
  );

  testWidgets('preserves glass SnackBar styling and wide horizontal margins', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    late BuildContext pageContext;
    await tester.pumpWidget(
      MaterialApp(
        theme: expressiveTestTheme(Brightness.light),
        builder: (context, child) => AppGlassScope(
          style: const AppGlassStyle(mode: AppGlassMode.glass),
          child: AppGlassSnackBarTheme(child: child!),
        ),
        home: Builder(
          builder: (context) {
            final base = Theme.of(context);
            return Theme(
              data: base.copyWith(
                snackBarTheme: base.snackBarTheme.copyWith(
                  insetPadding: const EdgeInsets.fromLTRB(320, 0, 320, 24),
                ),
              ),
              child: SnackBarClearanceHost(
                child: Scaffold(
                  body: Builder(
                    builder: (inner) {
                      pageContext = inner;
                      return Stack(
                        children: <Widget>[
                          Positioned(
                            left: 0,
                            right: 0,
                            bottom: 16,
                            child: SnackBarClearanceArea(
                              child: Container(
                                key: const ValueKey<String>('wide-bar'),
                                height: 60,
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    unawaited(
      HomeHintVisibilityScope.showTrackedSnackBar(
        context: pageContext,
        snackBar: const SnackBar(
          content: Text('Glass hint'),
          duration: Duration(seconds: 2),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final rect = tester.getRect(snackBarCard());
    final barRect = tester.getRect(
      find.byKey(const ValueKey<String>('wide-bar')),
    );
    expect(rect.width, closeTo(560, 0.5));
    expect(
      rect.bottom,
      closeTo(barRect.top - SnackBarClearanceHost.defaultGap, 1.0),
    );
    final material = tester.widget<Material>(snackBarCard());
    expect(
      material.color!.a,
      greaterThanOrEqualTo(AppGlassSnackBarTheme.minOpacity - 0.01),
    );

    await pumpFor(tester, const Duration(seconds: 3));
  });

  testWidgets('clamps bottom inset on a very short viewport without overflow', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 320);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    late BuildContext pageContext;
    await tester.pumpWidget(
      MaterialApp(
        theme: expressiveTestTheme(Brightness.light),
        home: SnackBarClearanceHost(
          child: Scaffold(
            body: Builder(
              builder: (context) {
                pageContext = context;
                return Stack(
                  children: <Widget>[
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: SnackBarClearanceArea(
                        child: Container(height: 260),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    unawaited(
      HomeHintVisibilityScope.showTrackedSnackBar(
        context: pageContext,
        snackBar: const SnackBar(
          content: Text('Clamped hint'),
          duration: Duration(seconds: 2),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    final rect = tester.getRect(snackBarCard());
    expect(rect.top, greaterThanOrEqualTo(0));

    await pumpFor(tester, const Duration(seconds: 3));
  });

  testWidgets('nested host delegates to root and off-screen page is ignored', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final pages = PageController();
    addTearDown(pages.dispose);
    late BuildContext pageContext;
    await tester.pumpWidget(
      MaterialApp(
        theme: expressiveTestTheme(Brightness.light),
        home: SnackBarClearanceHost(
          child: Scaffold(
            body: Builder(
              builder: (context) {
                pageContext = context;
                return PageView(
                  controller: pages,
                  children: <Widget>[
                    const SizedBox.expand(),
                    _KeepAliveTestPage(
                      child: SnackBarClearanceHost(
                        child: Scaffold(
                          body: Stack(
                            children: <Widget>[
                              Positioned(
                                left: 0,
                                right: 0,
                                bottom: 16,
                                child: SnackBarClearanceArea(
                                  child: Container(
                                    key: const ValueKey<String>('nested-bar'),
                                    height: 64,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 滑到第 1 页：嵌套宿主透传给根宿主，提示条避开 nested-bar。
    pages.jumpToPage(1);
    await tester.pumpAndSettle();
    unawaited(
      HomeHintVisibilityScope.showTrackedSnackBar(
        context: pageContext,
        snackBar: const SnackBar(
          content: Text('Page 1'),
          duration: Duration(seconds: 2),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final nestedRect = tester.getRect(
      find.byKey(const ValueKey<String>('nested-bar')),
    );
    expect(
      tester.getRect(snackBarCard()).bottom,
      closeTo(nestedRect.top - SnackBarClearanceHost.defaultGap, 1.0),
    );
    await pumpFor(tester, const Duration(seconds: 3));

    // 滑回第 0 页：第 1 页保活但已滚出屏幕，其底栏不应继续抬高提示条。
    pages.jumpToPage(0);
    await tester.pumpAndSettle();
    unawaited(
      HomeHintVisibilityScope.showTrackedSnackBar(
        context: pageContext,
        snackBar: const SnackBar(
          content: Text('Page 0'),
          duration: Duration(seconds: 2),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.getRect(snackBarCard()).bottom, closeTo(800 - 16, 1.0));
    await pumpFor(tester, const Duration(seconds: 3));
  });

  testWidgets(
    'tracks live clearance up and down while SnackBar stays visible',
    (tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final hintController = HomeHintVisibilityController();
      addTearDown(hintController.dispose);
      final barHeight = ValueNotifier<double>(60);
      addTearDown(barHeight.dispose);
      late BuildContext pageContext;

      await tester.pumpWidget(
        MaterialApp(
          theme: expressiveTestTheme(Brightness.light),
          builder: (context, child) => HomeHintVisibilityScope(
            controller: hintController,
            child: child!,
          ),
          home: SnackBarClearanceHost(
            child: Scaffold(
              body: Builder(
                builder: (context) {
                  pageContext = context;
                  return ValueListenableBuilder<double>(
                    valueListenable: barHeight,
                    builder: (context, height, _) => Stack(
                      children: <Widget>[
                        if (height > 0)
                          Positioned(
                            left: 0,
                            right: 0,
                            bottom: 16,
                            child: SnackBarClearanceArea(
                              child: Container(
                                key: const ValueKey<String>('temp-bar'),
                                height: height,
                              ),
                            ),
                          ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 初始停在 60dp 工具栏上方 16dp。
      unawaited(
        HomeHintVisibilityScope.showTrackedSnackBar(
          context: pageContext,
          snackBar: const SnackBar(
            content: Text('Live'),
            duration: Duration(seconds: 6),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final collapsedBottom = 800 - 16 - 60 - 16.0;
      expect(
        tester.getRect(snackBarCard()).bottom,
        closeTo(collapsedBottom, 1),
      );

      // 提示停留期间工具栏展开变高：立即抬到展开后的上方。
      barHeight.value = 220;
      await tester.pumpAndSettle();
      final expandedBottom = 800 - 16 - 220 - 16.0;
      expect(tester.getRect(snackBarCard()).bottom, closeTo(expandedBottom, 1));

      // 工具栏收起回 60dp：提示随之回落到 60dp 上方。
      barHeight.value = 60;
      await tester.pumpAndSettle();
      expect(
        tester.getRect(snackBarCard()).bottom,
        closeTo(collapsedBottom, 1),
      );

      // 工具栏彻底消失：提示回落到底部默认位置。
      barHeight.value = 0;
      await tester.pumpAndSettle();
      expect(tester.getRect(snackBarCard()).bottom, closeTo(800 - 16, 1.0));

      // 工具栏再次出现：立即重新抬高。
      barHeight.value = 60;
      await tester.pumpAndSettle();
      expect(
        tester.getRect(snackBarCard()).bottom,
        closeTo(collapsedBottom, 1),
      );
      await pumpFor(tester, const Duration(seconds: 7));
    },
  );

  testWidgets(
    'ignores off-screen PageView obstacle clipped behind a side rail',
    (tester) async {
      tester.view.physicalSize = const Size(1100, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final pages = PageController();
      addTearDown(pages.dispose);
      late BuildContext pageContext;

      await tester.pumpWidget(
        MaterialApp(
          theme: expressiveTestTheme(Brightness.light),
          home: SnackBarClearanceHost(
            child: Scaffold(
              body: Builder(
                builder: (context) {
                  pageContext = context;
                  return Row(
                    children: <Widget>[
                      // 模拟宽窗口首页左侧 96dp 导航栏：第 0 页滚到左侧时，其右缘
                      // 96dp 仍在宿主横坐标 [0, 96] 内，但已被 PageView 视口裁掉。
                      const SizedBox(width: 96),
                      Expanded(
                        child: PageView(
                          controller: pages,
                          allowImplicitScrolling: true,
                          children: <Widget>[
                            _KeepAliveTestPage(
                              child: Stack(
                                children: <Widget>[
                                  Positioned(
                                    right: 16,
                                    bottom: 16,
                                    child: const SnackBarClearanceArea(
                                      child: SizedBox(
                                        key: ValueKey<String>(
                                          'rail-clipped-fab',
                                        ),
                                        width: 48,
                                        height: 48,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox.expand(),
                          ],
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 留在第 0 页时正常避让。
      unawaited(
        HomeHintVisibilityScope.showTrackedSnackBar(
          context: pageContext,
          snackBar: const SnackBar(
            content: Text('Tab 0'),
            duration: Duration(seconds: 2),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final fabRect = tester.getRect(
        find.byKey(const ValueKey<String>('rail-clipped-fab')),
      );
      expect(
        tester.getRect(snackBarCard()).bottom,
        closeTo(fabRect.top - SnackBarClearanceHost.defaultGap, 1.0),
      );
      await pumpFor(tester, const Duration(seconds: 3));

      // 切到第 1 页：第 0 页的按钮已被 PageView 视口裁出（即使落在左侧导航栏之后），
      // 第 1 页提示必须落在默认底部位置，不被串页抬高。
      pages.jumpToPage(1);
      await tester.pumpAndSettle();
      unawaited(
        HomeHintVisibilityScope.showTrackedSnackBar(
          context: pageContext,
          snackBar: const SnackBar(
            content: Text('Tab 1'),
            duration: Duration(seconds: 2),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.getRect(snackBarCard()).bottom, closeTo(800 - 16, 1.0));
      await pumpFor(tester, const Duration(seconds: 3));
    },
  );

  testWidgets(
    'tracks bottom bar revealed via SizeTransition without resizing',
    (tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final visible = ValueNotifier<bool>(false);
      addTearDown(visible.dispose);
      late BuildContext pageContext;

      await tester.pumpWidget(
        MaterialApp(
          theme: expressiveTestTheme(Brightness.light),
          home: SnackBarClearanceHost(
            child: Scaffold(
              body: Builder(
                builder: (context) {
                  pageContext = context;
                  return Column(
                    children: <Widget>[
                      const Expanded(child: SizedBox.shrink()),
                      ValueListenableBuilder<bool>(
                        valueListenable: visible,
                        builder: (context, show, _) => AnimatedSwitcher(
                          duration: const Duration(milliseconds: 200),
                          transitionBuilder: (child, animation) =>
                              SizeTransition(
                                sizeFactor: animation,
                                alignment: Alignment.topCenter,
                                child: child,
                              ),
                          child: show
                              ? SnackBarClearanceArea(
                                  key: const ValueKey<String>('size-bar-area'),
                                  child: Container(
                                    key: const ValueKey<String>('size-bar'),
                                    height: 68,
                                  ),
                                )
                              : const SizedBox.shrink(
                                  key: ValueKey<String>('size-bar-empty'),
                                ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 展开只移动位置不改子尺寸的 SizeTransition：提示条仍应落在其上方。
      visible.value = true;
      await tester.pumpAndSettle();
      final barRect = tester.getRect(
        find.byKey(const ValueKey<String>('size-bar')),
      );

      unawaited(
        HomeHintVisibilityScope.showTrackedSnackBar(
          context: pageContext,
          snackBar: const SnackBar(
            content: Text('Size transitioned'),
            duration: Duration(seconds: 2),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester.getRect(snackBarCard()).bottom,
        closeTo(barRect.top - SnackBarClearanceHost.defaultGap, 1.0),
      );
      await pumpFor(tester, const Duration(seconds: 3));
    },
  );
}

class _KeepAliveTestPage extends StatefulWidget {
  const _KeepAliveTestPage({required this.child});

  final Widget child;

  @override
  State<_KeepAliveTestPage> createState() => _KeepAliveTestPageState();
}

class _KeepAliveTestPageState extends State<_KeepAliveTestPage>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}
