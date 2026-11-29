import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/services/day_photo_library.dart';
import 'package:node_diary/core/services/day_photo_library_photo_manager.dart';
import 'package:node_diary/core/services/image_dimensions.dart';
import 'package:node_diary/core/services/live_photo_packer.dart';
import 'package:node_diary/core/services/live_photo_service.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/diaries/controllers/diary_day_photos_controller.dart';
import 'package:node_diary/ui/diaries/pages/diary_day_photo_preview_page.dart';
import 'package:node_diary/ui/diaries/widgets/diary_embedded_image.dart';
import 'package:node_diary/ui/widgets/live_photo/live_photo_badge.dart';
import 'package:node_diary/ui/widgets/live_photo/live_photo_playback_controller.dart';
import 'package:path/path.dart' as p;
import 'package:video_player/video_player.dart';

import '../../../support/expressive_test_theme.dart';
import '../../../support/fake_day_photo_library.dart';
import '../../../support/fake_video_player.dart';

/// 1×1 合法 JPEG（Flutter 引擎可真实解码出帧，触发展示层 frameBuilder）。
final Uint8List _validTinyJpeg = Uint8List.fromList(const <int>[
  0xFF,
  0xD8,
  0xFF,
  0xE0,
  0x00,
  0x10,
  0x4A,
  0x46,
  0x49,
  0x46,
  0x00,
  0x01,
  0x01,
  0x00,
  0x00,
  0x01,
  0x00,
  0x01,
  0x00,
  0x00,
  0xFF,
  0xDB,
  0x00,
  0x43,
  0x00,
  0x03,
  0x02,
  0x02,
  0x03,
  0x02,
  0x02,
  0x03,
  0x03,
  0x03,
  0x03,
  0x04,
  0x03,
  0x03,
  0x04,
  0x05,
  0x08,
  0x05,
  0x05,
  0x04,
  0x04,
  0x05,
  0x0A,
  0x07,
  0x07,
  0x06,
  0x08,
  0x0C,
  0x0A,
  0x0C,
  0x0C,
  0x0B,
  0x0A,
  0x0B,
  0x0B,
  0x0D,
  0x0E,
  0x12,
  0x10,
  0x0D,
  0x0E,
  0x11,
  0x0E,
  0x0B,
  0x0B,
  0x10,
  0x16,
  0x10,
  0x11,
  0x13,
  0x14,
  0x15,
  0x15,
  0x15,
  0x0C,
  0x0F,
  0x17,
  0x18,
  0x16,
  0x14,
  0x18,
  0x12,
  0x14,
  0x15,
  0x14,
  0xFF,
  0xC0,
  0x00,
  0x0B,
  0x08,
  0x00,
  0x01,
  0x00,
  0x01,
  0x01,
  0x01,
  0x11,
  0x00,
  0xFF,
  0xC4,
  0x00,
  0x14,
  0x00,
  0x01,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
  0x09,
  0xFF,
  0xC4,
  0x00,
  0x14,
  0x10,
  0x01,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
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
  0xD2,
  0xCF,
  0x20,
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
  ...List<int>.filled(24, 9),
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

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('jotsy_embedded_live_');
    ImageDimensions.debugReset();
    LivePhotoService.debugReset();
    LivePhotoService.debugTemporaryDirectory = () async => tempDir;
    LivePhotoPlaybackController.debugPlayerFactory = null;

    liveFile = File(p.join(tempDir.path, 'body_live.jpg'));
    await liveFile.writeAsBytes(
      packMotionPhotoJpegBytes(
        stillJpegBytes: _validTinyJpeg,
        videoBytes: _testMp4(),
      )!,
    );
  });

  tearDown(() async {
    LivePhotoPlaybackController.debugPlayerFactory = null;
    LivePhotoService.debugReset();
    ImageDimensions.debugReset();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  testWidgets(
    'read-only DiaryEmbeddedImage shows live badge and plays in place while held',
    (tester) async {
      final player = FakeVideoPlayer();
      await tester.runAsync(() async {
        await ImageDimensions.resolve(liveFile.path);
        await LivePhotoService.resolve(liveFile.path);
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: expressiveTestTheme(Brightness.light),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 240,
                height: 240,
                child: DiaryEmbeddedImage(
                  source: liveFile.path,
                  allowInlineLivePlayback: true,
                  livePhotoPlayerFactory: (_) => player,
                ),
              ),
            ),
          ),
        ),
      );
      await _waitFor(
        tester,
        () => find.byType(LivePhotoBadge).evaluate().isNotEmpty,
      );
      await tester.pumpAndSettle();

      expect(find.byType(LivePhotoBadge), findsOneWidget);

      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(DiaryEmbeddedImage)),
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

  testWidgets(
    'editable DiaryEmbeddedImage shows live badge without hijacking long press',
    (tester) async {
      final player = FakeVideoPlayer();
      await tester.runAsync(() async {
        await ImageDimensions.resolve(liveFile.path);
        await LivePhotoService.resolve(liveFile.path);
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: expressiveTestTheme(Brightness.dark),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 240,
                height: 240,
                child: DiaryEmbeddedImage(
                  source: liveFile.path,
                  allowInlineLivePlayback: false,
                  livePhotoPlayerFactory: (_) => player,
                ),
              ),
            ),
          ),
        ),
      );
      await _waitFor(
        tester,
        () => find.byType(LivePhotoBadge).evaluate().isNotEmpty,
      );
      await tester.pumpAndSettle();

      expect(find.byType(LivePhotoBadge), findsOneWidget);
      await tester.longPress(find.byType(DiaryEmbeddedImage));
      await tester.pumpAndSettle();
      expect(player.playCount, 0);
    },
  );

  testWidgets(
    'DiaryDayPhotoPreviewPage supports long pressing a live photo to play',
    (tester) async {
      final player = FakeVideoPlayer();
      LivePhotoPlaybackController.debugPlayerFactory = (_) => player;

      final day = DateTime(2026, 5, 1);
      final photo = DayPhoto(
        id: 'live-1',
        takenAt: DateTime(2026, 5, 1, 10, 30),
        width: 100,
        height: 100,
        isLivePhoto: true,
      );
      final library = FakeDayPhotoLibrary(
        photosByDay: <DateTime, List<DayPhoto>>{
          day: <DayPhoto>[photo],
        },
      )..livePhotoVideoSources[photo.id] = p.join(tempDir.path, 'clip.mp4');
      final controller = DiaryDayPhotosController(library: library)
        ..configure(day: day, autoShow: true);
      addTearDown(controller.dispose);
      await tester.pump();

      await tester.pumpWidget(
        MaterialApp(
          theme: expressiveTestTheme(Brightness.light),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: DiaryDayPhotoPreviewPage(
            controller: controller,
            photos: <DayPhoto>[photo],
            initialIndex: 0,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(LivePhotoBadge), findsOneWidget);
      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(PageView)),
      );
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump();

      expect(player.playCount, 1);
      expect(find.byType(VideoPlayer), findsOneWidget);

      await gesture.up();
      await tester.pumpAndSettle();
      expect(player.pauseCount, 1);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'DiaryDayPhotoPreviewPage on iOS skips live photo probe for normal photos and avoids eager download for live photos',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      try {
        final player = FakeVideoPlayer();
        LivePhotoPlaybackController.debugPlayerFactory = (_) => player;

        final day = DateTime(2026, 5, 1);
        final normalPhoto = DayPhoto(
          id: 'ios-normal-1',
          takenAt: DateTime(2026, 5, 1, 10, 0),
          width: 100,
          height: 100,
          isLivePhoto: false,
        );
        final livePhoto = DayPhoto(
          id: 'ios-live-1',
          takenAt: DateTime(2026, 5, 1, 10, 30),
          width: 100,
          height: 100,
          isLivePhoto: true,
        );

        // 真实 PhotoManagerDayPhotoLibrary 在 iOS 普通照片上直接短路，不触碰相册原图通道。
        expect(
          await PhotoManagerDayPhotoLibrary().isLivePhotoOf(normalPhoto),
          isFalse,
        );
        expect(
          await PhotoManagerDayPhotoLibrary().livePhotoVideoSourceOf(
            normalPhoto,
          ),
          isNull,
        );

        final library =
            FakeDayPhotoLibrary(
                photosByDay: <DateTime, List<DayPhoto>>{
                  day: <DayPhoto>[normalPhoto, livePhoto],
                },
              )
              ..livePhotoVideoSources[livePhoto.id] = p.join(
                tempDir.path,
                'ios.mov',
              );
        final controller = DiaryDayPhotosController(library: library)
          ..configure(day: day, autoShow: true);
        addTearDown(controller.dispose);
        await tester.pump();

        // 打开普通照片页：既不显示实况角标，也不调用探测或提取。
        await tester.pumpWidget(
          MaterialApp(
            theme: expressiveTestTheme(Brightness.light),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: DiaryDayPhotoPreviewPage(
              controller: controller,
              photos: <DayPhoto>[normalPhoto, livePhoto],
              initialIndex: 0,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(LivePhotoBadge), findsNothing);
        expect(library.probedLivePhotoIds, isEmpty);
        expect(library.requestedLiveVideoIds, isEmpty);

        // 翻到 iOS Live Photo：由 subtype 直接挂上角标，且打开预览时不提前拉取视频。
        await tester.fling(find.byType(PageView), const Offset(-300, 0), 1000);
        await tester.pumpAndSettle();
        expect(find.byType(LivePhotoBadge), findsOneWidget);
        expect(library.probedLivePhotoIds, isEmpty);
        expect(library.requestedLiveVideoIds, isEmpty);

        // 长按时才按需取回配对实况视频并播放。
        final gesture = await tester.startGesture(
          tester.getCenter(find.byType(PageView)),
        );
        await tester.pump(const Duration(milliseconds: 600));
        await tester.pump();
        expect(library.requestedLiveVideoIds, <String>[livePhoto.id]);
        expect(player.playCount, 1);

        await gesture.up();
        await tester.pumpAndSettle();
        expect(player.pauseCount, 1);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    },
  );

  testWidgets(
    'DiaryDayPhotoPreviewPage on Android separates live photo probing from video extraction until playback',
    (tester) async {
      final player = FakeVideoPlayer();
      LivePhotoPlaybackController.debugPlayerFactory = (_) => player;

      final day = DateTime(2026, 5, 1);
      final motionPhoto = DayPhoto(
        id: 'android-motion-1',
        takenAt: DateTime(2026, 5, 1, 10, 0),
        width: 100,
        height: 100,
        isLivePhoto: false,
      );
      final staticPhoto = DayPhoto(
        id: 'android-static-2',
        takenAt: DateTime(2026, 5, 1, 10, 30),
        width: 100,
        height: 100,
        isLivePhoto: false,
      );
      final library =
          FakeDayPhotoLibrary(
              photosByDay: <DateTime, List<DayPhoto>>{
                day: <DayPhoto>[motionPhoto, staticPhoto],
              },
            )
            ..livePhotoVideoSources[motionPhoto.id] = p.join(
              tempDir.path,
              'motion.mp4',
            );
      final controller = DiaryDayPhotosController(library: library)
        ..configure(day: day, autoShow: true);
      addTearDown(controller.dispose);
      await tester.pump();

      await tester.pumpWidget(
        MaterialApp(
          theme: expressiveTestTheme(Brightness.light),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: DiaryDayPhotoPreviewPage(
            controller: controller,
            photos: <DayPhoto>[motionPhoto, staticPhoto],
            initialIndex: 0,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 预览挂载时仅对当前页做只读探测、展示实况角标，绝不提前提取视频。
      expect(find.byType(LivePhotoBadge), findsOneWidget);
      expect(library.probedLivePhotoIds, <String>[motionPhoto.id]);
      expect(library.requestedLiveVideoIds, isEmpty);

      // 只有用户长按播放时才触发 livePhotoVideoSourceOf 提取视频。
      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(PageView)),
      );
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump();
      expect(library.requestedLiveVideoIds, <String>[motionPhoto.id]);
      expect(player.playCount, 1);

      await gesture.up();
      await tester.pumpAndSettle();
      expect(player.pauseCount, 1);
    },
  );
}
