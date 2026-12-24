import 'package:audioplayers/audioplayers.dart';
import 'package:flutter_test/flutter_test.dart';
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
  test('localAudioDeviceFileSource encodes Android paths as file URIs', () {
    const specialPath = '/data/user/0/app/diary_recordings/录音 #1 100%.m4a';
    final androidSource = localAudioDeviceFileSource(
      specialPath,
      useFileUri: true,
    );
    expect(androidSource.path, startsWith('file:///'));
    expect(androidSource.path, contains('%23'));
    expect(androidSource.path, contains('%25'));
    expect(Uri.parse(androidSource.path).toFilePath(), specialPath);

    final alreadyUri = localAudioDeviceFileSource(
      'file:///data/user/0/app/entry.m4a',
      useFileUri: true,
    );
    expect(alreadyUri.path, 'file:///data/user/0/app/entry.m4a');

    final desktopSource = localAudioDeviceFileSource(
      specialPath,
      useFileUri: false,
    );
    expect(desktopSource.path, specialPath);
  });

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

      // 模拟原生事件流报错（如 ExoPlayer / MediaPlayer 错误）：应销毁受损实例。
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
}
