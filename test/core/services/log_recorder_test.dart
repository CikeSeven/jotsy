import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/services/log_recorder.dart';
import 'package:node_diary/core/services/log_recording_hooks.dart';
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

  test(
    'classifies key events by allow-list without exposing typed characters',
    () {
      expect(
        diagnosticKeyEventLabel(
          const KeyDownEvent(
            physicalKey: PhysicalKeyboardKey.arrowLeft,
            logicalKey: LogicalKeyboardKey.arrowLeft,
            timeStamp: Duration.zero,
          ),
        ),
        'key down arrowLeft',
      );
      expect(
        diagnosticKeyEventLabel(
          const KeyRepeatEvent(
            physicalKey: PhysicalKeyboardKey.backspace,
            logicalKey: LogicalKeyboardKey.backspace,
            timeStamp: Duration.zero,
          ),
        ),
        'key repeat backspace',
      );
      expect(
        diagnosticKeyEventLabel(
          const KeyDownEvent(
            physicalKey: PhysicalKeyboardKey.arrowLeft,
            logicalKey: LogicalKeyboardKey.arrowLeft,
            timeStamp: Duration.zero,
          ),
          shift: true,
        ),
        'key down arrowLeft mod=S',
      );
      expect(
        diagnosticKeyEventLabel(
          const KeyDownEvent(
            physicalKey: PhysicalKeyboardKey.quote,
            logicalKey: LogicalKeyboardKey.quote,
            character: '"',
            timeStamp: Duration.zero,
          ),
        ),
        'key down char',
      );
      expect(
        diagnosticKeyEventLabel(
          const KeyUpEvent(
            physicalKey: PhysicalKeyboardKey.arrowLeft,
            logicalKey: LogicalKeyboardKey.arrowLeft,
            timeStamp: Duration.zero,
          ),
        ),
        isNull,
      );
    },
  );

  test(
    'records extended editor diagnostics and isolates input rate limit from navigation',
    () async {
      await recorder.start();
      final deleteReport = recorder.editorDelta(
        const TextEditingDeltaDeletion(
          oldText: 'private note',
          deletedRange: TextRange(start: 7, end: 12),
          selection: TextSelection.collapsed(offset: 7),
          composing: TextRange(start: 7, end: 7),
        ),
        12,
        docLen: 12,
      );
      deleteReport!(accepted: true, caret: 7, docLen: 7);
      final replaceReport = recorder.editorDelta(
        const TextEditingDeltaReplacement(
          oldText: 'private',
          replacementText: 'secret!!',
          replacedRange: TextRange(start: 0, end: 7),
          selection: TextSelection.collapsed(offset: 8),
          composing: TextRange(start: 0, end: 8),
        ),
        0,
        caretEnd: 7,
        docLen: 7,
      );
      replaceReport!(accepted: false, caret: 0, docLen: 7, via: 'rejected');
      recorder.editorResync(
        reason: 'textMismatch',
        oldLen: 5,
        docLen: 7,
        caret: 7,
      );
      recorder.editorAction(TextInputAction.newline);
      recorder.editorSelection(
        from: '[0]@7',
        to: '[0]@6',
        reason: 'uiEvent',
        docLen: 7,
        imeShortcuts: false,
      );
      recorder.editorTransaction(
        summary: '[0] type=paragraph -1@6',
        source: 'userEdit',
        docLen: 6,
      );

      // 超过每秒 160 条输入限流后只截断输入桶，不挤掉导航等业务事件。
      for (var i = 0; i < 170; i++) {
        recorder.editorSelection(
          from: '[0]@$i',
          to: '[0]@${i + 1}',
          reason: 'transaction',
        );
      }
      recorder.navigation(pushed: true, page: true);
      await recorder.stop();

      final text = await (await recorder.history()).single.file.readAsString();
      expect(
        text,
        contains(
          'ime delete -5 at=7:12 caret=12 next=7:7 oldLen=12 docLen=12 comp=7:7',
        ),
      );
      expect(text, contains('ime accepted=true caret=7 docLen=7'));
      expect(
        text,
        contains(
          'ime replace -7+8 at=0:7 caret=0:7 next=8:8 oldLen=7 docLen=7 comp=0:8',
        ),
      );
      expect(
        text,
        contains('ime accepted=false caret=0 docLen=7 via=rejected'),
      );
      expect(
        text,
        contains('ime resync reason=textMismatch oldLen=5 docLen=7 caret=7'),
      );
      expect(text, contains('ime action newline'));
      expect(
        text,
        contains(
          'editor sel [0]@7->[0]@6 reason=uiEvent docLen=7 shortcuts=false',
        ),
      );
      expect(
        text,
        contains('editor tx [0] type=paragraph -1@6 src=userEdit docLen=6'),
      );
      expect(text, contains('input limit reached'));
      expect(text, contains('navigation push page'));
      expect(text, isNot(contains('private')));
      expect(text, isNot(contains('secret')));
    },
  );
}
