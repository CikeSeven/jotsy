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

    test(
      'playing a second live photo waits for the first paused live photo player to dispose before creating a new player',
      () async {
        final disposeStarted = Completer<void>();
        final disposeGate = Completer<void>();
        final events = <String>[];

        var createdA = 0;
        final playerA = FakeVideoPlayer()
          ..disposeGate = disposeGate
          ..onDisposeStarted = () {
            events.add('a_dispose_started');
            if (!disposeStarted.isCompleted) disposeStarted.complete();
          };
        final controllerA = LivePhotoPlaybackController(
          resolveVideoPath: () async => '/tmp/live_a.mp4',
          playerFactory: (_) {
            createdA++;
            return playerA;
          },
        );
        addTearDown(controllerA.dispose);

        final createdB = <FakeVideoPlayer>[];
        final controllerB = LivePhotoPlaybackController(
          resolveVideoPath: () async => '/tmp/live_b.mp4',
          playerFactory: (_) {
            events.add('b_create_player');
            final player = FakeVideoPlayer();
            createdB.add(player);
            return player;
          },
        );
        addTearDown(controllerB.dispose);

        // 先长按 A 播放再松手：A 暂停并保留底层播放器以支持同图快速复播。
        expect(await controllerA.play(holdMode: true), isTrue);
        controllerA.endHold();
        await Future<void>.delayed(Duration.zero);
        expect(playerA.wasDisposed, isFalse);

        // 同图再次长按仍复用原播放器，不重复创建。
        expect(await controllerA.play(holdMode: true), isTrue);
        expect(createdA, 1);
        controllerA.endHold();
        await Future<void>.delayed(Duration.zero);

        // 切换到视口内另一张实况 B：必须先等 A 的原生播放器 dispose 完成再建 B。
        final playB = controllerB.play(holdMode: true);
        await disposeStarted.future;
        await Future<void>.delayed(Duration.zero);

        expect(createdB, isEmpty);
        expect(events, <String>['a_dispose_started']);

        events.add('a_dispose_finished');
        disposeGate.complete();
        expect(await playB, isTrue);

        expect(playerA.wasDisposed, isTrue);
        expect(createdB, hasLength(1));
        expect(createdB.single.playCount, 1);
        expect(events, <String>[
          'a_dispose_started',
          'a_dispose_finished',
          'b_create_player',
        ]);
      },
    );

    test(
      'acquiring inline diary video lease disposes a paused live photo player',
      () async {
        final player = FakeVideoPlayer();
        final controller = LivePhotoPlaybackController(
          resolveVideoPath: () async => '/tmp/live_paused.mp4',
          playerFactory: (_) => player,
        );
        addTearDown(controller.dispose);

        expect(await controller.play(holdMode: true), isTrue);
        controller.endHold();
        await Future<void>.delayed(Duration.zero);
        expect(player.wasDisposed, isFalse);

        await DiaryVideoPlayerController.acquireInlineLease(() async {});
        expect(player.wasDisposed, isTrue);
        expect(controller.videoController, isNull);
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
