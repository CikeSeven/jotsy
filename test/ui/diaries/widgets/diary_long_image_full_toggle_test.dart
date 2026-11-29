import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:appflowy_editor/appflowy_editor.dart' as af;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderImage;
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/diary_blocks/diary_blocks_schema.dart';
import 'package:node_diary/core/services/image_dimensions.dart';
import 'package:node_diary/core/services/long_image_tile_service.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/diaries/models/diary_image_embed_data.dart';
import 'package:node_diary/ui/diaries/widgets/diary_editor/diary_thumbnail_row.dart';
import 'package:node_diary/ui/diaries/widgets/diary_embedded_image.dart';
import 'package:node_diary/ui/diaries/widgets/diary_image_fallback.dart';
import 'package:node_diary/ui/diaries/widgets/diary_image_thumbnail.dart';
import 'package:node_diary/ui/diaries/widgets/diary_long_image_fold.dart';
import 'package:node_diary/ui/widgets/image_viewer_hero.dart';

import '../../../support/diary_content_test_helpers.dart';
import '../../../support/expressive_test_theme.dart';

Future<String> _pngDataUri(int width, int height) async {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawRect(
    Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    Paint()..color = const Color(0xFF3366CC),
  );
  final image = await recorder.endRecording().toImage(width, height);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return 'data:image/png;base64,${base64Encode(bytes!.buffer.asUint8List())}';
}

DiaryEditorController _controllerWithChildren(
  List<Map<String, Object?>> children, {
  bool readOnly = false,
}) => DiaryEditorController(
  document: diaryEditorDocument(
    jsonEncode({
      'document': {'type': 'page', 'children': children},
    }),
  ),
  selection: af.Selection.single(path: [0], startOffset: 0),
  readOnly: readOnly,
);

af.Node _nodeAt(DiaryEditorController controller, int index) =>
    controller.document.nodeAtPath([index])!;

Future<void> _pumpEditor(
  WidgetTester tester,
  DiaryEditorController controller, {
  Brightness brightness = Brightness.light,
  bool foldLongImages = true,
  bool? shrinkWrap,
  void Function(String source, ImageViewerHero? hero)? onImageOpen,
}) async {
  tester.view.physicalSize = const Size(400, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final inline = shrinkWrap ?? controller.readOnly;
  final editor = nativeTestEditor(
    controller: controller,
    shrinkWrap: inline,
    foldLongImages: foldLongImages,
    onImageOpen: onImageOpen,
  );
  await tester.pumpWidget(
    MaterialApp(
      theme: expressiveTestTheme(brightness),
      locale: const Locale('zh'),
      localizationsDelegates: const [
        ...AppLocalizations.localizationsDelegates,
        af.AppFlowyEditorLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: inline ? SingleChildScrollView(child: editor) : editor,
      ),
    ),
  );
  await _settleImages(tester);
}

Future<void> _settleImages(WidgetTester tester) async {
  for (var i = 0; i < 40; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump();
    final raw = find.descendant(
      of: find.byType(DiaryEmbeddedImage),
      matching: find.byType(RawImage),
    );
    final decoded =
        raw.evaluate().isNotEmpty &&
        raw.evaluate().every(
          (element) => (element.renderObject! as RenderImage).image != null,
        );
    if (decoded || find.byType(DiaryImageFallback).evaluate().isNotEmpty) {
      break;
    }
  }
  await tester.pumpAndSettle();
}

Future<void> _tapEmbedded(WidgetTester tester, Finder target) async {
  await tester.tap(target);
  // 菜单内小图首次异步探测尺寸需要跨越真实异步与测试帧。
  for (var i = 0; i < 15; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump();
    if (find.byType(SimpleDialog).evaluate().isNotEmpty) {
      break;
    }
  }
  await tester.pumpAndSettle();
}

void main() {
  final originalTiles = LongImageTileService.instance;

  setUp(() {
    ImageDimensions.debugReset();
    LongImageTileService.instance = LongImageTileService(supported: false);
  });

  tearDown(() {
    LongImageTileService.instance = originalTiles;
  });

  group('diaryLongImageShouldFold pure tri-state semantics', () {
    test('explicit true/false overrides default and non-bool falls back', () {
      expect(diaryLongImageShouldFold(true, foldLongImages: true), isFalse);
      expect(diaryLongImageShouldFold(true, foldLongImages: false), isFalse);
      expect(diaryLongImageShouldFold(false, foldLongImages: true), isTrue);
      expect(diaryLongImageShouldFold(false, foldLongImages: false), isTrue);
      expect(diaryLongImageShouldFold(null, foldLongImages: true), isTrue);
      expect(diaryLongImageShouldFold(null, foldLongImages: false), isFalse);
      expect(diaryLongImageShouldFold('true', foldLongImages: true), isTrue);
      expect(diaryLongImageShouldFold(1, foldLongImages: false), isFalse);

      final fullNode = af.Node(
        type: kDiaryBlockImage,
        attributes: {kDiaryImageLongFullKey: true},
      );
      final foldNode = af.Node(
        type: kDiaryBlockImage,
        attributes: {kDiaryImageLongFullKey: false},
      );
      final defaultNode = af.Node(
        type: kDiaryBlockImage,
        attributes: {kDiaryImageLongFullKey: 'invalid'},
      );
      expect(diaryImageLongFullOf(fullNode), isTrue);
      expect(diaryImageLongFullOf(foldNode), isFalse);
      expect(diaryImageLongFullOf(defaultNode), isNull);
      expect(diaryImageFoldsLongImage(fullNode, foldLongImages: true), isFalse);
      expect(diaryImageFoldsLongImage(foldNode, foldLongImages: false), isTrue);
      expect(
        diaryImageFoldsLongImage(defaultNode, foldLongImages: true),
        isTrue,
      );
    });
  });

  for (final brightness in Brightness.values) {
    testWidgets(
      'long image switches between folded, full, and thumbnail in one undoable step (${brightness.name})',
      (tester) async {
        final source = (await tester.runAsync(() => _pngDataUri(300, 1500)))!;
        final controller = _controllerWithChildren([
          {
            'type': 'image',
            'data': {'url': source},
          },
        ]);
        addTearDown(controller.dispose);
        final originalJson = controller.contentJson;

        await _pumpEditor(tester, controller, brightness: brightness);
        expect(find.byType(DiaryLongImageFold), findsOneWidget);
        expect(find.byType(DiaryLongImageFull), findsNothing);
        expect(find.text('长图'), findsOneWidget);

        // 1. 折叠态菜单：提供“完整显示”和“显示为小图”，不出现“折叠显示”与“恢复正常显示”。
        await _tapEmbedded(tester, find.byType(DiaryLongImageFold));
        expect(find.text('完整显示'), findsOneWidget);
        expect(find.text('显示为小图'), findsOneWidget);
        expect(find.text('调整大小'), findsOneWidget);
        expect(find.text('折叠显示'), findsNothing);
        expect(find.text('恢复正常显示'), findsNothing);

        // 选择“完整显示”：直接完整展开在日记正文里。
        await tester.tap(find.text('完整显示'));
        await tester.pumpAndSettle();
        await _settleImages(tester);
        expect(find.byType(DiaryLongImageFull), findsOneWidget);
        expect(find.byType(DiaryLongImageFold), findsNothing);
        expect(find.text('长图'), findsNothing);
        expect(
          tester.getSize(find.byType(DiaryLongImageFull)),
          const Size(300, 1500),
        );
        expect(
          _nodeAt(controller, 0).attributes[kDiaryImageLongFullKey],
          isTrue,
        );
        expect(controller.revision, 1);

        // 2. 完整展示态菜单：提供“折叠显示”与“显示为小图”，调整大小仅显示宽度滑条。
        await _tapEmbedded(tester, find.byType(DiaryLongImageFull));
        expect(find.text('折叠显示'), findsOneWidget);
        expect(find.text('显示为小图'), findsOneWidget);
        expect(find.text('调整大小'), findsOneWidget);
        expect(find.text('完整显示'), findsNothing);

        await tester.tap(find.text('调整大小'));
        await tester.pumpAndSettle();
        expect(find.byType(Slider), findsOneWidget);
        await tester.tap(find.text('确认'));
        await tester.pumpAndSettle();
        // 原图未设置高度，完整长图仅调宽确认后不得写入 height 上限。
        expect(
          diaryImageSizeLimits(_nodeAt(controller, 0).attributes).height,
          isNull,
        );
        expect(
          diaryImageStyleOf(_nodeAt(controller, 0)),
          isNot(contains('height')),
        );

        // 3. 切回“折叠显示”：稀疏删键，恢复折叠盒子。
        await _tapEmbedded(tester, find.byType(DiaryLongImageFull));
        await tester.tap(find.text('折叠显示'));
        await tester.pumpAndSettle();
        await _settleImages(tester);
        expect(find.byType(DiaryLongImageFold), findsOneWidget);
        expect(
          _nodeAt(controller, 0).attributes.containsKey(kDiaryImageLongFullKey),
          isFalse,
        );

        // 连续撤销回最原始文档。
        controller.undo();
        await tester.pumpAndSettle();
        expect(find.byType(DiaryLongImageFull), findsOneWidget);
        controller.undo(); // 撤销调整大小
        controller.undo(); // 撤销完整显示
        await tester.pumpAndSettle();
        expect(controller.contentJson, originalJson);
        expect(find.byType(DiaryLongImageFold), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'long image in thumbnail mode probes dimensions and jumps directly to full or folded in one step',
    (tester) async {
      final normalPhoto = File(
        'assets/img/diary_card_samples/cafe.webp',
      ).absolute.path;
      final longSource = (await tester.runAsync(() => _pngDataUri(300, 1500)))!;
      final controller = _controllerWithChildren([
        {
          'type': 'image',
          'data': {'url': normalPhoto, kDiaryImageThumbnailKey: true},
        },
        {
          'type': 'image',
          'data': {'url': longSource, kDiaryImageThumbnailKey: true},
        },
        {
          'type': 'image',
          'data': {'url': normalPhoto, kDiaryImageThumbnailKey: true},
        },
      ]);
      addTearDown(controller.dispose);

      // 解码缩略图时 BoundedCoverImage 会顺手记下原图尺寸，零额外读盘。
      ImageDimensions.debugReset();
      await _pumpEditor(tester, controller);
      expect(find.byType(DiaryThumbnailRowView), findsOneWidget);
      expect(find.byType(DiaryImageThumbnail), findsNWidgets(3));
      expect(ImageDimensions.isResolved(longSource), isTrue);

      // 即使再次清空缓存（例如缩略图尚未完成解码就点按），菜单也能同步弹出并
      // 异步补探测出长图身份。
      ImageDimensions.debugReset();
      await _tapEmbedded(tester, find.byType(DiaryImageThumbnail).at(1));
      for (var i = 0; i < 15 && find.text('完整显示').evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
      expect(find.text('完整显示'), findsOneWidget);
      expect(find.text('折叠显示'), findsOneWidget);
      expect(find.text('调整大小'), findsNothing);
      expect(find.text('显示为小图'), findsNothing);

      // 直接切到“完整显示”：拆开小图排并完整展示，一步事务。
      await tester.tap(find.text('完整显示'));
      await tester.pumpAndSettle();
      await _settleImages(tester);
      expect(find.byType(DiaryThumbnailRowView), findsNothing);
      // 第 3 块被 1500dp 完整长图推到虚拟列表视口外，第 1 块仍在视口内且保持小图。
      expect(find.byType(DiaryImageThumbnail), findsAtLeastNWidgets(1));
      expect(
        _nodeAt(controller, 0).attributes[kDiaryImageThumbnailKey],
        isTrue,
      );
      expect(
        _nodeAt(controller, 2).attributes[kDiaryImageThumbnailKey],
        isTrue,
      );
      expect(find.byType(DiaryLongImageFull), findsOneWidget);
      expect(
        _nodeAt(controller, 1).attributes[kDiaryImageThumbnailKey],
        isNull,
      );
      expect(_nodeAt(controller, 1).attributes[kDiaryImageLongFullKey], isTrue);
      expect(controller.revision, 1);

      // 一步撤销即重新合并回 3 张一排小图。
      controller.undo();
      await tester.pumpAndSettle();
      expect(find.byType(DiaryThumbnailRowView), findsOneWidget);
      expect(find.byType(DiaryLongImageFull), findsNothing);

      // 从小图直接切到“折叠显示”：一步事务，稀疏删键。
      await _tapEmbedded(tester, find.byType(DiaryImageThumbnail).at(1));
      await tester.tap(find.text('折叠显示'));
      await tester.pumpAndSettle();
      await _settleImages(tester);
      expect(find.byType(DiaryLongImageFold), findsOneWidget);
      expect(
        _nodeAt(controller, 1).attributes.containsKey(kDiaryImageThumbnailKey),
        isFalse,
      );
      expect(
        _nodeAt(controller, 1).attributes.containsKey(kDiaryImageLongFullKey),
        isFalse,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'explicit per-image fold overrides global full mode and clears sparsely when restored',
    (tester) async {
      final source = (await tester.runAsync(() => _pngDataUri(300, 1500)))!;
      final controller = _controllerWithChildren([
        {
          'type': 'image',
          'data': {'url': source},
        },
      ]);
      addTearDown(controller.dispose);
      final originalJson = controller.contentJson;

      // 全局设为“完整显示”时，未标记的长图默认完整展开。
      await _pumpEditor(tester, controller, foldLongImages: false);
      expect(find.byType(DiaryLongImageFull), findsOneWidget);

      await _tapEmbedded(tester, find.byType(DiaryLongImageFull));
      expect(find.text('折叠显示'), findsOneWidget);
      expect(find.text('完整显示'), findsNothing);
      await tester.tap(find.text('折叠显示'));
      await tester.pumpAndSettle();
      await _settleImages(tester);
      expect(find.byType(DiaryLongImageFold), findsOneWidget);
      expect(
        _nodeAt(controller, 0).attributes[kDiaryImageLongFullKey],
        isFalse,
      );

      // 切回“完整显示”与全局一致时自动删键保持稀疏。
      await _tapEmbedded(tester, find.byType(DiaryLongImageFold));
      await tester.tap(find.text('完整显示'));
      await tester.pumpAndSettle();
      await _settleImages(tester);
      expect(find.byType(DiaryLongImageFull), findsOneWidget);
      expect(controller.contentJson, originalJson);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'read-only preview honors per-image full display alongside folded long images',
    (tester) async {
      final fullSource = (await tester.runAsync(() => _pngDataUri(300, 1200)))!;
      final foldSource = (await tester.runAsync(() => _pngDataUri(300, 1500)))!;
      final controller = _controllerWithChildren([
        {
          'type': 'image',
          'data': {'url': fullSource, kDiaryImageLongFullKey: true},
        },
        {
          'type': 'image',
          'data': {'url': foldSource},
        },
      ], readOnly: true);
      addTearDown(controller.dispose);
      final opened = <(String, bool)>[];

      await _pumpEditor(
        tester,
        controller,
        foldLongImages: true,
        onImageOpen: (source, hero) {
          opened.add((source, hero != null));
          hero?.dispose();
        },
      );

      expect(find.byType(DiaryLongImageFull), findsOneWidget);
      expect(find.byType(DiaryLongImageFold), findsOneWidget);
      expect(
        tester.getSize(find.byType(DiaryLongImageFull)),
        const Size(300, 1200),
      );
      expect(
        tester.getSize(find.byType(DiaryLongImageFold)),
        const Size(300, 450),
      );

      await tester.tap(find.byType(DiaryLongImageFull));
      await tester.pump();
      expect(opened.single, (fullSource, false));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'normal images and missing files do not show long-image fold/full menu actions',
    (tester) async {
      final normalPhoto = File(
        'assets/img/diary_card_samples/cafe.webp',
      ).absolute.path;
      final controller = _controllerWithChildren([
        {
          'type': 'image',
          'data': {'url': normalPhoto},
        },
        {
          'type': 'image',
          'data': {'url': '/nonexistent/missing_long.png'},
        },
      ]);
      addTearDown(controller.dispose);

      await _pumpEditor(tester, controller);

      await _tapEmbedded(tester, find.byType(DiaryEmbeddedImage).first);
      expect(find.text('显示为小图'), findsOneWidget);
      expect(find.text('完整显示'), findsNothing);
      expect(find.text('折叠显示'), findsNothing);
      Navigator.of(tester.element(find.byType(SimpleDialog))).pop();
      await tester.pumpAndSettle();

      await _tapEmbedded(tester, find.byType(DiaryImageFallback));
      expect(find.text('完整显示'), findsNothing);
      expect(find.text('折叠显示'), findsNothing);
      expect(find.text('显示为小图'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'resizing full long image preserves unset height and existing height limit without clamping',
    (tester) async {
      // 1. 纯 style 构造验证：height 为 null 时不新增也不改写已有 height。
      expect(diaryImageStyleWithSize(null, width: 220), 'width: 220.0; ');
      expect(
        diaryImageStyleWithSize('width: 300.0; height: 1200.0; ', width: 220),
        'width: 220.0; height: 1200.0; ',
      );
      expect(
        diaryImageStyleWithSize(
          'width: 300.0; height: 1200.0; ',
          width: 220,
          height: 500,
        ),
        'width: 220.0; height: 500.0; ',
      );

      final source = (await tester.runAsync(() => _pngDataUri(300, 1500)))!;
      final controller = _controllerWithChildren([
        {
          'type': 'image',
          'data': {'url': source, kDiaryImageLongFullKey: true},
        },
        {
          'type': 'image',
          'data': {
            'url': source,
            kDiaryImageLongFullKey: true,
            // 原有高度上限 1200 大于测试屏高 800：仅调宽度时不得被压低到 800。
            'style': 'width: 300.0; height: 1200.0; ',
          },
        },
      ]);
      addTearDown(controller.dispose);

      // 使用非虚拟列表包装以便在同一页点按两张图。
      await _pumpEditor(tester, controller, shrinkWrap: true);

      // 2. 原本无高度限制的完整长图：拖动宽度确认后仍无 height 字段，切回折叠不受高度压小。
      await _tapEmbedded(tester, find.byType(DiaryLongImageFull).first);
      await tester.tap(find.text('调整大小'));
      await tester.pumpAndSettle();
      expect(find.byType(Slider), findsOneWidget);
      await tester.drag(find.byType(Slider), const Offset(-60, 0));
      await tester.pumpAndSettle();
      await tester.tap(find.text('确认'));
      await tester.pumpAndSettle();

      final firstAttrs = _nodeAt(controller, 0).attributes;
      final firstLimits = diaryImageSizeLimits(firstAttrs);
      expect(firstLimits.width, isNotNull);
      expect(firstLimits.height, isNull);
      expect(
        diaryImageStyleOf(_nodeAt(controller, 0)),
        isNot(contains('height')),
      );

      // 3. 原本已有 height: 1200.0 的完整长图：仅调宽确认后必须原样保留 1200.0。
      await tester.scrollUntilVisible(
        find.byType(DiaryLongImageFull).last,
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await _tapEmbedded(tester, find.byType(DiaryLongImageFull).last);
      await tester.tap(find.text('调整大小'));
      await tester.pumpAndSettle();
      expect(find.byType(Slider), findsOneWidget);
      await tester.drag(find.byType(Slider), const Offset(-80, 0));
      await tester.pumpAndSettle();
      await tester.tap(find.text('确认'));
      await tester.pumpAndSettle();

      final secondAttrs = _nodeAt(controller, 1).attributes;
      final secondLimits = diaryImageSizeLimits(secondAttrs);
      expect(secondLimits.width, lessThan(300));
      expect(secondLimits.height, 1200.0);
      expect(tester.takeException(), isNull);
    },
  );
}
