import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/ui/diaries/widgets/diary_swipe_action_background.dart';
import 'package:node_diary/ui/diaries/widgets/diary_swipe_action_item.dart';

import '../../../support/expressive_test_theme.dart';

// 双向可选动作、行首不收起动作（collapseOnSwipe: false）、释放无动作方向给外层
// PageView，以及拖动途中撤掉行尾动作的回归。

const _itemWidth = 360.0;
const _itemHeight = 144.0;
const _radius = 24.0;
const _cardKey = ValueKey<String>('card');

ColorScheme get _scheme => expressiveTestTheme(Brightness.light).colorScheme;

SwipeActionSpec _spec(VoidCallback onSwiped, {bool collapseOnSwipe = true}) =>
    SwipeActionSpec(
      icon: FontAwesomeIcons.calendarDay,
      actionColor: _scheme.tertiaryContainer,
      actionIconColor: _scheme.onTertiaryContainer,
      collapseOnSwipe: collapseOnSwipe,
      onSwiped: onSwiped,
    );

Widget _host({
  SwipeActionSpec? endAction,
  SwipeActionSpec? startAction,
  bool releaseStartDrags = false,
  bool releaseEndDrags = false,
  TextDirection textDirection = TextDirection.ltr,
}) {
  final theme = expressiveTestTheme(Brightness.light);
  return MaterialApp(
    theme: theme,
    home: Directionality(
      textDirection: textDirection,
      child: Scaffold(
        body: Center(
          child: SizedBox(
            width: _itemWidth,
            height: _itemHeight,
            child: DiarySwipeActionItem(
              diaryId: 'todo-1',
              enabled: true,
              borderRadius: _radius,
              endAction: endAction,
              startAction: startAction,
              releaseStartDrags: releaseStartDrags,
              releaseEndDrags: releaseEndDrags,
              child: Container(key: _cardKey, color: theme.colorScheme.surface),
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('a start action with collapseOnSwipe false fires on release and '
      'springs back to rest', (tester) async {
    var startCount = 0;
    await tester.pumpWidget(
      _host(startAction: _spec(() => startCount++, collapseOnSwipe: false)),
    );
    final restingOrigin = tester.getTopLeft(find.byKey(_cardKey));
    // 只有行首动作时，只建一层背景。
    expect(find.byType(DiarySwipeActionBackground), findsOneWidget);

    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(_cardKey)),
    );
    await gesture.moveBy(const Offset(180, 0));
    await tester.pumpAndSettle();
    expect(find.byKey(DiarySwipeActionItem.startBackgroundKey), findsOneWidget);

    await gesture.up();
    await tester.pump();
    // 不收起的动作松手即触发，卡片仍在树中。
    expect(startCount, 1);
    expect(find.byKey(_cardKey), findsOneWidget);

    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.byKey(_cardKey)), restingOrigin);
    expect(find.byKey(DiarySwipeActionItem.startBackgroundKey), findsNothing);

    // 弹回原位后仍可再次触发。
    await tester.drag(find.byKey(_cardKey), const Offset(200, 0));
    await tester.pumpAndSettle();
    expect(startCount, 2);
  });

  testWidgets('without an end action, dragging left stays put when not '
      'releasing and passes through to a PageView when releasing', (
    tester,
  ) async {
    var startCount = 0;
    await tester.pumpWidget(
      _host(startAction: _spec(() => startCount++), releaseEndDrags: false),
    );
    final restingOrigin = tester.getTopLeft(find.byKey(_cardKey));

    await tester.drag(find.byKey(_cardKey), const Offset(-200, 0));
    await tester.pumpAndSettle();
    expect(startCount, 0);
    expect(tester.getTopLeft(find.byKey(_cardKey)), restingOrigin);

    // 开启 releaseEndDrags：左滑交给外层 PageView 翻到下一页。
    final controller = PageController(initialPage: 1);
    addTearDown(controller.dispose);
    final theme = expressiveTestTheme(Brightness.light);
    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        home: Scaffold(
          body: PageView(
            controller: controller,
            children: <Widget>[
              const Center(child: Text('page-0')),
              Center(
                child: SizedBox(
                  width: _itemWidth,
                  height: _itemHeight,
                  child: DiarySwipeActionItem(
                    diaryId: 'todo-1',
                    enabled: true,
                    borderRadius: _radius,
                    startAction: _spec(
                      () => startCount++,
                      collapseOnSwipe: false,
                    ),
                    releaseStartDrags: true,
                    releaseEndDrags: true,
                    child: Container(
                      key: _cardKey,
                      color: theme.colorScheme.surface,
                    ),
                  ),
                ),
              ),
              const Center(child: Text('page-2')),
            ],
          ),
        ),
      ),
    );

    await tester.drag(find.byKey(_cardKey), const Offset(-500, 0));
    await tester.pumpAndSettle();
    expect(controller.page?.round(), 2);
    expect(startCount, 0);
  });

  testWidgets('without either action, no backgrounds build and both swipe '
      'directions pass through to a PageView', (tester) async {
    final controller = PageController(initialPage: 1);
    addTearDown(controller.dispose);
    final theme = expressiveTestTheme(Brightness.light);
    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        home: Scaffold(
          body: PageView(
            controller: controller,
            children: <Widget>[
              const Center(child: Text('page-0')),
              Center(
                child: SizedBox(
                  width: _itemWidth,
                  height: _itemHeight,
                  child: DiarySwipeActionItem(
                    diaryId: 'todo-1',
                    enabled: true,
                    borderRadius: _radius,
                    releaseStartDrags: true,
                    releaseEndDrags: true,
                    child: Container(
                      key: _cardKey,
                      color: theme.colorScheme.surface,
                    ),
                  ),
                ),
              ),
              const Center(child: Text('page-2')),
            ],
          ),
        ),
      ),
    );
    expect(find.byType(DiarySwipeActionBackground), findsNothing);

    await tester.drag(find.byKey(_cardKey), const Offset(500, 0));
    await tester.pumpAndSettle();
    expect(controller.page?.round(), 0);

    controller.jumpToPage(1);
    await tester.pumpAndSettle();
    await tester.drag(find.byKey(_cardKey), const Offset(-500, 0));
    await tester.pumpAndSettle();
    expect(controller.page?.round(), 2);
  });

  testWidgets('removing the end action mid-drag puts the card back', (
    tester,
  ) async {
    var endCount = 0;
    await tester.pumpWidget(_host(endAction: _spec(() => endCount++)));
    final restingOrigin = tester.getTopLeft(find.byKey(_cardKey));

    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(_cardKey)),
    );
    await gesture.moveBy(const Offset(-200, 0));
    await tester.pump();
    await tester.pumpWidget(_host(endAction: null));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.byKey(_cardKey)), restingOrigin);

    await gesture.up();
    await tester.pumpAndSettle();
    expect(endCount, 0);
  });
}
