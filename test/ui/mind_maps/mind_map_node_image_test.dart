import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/core/database/file_embed_codec.dart';
import 'package:node_diary/core/database/mind_map/mind_map_blocks.dart';
import 'package:node_diary/core/database/mind_map/mind_map_document.dart';
import 'package:node_diary/core/database/mind_map/mind_map_image.dart';
import 'package:node_diary/core/database/mind_map/mind_map_ops.dart';
import 'package:node_diary/core/database/mind_map/mind_map_text.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/diaries/export/diary_export_blocks.dart';
import 'package:node_diary/ui/mind_maps/controllers/mind_map_editing_controller.dart';
import 'package:node_diary/ui/mind_maps/controllers/mind_map_image_flow.dart';
import 'package:node_diary/ui/mind_maps/controllers/mind_map_io_flow.dart';
import 'package:node_diary/ui/mind_maps/controllers/mind_map_viewport_controller.dart';
import 'package:node_diary/ui/mind_maps/layout/mind_map_image_cache.dart';
import 'package:node_diary/ui/mind_maps/layout/mind_map_layout.dart';
import 'package:node_diary/ui/mind_maps/layout/mind_map_node_content.dart';
import 'package:node_diary/ui/mind_maps/layout/mind_map_text_cache.dart';
import 'package:node_diary/ui/mind_maps/sections/mind_map_node_sheets.dart';
import 'package:node_diary/ui/mind_maps/viewmodels/mind_map_frame.dart';
import 'package:node_diary/ui/mind_maps/viewmodels/mind_map_hit_test.dart';
import 'package:node_diary/ui/mind_maps/viewmodels/mind_map_look.dart';
import 'package:node_diary/ui/mind_maps/widgets/mind_map_canvas.dart';
import 'package:node_diary/ui/mind_maps/widgets/mind_map_outline_parts.dart';
import 'package:node_diary/ui/mind_maps/widgets/mind_map_outline_view.dart';
import 'package:node_diary/ui/mind_maps/widgets/mind_map_thumbnail.dart';
import 'package:node_diary/ui/widgets/long_image/long_image_cover_alignment.dart';
import 'package:path/path.dart' as p;

import '../../support/expressive_test_theme.dart';

/// 1×1 透明 PNG，用于真实文件解码与离屏 PNG 导出测试。
final List<int> _tinyPngBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+ip1sAAAAASUVORK5CYII=',
);

/// 导图节点图片（#542）：画布排版与命中、大纲展示与管理按钮、图片附加 / 替换 /
/// 移除与异常兜底、插入面板入口，以及大纲文档与离屏 PNG 导出。
void main() {
  MindMapDocument sampleDoc({required String imagePath}) {
    var doc = MindMapOps.replaceRoot(
      MindMapDocument.blank(),
      mindMapNodeFromOutline('Trip\n  Photo spot\n  Plain')!,
    );
    final photoId = doc.root.children.first.id;
    doc = MindMapOps.setImage(
      doc,
      photoId,
      MindMapNodeImage(url: imagePath, width: 800, height: 600),
    );
    doc = MindMapOps.updateNode(
      doc,
      photoId,
      (node) => node.copyWith(note: 'Sunset view', labels: <String>['Beach']),
    );
    return doc;
  }

  Future<File> writeTempPng() async {
    final dir = await Directory.systemTemp.createTemp('mind_map_img_test_');
    addTearDown(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });
    final file = File(p.join(dir.path, 'sample.png'));
    await file.writeAsBytes(_tinyPngBytes);
    return file;
  }

  test('mindMapCanvasImageSize handles normal ratio, long images and missing '
      'dimensions', () {
    // 常规 16:9 横图：贴最大宽 220，高度按比例 123.75 -> 124。
    final landscape = mindMapCanvasImageSize(
      const MindMapNodeImage(url: 'a.png', width: 1600, height: 900),
      maxWidth: 220,
    );
    expect(landscape.width, 220);
    expect(landscape.height, closeTo(124, 1));

    // 超长竖图（1:5，aspect < 1/3）：封顶成 4:5（宽 144、高 180），不把整棵树撑坏。
    final longImage = mindMapCanvasImageSize(
      const MindMapNodeImage(url: 'long.png', width: 400, height: 2000),
      maxWidth: 220,
    );
    expect(longImage.width, 144);
    expect(longImage.height, 180);

    // 缺失尺寸元数据：退回 4:3 默认盒（160×120）。
    final fallback = mindMapCanvasImageSize(
      const MindMapNodeImage(url: 'unknown.png'),
      maxWidth: 220,
    );
    expect(fallback, const Size(160, 120));
  });

  testWidgets('canvas layout includes node image rect and hit testing returns '
      'MindMapNodePart.image', (tester) async {
    final file = await tester.runAsync(writeTempPng);
    final doc = sampleDoc(imagePath: file!.path);
    final photoId = doc.root.children.first.id;
    final plainId = doc.root.children.last.id;

    late BuildContext captured;
    await tester.pumpWidget(
      MaterialApp(
        theme: expressiveTestTheme(Brightness.light),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) {
            captured = context;
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    await tester.pump();
    final look = MindMapLook.of(captured, doc);
    final texts = MindMapTextCache();
    final scene = layoutMindMap(doc, look.config(texts));

    final photoNode = scene.byId[photoId]!;
    final plainNode = scene.byId[plainId]!;
    expect(photoNode.content.image, isNotNull);
    expect(plainNode.content.image, isNull);
    expect(photoNode.rect.height, greaterThan(plainNode.rect.height + 80));

    // 图片位于正文行下方、标签行上方。
    final imageLocal = photoNode.content.image!.rect;
    expect(imageLocal.top, greaterThan(photoNode.content.textRect.bottom));
    expect(photoNode.content.labels, isNotEmpty);
    expect(
      photoNode.content.labels.first.$2.top,
      greaterThan(imageLocal.bottom),
    );

    final imageWorldCenter = photoNode.rect.topLeft + imageLocal.center;
    final hit = hitTestMindMap(MindMapFrame.still(scene), imageWorldCenter);
    expect(
      hit,
      isA<MindMapPartHit>()
          .having((h) => h.id, 'id', photoId)
          .having((h) => h.part, 'part', MindMapNodePart.image),
    );
  });

  testWidgets('canvas image tap selects first in interactive mode and opens '
      'directly in read-only mode', (tester) async {
    final file = await tester.runAsync(writeTempPng);
    final doc = sampleDoc(imagePath: file!.path);
    final photoId = doc.root.children.first.id;
    final controller = MindMapEditingController(doc);
    final viewport = MindMapViewportController();
    addTearDown(controller.dispose);
    addTearDown(viewport.dispose);
    final tappedParts = <(String, MindMapNodePart)>[];
    final canvasKey = GlobalKey<MindMapCanvasState>();

    Future<void> pump({required bool interactive}) async {
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: expressiveTestTheme(Brightness.light),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: MindMapCanvas(
                key: canvasKey,
                controller: controller,
                viewport: viewport,
                interactive: interactive,
                onNodePart: (id, part) => tappedParts.add((id, part)),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await pump(interactive: true);
    final rect = canvasKey.currentState!.screenRectOf(photoId)!;
    // 节点中下部是图片区域（上沿是文字行、下沿是标签）。
    final imageTap = Offset(rect.center.dx, rect.top + rect.height * 0.55);

    // 交互态未选中时：第一次点图片先选中节点，不立即全屏看图。
    await tester.tapAt(imageTap);
    await tester.pump();
    expect(controller.selectedId, photoId);
    expect(tappedParts, isEmpty);

    // 过双击窗口后再点：触发全屏看图。
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 350)),
    );
    await tester.tapAt(imageTap);
    await tester.pump();
    expect(tappedParts, <(String, MindMapNodePart)>[
      (photoId, MindMapNodePart.image),
    ]);

    // 只读态无需先选中，直接触发全屏看图。
    tappedParts.clear();
    controller.select(null);
    await pump(interactive: false);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 350)),
    );
    final roRect = canvasKey.currentState!.screenRectOf(photoId)!;
    final roImageTap = Offset(
      roRect.center.dx,
      roRect.top + roRect.height * 0.55,
    );
    await tester.tapAt(roImageTap);
    await tester.pump();
    expect(tappedParts, <(String, MindMapNodePart)>[
      (photoId, MindMapNodePart.image),
    ]);
  });

  testWidgets('outline view renders node image, opens viewer on tap, exposes '
      'manage button when editable and hides it when read-only', (
    tester,
  ) async {
    final file = await tester.runAsync(writeTempPng);
    var doc = sampleDoc(imagePath: file!.path);
    // 再加一个纯图片无文字节点，验证大纲与图片不会消失。
    final (withImgOnly, imgOnlyId) = MindMapOps.addChild(
      doc,
      doc.root.id,
      text: '',
    );
    doc = MindMapOps.setImage(
      withImgOnly,
      imgOnlyId!,
      MindMapNodeImage(url: file.path, width: 400, height: 300),
    );
    final photoId = doc.root.children.first.id;
    final parts = <(String, String)>[];

    Future<void> pump({required bool readOnly}) async {
      final controller = MindMapEditingController(doc, readOnly: readOnly);
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: expressiveTestTheme(Brightness.light),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: MindMapOutlineView(
                controller: controller,
                onNodePart: (id, part) => parts.add((id, part)),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await pump(readOnly: false);
    expect(find.byType(MindMapOutlineImage), findsNWidgets(2));
    // 右上角管理按钮存在 2 个（每张图片各一个）。
    final manageIcons = find.byWidgetPredicate(
      (w) => w is FaIcon && w.icon == FontAwesomeIcons.ellipsisVertical.data,
    );
    expect(manageIcons, findsNWidgets(2));

    // 点第一张图片本体（CoverCroppedImage）-> 触发 image（看图）。
    await tester.tap(find.byType(CoverCroppedImage).first);
    await tester.pump();
    expect(parts, <(String, String)>[(photoId, 'image')]);

    // 点第一张图片右上角管理按钮 -> 触发 image_manage。
    parts.clear();
    await tester.tap(manageIcons.first);
    await tester.pump();
    expect(parts, <(String, String)>[(photoId, 'image_manage')]);

    // 只读模式下隐藏管理按钮，仍可点图查看。
    parts.clear();
    await pump(readOnly: true);
    expect(find.byType(MindMapOutlineImage), findsNWidgets(2));
    expect(manageIcons, findsNothing);
    await tester.tap(find.byType(CoverCroppedImage).first);
    await tester.pump();
    expect(parts, <(String, String)>[(photoId, 'image')]);
  });

  testWidgets('manageMindMapNodeImage attaches, replaces, removes with undo '
      'and shows snackbar on import failure', (tester) async {
    final doc = MindMapOps.replaceRoot(
      MindMapDocument.blank(),
      mindMapNodeFromOutline('Trip\n  Photo spot')!,
    );
    final nodeId = doc.root.children.first.id;
    final controller = MindMapEditingController(doc);
    addTearDown(controller.dispose);

    late BuildContext hostContext;
    await tester.pumpWidget(
      MaterialApp(
        theme: expressiveTestTheme(Brightness.light),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Builder(
            builder: (context) {
              hostContext = context;
              return const SizedBox.shrink();
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 1. 附加图片（测试环境默认 Android，先弹来源面板：相册 / 拍照），可一步撤销与重做。
    final attachFuture = manageMindMapNodeImage(
      hostContext,
      controller,
      nodeId,
      picker: () async => PlatformFile(name: 'a.png', size: 10),
      importer: (_) async => const DiaryFileAttachment(
        path: 'diary_images/attached_1.png',
        name: 'a.png',
      ),
      resolveDimensions: (_) async => const Size(640, 480),
    );
    await tester.pumpAndSettle();
    expect(find.text('Choose from gallery'), findsOneWidget);
    expect(find.text('Take photo'), findsOneWidget);
    await tester.tap(find.text('Choose from gallery'));
    await tester.pumpAndSettle();
    await attachFuture;
    expect(
      mindMapImageOf(controller.document.index[nodeId]!),
      const MindMapNodeImage(
        url: 'diary_images/attached_1.png',
        width: 640,
        height: 480,
      ),
    );
    controller.undo();
    expect(mindMapImageOf(controller.document.index[nodeId]!), isNull);
    controller.redo();
    expect(
      mindMapImageOf(controller.document.index[nodeId]!)?.url,
      'diary_images/attached_1.png',
    );

    // 2. 已有图片时打开操作面板 -> 拍照替换图片。
    final replaceFuture = manageMindMapNodeImage(
      hostContext,
      controller,
      nodeId,
      capturer: () async => PlatformFile(name: 'b.png', size: 12),
      importer: (_) async => const DiaryFileAttachment(
        path: 'diary_images/replaced_2.png',
        name: 'b.png',
      ),
      resolveDimensions: (_) async => const Size(1200, 900),
    );
    await tester.pumpAndSettle();
    expect(find.text('View image'), findsOneWidget);
    await tester.tap(find.text('Take photo'));
    await tester.pumpAndSettle();
    await replaceFuture;
    expect(
      mindMapImageOf(controller.document.index[nodeId]!),
      const MindMapNodeImage(
        url: 'diary_images/replaced_2.png',
        width: 1200,
        height: 900,
      ),
    );

    // 3. 异常路径：导入失败时保留原图并弹出错误提示条。
    final failFuture = manageMindMapNodeImage(
      hostContext,
      controller,
      nodeId,
      picker: () async => PlatformFile(name: 'bad.png', size: 1),
      importer: (_) async => throw const FileSystemException('disk full'),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Choose from gallery'));
    await tester.pumpAndSettle();
    await failFuture;
    await tester.pump();
    expect(
      mindMapImageOf(controller.document.index[nodeId]!)?.url,
      'diary_images/replaced_2.png',
    );
    expect(find.text("Couldn't add the image."), findsOneWidget);

    // 4. 移除图片：可一步撤销恢复。
    final removeFuture = manageMindMapNodeImage(
      hostContext,
      controller,
      nodeId,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove image'));
    await tester.pumpAndSettle();
    await removeFuture;
    expect(mindMapImageOf(controller.document.index[nodeId]!), isNull);
    controller.undo();
    expect(
      mindMapImageOf(controller.document.index[nodeId]!)?.url,
      'diary_images/replaced_2.png',
    );
  });

  testWidgets('manageMindMapNodeImage skips camera source sheet on desktop', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final doc = MindMapDocument.blank(text: 'Desktop');
    final controller = MindMapEditingController(doc);
    addTearDown(controller.dispose);

    late BuildContext hostContext;
    await tester.pumpWidget(
      MaterialApp(
        theme: expressiveTestTheme(Brightness.light),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Builder(
            builder: (context) {
              hostContext = context;
              return const SizedBox.shrink();
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 桌面无图时直接打开系统选择器，不弹“拍照 / 相册”面板。
    await manageMindMapNodeImage(
      hostContext,
      controller,
      doc.root.id,
      picker: () async => PlatformFile(name: 'desktop.png', size: 16),
      importer: (_) async => const DiaryFileAttachment(
        path: 'diary_images/desktop_1.png',
        name: 'desktop.png',
      ),
      resolveDimensions: (_) async => const Size(500, 300),
    );
    expect(
      mindMapImageOf(controller.document.root)?.url,
      'diary_images/desktop_1.png',
    );

    // 桌面已有图时面板显示“Replace image”，不显示“Take photo”。
    final sheetFuture = manageMindMapNodeImage(
      hostContext,
      controller,
      doc.root.id,
      picker: () async => null,
    );
    await tester.pumpAndSettle();
    expect(find.text('Replace image'), findsOneWidget);
    expect(find.text('Take photo'), findsNothing);
    await tester.tap(find.text('Replace image'));
    await tester.pumpAndSettle();
    await sheetFuture;
  });

  testWidgets('insert sheet exposes Image alongside Checkbox, Link, Note, '
      'Stickers and Labels', (tester) async {
    final doc = MindMapDocument.blank(text: 'Root');
    final controller = MindMapEditingController(doc);
    addTearDown(controller.dispose);

    late BuildContext hostContext;
    await tester.pumpWidget(
      MaterialApp(
        theme: expressiveTestTheme(Brightness.light),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Builder(
            builder: (context) {
              hostContext = context;
              return const SizedBox.shrink();
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    showMindMapInsertSheet(hostContext, controller, doc.root.id);
    await tester.pumpAndSettle();

    expect(find.text('Image'), findsOneWidget);
    expect(find.text('Checkbox'), findsOneWidget);
    expect(find.text('Link'), findsOneWidget);
    expect(find.text('Note'), findsOneWidget);
    expect(find.text('Stickers'), findsOneWidget);
    expect(find.text('Labels'), findsOneWidget);
  });

  testWidgets('outline export includes node images (including root and '
      'image-only topics) and renderMindMapPng succeeds with real PNG files', (
    tester,
  ) async {
    final file = await tester.runAsync(writeTempPng);
    var doc = sampleDoc(imagePath: file!.path);
    doc = MindMapOps.setImage(
      doc,
      doc.root.id,
      MindMapNodeImage(url: file.path, width: 100, height: 100),
    );
    final (d2, imgOnlyId) = MindMapOps.addChild(doc, doc.root.id, text: '');
    doc = MindMapOps.setImage(
      d2,
      imgOnlyId!,
      MindMapNodeImage(url: file.path, width: 200, height: 150),
    );

    final blocks = ExportBlockParser.parseDocument(<String, Object?>{
      'document': <String, Object?>{
        'type': 'page',
        'children': <Object?>[mindMapBlockNode(doc)],
      },
    });
    expect(
      blocks.map((b) => (b.kind, b.indent, b.plainText, b.source)),
      <(ExportBlockKind, int, String, String?)>[
        (ExportBlockKind.paragraph, 0, 'Trip', null),
        (ExportBlockKind.image, 0, '', file.path),
        (ExportBlockKind.bullet, 0, 'Photo spot', null),
        (ExportBlockKind.image, 0, '', file.path),
        (ExportBlockKind.bullet, 0, 'Plain', null),
        (ExportBlockKind.image, 0, '', file.path),
      ],
    );

    // 导图日记（不重输出中心主题文字）仍保留中心主题图片。
    final outlineOnly = ExportBlockParser.parseMindMapOutline(doc);
    expect(outlineOnly.first.kind, ExportBlockKind.image);
    expect(outlineOnly.first.source, file.path);

    late BuildContext captured;
    await tester.pumpWidget(
      MaterialApp(
        theme: expressiveTestTheme(Brightness.light),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) {
            captured = context;
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    final png = await tester.runAsync(() => renderMindMapPng(captured, doc));
    expect(png, isNotNull);
    expect(png!.length, greaterThan(100));
    // PNG 魔数：\x89PNG
    expect(png.sublist(0, 4), <int>[0x89, 0x50, 0x4E, 0x47]);
  });

  testWidgets('MindMapImageCache and MindMapThumbnail stay stable without '
      'repaint thrashing when more than maxEntries images are visible', (
    tester,
  ) async {
    final dir = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('mind_map_25_imgs_'),
    ))!;
    addTearDown(() async {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
    final paths = <String>[];
    await tester.runAsync(() async {
      for (var i = 0; i < 25; i++) {
        final file = File(p.join(dir.path, 'img_$i.png'));
        await file.writeAsBytes(_tinyPngBytes);
        paths.add(file.path);
      }
    });

    final cache = MindMapImageCache(maxEntries: 24, maxExtent: 128);
    addTearDown(cache.dispose);
    var notifications = 0;
    cache.addListener(() => notifications++);

    // 第 1 帧请求 25 张有效图：准入前 24 张，第 25 张保留占位不挤掉前 24 张。
    List<ui.Image?> paintFrame() {
      cache.beginFrame();
      return <ui.Image?>[for (final path in paths) cache.resolve(path)];
    }

    await tester.runAsync(() async {
      paintFrame();
      final deadline = DateTime.now().add(const Duration(seconds: 5));
      while (DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 30));
        final probe = paintFrame();
        if (probe.take(24).every((img) => img != null)) break;
      }
    });
    await tester.pump();

    final afterLoadNotifications = notifications;
    final frame2 = paintFrame();
    expect(frame2.take(24).every((img) => img != null), isTrue);
    expect(frame2[24], isNull);
    await tester.pump();
    final frame3 = paintFrame();
    expect(frame3.take(24).every((img) => img != null), isTrue);
    expect(frame3[24], isNull);
    await tester.pump();
    // 连续重绘不再淘汰或触发任何额外通知。
    expect(notifications, afterLoadNotifications);

    // 即使所有 25 张图均已命中 Flutter 全局 imageCache（同步回调路径），新建缓存
    // 同样只准入 24 张且不触发循环淘汰或重绘通知。
    final syncCache = MindMapImageCache(maxEntries: 24, maxExtent: 128);
    addTearDown(syncCache.dispose);
    var syncNotifications = 0;
    syncCache.addListener(() => syncNotifications++);
    syncCache.beginFrame();
    final syncFrame1 = <ui.Image?>[
      for (final path in paths) syncCache.resolve(path),
    ];
    expect(syncFrame1.take(24).every((img) => img != null), isTrue);
    expect(syncFrame1[24], isNull);
    await tester.pump();
    syncCache.beginFrame();
    final syncFrame2 = <ui.Image?>[
      for (final path in paths) syncCache.resolve(path),
    ];
    expect(syncFrame2.take(24).every((img) => img != null), isTrue);
    expect(syncFrame2[24], isNull);
    await tester.pump();
    expect(syncNotifications, 0);

    // MindMapThumbnail 带 25 张有效图时可稳定收敛，不陷入持续重绘。
    var doc = MindMapDocument.blank(text: 'Gallery');
    for (var i = 0; i < 25; i++) {
      final (next, id) = MindMapOps.addChild(doc, doc.root.id, text: 'N$i');
      doc = MindMapOps.setImage(
        next,
        id!,
        MindMapNodeImage(url: paths[i], width: 100, height: 100),
      );
    }
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: expressiveTestTheme(Brightness.light),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SizedBox(
              width: 360,
              height: 240,
              child: MindMapThumbnail(document: doc),
            ),
          ),
        ),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 150)),
    );
    await tester.pumpAndSettle();
  });

  testWidgets('preloadMindMapImages skips collapsed branches and enforces '
      'layout output sizing and total pixel budget', (tester) async {
    final dir = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('mind_map_export_budget_'),
    ))!;
    addTearDown(() async {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
    final visiblePath = p.join(dir.path, 'visible.png');
    final hiddenPath = p.join(dir.path, 'hidden.png');
    await tester.runAsync(() async {
      await File(visiblePath).writeAsBytes(_tinyPngBytes);
      await File(hiddenPath).writeAsBytes(_tinyPngBytes);
    });

    var doc = MindMapDocument.blank(text: 'Root');
    final (d1, branchId) = MindMapOps.addChild(
      doc,
      doc.root.id,
      text: 'Branch',
    );
    final (d2, hiddenChildId) = MindMapOps.addChild(
      d1,
      branchId!,
      text: 'Hidden',
    );
    doc = MindMapOps.setImage(
      d2,
      branchId,
      MindMapNodeImage(url: visiblePath, width: 1000, height: 1000),
    );
    doc = MindMapOps.setImage(
      doc,
      hiddenChildId!,
      MindMapNodeImage(url: hiddenPath, width: 1000, height: 1000),
    );
    doc = MindMapOps.setCollapsed(doc, branchId, true);

    late BuildContext captured;
    await tester.pumpWidget(
      MaterialApp(
        theme: expressiveTestTheme(Brightness.light),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) {
            captured = context;
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    await tester.pump();
    final texts = MindMapTextCache();
    addTearDown(texts.dispose);
    final scene = layoutMindMap(
      doc,
      MindMapLook.of(captured, doc).config(texts),
    );

    // 收起分支中的图片不出现在导出计划中，也不参与预解码。
    final plan = planMindMapExportImages(scene, scale: 1);
    expect(plan.map((req) => req.url), <String>[visiblePath]);
    expect(plan.single.width, lessThan(1024));
    expect(plan.single.height, lessThan(1024));

    final preloaded = (await tester.runAsync(
      () => preloadMindMapImages(scene, scale: 1),
    ))!;
    addTearDown(() => disposePreloadedMindMapImages(preloaded));
    expect(preloaded.keys, <String>[visiblePath]);
    expect(preloaded.containsKey(hiddenPath), isFalse);

    // 100 张可见方图在严格总像素预算下自动收紧每张解码边界，总像素不超上限。
    var huge = MindMapDocument.blank(text: 'Many');
    for (var i = 0; i < 100; i++) {
      final (next, id) = MindMapOps.addChild(huge, huge.root.id, text: 'T$i');
      huge = MindMapOps.setImage(
        next,
        id!,
        MindMapNodeImage(url: '/fake/img_$i.png', width: 2048, height: 2048),
      );
    }
    final hugeScene = layoutMindMap(
      huge,
      MindMapLook.of(captured, huge).config(texts),
    );
    const budget = 1024 * 1024;
    final budgeted = planMindMapExportImages(
      hugeScene,
      scale: 2,
      maxTotalPixels: budget,
    );
    expect(budgeted, hasLength(100));
    final totalPlannedPixels = budgeted.fold<int>(
      0,
      (sum, req) => sum + req.pixels,
    );
    expect(totalPlannedPixels, lessThanOrEqualTo(budget));
  });

  testWidgets('manageMindMapNodeImage reuses Android camera error '
      'classification for permission denied and camera unavailable', (
    tester,
  ) async {
    final doc = MindMapDocument.blank(text: 'Camera');
    final controller = MindMapEditingController(doc);
    addTearDown(controller.dispose);
    late BuildContext hostContext;
    await tester.pumpWidget(
      MaterialApp(
        theme: expressiveTestTheme(Brightness.light),
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Builder(
            builder: (context) {
              hostContext = context;
              return const SizedBox.shrink();
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final l10n = hostContext.l10n;

    // 1. 相机权限被拒 -> 提示相机权限提示而非通用导入失败。
    final denied = manageMindMapNodeImage(
      hostContext,
      controller,
      doc.root.id,
      capturer: () async =>
          throw PlatformException(code: 'camera_permission_denied'),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Take photo'));
    await tester.pumpAndSettle();
    await denied;
    await tester.pump();
    expect(find.text(l10n.diaryMediaCameraPermissionDenied), findsOneWidget);
    ScaffoldMessenger.of(hostContext).clearSnackBars();
    await tester.pump();

    // 2. 设备没有可用相机 -> 提示相机不可用。
    final unavailable = manageMindMapNodeImage(
      hostContext,
      controller,
      doc.root.id,
      capturer: () async => throw PlatformException(code: 'camera_unavailable'),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Take photo'));
    await tester.pumpAndSettle();
    await unavailable;
    await tester.pump();
    expect(find.text(l10n.diaryMediaCameraUnavailable), findsOneWidget);
    ScaffoldMessenger.of(hostContext).clearSnackBars();
    await tester.pump();

    // 3. 选择器权限被拒 -> 提示读取权限提示。
    final galleryDenied = manageMindMapNodeImage(
      hostContext,
      controller,
      doc.root.id,
      picker: () async => throw PlatformException(code: 'permission_denied'),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Choose from gallery'));
    await tester.pumpAndSettle();
    await galleryDenied;
    await tester.pump();
    expect(find.text(l10n.diaryMediaImportPermissionDenied), findsOneWidget);
  });
}
