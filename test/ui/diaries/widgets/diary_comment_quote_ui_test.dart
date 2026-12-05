import 'package:appflowy_editor/appflowy_editor.dart' as af;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/services/diary_typography.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/diaries/controllers/diary_editor_controller.dart';
import 'package:node_diary/ui/diaries/controllers/diary_quote_annotation_controller.dart';
import 'package:node_diary/ui/diaries/widgets/diary_comments/diary_comment_focus_controller.dart';
import 'package:node_diary/ui/diaries/widgets/diary_comments/diary_comment_quote_card.dart';
import 'package:node_diary/ui/diaries/widgets/diary_comments/diary_comment_sheet.dart';
import 'package:node_diary/ui/diaries/widgets/diary_comments/diary_comments_section.dart';
import 'package:node_diary/ui/diaries/widgets/diary_comments/diary_quote_picker_sheet.dart';
import 'package:node_diary/ui/diaries/widgets/diary_editor/diary_editor.dart';
import 'package:node_diary/ui/diaries/widgets/diary_editor/diary_editor_selection_menu_items.dart';
import 'package:node_diary/ui/diaries/widgets/diary_editor/diary_quote_tap_layer.dart';
import 'package:node_diary/ui/diaries/viewmodels/diary_text_appearance.dart';

/// 引用评论的 UI 组件测试：卡片、写留言引用预览、重叠选择面板、自动展开聚焦、
/// 选区菜单入口及明暗主题兼容性。
void main() {
  Widget wrapApp(Widget child, {Brightness brightness = Brightness.light}) {
    return ProviderScope(
      child: MaterialApp(
        locale: const Locale('zh'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: ThemeData(
          useMaterial3: true,
          colorScheme: ColorScheme.fromSeed(
            seedColor: const Color(0xFF1E6586),
            brightness: brightness,
          ),
        ),
        home: Scaffold(body: child),
      ),
    );
  }

  const sampleQuote = DiaryCommentQuote(
    text: '海风很轻，浪花拍在脚背上',
    prefix: '傍晚时分，',
    suffix: '。',
  );

  group('DiaryCommentQuoteCard', () {
    for (final brightness in Brightness.values) {
      testWidgets(
        'renders anchored & detached states in ${brightness.name} theme',
        (WidgetTester tester) async {
          var tapped = false;
          await tester.pumpWidget(
            wrapApp(
              Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  DiaryCommentQuoteCard(
                    quote: sampleQuote,
                    anchored: true,
                    onTap: () => tapped = true,
                  ),
                  const SizedBox(height: 12),
                  const DiaryCommentQuoteCard(
                    quote: sampleQuote,
                    anchored: false,
                  ),
                ],
              ),
              brightness: brightness,
            ),
          );

          expect(find.text('海风很轻，浪花拍在脚背上'), findsNWidgets(2));
          expect(find.text('原文已变动'), findsOneWidget);

          await tester.tap(find.byType(DiaryCommentQuoteCard).first);
          expect(tapped, isTrue);
        },
      );
    }
  });

  group('DiaryCommentSheet quote composer banner', () {
    testWidgets('shows initialQuote, allows saving with quote or removing it', (
      WidgetTester tester,
    ) async {
      DiaryCommentDraft? result;
      await tester.pumpWidget(
        wrapApp(
          Builder(
            builder: (BuildContext context) => ElevatedButton(
              onPressed: () async {
                result = await showDiaryCommentSheet(
                  context,
                  title: '写留言 · 当天写下',
                  moodOptions: const <String>['😀'],
                  initialQuote: sampleQuote,
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      );

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(find.text('海风很轻，浪花拍在脚背上'), findsOneWidget);
      await tester.enterText(find.byType(TextField), '真喜欢这一刻');
      await tester.pump();
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();

      expect(result, isNotNull);
      expect(result!.content, '真喜欢这一刻');
      expect(result!.quote, sampleQuote);

      // 再次打开并点移除引用后保存：draft.quote 应为 null。
      result = null;
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('移除引用'));
      await tester.pumpAndSettle();
      expect(find.text('海风很轻，浪花拍在脚背上'), findsNothing);

      await tester.enterText(find.byType(TextField), '普通留言');
      await tester.pump();
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();

      expect(result?.content, '普通留言');
      expect(result?.quote, isNull);
    });
  });

  group('DiaryCommentsSection focus & auto-expand', () {
    testWidgets('auto-expands folded comments and activates glow on target', (
      WidgetTester tester,
    ) async {
      final createdAt = DateTime(2026, 4, 1, 8, 0);
      final comments = <DiaryCommentRow>[
        for (var i = 0; i < 7; i++)
          DiaryCommentRow(
            id: i + 1,
            commentId: 'c-$i',
            diaryId: 'd-1',
            content: '第 $i 条留言',
            createdAt: createdAt.add(Duration(days: i)),
            quote: i == 2 ? encodeDiaryCommentQuote(sampleQuote) : null,
          ),
      ];
      final focus = DiaryCommentsFocusController();
      addTearDown(focus.dispose);
      late BuildContext capturedContext;

      await tester.pumpWidget(
        wrapApp(
          SingleChildScrollView(
            child: Builder(
              builder: (BuildContext context) {
                capturedContext = context;
                return DiaryCommentsSection(
                  data: DiaryPreviewComments(
                    diaryCreatedAt: createdAt,
                    comments: comments,
                    focusController: focus,
                  ),
                );
              },
            ),
          ),
        ),
      );

      // 初始折叠：第 2 条处于折叠区不可见。
      expect(find.text('第 2 条留言'), findsNothing);

      final focusFuture = focus.focusComment(capturedContext, 'c-2');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      final found = await focusFuture;
      expect(found, isTrue);
      expect(find.text('第 2 条留言'), findsOneWidget);
      expect(focus.glowingCommentId, 'c-2');
      // 跑完微光动画后自动清除。
      await tester.pump(const Duration(seconds: 2));
      expect(focus.glowingCommentId, isNull);
    });
  });

  group('DiaryQuotePickerSheet', () {
    testWidgets('returns jump target or add action for overlapping quotes', (
      WidgetTester tester,
    ) async {
      final createdAt = DateTime(2026, 4, 1);
      final rows = <DiaryCommentRow>[
        DiaryCommentRow(
          id: 1,
          commentId: 'c-a',
          diaryId: 'd-1',
          content: '第一条评论内容',
          mood: '😀',
          createdAt: createdAt.add(const Duration(days: 1)),
          quote: encodeDiaryCommentQuote(sampleQuote),
        ),
        DiaryCommentRow(
          id: 2,
          commentId: 'c-b',
          diaryId: 'd-1',
          content: '第二条评论内容',
          createdAt: createdAt.add(const Duration(days: 2)),
          quote: encodeDiaryCommentQuote(sampleQuote),
        ),
      ];

      DiaryQuotePickerResult? result;
      await tester.pumpWidget(
        wrapApp(
          Builder(
            builder: (BuildContext context) => ElevatedButton(
              onPressed: () async {
                result = await showDiaryQuotePickerSheet(
                  context,
                  diaryCreatedAt: createdAt,
                  comments: rows,
                );
              },
              child: const Text('pick'),
            ),
          ),
        ),
      );

      await tester.tap(find.text('pick'));
      await tester.pumpAndSettle();

      expect(find.text('此处有 2 条引用评论'), findsOneWidget);
      await tester.tap(find.text('第二条评论内容'));
      await tester.pumpAndSettle();
      expect(result, isA<DiaryQuotePickerJump>());
      expect((result! as DiaryQuotePickerJump).commentId, 'c-b');

      // 点击底部「为这段文字追加评论」。
      await tester.tap(find.text('pick'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('为这段文字追加评论'));
      await tester.pumpAndSettle();
      expect(result, isA<DiaryQuotePickerAdd>());
      expect((result! as DiaryQuotePickerAdd).quote, sampleQuote);
    });
  });

  group('Selection menu & body tap integration', () {
    testWidgets(
      'selection menu exposes Quote comment only when handler is set',
      (WidgetTester tester) async {
        final doc = af.Document(
          root: af.pageNode(
            children: <af.Node>[af.paragraphNode(text: '晚风吹过海面')],
          ),
        );
        final controller = DiaryEditorController(document: doc, readOnly: true);
        addTearDown(controller.dispose);
        controller.state.selection = af.Selection.single(
          path: <int>[0],
          startOffset: 0,
          endOffset: 4,
        );

        late BuildContext ctx;
        await tester.pumpWidget(
          wrapApp(
            Builder(
              builder: (BuildContext context) {
                ctx = context;
                return const SizedBox.shrink();
              },
            ),
          ),
        );

        final withoutHandler = diaryEditorSelectionMenuItems(
          ctx,
          controller,
          dismiss: () {},
          afterCopy: () {},
        );
        expect(withoutHandler.any((a) => a.label == '引用评论'), isFalse);

        var invoked = false;
        controller.quoteCommentSelectionHandler = () => invoked = true;
        final withHandler = diaryEditorSelectionMenuItems(
          ctx,
          controller,
          dismiss: () {},
          afterCopy: () {},
        );
        final action = withHandler.firstWhere((a) => a.label == '引用评论');
        action.onPressed();
        expect(invoked, isTrue);
      },
    );

    testWidgets(
      'tapping quoted text in read-only DiaryEditor triggers onTapQuote',
      (WidgetTester tester) async {
        final doc = af.Document(
          root: af.pageNode(
            children: <af.Node>[af.paragraphNode(text: '傍晚时分，海风很轻，浪花拍在脚背上。')],
          ),
        );
        final editorController = DiaryEditorController(
          document: doc,
          readOnly: true,
        );
        final quoteAnnotations = DiaryQuoteAnnotationController()
          ..attachEditor(editorController)
          ..updateComments(<DiaryCommentRow>[
            DiaryCommentRow(
              id: 1,
              commentId: 'c-hit',
              diaryId: 'd-1',
              content: '好温柔的句子',
              createdAt: DateTime(2026, 4, 5),
              quote: encodeDiaryCommentQuote(sampleQuote),
            ),
          ]);
        addTearDown(() {
          quoteAnnotations.dispose();
          editorController.dispose();
        });

        List<String>? tappedIds;
        await tester.pumpWidget(
          wrapApp(
            DiaryQuoteGlowHost(
              controller: quoteAnnotations,
              child: SingleChildScrollView(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: DiaryEditor(
                    controller: editorController,
                    appearance: const DiaryTextAppearance(
                      typography: DiaryTypography(),
                    ),
                    shrinkWrap: true,
                    quoteAnnotations: quoteAnnotations,
                    onTapQuote: (List<String> ids) => tappedIds = ids,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 未引用文字区域点击不触发跳转，精确点击引用区间内触发回调。
        final node = editorController.document.root.children.first;
        final selectable = node.selectable!;
        final unquotedRects = selectable.getRectsInSelection(
          af.Selection.single(path: node.path, startOffset: 0, endOffset: 4),
          shiftWithBaseOffset: true,
        );
        final unquotedCenter = selectable
            .transformRectToGlobal(
              unquotedRects.first,
              shiftWithBaseOffset: true,
            )
            .center;
        await tester.tapAt(unquotedCenter);
        await tester.pump(const Duration(milliseconds: 500));
        expect(tappedIds, isNull);

        final quotedRects = selectable.getRectsInSelection(
          af.Selection.single(path: node.path, startOffset: 5, endOffset: 17),
          shiftWithBaseOffset: true,
        );
        final quotedCenter = selectable
            .transformRectToGlobal(quotedRects.first, shiftWithBaseOffset: true)
            .center;
        expect(quoteAnnotations.spansForNode(node), hasLength(1));
        expect(
          quoteAnnotations.hitTestGlobal(quotedCenter)?.commentIds,
          <String>['c-hit'],
        );
        await tester.tapAt(quotedCenter);
        await tester.pumpAndSettle();

        expect(tappedIds, <String>['c-hit']);
      },
    );
  });
}
