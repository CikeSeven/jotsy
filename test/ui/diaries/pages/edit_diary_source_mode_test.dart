import 'dart:convert';

import 'package:appflowy_editor/appflowy_editor.dart' as af;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/database/diary_blocks/diary_blocks_codec.dart';
import 'package:node_diary/core/database/diary_blocks/diary_blocks_schema.dart';
import 'package:node_diary/core/database/diary_blocks/diary_blocks_walk.dart';
import 'package:node_diary/core/services/app_service.dart';
import 'package:node_diary/core/services/settings_service.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/diaries/pages/edit_diary_page.dart';
import 'package:node_diary/ui/diaries/pages/publish_diary_page.dart';
import 'package:node_diary/ui/diaries/widgets/diary_editor/diary_editor.dart';
import 'package:node_diary/ui/diaries/widgets/diary_find_bar/diary_find_bar.dart';
import 'package:node_diary/ui/diaries/widgets/diary_markdown_source/diary_markdown_source_editor.dart';
import 'package:node_diary/ui/diaries/widgets/diary_mobile_toolbar.dart';
import 'package:node_diary/ui/diaries/widgets/diary_share_widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../support/expressive_test_theme.dart';
import '../../../support/publish_panel_driver.dart';

/// 编辑页的 Markdown 源码模式（#427）：右上角原“完成”图标替换为切换图标，
/// 支持查看与编辑对称 Markdown 源码、无损保留媒体、一步撤销、自动/手动保存与
/// 新建发布。
void main() {
  late AppDatabase database;
  late SettingsService settings;
  late String diaryId;

  String sampleBlockDocJson() => jsonEncode(<String, Object?>{
    kDiaryBlocksDocumentKey: <String, Object?>{
      kDiaryBlockTypeKey: kDiaryBlockPage,
      kDiaryBlockChildrenKey: <Map<String, Object?>>[
        <String, Object?>{
          kDiaryBlockTypeKey: kDiaryBlockHeading,
          kDiaryBlockDataKey: <String, Object?>{
            kDiaryBlockLevelKey: 1,
            kDiaryBlockDeltaKey: <Map<String, Object?>>[
              <String, Object?>{'insert': 'Day One'},
            ],
          },
        },
        <String, Object?>{
          kDiaryBlockTypeKey: kDiaryBlockParagraph,
          kDiaryBlockDataKey: <String, Object?>{
            kDiaryBlockDeltaKey: <Map<String, Object?>>[
              <String, Object?>{'insert': 'Hello '},
              <String, Object?>{
                'insert': 'world',
                'attributes': <String, Object?>{kDiaryInlineBold: true},
              },
            ],
          },
        },
        <String, Object?>{
          kDiaryBlockTypeKey: kDiaryBlockImage,
          kDiaryBlockDataKey: <String, Object?>{
            kDiaryBlockUrlKey: '/managed/media/pic.jpg',
          },
        },
      ],
    },
  });

  Future<void> prepare({
    bool manualSave = false,
    bool alwaysToolbar = false,
  }) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    database = AppDatabase.forTesting(NativeDatabase.memory());
    settings = await SettingsService.create();
    if (manualSave) {
      await settings.setDiaryEditPrefsRaw('{"save":"manual"}');
    }
    if (alwaysToolbar) {
      await settings.setDiaryToolbarAlwaysVisible(true);
    }
    final content = sampleBlockDocJson();
    diaryId = await database.createDiary(
      title: 'Markdown Entry',
      contentDocJson: content,
      contentText: diaryBlocksPlainText(decodeStoredDiaryBlocks(content)),
      metadataJson: '{}',
    );
  }

  tearDown(() => database.close());

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 15; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> openEditor(
    WidgetTester tester, {
    bool create = false,
    Brightness brightness = Brightness.light,
    Size size = const Size(400, 900),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(database),
          settingsServiceProvider.overrideWith((ref) async => settings),
        ],
        child: MaterialApp(
          theme: expressiveTestTheme(brightness),
          locale: const Locale('en'),
          localizationsDelegates: const [
            ...AppLocalizations.localizationsDelegates,
            af.AppFlowyEditorLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(context).push<void>(
                  MaterialPageRoute<void>(
                    builder: (_) => create
                        ? const EditDiaryPage(
                            entryMode: EditDiaryEntryMode.create,
                          )
                        : EditDiaryPage(diaryId: diaryId),
                  ),
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await settle(tester);
  }

  AppLocalizations l10nOf(WidgetTester tester) =>
      tester.element(find.byType(EditDiaryPage)).l10n;

  Finder sourceField() =>
      find.byKey(const ValueKey<String>('diary-markdown-source-field'));

  Future<DiaryWithTags> storedDiary(WidgetTester tester) async => (await tester
      .runAsync(() => database.getDiaryWithTagsByDiaryId(diaryId)))!;

  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(Duration.zero);
  }

  for (final brightness in Brightness.values) {
    testWidgets(
      'toggles between rich text and Markdown source, edits sync back and undo '
      '(${brightness.name})',
      (tester) async {
        await prepare(alwaysToolbar: true);
        await openEditor(tester, brightness: brightness);
        final l10n = l10nOf(tester);

        expect(find.byType(DiaryEditor), findsOneWidget);
        expect(find.byType(DiaryMarkdownSourceEditor), findsNothing);
        expect(find.byType(DiaryFloatingToolbar), findsOneWidget);
        // 编辑页顶栏保留分享按钮且位于切换按钮左侧。
        final share = find.byTooltip(l10n.previewShare);
        final toSource = find.byTooltip(l10n.diaryEditorSourceMode);
        expect(share, findsOneWidget);
        expect(toSource, findsOneWidget);
        expect(
          tester.getRect(share).center.dx,
          lessThan(tester.getRect(toSource).center.dx),
        );
        // 切换按钮使用 Markdown 专属图标，与工具栏“行内代码”（code）区分。
        final sourceIcon = tester.widget<FaIcon>(
          find.descendant(of: toSource, matching: find.byType(FaIcon)),
        );
        expect(sourceIcon.icon, FontAwesomeIcons.markdown.data);
        expect(
          sourceIcon.icon,
          isNot(DiaryToolbarItem.inlineCode.iconData.data),
        );

        // 切换到 Markdown 源码视图。
        await tester.tap(toSource);
        await settle(tester);

        expect(find.byType(DiaryMarkdownSourceEditor), findsOneWidget);
        expect(find.byType(DiaryEditor), findsNothing);
        expect(find.byType(DiaryFloatingToolbar), findsNothing);
        expect(share, findsOneWidget);

        // 图标切为主色 eye，tooltip 变为“切回富文本”，分享按钮仍在最左侧。
        final toRich = find.byTooltip(l10n.diaryEditorRichTextMode);
        expect(toRich, findsOneWidget);
        expect(
          tester.getRect(share).center.dx,
          lessThan(tester.getRect(toRich).center.dx),
        );
        final eyeIcon = tester.widget<FaIcon>(
          find.descendant(
            of: toRich,
            matching: find.byWidgetPredicate(
              (widget) =>
                  widget is FaIcon && widget.icon == FontAwesomeIcons.eye.data,
            ),
          ),
        );
        expect(
          eyeIcon.color,
          Theme.of(tester.element(toRich)).colorScheme.primary,
        );

        // 源码里准确展示标准 Markdown 图片语法。
        final textField = tester.widget<TextField>(sourceField());
        expect(
          textField.controller!.text,
          '# Day One\nHello **world**\n![Photo 1](media/pic.jpg)',
        );

        // 在源码模式修改并切回富文本。
        await tester.enterText(
          sourceField(),
          '## Day Two\nHello *dart*\n![Photo 1](media/pic.jpg)',
        );
        await settle(tester);

        await tester.tap(toRich);
        await settle(tester);

        expect(find.byType(DiaryEditor), findsOneWidget);
        expect(find.byType(DiaryMarkdownSourceEditor), findsNothing);
        final editor = tester.widget<DiaryEditor>(find.byType(DiaryEditor));
        expect(editor.controller.plainText, 'Day Two\nHello dart');

        final children = diaryBlockChildren(
          diaryBlocksRoot(editor.controller.document.toJson())!,
        );
        expect(children[0][kDiaryBlockTypeKey], kDiaryBlockHeading);
        expect(diaryBlockData(children[0])[kDiaryBlockLevelKey], 2);
        expect(children[2][kDiaryBlockTypeKey], kDiaryBlockImage);
        expect(
          diaryBlockData(children[2])[kDiaryBlockUrlKey],
          '/managed/media/pic.jpg',
        );

        // 整次源码编辑是一步可撤销事务。
        expect(editor.controller.hasUndo, isTrue);
        editor.controller.undo();
        await settle(tester);
        expect(editor.controller.plainText, 'Day One\nHello world');

        // 防抖后自动保存落库，且没有异常。
        editor.controller.redo();
        await tester.pump(const Duration(milliseconds: 700));
        expect(
          (await storedDiary(tester)).diary.contentText,
          'Day Two\nHello dart',
        );
        expect(tester.takeException(), isNull);
        await unmount(tester);
      },
    );
  }

  testWidgets('viewing source without edits does not mark dirty or write DB', (
    tester,
  ) async {
    await prepare(manualSave: true);
    await openEditor(tester);
    final l10n = l10nOf(tester);
    final before = await storedDiary(tester);

    Finder saveBtn() => find.ancestor(
      of: find.byTooltip(l10n.commonSave),
      matching: find.byType(IconButton),
    );
    expect(tester.widget<IconButton>(saveBtn()).onPressed, isNull);

    await tester.tap(find.byTooltip(l10n.diaryEditorSourceMode));
    await settle(tester);
    expect(tester.widget<IconButton>(saveBtn()).onPressed, isNull);

    await tester.tap(find.byTooltip(l10n.diaryEditorRichTextMode));
    await settle(tester);
    expect(tester.widget<IconButton>(saveBtn()).onPressed, isNull);

    // 直接返回不弹未保存对话框，也不更新 updatedAt。
    await tester.tap(find.byTooltip(l10n.commonBack));
    await settle(tester);
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.byType(EditDiaryPage), findsNothing);
    expect((await storedDiary(tester)).diary.updatedAt, before.diary.updatedAt);
    await unmount(tester);
  });

  testWidgets(
    'manual save writes edits made directly in Markdown source mode',
    (tester) async {
      await prepare(manualSave: true);
      await openEditor(tester);
      final l10n = l10nOf(tester);

      Finder saveBtn() => find.ancestor(
        of: find.byTooltip(l10n.commonSave),
        matching: find.byType(IconButton),
      );

      await tester.tap(find.byTooltip(l10n.diaryEditorSourceMode));
      await settle(tester);

      await tester.enterText(
        sourceField(),
        '# Saved From Source\n![Photo 1](media/pic.jpg)',
      );
      await tester.pump(const Duration(milliseconds: 700));
      // 手动保存模式不自动落库，但保存按钮立即可用。
      expect(
        (await storedDiary(tester)).diary.contentText,
        'Day One\nHello world',
      );
      expect(tester.widget<IconButton>(saveBtn()).onPressed, isNotNull);

      await tester.tap(saveBtn());
      await settle(tester);
      final saved = await storedDiary(tester);
      expect(saved.diary.contentText, 'Saved From Source');
      final savedDoc = decodeStoredDiaryBlocks(saved.diary.content);
      final nodes = diaryBlockChildren(diaryBlocksRoot(savedDoc)!);
      expect(nodes.last[kDiaryBlockTypeKey], kDiaryBlockImage);
      await unmount(tester);
    },
  );

  testWidgets('opening Find while in source mode switches back to rich text', (
    tester,
  ) async {
    await prepare();
    await openEditor(tester);
    final l10n = l10nOf(tester);

    await tester.tap(find.byTooltip(l10n.diaryEditorSourceMode));
    await settle(tester);
    expect(find.byType(DiaryMarkdownSourceEditor), findsOneWidget);

    await tester.tap(find.byTooltip(l10n.autoT0125));
    await settle(tester);
    await tester.tap(find.text(l10n.diaryFindReplace));
    await settle(tester);

    expect(find.byType(DiaryEditor), findsOneWidget);
    expect(find.byType(DiaryFindBar), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('create mode writes Markdown source and publishes as blocks', (
    tester,
  ) async {
    await prepare();
    await openEditor(tester, create: true);
    final l10n = l10nOf(tester);

    await tester.tap(find.byTooltip(l10n.diaryEditorSourceMode));
    await settle(tester);
    expect(find.byType(DiaryMarkdownSourceEditor), findsOneWidget);

    await tester.enterText(sourceField(), '# Fresh Note\n- [x] Done');
    await settle(tester);

    final publish = find.ancestor(
      of: find.byTooltip(l10n.autoT0136),
      matching: find.byType(IconButton),
    );
    await tester.tap(publish);
    await tester.pump();
    await PublishPanelDriver(tester).waitUntilPublished();
    await settle(tester);
    expect(find.byType(PublishDiaryPage), findsOneWidget);

    final all = await tester.runAsync(
      () => database.select(database.diaries).get(),
    );
    final published = all!.firstWhere((item) => item.diaryId != diaryId);
    expect(published.contentText, 'Fresh Note\nDone');
    final doc = decodeStoredDiaryBlocks(published.content);
    final nodes = diaryBlockChildren(diaryBlocksRoot(doc)!);
    expect(nodes[0][kDiaryBlockTypeKey], kDiaryBlockHeading);
    expect(nodes[1][kDiaryBlockTypeKey], kDiaryBlockTodoList);
    expect(diaryBlockData(nodes[1])[kDiaryBlockCheckedKey], isTrue);
    await unmount(tester);
  });

  testWidgets(
    'top-bar Share in Markdown source mode flushes edits and opens share sheet',
    (tester) async {
      await prepare();
      await openEditor(tester);
      final l10n = l10nOf(tester);

      await tester.tap(find.byTooltip(l10n.diaryEditorSourceMode));
      await settle(tester);
      await tester.enterText(
        sourceField(),
        '# Shared From Source\nFresh body\n![Photo 1](media/pic.jpg)',
      );
      await settle(tester);

      await tester.tap(find.byTooltip(l10n.previewShare));
      await settle(tester);

      expect(find.byType(DiaryShareTextPreview), findsOneWidget);
      final preview = tester.widget<DiaryShareTextPreview>(
        find.byType(DiaryShareTextPreview),
      );
      expect(preview.text, contains('Shared From Source'));
      expect(preview.text, contains('Fresh body'));

      Navigator.of(tester.element(find.byType(DiaryShareTextPreview))).pop();
      await settle(tester);
      await unmount(tester);
    },
  );

  testWidgets(
    'desktop: Ctrl+/ toggles between rich text and Markdown source mode',
    (tester) async {
      await prepare();
      await openEditor(tester, size: const Size(1280, 900));

      expect(find.byType(DiaryEditor), findsOneWidget);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.slash);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await settle(tester);
      expect(find.byType(DiaryMarkdownSourceEditor), findsOneWidget);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.slash);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await settle(tester);
      expect(find.byType(DiaryEditor), findsOneWidget);
      await unmount(tester);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.linux),
  );
}
