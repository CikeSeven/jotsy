import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/services/hold_haptic_service.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/todos/models/todo_focus_run.dart';
import 'package:node_diary/ui/todos/models/todo_focus_settings.dart';
import 'package:node_diary/ui/todos/viewmodels/todo_focus_palette.dart';
import 'package:node_diary/ui/todos/widgets/todo_focus_controls.dart';

void main() {
  final activeRun = TodoFocusRun(
    phase: TodoFocusPhase.focus,
    todoId: null,
    title: '写代码',
    round: 1,
    startedAt: DateTime(2026, 12, 5, 9),
    plannedSeconds: 25 * 60,
  );

  List<String> recordPlatformHaptics(WidgetTester tester) {
    final calls = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'HapticFeedback.vibrate') {
            calls.add(call.arguments as String? ?? 'vibrate');
          }
          return null;
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null),
    );
    return calls;
  }

  List<MethodCall> mockHoldChannel(
    WidgetTester tester, {
    FutureOr<Object?> Function(MethodCall call)? onCall,
  }) {
    final calls = <MethodCall>[];
    HoldHapticService.debugReset();
    HoldHapticService.debugIsMobileHostOverride = true;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(HoldHapticService.channel, (call) async {
          calls.add(call);
          if (onCall != null) {
            return await onCall(call);
          }
          return switch (call.method) {
            'startHold' || 'completeHold' => true,
            _ => null,
          };
        });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(HoldHapticService.channel, null);
      HoldHapticService.debugReset();
    });
    return calls;
  }

  Future<AppLocalizations> pumpControls(
    WidgetTester tester, {
    required TodoFocusRun? run,
    bool holdToStop = true,
    VoidCallback? onStop,
    VoidCallback? onShortStopTap,
  }) async {
    final scheme = ColorScheme.fromSeed(seedColor: Colors.teal);
    final colors = TodoFocusColors.resolve(
      scheme: scheme,
      isBreak: false,
      breakTertiary: true,
      paused: false,
      dialStyle: TodoFocusDialStyle.wave,
    );
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Center(
            child: TodoFocusControls(
              run: run,
              colors: colors,
              settings: TodoFocusSettings(holdToStop: holdToStop),
              extendPulseToken: 0,
              onStart: () {},
              onPause: () {},
              onResume: () {},
              onExtend: () {},
              onStop: onStop ?? () {},
              onShortStopTap: onShortStopTap ?? () {},
              onSkipBreak: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return AppLocalizations.of(tester.element(find.byType(TodoFocusControls)));
  }

  testWidgets('full hold uses native continuous ramp and crisp complete snap', (
    tester,
  ) async {
    final nativeCalls = mockHoldChannel(tester);
    final platformHaptics = recordPlatformHaptics(tester);
    var stopped = 0;

    final l10n = await pumpControls(
      tester,
      run: activeRun,
      onStop: () => stopped++,
    );
    final stopButton = find.byTooltip(l10n.todoFocusHoldToStopLabel);
    final gesture = await tester.startGesture(tester.getCenter(stopButton));
    await tester.pump();

    expect(nativeCalls.map((c) => c.method), <String>['startHold']);
    final startArgs = nativeCalls.first.arguments as Map<Object?, Object?>;
    expect(startArgs['durationMs'], 700);
    expect(startArgs['startProgress'], 0.0);

    // 推进满 700ms 期间原生接管，不再额外触发 Dart 侧回退震动。
    for (var i = 0; i < 14; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pump(const Duration(milliseconds: 50));

    expect(stopped, 1);
    expect(platformHaptics, isEmpty);
    expect(nativeCalls.map((c) => c.method), <String>[
      'startHold',
      'completeHold',
    ]);

    // 触发完成后再抬起手指，不应下发 cancelHold 打断落定震动。
    await gesture.up();
    await tester.pump();
    expect(nativeCalls.map((c) => c.method), <String>[
      'startHold',
      'completeHold',
    ]);
  });

  testWidgets('early release and dragging off button cancel hold vibration', (
    tester,
  ) async {
    final nativeCalls = mockHoldChannel(tester);
    var stopped = 0;
    var shortTapped = 0;

    final l10n = await pumpControls(
      tester,
      run: activeRun,
      onStop: () => stopped++,
      onShortStopTap: () => shortTapped++,
    );
    final stopButton = find.byTooltip(l10n.todoFocusHoldToStopLabel);
    final center = tester.getCenter(stopButton);

    // 1. 按住 200ms 后松手：立即取消震动，不触发结束。
    final first = await tester.startGesture(center);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    await first.up();
    await tester.pumpAndSettle();

    expect(stopped, 0);
    expect(nativeCalls.map((c) => c.method), <String>[
      'startHold',
      'cancelHold',
    ]);

    // 2. 按住后将手指拖离按钮范围外：立即取消震动，也不弹短按提示。
    nativeCalls.clear();
    shortTapped = 0;
    final second = await tester.startGesture(center);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    await second.moveTo(center + const Offset(80, 0));
    await tester.pump();
    await second.up();
    await tester.pumpAndSettle();

    expect(stopped, 0);
    expect(shortTapped, 0);
    expect(nativeCalls.map((c) => c.method), <String>[
      'startHold',
      'cancelHold',
    ]);
  });

  testWidgets('re-pressing mid-retract resumes ramp from current progress', (
    tester,
  ) async {
    final nativeCalls = mockHoldChannel(tester);
    var stopped = 0;

    final l10n = await pumpControls(
      tester,
      run: activeRun,
      onStop: () => stopped++,
    );
    final stopButton = find.byTooltip(l10n.todoFocusHoldToStopLabel);
    final center = tester.getCenter(stopButton);

    // 首次按住约一半进度后抬起，外圈开始回弹。
    final first = await tester.startGesture(center);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await first.up();
    await tester.pump();
    // 回弹 40ms 后再次按下，此时进度仍在 (0, 0.5) 区间。
    await tester.pump(const Duration(milliseconds: 40));

    final second = await tester.startGesture(center);
    await tester.pump();

    final startCalls = nativeCalls
        .where((c) => c.method == 'startHold')
        .toList();
    expect(startCalls, hasLength(2));
    final resumedArgs = startCalls.last.arguments as Map<Object?, Object?>;
    expect(resumedArgs['startProgress'] as double, greaterThan(0.1));
    expect(resumedArgs['durationMs'] as int, lessThan(650));

    // 继续按满剩余时间完成结束。
    await tester.pump(const Duration(milliseconds: 650));
    await tester.pump();
    expect(stopped, 1);
    expect(nativeCalls.last.method, 'completeHold');
    await second.up();
    await tester.pump();
  });

  testWidgets('releasing before async startHold resolves still sends cancel', (
    tester,
  ) async {
    final pendingStart = Completer<bool>();
    final nativeCalls = mockHoldChannel(
      tester,
      onCall: (call) {
        if (call.method == 'startHold') {
          return pendingStart.future;
        }
        return null;
      },
    );
    final platformHaptics = recordPlatformHaptics(tester);

    final l10n = await pumpControls(tester, run: activeRun);
    final stopButton = find.byTooltip(l10n.todoFocusHoldToStopLabel);
    final gesture = await tester.startGesture(tester.getCenter(stopButton));
    await tester.pump();
    await gesture.up();
    await tester.pump();

    // 即使 startHold 尚未返回，也按 FIFO 顺序立刻发出 cancelHold。
    expect(nativeCalls.map((c) => c.method), <String>[
      'startHold',
      'cancelHold',
    ]);

    // 过期响应即便返回 false，也不得唤醒回退震动。
    pendingStart.complete(false);
    await tester.pumpAndSettle();
    expect(platformHaptics, isEmpty);
  });

  testWidgets(
    'disabling button mid-hold cancels active vibration immediately',
    (tester) async {
      final nativeCalls = mockHoldChannel(tester);
      var stopped = 0;

      final l10n = await pumpControls(
        tester,
        run: activeRun,
        onStop: () => stopped++,
      );
      final stopButton = find.byTooltip(l10n.todoFocusHoldToStopLabel);
      final gesture = await tester.startGesture(tester.getCenter(stopButton));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      // 计时自然结束切回准备态（run == null），按钮立刻中止按住与震动。
      await pumpControls(tester, run: null, onStop: () => stopped++);
      await tester.pump(const Duration(milliseconds: 600));

      expect(stopped, 0);
      expect(nativeCalls.map((c) => c.method), <String>[
        'startHold',
        'cancelHold',
      ]);
      await gesture.up();
      await tester.pump();
    },
  );

  testWidgets(
    'dart fallback emits silent lead-in, escalating pulses, and heavy snap',
    (tester) async {
      HoldHapticService.debugReset();
      HoldHapticService.debugIsMobileHostOverride = false;
      addTearDown(HoldHapticService.debugReset);
      final haptics = recordPlatformHaptics(tester);
      var stopped = 0;

      final l10n = await pumpControls(
        tester,
        run: activeRun,
        onStop: () => stopped++,
      );
      final stopButton = find.byTooltip(l10n.todoFocusHoldToStopLabel);
      final center = tester.getCenter(stopButton);

      // 1. 极短误触（35ms < 8% 缓冲）：保持静默不震动。
      final brush = await tester.startGesture(center);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 35));
      await brush.up();
      await tester.pumpAndSettle();
      expect(haptics, isEmpty);
      expect(stopped, 0);

      // 2. 按住约一半后提前松手：回弹期间不再补发任何触觉。
      final partial = await tester.startGesture(center);
      await tester.pump();
      for (var i = 0; i < 7; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      final countAtRelease = haptics.length;
      expect(countAtRelease, greaterThanOrEqualTo(3));
      await partial.up();
      await tester.pumpAndSettle();
      expect(haptics.length, countAtRelease);
      expect(stopped, 0);

      // 3. 完整按住 700ms：按 selection -> light -> medium -> heavy 递进。
      haptics.clear();
      final hold = await tester.startGesture(center);
      await tester.pump();
      for (var i = 0; i < 15; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(stopped, 1);
      expect(haptics.first, 'HapticFeedbackType.selectionClick');
      expect(haptics, contains('HapticFeedbackType.lightImpact'));
      expect(haptics, contains('HapticFeedbackType.mediumImpact'));
      expect(haptics.last, 'HapticFeedbackType.heavyImpact');
      // 确认强度档位非递减（selection <= light <= medium <= heavy）。
      int rank(String type) => switch (type) {
        'HapticFeedbackType.selectionClick' => 1,
        'HapticFeedbackType.lightImpact' => 2,
        'HapticFeedbackType.mediumImpact' => 3,
        'HapticFeedbackType.heavyImpact' => 4,
        _ => 0,
      };
      for (var i = 1; i < haptics.length; i++) {
        expect(rank(haptics[i]), greaterThanOrEqualTo(rank(haptics[i - 1])));
      }
      await hold.up();
      await tester.pump();
    },
  );

  testWidgets('tap mode and desktop skip hold haptics cleanly', (tester) async {
    final nativeCalls = mockHoldChannel(tester);
    final haptics = recordPlatformHaptics(tester);
    var stopped = 0;

    // 1. 关闭长按保护：单击直接结束并轻震一次，不走长按持续震动通道。
    final l10n = await pumpControls(
      tester,
      run: activeRun,
      holdToStop: false,
      onStop: () => stopped++,
    );
    await tester.tap(find.byTooltip(l10n.todoFocusStop));
    await tester.pump();
    expect(stopped, 1);
    expect(nativeCalls, isEmpty);
    expect(haptics, <String>['HapticFeedbackType.lightImpact']);
  });

  testWidgets('desktop hold-to-stop skips all haptic calls', (tester) async {
    final nativeCalls = mockHoldChannel(tester);
    final haptics = recordPlatformHaptics(tester);
    var stopped = 0;

    final l10n = await pumpControls(
      tester,
      run: activeRun,
      holdToStop: true,
      onStop: () => stopped++,
    );
    final stopButton = find.byTooltip(l10n.todoFocusHoldToStopLabel);
    final hold = await tester.startGesture(tester.getCenter(stopButton));
    await tester.pump();
    for (var i = 0; i < 15; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    await hold.up();
    await tester.pump();

    expect(stopped, 1);
    expect(nativeCalls, isEmpty);
    expect(haptics, isEmpty);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));
}
