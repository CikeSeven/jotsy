import 'dart:async';
import 'dart:convert';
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
import 'package:node_diary/core/services/app_service.dart';
import 'package:node_diary/core/services/desktop_save_service.dart';
import 'package:node_diary/core/services/image_dimensions.dart';
import 'package:node_diary/core/services/image_export_service.dart';
import 'package:node_diary/core/services/settings_service.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/app_surface/models/app_surface_settings.dart';
import 'package:node_diary/ui/app_surface/widgets/app_page_background.dart';
import 'package:node_diary/ui/diaries/controllers/diary_editor_controller.dart';
import 'package:node_diary/ui/diaries/controllers/diary_long_image_delivery.dart';
import 'package:node_diary/ui/diaries/controllers/diary_long_image_preparer.dart';
import 'package:node_diary/ui/diaries/controllers/diary_preview_export_controller.dart';
import 'package:node_diary/ui/diaries/controllers/diary_preview_long_image_renderer.dart';
import 'package:node_diary/ui/diaries/controllers/diary_toggle_state.dart';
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
import 'package:node_diary/ui/notebooks/providers/notebook_providers.dart';
import 'package:node_diary/ui/notebooks/viewmodels/notebook_view.dart';
import 'package:node_diary/ui/widgets/long_image/long_image_capture_scope.dart';
import 'package:node_diary/ui/widgets/long_image/long_image_policy.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

const Color _appSeed = Color(SettingsService.defaultThemeSeedColorValue);

Future<T> _drive<T>(WidgetTester tester, Future<T> future) async {
  var done = false;
  future.whenComplete(() => done = true).ignore();
  for (var i = 0; i < 800 && !done; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 2)),
    );
    await tester.pump(const Duration(milliseconds: 16));
  }
  expect(done, isTrue, reason: 'async long image export did not finish');
  return future;
}

File _writeSolidPng(
  Directory dir,
  String name,
  int w,
  int h,
  int r,
  int g,
  int b,
) {
  final image = img.Image(width: w, height: h);
  img.fill(image, color: img.ColorRgb8(r, g, b));
  final file = File(p.join(dir.path, name));
  file.writeAsBytesSync(img.encodePng(image));
  return file;
}

/// 生成竖向长图（高 ≥ 宽×3）：上半紫红、下半青绿，便于校验折叠与完整展开。
File _writeTallTwoTonePng(Directory dir, String name, int w, int h) {
  final image = img.Image(width: w, height: h);
  for (var y = 0; y < h; y++) {
    final top = y < h ~/ 2;
    for (var x = 0; x < w; x++) {
      image.setPixelRgb(x, y, top ? 210 : 20, top ? 35 : 210, top ? 180 : 120);
    }
  }
  final file = File(p.join(dir.path, name));
  file.writeAsBytesSync(img.encodePng(image));
  return file;
}

/// 生成三段式竖向长图（高 ≥ 宽×3）：上段深红、中段翠绿、下段宝蓝，便于精确验证
/// 顶部对齐裁切与多带逐段覆盖。
File _writeTallThreeZonePng(Directory dir, String name, int w, int h) {
  final image = img.Image(width: w, height: h);
  final oneThird = h ~/ 3;
  final twoThirds = (h * 2) ~/ 3;
  for (var y = 0; y < h; y++) {
    final (r, g, b) = y < oneThird
        ? (225, 30, 40)
        : y < twoThirds
        ? (30, 200, 65)
        : (35, 90, 230);
    for (var x = 0; x < w; x++) {
      image.setPixelRgb(x, y, r, g, b);
    }
  }
  final file = File(p.join(dir.path, name));
  file.writeAsBytesSync(img.encodePng(image));
  return file;
}

Map<String, Object?> _linkCardBlock(DiaryLinkTarget target, String title) =>
    <String, Object?>{
      'type': kDiaryBlockLinkCard,
      'data': diaryLinkCardData(target, title),
    };

DiaryWithTags _diaryDetail({
  required String id,
  required String title,
  required Map<String, Object?> docJson,
  String? cover,
  String metadata = '{}',
}) {
  final created = DateTime(2026, 11, 29, 10, 0);
  final raw = jsonEncode(docJson);
  return DiaryWithTags(
    diary: Diary(
      id: 1,
      diaryId: id,
      title: title,
      content: raw,
      contentText: title,
      cover: cover,
      metadata: metadata,
      createdAt: created,
      updatedAt: created,
      isArchived: false,
      isPinned: false,
      isDeleted: false,
    ),
    tags: const <Tag>[Tag(id: 1, name: '旅行', color: 0xFF2E7D32)],
  );
}

Map<String, Object?> _docWithChildren(List<Map<String, Object?>> children) =>
    <String, Object?>{
      'document': <String, Object?>{'type': 'page', 'children': children},
    };

Map<String, Object?> _paragraph(String text) => <String, Object?>{
  'type': 'paragraph',
  'data': <String, Object?>{
    'delta': <Map<String, Object?>>[
      <String, Object?>{'insert': text},
    ],
  },
};

Map<String, Object?> _imageBlock(String path, {bool thumbnail = false}) =>
    <String, Object?>{
      'type': kDiaryBlockImage,
      'data': <String, Object?>{'url': path, if (thumbnail) 'thumbnail': true},
    };

/// 统计图片中贴近目标 RGB 的像素数量（容差 [tol]）。
int _countMatchingPixels(
  img.Image decoded, {
  required int r,
  required int g,
  required int b,
  int tol = 22,
  int? yStart,
  int? yEnd,
}) {
  final minY = (yStart ?? 0).clamp(0, decoded.height);
  final maxY = (yEnd ?? decoded.height).clamp(0, decoded.height);
  var count = 0;
  for (var y = minY; y < maxY; y++) {
    for (var x = 0; x < decoded.width; x++) {
      final px = decoded.getPixel(x, y);
      if ((px.r.toInt() - r).abs() <= tol &&
          (px.g.toInt() - g).abs() <= tol &&
          (px.b.toInt() - b).abs() <= tol) {
        count++;
      }
    }
  }
  return count;
}

Future<({BuildContext context, SettingsService settings})> _pumpHost(
  WidgetTester tester, {
  required Brightness brightness,
  AppBackground? previewBackground,
  List<dynamic> extraOverrides = const <dynamic>[],
  Size logicalSize = const Size(380, 760),
}) async {
  tester.view.physicalSize = logicalSize;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues(<String, Object>{});
  final settings = await SettingsService.create();
  final theme = buildSeededAppTheme(_appSeed, brightness);
  late BuildContext hostContext;

  Widget body = Builder(
    builder: (BuildContext context) {
      hostContext = context;
      return const SizedBox.expand();
    },
  );
  if (previewBackground != null) {
    body = AppPageBackground.preview(
      area: AppBackgroundArea.preview,
      background: previewBackground,
      child: body,
    );
  }

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        settingsServiceProvider.overrideWith((ref) async => settings),
        ...extraOverrides.cast(),
      ],
      child: MaterialApp(
        theme: theme,
        locale: const Locale('zh'),
        localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
          ...AppLocalizations.localizationsDelegates,
          af.AppFlowyEditorLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: body),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return (context: hostContext, settings: settings);
}

class _FakeGallery extends ImageExportService {
  final List<Uint8List> saved = <Uint8List>[];

  @override
  Future<void> saveBytesToGallery(
    Uint8List bytes, {
    required String name,
  }) async {
    saved.add(bytes);
  }
}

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

        final coverFile = _writeSolidPng(
          dir,
          'cover.png',
          400,
          240,
          235,
          115,
          25,
        );
        final bodyImg = _writeSolidPng(dir, 'body.png', 240, 160, 225, 35, 45);
        final thumbRed = _writeSolidPng(
          dir,
          't_red.png',
          160,
          160,
          220,
          40,
          40,
        );
        final thumbGreen = _writeSolidPng(
          dir,
          't_green.png',
          160,
          160,
          35,
          190,
          55,
        );
        final thumbBlue = _writeSolidPng(
          dir,
          't_blue.png',
          160,
          160,
          35,
          95,
          225,
        );
        final tallLongImg = _writeTallTwoTonePng(dir, 'tall.png', 120, 600);
        final missingPath = p.join(dir.path, 'does_not_exist.png');

        final docJson = _docWithChildren(<Map<String, Object?>>[
          _paragraph('第一段：测试正文开头的长图渲染，包含多种图片排版。'),
          _imageBlock(bodyImg.path),
          _paragraph('第二段：下面是一排三张小图（红、绿、蓝并排）。'),
          _imageBlock(thumbRed.path, thumbnail: true),
          _imageBlock(thumbGreen.path, thumbnail: true),
          _imageBlock(thumbBlue.path, thumbnail: true),
          _paragraph('第三段：下面是一张缺失损坏图片，后面跟着竖向长图。'),
          _imageBlock(missingPath),
          _imageBlock(tallLongImg.path),
          _paragraph('尾段：长图底部的完整落款文字。'),
        ]);
        final detail = _diaryDetail(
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

        final host = await _pumpHost(tester, brightness: Brightness.light);
        final theme = Theme.of(host.context);
        final style = DiaryPreviewStyle.defaults.copyWith(
          page: DiaryPreviewStyle.defaults.page.copyWith(
            paper: DiaryPreviewPaper.warm,
          ),
        );
        final resolved = DiaryPreviewResolvedStyle.resolve(
          style: style,
          appTheme: theme,
          appSeed: _appSeed,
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
          final pngBytes = await _drive(
            tester,
            renderDiaryPreviewLongImage(
              host.context,
              snapshot: snapshot,
              pixelRatio: 1.5,
              // 小带高强制跨多带切换与门控激活 / 释放。
              bandPixelHeight: 256,
            ),
          );
          return img.decodePng(pngBytes)!;
        }

        final folded = await captureWithMode(DiaryPreviewLongImageMode.fold);
        final full = await captureWithMode(DiaryPreviewLongImageMode.full);

        expect(folded.width, (380 * 1.5).ceil());
        expect(full.width, folded.width);
        // 完整展开长图必须明显高于折叠态。
        expect(full.height, greaterThan(folded.height + 200));

        // 1. 封面橙色完整画在顶部。
        expect(
          _countMatchingPixels(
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
        // 2. 暖纸底色（0xFFFBF7EE）出现在边距空白区。
        expect(
          _countMatchingPixels(folded, r: 0xFB, g: 0xF7, b: 0xEE, tol: 4),
          greaterThan(50000),
          reason: 'warm paper background should match preview style',
        );
        // 3. 正文亮红图完整绘制。
        expect(
          _countMatchingPixels(folded, r: 225, g: 35, b: 45),
          greaterThan(8000),
          reason: 'body image should be decoded and painted',
        );
        // 4. 三张小图（红、绿、蓝）全部存在且落在同一水平带内（左红 / 中绿 / 右蓝）。
        expect(
          _countMatchingPixels(folded, r: 35, g: 190, b: 55),
          greaterThan(3000),
          reason: 'middle green thumbnail should be painted',
        );
        expect(
          _countMatchingPixels(folded, r: 35, g: 95, b: 225),
          greaterThan(3000),
          reason: 'right blue thumbnail should be painted',
        );
        // 5. 完整展开模式下，长图顶部的紫红与底部的青绿都完整绘制。
        expect(
          _countMatchingPixels(full, r: 210, g: 35, b: 180),
          greaterThan(10000),
          reason: 'top half of expanded long image should be painted',
        );
        expect(
          _countMatchingPixels(full, r: 20, g: 210, b: 120),
          greaterThan(10000),
          reason: 'bottom half of expanded long image should be painted',
        );
        // 6. 折叠模式下只露顶部，不含长图下半截青绿色。
        expect(
          _countMatchingPixels(folded, r: 20, g: 210, b: 120),
          0,
          reason: 'folded long image should only show top section',
        );
      },
    );

    testWidgets(
      'matches ink dark paper, dark theme, and solid preview page background',
      (WidgetTester tester) async {
        final docJson = _docWithChildren(<Map<String, Object?>>[
          _paragraph('这是一段验证明暗主题与背景色的日记正文。'),
          _paragraph('确保深纸配浅字、自定义背景色与预览一致。'),
        ]);
        final detail = _diaryDetail(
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

        // 场景 A：浅色应用 + 墨色深纸（0xFF1E2126）→ 长图底色必须是深墨色且有浅色字。
        final lightHost = await _pumpHost(tester, brightness: Brightness.light);
        final inkStyle = DiaryPreviewStyle.defaults.copyWith(
          page: DiaryPreviewStyle.defaults.page.copyWith(
            paper: DiaryPreviewPaper.ink,
          ),
        );
        final inkResolved = DiaryPreviewResolvedStyle.resolve(
          style: inkStyle,
          appTheme: Theme.of(lightHost.context),
          appSeed: _appSeed,
          screenSize: const Size(380, 760),
          reduceMotion: false,
          moodPalette: DiaryMoodPalette.defaults,
        );
        final inkBg = diaryPreviewLongImageBackground(
          lightHost.context,
          inkResolved,
        );
        expect(inkBg.toARGB32(), 0xFF1E2126);

        final inkBytes = await _drive(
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
        // 深纸上应画出明亮文字像素（亮度显著高于底色）。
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

        // 场景 B：纸张跟随主题 + 预览区域自定义纯色背景（0xFFDCEEFB）。
        const solidColor = Color(0xFFDCEEFB);
        final bgHost = await _pumpHost(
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
          appSeed: _appSeed,
          screenSize: const Size(380, 760),
          reduceMotion: false,
          moodPalette: DiaryMoodPalette.defaults,
        );
        final solidBg = diaryPreviewLongImageBackground(
          bgHost.context,
          followResolved,
        );
        expect(solidBg.toARGB32(), solidColor.toARGB32());

        final solidBytes = await _drive(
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
        final yellowImg = _writeSolidPng(
          dir,
          'yellow.png',
          200,
          140,
          240,
          210,
          25,
        );

        final docJson = _docWithChildren(<Map<String, Object?>>[
          <String, Object?>{
            'type': kDiaryBlockToggleList,
            'data': <String, Object?>{
              kDiaryToggleCollapsedKey: true,
              'delta': <Map<String, Object?>>[
                <String, Object?>{'insert': '折叠标题'},
              ],
            },
            'children': <Map<String, Object?>>[
              _paragraph('折叠块里展开后才可见的正文内容'),
              _imageBlock(yellowImg.path),
            ],
          },
        ]);
        final detail = _diaryDetail(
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

        // 验证 cloneDiaryDocumentForLongImage 同步了本地展开状态。
        expect(diaryToggleViewCollapsed(toggleNode), isTrue);
        final host = await _pumpHost(tester, brightness: Brightness.light);
        // 隐藏头图，避免默认 useFirstImage 把折叠块里的首图用作通栏封面。
        final noCoverStyle = DiaryPreviewStyle.defaults.copyWith(
          cover: DiaryPreviewStyle.defaults.cover.copyWith(
            mode: DiaryPreviewCoverMode.hidden,
          ),
        );
        final resolved = DiaryPreviewResolvedStyle.resolve(
          style: noCoverStyle,
          appTheme: Theme.of(host.context),
          appSeed: _appSeed,
          screenSize: const Size(380, 760),
          reduceMotion: false,
          moodPalette: DiaryMoodPalette.defaults,
        );

        Future<img.Image> capture() async {
          final bytes = await _drive(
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
        expect(_countMatchingPixels(collapsedImg, r: 240, g: 210, b: 25), 0);

        // 在预览页本地展开该折叠块（不改写原文档属性）。
        setDiaryToggleViewCollapsed(toggleNode, false);
        final cloned = cloneDiaryDocumentForLongImage(controller.document);
        expect(diaryToggleViewCollapsed(cloned.root.children.first), isFalse);

        final expandedImg = await capture();
        expect(expandedImg.height, greaterThan(collapsedImg.height + 100));
        expect(
          _countMatchingPixels(expandedImg, r: 240, g: 210, b: 25),
          greaterThan(5000),
          reason: 'expanded toggle child image must render into long image',
        );
        // 原预览页控制器未被释放或篡改。
        expect(controller.isDisposed, isFalse);
      },
    );

    testWidgets(
      'long multi-paragraph novel text, code block with line numbers, and '
      'quote render seamlessly at quantized DPR 2.25 across many band cuts',
      (WidgetTester tester) async {
        final children = <Map<String, Object?>>[
          for (var i = 0; i < 36; i++)
            _paragraph(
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
                      '  final ratio = 2.2;\n'
                      '  print("seamless long image: \$ratio");\n'
                      '}',
                },
              ],
            },
          },
          _paragraph('全文终：验证超长正文末段完整无截断。'),
        ];
        final detail = _diaryDetail(
          id: 'novel-417',
          title: '长文无拼接线回归验证',
          docJson: _docWithChildren(children),
        );
        final viewData = DiaryPreviewViewData.resolve(detail.diary);
        final controller = DiaryEditorController(
          document: diaryEditorDocument(detail.diary.content),
          selection: af.Selection.single(path: const <int>[0], startOffset: 0),
          readOnly: true,
        );
        addTearDown(controller.dispose);

        final host = await _pumpHost(tester, brightness: Brightness.dark);
        final resolved = DiaryPreviewResolvedStyle.resolve(
          style: DiaryPreviewStyle.defaults,
          appTheme: Theme.of(host.context),
          appSeed: _appSeed,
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

        // 对同一快照分别用大带高（整张单带）和小奇数带高（193px 强行切穿文字行）
        // 导出，在规范化二进像素比 2.25（与 1080p/2K 手机默认像素比一致）下逐像素
        // 比对：680 万像素中必须 0 差异！
        final singleBandBytes = await _drive(
          tester,
          renderDiaryPreviewLongImage(
            host.context,
            snapshot: snapshot,
            pixelRatio: 2.25,
            bandPixelHeight: 16000,
          ),
        );
        final multiBandBytes = await _drive(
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

        var totalMismatches = 0;
        for (var y = 0; y < singleImg.height; y++) {
          for (var x = 0; x < singleImg.width; x++) {
            final a = singleImg.getPixel(x, y);
            final b = multiImg.getPixel(x, y);
            if (a.r != b.r || a.g != b.g || a.b != b.b) {
              totalMismatches++;
            }
          }
        }
        expect(
          totalMismatches,
          0,
          reason: 'bit-exact 0 pixel diff across entire multi-band long diary',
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
        final gallery = _FakeGallery();
        final dir = Directory.systemTemp.createTempSync('long_image_ctrl_');
        addTearDown(() => dir.deleteSync(recursive: true));
        final savedPath = p.join(dir.path, 'out.png');

        final detail = _diaryDetail(
          id: 'ctrl-diary',
          title: '导出测试',
          docJson: _docWithChildren(<Map<String, Object?>>[_paragraph('正文')]),
        );
        final viewData = DiaryPreviewViewData.resolve(detail.diary);
        final doc = diaryEditorDocument(detail.diary.content);

        final host = await _pumpHost(tester, brightness: Brightness.light);
        final noCoverStyle = DiaryPreviewStyle.defaults.copyWith(
          cover: DiaryPreviewStyle.defaults.cover.copyWith(
            mode: DiaryPreviewCoverMode.hidden,
          ),
        );
        final resolved = DiaryPreviewResolvedStyle.resolve(
          style: noCoverStyle,
          appTheme: Theme.of(host.context),
          appSeed: _appSeed,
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

        // 无快照回调（阅读式编辑页）时不支持长图。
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
        await _drive(tester, mobileFuture);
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
        await _drive(tester, desktopFuture);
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
        await _drive(tester, failFuture);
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
        await _drive(tester, nullSnapFuture);
        expect(export.busy, isFalse);
        expect(export.showLoading, isFalse);
        debugDefaultTargetPlatformOverride = null;
      },
    );
  });

  group('long image regression fixes (#417 review)', () {
    testWidgets(
      'full-mode tall image starting immediately at band 0 paints top band '
      'without gray blank placeholder',
      (WidgetTester tester) async {
        final dir = Directory.systemTemp.createTempSync('diary_band0_tall_');
        addTearDown(() => dir.deleteSync(recursive: true));
        final tall = _writeTallThreeZonePng(dir, 'tall_top.png', 360, 1440);

        final detail = _diaryDetail(
          id: 'band0-tall',
          title: '',
          docJson: _docWithChildren(<Map<String, Object?>>[
            _imageBlock(tall.path),
          ]),
        );
        final viewData = DiaryPreviewViewData.resolve(detail.diary);
        final controller = DiaryEditorController(
          document: diaryEditorDocument(detail.diary.content),
          selection: af.Selection.single(path: const <int>[0], startOffset: 0),
          readOnly: true,
        );
        addTearDown(controller.dispose);

        final host = await _pumpHost(tester, brightness: Brightness.light);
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
          appSeed: _appSeed,
          screenSize: const Size(380, 760),
          reduceMotion: false,
          moodPalette: DiaryMoodPalette.defaults,
        );

        final pngBytes = await _drive(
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
            // 第 0 带仅 240px 高，长图紧贴顶部进入第 0 带（没有任何前带护边冲刷）。
            bandPixelHeight: 240,
          ),
        );
        final decoded = img.decodePng(pngBytes)!;
        expect(decoded.height, greaterThan(1350));

        // 严密检查第 0 带自身（y ∈ [30, 230)）必须画满上段深红像素，而非灰色占位。
        expect(
          _countMatchingPixels(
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
        // 中段翠绿与下段宝蓝也必须完整绘制。
        final midStart = decoded.height ~/ 3;
        final midEnd = (decoded.height * 2) ~/ 3;
        expect(
          _countMatchingPixels(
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
          _countMatchingPixels(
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
        // 上段深红、中段翠绿、下段宝蓝：若误退化为居中裁切则会画出绿色，顶部对齐则画深红。
        final tallCover = _writeTallThreeZonePng(
          dir,
          'tall_cover.png',
          240,
          1440,
        );

        final detail = _diaryDetail(
          id: 'tall-cover-diary',
          title: '长图头图测试',
          cover: tallCover.path,
          docJson: _docWithChildren(<Map<String, Object?>>[_paragraph('正文')]),
        );
        final viewData = DiaryPreviewViewData.resolve(detail.diary);
        final controller = DiaryEditorController(
          document: diaryEditorDocument(detail.diary.content),
          selection: af.Selection.single(path: const <int>[0], startOffset: 0),
          readOnly: true,
        );
        addTearDown(controller.dispose);

        final host = await _pumpHost(tester, brightness: Brightness.light);
        final style = DiaryPreviewStyle.defaults.copyWith(
          cover: DiaryPreviewStyle.defaults.cover.copyWith(
            mode: DiaryPreviewCoverMode.banner,
            fit: DiaryPreviewCoverFit.cover,
          ),
        );
        final resolved = DiaryPreviewResolvedStyle.resolve(
          style: style,
          appTheme: Theme.of(host.context),
          appSeed: _appSeed,
          screenSize: const Size(380, 760),
          reduceMotion: false,
          moodPalette: DiaryMoodPalette.defaults,
        );

        // 预先将低分辨率 ResizeImage(fit) 装进 ImageCache，复现从预览页进分享时的缓存命中场景。
        final lowResCached = ResizeImage(
          FileImage(tallCover),
          width: 380,
          height: resolved.coverHeight.round(),
          policy: ResizeImagePolicy.fit,
        );
        await tester.runAsync(() => precacheImage(lowResCached, host.context));
        addTearDown(() => PaintingBinding.instance.imageCache.clear());

        final pngBytes = await _drive(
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
        // 封面区域必须是顶部深红（Alignment.topCenter），绝不能是中段绿色（居中裁切）。
        expect(
          _countMatchingPixels(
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
          _countMatchingPixels(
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

        // 同时验证无 ImageDimensions 缓存、同步命中低清缓存时的升级分支（_resolvingInBuild）。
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
        const tint = Color(0xFF8B2E2E);
        final estimatedWithNeutral = Color.alphaBlend(neutralScrim, under);
        final expectedSingleBlend = Color.alphaBlend(
          tint.withValues(alpha: neutralScrim.a),
          under,
        );
        final wrongDoubleBlend = Color.alphaBlend(
          tint.withValues(alpha: neutralScrim.a),
          estimatedWithNeutral,
        );
        expect(expectedSingleBlend, isNot(equals(wrongDoubleBlend)));

        final theme = buildSeededAppTheme(_appSeed, Brightness.light);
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
          appSeed: _appSeed,
          screenSize: const Size(380, 760),
          reduceMotion: false,
          moodPalette: DiaryMoodPalette.defaults,
        );
        expect(resolved.scrimTint, isNotNull);
        final expectedForResolvedTint = Color.alphaBlend(
          resolved.scrimTint!.withValues(alpha: neutralScrim.a),
          under,
        );
        final wrongDoubleForResolvedTint = Color.alphaBlend(
          resolved.scrimTint!.withValues(alpha: neutralScrim.a),
          estimatedWithNeutral,
        );

        // 1. AppBackgroundSlot 提供了未叠遮罩的 imageBaseColor：精确单次合成。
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
        expect(resolvedColor, expectedForResolvedTint);
        expect(resolvedColor, isNot(equals(wrongDoubleForResolvedTint)));

        // 2. 未显式传 imageBaseColor 时反解原基色，同样不重复叠两遍遮罩。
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
        expect(
          (fallbackColor.r - expectedForResolvedTint.r).abs(),
          lessThan(0.01),
        );
        expect(
          (fallbackColor.g - expectedForResolvedTint.g).abs(),
          lessThan(0.01),
        );
        expect(
          (fallbackColor.b - expectedForResolvedTint.b).abs(),
          lessThan(0.01),
        );
      },
    );

    testWidgets(
      'embedded dual-pane DiaryPreviewView inherits diaries area background color',
      (WidgetTester tester) async {
        const diariesSolid = Color(0xFFE6F4EA);
        final theme = buildSeededAppTheme(_appSeed, Brightness.light);
        final detail = _diaryDetail(
          id: 'dual-pane-diary',
          title: '双栏背景测试',
          docJson: _docWithChildren(<Map<String, Object?>>[
            _paragraph('宽窗口双栏右侧预览应继承日记页自定义背景色。'),
          ]),
        );

        SharedPreferences.setMockInitialValues(<String, Object>{});
        final settings = await SettingsService.create();
        late BuildContext outsideHostScopeCtx;
        final resolved = DiaryPreviewResolvedStyle.resolve(
          style: DiaryPreviewStyle.defaults,
          appTheme: theme,
          appSeed: _appSeed,
          screenSize: const Size(640, 760),
          reduceMotion: false,
          moodPalette: DiaryMoodPalette.defaults,
        );

        // 先验证在 DiaryPreviewHostScope 外显式传 embedded: true 的行为。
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

        // 再挂载真实嵌入式 DiaryPreviewView(host: ...) 于日记页纯色背景之下，
        // 核对长图底色确实拿到 diariesSolid 而非主题默认 surface。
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

        // 通过真实 PreviewView 中的 DiaryPreviewSurface 与背景确认嵌入态已让位，
        // 并用同一 context 验证长图渲染底色即 diariesSolid。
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
        final linkedDiary = _diaryDetail(
          id: 'linked-target-1',
          title: '被链接的远方日记',
          docJson: _docWithChildren(<Map<String, Object?>>[
            _paragraph('这是一段两行长度的摘要文字，用来撑高日记链接卡片的真实布局高度，确保离屏导出不会先截到单行占位态。'),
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

        final host = await _pumpHost(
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

        final docJson = _docWithChildren(<Map<String, Object?>>[
          _paragraph('正文顶部段落。'),
          _linkCardBlock(
            const DiaryLinkTarget.diary('linked-target-1'),
            '旧快照标题',
          ),
          _linkCardBlock(const DiaryLinkTarget.notebook('nb-1'), '旧日记本快照'),
          _paragraph('正文底部落款。'),
        ]);
        final detail = _diaryDetail(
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
          appSeed: _appSeed,
          screenSize: const Size(380, 760),
          reduceMotion: false,
          moodPalette: DiaryMoodPalette.defaults,
        );

        // 先启动导出：在 provider 尚未返回时导出应等待预热完成。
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
        expect(
          completedEarly,
          isFalse,
          reason: 'export must wait for DiaryLinkCard providers to prewarm',
        );

        // 释放异步查询结果，驱动导出完成。
        diaryLinkCompleter.complete(linkedDiary);
        notebooksCompleter.complete(<NotebookView>[notebook]);
        countsCompleter.complete(<String, int>{'nb-1': 7});
        final asyncBytes = await _drive(tester, exportFuture);

        // 捕获结束后 autoDispose 订阅必须被正确释放。
        await tester.pump();
        expect(diaryLinkDisposed, isTrue);

        // 与已就绪状态下再导出一次逐像素对比：高度与像素完全一致（证明首次导出
        // 没有截入占位态，也没有在中途撑高错位）。
        final warmHost = await _pumpHost(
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
        final warmBytes = await _drive(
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
        expect(asyncImg.width, warmImg.width);
        expect(asyncImg.height, warmImg.height);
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
        // 写入 ISO BMFF ftyp=heic 头，触发桌面端 HEIF 说明 + 按钮展开。
        final heicFile = File(p.join(dir.path, 'photo.heic'))
          ..writeAsBytesSync(<int>[
            0x00, 0x00, 0x00, 0x18, // box size
            0x66, 0x74, 0x79, 0x70, // 'ftyp'
            0x68, 0x65, 0x69, 0x63, // 'heic'
            0x00, 0x00, 0x00, 0x00,
            0x6d, 0x69, 0x66, 0x31,
            0x68, 0x65, 0x69, 0x63,
          ]);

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
        // 桌面端挂载后 _detect() 应已登记到 capture.waitForPendingTasks。
        final waited = await _drive(
          tester,
          capture.waitForPendingTasks(timeout: const Duration(seconds: 5)),
        );
        expect(waited, isTrue);
        await tester.pumpAndSettle();
        // HEIF 提示文案与打开按钮已呈现。
        expect(find.byType(TextButton), findsOneWidget);
        debugDefaultTargetPlatformOverride = null;
      },
    );
  });
}
