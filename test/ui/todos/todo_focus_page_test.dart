import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/services/desktop_window_service.dart';
import 'package:node_diary/core/services/settings_service.dart';
import 'package:node_diary/ui/todos/controllers/todo_focus_controller.dart';
import 'package:node_diary/ui/todos/controllers/todo_focus_sound.dart';
import 'package:node_diary/ui/todos/models/todo_settings.dart';
import 'package:node_diary/ui/todos/pages/todo_focus_page.dart';
import 'package:node_diary/ui/todos/providers/todo_providers.dart';
import 'package:node_diary/ui/todos/providers/todo_reminder_providers.dart';
import 'package:node_diary/ui/todos/sections/todo_detail_body.dart';
import 'package:node_diary/ui/todos/widgets/todo_focus_banner.dart';
import 'package:node_diary/ui/todos/widgets/todo_focus_dial.dart';
import 'package:node_diary/ui/todos/widgets/todo_focus_dial_painter.dart';
import 'package:node_diary/ui/todos/widgets/todo_focus_task_card.dart';

import '../../support/fake_todo_notifications.dart';
import 'todos_page_harness.dart';

class _FakeFocusSoundEngine implements TodoFocusSoundEngine {
  String ambience = 'none';
  double ambienceVolume = 0.6;
  double chimeVolume = 0.7;
  double tickVolume = 0.5;
  int chimeCount = 0;
  int tickCount = 0;
  int clickCount = 0;

  @override
  Future<void> setAmbienceVolume(double v) async => ambienceVolume = v;

  @override
  Future<void> setChimeVolume(double v) async => chimeVolume = v;

  @override
  Future<void> setTickVolume(double v) async => tickVolume = v;

  @override
  Future<void> setAmbience(String id) async => ambience = id;

  @override
  Future<void> stopAmbience() async => ambience = 'none';

  @override
  Future<void> playChime({required bool isBreak}) async => chimeCount++;

  @override
  Future<void> playTick({required bool high}) async => tickCount++;

  @override
  Future<void> playClick({required bool major}) async => clickCount++;

  @override
  Future<void> dispose() async {}
}

/// 专注计时页：
/// - 从详情“更多”开始专注，暂停 / 继续，加 5 分钟，走完后完成这条待办；
/// - 专注途中就地勾选子步骤、切换纯净模式（含系统栏切换）与打开自定义面板；
/// - 自定义面板切换预设、表盘、标签页、时长与两段恢复默认；
/// - 准备态快捷时长、挑选待办、今日时间线与开始专注；
/// - 宽窗口双栏工作台与桌面键盘快捷键（Space / `+` / `Z` / `C` / Esc）；
/// - 达到 240 分钟上限提示、长按防误触结束、跳过休息直接进下一轮；
/// - 减少动画、暗色主题正常；专注计时关着时无入口。
void main() {
  final start = DateTime(2026, 11, 28, 9);
  late DateTime clock;
  late _FakeFocusSoundEngine soundEngine;

  Future<void> settle(WidgetTester tester) async {
    await settleTodos(tester);
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<AppDatabase> pump(
    WidgetTester tester, {
    bool focusOn = true,
    double width = 430,
    double height = 960,
    ThemeMode themeMode = ThemeMode.light,
    Future<void> Function(AppDatabase db)? seed,
  }) {
    clock = start;
    soundEngine = _FakeFocusSoundEngine();
    return pumpTodosPage(
      tester,
      width: width,
      height: height,
      brightness: themeMode == ThemeMode.dark
          ? Brightness.dark
          : Brightness.light,
      now: () => clock,
      todoSettings: const TodoSettings(defaultViewKey: 'all'),
      seed: seed ?? (db) => db.createTodo(const TodoInput(title: '写报告')),
      prepare: (SettingsService settings) async {
        await settings.setAppFeaturesRaw(
          focusOn ? '{"todos":true}' : '{"todos":true,"todoFocus":false}',
        );
      },
      overrides: [
        todoNotificationGatewayProvider.overrideWithValue(
          FakeTodoNotificationGateway(),
        ),
        todoFocusSoundEngineProvider.overrideWithValue(soundEngine),
      ],
    );
  }

  Future<void> openMenu(WidgetTester tester, {String title = '写报告'}) async {
    await tester.tap(find.text(title));
    await settle(tester);
    expect(find.byType(TodoDetailBody), findsOneWidget);
    await tester.tap(
      find.descendant(
        of: find.byType(TodoDetailBody),
        matching: find.byTooltip(todoL10n(tester).todoMore),
      ),
    );
    await settle(tester);
  }

  Future<void> openFocusFromDetails(
    WidgetTester tester, {
    String title = '写报告',
  }) async {
    await openMenu(tester, title: title);
    await tester.tap(find.text(todoL10n(tester).todoFocusAction));
    await settle(tester);
    expect(find.byType(TodoFocusPage), findsOneWidget);
  }

  testWidgets('focus from the details, pause, extend, run out and complete', (
    tester,
  ) async {
    final db = await pump(tester);
    final l10n = todoL10n(tester);
    await openFocusFromDetails(tester);

    expect(find.text(l10n.todoFocusPhaseFocus(1, 4)), findsOneWidget);
    expect(find.bySemanticsLabel('25:00'), findsOneWidget);
    expect(find.byType(TodoFocusTaskCard), findsOneWidget);

    await tester.tap(find.byTooltip(l10n.todoFocusPause));
    await settle(tester);
    expect(find.byTooltip(l10n.todoFocusResume), findsOneWidget);
    expect(find.text(l10n.todoFocusPaused), findsOneWidget);

    // 暂停中加 5 分钟，倒计时立即跳到 30:00。
    await tester.tap(find.byTooltip(l10n.todoFocusExtend));
    await settle(tester);
    expect(find.bySemanticsLabel('30:00'), findsOneWidget);

    await tester.tap(find.byTooltip(l10n.todoFocusResume));
    await settle(tester);
    expect(find.byTooltip(l10n.todoFocusPause), findsOneWidget);

    // 墙钟走过 31 分钟，控制器每秒看一次。
    clock = start.add(const Duration(minutes: 31));
    await tester.pump(const Duration(seconds: 1));
    await settle(tester);
    expect(find.text(l10n.todoFocusDoneTitle), findsOneWidget);
    expect(soundEngine.chimeCount, 1);

    void expectEndedBadgeAligned() {
      final dialFinder = find.byType(TodoFocusDial);
      final dialWidget = tester.widget<TodoFocusDial>(dialFinder);
      final paints = find.descendant(
        of: dialFinder,
        matching: find.byType(CustomPaint),
      );
      RenderBox? dialBox;
      RenderBox? strokeBox;
      for (final element in paints.evaluate()) {
        final cp = element.widget as CustomPaint;
        final box = element.renderObject! as RenderBox;
        if (cp.painter is TodoFocusDialPainter) {
          dialBox = box;
        } else if (cp.painter != null) {
          strokeBox = box;
        }
      }
      expect(dialBox, isNotNull);
      expect(strokeBox, isNotNull);
      expect(dialBox!.size, Size.square(dialWidget.dialSize));
      final dialRect = MatrixUtils.transformRect(
        dialBox.getTransformTo(null),
        Offset.zero & dialBox.size,
      );
      final strokeRect = MatrixUtils.transformRect(
        strokeBox!.getTransformTo(null),
        Offset.zero & strokeBox.size,
      );
      expect((dialRect.center - strokeRect.center).distance, lessThan(0.01));
    }

    expectEndedBadgeAligned();

    final id = (await todoRowTitled(tester, db, '写报告')).todoId;
    final seconds = await tester.runAsync(
      () => db.watchTodoFocusSeconds(id).first,
    );
    expect(seconds, 1800);

    await tester.tap(find.text(l10n.todoFocusCompleteTodo));
    await settle(tester);
    final row = await todoRowTitled(tester, db, '写报告');
    expect(row.completedAt, isNotNull);
    expect(find.text(l10n.todoFocusTodoCompleted), findsOneWidget);

    // 回到待办页：顶上的胶囊写“时间到了”，点开回到专注页。
    await tester.tap(find.byTooltip(l10n.commonBack).last);
    await settle(tester);
    await tester.tapAt(const Offset(5, 5));
    await settle(tester);
    expect(find.text(l10n.todoFocusBannerEnded), findsOneWidget);
    await tester.tap(find.byType(TodoFocusBanner));
    await settle(tester);
    expect(find.byType(TodoFocusPage), findsOneWidget);
    expectEndedBadgeAligned();
    await tester.tap(find.text(l10n.todoFocusStop).last);
    await settle(tester);
    expect(find.byType(TodoFocusPage), findsNothing);
    await unmountTodos(tester);
  });

  testWidgets('toggle steps inline, toggle zen mode, customize and idle flow', (
    tester,
  ) async {
    final db = await pump(
      tester,
      seed: (db) async {
        final id = await db.createTodo(const TodoInput(title: '准备演讲'));
        await db.setTodoSteps(id, const <TodoStep>[
          TodoStep(id: 's1', title: '整理大纲'),
          TodoStep(id: 's2', title: '制作幻灯片'),
        ]);
      },
    );
    final l10n = todoL10n(tester);
    await openFocusFromDetails(tester, title: '准备演讲');

    // 任务卡平铺步骤，直接勾选并落库。
    expect(find.text('整理大纲'), findsOneWidget);
    expect(find.text('制作幻灯片'), findsOneWidget);
    await tester.tap(find.text('整理大纲'));
    await settle(tester);
    final updated = await todoRowTitled(tester, db, '准备演讲');
    final steps = decodeTodoSteps(updated.steps);
    expect(steps.first.done, isTrue);

    // 切换纯净模式：手机端隐藏系统栏、退出恢复。
    final systemUiCalls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'SystemChrome.setEnabledSystemUIMode') {
            systemUiCalls.add(call);
          }
          return null;
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null),
    );

    await tester.tap(find.byTooltip(l10n.todoFocusZenEnter));
    await settle(tester);
    expect(
      systemUiCalls.map((c) => c.arguments),
      contains('SystemUiMode.immersiveSticky'),
    );
    await tester.tap(find.byTooltip(l10n.todoFocusZenExit));
    await settle(tester);
    expect(systemUiCalls.last.arguments, 'SystemUiMode.edgeToEdge');

    // 打开自定义专注面板：切预设、切标签页与两段恢复默认。
    await tester.tap(find.byTooltip(l10n.todoFocusCustomize));
    await settle(tester);
    expect(find.text(l10n.todoFocusCustomize), findsOneWidget);
    await tester.tap(find.text(l10n.todoFocusPresetTide));
    await settle(tester);
    await tester.tap(find.text(l10n.todoFocusTabSound));
    await settle(tester);
    await tester.tap(find.text(l10n.todoFocusSoundTestChime));
    await settle(tester);
    expect(soundEngine.chimeCount, greaterThanOrEqualTo(1));

    // 两段恢复默认。
    await tester.tap(find.text(l10n.todoFocusReset));
    await settle(tester);
    expect(find.text(l10n.todoFocusResetConfirm), findsOneWidget);
    await tester.tap(find.text(l10n.todoFocusResetConfirm));
    await settle(tester);
    expect(find.text(l10n.todoFocusReset), findsOneWidget);

    // 关闭自定义面板。
    await tester.tap(find.byTooltip(l10n.todoFocusCustomize));
    await settle(tester);

    // 短按结束按钮（默认开启长按保护）给出提示、不中断计时。
    await tester.tap(find.byTooltip(l10n.todoFocusHoldToStopLabel));
    await settle(tester);
    expect(find.text(l10n.todoFocusHoldToStopHint), findsOneWidget);
    expect(
      ProviderScope.containerOf(
        tester.element(find.byType(TodoFocusPage)),
      ).read(todoFocusProvider).run,
      isNotNull,
    );

    // 停止进入准备态，切换快捷时长到 45 并挑选待办后开始专注。
    final container = ProviderScope.containerOf(
      tester.element(find.byType(TodoFocusPage)),
    );
    await container.read(todoFocusProvider.notifier).stop();
    await settle(tester);
    expect(find.text(l10n.todoFocusTodayHeading), findsOneWidget);

    await tester.tap(find.text('45'));
    await settle(tester);
    expect(container.read(todoSettingsProvider).focus.focusMinutes, 45);
    expect(find.bySemanticsLabel('45:00'), findsOneWidget);

    await tester.tap(find.text(l10n.todoFocusNoTodoTitle));
    await settle(tester);
    expect(find.text(l10n.todoFocusLinkTodoTitle), findsOneWidget);
    await tester.tap(find.text('准备演讲').last);
    await settle(tester);

    await tester.tap(find.text(l10n.todoFocusStartAction));
    await settle(tester);
    expect(find.byType(TodoFocusDial), findsOneWidget);
    expect(find.text('准备演讲'), findsWidgets);

    await unmountTodos(tester);
  });

  testWidgets('desktop wide workbench and keyboard shortcuts work', (
    tester,
  ) async {
    await pump(
      tester,
      width: 1200,
      height: 820,
      seed: (db) async {
        final id = await db.createTodo(const TodoInput(title: '重构引擎'));
        await db.setTodoSteps(id, const <TodoStep>[
          TodoStep(id: 'a', title: '拆分模块'),
          TodoStep(id: 'b', title: '补齐单测'),
        ]);
      },
    );
    final l10n = todoL10n(tester);
    await openFocusFromDetails(tester, title: '重构引擎');

    // 宽屏双栏：完整步骤直接平铺显示。
    expect(find.text('拆分模块'), findsOneWidget);
    expect(find.text('补齐单测'), findsOneWidget);

    // Space 暂停，再按 Space 继续。
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await settle(tester);
    expect(find.byTooltip(l10n.todoFocusResume), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await settle(tester);
    expect(find.byTooltip(l10n.todoFocusPause), findsOneWidget);

    // `+`（equal 键）加 5 分钟。
    await tester.sendKeyEvent(LogicalKeyboardKey.equal);
    await settle(tester);
    expect(find.bySemanticsLabel('30:00'), findsOneWidget);

    // C 打开侧边自定义面板，Esc 先关面板，再按 Esc 返回上一页。
    await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
    await settle(tester);
    expect(find.text(l10n.todoFocusCustomize), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(tester);
    expect(find.byType(TodoFocusPage), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(tester);
    expect(find.byType(TodoFocusPage), findsNothing);
    expect(find.byType(TodoFocusBanner), findsOneWidget);

    await unmountTodos(tester);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets(
    'desktop zen mode toggles native fullscreen and restores on exit, end, cover, and dispose',
    (tester) async {
      final desktopCalls = <bool>[];
      final systemUiCalls = <MethodCall>[];
      DesktopWindowService.debugReset();
      DesktopWindowService.debugIsDesktopHostOverride = true;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(DesktopWindowService.channel, (call) async {
            if (call.method == 'setFullScreen') {
              desktopCalls.add(
                (call.arguments as Map<Object?, Object?>)['enabled']! as bool,
              );
            }
            return null;
          });
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
            if (call.method == 'SystemChrome.setEnabledSystemUIMode') {
              systemUiCalls.add(call);
            }
            return null;
          });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(DesktopWindowService.channel, null);
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null);
        DesktopWindowService.debugReset();
      });

      await pump(tester, width: 1200, height: 820);
      final l10n = todoL10n(tester);
      await openFocusFromDetails(tester);
      expect(desktopCalls, isEmpty);

      // 1. 点击纯净模式按钮进入桌面无边框全屏，不走移动端 SystemChrome。
      await tester.tap(find.byTooltip(l10n.todoFocusZenEnter));
      await settle(tester);
      expect(desktopCalls, <bool>[true]);
      expect(systemUiCalls, isEmpty);

      // 点击右上角退出钮还原窗口。
      await tester.tap(find.byTooltip(l10n.todoFocusZenExit));
      await settle(tester);
      expect(desktopCalls, <bool>[true, false]);

      // 2. 快捷键 Z 进入纯净，上方被新路由遮盖时临时退出全屏，回来后恢复，Esc 退出纯净。
      await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
      await settle(tester);
      expect(desktopCalls, <bool>[true, false, true]);

      final nav = Navigator.of(tester.element(find.byType(TodoFocusPage)));
      nav.push<void>(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('cover-route')),
        ),
      );
      await settle(tester);
      expect(desktopCalls, <bool>[true, false, true, false]);

      nav.pop();
      await settle(tester);
      expect(desktopCalls, <bool>[true, false, true, false, true]);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(tester);
      expect(desktopCalls, <bool>[true, false, true, false, true, false]);

      // 3. 纯净模式下专注计时自然走完，自动退出全屏。
      await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
      await settle(tester);
      expect(desktopCalls.last, isTrue);

      clock = start.add(const Duration(minutes: 25));
      await tester.pump(const Duration(seconds: 1));
      await settle(tester);
      expect(desktopCalls.last, isFalse);

      // 4. 下一轮纯净中直接卸载专注页（dispose），仍保证退出全屏。
      await tester.tap(find.text(l10n.todoFocusStartBreak(5)));
      await settle(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
      await settle(tester);
      expect(desktopCalls.last, isTrue);

      await unmountTodos(tester);
      expect(desktopCalls.last, isFalse);
      expect(systemUiCalls, isEmpty);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );

  testWidgets('extend caps at 240 minutes and skip break starts next round', (
    tester,
  ) async {
    await pump(tester);
    final l10n = todoL10n(tester);
    await openFocusFromDetails(tester);

    final container = ProviderScope.containerOf(
      tester.element(find.byType(TodoFocusPage)),
    );
    final notifier = container.read(todoFocusProvider.notifier);
    for (var i = 0; i < 45; i++) {
      await notifier.extend();
    }
    await settle(tester);

    // 再点加时弹出上限提示。
    await tester.tap(find.byTooltip(l10n.todoFocusExtend));
    await settle(tester);
    expect(find.text(l10n.todoFocusMaxDurationNotice(4)), findsOneWidget);

    // 走完后进入休息，右侧换成跳过休息，点击直接开始第 2 轮专注。
    clock = start.add(const Duration(minutes: 245));
    await tester.pump(const Duration(seconds: 1));
    await settle(tester);
    await tester.tap(find.text(l10n.todoFocusStartBreak(5)));
    await settle(tester);
    expect(find.text(l10n.todoFocusPhaseShortBreakMin(5)), findsOneWidget);
    expect(find.byTooltip(l10n.todoFocusSkipBreak), findsOneWidget);

    await tester.tap(find.byTooltip(l10n.todoFocusSkipBreak));
    await settle(tester);
    expect(find.text(l10n.todoFocusPhaseFocus(2, 4)), findsOneWidget);

    await unmountTodos(tester);
  });

  testWidgets('no focus entry when the focus timer is off', (tester) async {
    await pump(tester, focusOn: false);
    await openMenu(tester);
    expect(find.text(todoL10n(tester).todoFocusAction), findsNothing);
    expect(find.text(todoL10n(tester).todoDuplicate), findsOneWidget);
    await unmountTodos(tester);
  });

  testWidgets('renders cleanly with reduced motion and dark theme', (
    tester,
  ) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await pump(tester, themeMode: ThemeMode.dark);
    final l10n = todoL10n(tester);
    await openFocusFromDetails(tester);
    expect(find.byType(TodoFocusDial), findsOneWidget);
    expect(find.bySemanticsLabel('25:00'), findsOneWidget);
    clock = start.add(const Duration(seconds: 2));
    await tester.pump(const Duration(seconds: 1));
    await settle(tester);
    expect(find.bySemanticsLabel('24:58'), findsOneWidget);
    await tester.tap(find.byTooltip(l10n.todoFocusPause));
    await settle(tester);
    expect(find.byTooltip(l10n.todoFocusResume), findsOneWidget);
    await unmountTodos(tester);
  });
}
