import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:node_diary/core/services/image_dimensions.dart';
import 'package:node_diary/core/services/live_photo_packer.dart';
import 'package:node_diary/core/services/live_photo_service.dart';
import 'package:node_diary/core/services/long_image_tile_service.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/widgets/double_tap_zoom_viewer.dart';
import 'package:node_diary/ui/widgets/image_viewer_actions_sheet.dart';
import 'package:node_diary/ui/widgets/image_viewer_page.dart';
import 'package:node_diary/ui/widgets/live_photo/live_photo_badge.dart';
import 'package:node_diary/ui/widgets/live_photo/live_photo_playback_controller.dart';
import 'package:node_diary/ui/widgets/live_photo/live_photo_video_overlay.dart';
import 'package:path/path.dart' as p;
import 'package:video_player/video_player.dart';

import '../../support/expressive_test_theme.dart';
import '../../support/fake_video_player.dart';

Uint8List _testJpeg() => Uint8List.fromList(const <int>[
  0xFF,
  0xD8,
  0xFF,
  0xC0,
  0x00,
  0x0B,
  0x08,
  0x00,
  0x50,
  0x00,
  0x64,
  0x01,
  0x01,
  0x11,
  0x00,
  0xFF,
  0xDA,
  0x00,
  0x08,
  0x01,
  0x01,
  0x00,
  0x00,
  0x3F,
  0x00,
  0x7F,
  0xFF,
  0xD9,
]);

Uint8List _testMp4() => Uint8List.fromList(<int>[
  0x00,
  0x00,
  0x00,
  0x18,
  ...'ftyp'.codeUnits,
  ...'isom'.codeUnits,
  0x00,
  0x00,
  0x02,
  0x00,
  ...'mp41'.codeUnits,
  ...'isom'.codeUnits,
  0x00,
  0x00,
  0x00,
  0x20,
  ...'mdat'.codeUnits,
  ...List<int>.filled(24, 5),
]);

Future<void> _waitFor(
  WidgetTester tester,
  bool Function() condition, {
  int maxAttempts = 80,
}) async {
  for (var i = 0; i < maxAttempts && !condition(); i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 25)),
    );
    await tester.pump();
  }
}

void main() {
  late Directory tempDir;
  late File liveFile;
  late File staticFile;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('jotsy_live_viewer_test_');
    ImageDimensions.debugReset();
    LivePhotoService.debugReset();
    LivePhotoService.debugTemporaryDirectory = () async => tempDir;
    LivePhotoPlaybackController.debugPlayerFactory = null;

    liveFile = File(p.join(tempDir.path, 'live.jpg'));
    await liveFile.writeAsBytes(
      packMotionPhotoJpegBytes(
        stillJpegBytes: _testJpeg(),
        videoBytes: _testMp4(),
      )!,
    );
    staticFile = File(p.join(tempDir.path, 'static.jpg'));
    await staticFile.writeAsBytes(_testJpeg());
  });

  tearDown(() async {
    LivePhotoPlaybackController.debugPlayerFactory = null;
    await LivePhotoPlaybackController.stopActive(releasePlayer: true);
    ImageDimensions.debugReset();
    LivePhotoService.debugReset();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  Widget buildViewer({
    required Brightness brightness,
    required List<ImageViewerItem> items,
    LivePhotoVideoPlayerFactory? playerFactory,
  }) => MaterialApp(
    theme: expressiveTestTheme(brightness),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: ImageViewerPage(
      items: items,
      initialIndex: 0,
      livePhotoPlayerFactory: playerFactory,
    ),
  );

  for (final brightness in Brightness.values) {
    testWidgets(
      'long pressing a live photo plays while held and stops on release in $brightness',
      (tester) async {
        final createdPlayers = <FakeVideoPlayer>[];
        await tester.pumpWidget(
          buildViewer(
            brightness: brightness,
            items: <ImageViewerItem>[
              ImageViewerItem(source: liveFile.path),
              ImageViewerItem(source: staticFile.path),
            ],
            playerFactory: (_) {
              final player = FakeVideoPlayer();
              createdPlayers.add(player);
              return player;
            },
          ),
        );
        await tester.runAsync(() => LivePhotoService.resolve(liveFile.path));
        await tester.pumpAndSettle();

        expect(find.byType(LivePhotoBadge), findsOneWidget);
        expect(find.byType(LivePhotoMuteButton), findsOneWidget);

        // 长按开始播放实况，不弹出操作面板且锁住翻页。
        final gesture = await tester.startGesture(
          tester.getCenter(find.byType(PageView)),
        );
        await tester.pump(const Duration(milliseconds: 600));
        await _waitFor(
          tester,
          () =>
              createdPlayers.isNotEmpty && createdPlayers.single.playCount == 1,
        );

        expect(find.byType(ImageViewerActionsSheet), findsNothing);
        expect(createdPlayers, hasLength(1));
        expect(createdPlayers.single.playCount, 1);
        expect(find.byType(VideoPlayer), findsOneWidget);
        expect(
          tester.widget<PageView>(find.byType(PageView)).physics,
          isA<NeverScrollableScrollPhysics>(),
        );

        // 松手立刻停止并恢复翻页。
        await gesture.up();
        await tester.pumpAndSettle();
        expect(createdPlayers.single.pauseCount, 1);
        expect(tester.widget<PageView>(find.byType(PageView)).physics, isNull);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('releasing before player initializes cancels playback cleanly', (
    tester,
  ) async {
    final gate = Completer<void>();
    final player = FakeVideoPlayer()..initializationGate = gate;
    var playerCreated = false;
    await tester.pumpWidget(
      buildViewer(
        brightness: Brightness.light,
        items: <ImageViewerItem>[ImageViewerItem(source: liveFile.path)],
        playerFactory: (_) {
          playerCreated = true;
          return player;
        },
      ),
    );
    await tester.runAsync(() => LivePhotoService.resolve(liveFile.path));
    await tester.pumpAndSettle();

    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(PageView)),
    );
    await tester.pump(const Duration(milliseconds: 600));
    await _waitFor(tester, () => playerCreated);
    // 尚未初始化完成便松手。
    await gesture.up();
    await tester.pump();
    gate.complete();
    await tester.pumpAndSettle();

    expect(player.playCount, 0);
    expect(player.wasDisposed, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('tapping badge plays once and mute button toggles volume', (
    tester,
  ) async {
    final player = FakeVideoPlayer();
    await tester.pumpWidget(
      buildViewer(
        brightness: Brightness.dark,
        items: <ImageViewerItem>[ImageViewerItem(source: liveFile.path)],
        playerFactory: (_) => player,
      ),
    );
    await tester.runAsync(() => LivePhotoService.resolve(liveFile.path));
    await tester.pumpAndSettle();

    // 先切换静音，再点实况角标播放一次。
    await tester.tap(find.byType(LivePhotoMuteButton));
    await tester.pump();
    await tester.tap(find.byType(LivePhotoBadge));
    await _waitFor(tester, () => player.playCount == 1);

    expect(player.playCount, 1);
    expect(player.value.volume, 0.0);

    // 播放中取消静音立即生效。
    await tester.tap(find.byType(LivePhotoMuteButton));
    await tester.pump();
    expect(player.value.volume, 1.0);

    // 自然播放完毕后自动退回静止态。
    player.simulateComplete();
    await tester.pumpAndSettle();
    expect(
      tester.widget<LivePhotoBadge>(find.byType(LivePhotoBadge)).playing,
      isFalse,
    );
  });

  testWidgets('playback failure surfaces a friendly SnackBar message', (
    tester,
  ) async {
    final player = FakeVideoPlayer()..failInitialization = true;
    await tester.pumpWidget(
      buildViewer(
        brightness: Brightness.light,
        items: <ImageViewerItem>[ImageViewerItem(source: liveFile.path)],
        playerFactory: (_) => player,
      ),
    );
    await tester.runAsync(() => LivePhotoService.resolve(liveFile.path));
    await tester.pumpAndSettle();
    final l10n = tester.element(find.byType(ImageViewerPage)).l10n;

    await tester.tap(find.byType(LivePhotoBadge));
    await _waitFor(tester, () => player.wasDisposed);
    await tester.pumpAndSettle();

    expect(find.text(l10n.livePhotoPlaybackFailed), findsOneWidget);
    expect(player.wasDisposed, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'live photo actions sheet remains accessible via top-bar more button while static photo still supports long press',
    (tester) async {
      await tester.pumpWidget(
        buildViewer(
          brightness: Brightness.light,
          items: <ImageViewerItem>[
            ImageViewerItem(source: liveFile.path),
            ImageViewerItem(source: staticFile.path),
          ],
          playerFactory: (_) => FakeVideoPlayer(),
        ),
      );
      await tester.runAsync(() => LivePhotoService.resolve(liveFile.path));
      await tester.pumpAndSettle();
      final l10n = tester.element(find.byType(ImageViewerPage)).l10n;

      await tester.tap(find.byTooltip(l10n.imageViewerMoreActions));
      await tester.pumpAndSettle();
      expect(find.byType(ImageViewerActionsSheet), findsOneWidget);
      await tester.tapAt(const Offset(20, 120));
      await tester.pumpAndSettle();

      // 翻到静态照片页：角标消失，长按仍弹操作面板。
      await tester.fling(find.byType(PageView), const Offset(-300, 0), 1000);
      await tester.pumpAndSettle();
      expect(find.byType(LivePhotoBadge), findsNothing);

      await tester.longPress(find.byType(PageView));
      await tester.pumpAndSettle();
      expect(find.byType(ImageViewerActionsSheet), findsOneWidget);
    },
  );

  testWidgets(
    'desktop platform without inline video hides mute button and keeps live badge',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      try {
        await tester.pumpWidget(
          buildViewer(
            brightness: Brightness.light,
            items: <ImageViewerItem>[ImageViewerItem(source: liveFile.path)],
          ),
        );
        await tester.runAsync(() => LivePhotoService.resolve(liveFile.path));
        await tester.pumpAndSettle();

        expect(find.byType(LivePhotoBadge), findsOneWidget);
        expect(find.byType(LivePhotoMuteButton), findsNothing);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    },
  );

  testWidgets(
    'tall long-image live photo renders video overlay when played in ImageViewerPage',
    (tester) async {
      final originalTiles = LongImageTileService.instance;
      LongImageTileService.instance = LongImageTileService(supported: false);
      addTearDown(() => LongImageTileService.instance = originalTiles);

      final tallStill = Uint8List.fromList(
        img.encodeJpg(img.Image(width: 24, height: 120)),
      );
      final tallLiveFile = File(p.join(tempDir.path, 'tall_live.jpg'))
        ..writeAsBytesSync(
          packMotionPhotoJpegBytes(
            stillJpegBytes: tallStill,
            videoBytes: _testMp4(),
          )!,
        );

      final player = FakeVideoPlayer();
      await tester.runAsync(() async {
        await ImageDimensions.resolve(tallLiveFile.path);
        await LivePhotoService.resolve(tallLiveFile.path);
      });

      await tester.pumpWidget(
        buildViewer(
          brightness: Brightness.light,
          items: <ImageViewerItem>[ImageViewerItem(source: tallLiveFile.path)],
          playerFactory: (_) => player,
        ),
      );
      await tester.pump();
      await _waitFor(
        tester,
        () =>
            tester
                .widget<DoubleTapZoomViewer>(find.byType(DoubleTapZoomViewer))
                .contentHeightFactor !=
            null,
      );
      await tester.pumpAndSettle();

      // 确认已进入长图路径（_buildTall）。
      expect(
        tester
            .widget<DoubleTapZoomViewer>(find.byType(DoubleTapZoomViewer))
            .contentHeightFactor,
        closeTo(5, 1e-9),
      );
      expect(find.byType(LivePhotoBadge), findsOneWidget);
      expect(find.byType(LivePhotoVideoOverlay), findsOneWidget);

      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(PageView)),
      );
      await tester.pump(const Duration(milliseconds: 600));
      await _waitFor(tester, () => player.playCount == 1);

      expect(player.playCount, 1);
      expect(find.byType(VideoPlayer), findsOneWidget);

      await gesture.up();
      await tester.pumpAndSettle();
      expect(player.pauseCount, 1);
      expect(tester.takeException(), isNull);
    },
  );
}
