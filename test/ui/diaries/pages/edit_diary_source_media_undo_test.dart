import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:appflowy_editor/appflowy_editor.dart' as af;
import 'package:drift/native.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/database/diary_blocks/diary_blocks_codec.dart';
import 'package:node_diary/core/database/diary_blocks/diary_blocks_schema.dart';
import 'package:node_diary/core/database/diary_blocks/diary_blocks_walk.dart';
import 'package:node_diary/core/services/app_service.dart';
import 'package:node_diary/core/services/day_photo_library.dart';
import 'package:node_diary/core/services/settings_service.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/diaries/models/diary_edit_prefs.dart';
import 'package:node_diary/ui/diaries/pages/edit_diary_page.dart';
import 'package:node_diary/ui/diaries/widgets/diary_day_photos/diary_day_photo_tile.dart';
import 'package:node_diary/ui/diaries/widgets/diary_day_photos/diary_day_photos_sheet.dart';
import 'package:node_diary/ui/diaries/widgets/diary_editor/diary_editor.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import '../../../support/expressive_test_theme.dart';
import '../../../support/fake_day_photo_library.dart';

/// 可挂起/注入失败的测试相册，用于验证源码模式下媒体导入期间锁定输入、
/// 撤销栈一致性以及多批部分成功后的源码同步。
class _ControllableDayPhotoLibrary extends FakeDayPhotoLibrary {
  _ControllableDayPhotoLibrary({super.photosByDay});

  final Map<String, Completer<void>> fileGates = <String, Completer<void>>{};
  final Set<String> failingIds = <String>{};

  @override
  Future<PlatformFile?> fileOf(DayPhoto photo) async {
    final gate = fileGates[photo.id];
    if (gate != null) await gate.future;
    if (failingIds.contains(photo.id)) {
      throw const FileSystemException('simulated failure');
    }
    return super.fileOf(photo);
  }
}

void main() {
  const pathProvider = MethodChannel('plugins.flutter.io/path_provider');
  late Directory appRoot;
  late Directory gallery;
  late AppDatabase database;
  late SettingsService settings;
  late String diaryId;

  final now = DateTime.now();
  final entryDay = DateTime(now.year, now.month, now.day - 2);
  final photoOne = DayPhoto(
    id: 'p1',
    takenAt: entryDay.add(const Duration(hours: 9)),
  );
  final videoTwo = DayPhoto(
    id: 'v2',
    takenAt: entryDay.add(const Duration(hours: 10)),
    isVideo: true,
    duration: const Duration(seconds: 3),
  );

  setUp(() async {
    appRoot = await Directory.systemTemp.createTemp('jotsy_src_media_app_');
    gallery = await Directory.systemTemp.createTemp('jotsy_src_media_dcim_');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathProvider, (_) async => appRoot.path);
    SharedPreferences.setMockInitialValues(<String, Object>{});
    database = AppDatabase.forTesting(NativeDatabase.memory());
    settings = await SettingsService.create();
    final content = jsonEncode(<String, Object?>{
      kDiaryBlocksDocumentKey: <String, Object?>{
        kDiaryBlockTypeKey: kDiaryBlockPage,
        kDiaryBlockChildrenKey: <Map<String, Object?>>[
          <String, Object?>{
            kDiaryBlockTypeKey: kDiaryBlockParagraph,
            kDiaryBlockDataKey: <String, Object?>{
              kDiaryBlockDeltaKey: <Map<String, Object?>>[
                <String, Object?>{'insert': 'First'},
              ],
            },
          },
          <String, Object?>{
            kDiaryBlockTypeKey: kDiaryBlockParagraph,
            kDiaryBlockDataKey: <String, Object?>{
              kDiaryBlockDeltaKey: <Map<String, Object?>>[
                <String, Object?>{'insert': 'Second'},
              ],
            },
          },
        ],
      },
    });
    diaryId = await database.createDiary(
      title: 'Sync & Undo',
      contentDocJson: content,
      contentText: 'First\nSecond',
      metadataJson: '{}',
      createdAtOverride: entryDay.add(const Duration(hours: 12)),
    );
  });

  tearDown(() async {
    await database.close();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathProvider, null);
    await appRoot.delete(recursive: true);
    await gallery.delete(recursive: true);
  });

  Future<void> settle(WidgetTester tester, {int steps = 10}) async {
    for (var i = 0; i < steps; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 40));
    }
  }

  Future<void> openEditor(
    WidgetTester tester, {
    required DayPhotoLibrary library,
  }) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(database),
          settingsServiceProvider.overrideWith((ref) async => settings),
          dayPhotoLibraryProvider.overrideWithValue(library),
        ],
        child: MaterialApp(
          theme: expressiveTestTheme(Brightness.light),
          locale: const Locale('en'),
          localizationsDelegates: const [
            ...AppLocalizations.localizationsDelegates,
            af.AppFlowyEditorLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: EditDiaryPage(diaryId: diaryId),
        ),
      ),
    );
    await settle(tester);
  }

  AppLocalizations l10nOf(WidgetTester tester) =>
      tester.element(find.byType(EditDiaryPage)).l10n;

  Finder sourceField() =>
      find.byKey(const ValueKey<String>('diary-markdown-source-field'));

  Future<File> writePng(WidgetTester tester, String name) async {
    late File file;
    await tester.runAsync(() async {
      file = File(p.join(gallery.path, name));
      await file.writeAsBytes(distinctTinyPng(name));
    });
    return file;
  }

  Future<void> openDayPhotosAndInsertAll(
    WidgetTester tester, {
    required int count,
  }) async {
    final l10n = l10nOf(tester);
    await tester.tap(find.byTooltip(l10n.autoT0125));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text(l10n.diaryDayPhotosMenu));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await settle(tester, steps: 8);
    final tiles = find.descendant(
      of: find.byType(DiaryDayPhotosSheet),
      matching: find.byType(DiaryDayPhotoTile),
    );
    expect(tiles, findsNWidgets(count));
    for (var i = 0; i < count; i++) {
      await tester.tapAt(
        tester.getTopRight(tiles.at(i)) + const Offset(-12, 12),
      );
      await tester.pump();
    }
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text(l10n.diaryDayPhotosInsertCount(count)));
    await tester.pump();
  }

  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(Duration.zero);
  }

  testWidgets(
    'source edits before media insert record undo so prior rich undo stays accurate',
    (tester) async {
      final library = _ControllableDayPhotoLibrary(
        photosByDay: <DateTime, List<DayPhoto>>{
          entryDay: <DayPhoto>[photoOne],
        },
      );
      library.files[photoOne.id] = await writePng(tester, 'p1.png');
      await openEditor(tester, library: library);
      final l10n = l10nOf(tester);

      // 1. 先在富文本修改第二段（path [1]）。
      final editor = tester.widget<DiaryEditor>(find.byType(DiaryEditor));
      final controller = editor.controller;
      final second = controller.document.nodeAtPath(<int>[1])!;
      final tx = controller.state.transaction
        ..insertText(second, second.delta!.length, ' edited');
      controller.apply(tx, recordUndo: true);
      await tester.pump();
      expect(controller.plainText, 'First\nSecond edited');

      // 2. 切到源码在开头加一段，然后经“这天的照片”插入图片。
      await tester.tap(find.byTooltip(l10n.diaryEditorSourceMode));
      await settle(tester, steps: 6);
      await tester.enterText(sourceField(), 'Prepended\nFirst\nSecond edited');
      await tester.pump();

      await openDayPhotosAndInsertAll(tester, count: 1);
      await settle(tester, steps: 12);
      expect(
        tester.widget<TextField>(sourceField()).controller!.text,
        contains('![Photo 1](media/'),
      );

      // 3. 切回富文本，依次撤销图片插入 → 源码整篇替换 → 富文本改第二段。
      await tester.tap(find.byTooltip(l10n.diaryEditorRichTextMode));
      await settle(tester, steps: 6);
      final backController = tester
          .widget<DiaryEditor>(find.byType(DiaryEditor))
          .controller;

      // 撤销 1：撤销插入图片。
      backController.undo();
      await tester.pump();
      expect(backController.plainText, 'Prepended\nFirst\nSecond edited');

      // 撤销 2：撤销源码整篇替换（恢复原始两段结构）。
      backController.undo();
      await tester.pump();
      expect(backController.plainText, 'First\nSecond edited');

      // 撤销 3：撤销最初在富文本对第二段的修改，绝不误覆盖 First。
      backController.undo();
      await tester.pump();
      expect(backController.plainText, 'First\nSecond');
      expect(tester.takeException(), isNull);
      await unmount(tester);
    },
  );

  testWidgets(
    'locks source input while day photo import is running and refreshes after',
    (tester) async {
      final gate = Completer<void>();
      final library = _ControllableDayPhotoLibrary(
        photosByDay: <DateTime, List<DayPhoto>>{
          entryDay: <DayPhoto>[photoOne],
        },
      );
      library.files[photoOne.id] = await writePng(tester, 'lock.png');
      library.fileGates[photoOne.id] = gate;

      await openEditor(tester, library: library);
      final l10n = l10nOf(tester);

      await tester.tap(find.byTooltip(l10n.diaryEditorSourceMode));
      await settle(tester, steps: 6);
      await tester.tap(sourceField());
      await tester.pump();
      expect(
        tester.widget<TextField>(sourceField()).focusNode!.hasFocus,
        isTrue,
      );

      await openDayPhotosAndInsertAll(tester, count: 1);
      await tester.pump();
      await tester.pump();

      // 导入进行中：源码输入框已锁定且失焦，切换图标也停用。
      final lockedField = tester.widget<TextField>(sourceField());
      expect(lockedField.readOnly, isTrue);
      expect(lockedField.enabled, isFalse);
      expect(lockedField.focusNode!.hasFocus, isFalse);
      final toggleBtn = find.ancestor(
        of: find.byTooltip(l10n.diaryEditorRichTextMode),
        matching: find.byType(IconButton),
      );
      expect(tester.widget<IconButton>(toggleBtn).onPressed, isNull);

      // 放行导入：完成后解锁并包含新插入的 [Photo 1]。
      gate.complete();
      await settle(tester, steps: 14);
      final unlockedField = tester.widget<TextField>(sourceField());
      expect(unlockedField.readOnly, isFalse);
      expect(unlockedField.enabled, isTrue);
      expect(unlockedField.controller!.text, contains('![Photo 1](media/'));
      expect(unlockedField.controller!.text, contains('First'));
      expect(tester.takeException(), isNull);
      await unmount(tester);
    },
  );

  testWidgets(
    'refreshes source when first batch succeeds even if a later batch fails',
    (tester) async {
      final library = _ControllableDayPhotoLibrary(
        photosByDay: <DateTime, List<DayPhoto>>{
          entryDay: <DayPhoto>[photoOne, videoTwo],
        },
      );
      library.files[photoOne.id] = await writePng(tester, 'batch1.png');
      library.failingIds.add(videoTwo.id);

      await openEditor(tester, library: library);
      final l10n = l10nOf(tester);

      await tester.tap(find.byTooltip(l10n.diaryEditorSourceMode));
      await settle(tester, steps: 6);

      await openDayPhotosAndInsertAll(tester, count: 2);
      await settle(tester, steps: 14);

      // 第二批失败导致最终结果不是 inserted，但第一批图片已提交，源码必须刷新。
      final sourceText = tester
          .widget<TextField>(sourceField())
          .controller!
          .text;
      expect(sourceText, contains('![Photo 1](media/'));

      // 切回富文本后该图片块仍在，不会被旧源码覆盖掉。
      await tester.tap(find.byTooltip(l10n.diaryEditorRichTextMode));
      await settle(tester, steps: 6);
      final doc = tester
          .widget<DiaryEditor>(find.byType(DiaryEditor))
          .controller
          .document
          .toJson();
      final images = diaryBlockChildren(
        diaryBlocksRoot(doc)!,
      ).where((node) => node[kDiaryBlockTypeKey] == kDiaryBlockImage);
      expect(images, hasLength(1));
      expect(tester.takeException(), isNull);
      await unmount(tester);
    },
  );

  testWidgets(
    'respects defaultMediaThumbnail when adding a remote image in source mode',
    (tester) async {
      await settings.setDiaryEditPrefsRaw(
        const DiaryEditPrefs(defaultMediaThumbnail: true).encode(),
      );
      final library = _ControllableDayPhotoLibrary();
      await openEditor(tester, library: library);
      final l10n = l10nOf(tester);

      await tester.tap(find.byTooltip(l10n.diaryEditorSourceMode));
      await settle(tester, steps: 6);
      await tester.enterText(
        sourceField(),
        'First\n![remote](https://example.com/thumb.png)',
      );
      await tester.pump(const Duration(milliseconds: 700));
      await settle(tester, steps: 6);

      final saved = (await tester.runAsync(
        () => database.getDiaryWithTagsByDiaryId(diaryId),
      ))!;
      final savedNodes = diaryBlockChildren(
        diaryBlocksRoot(decodeStoredDiaryBlocks(saved.diary.content))!,
      );
      final savedImg = savedNodes.firstWhere(
        (node) => node[kDiaryBlockTypeKey] == kDiaryBlockImage,
      );
      expect(diaryBlockData(savedImg)[kDiaryImageThumbnailKey], isTrue);

      await tester.tap(find.byTooltip(l10n.diaryEditorRichTextMode));
      await settle(tester, steps: 6);
      final editorNodes = diaryBlockChildren(
        diaryBlocksRoot(
          tester
              .widget<DiaryEditor>(find.byType(DiaryEditor))
              .controller
              .document
              .toJson(),
        )!,
      );
      final editorImg = editorNodes.firstWhere(
        (node) => node[kDiaryBlockTypeKey] == kDiaryBlockImage,
      );
      expect(diaryBlockData(editorImg)[kDiaryImageThumbnailKey], isTrue);
      expect(tester.takeException(), isNull);
      await unmount(tester);
    },
  );
}
