import 'dart:convert';
import 'dart:io';

import 'package:appflowy_editor/appflowy_editor.dart' as af;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/services/app_service.dart';
import 'package:node_diary/core/services/day_photo_library.dart';
import 'package:node_diary/core/services/diary_media_storage_service.dart';
import 'package:node_diary/core/services/image_dimensions.dart';
import 'package:node_diary/core/services/settings_service.dart';
import 'package:node_diary/core/services/storage/managed_media_content_index.dart';
import 'package:node_diary/core/services/storage/managed_media_dedup.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/diaries/pages/edit_diary_page.dart';
import 'package:node_diary/ui/diaries/widgets/diary_embedded_image.dart';
import 'package:node_diary/ui/diaries/widgets/diary_image_fallback.dart';
import 'package:node_diary/ui/diaries/widgets/diary_reading_editor/diary_reading_cover.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import '../../../support/diary_content_test_helpers.dart';
import '../../../support/expressive_test_theme.dart';
import '../../../support/fake_day_photo_library.dart';

void main() {
  const pathProvider = MethodChannel('plugins.flutter.io/path_provider');
  late Directory appRoot;
  late Directory sourceDir;
  late AppDatabase database;
  late SettingsService settings;

  setUp(() async {
    ImageDimensions.debugReset();
    ManagedMediaDedup.debugReset();
    ManagedMediaContentIndex.debugReset();
    appRoot = await Directory.systemTemp.createTemp('jotsy_image_cover_app_');
    sourceDir = await Directory.systemTemp.createTemp('jotsy_image_cover_src_');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathProvider, (_) async => appRoot.path);
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathProvider, null);
    ManagedMediaDedup.debugReset();
    ManagedMediaContentIndex.debugReset();
    await appRoot.delete(recursive: true);
    await sourceDir.delete(recursive: true);
  });

  /// 模拟从相册/文件导入一张正文图片到 `diary_images/`，返回托管路径。
  Future<String> importManagedImage(WidgetTester tester, String tag) async {
    return (await tester.runAsync(() async {
      final raw = File(p.join(sourceDir.path, '$tag.png'));
      await raw.writeAsBytes(distinctTinyPng(tag));
      final imported = await DiaryMediaStorageService.importFile(
        sourcePath: raw.path,
        fileName: '$tag.png',
        kind: DiaryMediaKind.image,
      );
      return imported.path;
    }))!;
  }

  String imageBlockDoc(List<String> urls) => jsonEncode(<String, Object?>{
    'document': <String, Object?>{
      'type': 'page',
      'children': <Map<String, Object?>>[
        <String, Object?>{
          'type': 'paragraph',
          'data': <String, Object?>{
            'delta': <Map<String, Object?>>[
              <String, Object?>{'insert': 'Hello'},
            ],
          },
        },
        for (final url in urls)
          <String, Object?>{
            'type': 'image',
            'data': <String, Object?>{'url': url},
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

  /// 封面入库与去重涉及真实文件 IO 与后台 isolate：离开假时钟轮询等待提示出现。
  Future<void> waitForHint(WidgetTester tester, String text) async {
    for (var i = 0; i < 80 && find.text(text).evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
      await tester.pump(const Duration(milliseconds: 20));
    }
    await tester.pump();
  }

  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(Duration.zero);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
  }

  Future<AppLocalizations> openCreateEditor(
    WidgetTester tester, {
    required List<String> imagePaths,
    Brightness brightness = Brightness.light,
  }) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues(<String, Object>{});
    database = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(database.close);
    settings = await SettingsService.create();
    final draftId = (await tester.runAsync(
      () => database.saveDiaryDraft(
        title: 'Trip',
        contentText: 'Hello',
        payload: jsonEncode(<String, Object?>{
          'title': 'Trip',
          'contentDocJson': imageBlockDoc(imagePaths),
          'contentText': 'Hello',
          'metadataJson': '{}',
        }),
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
          home: EditDiaryPage(
            entryMode: EditDiaryEntryMode.create,
            createDraftId: draftId,
          ),
        ),
      ),
    );
    await settleAsync(tester, steps: 15);
    return tester.element(find.byType(EditDiaryPage)).l10n;
  }

  Future<({AppLocalizations l10n, String diaryId})> openEditDiary(
    WidgetTester tester, {
    required List<String> imagePaths,
    String? initialCover,
    Brightness brightness = Brightness.light,
  }) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues(<String, Object>{});
    database = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(database.close);
    settings = await SettingsService.create();
    final diaryId = (await tester.runAsync(
      () => database.createDiary(
        title: 'Walk',
        contentDocJson: imageBlockDoc(imagePaths),
        contentText: 'Hello',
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
    return (
      l10n: tester.element(find.byType(EditDiaryPage)).l10n,
      diaryId: diaryId,
    );
  }

  Future<String?> readDraftCover(WidgetTester tester) async {
    await tester.pump(const Duration(milliseconds: 1400));
    await settleAsync(tester, steps: 8);
    final drafts = await tester.runAsync(
      () => database.watchDiaryDrafts().first,
    );
    if (drafts == null || drafts.isEmpty) return null;
    final payload = jsonDecode(drafts.single.payload) as Map<String, Object?>;
    return payload['cover'] as String?;
  }

  Future<String?> readDiaryCover(WidgetTester tester, String diaryId) async {
    await tester.pump(const Duration(milliseconds: 700));
    await settleAsync(tester, steps: 8);
    final diaries = await tester.runAsync(
      () => (database.select(
        database.diaries,
      )..where((t) => t.diaryId.equals(diaryId))).get(),
    );
    return diaries?.single.cover;
  }

  group('body image options menu cover item visibility', () {
    for (final brightness in Brightness.values) {
      testWidgets(
        'local image triggers setCover and switches to clearCover when active (${brightness.name})',
        (tester) async {
          final photo = File(
            'assets/img/diary_card_samples/cafe.webp',
          ).absolute.path;
          String? currentCover;
          var clearCalls = 0;
          final controller = DiaryEditorController(
            document: diaryEditorDocument(imageBlockDoc(<String>[photo])),
            selection: af.Selection.single(path: [0], startOffset: 0),
          );
          controller.imageCoverActions = (
            isCover: (source) => currentCover == source,
            onSetCover: (source) async => currentCover = source,
            onClearCover: () {
              currentCover = null;
              clearCalls++;
            },
          );
          addTearDown(controller.dispose);

          await tester.pumpWidget(
            MaterialApp(
              theme: expressiveTestTheme(brightness),
              locale: const Locale('zh'),
              localizationsDelegates: const [
                ...AppLocalizations.localizationsDelegates,
                af.AppFlowyEditorLocalizations.delegate,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              home: Scaffold(body: nativeTestEditor(controller: controller)),
            ),
          );
          await settleAsync(tester);
          final l10n = tester.element(find.byType(DiaryEditor)).l10n;

          await tester.tap(find.byType(DiaryEmbeddedImage));
          await tester.pumpAndSettle();
          expect(find.text(l10n.diaryImageMenuSetCover), findsOneWidget);
          expect(find.text(l10n.diaryImageMenuClearCover), findsNothing);

          await tester.tap(find.text(l10n.diaryImageMenuSetCover));
          await tester.pumpAndSettle();
          expect(currentCover, photo);
          // 设为封面不改写正文，不增加编辑修订号。
          expect(controller.revision, 0);

          await tester.tap(find.byType(DiaryEmbeddedImage));
          await tester.pumpAndSettle();
          expect(find.text(l10n.diaryImageMenuClearCover), findsOneWidget);
          expect(find.text(l10n.diaryImageMenuSetCover), findsNothing);

          await tester.tap(find.text(l10n.diaryImageMenuClearCover));
          await tester.pumpAndSettle();
          expect(currentCover, isNull);
          expect(clearCalls, 1);
          expect(tester.takeException(), isNull);
        },
      );
    }

    testWidgets(
      'hides set-as-cover when controller has no cover hook, is readOnly, or image is non-local',
      (tester) async {
        final photo = File(
          'assets/img/diary_card_samples/cafe.webp',
        ).absolute.path;
        final dataUri =
            'data:image/png;base64,${base64Encode(distinctTinyPng('inline'))}';

        Future<void> expectNoCoverOption(
          DiaryEditorController controller,
        ) async {
          await tester.pumpWidget(
            MaterialApp(
              theme: expressiveTestTheme(Brightness.light),
              locale: const Locale('zh'),
              localizationsDelegates: const [
                ...AppLocalizations.localizationsDelegates,
                af.AppFlowyEditorLocalizations.delegate,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              home: Scaffold(
                body: nativeTestEditor(
                  controller: controller,
                  shrinkWrap: controller.readOnly,
                ),
              ),
            ),
          );
          await settleAsync(tester);
          final l10n = tester.element(find.byType(DiaryEditor)).l10n;

          await tester.tap(find.byType(DiaryEmbeddedImage));
          await tester.pumpAndSettle();
          expect(find.text(l10n.diaryImageMenuSetCover), findsNothing);
          expect(find.text(l10n.diaryImageMenuClearCover), findsNothing);
          Navigator.of(tester.element(find.byType(SimpleDialog))).pop();
          await tester.pumpAndSettle();
        }

        // 1. 无回调（如模板编辑页）。
        final noHook = DiaryEditorController(
          document: diaryEditorDocument(imageBlockDoc(<String>[photo])),
          selection: af.Selection.single(path: [0], startOffset: 0),
        );
        addTearDown(noHook.dispose);
        await expectNoCoverOption(noHook);

        // 2. 只读正文即使挂了回调也不显示。
        final readOnlyController = DiaryEditorController(
          document: diaryEditorDocument(imageBlockDoc(<String>[photo])),
          selection: af.Selection.single(path: [0], startOffset: 0),
          readOnly: true,
        );
        readOnlyController.imageCoverActions = (
          isCover: (_) => false,
          onSetCover: (_) async {},
          onClearCover: () {},
        );
        addTearDown(readOnlyController.dispose);
        await expectNoCoverOption(readOnlyController);

        // 3. 内嵌 data URI 与网络图片均不显示。
        for (final nonLocal in <String>[
          dataUri,
          'https://example.com/photo.png',
        ]) {
          final nonLocalController = DiaryEditorController(
            document: diaryEditorDocument(imageBlockDoc(<String>[nonLocal])),
            selection: af.Selection.single(path: [0], startOffset: 0),
          );
          nonLocalController.imageCoverActions = (
            isCover: (_) => false,
            onSetCover: (_) async {},
            onClearCover: () {},
          );
          addTearDown(nonLocalController.dispose);
          await expectNoCoverOption(nonLocalController);
        }
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('EditDiaryPage body image cover flow', () {
    testWidgets(
      'create mode sets, switches, and clears diary cover while reusing the managed image file',
      (tester) async {
        final imageA = await importManagedImage(tester, 'morning');
        final imageB = await importManagedImage(tester, 'evening');
        final l10n = await openCreateEditor(
          tester,
          imagePaths: <String>[imageA, imageB],
        );

        final images = find.byType(DiaryEmbeddedImage);
        expect(images, findsNWidgets(2));

        // 点第一张图设为封面：保存到草稿并直接复用 diary_images/ 里的原文件。
        await tester.tap(images.at(0));
        await tester.pumpAndSettle();
        await tester.tap(find.text(l10n.diaryImageMenuSetCover));
        await waitForHint(tester, l10n.diaryDayPhotosCoverSet);

        expect(find.text(l10n.diaryDayPhotosCoverSet), findsOneWidget);
        final coverA = await readDraftCover(tester);
        expect(coverA, imageA);
        final coversDir = Directory(p.join(appRoot.path, 'diary_covers'));
        final extraCopies = await tester.runAsync(
          () async => coversDir.existsSync()
              ? coversDir.listSync().whereType<File>().length
              : 0,
        );
        expect(extraCopies, 0);

        // 再点第一张图应切换为“取消封面”。
        await tester.tap(images.at(0));
        await tester.pumpAndSettle();
        expect(find.text(l10n.diaryImageMenuClearCover), findsOneWidget);
        expect(find.text(l10n.diaryImageMenuSetCover), findsNothing);
        Navigator.of(tester.element(find.byType(SimpleDialog))).pop();
        await tester.pumpAndSettle();

        // 等前一条同名 SnackBar 退场，以免干扰下一次“设为封面”的提示检测。
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();

        // 点第二张图设为封面：替换原封面。
        await tester.tap(images.at(1));
        await tester.pumpAndSettle();
        expect(find.text(l10n.diaryImageMenuSetCover), findsOneWidget);
        await tester.tap(find.text(l10n.diaryImageMenuSetCover));
        await waitForHint(tester, l10n.diaryDayPhotosCoverSet);
        expect(await readDraftCover(tester), imageB);

        // 第一张图恢复为“设为封面”。
        await tester.tap(images.at(0));
        await tester.pumpAndSettle();
        expect(find.text(l10n.diaryImageMenuSetCover), findsOneWidget);
        Navigator.of(tester.element(find.byType(SimpleDialog))).pop();
        await tester.pumpAndSettle();

        // 从第二张图取消封面：草稿 cover 置空并提示。
        await tester.tap(images.at(1));
        await tester.pumpAndSettle();
        await tester.tap(find.text(l10n.diaryImageMenuClearCover));
        await waitForHint(tester, l10n.diaryImageMenuCoverCleared);
        expect(find.text(l10n.diaryImageMenuCoverCleared), findsOneWidget);
        expect(await readDraftCover(tester), isNull);

        await unmount(tester);
        expect(tester.takeException(), isNull);
      },
    );

    for (final brightness in Brightness.values) {
      testWidgets(
        'edit mode updates diary cover and reading header without creating drafts (${brightness.name})',
        (tester) async {
          final imageA = await importManagedImage(
            tester,
            'edit_${brightness.name}',
          );
          final (:l10n, :diaryId) = await openEditDiary(
            tester,
            imagePaths: <String>[imageA],
            brightness: brightness,
          );

          await tester.tap(find.byType(DiaryEmbeddedImage));
          await tester.pumpAndSettle();
          await tester.tap(find.text(l10n.diaryImageMenuSetCover));
          await waitForHint(tester, l10n.diaryDayPhotosCoverSetEdit);

          expect(find.text(l10n.diaryDayPhotosCoverSetEdit), findsOneWidget);
          expect(find.byType(DiaryReadingCover), findsOneWidget);
          expect(await readDiaryCover(tester, diaryId), imageA);

          // 编辑模式不得写出新建草稿。
          await tester.pump(const Duration(milliseconds: 1400));
          await settleAsync(tester);
          final drafts = await tester.runAsync(
            () => database.watchDiaryDrafts().first,
          );
          expect(drafts, isEmpty);

          // 再次点击可取消封面并写回数据库。
          await tester.tap(find.byType(DiaryEmbeddedImage));
          await tester.pumpAndSettle();
          expect(find.text(l10n.diaryImageMenuClearCover), findsOneWidget);
          await tester.tap(find.text(l10n.diaryImageMenuClearCover));
          await waitForHint(tester, l10n.diaryImageMenuCoverCleared);
          expect(find.text(l10n.diaryImageMenuCoverCleared), findsOneWidget);
          expect(await readDiaryCover(tester, diaryId), isNull);

          await unmount(tester);
          expect(tester.takeException(), isNull);
        },
      );
    }

    testWidgets(
      'reopening a diary whose cover matches a body image shows remove cover directly',
      (tester) async {
        final imageA = await importManagedImage(tester, 'persisted');
        final (:l10n, diaryId: _) = await openEditDiary(
          tester,
          imagePaths: <String>[imageA],
          initialCover: imageA,
        );

        await tester.tap(find.byType(DiaryEmbeddedImage));
        await tester.pumpAndSettle();
        expect(find.text(l10n.diaryImageMenuClearCover), findsOneWidget);
        expect(find.text(l10n.diaryImageMenuSetCover), findsNothing);
        Navigator.of(tester.element(find.byType(SimpleDialog))).pop();
        await tester.pumpAndSettle();

        await unmount(tester);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'setting a missing local image as cover shows failure hint and preserves existing cover',
      (tester) async {
        final validCover = await importManagedImage(tester, 'keep_cover');
        final missingPath = p.join(appRoot.path, 'diary_images', 'gone.png');
        final (:l10n, :diaryId) = await openEditDiary(
          tester,
          imagePaths: <String>[missingPath],
          initialCover: validCover,
        );

        expect(find.byType(DiaryImageFallback), findsOneWidget);
        await tester.tap(find.byType(DiaryImageFallback));
        await tester.pumpAndSettle();
        expect(find.text(l10n.diaryImageMenuSetCover), findsOneWidget);
        await tester.tap(find.text(l10n.diaryImageMenuSetCover));
        await waitForHint(tester, l10n.publishCoverImportFailed);

        expect(find.text(l10n.publishCoverImportFailed), findsOneWidget);
        expect(await readDiaryCover(tester, diaryId), validCover);

        await unmount(tester);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
