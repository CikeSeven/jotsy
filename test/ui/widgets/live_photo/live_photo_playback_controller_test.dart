import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/services/file_open_service.dart';
import 'package:node_diary/ui/diaries/controllers/diary_video_player_controller.dart';
import 'package:node_diary/ui/widgets/live_photo/live_photo_playback_controller.dart';
import 'package:path/path.dart' as p;

import '../../../support/fake_video_player.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp(
      'jotsy_live_controller_test_',
    );
    LivePhotoPlaybackController.debugPlayerFactory = null;
    await DiaryVideoPlayerController.releaseInlineLease();
  });

  tearDown(() async {
    debugDefaultTargetPlatformOverride = null;
    LivePhotoPlaybackController.debugPlayerFactory = null;
    await LivePhotoPlaybackController.stopActive(releasePlayer: true);
    await DiaryVideoPlayerController.releaseInlineLease();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('inline video lease ordering', () {
    test(
      'waits for active inline video lease release before creating live photo player',
      () async {
        final releaseStarted = Completer<void>();
        final releaseGate = Completer<void>();
        final events = <String>[];

        Future<void> releaseLease() async {
          events.add('lease_release_started');
          if (!releaseStarted.isCompleted) releaseStarted.complete();
          await releaseGate.future;
          events.add('lease_released');
        }

        await DiaryVideoPlayerController.acquireInlineLease(releaseLease);

        final createdPlayers = <FakeVideoPlayer>[];
        final controller = LivePhotoPlaybackController(
          resolveVideoPath: () async => '/tmp/live_clip.mp4',
          playerFactory: (_) {
            events.add('create_player');
            final player = FakeVideoPlayer();
            createdPlayers.add(player);
            return player;
          },
        );
        addTearDown(controller.dispose);

        final playFuture = controller.play(holdMode: true);
        await releaseStarted.future;
        await Future<void>.delayed(Duration.zero);

        expect(createdPlayers, isEmpty);
        expect(events, <String>['lease_release_started']);

        releaseGate.complete();
        expect(await playFuture, isTrue);

        expect(events, <String>[
          'lease_release_started',
          'lease_released',
          'create_player',
        ]);
        expect(createdPlayers, hasLength(1));
        expect(createdPlayers.single.playCount, 1);
      },
    );

    test(
      'does not create live photo player if hold ends while waiting for lease release',
      () async {
        final releaseStarted = Completer<void>();
        final releaseGate = Completer<void>();

        await DiaryVideoPlayerController.acquireInlineLease(() async {
          if (!releaseStarted.isCompleted) releaseStarted.complete();
          await releaseGate.future;
        });

        var createCount = 0;
        final controller = LivePhotoPlaybackController(
          resolveVideoPath: () async => '/tmp/live_clip.mp4',
          playerFactory: (_) {
            createCount++;
            return FakeVideoPlayer();
          },
        );
        addTearDown(controller.dispose);

        final playFuture = controller.play(holdMode: true);
        await releaseStarted.future;

        controller.endHold();
        releaseGate.complete();

        expect(await playFuture, isTrue);
        expect(createCount, 0);
        expect(controller.phase, LivePhotoPlaybackPhase.idle);
      },
    );
  });

  group('failed player disposal', () {
    test('disposes newly created player when initialize throws', () async {
      final player = FakeVideoPlayer()..failInitialization = true;
      final controller = LivePhotoPlaybackController(
        resolveVideoPath: () async => '/tmp/corrupt.mp4',
        playerFactory: (_) => player,
      );
      addTearDown(controller.dispose);

      expect(await controller.play(holdMode: false), isFalse);
      expect(player.wasDisposed, isTrue);
      expect(controller.videoController, isNull);
      expect(controller.phase, LivePhotoPlaybackPhase.idle);
    });

    test('disposes attached player when play throws', () async {
      final player = FakeVideoPlayer()..failPlayback = true;
      final controller = LivePhotoPlaybackController(
        resolveVideoPath: () async => '/tmp/broken_play.mp4',
        playerFactory: (_) => player,
      );
      addTearDown(controller.dispose);

      expect(await controller.play(holdMode: false), isFalse);
      expect(player.wasDisposed, isTrue);
      expect(controller.videoController, isNull);
      expect(controller.phase, LivePhotoPlaybackPhase.idle);
    });
  });

  group('desktop external playback on long press', () {
    test(
      'releasing long press before extraction finishes still opens external player on Linux',
      () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.linux;

        final clipFile = File(p.join(tempDir.path, 'desktop_live.mp4'));
        await clipFile.writeAsBytes(const <int>[0, 0, 0, 16]);
        final extractGate = Completer<String?>();
        final openedUris = <Uri>[];

        final controller = LivePhotoPlaybackController(
          resolveVideoPath: () => extractGate.future,
          fileOpenService: FileOpenService(
            desktopLauncher: (Uri uri) async {
              openedUris.add(uri);
              return true;
            },
          ),
        );
        addTearDown(controller.dispose);

        final playFuture = controller.play(holdMode: true);
        expect(controller.phase, LivePhotoPlaybackPhase.preparing);

        // 提取尚未完成时松手，桌面端不应取消已触发的外部打开。
        controller.endHold();
        expect(controller.phase, LivePhotoPlaybackPhase.preparing);

        extractGate.complete(clipFile.path);
        expect(await playFuture, isTrue);

        expect(openedUris, <Uri>[Uri.file(clipFile.absolute.path)]);
        expect(controller.phase, LivePhotoPlaybackPhase.idle);
      },
    );

    test(
      'explicit stop before extraction finishes still cancels desktop external player on Windows',
      () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.windows;

        final clipFile = File(p.join(tempDir.path, 'desktop_cancel.mp4'));
        await clipFile.writeAsBytes(const <int>[0, 0, 0, 16]);
        final extractGate = Completer<String?>();
        final openedUris = <Uri>[];

        final controller = LivePhotoPlaybackController(
          resolveVideoPath: () => extractGate.future,
          fileOpenService: FileOpenService(
            desktopLauncher: (Uri uri) async {
              openedUris.add(uri);
              return true;
            },
          ),
        );
        addTearDown(controller.dispose);

        final playFuture = controller.play(holdMode: true);
        await controller.stop();

        extractGate.complete(clipFile.path);
        expect(await playFuture, isTrue);
        expect(openedUris, isEmpty);
        expect(controller.phase, LivePhotoPlaybackPhase.idle);
      },
    );
  });
}
