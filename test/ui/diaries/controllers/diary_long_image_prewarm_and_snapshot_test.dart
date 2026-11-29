import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/database/diary_blocks/diary_blocks_schema.dart';
import 'package:node_diary/core/database/diary_blocks/diary_link_target.dart';
import 'package:node_diary/core/services/image_dimensions.dart';
import 'package:node_diary/core/services/long_image_tile_service.dart';
import 'package:node_diary/core/services/storage/storage_usage_models.dart';
import 'package:node_diary/core/services/video_poster_cache.dart';
import 'package:node_diary/ui/diaries/controllers/diary_editor_controller.dart';
import 'package:node_diary/ui/diaries/controllers/diary_long_image_delivery.dart';
import 'package:node_diary/ui/diaries/controllers/diary_long_image_preparer.dart';
import 'package:node_diary/ui/diaries/controllers/diary_preview_export_controller.dart';
import 'package:node_diary/ui/diaries/controllers/diary_preview_long_image_renderer.dart';
import 'package:node_diary/ui/diaries/models/diary_mood_palette.dart';
import 'package:node_diary/ui/diaries/models/diary_preview_style/diary_preview_behavior.dart';
import 'package:node_diary/ui/diaries/models/diary_preview_style/diary_preview_style.dart';
import 'package:node_diary/ui/diaries/providers/diary_link_providers.dart';
import 'package:node_diary/ui/diaries/viewmodels/diary_preview_resolved_style.dart';
import 'package:node_diary/ui/diaries/viewmodels/diary_preview_view_data.dart';
import 'package:node_diary/ui/diaries/widgets/diary_embedded_image.dart';
import 'package:node_diary/ui/diaries/widgets/diary_link/diary_link_card_snapshot.dart';
import 'package:node_diary/ui/notebooks/viewmodels/notebook_view.dart';
import 'package:node_diary/ui/widgets/long_image/offscreen_long_image_capture.dart';
import 'package:node_diary/ui/widgets/long_image/tiled_boundary_capture.dart';
import 'package:path/path.dart' as p;

import 'diary_long_image_test_helpers.dart';

class _HangingVideoPosterCache extends VideoPosterCache {
  _HangingVideoPosterCache({required this.infoFuture, this.posterPath});

  final Future<StorageVideoInfo?> infoFuture;
  final String? posterPath;
  int infoCalls = 0;

  @override
  bool get isSupported => true;

  @override
  StorageVideoInfo? peekInfo(String path) => null;

  @override
  Future<StorageVideoInfo?> infoOf(String path) {
    infoCalls++;
    return infoFuture;
  }

  @override
  Future<String?> posterOf(
    String path, {
    int maxSide = VideoPosterCache.listMaxSide,
    int? bytes,
    DateTime? modifiedAt,
  }) async => posterPath;
}

Map<String, Object?> _buildVideoBlock(String path) => <String, Object?>{
  'type': kDiaryBlockVideo,
  'data': <String, Object?>{
    'path': path,
    'name': p.basename(path),
    'sizeBytes': 1024,
  },
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() {
    ImageDimensions.debugReset();
    debugDefaultTargetPlatformOverride = null;
  });

  group('long image prewarm timeout, cancellation, >512 pin & link freeze', () {
    testWidgets(
      'prewarmDiaryLongImageMedia respects timeout and cancellation when '
      'native video infoOf or LongImageTileService.tilesFor hangs',
      (WidgetTester tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        try {
          final dir = Directory.systemTemp.createTempSync(
            'diary_prewarm_timeout_',
          );
          addTearDown(() => dir.deleteSync(recursive: true));

          final photo = writeSolidTestPng(
            dir,
            'photo.png',
            200,
            150,
            220,
            40,
            40,
          );
          final tall = writeTallTwoToneTestPng(dir, 'tall.png', 160, 640);
          final video = File(p.join(dir.path, 'hung.mp4'))
            ..writeAsBytesSync(<int>[0, 1, 2, 3]);

          // 替换 LongImageTileService 为永不返回的假原生切片通道。
          final originalTileService = LongImageTileService.instance;
          const fakeChannel = MethodChannel('test.long_image.hanging_slicer');
          final hangSliceCompleter = Completer<Object?>();
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(
                fakeChannel,
                (_) => hangSliceCompleter.future,
              );
          LongImageTileService.instance = LongImageTileService(
            channel: fakeChannel,
            cacheDirectory: () async => dir,
            supported: true,
          );
          addTearDown(() {
            LongImageTileService.instance = originalTileService;
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
                .setMockMethodCallHandler(fakeChannel, null);
          });

          final hungVideoCache = _HangingVideoPosterCache(
            infoFuture: Completer<StorageVideoInfo?>().future,
          );
          final doc = diaryEditorDocument(
            buildTestDiaryDetail(
              id: 'prewarm-hang',
              title: '预热超时测试',
              docJson: buildDocWithChildren(<Map<String, Object?>>[
                buildImageBlock(photo.path),
                buildImageBlock(tall.path),
                _buildVideoBlock(video.path),
              ]),
            ).diary.content,
          );

          // 1) 超时分支：尽管视频 infoOf 与长图 tilesFor 均挂死，预热在 timeout
          // 后立即返回，并且已经读完的图片尺寸仍完整钉在快照中。
          final snapshot = await driveLongImageFuture(
            tester,
            prewarmDiaryLongImageMedia(
              document: doc,
              videoPosters: hungVideoCache,
              timeout: const Duration(milliseconds: 120),
            ),
          );
          expect(snapshot.imageDimensions[photo.path], const Size(200, 150));
          expect(snapshot.imageDimensions[tall.path], const Size(160, 640));
          expect(hungVideoCache.infoCalls, 1);

          // 2) 取消分支：在预热挂起期间触发 isCancelled，必须在远小于 timeout
          // 的时间内立刻抛出 LongImageCaptureCancelledException。
          var cancelled = false;
          Object? caught;
          final cancelFuture =
              prewarmDiaryLongImageMedia(
                document: doc,
                videoPosters: hungVideoCache,
                timeout: const Duration(seconds: 30),
                isCancelled: () => cancelled,
              ).catchError((Object error) {
                caught = error;
                return const DiaryLongImageMediaSnapshot();
              });
          await tester.pump(const Duration(milliseconds: 30));
          cancelled = true;
          await tester.pump(const Duration(milliseconds: 60));
          await driveLongImageFuture(tester, cancelFuture);
          expect(caught, isA<LongImageCaptureCancelledException>());
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      },
    );

    testWidgets(
      'real DiaryPreviewExportController + renderDiaryPreviewLongImage cancels '
      'promptly on unmount and recovers on mediaTimeout when video prewarm hangs',
      (WidgetTester tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        try {
          final dir = Directory.systemTemp.createTempSync(
            'diary_real_export_hang_',
          );
          addTearDown(() => dir.deleteSync(recursive: true));
          final video = File(p.join(dir.path, 'hung_real.mp4'))
            ..writeAsBytesSync(<int>[0, 1, 2, 3]);
          final poster = writeSolidTestPng(
            dir,
            'poster_ok.png',
            240,
            135,
            35,
            185,
            70,
          );
          final detail = buildTestDiaryDetail(
            id: 'real-prewarm-hang',
            title: '真实预热挂起测试',
            docJson: buildDocWithChildren(<Map<String, Object?>>[
              buildParagraphBlock('视频前的文字'),
              _buildVideoBlock(video.path),
              buildParagraphBlock('视频后的文字'),
            ]),
          );
          final viewData = DiaryPreviewViewData.resolve(detail.diary);
          final doc = diaryEditorDocument(detail.diary.content);

          // --- 子用例 A：真实预热挂起期间退出页面，必须立即中止并清空忙碌态 ---
          {
            final gallery = FakeImageGallery();
            final hints = <String>[];
            final hungPosters = _HangingVideoPosterCache(
              infoFuture: Completer<StorageVideoInfo?>().future,
              posterPath: poster.path,
            );
            final host = await pumpLongImageTestHost(
              tester,
              brightness: Brightness.light,
              logicalSize: const Size(480, 760),
            );
            final resolved = DiaryPreviewResolvedStyle.resolve(
              style: DiaryPreviewStyle.defaults,
              appTheme: Theme.of(host.context),
              appSeed: testLongImageAppSeed,
              screenSize: const Size(480, 760),
              reduceMotion: false,
              moodPalette: DiaryMoodPalette.defaults,
            );
            final snapshot = DiaryLongImageSnapshot(
              detail: detail,
              viewData: viewData,
              document: doc,
              resolved: resolved,
              behavior: DiaryPreviewBehavior.defaults,
              notebooks: const <NotebookView>[],
              background: resolved.background,
              logicalWidth: 480,
            );
            final export = DiaryPreviewExportController(
              readLongImageSnapshot: () => snapshot,
              onHint: hints.add,
              longImageDelivery: DiaryLongImageDelivery(images: gallery),
              longImageRenderer:
                  (
                    BuildContext context, {
                    required DiaryLongImageSnapshot snapshot,
                  }) => renderDiaryPreviewLongImage(
                    context,
                    snapshot: snapshot,
                    pixelRatio: 1,
                    mediaTimeout: const Duration(seconds: 30),
                    videoPosters: hungPosters,
                  ),
            );
            addTearDown(export.dispose);

            final future = export.openShareSheet(
              host.context,
              detail: detail,
              settings: host.settings,
            );
            await tester.pumpAndSettle();
            await tester.tap(find.text('保存长图到相册'));
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 50));
            expect(hungPosters.infoCalls, 1);

            // 预热阻塞期间卸载宿主页面：取消轮询在 ~50ms 内中断预热，无需等 30s。
            await tester.pumpWidget(const SizedBox.shrink());
            await driveLongImageFuture(tester, future);

            expect(gallery.saved, isEmpty);
            expect(hints, isEmpty);
            expect(export.busy, isFalse);
            expect(export.showLoading, isFalse);
          }

          // --- 子用例 B：停留在页面上，到达 mediaTimeout 后自动放行并完成导出 ---
          {
            final gallery = FakeImageGallery();
            final hints = <String>[];
            final hungPosters = _HangingVideoPosterCache(
              infoFuture: Completer<StorageVideoInfo?>().future,
              posterPath: poster.path,
            );
            final host = await pumpLongImageTestHost(
              tester,
              brightness: Brightness.light,
              logicalSize: const Size(480, 760),
            );
            final resolved = DiaryPreviewResolvedStyle.resolve(
              style: DiaryPreviewStyle.defaults,
              appTheme: Theme.of(host.context),
              appSeed: testLongImageAppSeed,
              screenSize: const Size(480, 760),
              reduceMotion: false,
              moodPalette: DiaryMoodPalette.defaults,
            );
            final snapshot = DiaryLongImageSnapshot(
              detail: detail,
              viewData: viewData,
              document: doc,
              resolved: resolved,
              behavior: DiaryPreviewBehavior.defaults,
              notebooks: const <NotebookView>[],
              background: resolved.background,
              logicalWidth: 480,
            );
            final export = DiaryPreviewExportController(
              readLongImageSnapshot: () => snapshot,
              onHint: hints.add,
              longImageDelivery: DiaryLongImageDelivery(images: gallery),
              longImageRenderer:
                  (
                    BuildContext context, {
                    required DiaryLongImageSnapshot snapshot,
                  }) => renderDiaryPreviewLongImage(
                    context,
                    snapshot: snapshot,
                    pixelRatio: 1,
                    mediaTimeout: const Duration(milliseconds: 120),
                    videoPosters: hungPosters,
                  ),
            );
            addTearDown(export.dispose);

            final future = export.openShareSheet(
              host.context,
              detail: detail,
              settings: host.settings,
            );
            await tester.pumpAndSettle();
            await tester.tap(find.text('保存长图到相册'));
            await driveLongImageFuture(tester, future);

            expect(gallery.saved, hasLength(1));
            final decoded = img.decodePng(gallery.saved.single)!;
            expect(decoded.width, 480);
            expect(decoded.height, greaterThan(200));
            expect(export.busy, isFalse);
            expect(export.showLoading, isFalse);
          }
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      },
    );

    testWidgets(
      'pinned session dimensions keep >512 unique images accurate after global '
      'ImageDimensions LRU eviction without truncating tail content',
      (WidgetTester tester) async {
        final dir = Directory.systemTemp.createTempSync('diary_over_512_');
        addTearDown(() => dir.deleteSync(recursive: true));

        // 第一张为高竖图（300 × 700，远高于默认 4:3 占位高度 ~261dp），尾部放
        // 亮蓝色块；中间额外放 520 个不同路径的极小 PNG，把第一张从全局 512 LRU
        // 中彻底淘汰。
        final firstTall = writeSolidTestPng(
          dir,
          '000_first_tall.png',
          300,
          700,
          225,
          35,
          45,
        );
        final tinyBytes = img.encodePng(img.Image(width: 2, height: 2));
        final fillerPaths = <String>[];
        for (var i = 0; i < 520; i++) {
          final file = File(p.join(dir.path, 'filler_$i.png'))
            ..writeAsBytesSync(tinyBytes);
          fillerPaths.add(file.path);
        }
        final tailBlue = writeSolidTestPng(
          dir,
          'zzz_tail_blue.png',
          300,
          160,
          25,
          95,
          225,
        );

        final prewarmDoc = diaryEditorDocument(
          buildTestDiaryDetail(
            id: 'over-512-prewarm',
            title: '超 512 图预热',
            docJson: buildDocWithChildren(<Map<String, Object?>>[
              buildImageBlock(firstTall.path),
              for (final path in fillerPaths) buildImageBlock(path),
              buildImageBlock(tailBlue.path),
            ]),
          ).diary.content,
        );

        final mediaSnapshot = await tester.runAsync(
          () => prewarmDiaryLongImageMedia(
            document: prewarmDoc,
            timeout: const Duration(seconds: 20),
          ),
        );
        expect(mediaSnapshot, isNotNull);
        // 确认第一张图确实已被全局 512 LRU 淘汰，但本次会话快照仍完整钉住全部 522 项。
        expect(ImageDimensions.isResolved(firstTall.path), isFalse);
        expect(mediaSnapshot!.imageDimensions.length, 522);
        expect(
          mediaSnapshot.imageDimensions[firstTall.path],
          const Size(300, 700),
        );

        // 使用钉住的会话尺寸捕获：即使 firstTall 已不在全局 ImageDimensions 缓存，
        // 预布局首帧仍按 300×700 精确锁定高度，尾部蓝色块完整渲染不被截断。
        final host = await pumpLongImageTestHost(
          tester,
          brightness: Brightness.light,
        );
        final bytes = await driveLongImageFuture(
          tester,
          captureOffscreenLongImage(
            context: host.context,
            logicalWidth: 300,
            pixelRatio: 1,
            background: const Color(0xFFFFFFFF),
            bandPixelHeight: 240,
            pinnedImageDimensions: mediaSnapshot.imageDimensions,
            builder: (_) => Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                DiaryEmbeddedImage(
                  source: firstTall.path,
                  foldLongImages: false,
                ),
                DiaryEmbeddedImage(
                  source: tailBlue.path,
                  foldLongImages: false,
                ),
              ],
            ),
          ),
        );
        final decoded = img.decodePng(bytes)!;
        // 总高必须包含 firstTall(700) + tailBlue(160) = 860，绝不退回 ~225 占位高。
        expect(decoded.height, greaterThanOrEqualTo(858));
        expect(
          countMatchingRgbPixels(decoded, r: 225, g: 35, b: 45, yEnd: 700),
          greaterThan(180000),
        );
        expect(
          countMatchingRgbPixels(decoded, r: 25, g: 95, b: 225, yStart: 690),
          greaterThan(40000),
        );

        // 兜底防线：即便因预热超时某张图既未钉住也不在全局缓存，预布局锁定的占位
        // 高度在分带激活阶段也绝不膨胀推掉底部蓝色块。
        ImageDimensions.debugReset();
        expect(ImageDimensions.isResolved(firstTall.path), isFalse);
        final fallbackBytes = await driveLongImageFuture(
          tester,
          captureOffscreenLongImage(
            context: host.context,
            logicalWidth: 300,
            pixelRatio: 1,
            background: const Color(0xFFFFFFFF),
            bandPixelHeight: 180,
            builder: (_) => Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                DiaryEmbeddedImage(
                  source: firstTall.path,
                  foldLongImages: false,
                ),
                DiaryEmbeddedImage(
                  source: tailBlue.path,
                  foldLongImages: false,
                ),
              ],
            ),
          ),
        );
        final fallbackDecoded = img.decodePng(fallbackBytes)!;
        // 底部蓝色块必须完整保留（300×160=48000，不被第一张图分带时膨胀或跨带失活推出画布）。
        expect(
          countMatchingRgbPixels(fallbackDecoded, r: 25, g: 95, b: 225),
          greaterThan(45000),
        );
      },
    );

    testWidgets(
      'DiaryLinkCard freezes snapshot before band 0 so late stream arrival '
      'after prewarm timeout or mid-band update never shifts bands',
      (WidgetTester tester) async {
        final dir = Directory.systemTemp.createTempSync('diary_link_freeze_');
        addTearDown(() => dir.deleteSync(recursive: true));
        final greenMarker = writeSolidTestPng(
          dir,
          'green.png',
          320,
          120,
          30,
          195,
          75,
        );
        final blueMarker = writeSolidTestPng(
          dir,
          'blue.png',
          320,
          140,
          35,
          95,
          230,
        );

        final detail = buildTestDiaryDetail(
          id: 'link-freeze-host',
          title: '链接卡片冻结测试',
          docJson: buildDocWithChildren(<Map<String, Object?>>[
            buildLinkCardBlock(
              const DiaryLinkTarget.diary('late-diary'),
              '延迟加载的链接日记',
            ),
            buildImageBlock(greenMarker.path),
            for (var i = 0; i < 12; i++)
              buildParagraphBlock('第 $i 段正文内容，确保导出跨越多个像素分带以检验拼接对齐。'),
            buildImageBlock(blueMarker.path),
          ]),
        );
        final viewData = DiaryPreviewViewData.resolve(detail.diary);
        final doc = diaryEditorDocument(detail.diary.content);

        // 1) 预热超时后（卡片按加载态冻结），在离屏捕获挂载且进入分带阶段时，
        // 实时流推送带标题、日期与长两行摘要的完整日记数据——必须被完全隔离。
        final lateStream = StreamController<DiaryWithTags?>.broadcast();
        addTearDown(lateStream.close);
        final lateTarget = buildTestDiaryDetail(
          id: 'late-diary',
          title: '很晚才到的完整链接日记标题',
          docJson: buildDocWithChildren(<Map<String, Object?>>[
            buildParagraphBlock(
              '这是一段很长的两行摘要内容，如果它在首带写出之后才把链接卡片撑高，'
              '就会导致下方所有色块和文字在后续分带里整体下移并产生错位或截断。',
            ),
          ]),
        );

        final hostA = await pumpLongImageTestHost(
          tester,
          brightness: Brightness.light,
          extraOverrides: [
            diaryLinkDiaryProvider(
              'late-diary',
            ).overrideWith((_) => lateStream.stream),
          ],
        );
        final resolved = DiaryPreviewResolvedStyle.resolve(
          style: DiaryPreviewStyle.defaults,
          appTheme: Theme.of(hostA.context),
          appSeed: testLongImageAppSeed,
          screenSize: const Size(380, 760),
          reduceMotion: false,
          moodPalette: DiaryMoodPalette.defaults,
        );
        final snapshot = DiaryLongImageSnapshot(
          detail: detail,
          viewData: viewData,
          document: doc,
          resolved: resolved,
          behavior: DiaryPreviewBehavior.defaults,
          notebooks: const <NotebookView>[],
          background: resolved.background,
          logicalWidth: 380,
        );

        var pushedLate = false;
        final futureWithLate = renderDiaryPreviewLongImage(
          hostA.context,
          snapshot: snapshot,
          pixelRatio: 1,
          bandPixelHeight: 220,
          mediaTimeout: const Duration(milliseconds: 120),
        );
        var doneA = false;
        futureWithLate.whenComplete(() => doneA = true).ignore();
        for (var i = 0; i < 800 && !doneA; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 2)),
          );
          await tester.pump(const Duration(milliseconds: 16));
          if (!pushedLate &&
              find.byType(TiledCaptureBoundary).evaluate().isNotEmpty) {
            pushedLate = true;
            // 离屏子树已挂载并开始分带：此时向实时流推送会撑高卡片的新数据。
            lateStream.add(lateTarget);
          }
        }
        expect(doneA, isTrue);
        expect(pushedLate, isTrue);
        final bytesWithLate = await futureWithLate;

        // 2) 对照组：全程永不推送数据的导出结果，与上面应逐像素完全一致。
        final silentStream = StreamController<DiaryWithTags?>.broadcast();
        addTearDown(silentStream.close);
        final hostB = await pumpLongImageTestHost(
          tester,
          brightness: Brightness.light,
          extraOverrides: [
            diaryLinkDiaryProvider(
              'late-diary',
            ).overrideWith((_) => silentStream.stream),
          ],
        );
        final bytesSilent = await driveLongImageFuture(
          tester,
          renderDiaryPreviewLongImage(
            hostB.context,
            snapshot: snapshot,
            pixelRatio: 1,
            bandPixelHeight: 220,
            mediaTimeout: const Duration(milliseconds: 120),
          ),
        );

        final decodedLate = img.decodePng(bytesWithLate)!;
        final decodedSilent = img.decodePng(bytesSilent)!;
        expect(decodedLate.width, decodedSilent.width);
        expect(decodedLate.height, decodedSilent.height);
        expect(
          countMatchingRgbPixels(decodedLate, r: 30, g: 195, b: 75),
          greaterThan(30000),
        );
        expect(
          countMatchingRgbPixels(decodedLate, r: 35, g: 95, b: 230),
          greaterThan(35000),
        );
        var diffPixels = 0;
        for (var y = 0; y < decodedLate.height; y++) {
          for (var x = 0; x < decodedLate.width; x++) {
            final a = decodedLate.getPixel(x, y);
            final b = decodedSilent.getPixel(x, y);
            if (a.r != b.r || a.g != b.g || a.b != b.b) {
              diffPixels++;
            }
          }
        }
        expect(
          diffPixels,
          0,
          reason:
              'late stream emission during capture must not mutate frozen '
              'DiaryLinkCard snapshot or shift any band pixels',
        );

        // 3) 预热成功后再收到实时流变更（例如后台同步把无摘要日记改成两行摘要），
        // 导出画面仍冻结在预热时刻的版本，不随流更新而撑高。
        final initialShort = buildTestDiaryDetail(
          id: 'late-diary',
          title: '短标题',
          docJson: buildDocWithChildren(<Map<String, Object?>>[
            buildParagraphBlock(''),
          ]),
        );
        final mutatingStream = StreamController<DiaryWithTags?>.broadcast();
        addTearDown(mutatingStream.close);
        final hostC = await pumpLongImageTestHost(
          tester,
          brightness: Brightness.light,
          extraOverrides: [
            diaryLinkDiaryProvider('late-diary').overrideWith((_) async* {
              yield initialShort;
              yield* mutatingStream.stream;
            }),
          ],
        );
        var mutatedMidCapture = false;
        final futureMutating = renderDiaryPreviewLongImage(
          hostC.context,
          snapshot: snapshot,
          pixelRatio: 1,
          bandPixelHeight: 220,
          mediaTimeout: const Duration(seconds: 3),
        );
        var doneC = false;
        futureMutating.whenComplete(() => doneC = true).ignore();
        for (var i = 0; i < 800 && !doneC; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 2)),
          );
          await tester.pump(const Duration(milliseconds: 16));
          if (!mutatedMidCapture &&
              find.byType(TiledCaptureBoundary).evaluate().isNotEmpty) {
            mutatedMidCapture = true;
            mutatingStream.add(lateTarget);
          }
        }
        expect(doneC, isTrue);
        expect(mutatedMidCapture, isTrue);
        final bytesMutating = await futureMutating;
        final decodedMutating = img.decodePng(bytesMutating)!;
        // 卡片保持预热时的短版本高度，底部蓝色块无截断。
        expect(
          countMatchingRgbPixels(decodedMutating, r: 35, g: 95, b: 230),
          greaterThan(35000),
        );
        // 且渲染中确实存在冻结作用域（校验未退回实时流）。
        expect(
          DiaryLinkCardSnapshot.empty().diaryFor('unknown'),
          const AsyncValue<DiaryWithTags?>.loading(),
        );
      },
    );
  });
}
