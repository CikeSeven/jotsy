import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/services/log_recorder.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'lan_sync/lan_sync_fake_timers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late FakeTimers clock;
  late LogRecorder recorder;

  setUp(() async {
    PackageInfo.setMockInitialValues(
      appName: 'Jotsy',
      packageName: 'test',
      version: '1.8.0',
      buildNumber: '38',
      buildSignature: '',
    );
    root = await Directory.systemTemp.createTemp('log-recorder-test');
    clock = FakeTimers();
    recorder = LogRecorder(
      root: () async => root,
      now: clock.now,
      timer: clock.create,
    );
  });

  tearDown(() async {
    await recorder.stop();
    await root.delete(recursive: true);
  });

  test(
    'saves diagnostics without text, forwards and restores handlers',
    () async {
      final printBefore = debugPrint;
      final flutterBefore = FlutterError.onError;
      final dispatcher = PlatformDispatcher.instance;
      final platformBefore = dispatcher.onError;
      final forwarded = <String>[];
      debugPrint = (message, {wrapWidth}) => forwarded.add(message!);
      FlutterError.onError = (details) =>
          forwarded.add(details.exception.toString());
      dispatcher.onError = (error, trace) {
        forwarded.add(error.toString());
        return true;
      };
      final previous = (debugPrint, FlutterError.onError, dispatcher.onError);
      try {
        await Future.wait([recorder.start(), recorder.start()]);
        expect(recorder.recording, isTrue);
        expect(await recorder.history(), isEmpty);
        debugPrint('private message');
        FlutterError.reportError(
          FlutterErrorDetails(
            exception: StateError('private diary'),
            stack: StackTrace.current,
          ),
        );
        expect(
          dispatcher.onError!(
            ArgumentError('private path'),
            StackTrace.current,
          ),
          isTrue,
        );
        final report = recorder.editorDelta(
          const TextEditingDeltaInsertion(
            oldText: 'private note',
            textInserted: 'secret',
            insertionOffset: 12,
            selection: TextSelection.collapsed(offset: 18),
            composing: TextRange.empty,
          ),
          12,
        );
        report!(accepted: true, caret: 18);
        recorder.editorResync();
        recorder.navigation(pushed: true, page: true);
        await recorder.stop();
        expect(recorder.phase, LogPhase.saved);
        expect(clock.pendingCount, 0);
        expect((
          debugPrint,
          FlutterError.onError,
          dispatcher.onError,
        ), previous);
        expect(forwarded, hasLength(3));
        final log = (await LogRecorder(
          root: () async => root,
        ).history()).single;
        final text = await log.file.readAsString();
        expect(text, contains('Jotsy 1.8.0+38'));
        expect(text, contains('debug '));
        expect(text, contains('flutter StateError'));
        expect(text, contains('uncaught ArgumentError'));
        expect(text, contains('ime insert +6 at=12 caret=12 next=18:18'));
        expect(text, contains('ime accepted=true caret=18'));
        expect(text, contains('ime resync'));
        expect(text, contains('navigation push page'));
        expect(text, contains('stop manual'));
        expect(text, isNot(contains('private')));
        expect(text, isNot(contains('secret')));
        expect(text, isNot(contains(root.path)));
      } finally {
        await recorder.stop();
        debugPrint = printBefore;
        FlutterError.onError = flutterBefore;
        dispatcher.onError = platformBefore;
      }
    },
  );

  test('automatically saves at 30 minutes and ignores later events', () async {
    const limit = Duration(minutes: 30);
    await recorder.start();
    clock.advance(limit - const Duration(milliseconds: 1));
    expect(recorder.recording, isTrue);
    recorder.editorResync();
    final saved = Completer<void>();
    recorder.addListener(() {
      if (recorder.phase == LogPhase.saved) saved.complete();
    });
    clock.advance(const Duration(milliseconds: 1));
    recorder.navigation(pushed: false, page: true);
    await saved.future.timeout(const Duration(seconds: 5));
    final log = (await recorder.history()).single;
    final contents = await log.file.readAsString();
    expect(contents, contains('1799999ms ime resync'));
    expect(contents, endsWith('1800000ms stop timeout\n'));
    expect(contents, isNot(contains('navigation')));
    await recorder.start();
    await recorder.stop();
    expect(await recorder.history(), hasLength(2));
    expect(await log.file.readAsString(), contents);
  });

  test('a delayed timer cannot admit an event after resume', () async {
    final delayed = FakeTimers();
    recorder = LogRecorder(
      root: () async => root,
      now: clock.now,
      timer: delayed.create,
    );
    await recorder.start();
    clock.advance(const Duration(minutes: 31));
    final saved = Completer<void>();
    recorder.addListener(() {
      if (recorder.phase == LogPhase.saved) saved.complete();
    });
    recorder.editorResync();
    await saved.future.timeout(const Duration(seconds: 5));
    final contents = await (await recorder.history()).single.file
        .readAsString();
    expect(contents, isNot(contains('resync')));
    expect(contents, endsWith('1800000ms stop timeout\n'));
    expect(delayed.pendingCount, 0);
  });

  test(
    'unwritable log directory leaves hooks alone and allows retry',
    () async {
      final original = debugPrint;
      final conflict = await File('${root.path}/diagnostic_logs').create();
      await recorder.start();
      expect(recorder.phase, LogPhase.failed);
      expect(debugPrint, original);
      expect(clock.pendingCount, 0);
      await conflict.delete();
      await recorder.start();
      expect(recorder.recording, isTrue);
      await recorder.stop();
      expect(await recorder.history(), hasLength(1));
    },
  );
}
