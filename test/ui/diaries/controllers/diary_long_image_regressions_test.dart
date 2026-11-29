import 'dart:async';
import 'dart:io';

import 'package:appflowy_editor/appflowy_editor.dart' as af;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:node_diary/app/theme/theme.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/database/diary_blocks/diary_blocks_schema.dart';
import 'package:node_diary/core/database/diary_blocks/diary_link_target.dart';
import 'package:node_diary/core/database/file_embed_codec.dart';
import 'package:node_diary/core/services/app_service.dart';
import 'package:node_diary/core/services/image_dimensions.dart';
import 'package:node_diary/core/services/settings_service.dart';
import 'package:node_diary/core/services/storage/storage_usage_models.dart';
import 'package:node_diary/core/services/video_poster_cache.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/app_surface/models/app_surface_settings.dart';
import 'package:node_diary/ui/app_surface/widgets/app_page_background.dart';
import 'package:node_diary/ui/diaries/controllers/diary_editor_controller.dart';
import 'package:node_diary/ui/diaries/controllers/diary_long_image_delivery.dart';
import 'package:node_diary/ui/diaries/controllers/diary_long_image_preparer.dart';
import 'package:node_diary/ui/diaries/controllers/diary_preview_export_controller.dart';
import 'package:node_diary/ui/diaries/controllers/diary_preview_long_image_renderer.dart';
import 'package:node_diary/ui/diaries/models/diary_mood_palette.dart';
import 'package:node_diary/ui/diaries/models/diary_preview_style/diary_preview_behavior.dart';
import 'package:node_diary/ui/diaries/models/diary_preview_style/diary_preview_style.dart';
import 'package:node_diary/ui/diaries/providers/diary_detail_provider.dart';
import 'package:node_diary/ui/diaries/providers/diary_link_providers.dart';
import 'package:node_diary/ui/diaries/viewmodels/diary_preview_resolved_style.dart';
import 'package:node_diary/ui/diaries/viewmodels/diary_preview_view_data.dart';
import 'package:node_diary/ui/diaries/widgets/diary_image_fallback.dart';
import 'package:node_diary/ui/diaries/widgets/diary_preview/diary_preview_header.dart';
import 'package:node_diary/ui/diaries/widgets/diary_preview/diary_preview_host.dart';
import 'package:node_diary/ui/diaries/widgets/diary_preview/diary_preview_surface.dart';
import 'package:node_diary/ui/diaries/widgets/diary_preview/diary_preview_view.dart';
import 'package:node_diary/ui/diaries/widgets/diary_video_player.dart';
import 'package:node_diary/ui/notebooks/providers/notebook_providers.dart';
import 'package:node_diary/ui/notebooks/viewmodels/notebook_view.dart';
import 'package:node_diary/ui/widgets/long_image/long_image_capture_scope.dart';
import 'package:node_diary/ui/widgets/long_image/long_image_policy.dart';
import 'package:node_diary/ui/widgets/long_image/offscreen_long_image_capture.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import 'diary_long_image_test_helpers.dart';

class _FakeVideoPosterCache extends VideoPosterCache {
  _FakeVideoPosterCache({required this.posterPath, required this.videoInfo});

  final String posterPath;
  final StorageVideoInfo videoInfo;
  final List<String> infoCalls = <String>[];
  final List<String> posterCalls = <String>[];

  @override
  bool get isSupported => true;

  @override
  StorageVideoInfo? peekInfo(String path) =>
      infoCalls.contains(path) ? videoInfo : null;

  @override
  Future<StorageVideoInfo?> infoOf(String path) async {
    infoCalls.add(path);
    return videoInfo;
  }

  @override
  Future<String?> posterOf(
    String path, {
    int maxSide = VideoPosterCache.listMaxSide,
    int? bytes,
    DateTime? modifiedAt,
  }) async {
    posterCalls.add(path);
    return posterPath;
  }
}

void main() {
  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    ImageDimensions.debugReset();
  });

  group('long image export regressions (#417)', () {
    testWidgets(
      'full-mode tall image starting immediately at band 0 paints top band '
      'without gray blank placeholder',
      (WidgetTester tester) async {
        final dir = Directory.systemTemp.createTempSync('diary_band0_tall_');
        addTearDown(() => dir.deleteSync(recursive: true));
        final tall = writeTallThreeZoneTestPng(dir, 'tall_top.png', 360, 1440);

        final detail = buildTestDiaryDetail(
          id: 'band0-tall',
          title: '',
          docJson: buildDocWithChildren(<Map<String, Object?>>[
            buildImageBlock(tall.path),
          ]),
        );
        final viewData = DiaryPreviewViewData.resolve(detail.diary);
        final controller = DiaryEditorController(
          document: diaryEditorDocument(detail.diary.content),
          selection: af.Selection.single(path: const <int>[0], startOffset: 0),
          readOnly: true,
        );
        addTearDown(controller.dispose);

        final host = await pumpLongImageTestHost(
          tester,
          brightness: Brightness.light,
        );
        final style = DiaryPreviewStyle.defaults.copyWith(
          cover: DiaryPreviewStyle.defaults.cover.copyWith(
            mode: DiaryPreviewCoverMode.hidden,
          ),
          title: DiaryPreviewStyle.defaults.title.copyWith(visible: false),
          meta: DiaryPreviewStyle.defaults.meta.copyWith(
            position: DiaryPreviewMetaPosition.end,
          ),
        );
        final resolved = DiaryPreviewResolvedStyle.resolve(
          style: style,
          appTheme: Theme.of(host.context),
          appSeed: testLongImageAppSeed,
          screenSize: const Size(380, 760),
          reduceMotion: false,
          moodPalette: DiaryMoodPalette.defaults,
        );

        final pngBytes = await driveLongImageFuture(
          tester,
          renderDiaryPreviewLongImage(
            host.context,
            snapshot: DiaryLongImageSnapshot(
              detail: detail,
              viewData: viewData,
              document: controller.document,
              resolved: resolved,
              behavior: DiaryPreviewBehavior.defaults.copyWith(
                longImageMode: DiaryPreviewLongImageMode.full,
              ),
              notebooks: const <NotebookView>[],
              background: resolved.background,
              logicalWidth: 380,
            ),
            pixelRatio: 1,
            bandPixelHeight: 240,
          ),
        );
        final decoded = img.decodePng(pngBytes)!;
        expect(decoded.height, greaterThan(1350));

        expect(
          countMatchingRgbPixels(
            decoded,
            r: 225,
            g: 30,
            b: 40,
            yStart: 30,
            yEnd: 230,
          ),
          greaterThan(50000),
          reason:
              'band 0 of band-0 full-mode tall image must not be blank gray',
        );
        final midStart = decoded.height ~/ 3;
        final midEnd = (decoded.height * 2) ~/ 3;
        expect(
          countMatchingRgbPixels(
            decoded,
            r: 30,
            g: 200,
            b: 65,
            yStart: midStart,
            yEnd: midEnd,
          ),
          greaterThan(40000),
        );
        expect(
          countMatchingRgbPixels(
            decoded,
            r: 35,
            g: 90,
            b: 230,
            yStart: midEnd,
            yEnd: decoded.height,
          ),
          greaterThan(40000),
        );
      },
    );

    testWidgets(
      'tall image as fillFrame cover stays top-aligned and high-res even when '
      'low-res ResizeImage is already warm in ImageCache',
      (WidgetTester tester) async {
        final dir = Directory.systemTemp.createTempSync('diary_tall_cover_');
        addTearDown(() => dir.deleteSync(recursive: true));
        final tallCover = writeTallThreeZoneTestPng(
          dir,
          'tall_cover.png',
          240,
          1440,
        );

        final detail = buildTestDiaryDetail(
          id: 'tall-cover-diary',
          title: '长图头图测试',
          cover: tallCover.path,
          docJson: buildDocWithChildren(<Map<String, Object?>>[
            buildParagraphBlock('正文'),
          ]),
        );
        final viewData = DiaryPreviewViewData.resolve(detail.diary);
        final controller = DiaryEditorController(
          document: diaryEditorDocument(detail.diary.content),
          selection: af.Selection.single(path: const <int>[0], startOffset: 0),
          readOnly: true,
        );
        addTearDown(controller.dispose);

        final host = await pumpLongImageTestHost(
          tester,
          brightness: Brightness.light,
        );
        final style = DiaryPreviewStyle.defaults.copyWith(
          cover: DiaryPreviewStyle.defaults.cover.copyWith(
            mode: DiaryPreviewCoverMode.banner,
            fit: DiaryPreviewCoverFit.cover,
          ),
        );
        final resolved = DiaryPreviewResolvedStyle.resolve(
          style: style,
          appTheme: Theme.of(host.context),
          appSeed: testLongImageAppSeed,
          screenSize: const Size(380, 760),
          reduceMotion: false,
          moodPalette: DiaryMoodPalette.defaults,
        );

        final lowResCached = ResizeImage(
          FileImage(tallCover),
          width: 380,
          height: resolved.coverHeight.round(),
          policy: ResizeImagePolicy.fit,
        );
        await tester.runAsync(() => precacheImage(lowResCached, host.context));
        addTearDown(() => PaintingBinding.instance.imageCache.clear());

        final pngBytes = await driveLongImageFuture(
          tester,
          renderDiaryPreviewLongImage(
            host.context,
            snapshot: DiaryLongImageSnapshot(
              detail: detail,
              viewData: viewData,
              document: controller.document,
              resolved: resolved,
              behavior: DiaryPreviewBehavior.defaults,
              notebooks: const <NotebookView>[],
              background: resolved.background,
              logicalWidth: 380,
            ),
            pixelRatio: 1,
            bandPixelHeight: 400,
          ),
        );
        final decoded = img.decodePng(pngBytes)!;
        final coverEnd = resolved.coverHeight.round();
        expect(
          countMatchingRgbPixels(
            decoded,
            r: 225,
            g: 30,
            b: 40,
            yStart: 0,
            yEnd: coverEnd,
          ),
          greaterThan(50000),
          reason: 'long cover must align to top red zone',
        );
        expect(
          countMatchingRgbPixels(
            decoded,
            r: 30,
            g: 200,
            b: 65,
            yStart: 0,
            yEnd: coverEnd,
          ),
          0,
          reason: 'long cover must not center-crop into middle green zone',
        );

        ImageDimensions.debugReset();
        await tester.pumpWidget(
          MaterialApp(
            theme: resolved.theme,
            home: Scaffold(
              body: SizedBox(
                width: 380,
                height: resolved.coverHeight,
                child: DiaryPreviewStaticCover(
                  source: tallCover.path,
                  resolved: resolved,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final imageWidget = tester.widget<Image>(find.byType(Image));
        expect(imageWidget.alignment, Alignment.topCenter);
        expect(
          imageWidget.image,
          equals(boundedImageProvider(FileImage(tallCover), width: 380)),
        );
      },
    );

    testWidgets(
      'tinted deferred image scrim blends tint once over imageBaseColor without double scrim',
      (WidgetTester tester) async {
        const under = Color(0xFF205080);
        const neutralScrim = Color(0x80FFFFFF);
        final estimatedWithNeutral = Color.alphaBlend(neutralScrim, under);

        final theme = buildSeededAppTheme(
          testLongImageAppSeed,
          Brightness.light,
        );
        final style = DiaryPreviewStyle.defaults.copyWith(
          page: DiaryPreviewStyle.defaults.page.copyWith(
            paper: DiaryPreviewPaper.theme,
            colorSeed: DiaryPreviewColorSeed.custom,
            seedColor: () => 0xFF8B2E2E,
            tintScrim: true,
          ),
        );
        final resolved = DiaryPreviewResolvedStyle.resolve(
          style: style,
          appTheme: theme,
          appSeed: testLongImageAppSeed,
          screenSize: const Size(380, 760),
          reduceMotion: false,
          moodPalette: DiaryMoodPalette.defaults,
        );
        expect(resolved.scrimTint, isNotNull);
        final expectedSingleBlend = Color.alphaBlend(
          resolved.scrimTint!.withValues(alpha: neutralScrim.a),
          under,
        );
        final wrongDoubleBlend = Color.alphaBlend(
          resolved.scrimTint!.withValues(alpha: neutralScrim.a),
          estimatedWithNeutral,
        );
        expect(expectedSingleBlend, isNot(equals(wrongDoubleBlend)));

        late BuildContext explicitCtx;
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: AppPageBackdropScope(
              backdrop: AppPageBackdrop(
                area: AppBackgroundArea.preview,
                hasBackground: true,
                hasImage: true,
                pageColor: neutralScrim,
                solidBarColor: theme.colorScheme.surface,
                estimatedColor: estimatedWithNeutral,
                imageBaseColor: under,
                deferredScrim: neutralScrim,
              ),
              child: Builder(
                builder: (BuildContext context) {
                  explicitCtx = context;
                  return const SizedBox.shrink();
                },
              ),
            ),
          ),
        );
        final resolvedColor = diaryPreviewLongImageBackground(
          explicitCtx,
          resolved,
        );
        expect(resolvedColor, expectedSingleBlend);
        expect(resolvedColor, isNot(equals(wrongDoubleBlend)));

        late BuildContext fallbackCtx;
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: AppPageBackdropScope(
              backdrop: AppPageBackdrop(
                area: AppBackgroundArea.preview,
                hasBackground: true,
                hasImage: true,
                pageColor: neutralScrim,
                solidBarColor: theme.colorScheme.surface,
                estimatedColor: estimatedWithNeutral,
                deferredScrim: neutralScrim,
              ),
              child: Builder(
                builder: (BuildContext context) {
                  fallbackCtx = context;
                  return const SizedBox.shrink();
                },
              ),
            ),
          ),
        );
        final fallbackColor = diaryPreviewLongImageBackground(
          fallbackCtx,
          resolved,
        );
        expect((fallbackColor.r - expectedSingleBlend.r).abs(), lessThan(0.01));
        expect((fallbackColor.g - expectedSingleBlend.g).abs(), lessThan(0.01));
        expect((fallbackColor.b - expectedSingleBlend.b).abs(), lessThan(0.01));
      },
    );

    testWidgets(
      'embedded dual-pane DiaryPreviewView inherits diaries area background color',
      (WidgetTester tester) async {
        const diariesSolid = Color(0xFFE6F4EA);
        final theme = buildSeededAppTheme(
          testLongImageAppSeed,
          Brightness.light,
        );
        final detail = buildTestDiaryDetail(
          id: 'dual-pane-diary',
          title: '双栏背景测试',
          docJson: buildDocWithChildren(<Map<String, Object?>>[
            buildParagraphBlock('宽窗口双栏右侧预览应继承日记页自定义背景色。'),
          ]),
        );

        SharedPreferences.setMockInitialValues(<String, Object>{});
        final settings = await SettingsService.create();
        late BuildContext outsideHostScopeCtx;
        final resolved = DiaryPreviewResolvedStyle.resolve(
          style: DiaryPreviewStyle.defaults,
          appTheme: theme,
          appSeed: testLongImageAppSeed,
          screenSize: const Size(640, 760),
          reduceMotion: false,
          moodPalette: DiaryMoodPalette.defaults,
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: AppPageBackdropScope(
              backdrop: AppPageBackdrop(
                area: AppBackgroundArea.diaries,
                hasBackground: true,
                hasImage: false,
                pageColor: Colors.transparent,
                solidBarColor: diariesSolid,
                estimatedColor: diariesSolid,
              ),
              child: Builder(
                builder: (BuildContext context) {
                  outsideHostScopeCtx = context;
                  return const SizedBox.shrink();
                },
              ),
            ),
          ),
        );
        expect(
          diaryPreviewLongImageBackground(outsideHostScopeCtx, resolved),
          resolved.background,
        );
        expect(
          diaryPreviewLongImageBackground(
            outsideHostScopeCtx,
            resolved,
            embedded: true,
          ),
          diariesSolid,
        );

        final host = DiaryPreviewHost(onDeleted: (_) {}, onVanished: () {});
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              settingsServiceProvider.overrideWith((ref) async => settings),
              diaryDetailProvider(
                detail.diary.diaryId,
              ).overrideWith((ref) async => detail),
              diaryNotebooksProvider(
                detail.diary.diaryId,
              ).overrideWith((ref) async => const <NotebookView>[]),
            ],
            child: MaterialApp(
              theme: theme,
              locale: const Locale('zh'),
              localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
                ...AppLocalizations.localizationsDelegates,
                af.AppFlowyEditorLocalizations.delegate,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              home: AppPageBackground.preview(
                area: AppBackgroundArea.diaries,
                background: const AppBackground(
                  kind: AppBackgroundKind.color,
                  colorLight: 0xFFE6F4EA,
                ),
                child: DiaryPreviewView(
                  diaryId: detail.diary.diaryId,
                  initialDetail: detail,
                  host: host,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final viewContext = tester.element(find.byType(DiaryPreviewView));
        expect(
          diaryPreviewLongImageBackground(
            viewContext,
            resolved,
            embedded: true,
          ),
          diariesSolid,
        );
      },
    );

    testWidgets(
      'prewarms async DiaryLinkCard providers (diary & notebook) before layout '
      'and disposes autoDispose subscriptions cleanly',
      (WidgetTester tester) async {
        final linkedDiary = buildTestDiaryDetail(
          id: 'linked-target-1',
          title: '被链接的远方日记',
          docJson: buildDocWithChildren(<Map<String, Object?>>[
            buildParagraphBlock(
              '这是一段两行长度的摘要文字，用来撑高日记链接卡片的真实布局高度，确保离屏导出不会先截到单行占位态。',
            ),
          ]),
        );
        final notebookCreated = DateTime(2026, 11, 1);
        final notebook = NotebookView(
          NotebookRow(
            id: 42,
            notebookId: 'nb-1',
            name: '旅行手账',
            kind: NotebookKind.manual.name,
            visibility: NotebookVisibility.normal.name,
            payload: NotebookPayload.defaults.encode(),
            isPinned: false,
            isClosed: false,
            sortOrder: 0,
            createdAt: notebookCreated,
            updatedAt: notebookCreated,
          ),
        );

        final diaryLinkCompleter = Completer<DiaryWithTags?>();
        final notebooksCompleter = Completer<List<NotebookView>>();
        final countsCompleter = Completer<Map<String, int>>();
        var diaryLinkDisposed = false;

        final host = await pumpLongImageTestHost(
          tester,
          brightness: Brightness.light,
          extraOverrides: <dynamic>[
            diaryLinkDiaryProvider('linked-target-1').overrideWith((ref) {
              ref.onDispose(() => diaryLinkDisposed = true);
              return Stream<DiaryWithTags?>.fromFuture(
                diaryLinkCompleter.future,
              );
            }),
            notebooksProvider.overrideWith(
              (ref) => Stream<List<NotebookView>>.fromFuture(
                notebooksCompleter.future,
              ),
            ),
            notebookEntryCountsProvider.overrideWith(
              (ref) =>
                  Stream<Map<String, int>>.fromFuture(countsCompleter.future),
            ),
          ],
        );

        final docJson = buildDocWithChildren(<Map<String, Object?>>[
          buildParagraphBlock('正文顶部段落。'),
          buildLinkCardBlock(
            const DiaryLinkTarget.diary('linked-target-1'),
            '旧快照标题',
          ),
          buildLinkCardBlock(const DiaryLinkTarget.notebook('nb-1'), '旧日记本快照'),
          buildParagraphBlock('正文底部落款。'),
        ]);
        final detail = buildTestDiaryDetail(
          id: 'has-links',
          title: '含链接卡片的日记',
          docJson: docJson,
        );
        final viewData = DiaryPreviewViewData.resolve(detail.diary);
        final controller = DiaryEditorController(
          document: diaryEditorDocument(detail.diary.content),
          selection: af.Selection.single(path: const <int>[0], startOffset: 0),
          readOnly: true,
        );
        addTearDown(controller.dispose);

        final resolved = DiaryPreviewResolvedStyle.resolve(
          style: DiaryPreviewStyle.defaults.copyWith(
            cover: DiaryPreviewStyle.defaults.cover.copyWith(
              mode: DiaryPreviewCoverMode.hidden,
            ),
          ),
          appTheme: Theme.of(host.context),
          appSeed: testLongImageAppSeed,
          screenSize: const Size(380, 760),
          reduceMotion: false,
          moodPalette: DiaryMoodPalette.defaults,
        );

        final exportFuture = renderDiaryPreviewLongImage(
          host.context,
          snapshot: DiaryLongImageSnapshot(
            detail: detail,
            viewData: viewData,
            document: controller.document,
            resolved: resolved,
            behavior: DiaryPreviewBehavior.defaults,
            notebooks: const <NotebookView>[],
            background: resolved.background,
            logicalWidth: 380,
          ),
          pixelRatio: 1,
          bandPixelHeight: 160,
        );
        var completedEarly = false;
        exportFuture.whenComplete(() => completedEarly = true).ignore();
        await tester.pump(const Duration(milliseconds: 32));
        expect(completedEarly, isFalse);

        diaryLinkCompleter.complete(linkedDiary);
        notebooksCompleter.complete(<NotebookView>[notebook]);
        countsCompleter.complete(<String, int>{'nb-1': 7});
        final asyncBytes = await driveLongImageFuture(tester, exportFuture);

        await tester.pump();
        expect(diaryLinkDisposed, isTrue);

        final warmHost = await pumpLongImageTestHost(
          tester,
          brightness: Brightness.light,
          extraOverrides: <dynamic>[
            diaryLinkDiaryProvider(
              'linked-target-1',
            ).overrideWith((ref) => Stream<DiaryWithTags?>.value(linkedDiary)),
            notebooksProvider.overrideWith(
              (ref) =>
                  Stream<List<NotebookView>>.value(<NotebookView>[notebook]),
            ),
            notebookEntryCountsProvider.overrideWith(
              (ref) => Stream<Map<String, int>>.value(<String, int>{'nb-1': 7}),
            ),
          ],
        );
        final warmBytes = await driveLongImageFuture(
          tester,
          renderDiaryPreviewLongImage(
            warmHost.context,
            snapshot: DiaryLongImageSnapshot(
              detail: detail,
              viewData: viewData,
              document: controller.document,
              resolved: resolved,
              behavior: DiaryPreviewBehavior.defaults,
              notebooks: const <NotebookView>[],
              background: resolved.background,
              logicalWidth: 380,
            ),
            pixelRatio: 1,
            bandPixelHeight: 160,
          ),
        );
        final asyncImg = img.decodePng(asyncBytes)!;
        final warmImg = img.decodePng(warmBytes)!;
        expect(
          (asyncImg.width, asyncImg.height),
          (warmImg.width, warmImg.height),
        );
        var diffs = 0;
        for (var y = 0; y < warmImg.height; y++) {
          for (var x = 0; x < warmImg.width; x++) {
            final a = asyncImg.getPixel(x, y);
            final b = warmImg.getPixel(x, y);
            if (a.r != b.r || a.g != b.g || a.b != b.b) {
              diffs++;
            }
          }
        }
        expect(diffs, 0);
      },
    );

    testWidgets(
      'DiaryImageFallback tracks async desktop HEIF detection on LongImageCaptureController',
      (WidgetTester tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.linux;
        final capture = LongImageCaptureController();
        addTearDown(capture.dispose);
        final dir = Directory.systemTemp.createTempSync('diary_heif_track_');
        addTearDown(() => dir.deleteSync(recursive: true));
        final heicFile = writeFakeHeicTestFile(dir, 'photo.heic');

        await tester.pumpWidget(
          MaterialApp(
            locale: const Locale('zh'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: LongImageCaptureScope(
                controller: capture,
                child: DiaryImageFallback(source: heicFile.path),
              ),
            ),
          ),
        );
        final waited = await driveLongImageFuture(
          tester,
          capture.waitForPendingTasks(timeout: const Duration(seconds: 5)),
        );
        expect(waited, isTrue);
        await tester.pumpAndSettle();
        expect(find.byType(TextButton), findsOneWidget);
        debugDefaultTargetPlatformOverride = null;
      },
    );

    testWidgets(
      'broken/HEIF thumbnails and truncated-pixel body images lock document '
      'height so subsequent bands never shift or clip',
      (WidgetTester tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.linux;
        final dir = Directory.systemTemp.createTempSync('diary_height_lock_');
        addTearDown(() => dir.deleteSync(recursive: true));
        final heicThumb = writeFakeHeicTestFile(dir, 'thumb.heic');
        final missingThumb = p.join(dir.path, 'missing_thumb.png');
        // 合法 IHDR（240×320），但 IDAT 损坏：头探测成功、分带解码失败。
        final truncatedBody = writeTruncatedPixelTestPng(
          dir,
          'truncated_body.png',
          240,
          320,
        );
        final tailBlue = writeSolidTestPng(
          dir,
          'tail_blue.png',
          240,
          160,
          30,
          100,
          235,
        );

        final docJson = buildDocWithChildren(<Map<String, Object?>>[
          for (var i = 0; i < 6; i++)
            buildParagraphBlock('前置段落 $i：把后续损坏小图与截断大图推入较后条带。'),
          buildImageBlock(heicThumb.path, thumbnail: true),
          buildImageBlock(missingThumb, thumbnail: true),
          buildImageBlock(truncatedBody.path),
          buildImageBlock(tailBlue.path),
          buildParagraphBlock('末段：必须与单带整图完全对齐且无截断。'),
        ]);
        final detail = buildTestDiaryDetail(
          id: 'height-lock-diary',
          title: '分带坏图高度锁定测试',
          docJson: docJson,
        );
        final viewData = DiaryPreviewViewData.resolve(detail.diary);
        final controller = DiaryEditorController(
          document: diaryEditorDocument(detail.diary.content),
          selection: af.Selection.single(path: const <int>[0], startOffset: 0),
          readOnly: true,
        );
        addTearDown(controller.dispose);

        final host = await pumpLongImageTestHost(
          tester,
          brightness: Brightness.light,
        );
        final resolved = DiaryPreviewResolvedStyle.resolve(
          style: DiaryPreviewStyle.defaults.copyWith(
            cover: DiaryPreviewStyle.defaults.cover.copyWith(
              mode: DiaryPreviewCoverMode.hidden,
            ),
          ),
          appTheme: Theme.of(host.context),
          appSeed: testLongImageAppSeed,
          screenSize: const Size(380, 760),
          reduceMotion: false,
          moodPalette: DiaryMoodPalette.defaults,
        );
        final snapshot = DiaryLongImageSnapshot(
          detail: detail,
          viewData: viewData,
          document: controller.document,
          resolved: resolved,
          behavior: DiaryPreviewBehavior.defaults,
          notebooks: const <NotebookView>[],
          background: resolved.background,
          logicalWidth: 380,
        );

        // 单带参考与 180px 窄多带逐像素对比：若中途发生任何高度跳变，底部蓝图与
        // 后续条带会产生大面积错位与截断。
        final singleBytes = await driveLongImageFuture(
          tester,
          renderDiaryPreviewLongImage(
            host.context,
            snapshot: snapshot,
            pixelRatio: 1,
            bandPixelHeight: 8000,
          ),
        );
        final multiBytes = await driveLongImageFuture(
          tester,
          renderDiaryPreviewLongImage(
            host.context,
            snapshot: snapshot,
            pixelRatio: 1,
            bandPixelHeight: 180,
          ),
        );
        final singleImg = img.decodePng(singleBytes)!;
        final multiImg = img.decodePng(multiBytes)!;
        expect(
          (multiImg.width, multiImg.height),
          (singleImg.width, singleImg.height),
        );
        // 尾部蓝图必须完整绘制且上下边界与单带完全一致（0px 垂直位移），
        // 全图无任何大色差区域（仅允许极少量圆角抗锯齿舍入）。
        (int, int) blueVerticalBounds(img.Image image) {
          var minY = image.height;
          var maxY = -1;
          for (var y = 0; y < image.height; y++) {
            for (var x = 0; x < image.width; x++) {
              final px = image.getPixel(x, y);
              if ((px.r.toInt() - 30).abs() <= 22 &&
                  (px.g.toInt() - 100).abs() <= 22 &&
                  (px.b.toInt() - 235).abs() <= 22) {
                if (y < minY) minY = y;
                if (y > maxY) maxY = y;
              }
            }
          }
          return (minY, maxY);
        }

        expect(
          countMatchingRgbPixels(multiImg, r: 30, g: 100, b: 235),
          greaterThan(25000),
          reason: 'bottom blue image after broken media must not be clipped',
        );
        expect(
          blueVerticalBounds(multiImg),
          blueVerticalBounds(singleImg),
          reason: 'tail image Y bounds must match single-band with 0px shift',
        );
        var largeDiffs = 0;
        for (var y = 0; y < singleImg.height; y++) {
          for (var x = 0; x < singleImg.width; x++) {
            final a = singleImg.getPixel(x, y);
            final b = multiImg.getPixel(x, y);
            final dr = (a.r.toInt() - b.r.toInt()).abs();
            final dg = (a.g.toInt() - b.g.toInt()).abs();
            final db = (a.b.toInt() - b.b.toInt()).abs();
            if (dr > 12 || dg > 12 || db > 12) {
              largeDiffs++;
            }
          }
        }
        expect(
          largeDiffs,
          0,
          reason:
              'broken thumbnails and truncated body images must not shift bands',
        );
        debugDefaultTargetPlatformOverride = null;
      },
    );

    testWidgets(
      'renderDiaryPreviewLongImage forwards custom videoPosters to both prewarm '
      'and rendered DiaryVideoPlayer subtree',
      (WidgetTester tester) async {
        final dir = Directory.systemTemp.createTempSync('diary_video_poster_');
        addTearDown(() => dir.deleteSync(recursive: true));
        final fakeVideo = File(p.join(dir.path, 'clip.mp4'))
          ..writeAsBytesSync(<int>[0, 1, 2, 3]);
        final posterFile = writeSolidTestPng(
          dir,
          'poster.png',
          320,
          180,
          230,
          140,
          20,
        );
        final fakePosters = _FakeVideoPosterCache(
          posterPath: posterFile.path,
          videoInfo: const StorageVideoInfo(
            width: 320,
            height: 180,
            durationMs: 4000,
            bitrate: 1000,
          ),
        );

        final docJson = buildDocWithChildren(<Map<String, Object?>>[
          buildParagraphBlock('视频前后正文'),
          <String, Object?>{
            'type': kDiaryBlockVideo,
            'data': <String, Object?>{
              'path': fakeVideo.path,
              'name': 'clip.mp4',
              'sizeBytes': 4,
            },
          },
        ]);
        final detail = buildTestDiaryDetail(
          id: 'video-poster-diary',
          title: '视频封面缓存透传测试',
          docJson: docJson,
        );
        final viewData = DiaryPreviewViewData.resolve(detail.diary);
        final controller = DiaryEditorController(
          document: diaryEditorDocument(detail.diary.content),
          selection: af.Selection.single(path: const <int>[0], startOffset: 0),
          readOnly: true,
        );
        addTearDown(controller.dispose);

        final host = await pumpLongImageTestHost(
          tester,
          brightness: Brightness.light,
          logicalSize: const Size(480, 760),
        );
        final resolved = DiaryPreviewResolvedStyle.resolve(
          style: DiaryPreviewStyle.defaults.copyWith(
            cover: DiaryPreviewStyle.defaults.cover.copyWith(
              mode: DiaryPreviewCoverMode.hidden,
            ),
          ),
          appTheme: Theme.of(host.context),
          appSeed: testLongImageAppSeed,
          screenSize: const Size(480, 760),
          reduceMotion: false,
          moodPalette: DiaryMoodPalette.defaults,
        );

        final bytes = await driveLongImageFuture(
          tester,
          renderDiaryPreviewLongImage(
            host.context,
            snapshot: DiaryLongImageSnapshot(
              detail: detail,
              viewData: viewData,
              document: controller.document,
              resolved: resolved,
              behavior: DiaryPreviewBehavior.defaults,
              notebooks: const <NotebookView>[],
              background: resolved.background,
              logicalWidth: 480,
            ),
            pixelRatio: 1,
            bandPixelHeight: 240,
            videoPosters: fakePosters,
          ),
        );
        final decoded = img.decodePng(bytes)!;
        // 预热（infoOf）与离屏渲染（posterOf）均命中注入的同一 VideoPosterCache 实例。
        expect(fakePosters.infoCalls, contains(fakeVideo.path));
        expect(fakePosters.posterCalls, contains(fakeVideo.path));
        // 注入的橙色视频封面帧实际绘制进了长图。
        expect(
          countMatchingRgbPixels(decoded, r: 230, g: 140, b: 20),
          greaterThan(15000),
          reason: 'video poster from injected VideoPosterCache must paint',
        );
      },
    );

    testWidgets(
      'DiaryPreviewExportController does not deliver long image after host '
      'context unmounts mid-render',
      (WidgetTester tester) async {
        final renderCompleter = Completer<Uint8List>();
        final gallery = FakeImageGallery();
        final hints = <String>[];
        final detail = buildTestDiaryDetail(
          id: 'unmount-during-export',
          title: '中途退出测试',
          docJson: buildDocWithChildren(<Map<String, Object?>>[
            buildParagraphBlock('正文'),
          ]),
        );
        final viewData = DiaryPreviewViewData.resolve(detail.diary);
        final doc = diaryEditorDocument(detail.diary.content);
        final host = await pumpLongImageTestHost(
          tester,
          brightness: Brightness.light,
        );
        final resolved = DiaryPreviewResolvedStyle.resolve(
          style: DiaryPreviewStyle.defaults,
          appTheme: Theme.of(host.context),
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

        final export = DiaryPreviewExportController(
          readLongImageSnapshot: () => snapshot,
          onHint: hints.add,
          longImageDelivery: DiaryLongImageDelivery(images: gallery),
          longImageRenderer:
              (
                BuildContext context, {
                required DiaryLongImageSnapshot snapshot,
              }) => renderCompleter.future,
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

        // 渲染尚未返回时卸载宿主页面，再让渲染器返回有效 PNG 字节。
        await tester.pumpWidget(const SizedBox.shrink());
        renderCompleter.complete(
          Uint8List.fromList(<int>[137, 80, 78, 71, 13, 10, 26, 10]),
        );
        await driveLongImageFuture(tester, future);

        // 绝不在页面已退出后写入相册或给出提示。
        expect(gallery.saved, isEmpty);
        expect(hints, isEmpty);
        expect(export.busy, isFalse);
      },
    );

    testWidgets(
      'DiaryVideoPlayer in offscreen capture locks aspect ratio and skips '
      'mid-band infoOf resize even when info cache misses',
      (WidgetTester tester) async {
        final dir = Directory.systemTemp.createTempSync('diary_video_lock_');
        addTearDown(() => dir.deleteSync(recursive: true));
        final fakeVideo = File(p.join(dir.path, 'portrait.mp4'))
          ..writeAsBytesSync(<int>[0, 1, 2, 3]);
        final posterFile = writeSolidTestPng(
          dir,
          'poster_green.png',
          240,
          135,
          35,
          195,
          65,
        );
        // 模拟预热未命中（peekInfo 为 null），若分带激活时误调用 infoOf，则会把
        // 16:9 改成 1:2 竖屏从而撑高后续条带。
        final fakePosters = _FakeVideoPosterCache(
          posterPath: posterFile.path,
          videoInfo: const StorageVideoInfo(
            width: 180,
            height: 360,
            durationMs: 5000,
            bitrate: 1000,
          ),
        );
        final host = await pumpLongImageTestHost(
          tester,
          brightness: Brightness.light,
          logicalSize: const Size(480, 760),
        );

        final bytes = await driveLongImageFuture(
          tester,
          captureOffscreenLongImage(
            context: host.context,
            logicalWidth: 480,
            pixelRatio: 1,
            background: const Color(0xFFFFFFFF),
            bandPixelHeight: 200,
            builder: (_) => Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                const SizedBox(height: 220),
                DiaryVideoPlayer(
                  video: DiaryFileAttachment(
                    path: fakeVideo.path,
                    name: 'portrait.mp4',
                    sizeBytes: 4,
                  ),
                  posters: fakePosters,
                ),
                const SizedBox(
                  height: 120,
                  child: ColoredBox(color: Color(0xFF1565C0)),
                ),
              ],
            ),
          ),
        );
        final decoded = img.decodePng(bytes)!;
        // 分带激活时只取 posterOf，绝不再调 infoOf 改变已锁定的卡片高度。
        expect(fakePosters.infoCalls, isEmpty);
        expect(fakePosters.posterCalls, <String>[fakeVideo.path]);
        expect(
          countMatchingRgbPixels(decoded, r: 35, g: 195, b: 65),
          greaterThan(10000),
        );
        // 视频下方的蓝色色块完整保留、不被改高截断。
        expect(
          countMatchingRgbPixels(decoded, r: 0x15, g: 0x65, b: 0xC0),
          greaterThan(30000),
        );
      },
    );

    test('prewarmDiaryLongImageLinks closes already-opened subscriptions if '
        'container throws mid-prewarm', () async {
      final diaryCompleter = Completer<DiaryWithTags?>();
      var diaryDisposed = false;
      final container = ProviderContainer(
        overrides: [
          diaryLinkDiaryProvider('d-throw').overrideWith((ref) {
            ref.onDispose(() => diaryDisposed = true);
            return Stream<DiaryWithTags?>.fromFuture(diaryCompleter.future);
          }),
        ],
      );

      final doc = diaryEditorDocument(
        buildTestDiaryDetail(
          id: 'throw-mid',
          title: '异常回收',
          docJson: buildDocWithChildren(<Map<String, Object?>>[
            buildLinkCardBlock(const DiaryLinkTarget.diary('d-throw'), 'A'),
            buildLinkCardBlock(const DiaryLinkTarget.notebook('nb-x'), 'B'),
          ]),
        ).diary.content,
      );

      // 先发起预热，在第一个 await 期间释放 container，使后续 container.listen 抛错。
      final prewarmFuture = prewarmDiaryLongImageLinks(
        container: container,
        document: doc,
      );
      await Future<void>.delayed(Duration.zero);
      diaryCompleter.complete(null);
      container.dispose();

      await expectLater(prewarmFuture, throwsA(isA<StateError>()));
      expect(diaryDisposed, isTrue);
    });
  });
}
