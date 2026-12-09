import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/services/settings_service.dart';
import 'package:node_diary/ui/todos/controllers/todo_focus_controller.dart';
import 'package:node_diary/ui/todos/controllers/todo_focus_sound.dart';
import 'package:node_diary/ui/todos/models/todo_settings.dart';
import 'package:node_diary/ui/todos/pages/todo_focus_page.dart';
import 'package:node_diary/ui/todos/pages/todos_page.dart';
import 'package:node_diary/ui/todos/providers/todo_reminder_providers.dart';
import 'package:node_diary/core/services/todo_reminders/todo_focus_format.dart';
import 'package:node_diary/ui/todos/widgets/todo_focus_banner.dart';
import 'package:node_diary/ui/todos/widgets/todo_focus_today_card.dart';
import 'package:node_diary/ui/widgets/container_transform/container_transform_route.dart';

import '../../support/fake_todo_focus_sound.dart';
import '../../support/fake_todo_notifications.dart';
import 'todos_page_harness.dart';

/// “今天”视图的专注卡：今天专注了多久、几段与连续几天；开始键按设置的时长
/// 开始一段并从卡片展开进专注页；回到待办页后卡片只写状态与预计结束时刻、
/// 不走秒；专注计时关着时没有这张卡。其他视图顶上的胶囊同样只写预计结束。
void main() {
  final start = DateTime(2026, 11, 28, 9);
  late DateTime clock;

  Future<void> settle(WidgetTester tester) async {
    await settleTodos(tester);
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<AppDatabase> pump(
    WidgetTester tester, {
    bool focusOn = true,
    TodoSettings? todoSettings,
  }) {
    clock = start;
    return pumpTodosPage(
      tester,
      now: () => clock,
      todoSettings: todoSettings,
      prepare: (SettingsService settings) => settings.setAppFeaturesRaw(
        focusOn ? '{"todos":true}' : '{"todos":true,"todoFocus":false}',
      ),
      seed: (AppDatabase db) async {
        // 昨天一段、今天早上一段：今天 25 分钟、1 段、连续 2 天。
        for (final day in <int>[27, 28]) {
          final begin = DateTime(2026, 11, day, 7);
          await db.addTodoFocusSession(
            TodoFocusInput(
              todoId: null,
              startedAt: begin,
              endedAt: begin.add(const Duration(minutes: 25)),
              plannedSeconds: 1500,
              focusedSeconds: 1500,
              outcome: TodoFocusOutcome.completed,
            ),
          );
        }
      },
      overrides: [
        todoNotificationGatewayProvider.overrideWithValue(
          FakeTodoNotificationGateway(),
        ),
        todoFocusSoundEngineProvider.overrideWithValue(
          FakeTodoFocusSoundEngine(),
        ),
      ],
    );
  }

  Finder inCard(Finder finder) =>
      find.descendant(of: find.byType(TodoFocusTodayCard), matching: finder);

  testWidgets('starts a session, expands into the focus page, no ticking clock '
      'back in the list', (tester) async {
    await pump(tester);
    final l10n = todoL10n(tester);

    expect(find.byType(TodoFocusTodayCard), findsOneWidget);
    expect(find.byType(TodoFocusBanner), findsNothing, reason: '今天视图用卡片');
    expect(inCard(find.text(l10n.todoFocusTodayCardTitle)), findsOneWidget);
    // 总时长逐位滚动，整串文字在它的 Semantics 上（卡片的点按把语义并在
    // 一起，按语义树找不到单独这一串）。
    final total = TodoFocusFormat.durationSmart(l10n, 1500);
    expect(
      inCard(
        find.byWidgetPredicate(
          (Widget w) => w is Semantics && w.properties.label == total,
        ),
      ),
      findsOneWidget,
    );
    expect(
      inCard(
        find.text(
          '${l10n.todoFocusSessionsCount(1)} · ${l10n.todoFocusStreakDays(2)}',
        ),
      ),
      findsOneWidget,
    );

    await tester.tap(find.byTooltip(l10n.todoFocusStart(25)));
    await tester.pump();
    // 展开的首帧新页面只排版、不上屏（见 ContainerTransformPageRoute）。
    final route = ModalRoute.of(
      tester.element(find.byType(TodoFocusPage, skipOffstage: false)),
    );
    expect(route, isA<ContainerTransformPageRoute<void>>());
    await settle(tester);
    expect(find.bySemanticsLabel('25:00'), findsOneWidget);

    clock = start.add(const Duration(minutes: 3));
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.byTooltip(l10n.commonBack).last);
    await settle(tester);
    expect(find.byType(TodoFocusPage), findsNothing);
    expect(inCard(find.text(l10n.todoFocusInProgress)), findsOneWidget);
    expect(inCard(find.text(l10n.todoFocusFreeSession)), findsOneWidget);
    expect(inCard(find.text(l10n.todoFocusEndsAt('09:25'))), findsOneWidget);
    // 不走秒：卡片里没有“22:00”这样的倒计时。
    expect(
      inCard(find.textContaining(RegExp(r'^\d{1,2}:\d{2}$'))),
      findsNothing,
    );

    // 点卡片回到正在走的那一段。
    await tester.tap(find.byTooltip(l10n.todoFocusBackToPage));
    await settle(tester);
    expect(find.byType(TodoFocusPage), findsOneWidget);
    await unmountTodos(tester);
  });

  testWidgets('all view also shows the focus card instead of the pill', (
    tester,
  ) async {
    await pump(tester, todoSettings: const TodoSettings(defaultViewKey: 'all'));
    final l10n = todoL10n(tester);
    expect(find.byType(TodoFocusTodayCard), findsOneWidget);
    expect(find.byType(TodoFocusBanner), findsNothing, reason: '全部视图与今天共用专注卡');

    final container = ProviderScope.containerOf(
      tester.element(find.byType(TodosPage)),
    );
    await container
        .read(todoFocusProvider.notifier)
        .start(todoId: null, title: '');
    await settle(tester);
    expect(inCard(find.text(l10n.todoFocusInProgress)), findsOneWidget);
    expect(inCard(find.text(l10n.todoFocusEndsAt('09:25'))), findsOneWidget);
    expect(find.byType(TodoFocusBanner), findsNothing);
    await unmountTodos(tester);
  });

  testWidgets('outside Today and All the pill shows when it ends, without '
      'ticking, and expands into the focus page', (tester) async {
    await pump(
      tester,
      todoSettings: const TodoSettings(defaultViewKey: 'inbox'),
    );
    final l10n = todoL10n(tester);
    expect(find.byType(TodoFocusTodayCard), findsNothing);

    final container = ProviderScope.containerOf(
      tester.element(find.byType(TodosPage)),
    );
    await container
        .read(todoFocusProvider.notifier)
        .start(todoId: null, title: '');
    await settle(tester);
    final label = l10n.todoFocusBannerRunning(
      l10n.todoFocusEndsAtCompact('09:25'),
    );
    expect(find.text(label), findsOneWidget);

    // 三分钟过去，胶囊上的字不变，也不出现剩余“22:00”。
    clock = start.add(const Duration(minutes: 3));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text(label), findsOneWidget);
    expect(find.textContaining('22:00'), findsNothing);

    // 暂停后写“已暂停”。
    await container.read(todoFocusProvider.notifier).pause();
    await settle(tester);
    expect(find.text(l10n.todoFocusBannerPaused), findsOneWidget);

    await tester.tap(find.text(l10n.todoFocusBannerPaused));
    await tester.pump();
    final route = ModalRoute.of(
      tester.element(find.byType(TodoFocusPage, skipOffstage: false)),
    );
    expect(route, isA<ContainerTransformPageRoute<void>>());
    await settle(tester);
    await unmountTodos(tester);
  });

  testWidgets('no card when the focus timer is off', (tester) async {
    await pump(tester, focusOn: false);
    expect(find.byType(TodoFocusTodayCard), findsNothing);
    expect(find.text(todoL10n(tester).todoFocusTodayCardTitle), findsNothing);
    await unmountTodos(tester);
  });
}
