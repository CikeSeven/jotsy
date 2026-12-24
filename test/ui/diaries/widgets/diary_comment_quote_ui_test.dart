import 'package:appflowy_editor/appflowy_editor.dart' as af;
import 'package:drift/native.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/services/app_features.dart';
import 'package:node_diary/core/services/app_service.dart';
import 'package:node_diary/core/services/settings_service.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/diaries/controllers/diary_editor_controller.dart';
import 'package:node_diary/ui/diaries/controllers/diary_quote_annotation_controller.dart';
import 'package:node_diary/ui/diaries/controllers/diary_quote_navigation.dart';
import 'package:node_diary/ui/diaries/pages/edit_diary_page.dart';
import 'package:node_diary/ui/diaries/widgets/diary_comments/diary_comment_focus_controller.dart';
import 'package:node_diary/ui/diaries/widgets/diary_comments/diary_comment_item.dart';
import 'package:node_diary/ui/diaries/widgets/diary_comments/diary_comment_quote_card.dart';
import 'package:node_diary/ui/diaries/widgets/diary_comments/diary_comment_sheet.dart';
import 'package:node_diary/ui/diaries/widgets/diary_comments/diary_comments_section.dart';
import 'package:node_diary/ui/diaries/widgets/diary_comments/diary_quote_picker_sheet.dart';
import 'package:node_diary/ui/diaries/widgets/diary_editor/diary_editor.dart';
import 'package:node_diary/ui/diaries/widgets/diary_editor/diary_editor_selection_menu_items.dart';
import 'package:node_diary/ui/diaries/widgets/diary_editor/diary_quote_tap_layer.dart';
import 'package:node_diary/ui/diaries/viewmodels/diary_text_appearance.dart';
import 'package:node_diary/ui/widgets/keyboard_visibility.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../support/expressive_test_theme.dart';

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

    testWidgets(
      'focusComment and reveal in two-pane right column keep outer horizontal PageView stationary (#633)',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1200, 700);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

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
        final pageController = PageController();
        final verticalController = ScrollController();
        final focus = DiaryCommentsFocusController();
        final sectionKey = GlobalKey();
        var maxPageDrift = 0.0;
        pageController.addListener(() {
          if (!pageController.hasClients) return;
          final drift = pageController.offset.abs();
          if (drift > maxPageDrift) {
            maxPageDrift = drift;
          }
        });
        addTearDown(() {
          pageController.dispose();
          verticalController.dispose();
          focus.dispose();
        });
        late BuildContext capturedContext;

        await tester.pumpWidget(
          wrapApp(
            PageView(
              controller: pageController,
              physics: const NeverScrollableScrollPhysics(),
              children: <Widget>[
                Row(
                  children: <Widget>[
                    const SizedBox(width: 480),
                    Expanded(
                      child: SingleChildScrollView(
                        controller: verticalController,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 24),
                          child: Column(
                            children: <Widget>[
                              const SizedBox(height: 1100),
                              Builder(
                                builder: (BuildContext context) {
                                  capturedContext = context;
                                  return DiaryCommentsSection(
                                    data: DiaryPreviewComments(
                                      diaryCreatedAt: createdAt,
                                      comments: comments,
                                      sectionKey: sectionKey,
                                      focusController: focus,
                                    ),
                                  );
                                },
                              ),
                              const SizedBox(height: 300),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const Center(child: Text('待办页')),
              ],
            ),
          ),
        );

        final focusFuture = focus.focusComment(capturedContext, 'c-2');
        for (var i = 0; i < 16; i++) {
          await tester.pump(const Duration(milliseconds: 30));
        }
        expect(await focusFuture, isTrue);
        expect(find.text('第 2 条留言'), findsOneWidget);
        expect(focus.glowingCommentId, 'c-2');
        expect(verticalController.offset, greaterThan(400));
        expect(maxPageDrift, 0.0);
        expect(pageController.offset, 0.0);

        verticalController.jumpTo(0);
        await tester.pump();
        final revealStart = DiaryCommentsSection.reveal(
          capturedContext,
          sectionKey,
          scrollController: verticalController,
        );
        for (var i = 0; i < 16; i++) {
          await tester.pump(const Duration(milliseconds: 30));
        }
        await revealStart;
        expect(verticalController.offset, greaterThan(400));
        expect(maxPageDrift, 0.0);

        final revealEnd = DiaryCommentsSection.reveal(
          capturedContext,
          sectionKey,
          end: true,
          scrollController: verticalController,
        );
        for (var i = 0; i < 16; i++) {
          await tester.pump(const Duration(milliseconds: 30));
        }
        await revealEnd;
        expect(maxPageDrift, 0.0);
        expect(pageController.offset, 0.0);

        await tester.pump(const Duration(seconds: 2));
        expect(focus.glowingCommentId, isNull);
      },
    );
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

    testWidgets(
      'jumpToDiaryQuoteInBody scrolls preview back to off-screen passage even from outer context',
      (WidgetTester tester) async {
        final paragraphs = <af.Node>[
          af.paragraphNode(text: '傍晚时分，海风很轻，浪花拍在脚背上。'),
          for (var i = 0; i < 36; i++)
            af.paragraphNode(text: '占位段落 $i：记录当天的风声、光影与步行路线。'),
        ];
        final doc = af.Document(root: af.pageNode(children: paragraphs));
        final editorController = DiaryEditorController(
          document: doc,
          readOnly: true,
        );
        final scrollController = ScrollController();
        final focus = DiaryCommentsFocusController();
        final comment = DiaryCommentRow(
          id: 1,
          commentId: 'c-top',
          diaryId: 'd-1',
          content: '回跳第一段',
          createdAt: DateTime(2026, 4, 5),
          quote: encodeDiaryCommentQuote(sampleQuote),
        );
        final quoteAnnotations = DiaryQuoteAnnotationController()
          ..attachEditor(editorController)
          ..updateComments(<DiaryCommentRow>[comment]);
        addTearDown(() {
          quoteAnnotations.dispose();
          focus.dispose();
          scrollController.dispose();
          editorController.dispose();
        });

        await tester.pumpWidget(
          wrapApp(
            Builder(
              builder: (BuildContext outerContext) {
                return DiaryQuoteGlowHost(
                  controller: quoteAnnotations,
                  child: CustomScrollView(
                    controller: scrollController,
                    slivers: <Widget>[
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.all(20),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: <Widget>[
                              DiaryEditor(
                                controller: editorController,
                                appearance: const DiaryTextAppearance(
                                  typography: DiaryTypography(),
                                ),
                                shrinkWrap: true,
                                quoteAnnotations: quoteAnnotations,
                              ),
                              const SizedBox(height: 24),
                              DiaryCommentsSection(
                                data: DiaryPreviewComments(
                                  diaryCreatedAt: DateTime(2026, 4, 3),
                                  comments: <DiaryCommentRow>[comment],
                                  sectionKey: GlobalKey(),
                                  focusController: focus,
                                  isQuoteAnchored: (String id) =>
                                      quoteAnnotations.index.isResolved(id),
                                  actions: DiaryCommentActions(
                                    onWrite: () {},
                                    onEdit: (_) {},
                                    onCopy: (_) {},
                                    onDelete: (_) {},
                                    onOpenLink: (_) {},
                                    // 刻意传入位于 CustomScrollView 之上的外层 context，
                                    // 复现独立预览页的调用层级。
                                    onJumpToQuote: (DiaryCommentRow row) {
                                      jumpToDiaryQuoteInBody(
                                        outerContext,
                                        comment: row,
                                        editorController: editorController,
                                        quoteAnnotations: quoteAnnotations,
                                        pageScrollController: scrollController,
                                      );
                                    },
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 滚到页尾留言区，确保首段原文完全离开视口上方。
        scrollController.jumpTo(scrollController.position.maxScrollExtent);
        await tester.pumpAndSettle();
        final bottomOffset = scrollController.offset;
        expect(bottomOffset, greaterThan(300));

        await tester.tap(find.byType(DiaryCommentQuoteCard));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));

        expect(scrollController.offset, lessThan(bottomOffset - 200));
        expect(quoteAnnotations.glowingCommentId, 'c-top');

        // 让呼吸微光走完以免留下未结束定时器/动画。
        await tester.pump(const Duration(seconds: 2));
      },
    );

    testWidgets(
      'jumpToDiaryComment mounts unmounted footer via single-list jump without Duplicate GlobalKey',
      (WidgetTester tester) async {
        // 构造跨越数屏的长段落，模拟普通动效下页尾尚未挂载的阅读式编辑页。
        final tallText = List<String>.filled(
          90,
          '这是一段跨越多个屏幕的长正文，用于验证跳到未挂载页尾时不产生第二份列表。',
        ).join('\n');
        final doc = af.Document(
          root: af.pageNode(
            children: <af.Node>[
              af.paragraphNode(text: '傍晚时分，海风很轻，浪花拍在脚背上。'),
              af.paragraphNode(text: tallText),
            ],
          ),
        );
        final editorController = DiaryEditorController(
          document: doc,
          readOnly: false,
        );
        final scrollHandle = DiaryEditorScrollHandle();
        final focus = DiaryCommentsFocusController();
        final comment = DiaryCommentRow(
          id: 1,
          commentId: 'c-footer',
          diaryId: 'd-1',
          content: '页尾里的引用评论',
          createdAt: DateTime(2026, 4, 5),
          quote: encodeDiaryCommentQuote(sampleQuote),
        );
        addTearDown(() {
          scrollHandle.dispose();
          focus.dispose();
          editorController.dispose();
        });

        late BuildContext ctx;
        await tester.pumpWidget(
          wrapApp(
            Builder(
              builder: (BuildContext context) {
                ctx = context;
                return DiaryEditor(
                  controller: editorController,
                  appearance: const DiaryTextAppearance(
                    typography: DiaryTypography(),
                  ),
                  scrollHandle: scrollHandle,
                  footer: DiaryCommentsSection(
                    data: DiaryPreviewComments(
                      diaryCreatedAt: DateTime(2026, 4, 3),
                      comments: <DiaryCommentRow>[comment],
                      sectionKey: GlobalKey(),
                      focusController: focus,
                      actions: null,
                    ),
                  ),
                );
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(focus.isSectionAttached, isFalse);

        final future = jumpToDiaryComment(
          ctx,
          commentId: 'c-footer',
          commentsFocus: focus,
          scrollHandle: scrollHandle,
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await future;

        expect(tester.takeException(), isNull);
        expect(focus.isSectionAttached, isTrue);
        expect(focus.isMounted('c-footer'), isTrue);
        expect(focus.glowingCommentId, 'c-footer');

        await tester.pump(const Duration(seconds: 2));
      },
    );

    testWidgets(
      'edit-mode badge tap claims arena without firing inner tap, while preserving long press and drag scroll',
      (WidgetTester tester) async {
        final doc = af.Document(
          root: af.pageNode(
            children: <af.Node>[af.paragraphNode(text: '傍晚时分，海风很轻，浪花拍在脚背上。')],
          ),
        );
        final editorController = DiaryEditorController(
          document: doc,
          readOnly: false,
        );
        final quoteAnnotations = DiaryQuoteAnnotationController()
          ..attachEditor(editorController)
          ..updateComments(<DiaryCommentRow>[
            DiaryCommentRow(
              id: 1,
              commentId: 'c-badge',
              diaryId: 'd-1',
              content: '编辑态点按角标',
              createdAt: DateTime(2026, 4, 5),
              quote: encodeDiaryCommentQuote(sampleQuote),
            ),
          ]);
        final scrollController = ScrollController();
        addTearDown(() {
          quoteAnnotations.dispose();
          scrollController.dispose();
          editorController.dispose();
        });

        List<String>? tappedIds;
        var innerTapUpCount = 0;
        var innerLongPressCount = 0;

        await tester.pumpWidget(
          wrapApp(
            SingleChildScrollView(
              controller: scrollController,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  DiaryQuoteTapLayer(
                    editorController: editorController,
                    quoteAnnotations: quoteAnnotations,
                    onTapQuote: (List<String> ids) => tappedIds = ids,
                    child: RawGestureDetector(
                      behavior: HitTestBehavior.opaque,
                      gestures: <Type, GestureRecognizerFactory>{
                        TapGestureRecognizer:
                            GestureRecognizerFactoryWithHandlers<
                              TapGestureRecognizer
                            >(
                              TapGestureRecognizer.new,
                              (TapGestureRecognizer r) =>
                                  r.onTapUp = (_) => innerTapUpCount++,
                            ),
                        LongPressGestureRecognizer:
                            GestureRecognizerFactoryWithHandlers<
                              LongPressGestureRecognizer
                            >(
                              LongPressGestureRecognizer.new,
                              (LongPressGestureRecognizer r) =>
                                  r.onLongPressStart = (_) =>
                                      innerLongPressCount++,
                            ),
                      },
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: DiaryEditor(
                          controller: editorController,
                          appearance: const DiaryTextAppearance(
                            typography: DiaryTypography(),
                          ),
                          shrinkWrap: true,
                          quoteAnnotations: quoteAnnotations,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 1600),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final badgeRect = quoteAnnotations.debugBadgeGlobalRectFor('c-badge');
        expect(badgeRect, isNotNull);
        final badgeCenter = badgeRect!.center;

        // 1. 轻点角标：只触发引用跳转，不穿透给内层 TapGestureRecognizer（防止弹键盘/移光标）。
        await tester.tapAt(badgeCenter);
        await tester.pump(const Duration(milliseconds: 200));
        expect(tappedIds, <String>['c-badge']);
        expect(innerTapUpCount, 0);

        // 2. 长按角标：让位给内层 LongPressGestureRecognizer，保留长按选字。
        tappedIds = null;
        await tester.longPressAt(badgeCenter);
        await tester.pump(const Duration(milliseconds: 200));
        expect(tappedIds, isNull);
        expect(innerLongPressCount, 1);

        // 3. 从角标处竖向拖动：让位给外层滚动容器，保留拖动滚动。
        tappedIds = null;
        final initialOffset = scrollController.offset;
        await tester.dragFrom(badgeCenter, const Offset(0, -180));
        await tester.pumpAndSettle();
        expect(tappedIds, isNull);
        expect(scrollController.offset, greaterThan(initialOffset + 80));
      },
    );

    testWidgets(
      'non-jumpable anchored quote card in source mode hides jump button without showing Original changed',
      (WidgetTester tester) async {
        final comment = DiaryCommentRow(
          id: 1,
          commentId: 'c-source',
          diaryId: 'd-1',
          content: '源码模式下的留言',
          createdAt: DateTime(2026, 4, 5),
          quote: encodeDiaryCommentQuote(sampleQuote),
        );
        await tester.pumpWidget(
          wrapApp(
            DiaryCommentItem(
              comment: comment,
              diaryCreatedAt: DateTime(2026, 4, 3),
              isQuoteAnchored: (_) => true,
              actions: DiaryCommentActions(
                onWrite: () {},
                onEdit: (_) {},
                onCopy: (_) {},
                onDelete: (_) {},
                onOpenLink: (_) {},
                onJumpToQuote: null,
              ),
            ),
          ),
        );

        expect(find.text(sampleQuote.text), findsOneWidget);
        expect(find.text('原文已变动'), findsNothing);
        expect(find.byIcon(FontAwesomeIcons.arrowTurnUp.data), findsNothing);
      },
    );

    testWidgets(
      'unmounting DiaryCommentsSection mid-glow clears focus controller glow state',
      (WidgetTester tester) async {
        final focus = DiaryCommentsFocusController();
        addTearDown(focus.dispose);
        final comment = DiaryCommentRow(
          id: 1,
          commentId: 'c-glow',
          diaryId: 'd-1',
          content: '发光测试',
          createdAt: DateTime(2026, 4, 5),
        );
        final showSection = ValueNotifier<bool>(true);
        addTearDown(showSection.dispose);

        late BuildContext ctx;
        await tester.pumpWidget(
          wrapApp(
            Builder(
              builder: (BuildContext context) {
                ctx = context;
                return ValueListenableBuilder<bool>(
                  valueListenable: showSection,
                  builder: (_, bool visible, _) => visible
                      ? SingleChildScrollView(
                          child: DiaryCommentsSection(
                            data: DiaryPreviewComments(
                              diaryCreatedAt: DateTime(2026, 4, 3),
                              comments: <DiaryCommentRow>[comment],
                              sectionKey: GlobalKey(),
                              focusController: focus,
                              actions: null,
                            ),
                          ),
                        )
                      : const SizedBox.shrink(),
                );
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        final future = focus.focusComment(ctx, 'c-glow');
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await future;
        // 推进到微光亮起中段。
        await tester.pump(const Duration(milliseconds: 120));
        expect(focus.glowingCommentId, 'c-glow');
        expect(focus.glowOpacity.value, greaterThan(0));

        // 模拟虚拟列表卸载页尾：立即清零残留微光。
        showSection.value = false;
        await tester.pump();
        expect(focus.glowingCommentId, isNull);
        expect(focus.glowOpacity.value, 0.0);

        // 再次滚回页尾重新挂载，条目不常亮。
        showSection.value = true;
        await tester.pump();
        expect(focus.glowingCommentId, isNull);
        expect(focus.glowOpacity.value, 0.0);
      },
    );

    testWidgets(
      'desktop Ctrl+click and badge click on editable DiaryEditor held 150ms keep selection unchanged',
      variant: TargetPlatformVariant.only(TargetPlatform.linux),
      (WidgetTester tester) async {
        final doc = af.Document(
          root: af.pageNode(
            children: <af.Node>[af.paragraphNode(text: '傍晚时分，海风很轻，浪花拍在脚背上。')],
          ),
        );
        final editorController = DiaryEditorController(
          document: doc,
          readOnly: false,
        );
        final quoteAnnotations = DiaryQuoteAnnotationController()
          ..attachEditor(editorController)
          ..updateComments(<DiaryCommentRow>[
            DiaryCommentRow(
              id: 1,
              commentId: 'c-desk',
              diaryId: 'd-1',
              content: '桌面 Ctrl 点击测试',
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
            SingleChildScrollView(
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
        );
        await tester.pumpAndSettle();

        // 先把光标明确放在句首偏移 0。
        final initialSelection = af.Selection.collapsed(
          af.Position(path: <int>[0], offset: 0),
        );
        editorController.state.selection = initialSelection;
        await tester.pump();

        final node = editorController.document.root.children.first;
        final selectable = node.selectable!;
        final quotedRects = selectable.getRectsInSelection(
          af.Selection.single(path: node.path, startOffset: 5, endOffset: 17),
          shiftWithBaseOffset: true,
        );
        final quotedCenter = selectable
            .transformRectToGlobal(quotedRects.first, shiftWithBaseOffset: true)
            .center;

        // 1. 按住 Ctrl 点击引用文字并等待 150ms（超过 Flutter 100ms kPressTimeout），
        // 附带 2px 轻微抖动后抬起：应触发跳转且绝不移动正文光标。
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        try {
          final gesture = await tester.startGesture(
            quotedCenter,
            kind: PointerDeviceKind.mouse,
            buttons: kPrimaryMouseButton,
          );
          await tester.pump(const Duration(milliseconds: 120));
          expect(editorController.state.selection, initialSelection);
          await gesture.moveBy(const Offset(2, 0));
          await tester.pump(const Duration(milliseconds: 30));
          expect(editorController.state.selection, initialSelection);
          await gesture.up();
          await tester.pump(const Duration(milliseconds: 50));
        } finally {
          await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        }

        expect(tappedIds, <String>['c-desk']);
        expect(editorController.state.selection, initialSelection);

        // 2. 不按修饰键，直接鼠标点按角标并按住 150ms 后松开：同样不移动光标并触发跳转。
        tappedIds = null;
        final badgeCenter = quoteAnnotations
            .debugBadgeGlobalRectFor('c-desk')!
            .center;
        final badgeGesture = await tester.startGesture(
          badgeCenter,
          kind: PointerDeviceKind.mouse,
          buttons: kPrimaryMouseButton,
        );
        await tester.pump(const Duration(milliseconds: 150));
        expect(editorController.state.selection, initialSelection);
        await badgeGesture.up();
        await tester.pump(const Duration(milliseconds: 50));
        expect(tappedIds, <String>['c-desk']);
        expect(editorController.state.selection, initialSelection);
      },
    );

    testWidgets(
      'EditDiaryPage switching to Markdown source mode keeps valid quote cards anchored without Original changed',
      (WidgetTester tester) async {
        SharedPreferences.setMockInitialValues(<String, Object>{
          'app.settings.app_features': const AppFeatures(
            comments: true,
          ).encode(),
        });
        final database = AppDatabase.forTesting(NativeDatabase.memory());
        final settings = (await tester.runAsync(SettingsService.create))!;
        addTearDown(database.close);

        final diaryId = (await tester.runAsync(() async {
          final id = await database.createDiary(
            title: '海边黄昏',
            contentDocJson: '[{"insert":"傍晚时分，海风很轻，浪花拍在脚背上。\\n"}]',
            contentText: '傍晚时分，海风很轻，浪花拍在脚背上。',
            metadataJson: '{}',
          );
          await database.addDiaryComment(
            diaryId: id,
            content: '源码切换不误标失效',
            quote: sampleQuote,
          );
          return id;
        }))!;

        Future<void> settle() async {
          for (var i = 0; i < 6; i++) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 10)),
            );
            await tester.pumpAndSettle();
          }
        }

        tester.view.physicalSize = const Size(400, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(database),
              settingsServiceProvider.overrideWith((ref) async => settings),
            ],
            child: MaterialApp(
              theme: expressiveTestTheme(Brightness.light),
              locale: const Locale('zh'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              builder: (BuildContext context, Widget? child) =>
                  KeyboardVisibility(child: child!),
              home: EditDiaryPage(diaryId: diaryId),
            ),
          ),
        );
        await settle();

        // 富文本阅读态下：有效引用显示回跳图标、不显示「原文已变动」。
        expect(find.text(sampleQuote.text), findsOneWidget);
        expect(find.text('原文已变动'), findsNothing);
        expect(find.byIcon(FontAwesomeIcons.arrowTurnUp.data), findsOneWidget);

        // 切到 Markdown 源码模式：仅停用回跳按钮，不误把有效引用标为「原文已变动」。
        final l10n = AppLocalizations.of(
          tester.element(find.byType(EditDiaryPage)),
        );
        await tester.tap(find.byTooltip(l10n.diaryEditorSourceMode));
        await settle();

        expect(find.text(sampleQuote.text), findsOneWidget);
        expect(find.text('原文已变动'), findsNothing);
        expect(find.byIcon(FontAwesomeIcons.arrowTurnUp.data), findsNothing);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(Duration.zero);
      },
    );
  });
}
