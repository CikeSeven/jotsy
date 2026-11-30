import 'dart:convert';

import 'package:appflowy_editor/appflowy_editor.dart' as af;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/database/diary_blocks/diary_blocks_schema.dart';
import 'package:node_diary/core/services/app_service.dart';
import 'package:node_diary/core/services/settings_service.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/diaries/controllers/diary_source_scroll_sync.dart';
import 'package:node_diary/ui/diaries/pages/edit_diary_page.dart';
import 'package:node_diary/ui/diaries/widgets/diary_editor/diary_editor.dart';
import 'package:node_diary/ui/diaries/widgets/diary_markdown_source/diary_markdown_source_editor.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../support/expressive_test_theme.dart';

/// 富文本与 Markdown 源码模式切换时的双向滚动与光标位置同步回归测试。
void main() {
  late AppDatabase database;
  late SettingsService settings;
  late String diaryId;

  const int totalParagraphs = 60;

  String longDocumentJson() => jsonEncode(<String, Object?>{
    kDiaryBlocksDocumentKey: <String, Object?>{
      kDiaryBlockTypeKey: kDiaryBlockPage,
      kDiaryBlockChildrenKey: <Map<String, Object?>>[
        for (var i = 0; i < totalParagraphs; i++)
          <String, Object?>{
            kDiaryBlockTypeKey: kDiaryBlockParagraph,
            kDiaryBlockDataKey: <String, Object?>{
              kDiaryBlockDeltaKey: <Map<String, Object?>>[
                <String, Object?>{
                  'insert':
                      'Paragraph #$i — steady scroll anchor line with enough '
                      'words to occupy vertical space in the diary body.',
                },
              ],
            },
          },
      ],
    },
  });

  Future<void> prepare() async {
    SharedPreferences.setMockInitialValues(const <String, Object>{});
    database = AppDatabase.forTesting(NativeDatabase.memory());
    settings = await SettingsService.create();
    diaryId = await database.createDiary(
      title: 'Long Diary Scroll Test',
      contentDocJson: longDocumentJson(),
      contentText: [
        for (var i = 0; i < totalParagraphs; i++) 'Paragraph #$i',
      ].join('\n'),
      metadataJson: '{}',
    );
  }

  tearDown(() => database.close());

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> openEditor(
    WidgetTester tester, {
    Brightness brightness = Brightness.light,
  }) async {
    tester.view.physicalSize = const Size(420, 760);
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
                    builder: (_) => EditDiaryPage(
                      diaryId: diaryId,
                      entryMode: EditDiaryEntryMode.edit,
                    ),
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

  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(Duration.zero);
  }

  AppLocalizations l10nOf(WidgetTester tester) =>
      tester.element(find.byType(EditDiaryPage)).l10n;

  DiaryEditor editorWidget(WidgetTester tester) =>
      tester.widget<DiaryEditor>(find.byType(DiaryEditor));

  DiaryMarkdownSourceEditor sourceWidget(WidgetTester tester) =>
      tester.widget<DiaryMarkdownSourceEditor>(
        find.byType(DiaryMarkdownSourceEditor),
      );

  Finder sourceField() =>
      find.byKey(const ValueKey<String>('diary-markdown-source-field'));

  for (final brightness in Brightness.values) {
    testWidgets(
      'editing in the middle keeps scroll position and caret across rich <-> '
      'source toggles (${brightness.name})',
      (tester) async {
        await prepare();
        await openEditor(tester, brightness: brightness);
        final l10n = l10nOf(tester);

        // 先滚到日记中间（第 30 段落在视口中部），并在第 30 段聚焦修改。
        final editor = editorWidget(tester);
        editor.scrollHandle!.jumpToItem(31, alignment: 0.4);
        await settle(tester);

        editor.focusNode!.requestFocus();
        editor.controller.state.selection = af.Selection.collapsed(
          af.Position(path: const <int>[30], offset: 13),
        );
        final tx = editor.controller.state.transaction
          ..insertText(
            editor.controller.document.nodeAtPath(const <int>[30])!,
            13,
            ' EDITED',
          );
        editor.controller.apply(tx);
        await settle(tester);

        final viewportBox = editor.scrollHandle!.viewportBox!;
        final richRects = editor.controller.state.selectionRects();
        expect(richRects, isNotEmpty);
        final richCaretDy = viewportBox
            .globalToLocal(richRects.first.topLeft)
            .dy;
        expect(richCaretDy, greaterThan(40));
        expect(richCaretDy, lessThan(720));

        // 切换到 Markdown 源码模式：不能跳回顶部，且光标和视口停在第 30 段附近。
        await tester.tap(find.byTooltip(l10n.diaryEditorSourceMode));
        await settle(tester);

        final source = sourceWidget(tester);
        expect(source.scrollController.offset, greaterThan(200));

        final sourceText = source.controller.text;
        final para30Start = sourceText.indexOf('Paragraph #30');
        final para30End = sourceText.indexOf('\n', para30Start);
        expect(
          source.controller.selection.extentOffset,
          inInclusiveRange(para30Start, para30End),
        );

        final editable = findSourceRenderEditable(
          source.fieldKey!.currentContext,
        )!;
        final sourceViewport =
            source.scrollController.position.context.storageContext
                    .findRenderObject()!
                as RenderBox;
        final caretRect = editable.getLocalRectForCaret(
          TextPosition(offset: source.controller.selection.extentOffset),
        );
        final sourceCaretDy =
            editable.localToGlobal(Offset.zero, ancestor: sourceViewport).dy +
            caretRect.top;
        expect(sourceCaretDy, closeTo(richCaretDy, 24.0));

        // 在源码模式第 30 段处继续编辑，并把光标留在修改处。
        final editedSource = sourceText.replaceFirst(
          'Paragraph #30 EDITED',
          'Paragraph #30 SOURCE-EDITED',
        );
        expect(editedSource, contains('Paragraph #30 SOURCE-EDITED'));
        final nextCaret =
            editedSource.indexOf('SOURCE-EDITED') + 'SOURCE-EDITED'.length;
        source.controller.value = TextEditingValue(
          text: editedSource,
          selection: TextSelection.collapsed(offset: nextCaret),
        );
        await settle(tester);

        // 切回富文本：页面保持在第 30 段（第 0 段仍在视口上方），选区留在第 30 段。
        await tester.tap(find.byTooltip(l10n.diaryEditorRichTextMode));
        await settle(tester);

        final backEditor = editorWidget(tester);
        expect(backEditor.controller.selection?.end.path, const <int>[30]);
        final visibleIndices = backEditor.scrollHandle!.visibleItems
            .map((item) => item.index)
            .toList();
        expect(visibleIndices, isNot(contains(0)));
        expect(visibleIndices, contains(31)); // 0 为页头，第 30 段在列表下标 31。
        expect(
          backEditor.controller.document
              .nodeAtPath(const <int>[30])!
              .delta!
              .toPlainText(),
          contains('SOURCE-EDITED'),
        );
        final backRects = backEditor.controller.state.selectionRects();
        expect(backRects, isNotEmpty);
        final backCaretDy = backEditor.scrollHandle!.viewportBox!
            .globalToLocal(backRects.first.topLeft)
            .dy;
        expect(backCaretDy, closeTo(sourceCaretDy, 32.0));

        await unmount(tester);
      },
    );
  }

  testWidgets(
    'unfocused browsing keeps scroll position across rich <-> source',
    (tester) async {
      await prepare();
      await openEditor(tester);
      final l10n = l10nOf(tester);

      // 未聚焦状态滚到第 25 段顶部。
      final editor = editorWidget(tester);
      editor.scrollHandle!.jumpToItem(26, alignment: 0.0);
      await settle(tester);
      expect(editor.focusNode!.hasFocus, isFalse);

      await tester.tap(find.byTooltip(l10n.diaryEditorSourceMode));
      await settle(tester);

      final source = sourceWidget(tester);
      expect(source.scrollController.offset, greaterThan(200));
      expect(source.focusNode.hasFocus, isFalse);

      // 在源码模式下继续向下滚到更深位置（接近尾部），再切回富文本。
      final deeper = (source.scrollController.position.maxScrollExtent * 0.78)
          .clamp(0.0, source.scrollController.position.maxScrollExtent);
      source.scrollController.jumpTo(deeper);
      await settle(tester);

      await tester.tap(find.byTooltip(l10n.diaryEditorRichTextMode));
      await settle(tester);

      final backEditor = editorWidget(tester);
      final minVisible = backEditor.scrollHandle!.visibleItems
          .map((item) => item.index)
          .reduce((a, b) => a < b ? a : b);
      // 应落在后半篇，而不是跳回顶部 0。
      expect(minVisible, greaterThan(25));
      await unmount(tester);
    },
  );

  testWidgets(
    'scrolled-away caret at top does not yank source view back to the top',
    (tester) async {
      await prepare();
      await openEditor(tester);
      final l10n = l10nOf(tester);

      // 先聚焦第 0 段，再把视口滚到第 40 段（旧光标已滚出视口上方）。
      final editor = editorWidget(tester);
      editor.focusNode!.requestFocus();
      editor.controller.state.selection = af.Selection.collapsed(
        af.Position(path: const <int>[0], offset: 0),
      );
      await settle(tester);

      editor.scrollHandle!.jumpToItem(41, alignment: 0.0);
      await settle(tester);

      await tester.tap(find.byTooltip(l10n.diaryEditorSourceMode));
      await settle(tester);

      final source = sourceWidget(tester);
      // 应停在第 40 段所在区域，而不是被第 0 段的旧光标拉回顶部。
      expect(source.scrollController.offset, greaterThan(400));
      expect(source.focusNode.hasFocus, isFalse);
      expect(sourceField(), findsOneWidget);
      await unmount(tester);
    },
  );

  for (final brightness in Brightness.values) {
    testWidgets(
      'dismissing the keyboard after toggling rich <-> source on a short '
      'diary does not shift the page downward (${brightness.name})',
      (tester) async {
        await prepare();
        tester.view.physicalSize = const Size(420, 760);
        tester.view.devicePixelRatio = 1;
        tester.view.viewInsets = const FakeViewPadding(bottom: 320);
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
              home: const EditDiaryPage(entryMode: EditDiaryEntryMode.create),
            ),
          ),
        );
        await settle(tester);
        final l10n = l10nOf(tester);

        // 首次进入编辑页、聚焦正文并记录页头（标题输入框）在屏幕中的位置。
        final editor = editorWidget(tester);
        editor.focusNode!.requestFocus();
        await settle(tester);
        final initialTitleTop = tester
            .getTopLeft(find.byType(TextField).first)
            .dy;

        // 键盘保持弹起状态：富文本 -> Markdown 源码 -> 切回富文本。
        await tester.tap(find.byTooltip(l10n.diaryEditorSourceMode));
        await settle(tester);
        await tester.tap(find.byTooltip(l10n.diaryEditorRichTextMode));
        await settle(tester);

        // 收起键盘：视口变高后整页不能跟着非零 Viewport.anchor 整体下移。
        tester.view.viewInsets = FakeViewPadding.zero;
        await settle(tester);

        final backEditor = editorWidget(tester);
        final headerItem = backEditor.scrollHandle!.visibleItems.firstWhere(
          (item) => item.index == 0,
        );
        expect(headerItem.leadingEdge, closeTo(0.0, 0.01));
        final titleTopAfterDismiss = tester
            .getTopLeft(find.byType(TextField).first)
            .dy;
        expect(titleTopAfterDismiss, closeTo(initialTitleTop, 2.0));
        expect(tester.takeException(), isNull);
        await unmount(tester);
      },
    );
  }

  testWidgets(
    'dismissing the keyboard after toggling rich <-> source mid-diary keeps '
    'content anchored instead of shifting down',
    (tester) async {
      await prepare();
      await openEditor(tester);
      final l10n = l10nOf(tester);

      // 先滚到第 30 段中部、弹起键盘并聚焦第 30 段。
      final editor = editorWidget(tester);
      editor.scrollHandle!.jumpToItem(31, alignment: 0.0);
      await settle(tester);
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await settle(tester);

      editor.focusNode!.requestFocus();
      editor.controller.state.selection = af.Selection.collapsed(
        af.Position(path: const <int>[30], offset: 5),
      );
      await settle(tester);

      // 键盘弹起状态下：富文本 -> 源码 -> 切回富文本。
      await tester.tap(find.byTooltip(l10n.diaryEditorSourceMode));
      await settle(tester);
      await tester.tap(find.byTooltip(l10n.diaryEditorRichTextMode));
      await settle(tester);

      final backEditor = editorWidget(tester);
      final beforeRects = backEditor.controller.state.selectionRects();
      expect(beforeRects, isNotEmpty);
      final caretDyBeforeDismiss = backEditor.scrollHandle!.viewportBox!
          .globalToLocal(beforeRects.first.topLeft)
          .dy;

      // 收起键盘：当前可见段落不应随视口增高向下漂移。
      tester.view.viewInsets = FakeViewPadding.zero;
      await settle(tester);

      final afterRects = backEditor.controller.state.selectionRects();
      expect(afterRects, isNotEmpty);
      final caretDyAfterDismiss = backEditor.scrollHandle!.viewportBox!
          .globalToLocal(afterRects.first.topLeft)
          .dy;
      expect(caretDyAfterDismiss, closeTo(caretDyBeforeDismiss, 2.0));
      expect(tester.takeException(), isNull);
      await unmount(tester);
    },
  );
}
