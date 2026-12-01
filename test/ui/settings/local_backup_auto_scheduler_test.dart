import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/ui/settings/controllers/local_backup_auto_scheduler.dart';

void main() {
  testWidgets(
    'runs on launch delay, background delay, and cancels on quick resume',
    (tester) async {
      var runs = 0;
      final scheduler = LocalBackupAutoScheduler(() async {
        runs++;
      })..start();
      addTearDown(scheduler.dispose);

      await tester.pump(const Duration(seconds: 9));
      expect(runs, 0);
      await tester.pump(const Duration(seconds: 2));
      expect(runs, 1);

      // 切到后台 1 秒内回到前台：取消本次后台触发。
      scheduler.didChangeAppLifecycleState(AppLifecycleState.paused);
      await tester.pump(const Duration(seconds: 1));
      scheduler.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await tester.pump(const Duration(seconds: 5));
      expect(runs, 1);

      // 切到后台并保持超过 3 秒：触发一轮。
      scheduler.didChangeAppLifecycleState(AppLifecycleState.hidden);
      await tester.pump(const Duration(seconds: 4));
      expect(runs, 2);
    },
  );

  testWidgets(
    'stopAllAndWaitForIdle stops scheduling and waits for in-flight round',
    (tester) async {
      final gate = Completer<void>();
      var started = 0;
      final scheduler = LocalBackupAutoScheduler(() async {
        started++;
        await gate.future;
      })..start();

      scheduler.triggerNow();
      expect(started, 1);

      var drained = false;
      final waiting = LocalBackupAutoScheduler.stopAllAndWaitForIdle().then((
        _,
      ) {
        drained = true;
      });
      await tester.pump();
      expect(scheduler.isDisposed, isTrue);
      expect(drained, isFalse);

      gate.complete();
      await waiting;
      expect(drained, isTrue);

      // 停止后不再触发新一轮
      scheduler.triggerNow();
      expect(started, 1);
    },
  );
}
