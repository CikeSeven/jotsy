import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/services/audio_recording_service.dart';
import 'package:record/record.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.llfbandit.record/messages');
  const path = '/temporary/recording.m4a';
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late MicrophoneRecordingService recorder;
  late List<MethodCall> calls;
  bool? rejectActivation;

  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    recorder = MicrophoneRecordingService();
    calls = [];
    rejectActivation = null;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      final args = call.arguments as Map;
      if (call.method == 'create') {
        final events = MethodChannel(
          'com.llfbandit.record/events/${args['recorderId']}',
        );
        messenger.setMockMethodCallHandler(events, (_) async => null);
        addTearDown(() => messenger.setMockMethodCallHandler(events, null));
      }
      if (call.method == 'ios.setAudioSessionActive' &&
          args['sessionActive'] == rejectActivation) {
        throw PlatformException(code: 'session_busy');
      }
      if (call.method == 'stop') return path;
      return null;
    });
  });

  tearDown(() async {
    await recorder.dispose();
    messenger.setMockMethodCallHandler(channel, null);
    debugDefaultTargetPlatformOverride = null;
  });

  test(
    'iOS only reactivates on explicit resume and releases after stop',
    () async {
      await recorder.start(path);
      final config = calls.last.arguments as Map;
      expect(config['audioInterruption'], AudioInterruptionMode.pause.index);
      expect(config['iosConfig']['manageAudioSession'], isTrue);
      await recorder.pause();
      await recorder.resume();
      expect(await recorder.stop(), path);
      await recorder.dispose();
      expect(calls.map((call) => call.method), [
        'create',
        'start',
        'pause',
        'ios.setAudioSessionActive',
        'resume',
        'stop',
        'ios.setAudioSessionActive',
        'dispose',
      ]);
      expect(calls[3].arguments['sessionActive'], isTrue);
      expect(calls[6].arguments['sessionActive'], isFalse);
    },
  );

  test('busy iOS session blocks resume; cancel still releases it', () async {
    await recorder.start(path);
    await recorder.pause();
    rejectActivation = true;
    await expectLater(recorder.resume(), throwsA(isA<PlatformException>()));
    expect(calls.any((call) => call.method == 'resume'), isFalse);
    await recorder.cancel();
    expect(calls.last.method, 'ios.setAudioSessionActive');
    expect(calls.last.arguments['sessionActive'], isFalse);
  });

  test('failure to release iOS audio does not lose a finalized file', () async {
    await recorder.start(path);
    rejectActivation = false;
    expect(await recorder.stop(), path);
  });

  test('Android never activates an iOS audio session', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    await recorder.start(path);
    await recorder.pause();
    await recorder.resume();
    await recorder.cancel();
    expect(calls.any((call) => call.method.startsWith('ios.')), isFalse);
  });
}
