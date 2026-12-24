import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/ui/widgets/scroll_ensure_visible.dart';

void main() {
  group('ensureVisibleAlongAxis', () {
    testWidgets(
      'scrolls vertical pane without dragging outer horizontal PageView (#633)',
      (WidgetTester tester) async {
        final pageController = PageController();
        final verticalController = ScrollController();
        final targetKey = GlobalKey();
        var maxPageDrift = 0.0;
        pageController.addListener(() {
          if (!pageController.hasClients) return;
          final drift = pageController.offset.abs();
          if (drift > maxPageDrift) {
            maxPageDrift = drift;
          }
        });
        addTearDown(() {
          pageController.dispose();
          verticalController.dispose();
        });

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 1200,
                height: 700,
                child: PageView(
                  controller: pageController,
                  physics: const NeverScrollableScrollPhysics(),
                  children: <Widget>[
                    // 模拟 PC 宽窗口首页双栏：左栏列表 + 右栏预览面板。
                    Row(
                      children: <Widget>[
                        const SizedBox(width: 480),
                        Expanded(
                          child: SingleChildScrollView(
                            controller: verticalController,
                            child: Column(
                              children: <Widget>[
                                const SizedBox(height: 1200),
                                SizedBox(
                                  key: targetKey,
                                  height: 80,
                                  child: const Text('target comment'),
                                ),
                                const SizedBox(height: 600),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                    const Center(child: Text('adjacent tab')),
                  ],
                ),
              ),
            ),
          ),
        );

        final future = ensureVisibleAlongAxis(
          targetKey.currentContext!,
          alignment: 0.28,
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOut,
        );
        for (var i = 0; i < 12; i++) {
          await tester.pump(const Duration(milliseconds: 30));
        }
        await future;

        expect(verticalController.offset, greaterThan(500));
        expect(maxPageDrift, 0.0);
        expect(pageController.offset, 0.0);
      },
    );

    testWidgets(
      'scrolls inner horizontal strip without moving vertical list or outer horizontal PageView',
      (WidgetTester tester) async {
        final pageController = PageController();
        final verticalController = ScrollController();
        final horizontalController = ScrollController();
        final chipKey = GlobalKey();
        var maxPageDrift = 0.0;
        pageController.addListener(() {
          if (!pageController.hasClients) return;
          final drift = pageController.offset.abs();
          if (drift > maxPageDrift) {
            maxPageDrift = drift;
          }
        });
        addTearDown(() {
          pageController.dispose();
          verticalController.dispose();
          horizontalController.dispose();
        });

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 600,
                height: 500,
                child: PageView(
                  controller: pageController,
                  children: <Widget>[
                    SingleChildScrollView(
                      controller: verticalController,
                      child: Column(
                        children: <Widget>[
                          const SizedBox(height: 200),
                          SizedBox(
                            height: 60,
                            child: SingleChildScrollView(
                              controller: horizontalController,
                              scrollDirection: Axis.horizontal,
                              child: Row(
                                children: <Widget>[
                                  const SizedBox(width: 900),
                                  SizedBox(
                                    key: chipKey,
                                    width: 100,
                                    height: 40,
                                    child: const Text('chip'),
                                  ),
                                  const SizedBox(width: 400),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 900),
                        ],
                      ),
                    ),
                    const Center(child: Text('page 2')),
                  ],
                ),
              ),
            ),
          ),
        );

        final future = ensureVisibleAlongAxis(
          chipKey.currentContext!,
          axis: Axis.horizontal,
          alignment: 0.5,
          duration: const Duration(milliseconds: 200),
        );
        for (var i = 0; i < 10; i++) {
          await tester.pump(const Duration(milliseconds: 30));
        }
        await future;

        expect(horizontalController.offset, greaterThan(400));
        expect(verticalController.offset, 0.0);
        expect(maxPageDrift, 0.0);
        expect(pageController.offset, 0.0);
      },
    );

    testWidgets(
      'crosses inner horizontal scrollable to reveal item in outer vertical scrollable',
      (WidgetTester tester) async {
        final verticalController = ScrollController();
        final horizontalController = ScrollController();
        final chipKey = GlobalKey();
        addTearDown(() {
          verticalController.dispose();
          horizontalController.dispose();
        });

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 400,
                height: 400,
                child: SingleChildScrollView(
                  controller: verticalController,
                  child: Column(
                    children: <Widget>[
                      const SizedBox(height: 900),
                      SizedBox(
                        height: 60,
                        child: SingleChildScrollView(
                          controller: horizontalController,
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: <Widget>[
                              SizedBox(
                                key: chipKey,
                                width: 120,
                                height: 40,
                                child: const Text('chip'),
                              ),
                              const SizedBox(width: 600),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 600),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );

        await ensureVisibleAlongAxis(
          chipKey.currentContext!,
          axis: Axis.vertical,
          alignment: 0.2,
        );
        await tester.pump();

        expect(verticalController.offset, greaterThan(600));
        expect(horizontalController.offset, 0.0);
      },
    );

    testWidgets(
      'passes through non-scrollable inner vertical shell to scroll outer vertical view',
      (WidgetTester tester) async {
        final outerController = ScrollController();
        final targetKey = GlobalKey();
        addTearDown(outerController.dispose);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 400,
                height: 400,
                child: SingleChildScrollView(
                  controller: outerController,
                  child: Column(
                    children: <Widget>[
                      const SizedBox(height: 800),
                      SingleChildScrollView(
                        primary: false,
                        physics: const NeverScrollableScrollPhysics(),
                        child: Column(
                          children: <Widget>[
                            const SizedBox(height: 200),
                            SizedBox(
                              key: targetKey,
                              height: 60,
                              child: const Text('nested target'),
                            ),
                            const SizedBox(height: 400),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );

        await ensureVisibleAlongAxis(targetKey.currentContext!, alignment: 0.2);
        await tester.pump();

        expect(outerController.offset, greaterThan(700));
      },
    );

    testWidgets('is a safe no-op without scrollable or after unmount', (
      WidgetTester tester,
    ) async {
      final targetKey = GlobalKey();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                key: targetKey,
                width: 100,
                height: 40,
                child: const Text('standalone'),
              ),
            ),
          ),
        ),
      );

      final ctx = targetKey.currentContext!;
      await ensureVisibleAlongAxis(ctx, alignment: 0.28);

      // 卸载后再调用不应抛异常。
      await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
      await ensureVisibleAlongAxis(ctx, alignment: 0.28);
    });
  });
}
