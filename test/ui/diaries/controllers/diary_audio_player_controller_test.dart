import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/audio_embed_codec.dart';
import 'package:node_diary/ui/diaries/controllers/diary_audio_player_controller.dart';

import '../../../support/fake_audio_player.dart';

class _ControlledFakeAudioPlayer extends FakeAudioPlayer {
  Completer<void>? playStarted;
  Completer<void>? pendingPlay;
  bool failPause = false;
  int pauseCalls = 0;

  @override
  Future<void> play(String path) async {
    if (playStarted != null && !playStarted!.isCompleted) {
      playStarted!.complete();
    }
    final gate = pendingPlay;
    if (gate != null) {
      await gate.future;
    }
    await super.play(path);
  }

  @override
  Future<void> pause() async {
    pauseCalls++;
    if (failPause) throw StateError('pause failed');
    await super.pause();
  }
}

void main() {
  test(
    'local recording playback pauses resumes seeks and restarts after completion',
    () async {
      final player = FakeAudioPlayer();
      final controller = DiaryAudioPlayerController(
        recording: const DiaryAudioAttachment(
          path: '/documents/diary_recordings/entry.m4a',
          duration: Duration(seconds: 12),
        ),
        player: player,
      );
      addTearDown(controller.dispose);

      await controller.toggle();
      expect(player.path, '/documents/diary_recordings/entry.m4a');
      expect(controller.isPlaying, isTrue);
      await controller.toggle();
      expect(controller.isPlaying, isFalse);
      await controller.toggle();
      expect(player.resumeCalls, 1);
      await controller.seek(const Duration(seconds: 4));
      expect(controller.position, const Duration(seconds: 4));
      player.stateController.add(PlayerState.completed);
      expect(controller.position, Duration.zero);
      await controller.toggle();
      expect(player.playCalls, 2);
    },
  );

  test(
    'unplayable file reports a playback failure and remains retryable',
    () async {
      final player = FakeAudioPlayer()..fail = true;
      final controller = DiaryAudioPlayerController(
        recording: const DiaryAudioAttachment(
          path: '/documents/diary_recordings/missing.m4a',
          duration: Duration(seconds: 2),
        ),
        player: player,
      );
      addTearDown(controller.dispose);
      await controller.toggle();
      expect(controller.hasFailed, isTrue);
      expect(controller.isLoading, isFalse);
      player.fail = false;
      await controller.toggle();
      expect(controller.hasFailed, isFalse);
      expect(controller.isPlaying, isTrue);
    },
  );

  test(
    'stream error resets readiness so a retry starts fresh instead of resuming',
    () async {
      final player = FakeAudioPlayer();
      final controller = DiaryAudioPlayerController(
        recording: const DiaryAudioAttachment(
          path: '/documents/diary_recordings/entry.m4a',
          duration: Duration(seconds: 10),
        ),
        player: player,
      );
      addTearDown(controller.dispose);

      await controller.toggle();
      expect(controller.isPlaying, isTrue);
      expect(player.playCalls, 1);

      player.durationController.addError(StateError('native error'));
      expect(controller.hasFailed, isTrue);
      expect(controller.isPlaying, isFalse);

      await controller.toggle();
      expect(controller.hasFailed, isFalse);
      expect(controller.isPlaying, isTrue);
      expect(player.playCalls, 2);
      expect(player.resumeCalls, 0);
    },
  );

  test(
    'pause throwing marks playback failed and clears playing state cleanly',
    () async {
      final player = _ControlledFakeAudioPlayer();
      final controller = DiaryAudioPlayerController(
        recording: const DiaryAudioAttachment(
          path: '/documents/diary_recordings/entry.m4a',
          duration: Duration(seconds: 10),
        ),
        player: player,
      );
      addTearDown(controller.dispose);

      await controller.toggle();
      expect(controller.isPlaying, isTrue);

      player.failPause = true;
      await controller.pause();
      expect(controller.hasFailed, isTrue);
      expect(controller.isPlaying, isFalse);

      player.failPause = false;
      await controller.toggle();
      expect(controller.hasFailed, isFalse);
      expect(controller.isPlaying, isTrue);
      expect(player.playCalls, 2);
      expect(player.resumeCalls, 0);
    },
  );

  test(
    'pausing while play is still loading cancels startup instead of flipping to playing',
    () async {
      final playStarted = Completer<void>();
      final startGate = Completer<void>();
      final player = _ControlledFakeAudioPlayer()
        ..playStarted = playStarted
        ..pendingPlay = startGate;
      final controller = DiaryAudioPlayerController(
        recording: const DiaryAudioAttachment(
          path: '/documents/diary_recordings/slow.m4a',
          duration: Duration(seconds: 10),
        ),
        player: player,
      );
      addTearDown(controller.dispose);

      final startFuture = controller.toggle();
      await playStarted.future;
      expect(controller.isLoading, isTrue);

      await controller.pause();
      expect(controller.isPlaying, isFalse);

      startGate.complete();
      await startFuture;
      expect(controller.isLoading, isFalse);
      expect(controller.isPlaying, isFalse);
      expect(controller.hasFailed, isFalse);
      expect(player.pauseCalls, 2);
    },
  );

  test(
    'stopped state resets position and readiness so next toggle plays from scratch',
    () async {
      final player = FakeAudioPlayer();
      final controller = DiaryAudioPlayerController(
        recording: const DiaryAudioAttachment(
          path: '/documents/diary_recordings/entry.m4a',
          duration: Duration(seconds: 10),
        ),
        player: player,
      );
      addTearDown(controller.dispose);

      await controller.toggle();
      player.positionController.add(const Duration(seconds: 3));
      expect(controller.position, const Duration(seconds: 3));

      player.stateController.add(PlayerState.stopped);
      expect(controller.isPlaying, isFalse);
      expect(controller.position, Duration.zero);

      await controller.toggle();
      expect(player.playCalls, 2);
      expect(player.resumeCalls, 0);
    },
  );
}
