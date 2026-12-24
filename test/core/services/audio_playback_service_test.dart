import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/services/android_audio_playback_backend.dart';
import 'package:node_diary/core/services/audio_playback_service.dart';

import '../../support/fake_audio_player.dart';

class _DisposableFakeBackend extends FakeAudioPlayer {
  bool disposed = false;
  bool failPause = false;
  int pauseCalls = 0;

  @override
  Future<void> pause() async {
    pauseCalls++;
    if (failPause) throw StateError('pause failed');
    await super.pause();
  }

  @override
  Future<void> dispose() async {
    disposed = true;
    await super.dispose();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'LocalAudioPlaybackService lazily creates backend only on first play',
    () async {
      final created = <_DisposableFakeBackend>[];
      final service = LocalAudioPlaybackService(
        backendFactory: () {
          final backend = _DisposableFakeBackend();
          created.add(backend);
          return backend;
        },
      );
      addTearDown(service.dispose);

      final statesSub = service.states.listen((_) {});
      final positionsSub = service.positions.listen((_) {});
      final durationsSub = service.durations.listen((_) {});
      addTearDown(() async {
        await statesSub.cancel();
        await positionsSub.cancel();
        await durationsSub.cancel();
      });

      await service.pause();
      await service.seek(const Duration(seconds: 2));
      expect(created, isEmpty);

      await service.play('/diary_recordings/entry.m4a');
      expect(created, hasLength(1));
      expect(created.single.path, '/diary_recordings/entry.m4a');
    },
  );

  test(
    'LocalAudioPlaybackService discards broken backend on stream error and rebuilds on next play',
    () async {
      final created = <_DisposableFakeBackend>[];
      final service = LocalAudioPlaybackService(
        backendFactory: () {
          final backend = _DisposableFakeBackend();
          created.add(backend);
          return backend;
        },
      );
      addTearDown(service.dispose);

      final states = <PlayerState>[];
      final errors = <Object>[];
      final stateSub = service.states.listen(states.add);
      final durationSub = service.durations.listen((_) {}, onError: errors.add);
      addTearDown(() async {
        await stateSub.cancel();
        await durationSub.cancel();
      });

      await service.play('/diary_recordings/first.m4a');
      expect(created, hasLength(1));

      // 模拟原生事件流报错：应销毁受损实例。
      created.first.durationController.addError(StateError('native error'));
      await Future<void>.delayed(Duration.zero);
      expect(errors, hasLength(1));
      expect(created.first.disposed, isTrue);

      // 下一次 play 应创建全新的底层实例，并继续向同一组外层流推送事件。
      await service.play('/diary_recordings/first.m4a');
      expect(created, hasLength(2));
      expect(created.last.disposed, isFalse);
      await service.pause();
      await Future<void>.delayed(Duration.zero);
      expect(
        states,
        containsAllInOrder([PlayerState.playing, PlayerState.paused]),
      );
    },
  );

  test(
    'LocalAudioPlaybackService discards backend when pause throws and recovers on next play',
    () async {
      final created = <_DisposableFakeBackend>[];
      final service = LocalAudioPlaybackService(
        backendFactory: () {
          final backend = _DisposableFakeBackend();
          created.add(backend);
          return backend;
        },
      );
      addTearDown(service.dispose);

      await service.play('/diary_recordings/entry.m4a');
      created.first.failPause = true;
      await expectLater(service.pause(), throwsStateError);
      expect(created.first.disposed, isTrue);

      await service.play('/diary_recordings/entry.m4a');
      expect(created, hasLength(2));
      await service.pause();
      expect(created.last.pauseCalls, 1);
    },
  );

  test(
    'AndroidNativeAudioPlaybackBackend routes commands and isolates events by playerId',
    () async {
      const methodChannel = MethodChannel('test.jotsy/diary_audio_player');
      const eventChannel = EventChannel('test.jotsy/diary_audio_player/events');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final calls = <MethodCall>[];

      messenger.setMockMethodCallHandler(methodChannel, (call) async {
        calls.add(call);
        return null;
      });
      messenger.setMockMethodCallHandler(
        MethodChannel(eventChannel.name),
        (call) async => null,
      );
      addTearDown(() {
        messenger.setMockMethodCallHandler(methodChannel, null);
        messenger.setMockMethodCallHandler(
          MethodChannel(eventChannel.name),
          null,
        );
      });

      final backendA = AndroidNativeAudioPlaybackBackend(
        methodChannel: methodChannel,
        eventChannel: eventChannel,
        playerId: 'player_a',
      );
      final backendB = AndroidNativeAudioPlaybackBackend(
        methodChannel: methodChannel,
        eventChannel: eventChannel,
        playerId: 'player_b',
      );
      addTearDown(backendA.dispose);
      addTearDown(backendB.dispose);

      final statesA = <PlayerState>[];
      final positionsA = <Duration>[];
      final durationsA = <Duration>[];
      final errorsA = <Object>[];
      final statesB = <PlayerState>[];

      final subA1 = backendA.states.listen(statesA.add);
      final subA2 = backendA.positions.listen(positionsA.add);
      final subA3 = backendA.durations.listen(
        durationsA.add,
        onError: errorsA.add,
      );
      final subB1 = backendB.states.listen(statesB.add);
      addTearDown(() async {
        await subA1.cancel();
        await subA2.cancel();
        await subA3.cancel();
        await subB1.cancel();
      });

      await backendA.play('/diary_recordings/录音 #1 100%.m4a');
      await backendA.seek(const Duration(seconds: 6));
      await backendA.pause();
      await backendA.resume();

      expect(calls.map((c) => c.method), ['play', 'seek', 'pause', 'resume']);
      expect(calls[0].arguments, {
        'playerId': 'player_a',
        'path': '/diary_recordings/录音 #1 100%.m4a',
      });
      expect(calls[1].arguments, {'playerId': 'player_a', 'positionMs': 6000});

      Future<void> emitNative(Map<String, Object> payload) async {
        final encoded = const StandardMethodCodec().encodeSuccessEnvelope(
          payload,
        );
        await messenger.handlePlatformMessage(
          eventChannel.name,
          encoded,
          (_) {},
        );
      }

      await emitNative({
        'playerId': 'player_a',
        'type': 'duration',
        'durationMs': 1280000,
      });
      await emitNative({
        'playerId': 'player_a',
        'type': 'position',
        'positionMs': 640260,
      });
      await emitNative({
        'playerId': 'player_a',
        'type': 'state',
        'state': 'playing',
      });
      await emitNative({
        'playerId': 'player_b',
        'type': 'state',
        'state': 'paused',
      });
      await emitNative({
        'playerId': 'player_a',
        'type': 'error',
        'code': 'MEDIA_PLAYER_ERROR',
        'message': 'boom',
      });
      await Future<void>.delayed(Duration.zero);

      expect(durationsA, [const Duration(milliseconds: 1280000)]);
      expect(positionsA, [const Duration(milliseconds: 640260)]);
      expect(statesA, [PlayerState.playing]);
      expect(statesB, [PlayerState.paused]);
      expect(errorsA, hasLength(1));
      expect(errorsA.single, isA<PlatformException>());
    },
  );
}
