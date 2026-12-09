import 'dart:async';

import 'package:appflowy_editor/appflowy_editor.dart' as af;
import 'package:drift/native.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/database/diary_blocks/diary_link_target.dart';
import 'package:node_diary/core/services/app_features.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/diaries/controllers/diary_editor_controller.dart';
import 'package:node_diary/ui/diaries/controllers/diary_link_editing.dart';
import 'package:node_diary/ui/diaries/models/diary_link_candidate.dart';
import 'package:node_diary/ui/diaries/widgets/diary_editor/diary_block_commands.dart';
import 'package:node_diary/ui/widgets/text_selection_menu/app_text_context_menu.dart';

import '../../../support/diary_link_editor_harness.dart';

Map<String, Object?> _card(DiaryLinkTarget target, String title) => {
  'type': 'link_card',
  'data': diaryLinkCardData(target, title),
};

void main() {
  late AppDatabase db;
  late String notebookId;
  late String diaryId;

  setUpAll(() => initializeDateFormatting());
  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    notebookId = await db.createNotebook(name: '旅行手账');
    diaryId = await db.createDiary(
      title: '旅行的第一天',
      contentDocJson: '[{"insert":"出发去海边\\n"}]',
      contentText: '出发去海边',
      metadataJson: '{}',
    );
  });
  tearDown(() => db.close());

  test('card commands follow the link source and the notebooks switch', () {
    final l10n = lookupAppLocalizations(const Locale('zh'));
    List<String> labels({
      void Function(DiaryLinkKind)? onLinkCard,
      bool notebookCards = false,
    }) => [
      for (final command in diaryBlockCommands(
        l10n,
        onLinkCard: onLinkCard,
        notebookCards: notebookCards,
      ))
        command.label,
    ];
    expect(labels(), isNot(contains('日记卡片')));
    expect(labels(onLinkCard: (_) {}), contains('日记卡片'));
    expect(labels(onLinkCard: (_) {}), isNot(contains('日记本卡片')));
    expect(
      labels(onLinkCard: (_) {}, notebookCards: true),
      containsAll(['日记卡片', '日记本卡片']),
    );
  });

  testWidgets('the / card command searches in card mode and inserts a card', (
    tester,
  ) async {
    final node = FocusNode();
    addTearDown(node.dispose);
    final controller = DiaryEditorController.fromContent(
      '',
      linkSource: const DiaryLinkSource(),
    );
    controller.select(af.Selection.single(path: [0], startOffset: 0));
    await pumpLinkEditor(tester, db, controller, focusNode: node);
    final prefix = await focusLinkEditor(tester, node);

    await typeIntoLinkEditor(tester, prefix, '/');
    await typeIntoLinkEditor(tester, prefix, '/日记卡片');
    await tester.tap(find.text('日记卡片'));
    await settleLinkEditor(tester);
    // 卡片模式只列日记，菜单标题写明在插入卡片。
    expect(find.text('日记卡片'), findsOneWidget);
    expect(find.text('旅行手账'), findsNothing);
    await tester.tap(find.text('旅行的第一天'));
    await settleLinkEditor(tester);

    final children = controller.document.root.children;
    expect(children.map((node) => node.type), ['link_card', 'paragraph']);
    expect(children.first.attributes, {
      'target': 'jotsy://diary/$diaryId',
      'title': '旅行的第一天',
    });
    // `/日记卡片` 与 `@` 都删掉了。
    expect(children.last.delta!.toPlainText(), isEmpty);
    await unmountLinkEditor(tester);
  });

  testWidgets('cards show live content, missing and private targets', (
    tester,
  ) async {
    // 测试体在假异步里，写库放进真实异步。
    final secret = (await tester.runAsync(() async {
      final locked = await db.createNotebook(
        name: '秘密',
        visibility: NotebookVisibility.locked,
      );
      return db.createDiary(
        title: '不能说的事',
        contentDocJson: '[{"insert":"秘密\\n"}]',
        contentText: '秘密',
        metadataJson: '{}',
        notebookIds: [locked],
      );
    }))!;
    final controller = DiaryEditorController.fromContent(
      linkTestDocument([
        _card(DiaryLinkTarget.diary(diaryId), '旧标题'),
        _card(const DiaryLinkTarget.diary('gone'), '早就删了'),
        _card(DiaryLinkTarget.diary(secret), '不能说的事'),
        _card(DiaryLinkTarget.notebook(notebookId), '旅行手账'),
      ]),
      readOnly: true,
    );
    await pumpLinkEditor(tester, db, controller);

    // 显示实时标题与摘要，不用快照。
    expect(find.text('旅行的第一天'), findsOneWidget);
    expect(find.text('出发去海边'), findsOneWidget);
    expect(find.text('旧标题'), findsNothing);
    // 目标不存在：快照 + 说明。
    expect(find.text('早就删了'), findsOneWidget);
    expect(find.text('这篇日记不存在或已删除'), findsOneWidget);
    // 私密日记不露出标题。
    expect(find.text('私密日记'), findsOneWidget);
    expect(find.text('不能说的事'), findsNothing);
    // 日记本：本名与篇数。
    expect(find.text('旅行手账'), findsOneWidget);
    expect(find.text('0 篇'), findsOneWidget);
    await unmountLinkEditor(tester);
  });

  testWidgets('notebook cards are inert while notebooks are off', (
    tester,
  ) async {
    final controller = DiaryEditorController.fromContent(
      linkTestDocument([_card(DiaryLinkTarget.notebook(notebookId), '旅行手账')]),
      readOnly: true,
    );
    await pumpLinkEditor(
      tester,
      db,
      controller,
      features: AppFeatures.defaults.copyWith(notebooks: false),
    );
    expect(find.text('旅行手账'), findsOneWidget);
    expect(find.text('0 篇'), findsNothing);
    final card = find.ancestor(
      of: find.text('旅行手账'),
      matching: find.byType(InkWell),
    );
    expect(tester.widget<InkWell>(card.first).onTap, isNull);
    await unmountLinkEditor(tester);
  });

  testWidgets('editing: the card menu converts to an inline link or deletes', (
    tester,
  ) async {
    final controller = DiaryEditorController.fromContent(
      linkTestDocument([
        _card(DiaryLinkTarget.diary(diaryId), '旧标题'),
        _card(DiaryLinkTarget.notebook(notebookId), '旅行手账'),
        linkTestParagraph([
          {'insert': '末尾'},
        ]),
      ]),
      linkSource: const DiaryLinkSource(),
    );
    await pumpLinkEditor(tester, db, controller);

    await tester.tap(find.text('旅行的第一天'));
    await settleLinkEditor(tester);
    expect(find.text('打开'), findsOneWidget);
    await tester.tap(find.text('转为行内链接'));
    await settleLinkEditor(tester);
    expect(controller.document.nodeAtPath([0])!.type, 'paragraph');
    // 行内链接的文字取卡片的快照。
    expect(linkTestDelta(controller), [
      {
        'insert': '旧标题',
        'attributes': {'href': 'jotsy://diary/$diaryId'},
      },
    ]);

    // 日记本卡片在编辑态不提供“打开”（会回到首页关掉正在写的这篇）。
    await tester.tap(find.text('旅行手账'));
    await settleLinkEditor(tester);
    expect(find.text('打开'), findsNothing);
    await tester.tap(find.text('删除'));
    await settleLinkEditor(tester);
    expect(controller.document.root.children.map((node) => node.type), [
      'paragraph',
      'paragraph',
    ]);
    await unmountLinkEditor(tester);
  });

  testWidgets(
    'editing: notebook cards hide convert-to-inline while notebooks are off',
    (tester) async {
      final controller = DiaryEditorController.fromContent(
        linkTestDocument([_card(DiaryLinkTarget.notebook(notebookId), '旅行手账')]),
        linkSource: const DiaryLinkSource(),
      );
      await pumpLinkEditor(
        tester,
        db,
        controller,
        features: AppFeatures.defaults.copyWith(notebooks: false),
      );

      await tester.tap(find.text('旅行手账'));
      await settleLinkEditor(tester);
      expect(find.text('转为行内链接'), findsNothing);
      expect(find.text('删除'), findsOneWidget);
      await tester.tap(find.text('删除'));
      await settleLinkEditor(tester);
      await unmountLinkEditor(tester);
    },
  );

  group('inline diary link to card conversion', () {
    Future<void> releaseLongPress(
      WidgetTester tester,
      DiaryEditorController controller,
      af.Selection selection,
    ) async {
      unawaited(
        controller.state.updateSelectionWithReason(
          selection,
          reason: af.SelectionUpdateReason.uiEvent,
          extraInfo: {af.selectionExtraInfoDoNotAttachTextService: false},
        ),
      );
      await settleLinkEditor(tester);
    }

    testWidgets(
      'phone long press on a diary link shows To card first even on narrow screens and converts the whole link in one undo step',
      (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final controller = DiaryEditorController.fromContent(
          linkTestDocument([
            linkTestParagraph([
              {'insert': '今天重读了'},
              {
                'insert': '旅行的第一天',
                'attributes': {'href': 'jotsy://diary/$diaryId'},
              },
              {'insert': '真好'},
            ]),
          ]),
          linkSource: const DiaryLinkSource(),
        );
        await pumpLinkEditor(tester, db, controller);

        // 模拟 Android 长按分词只选中链接中的一部分（“旅行”）。
        await releaseLongPress(
          tester,
          controller,
          af.Selection.single(path: [0], startOffset: 5, endOffset: 7),
        );
        expect(find.byType(AppTextSelectionToolbar), findsOneWidget);
        expect(find.text('转为卡片'), findsOneWidget);
        // 360dp 窄屏上仍直接展示在主行最前，不藏进「更多」。
        expect(
          tester.getCenter(find.text('转为卡片')).dx,
          lessThan(tester.getCenter(find.text('复制')).dx),
        );

        await tester.tap(find.text('转为卡片'));
        await settleLinkEditor(tester);
        expect(find.byType(AppTextSelectionToolbar), findsNothing);
        expect(controller.document.root.children.map((node) => node.type), [
          'paragraph',
          'link_card',
          'paragraph',
        ]);
        expect(linkTestDelta(controller, [0]), [
          {'insert': '今天重读了'},
        ]);
        expect(controller.document.nodeAtPath([1])!.attributes, {
          'target': 'jotsy://diary/$diaryId',
          'title': '旅行的第一天',
        });
        expect(linkTestDelta(controller, [2]), [
          {'insert': '真好'},
        ]);

        // 一步撤销恢复整段原文与行内链接。
        controller.undo();
        await settleLinkEditor(tester);
        expect(controller.document.root.children.map((node) => node.type), [
          'paragraph',
        ]);
        expect(linkTestDelta(controller, [0]), [
          {'insert': '今天重读了'},
          {
            'insert': '旅行的第一天',
            'attributes': {'href': 'jotsy://diary/$diaryId'},
          },
          {'insert': '真好'},
        ]);
        await unmountLinkEditor(tester);
      },
    );

    testWidgets(
      'phone caret long press (iOS) on a diary link offers To card and round-trips without extra blank lines',
      (tester) async {
        final controller = DiaryEditorController.fromContent(
          linkTestDocument([
            _card(DiaryLinkTarget.diary(diaryId), '旅行的第一天'),
            linkTestParagraph([]),
          ]),
          linkSource: const DiaryLinkSource(),
        );
        await pumpLinkEditor(tester, db, controller);

        // 先从卡片转为行内链接。
        await tester.tap(find.text('旅行的第一天'));
        await settleLinkEditor(tester);
        await tester.tap(find.text('转为行内链接'));
        await settleLinkEditor(tester);
        expect(controller.document.root.children.map((node) => node.type), [
          'paragraph',
          'paragraph',
        ]);

        // 模拟 iOS 长按落下折叠光标在行内链接内。
        await releaseLongPress(
          tester,
          controller,
          af.Selection.collapsed(af.Position(path: [0], offset: 2)),
        );
        expect(find.byType(AppTextSelectionToolbar), findsOneWidget);
        expect(find.text('转为卡片'), findsOneWidget);

        await tester.tap(find.text('转为卡片'));
        await settleLinkEditor(tester);
        // 后面原本就有空段落，往返转换不凭空多插空行。
        expect(controller.document.root.children.map((node) => node.type), [
          'link_card',
          'paragraph',
        ]);
        expect(controller.document.nodeAtPath([0])!.attributes, {
          'target': 'jotsy://diary/$diaryId',
          'title': '旅行的第一天',
        });
        await unmountLinkEditor(tester);
      },
    );

    testWidgets(
      'desktop right-clicking an inline diary link offers To card at top',
      (tester) async {
        final controller = DiaryEditorController.fromContent(
          linkTestDocument([
            linkTestParagraph([
              {
                'insert': '旅行手账',
                'attributes': {'href': 'jotsy://notebook/$notebookId'},
              },
            ]),
          ]),
          linkSource: const DiaryLinkSource(),
        );
        await pumpLinkEditor(tester, db, controller);
        controller.select(
          af.Selection.collapsed(af.Position(path: [0], offset: 2)),
        );
        await settleLinkEditor(tester);

        final point = controller.state.selectionRects().first.center;
        await tester.tapAt(
          point,
          buttons: kSecondaryMouseButton,
          kind: PointerDeviceKind.mouse,
        );
        await settleLinkEditor(tester);
        expect(find.byType(AppTextContextMenuPanel), findsOneWidget);
        expect(find.text('转为卡片'), findsOneWidget);

        await tester.tap(find.text('转为卡片'));
        await settleLinkEditor(tester);
        expect(controller.document.root.children.map((node) => node.type), [
          'link_card',
          'paragraph',
        ]);
        expect(controller.document.nodeAtPath([0])!.attributes, {
          'target': 'jotsy://notebook/$notebookId',
          'title': '旅行手账',
        });
        await unmountLinkEditor(tester);
      },
      variant: TargetPlatformVariant({
        TargetPlatform.linux,
        TargetPlatform.windows,
      }),
    );

    testWidgets(
      'does not offer To card for web links, mixed selection, readonly, template editor, tables, or disabled notebooks',
      (tester) async {
        Future<void> checkAbsent(
          DiaryEditorController controller,
          af.Selection selection, {
          AppFeatures features = AppFeatures.defaults,
        }) async {
          await pumpLinkEditor(tester, db, controller, features: features);
          controller.select(selection);
          await settleLinkEditor(tester);
          expect(find.text('转为卡片'), findsNothing);
          await unmountLinkEditor(tester);
        }

        // 1. 普通网址链接。
        await checkAbsent(
          DiaryEditorController.fromContent(
            linkTestDocument([
              linkTestParagraph([
                {
                  'insert': '示例网站',
                  'attributes': {'href': 'https://example.com'},
                },
              ]),
            ]),
            linkSource: const DiaryLinkSource(),
          ),
          af.Selection.single(path: [0], startOffset: 0, endOffset: 4),
        );

        // 2. 混合选区（普通文字 + 日记链接）。
        await checkAbsent(
          DiaryEditorController.fromContent(
            linkTestDocument([
              linkTestParagraph([
                {'insert': '前缀'},
                {
                  'insert': '旅行的第一天',
                  'attributes': {'href': 'jotsy://diary/$diaryId'},
                },
              ]),
            ]),
            linkSource: const DiaryLinkSource(),
          ),
          af.Selection.single(path: [0], startOffset: 0, endOffset: 4),
        );

        // 3. 只读正文。
        await checkAbsent(
          DiaryEditorController.fromContent(
            linkTestDocument([
              linkTestParagraph([
                {
                  'insert': '旅行的第一天',
                  'attributes': {'href': 'jotsy://diary/$diaryId'},
                },
              ]),
            ]),
            readOnly: true,
            linkSource: const DiaryLinkSource(),
          ),
          af.Selection.single(path: [0], startOffset: 0, endOffset: 6),
        );

        // 4. 模板编辑页（无 linkSource）。
        await checkAbsent(
          DiaryEditorController.fromContent(
            linkTestDocument([
              linkTestParagraph([
                {
                  'insert': '旅行的第一天',
                  'attributes': {'href': 'jotsy://diary/$diaryId'},
                },
              ]),
            ]),
          ),
          af.Selection.single(path: [0], startOffset: 0, endOffset: 6),
        );

        // 5. 日记本功能关闭时的日记本链接。
        await checkAbsent(
          DiaryEditorController.fromContent(
            linkTestDocument([
              linkTestParagraph([
                {
                  'insert': '旅行手账',
                  'attributes': {'href': 'jotsy://notebook/$notebookId'},
                },
              ]),
            ]),
            linkSource: const DiaryLinkSource(),
          ),
          af.Selection.single(path: [0], startOffset: 0, endOffset: 4),
          features: AppFeatures.defaults.copyWith(notebooks: false),
        );

        // 6. 表格格子里的行内日记链接。
        final tableController = DiaryEditorController.fromContent(
          linkTestDocument([
            {
              'type': 'table',
              'data': {'colsLen': 1, 'rowsLen': 1},
              'children': [
                {
                  'type': 'table/cell',
                  'data': {'rowPosition': 0, 'colPosition': 0},
                  'children': [
                    linkTestParagraph([
                      {
                        'insert': '旅行的第一天',
                        'attributes': {'href': 'jotsy://diary/$diaryId'},
                      },
                    ]),
                  ],
                },
              ],
            },
          ]),
          linkSource: const DiaryLinkSource(),
        );
        tableController.select(
          af.Selection.single(path: [0, 0, 0], startOffset: 0, endOffset: 6),
        );
        expect(
          convertibleDiaryInlineLinkAtSelection(
            tableController,
            notebooksEnabled: true,
          ),
          isNull,
        );
        expect(
          convertDiaryInlineLinkToCard(tableController, fallback: '日记'),
          isFalse,
        );
        tableController.dispose();
      },
    );

    test(
      'convertDiaryInlineLinkToCard splits leading/trailing links and lifts children',
      () {
        // 链接在块开头：原块保留后半段，卡片插在前面，一步撤销。
        final leading = DiaryEditorController.fromContent(
          linkTestDocument([
            linkTestParagraph([
              {
                'insert': '旅行的第一天',
                'attributes': {'href': 'jotsy://diary/$diaryId'},
              },
              {'insert': ' 的回忆'},
            ]),
          ]),
          linkSource: const DiaryLinkSource(),
        );
        leading.select(
          af.Selection.single(path: [0], startOffset: 0, endOffset: 6),
        );
        expect(convertDiaryInlineLinkToCard(leading, fallback: '日记'), isTrue);
        expect(leading.document.root.children.map((node) => node.type), [
          'link_card',
          'paragraph',
        ]);
        expect(linkTestDelta(leading, [1]), [
          {'insert': ' 的回忆'},
        ]);
        leading.undo();
        expect(leading.document.root.children.map((node) => node.type), [
          'paragraph',
        ]);
        leading.dispose();

        // 链接独占带子块的列表项：子块提到卡片后面，不丢失内容。
        final withChild = DiaryEditorController.fromContent(
          linkTestDocument([
            {
              'type': 'bulleted_list',
              'data': {
                'delta': [
                  {
                    'insert': '旅行的第一天',
                    'attributes': {'href': 'jotsy://diary/$diaryId'},
                  },
                ],
              },
              'children': [
                linkTestParagraph([
                  {'insert': '缩进子块'},
                ]),
              ],
            },
          ]),
          linkSource: const DiaryLinkSource(),
        );
        withChild.select(
          af.Selection.single(path: [0], startOffset: 0, endOffset: 6),
        );
        expect(convertDiaryInlineLinkToCard(withChild, fallback: '日记'), isTrue);
        expect(withChild.document.root.children.map((node) => node.type), [
          'link_card',
          'paragraph',
        ]);
        expect(withChild.document.nodeAtPath([0])!.children, isEmpty);
        expect(linkTestDelta(withChild, [1]), [
          {'insert': '缩进子块'},
        ]);
        withChild.undo();
        expect(withChild.document.root.children.map((node) => node.type), [
          'bulleted_list',
        ]);
        expect(withChild.document.nodeAtPath([0])!.children, hasLength(1));
        withChild.dispose();
      },
    );

    testWidgets(
      'dark theme: bidirectional conversion works between card and inline link',
      (tester) async {
        final controller = DiaryEditorController.fromContent(
          linkTestDocument([
            linkTestParagraph([
              {
                'insert': '旅行的第一天',
                'attributes': {'href': 'jotsy://diary/$diaryId'},
              },
            ]),
          ]),
          linkSource: const DiaryLinkSource(),
        );
        await pumpLinkEditor(
          tester,
          db,
          controller,
          brightness: Brightness.dark,
        );

        await releaseLongPress(
          tester,
          controller,
          af.Selection.single(path: [0], startOffset: 0, endOffset: 6),
        );
        expect(find.text('转为卡片'), findsOneWidget);
        await tester.tap(find.text('转为卡片'));
        await settleLinkEditor(tester);
        expect(controller.document.root.children.map((node) => node.type), [
          'link_card',
          'paragraph',
        ]);

        await tester.tap(find.text('旅行的第一天'));
        await settleLinkEditor(tester);
        expect(find.text('转为行内链接'), findsOneWidget);
        await tester.tap(find.text('转为行内链接'));
        await settleLinkEditor(tester);
        expect(controller.document.root.children.map((node) => node.type), [
          'paragraph',
          'paragraph',
        ]);
        expect(tester.takeException(), isNull);
        await unmountLinkEditor(tester);
      },
    );
  });
}
