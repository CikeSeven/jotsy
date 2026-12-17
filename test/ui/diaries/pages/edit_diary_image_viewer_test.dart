import 'dart:convert';
import 'dart:io';

import 'package:appflowy_editor/appflowy_editor.dart' as af;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/database/diary_blocks/diary_blocks_schema.dart';
import 'package:node_diary/core/services/app_service.dart';
import 'package:node_diary/core/services/day_photo_library.dart';
import 'package:node_diary/core/services/image_dimensions.dart';
import 'package:node_diary/core/services/settings_service.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/diaries/controllers/diary_image_embed_actions.dart';
import 'package:node_diary/ui/diaries/models/diary_edit_prefs.dart';
import 'package:node_diary/ui/diaries/models/diary_image_embed_data.dart';
import 'package:node_diary/ui/diaries/models/new_diary_draft.dart';
import 'package:node_diary/ui/diaries/pages/edit_diary_page.dart';
import 'package:node_diary/ui/diaries/viewmodels/diary_text_appearance.dart';
import 'package:node_diary/ui/diaries/widgets/diary_embedded_image.dart';
import 'package:node_diary/ui/diaries/widgets/diary_image_options_menu.dart';
import 'package:node_diary/ui/diaries/widgets/diary_reading_editor/diary_reading_cover.dart';
import 'package:node_diary/ui/diaries/widgets/publish_diary_preview.dart';
import 'package:node_diary/ui/widgets/image_viewer_page.dart';
import 'package:node_diary/ui/widgets/image_viewer_page_counter.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import '../../../support/diary_content_test_helpers.dart';
import '../../../support/expressive_test_theme.dart';
import '../../../support/fake_day_photo_library.dart';

void main() {
  const pathProvider = MethodChannel('plugins.flutter.io/path_provider');
  late Directory appRoot;
  late Directory imageDir;
  late AppDatabase database;
  late SettingsService settings;

  setUp(() async {
    ImageDimensions.debugReset();
    appRoot = await Directory.systemTemp.createTemp('jotsy_edit_viewer_app_');
    imageDir = await Directory.systemTemp.createTemp('jotsy_edit_viewer_img_');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathProvider, (_) async => appRoot.path);
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathProvider, null);
    await appRoot.delete(recursive: true);
    await imageDir.delete(recursive: true);
  });

  Future<String> writeTestImage(WidgetTester tester, String name) async {
    return (await tester.runAsync(() async {
      final file = File(p.join(imageDir.path, '$name.png'));
      await file.writeAsBytes(distinctTinyPng(name));
      return file.path;
    }))!;
  }

  String docWithImages(List<String> urls, {bool thumbnail = false}) =>
      jsonEncode(<String, Object?>{
        'document': <String, Object?>{
          'type': 'page',
          'children': <Map<String, Object?>>[
            <String, Object?>{
              'type': 'paragraph',
              'data': <String, Object?>{
                'delta': <Map<String, Object?>>[
                  <String, Object?>{'insert': 'Intro'},
                ],
              },
            },
            for (final url in urls)
              <String, Object?>{
                'type': 'image',
                'data': <String, Object?>{
                  'url': url,
                  if (thumbnail) kDiaryImageThumbnailKey: true,
                },
              },
          ],
        },
      });

  Future<void> settleAsync(WidgetTester tester, {int steps = 10}) async {
    for (var i = 0; i < steps; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    await tester.pumpAndSettle();
  }

  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(Duration.zero);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
  }

  /// 验证看图页当前页码（0-based [expectedIndex] / [expectedTotal]）。
  void expectViewerCounter(
    WidgetTester tester, {
    required int expectedIndex,
    required int expectedTotal,
  }) {
    final counter = tester.widget<ImageViewerPageCounter>(
      find.byType(ImageViewerPageCounter),
    );
    expect(counter.index, expectedIndex);
    expect(counter.total, expectedTotal);
  }

  group('diaryDocumentImageSources & viewerImageSources', () {
    test(
      'collects top-level, nested, and legacy unknown_embed images in order and prepends cover',
      () {
        final doc = diaryEditorDocument(
          jsonEncode(<String, Object?>{
            'document': <String, Object?>{
              'type': 'page',
              'children': <Map<String, Object?>>[
                <String, Object?>{
                  'type': 'image',
                  'data': <String, Object?>{'url': '/img/top_1.png'},
                },
                <String, Object?>{
                  'type': 'video',
                  'data': <String, Object?>{'path': '/vid/clip.mp4'},
                },
                <String, Object?>{
                  'type': 'image',
                  'data': <String, Object?>{'url': '   '},
                },
                <String, Object?>{
                  'type': 'toggle_list',
                  'data': <String, Object?>{
                    'collapsed': true,
                    'delta': <Map<String, Object?>>[
                      <String, Object?>{'insert': 'Folded'},
                    ],
                  },
                  'children': <Map<String, Object?>>[
                    <String, Object?>{
                      'type': 'image',
                      'data': <String, Object?>{
                        'url': '/img/nested_2.png',
                        kDiaryImageThumbnailKey: true,
                      },
                    },
                  ],
                },
                <String, Object?>{
                  'type': kDiaryBlockUnknownEmbed,
                  'data': <String, Object?>{
                    kDiaryBlockValueKey: <String, Object?>{
                      'image': '/img/legacy_3.png',
                    },
                  },
                },
                <String, Object?>{
                  'type': 'image',
                  'data': <String, Object?>{'url': '/img/top_1.png'},
                },
              ],
            },
          }),
        );
        final controller = DiaryEditorController(document: doc);
        addTearDown(controller.dispose);

        expect(diaryDocumentImageSources(doc), <String>[
          '/img/top_1.png',
          '/img/nested_2.png',
          '/img/legacy_3.png',
          '/img/top_1.png',
        ]);

        controller.imageViewerCoverSource = () => '  /img/cover.png  ';
        expect(DiaryImageEmbedActions.viewerImageSources(controller), <String>[
          '/img/cover.png',
          '/img/top_1.png',
          '/img/nested_2.png',
          '/img/legacy_3.png',
          '/img/top_1.png',
        ]);

        // 空白封面自动忽略，不污染看图列表。
        controller.imageViewerCoverSource = () => '   ';
        expect(DiaryImageEmbedActions.viewerImageSources(controller), <String>[
          '/img/top_1.png',
          '/img/nested_2.png',
          '/img/legacy_3.png',
          '/img/top_1.png',
        ]);
      },
    );
  });

  group('editor image options viewer multi-image swipe', () {
    testWidgets(
      'viewing a body thumbnail opens all document images and supports swiping left and right',
      (tester) async {
        tester.view.physicalSize = const Size(420, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final img1 = await writeTestImage(tester, 'thumb_1');
        final img2 = await writeTestImage(tester, 'thumb_2');
        final img3 = await writeTestImage(tester, 'thumb_3');
        final controller = DiaryEditorController(
          document: diaryEditorDocument(
            docWithImages(<String>[img1, img2, img3], thumbnail: true),
          ),
          selection: af.Selection.single(path: [0], startOffset: 0),
        );
        addTearDown(controller.dispose);

        await tester.pumpWidget(
          ProviderScope(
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
                  appearance: const DiaryTextAppearance(
                    typography: DiaryTypography(),
                  ),
                ),
              ),
            ),
          ),
        );
        await settleAsync(tester);

        // 点击第 2 张并排小图 → 菜单选择“查看”。
        expect(find.byType(DiaryEmbeddedImage), findsNWidgets(3));
        await tester.tap(find.byType(DiaryEmbeddedImage).at(1));
        await tester.pumpAndSettle();

        final l10n = tester.element(find.byType(DiaryEditor)).l10n;
        await tester.tap(find.text(l10n.diaryImageMenuView));
        await tester.pumpAndSettle();

        final viewer = tester.widget<ImageViewerPage>(
          find.byType(ImageViewerPage),
        );
        expect(viewer.items.map((item) => item.source).toList(), <String>[
          img1,
          img2,
          img3,
        ]);
        expect(viewer.initialIndex, 1);
        expectViewerCounter(tester, expectedIndex: 1, expectedTotal: 3);

        // 向左滑动切换到下一张（第 3 张）。
        await tester.fling(find.byType(PageView), const Offset(-300, 0), 1200);
        await tester.pumpAndSettle();
        expectViewerCounter(tester, expectedIndex: 2, expectedTotal: 3);

        // 连续向右滑动切换回第 2 张、第 1 张。
        await tester.fling(find.byType(PageView), const Offset(300, 0), 1200);
        await tester.pumpAndSettle();
        expectViewerCounter(tester, expectedIndex: 1, expectedTotal: 3);

        await tester.fling(find.byType(PageView), const Offset(300, 0), 1200);
        await tester.pumpAndSettle();
        expectViewerCounter(tester, expectedIndex: 0, expectedTotal: 3);

        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'viewing deduplicates repeated sources and falls back cleanly when tapped source is absent',
      (tester) async {
        final img1 = await writeTestImage(tester, 'dup_1');
        final img2 = await writeTestImage(tester, 'dup_2');
        final orphan = await writeTestImage(tester, 'orphan');
        final controller = DiaryEditorController(
          document: diaryEditorDocument(
            docWithImages(<String>[img1, img2, img1]),
          ),
          selection: af.Selection.single(path: [0], startOffset: 0),
        );
        addTearDown(controller.dispose);

        late BuildContext hostContext;
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              theme: expressiveTestTheme(Brightness.light),
              locale: const Locale('zh'),
              localizationsDelegates: const [
                ...AppLocalizations.localizationsDelegates,
                af.AppFlowyEditorLocalizations.delegate,
              ],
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
          ),
        );
        await tester.pumpAndSettle();

        final imageNode = controller.document.root.children[1];
        final future = showDiaryImageOptions(
          hostContext,
          controller: controller,
          node: imageNode,
          source: orphan,
          readOnly: false,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text(hostContext.l10n.diaryImageMenuView));
        await tester.pumpAndSettle();
        await future;

        // 兜底把不在正文中的 source 放到最前，并对正文里的重复图去重。
        final viewer = tester.widget<ImageViewerPage>(
          find.byType(ImageViewerPage),
        );
        expect(viewer.items.map((item) => item.source).toList(), <String>[
          orphan,
          img1,
          img2,
        ]);
        expect(viewer.initialIndex, 0);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('EditDiaryPage reading editor multi-image viewer', () {
    Future<AppLocalizations> openEditDiary(
      WidgetTester tester, {
      required List<String> imagePaths,
      String? initialCover,
      bool manualSave = false,
      Brightness brightness = Brightness.light,
    }) async {
      tester.view.physicalSize = const Size(420, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues(<String, Object>{});
      database = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(database.close);
      settings = await SettingsService.create();
      if (manualSave) {
        await settings.setDiaryEditPrefsRaw(
          const DiaryEditPrefs(saveMode: DiaryEditSaveMode.manual).encode(),
        );
      }
      final diaryId = (await tester.runAsync(
        () => database.createDiary(
          title: 'Gallery test',
          contentDocJson: docWithImages(imagePaths, thumbnail: true),
          contentText: 'Intro',
          cover: initialCover,
          metadataJson: '{}',
        ),
      ))!;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(database),
            settingsServiceProvider.overrideWith((ref) async => settings),
            dayPhotoLibraryProvider.overrideWithValue(
              FakeDayPhotoLibrary(isSupported: false),
            ),
          ],
          child: MaterialApp(
            theme: expressiveTestTheme(brightness),
            locale: const Locale('zh'),
            localizationsDelegates: const [
              ...AppLocalizations.localizationsDelegates,
              af.AppFlowyEditorLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            home: EditDiaryPage(diaryId: diaryId),
          ),
        ),
      );
      await settleAsync(tester, steps: 15);
      return tester.element(find.byType(EditDiaryPage)).l10n;
    }

    for (final brightness in Brightness.values) {
      testWidgets(
        'tapping a body image in reading edit mode allows swiping across cover and all body images (${brightness.name})',
        (tester) async {
          final cover = await writeTestImage(
            tester,
            'cover_${brightness.name}',
          );
          final img1 = await writeTestImage(tester, 'body1_${brightness.name}');
          final img2 = await writeTestImage(tester, 'body2_${brightness.name}');
          final l10n = await openEditDiary(
            tester,
            imagePaths: <String>[img1, img2],
            initialCover: cover,
            brightness: brightness,
          );

          // 点击第 2 张正文图片 → 查看：封面排在最前，当前落在第 3 页（index 2）。
          expect(find.byType(DiaryEmbeddedImage), findsNWidgets(2));
          await tester.tap(find.byType(DiaryEmbeddedImage).at(1));
          await tester.pumpAndSettle();
          await tester.tap(find.text(l10n.diaryImageMenuView));
          await tester.pumpAndSettle();

          final viewer = tester.widget<ImageViewerPage>(
            find.byType(ImageViewerPage),
          );
          expect(viewer.items.map((item) => item.source).toList(), <String>[
            cover,
            img1,
            img2,
          ]);
          expect(viewer.initialIndex, 2);
          expectViewerCounter(tester, expectedIndex: 2, expectedTotal: 3);

          // 向右滑切回正文第 1 张，再滑到封面。
          await tester.fling(find.byType(PageView), const Offset(300, 0), 1200);
          await tester.pumpAndSettle();
          expectViewerCounter(tester, expectedIndex: 1, expectedTotal: 3);

          await tester.fling(find.byType(PageView), const Offset(300, 0), 1200);
          await tester.pumpAndSettle();
          expectViewerCounter(tester, expectedIndex: 0, expectedTotal: 3);

          Navigator.of(tester.element(find.byType(ImageViewerPage))).pop();
          await tester.pumpAndSettle();
          await unmount(tester);
          expect(tester.takeException(), isNull);
        },
      );
    }

    testWidgets(
      'deduplicates when cover matches a body image in reading edit mode',
      (tester) async {
        final img1 = await writeTestImage(tester, 'same_cover_1');
        final img2 = await writeTestImage(tester, 'same_cover_2');
        final l10n = await openEditDiary(
          tester,
          imagePaths: <String>[img1, img2],
          initialCover: img1,
        );

        await tester.tap(find.byType(DiaryEmbeddedImage).at(1));
        await tester.pumpAndSettle();
        await tester.tap(find.text(l10n.diaryImageMenuView));
        await tester.pumpAndSettle();

        final viewer = tester.widget<ImageViewerPage>(
          find.byType(ImageViewerPage),
        );
        expect(viewer.items.map((item) => item.source).toList(), <String>[
          img1,
          img2,
        ]);
        expect(viewer.initialIndex, 1);
        expectViewerCounter(tester, expectedIndex: 1, expectedTotal: 2);

        Navigator.of(tester.element(find.byType(ImageViewerPage))).pop();
        await tester.pumpAndSettle();
        await unmount(tester);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'tapping the reading cover includes newly added unsaved body images in manual-save mode',
      (tester) async {
        final cover = await writeTestImage(tester, 'manual_cover');
        final img1 = await writeTestImage(tester, 'manual_img1');
        final img2 = await writeTestImage(tester, 'manual_img2');
        await openEditDiary(
          tester,
          imagePaths: <String>[img1],
          initialCover: cover,
          manualSave: true,
        );

        // 手动保存模式下直接往活文档插入第 2 张正文图（不保存写库）。
        final editorWidget = tester.widget<DiaryEditor>(
          find.byType(DiaryEditor),
        );
        final controller = editorWidget.controller;
        final tx = controller.state.transaction
          ..insertNode(
            <int>[controller.document.root.children.length],
            af.Node(
              type: kDiaryBlockImage,
              attributes: <String, Object?>{
                'url': img2,
                kDiaryImageThumbnailKey: true,
              },
            ),
          );
        controller.apply(tx);
        await tester.pumpAndSettle();

        // 点击顶部封面头图进入看图页：应能滑到尚未保存的 img2。
        expect(find.byType(DiaryReadingCover), findsOneWidget);
        await tester.tap(find.byType(DiaryReadingCover));
        await tester.pumpAndSettle();

        final viewer = tester.widget<ImageViewerPage>(
          find.byType(ImageViewerPage),
        );
        expect(viewer.items.map((item) => item.source).toList(), <String>[
          cover,
          img1,
          img2,
        ]);
        expect(viewer.initialIndex, 0);
        expectViewerCounter(tester, expectedIndex: 0, expectedTotal: 3);

        Navigator.of(tester.element(find.byType(ImageViewerPage))).pop();
        await tester.pumpAndSettle();
        await unmount(tester);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'PublishDiaryPreview opens cover and all read-only body images for swiping',
      (tester) async {
        tester.view.physicalSize = const Size(420, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final cover = await writeTestImage(tester, 'pub_cover');
        final img1 = await writeTestImage(tester, 'pub_img1');
        final img2 = await writeTestImage(tester, 'pub_img2');
        final draft = NewDiaryDraft(
          title: 'Preview',
          contentDocJson: docWithImages(<String>[img1, img2], thumbnail: true),
          contentText: 'Intro',
          metadataJson: '{}',
        );

        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              theme: expressiveTestTheme(Brightness.light),
              locale: const Locale('zh'),
              localizationsDelegates: const [
                ...AppLocalizations.localizationsDelegates,
                af.AppFlowyEditorLocalizations.delegate,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              home: Scaffold(
                body: PublishDiaryPreview(draft: draft, readCover: () => cover),
              ),
            ),
          ),
        );
        await settleAsync(tester);

        await tester.tap(find.byType(DiaryEmbeddedImage).first);
        await tester.pumpAndSettle();
        final l10n = tester.element(find.byType(PublishDiaryPreview)).l10n;
        await tester.tap(find.text(l10n.diaryImageMenuView));
        await tester.pumpAndSettle();

        final viewer = tester.widget<ImageViewerPage>(
          find.byType(ImageViewerPage),
        );
        expect(viewer.items.map((item) => item.source).toList(), <String>[
          cover,
          img1,
          img2,
        ]);
        expect(viewer.initialIndex, 1);
        expectViewerCounter(tester, expectedIndex: 1, expectedTotal: 3);

        expect(tester.takeException(), isNull);
      },
    );
  });
}
