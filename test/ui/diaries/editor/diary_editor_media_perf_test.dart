import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:appflowy_editor/appflowy_editor.dart' as af;
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/database/diary_blocks/diary_blocks_media.dart';
import 'package:node_diary/core/database/diary_blocks/diary_blocks_schema.dart';
import 'package:node_diary/core/services/diary_typography.dart';
import 'package:node_diary/core/services/image_dimensions.dart';
import 'package:node_diary/core/services/lan_sync/sync/sync_media_index.dart';
import 'package:node_diary/core/services/live_photo_packer.dart';
import 'package:node_diary/core/services/live_photo_service.dart';
import 'package:node_diary/core/services/storage/media_compressor.dart';
import 'package:node_diary/core/services/video_poster_cache.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/diaries/controllers/diary_editor_controller.dart';
import 'package:node_diary/ui/diaries/models/diary_code_block/diary_code_block_style.dart';
import 'package:node_diary/ui/diaries/models/diary_toolbar_preferences.dart';
import 'package:node_diary/ui/diaries/providers/diary_code_block_style_provider.dart';
import 'package:node_diary/ui/diaries/viewmodels/diary_preview_view_data.dart';
import 'package:node_diary/ui/diaries/viewmodels/diary_text_appearance.dart';
import 'package:node_diary/ui/diaries/widgets/diary_editor/diary_block_selection_layer.dart';
import 'package:node_diary/ui/diaries/widgets/diary_editor/diary_editor.dart';
import 'package:node_diary/ui/diaries/widgets/diary_editor/diary_thumbnail_reorder_cell.dart';
import 'package:node_diary/ui/diaries/widgets/diary_editor/diary_thumbnail_row.dart';
import 'package:node_diary/ui/diaries/widgets/diary_embedded_image.dart';
import 'package:node_diary/ui/diaries/widgets/diary_toolbar_config.dart';
import 'package:node_diary/ui/diaries/widgets/diary_video_player.dart';
import 'package:node_diary/ui/todos/viewmodels/diary_todo_items.dart';
import 'package:node_diary/ui/widgets/live_photo/live_photo_source_builder.dart';
import 'package:node_diary/ui/widgets/long_image/long_image_source_builder.dart';
import 'package:path/path.dart' as p;

import '../../../support/expressive_test_theme.dart';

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
  ...List<int>.filled(24, 7),
]);

class _CodeStyle extends DiaryCodeBlockStyleNotifier {
  @override
  DiaryCodeBlockStyle build() => DiaryCodeBlockStyle.defaults;
}

Map<String, Object?> _p(String text) => {
  'type': 'paragraph',
  'data': {
    'delta': [
      if (text.isNotEmpty) {'insert': text},
    ],
  },
};

Map<String, Object?> _img(String name, {bool thumbnail = false}) => {
  'type': 'image',
  'data': {
    'url': '/missing/$name.jpg',
    if (thumbnail) kDiaryImageThumbnailKey: true,
  },
};

Map<String, Object?> _vid(String name) => {
  'type': 'video',
  'data': {'url': '/missing/$name.mp4'},
};

DiaryEditorController _doc(List<Map<String, Object?>> blocks) =>
    DiaryEditorController.fromContent(
      jsonEncode({
        'document': {'type': 'page', 'children': blocks},
      }),
    );

void main() {
  const appearance = DiaryTextAppearance(typography: DiaryTypography());

  setUp(() {
    ImageDimensions.debugReset();
    LivePhotoService.debugReset();
  });

  tearDown(() {
    LivePhotoService.debugReset();
    ImageDimensions.debugReset();
  });

  Future<void> pumpEditor(
    WidgetTester tester,
    DiaryEditorController controller, {
    FocusNode? focusNode,
  }) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          diaryCodeBlockStyleProvider.overrideWith(() => _CodeStyle()),
        ],
        child: MaterialApp(
          theme: expressiveTestTheme(Brightness.light),
          locale: const Locale('zh'),
          localizationsDelegates: const [
            ...AppLocalizations.localizationsDelegates,
            af.AppFlowyEditorLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: DiaryEditor(
              controller: controller,
              appearance: appearance,
              focusNode: focusNode,
              videoPosters: VideoPosterCache(
                compressor: const UnsupportedMediaCompressor(),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'inserting paragraphs does not rebuild unaffected image, video, or thumbnail row widgets',
    (tester) async {
      final controller = _doc([
        _p('intro'),
        _img('full_1'),
        _img('t1', thumbnail: true),
        _img('t2', thumbnail: true),
        _img('t3', thumbnail: true),
        _vid('clip_1'),
        _p('tail'),
      ]);
      addTearDown(controller.dispose);
      await pumpEditor(tester, controller);

      expect(find.byType(DiaryEmbeddedImage), findsNWidgets(4));
      expect(find.byType(DiaryThumbnailRowView), findsOneWidget);
      expect(find.byType(DiaryVideoPlayer), findsOneWidget);

      // 平时不拖动小图时，格子不创建 Opacity 拖动包装层。
      final idleCells = find.byType(DiaryThumbnailReorderCell);
      expect(idleCells, findsNWidgets(3));
      expect(
        find.descendant(of: idleCells, matching: find.byType(Opacity)),
        findsNothing,
      );

      var mediaRebuilds = 0;
      var rowRebuilds = 0;
      debugOnRebuildDirtyWidget = (Element element, bool builtOnce) {
        final w = element.widget;
        if (w is DiaryEmbeddedImage || w is DiaryVideoPlayer) {
          mediaRebuilds++;
        } else if (w is DiaryThumbnailRowView) {
          rowRebuilds++;
        }
      };
      addTearDown(() => debugOnRebuildDirtyWidget = null);

      // 1) 普通打字 + 在媒体之后回车插入新段落 + 其他图片 AI 描述态变化：
      //    既有的大图、小图排与视频卡全部零重建。
      final imageElementsBefore = find
          .byType(DiaryEmbeddedImage)
          .evaluate()
          .toList(growable: false);
      final videoElementBefore = tester.element(find.byType(DiaryVideoPlayer));
      final intro = controller.document.root.children.first;
      controller.apply(controller.state.transaction..insertText(intro, 5, '!'));
      await tester.pump();
      controller.apply(
        controller.state.transaction
          ..insertNode([7], af.paragraphNode(text: 'after tail')),
      );
      await tester.pump();
      controller.describingImageNodeIds.value = const <String>{'other-node'};
      await tester.pump();
      expect(mediaRebuilds, 0);
      expect(rowRebuilds, 0);

      // 2) 在媒体之前插入段落导致虚拟列表下标平移时，每个媒体块的 State 与
      //    Element 经 node.key 完整保留（不卸载重初始化，不丢封面与缓存）。
      debugOnRebuildDirtyWidget = null;
      controller.apply(
        controller.state.transaction
          ..insertNode([1], af.paragraphNode(text: 'new line')),
      );
      await tester.pump();

      final imageElementsAfter = find
          .byType(DiaryEmbeddedImage)
          .evaluate()
          .toList(growable: false);
      expect(imageElementsAfter, hasLength(imageElementsBefore.length));
      for (var i = 0; i < imageElementsBefore.length; i++) {
        expect(
          identical(imageElementsAfter[i], imageElementsBefore[i]),
          isTrue,
        );
      }
      expect(
        identical(
          tester.element(find.byType(DiaryVideoPlayer)),
          videoElementBefore,
        ),
        isTrue,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'scrolling with an active caret does not rebuild DiaryBlockSelectionLayer',
    (tester) async {
      final focus = FocusNode();
      addTearDown(focus.dispose);
      final controller = _doc([
        for (var i = 0; i < 30; i++) _p('paragraph line $i'),
      ]);
      addTearDown(controller.dispose);
      controller.select(
        af.Selection.collapsed(af.Position(path: [0], offset: 2)),
      );
      await pumpEditor(tester, controller, focusNode: focus);
      focus.requestFocus();
      await tester.pump();
      await tester.pump();

      var selectionLayerRebuilds = 0;
      debugOnRebuildDirtyWidget = (Element element, bool builtOnce) {
        if (element.widget is DiaryBlockSelectionLayer) {
          selectionLayerRebuilds++;
        }
      };
      addTearDown(() => debugOnRebuildDirtyWidget = null);

      final scrollable = tester.state<ScrollableState>(
        find.byType(Scrollable).first,
      );
      for (final offset in <double>[40, 80, 120, 160]) {
        scrollable.position.jumpTo(offset);
        await tester.pump(const Duration(milliseconds: 16));
      }
      debugOnRebuildDirtyWidget = null;

      expect(selectionLayerRebuilds, 0);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(Duration.zero);
    },
  );

  testWidgets(
    'DiaryEditorController caches activeAttributes and toolbar buttons skip rebuilds when state is unchanged',
    (tester) async {
      final controller = _doc([_p('hello')]);
      addTearDown(controller.dispose);
      controller.select(
        af.Selection.collapsed(af.Position(path: [0], offset: 5)),
      );

      final firstActive = controller.activeAttributes;
      final secondActive = controller.activeAttributes;
      expect(identical(firstActive, secondActive), isTrue);

      controller.format('bold', true);
      final boldActive = controller.activeAttributes;
      expect(identical(boldActive, firstActive), isFalse);
      expect(boldActive['bold'], isTrue);

      controller.format('bold', null);
      await tester.pumpWidget(
        MaterialApp(
          theme: expressiveTestTheme(Brightness.light),
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Row(
              children: [
                buildDiaryToolbarItem(
                  tester.element(find.byType(View)),
                  DiaryToolbarItem.bold,
                  controller,
                ),
                buildDiaryToolbarItem(
                  tester.element(find.byType(View)),
                  DiaryToolbarItem.image,
                  controller,
                  onMediaPressed: (_) {},
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      var iconButtonRebuilds = 0;
      debugOnRebuildDirtyWidget = (Element element, bool builtOnce) {
        if (element.widget is IconButton) iconButtonRebuilds++;
      };
      addTearDown(() => debugOnRebuildDirtyWidget = null);

      // 连续输入普通字符：粗体按钮与静态插图按钮状态均未变化，零重建。
      final para = controller.document.root.children.first;
      controller.apply(controller.state.transaction..insertText(para, 5, 'a'));
      await tester.pump();
      controller.apply(controller.state.transaction..insertText(para, 6, 'b'));
      await tester.pump();
      expect(iconButtonRebuilds, 0);

      // 切换粗体：只有粗体按钮重建。
      controller.toggle('bold');
      await tester.pump();
      debugOnRebuildDirtyWidget = null;
      expect(iconButtonRebuilds, greaterThan(0));
    },
  );

  test(
    'LivePhotoService reuses worker, detects live photos, and respects offscreen cancellation',
    () async {
      final dir = await Directory.systemTemp.createTemp('jotsy_live_worker_');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      final staticJpg = File(p.join(dir.path, 'static.jpg'))
        ..writeAsBytesSync(_validTinyJpeg);
      final motionJpg = File(p.join(dir.path, 'motion.jpg'))
        ..writeAsBytesSync(
          packMotionPhotoJpegBytes(
            stillJpegBytes: _validTinyJpeg,
            videoBytes: _testMp4(),
          )!,
        );

      // 已取消的探测不落缓存，回到视口后再探测仍可正常命中。
      expect(
        await LivePhotoService.resolve(
          motionJpg.path,
          isStillNeeded: () => false,
        ),
        isNull,
      );
      expect(LivePhotoService.isResolved(motionJpg.path), isFalse);

      expect(
        await ImageDimensions.resolve(
          staticJpg.path,
          isStillNeeded: () => false,
        ),
        isNull,
      );
      expect(ImageDimensions.isResolved(staticJpg.path), isFalse);

      final results = await Future.wait([
        LivePhotoService.resolve(staticJpg.path),
        LivePhotoService.resolve(motionJpg.path),
      ]);
      expect(results[0], isNull);
      expect(results[1], isNotNull);
      expect(LivePhotoService.isResolved(staticJpg.path), isTrue);
      expect(LivePhotoService.isResolved(motionJpg.path), isTrue);
    },
  );

  test(
    'DiaryPreviewViewData precomputed bodyImages and todoItems match JSON decode',
    () {
      final content = jsonEncode({
        'document': {
          'type': 'page',
          'children': [
            _img('first'),
            {
              'type': 'todo_list',
              'data': {
                'checked': true,
                'delta': [
                  {'insert': 'Buy milk'},
                ],
              },
            },
            _img('second'),
          ],
        },
      });
      final now = DateTime(2026, 12, 4);
      final diary = Diary(
        id: 1,
        diaryId: 'd1',
        title: 't',
        content: content,
        contentText: 'Buy milk',
        cover: '/cover.jpg',
        metadata: '{}',
        createdAt: now,
        updatedAt: now,
        isArchived: false,
        isDeleted: false,
        isPinned: false,
      );

      final decoded = DiaryPreviewViewData.resolve(diary);
      final fast = DiaryPreviewViewData.resolve(
        diary,
        bodyImages: const <String>['/missing/first.jpg', '/missing/second.jpg'],
        todoItems: const <DiaryTodoItem>[
          DiaryTodoItem(text: 'Buy milk', checked: true),
        ],
      );

      expect(fast.images, decoded.images);
      expect(fast.todoItems.length, decoded.todoItems.length);
      expect(fast.todoItems.first.text, decoded.todoItems.first.text);
      expect(fast.todoItems.first.checked, decoded.todoItems.first.checked);
    },
  );

  test(
    'syncSha256OfFile hashes large files (>= 256 KB) accurately off the UI isolate',
    () async {
      final dir = await Directory.systemTemp.createTemp('jotsy_sha256_large_');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      final bytes = Uint8List(300 * 1024);
      for (var i = 0; i < bytes.length; i++) {
        bytes[i] = i & 0xFF;
      }
      final file = File(p.join(dir.path, 'large.bin'))..writeAsBytesSync(bytes);
      expect(await syncSha256OfFile(file), sha256.convert(bytes).toString());
    },
  );

  testWidgets(
    'undo and redo toolbar buttons refresh immediately after selection-preserving transactions',
    (tester) async {
      final controller = _doc([_vid('clip'), _p('Hello')]);
      addTearDown(controller.dispose);
      controller.state.disableSealTimer = true;

      await tester.pumpWidget(
        MaterialApp(
          theme: expressiveTestTheme(Brightness.light),
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (context) => Row(
                children: [
                  buildDiaryToolbarItem(
                    context,
                    DiaryToolbarItem.undo,
                    controller,
                  ),
                  buildDiaryToolbarItem(
                    context,
                    DiaryToolbarItem.redo,
                    controller,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      IconButton undoButton() =>
          tester.widgetList<IconButton>(find.byType(IconButton)).first;
      IconButton redoButton() =>
          tester.widgetList<IconButton>(find.byType(IconButton)).last;

      expect(undoButton().onPressed, isNull);
      expect(redoButton().onPressed, isNull);

      // 首次编辑采用保留选区的事务（如切换视频小图或调整宽度），之后不会再触发选区通知。
      final videoNode = controller.document.root.children.first;
      controller.apply(
        controller.state.transaction
          ..updateNode(videoNode, {kDiaryImageThumbnailKey: true}),
        updateSelection: false,
      );
      await tester.pump();
      expect(undoButton().onPressed, isNotNull);
      expect(redoButton().onPressed, isNull);

      // 撤销后撤销按钮恢复置灰、重做按钮立刻可用。
      controller.undo();
      await tester.pump();
      expect(undoButton().onPressed, isNull);
      expect(redoButton().onPressed, isNotNull);

      // 重做后撤销按钮重新可用、重做按钮恢复置灰。
      controller.redo();
      await tester.pump();
      expect(undoButton().onPressed, isNotNull);
      expect(redoButton().onPressed, isNull);

      // restoreContent 同步清空撤销/重做栈后，两颗按钮都回到不可用。
      controller.restoreContent(
        jsonEncode({
          'document': {
            'type': 'page',
            'children': [_p('Restored')],
          },
        }),
      );
      await tester.pump();
      expect(undoButton().onPressed, isNull);
      expect(redoButton().onPressed, isNull);
    },
  );

  testWidgets(
    'LongImageSourceBuilder and LivePhotoSourceBuilder apply probe results even if clearCache runs mid-flight',
    (tester) async {
      final dir = Directory.systemTemp.createTempSync('jotsy_clear_mid_');
      addTearDown(() {
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });
      final motionJpg = File(p.join(dir.path, 'motion.jpg'))
        ..writeAsBytesSync(
          packMotionPhotoJpegBytes(
            stillJpegBytes: _validTinyJpeg,
            videoBytes: _testMp4(),
          )!,
        );

      LongImageSnapshot? latestImage;
      var liveDetected = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Column(
            children: [
              LongImageSourceBuilder(
                source: motionJpg.path,
                builder: (_, snapshot) {
                  latestImage = snapshot;
                  return const SizedBox.shrink();
                },
              ),
              LivePhotoSourceBuilder(
                source: motionJpg.path,
                builder: (_, metadata) {
                  liveDetected = metadata != null;
                  return const SizedBox.shrink();
                },
              ),
            ],
          ),
        ),
      );
      // 模拟探测进行中前台收到内存压力并清空内存缓存：已发出的可见探测仍应完成并交付给组件。
      ImageDimensions.clearCache();
      LivePhotoService.clearCache();

      for (var i = 0; i < 60; i++) {
        if ((latestImage?.sizeResolved ?? false) && liveDetected) break;
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump();
      }
      expect(latestImage?.sizeResolved, isTrue);
      expect(latestImage?.size, const Size(1, 1));
      expect(liveDetected, isTrue);
    },
  );

  test(
    'extractDiaryImageSources and diaryTodoItems handle JSON Unicode-escaped block types',
    () {
      const escapedImageJson =
          r'{"document":{"type":"page","children":[{"type":"\u0069mage","data":{"url":"/escaped.jpg"}}]}}';
      expect(extractDiaryImageSources(escapedImageJson).toList(), <String>[
        '/escaped.jpg',
      ]);

      const escapedTodoJson =
          r'{"document":{"type":"page","children":[{"type":"\u0074odo_list","data":{"checked":true,"delta":[{"insert":"Escaped todo"}]}}]}}';
      final todos = diaryTodoItems(escapedTodoJson);
      expect(todos.length, 1);
      expect(todos.first.text, 'Escaped todo');
      expect(todos.first.checked, isTrue);

      const escapedQuillTodoJson =
          r'[{"insert":"Legacy todo"},{"insert":"\n","attributes":{"list":"\u0063hecked"}}]';
      final legacyTodos = diaryTodoItems(escapedQuillTodoJson);
      expect(legacyTodos.length, 1);
      expect(legacyTodos.first.text, 'Legacy todo');
      expect(legacyTodos.first.checked, isTrue);
    },
  );

  test(
    'LivePhotoService.debugReset during worker startup completes pending calls without leaking permits',
    () async {
      final dir = await Directory.systemTemp.createTemp('jotsy_worker_reset_');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      final files = List<File>.generate(
        6,
        (i) => File(p.join(dir.path, 'motion_$i.jpg'))
          ..writeAsBytesSync(
            packMotionPhotoJpegBytes(
              stillJpegBytes: _validTinyJpeg,
              videoBytes: _testMp4(),
            )!,
          ),
      );

      // 首次探测刚发起（尚在 Isolate.spawn / SendPort 握手阶段）立刻调用 debugReset：
      // 握手必须被中断结束，不能挂死或泄露并发许可。
      final aborted = <Future<Object?>>[
        for (final file in files) LivePhotoService.resolve(file.path),
      ];
      LivePhotoService.debugReset();
      await Future.wait(aborted).timeout(const Duration(seconds: 3));

      // 重置后并发超过上限（4）的探测全部正常完成，证明并发许可已全部归还且新 worker 正常。
      final recovered = await Future.wait([
        for (final file in files) LivePhotoService.resolve(file.path),
      ]).timeout(const Duration(seconds: 5));
      for (final metadata in recovered) {
        expect(metadata, isNotNull);
      }
    },
  );
}
