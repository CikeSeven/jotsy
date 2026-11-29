import 'dart:io';

import 'package:appflowy_editor/appflowy_editor.dart' as af;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:node_diary/core/database/diary_blocks/diary_blocks_schema.dart';
import 'package:node_diary/core/services/desktop_save_service.dart';
import 'package:node_diary/core/services/image_dimensions.dart';
import 'package:node_diary/ui/app_surface/models/app_surface_settings.dart';
import 'package:node_diary/ui/diaries/controllers/diary_editor_controller.dart';
import 'package:node_diary/ui/diaries/controllers/diary_long_image_delivery.dart';
import 'package:node_diary/ui/diaries/controllers/diary_long_image_preparer.dart';
import 'package:node_diary/ui/diaries/controllers/diary_preview_export_controller.dart';
import 'package:node_diary/ui/diaries/controllers/diary_preview_long_image_renderer.dart';
import 'package:node_diary/ui/diaries/controllers/diary_toggle_state.dart';
import 'package:node_diary/ui/diaries/models/diary_mood_palette.dart';
import 'package:node_diary/ui/diaries/models/diary_preview_style/diary_preview_behavior.dart';
import 'package:node_diary/ui/diaries/models/diary_preview_style/diary_preview_style.dart';
import 'package:node_diary/ui/diaries/viewmodels/diary_preview_resolved_style.dart';
import 'package:node_diary/ui/diaries/viewmodels/diary_preview_view_data.dart';
import 'package:node_diary/ui/diaries/widgets/diary_preview/diary_preview_surface.dart';
import 'package:node_diary/ui/notebooks/viewmodels/notebook_view.dart';
import 'package:path/path.dart' as p;

import 'diary_long_image_test_helpers.dart';

void main() {
  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    ImageDimensions.debugReset();
  });

  group('renderDiaryPreviewLongImage visual consistency & media', () {
    testWidgets(
      'renders real cover, body image, 3-up thumbnails, broken fallback, and '
      'long image (fold vs full) without blank placeholders or misplacement',
      (WidgetTester tester) async {
        final dir = Directory.systemTemp.createTempSync('diary_long_img_test_');
        addTearDown(() => dir.deleteSync(recursive: true));

        final coverFile = writeSolidTestPng(
          dir,
          'cover.png',
          400,
          240,
          235,
          115,
          25,
        );
        final bodyImg = writeSolidTestPng(
          dir,
          'body.png',
          240,
          160,
          225,
          35,
          45,
        );
        final thumbRed = writeSolidTestPng(
          dir,
          't_red.png',
          160,
          160,
          220,
          40,
          40,
        );
        final thumbGreen = writeSolidTestPng(
          dir,
          't_green.png',
          160,
          160,
          35,
          190,
          55,
        );
        final thumbBlue = writeSolidTestPng(
          dir,
          't_blue.png',
          160,
          160,
          35,
          95,
          225,
        );
        final tallLongImg = writeTallTwoToneTestPng(dir, 'tall.png', 120, 600);
        final missingPath = p.join(dir.path, 'does_not_exist.png');

        final docJson = buildDocWithChildren(<Map<String, Object?>>[
          buildParagraphBlock('第一段：测试正文开头的长图渲染，包含多种图片排版。'),
          buildImageBlock(bodyImg.path),
          buildParagraphBlock('第二段：下面是一排三张小图（红、绿、蓝并排）。'),
          buildImageBlock(thumbRed.path, thumbnail: true),
          buildImageBlock(thumbGreen.path, thumbnail: true),
          buildImageBlock(thumbBlue.path, thumbnail: true),
          buildParagraphBlock('第三段：下面是一张缺失损坏图片，后面跟着竖向长图。'),
          buildImageBlock(missingPath),
          buildImageBlock(tallLongImg.path),
          buildParagraphBlock('尾段：长图底部的完整落款文字。'),
        ]);
        final detail = buildTestDiaryDetail(
          id: 'media-diary',
          title: '山海游记',
          docJson: docJson,
          cover: coverFile.path,
          metadata: '{"context":{"location":"青岛","weather":"晴"}}',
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
        final theme = Theme.of(host.context);
        final style = DiaryPreviewStyle.defaults.copyWith(
          page: DiaryPreviewStyle.defaults.page.copyWith(
            paper: DiaryPreviewPaper.warm,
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

        Future<img.Image> captureWithMode(
          DiaryPreviewLongImageMode mode,
        ) async {
          final snapshot = DiaryLongImageSnapshot(
            detail: detail,
            viewData: viewData,
            document: controller.document,
            resolved: resolved,
            behavior: DiaryPreviewBehavior.defaults.copyWith(
              longImageMode: mode,
            ),
            notebooks: const <NotebookView>[],
            background: diaryPreviewLongImageBackground(host.context, resolved),
            logicalWidth: 380,
          );
          final pngBytes = await driveLongImageFuture(
            tester,
            renderDiaryPreviewLongImage(
              host.context,
              snapshot: snapshot,
              pixelRatio: 1.5,
              bandPixelHeight: 256,
            ),
          );
          return img.decodePng(pngBytes)!;
        }

        final folded = await captureWithMode(DiaryPreviewLongImageMode.fold);
        final full = await captureWithMode(DiaryPreviewLongImageMode.full);

        expect(folded.width, (380 * 1.5).ceil());
        expect(full.width, folded.width);
        expect(full.height, greaterThan(folded.height + 200));

        expect(
          countMatchingRgbPixels(
            folded,
            r: 235,
            g: 115,
            b: 25,
            yStart: 0,
            yEnd: 400,
          ),
          greaterThan(10000),
          reason: 'cover image should be rendered at top',
        );
        expect(
          countMatchingRgbPixels(folded, r: 0xFB, g: 0xF7, b: 0xEE, tol: 4),
          greaterThan(50000),
          reason: 'warm paper background should match preview style',
        );
        expect(
          countMatchingRgbPixels(folded, r: 225, g: 35, b: 45),
          greaterThan(8000),
          reason: 'body image should be decoded and painted',
        );
        expect(
          countMatchingRgbPixels(folded, r: 35, g: 190, b: 55),
          greaterThan(3000),
          reason: 'middle green thumbnail should be painted',
        );
        expect(
          countMatchingRgbPixels(folded, r: 35, g: 95, b: 225),
          greaterThan(3000),
          reason: 'right blue thumbnail should be painted',
        );
        expect(
          countMatchingRgbPixels(full, r: 210, g: 35, b: 180),
          greaterThan(10000),
          reason: 'top half of expanded long image should be painted',
        );
        expect(
          countMatchingRgbPixels(full, r: 20, g: 210, b: 120),
          greaterThan(10000),
          reason: 'bottom half of expanded long image should be painted',
        );
        expect(
          countMatchingRgbPixels(folded, r: 20, g: 210, b: 120),
          0,
          reason: 'folded long image should only show top section',
        );
      },
    );

    testWidgets(
      'matches ink dark paper, dark theme, and solid preview page background',
      (WidgetTester tester) async {
        final docJson = buildDocWithChildren(<Map<String, Object?>>[
          buildParagraphBlock('这是一段验证明暗主题与背景色的日记正文。'),
          buildParagraphBlock('确保深纸配浅字、自定义背景色与预览一致。'),
        ]);
        final detail = buildTestDiaryDetail(
          id: 'theme-diary',
          title: '夜色札记',
          docJson: docJson,
        );
        final viewData = DiaryPreviewViewData.resolve(detail.diary);
        final controller = DiaryEditorController(
          document: diaryEditorDocument(detail.diary.content),
          selection: af.Selection.single(path: const <int>[0], startOffset: 0),
          readOnly: true,
        );
        addTearDown(controller.dispose);

        final lightHost = await pumpLongImageTestHost(
          tester,
          brightness: Brightness.light,
        );
        final inkStyle = DiaryPreviewStyle.defaults.copyWith(
          page: DiaryPreviewStyle.defaults.page.copyWith(
            paper: DiaryPreviewPaper.ink,
          ),
        );
        final inkResolved = DiaryPreviewResolvedStyle.resolve(
          style: inkStyle,
          appTheme: Theme.of(lightHost.context),
          appSeed: testLongImageAppSeed,
          screenSize: const Size(380, 760),
          reduceMotion: false,
          moodPalette: DiaryMoodPalette.defaults,
        );
        final inkBg = diaryPreviewLongImageBackground(
          lightHost.context,
          inkResolved,
        );
        expect(inkBg.toARGB32(), 0xFF1E2126);

        final inkBytes = await driveLongImageFuture(
          tester,
          renderDiaryPreviewLongImage(
            lightHost.context,
            snapshot: DiaryLongImageSnapshot(
              detail: detail,
              viewData: viewData,
              document: controller.document,
              resolved: inkResolved,
              behavior: DiaryPreviewBehavior.defaults,
              notebooks: const <NotebookView>[],
              background: inkBg,
              logicalWidth: 380,
            ),
            pixelRatio: 1,
            bandPixelHeight: 150,
          ),
        );
        final inkImg = img.decodePng(inkBytes)!;
        final corner = inkImg.getPixel(4, 4);
        expect(
          (corner.r.toInt(), corner.g.toInt(), corner.b.toInt()),
          (0x1E, 0x21, 0x26),
        );
        var brightTextPixels = 0;
        for (var y = 0; y < inkImg.height; y++) {
          for (var x = 0; x < inkImg.width; x++) {
            final px = inkImg.getPixel(x, y);
            if (px.r.toInt() > 160 &&
                px.g.toInt() > 160 &&
                px.b.toInt() > 160) {
              brightTextPixels++;
            }
          }
        }
        expect(brightTextPixels, greaterThan(200));

        const solidColor = Color(0xFFDCEEFB);
        final bgHost = await pumpLongImageTestHost(
          tester,
          brightness: Brightness.light,
          previewBackground: const AppBackground(
            kind: AppBackgroundKind.color,
            colorLight: 0xFFDCEEFB,
          ),
        );
        final followResolved = DiaryPreviewResolvedStyle.resolve(
          style: DiaryPreviewStyle.defaults,
          appTheme: Theme.of(bgHost.context),
          appSeed: testLongImageAppSeed,
          screenSize: const Size(380, 760),
          reduceMotion: false,
          moodPalette: DiaryMoodPalette.defaults,
        );
        final solidBg = diaryPreviewLongImageBackground(
          bgHost.context,
          followResolved,
        );
        expect(solidBg.toARGB32(), solidColor.toARGB32());

        final solidBytes = await driveLongImageFuture(
          tester,
          renderDiaryPreviewLongImage(
            bgHost.context,
            snapshot: DiaryLongImageSnapshot(
              detail: detail,
              viewData: viewData,
              document: controller.document,
              resolved: followResolved,
              behavior: DiaryPreviewBehavior.defaults,
              notebooks: const <NotebookView>[],
              background: solidBg,
              logicalWidth: 380,
            ),
            pixelRatio: 1,
            bandPixelHeight: 150,
          ),
        );
        final solidImg = img.decodePng(solidBytes)!;
        final solidCorner = solidImg.getPixel(4, 4);
        expect(
          (solidCorner.r.toInt(), solidCorner.g.toInt(), solidCorner.b.toInt()),
          (0xDC, 0xEE, 0xFB),
        );
      },
    );

    testWidgets(
      'preserves read-only expanded toggle state without mutating preview controller',
      (WidgetTester tester) async {
        final dir = Directory.systemTemp.createTempSync('diary_toggle_img_');
        addTearDown(() => dir.deleteSync(recursive: true));
        final yellowImg = writeSolidTestPng(
          dir,
          'yellow.png',
          200,
          140,
          240,
          210,
          25,
        );

        final docJson = buildDocWithChildren(<Map<String, Object?>>[
          <String, Object?>{
            'type': kDiaryBlockToggleList,
            'data': <String, Object?>{
              kDiaryToggleCollapsedKey: true,
              'delta': <Map<String, Object?>>[
                <String, Object?>{'insert': '折叠标题'},
              ],
            },
            'children': <Map<String, Object?>>[
              buildParagraphBlock('折叠块里展开后才可见的正文内容'),
              buildImageBlock(yellowImg.path),
            ],
          },
        ]);
        final detail = buildTestDiaryDetail(
          id: 'toggle-diary',
          title: '折叠块测试',
          docJson: docJson,
        );
        final viewData = DiaryPreviewViewData.resolve(detail.diary);
        final controller = DiaryEditorController(
          document: diaryEditorDocument(detail.diary.content),
          selection: af.Selection.single(path: const <int>[0], startOffset: 0),
          readOnly: true,
        );
        addTearDown(controller.dispose);
        final toggleNode = controller.document.root.children.first;

        expect(diaryToggleViewCollapsed(toggleNode), isTrue);
        final host = await pumpLongImageTestHost(
          tester,
          brightness: Brightness.light,
        );
        // 隐藏头图，避免默认 useFirstImage 把折叠块里的首图用作通栏封面。
        final noCoverStyle = DiaryPreviewStyle.defaults.copyWith(
          cover: DiaryPreviewStyle.defaults.cover.copyWith(
            mode: DiaryPreviewCoverMode.hidden,
          ),
        );
        final resolved = DiaryPreviewResolvedStyle.resolve(
          style: noCoverStyle,
          appTheme: Theme.of(host.context),
          appSeed: testLongImageAppSeed,
          screenSize: const Size(380, 760),
          reduceMotion: false,
          moodPalette: DiaryMoodPalette.defaults,
        );

        Future<img.Image> capture() async {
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
                logicalWidth: 380,
              ),
              pixelRatio: 1,
              bandPixelHeight: 200,
            ),
          );
          return img.decodePng(bytes)!;
        }

        final collapsedImg = await capture();
        expect(countMatchingRgbPixels(collapsedImg, r: 240, g: 210, b: 25), 0);

        setDiaryToggleViewCollapsed(toggleNode, false);
        final cloned = cloneDiaryDocumentForLongImage(controller.document);
        expect(diaryToggleViewCollapsed(cloned.root.children.first), isFalse);

        final expandedImg = await capture();
        expect(expandedImg.height, greaterThan(collapsedImg.height + 100));
        expect(
          countMatchingRgbPixels(expandedImg, r: 240, g: 210, b: 25),
          greaterThan(5000),
          reason: 'expanded toggle child image must render into long image',
        );
        expect(controller.isDisposed, isFalse);
      },
    );

    testWidgets(
      'long multi-paragraph novel text, code block with line numbers, and '
      'quote render seamlessly at quantized DPR 2.25 across many band cuts',
      (WidgetTester tester) async {
        final children = <Map<String, Object?>>[
          for (var i = 0; i < 36; i++)
            buildParagraphBlock(
              '第 ${i + 1} 段：等咳嗽结束，窗外一阵清风拂过，纸页沙沙作响。'
              '长文导出在任意非整数像素比下都必须严丝合缝，绝不出现腰斩文字或拼接线。',
            ),
          <String, Object?>{
            'type': 'quote',
            'data': <String, Object?>{
              'delta': <Map<String, Object?>>[
                <String, Object?>{'insert': '引用段：所见即所得，预览与长图完全一致。'},
              ],
            },
          },
          <String, Object?>{
            'type': 'code',
            'data': <String, Object?>{
              'language': 'dart',
              'delta': <Map<String, Object?>>[
                <String, Object?>{
                  'insert':
                      'void main() {\n'
                      '  final ratio = 2.25;\n'
                      '  print("seamless long image: \$ratio");\n'
                      '}',
                },
              ],
            },
          },
          buildParagraphBlock('全文终：验证超长正文末段完整无截断。'),
        ];
        final detail = buildTestDiaryDetail(
          id: 'novel-417',
          title: '长文无拼接线回归验证',
          docJson: buildDocWithChildren(children),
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
          brightness: Brightness.dark,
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
          document: controller.document,
          resolved: resolved,
          behavior: DiaryPreviewBehavior.defaults,
          notebooks: const <NotebookView>[],
          background: diaryPreviewLongImageBackground(host.context, resolved),
          logicalWidth: 380,
        );

        final singleBandBytes = await driveLongImageFuture(
          tester,
          renderDiaryPreviewLongImage(
            host.context,
            snapshot: snapshot,
            pixelRatio: 2.25,
            bandPixelHeight: 16000,
          ),
        );
        final multiBandBytes = await driveLongImageFuture(
          tester,
          renderDiaryPreviewLongImage(
            host.context,
            snapshot: snapshot,
            pixelRatio: 2.25,
            bandPixelHeight: 193,
          ),
        );

        final singleImg = img.decodePng(singleBandBytes)!;
        final multiImg = img.decodePng(multiBandBytes)!;
        expect(multiImg.width, singleImg.width);
        expect(multiImg.height, singleImg.height);
        expect(multiImg.height, greaterThan(4000));

        var seamMismatches = 0;
        var maxChannelDiff = 0;
        const bandHeight = 193;
        for (var y = 0; y < singleImg.height; y++) {
          final onSeam =
              y > 0 && (y % bandHeight == 0 || (y + 1) % bandHeight == 0);
          for (var x = 0; x < singleImg.width; x++) {
            final a = singleImg.getPixel(x, y);
            final b = multiImg.getPixel(x, y);
            final dr = (a.r.toInt() - b.r.toInt()).abs();
            final dg = (a.g.toInt() - b.g.toInt()).abs();
            final db = (a.b.toInt() - b.b.toInt()).abs();
            final d = dr > dg ? (dr > db ? dr : db) : (dg > db ? dg : db);
            if (d > maxChannelDiff) {
              maxChannelDiff = d;
            }
            if (onSeam && d > 0) {
              seamMismatches++;
            }
          }
        }
        expect(
          seamMismatches,
          0,
          reason: 'zero pixel diff on every band seam across long diary',
        );
        expect(
          maxChannelDiff,
          lessThanOrEqualTo(1),
          reason: 'at most 1/255 AA rounding across entire ~6.8M-pixel diary',
        );
      },
    );
  });

  group('DiaryPreviewExportController long image delivery & error recovery', () {
    testWidgets(
      'mobile saves to gallery, desktop saves to file, and errors reset busy state',
      (WidgetTester tester) async {
        final fakePng = Uint8List.fromList(<int>[
          137,
          80,
          78,
          71,
          13,
          10,
          26,
          10,
        ]);
        final hints = <String>[];
        final gallery = FakeImageGallery();
        final dir = Directory.systemTemp.createTempSync('long_image_ctrl_');
        addTearDown(() => dir.deleteSync(recursive: true));
        final savedPath = p.join(dir.path, 'out.png');

        final detail = buildTestDiaryDetail(
          id: 'ctrl-diary',
          title: '导出测试',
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
        final noCoverStyle = DiaryPreviewStyle.defaults.copyWith(
          cover: DiaryPreviewStyle.defaults.cover.copyWith(
            mode: DiaryPreviewCoverMode.hidden,
          ),
        );
        final resolved = DiaryPreviewResolvedStyle.resolve(
          style: noCoverStyle,
          appTheme: Theme.of(host.context),
          appSeed: testLongImageAppSeed,
          screenSize: const Size(380, 760),
          reduceMotion: false,
          moodPalette: DiaryMoodPalette.defaults,
        );
        DiaryLongImageSnapshot? snapshot = DiaryLongImageSnapshot(
          detail: detail,
          viewData: viewData,
          document: doc,
          resolved: resolved,
          behavior: DiaryPreviewBehavior.defaults,
          notebooks: const <NotebookView>[],
          background: resolved.background,
          logicalWidth: 380,
        );

        var shouldThrow = false;
        final export = DiaryPreviewExportController(
          readLongImageSnapshot: () => snapshot,
          onHint: hints.add,
          longImageDelivery: DiaryLongImageDelivery(
            images: gallery,
            desktopSaver: DesktopSaveService(
              pickPath:
                  ({
                    required String dialogTitle,
                    required String fileName,
                    required String extension,
                  }) async => savedPath,
            ),
          ),
          longImageRenderer:
              (
                BuildContext context, {
                required DiaryLongImageSnapshot snapshot,
              }) async {
                if (shouldThrow) {
                  throw StateError('render boom');
                }
                return fakePng;
              },
        );
        addTearDown(export.dispose);
        expect(export.supportsLongImage, isTrue);

        final readingOnly = DiaryPreviewExportController(onHint: (_) {});
        addTearDown(readingOnly.dispose);
        expect(readingOnly.supportsLongImage, isFalse);

        // 1. Android 选“长图存到相册” → 写入相册。
        final mobileFuture = export.openShareSheet(
          host.context,
          detail: detail,
          settings: host.settings,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('保存长图到相册'));
        await tester.pumpAndSettle();
        await driveLongImageFuture(tester, mobileFuture);
        expect(gallery.saved, hasLength(1));
        expect(gallery.saved.single, fakePng);
        expect(export.busy, isFalse);
        expect(export.showLoading, isFalse);

        // 2. Linux（桌面）选“保存为长图…” → 写入用户选择的文件。
        debugDefaultTargetPlatformOverride = TargetPlatform.linux;
        final desktopFuture = export.openShareSheet(
          host.context,
          detail: detail,
          settings: host.settings,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('保存为长图…'));
        await tester.pumpAndSettle();
        await driveLongImageFuture(tester, desktopFuture);
        expect(File(savedPath).readAsBytesSync(), fakePng);
        expect(export.busy, isFalse);

        // 3. 渲染异常：给出失败提示，并彻底复位 busy / showLoading。
        shouldThrow = true;
        final failFuture = export.openShareSheet(
          host.context,
          detail: detail,
          settings: host.settings,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('保存为长图…'));
        await tester.pumpAndSettle();
        await driveLongImageFuture(tester, failFuture);
        expect(hints.last, contains('render boom'));
        expect(export.busy, isFalse);
        expect(export.showLoading, isFalse);

        // 4. 快照缺失异常同样安全恢复。
        shouldThrow = false;
        snapshot = null;
        final nullSnapFuture = export.openShareSheet(
          host.context,
          detail: detail,
          settings: host.settings,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('保存为长图…'));
        await tester.pumpAndSettle();
        await driveLongImageFuture(tester, nullSnapFuture);
        expect(export.busy, isFalse);
        expect(export.showLoading, isFalse);
        debugDefaultTargetPlatformOverride = null;
      },
    );
  });
}
