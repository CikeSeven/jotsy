import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/mind_map/mind_map_document.dart';
import 'package:node_diary/core/database/mind_map/mind_map_ops.dart';
import 'package:node_diary/core/database/mind_map/mind_map_rich_text.dart';
import 'package:node_diary/core/database/mind_map/mind_map_text.dart';
import 'package:node_diary/core/services/app_features.dart';
import 'package:node_diary/core/services/mind_map_io/mind_map_markdown_io.dart';
import 'package:node_diary/core/services/mind_map_io/mind_map_xml_formats.dart';
import 'package:node_diary/core/services/mind_map_io/mind_map_xmind_io.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/diaries/export/diary_export_blocks.dart';
import 'package:node_diary/ui/mind_maps/controllers/mind_map_editing_controller.dart';
import 'package:node_diary/ui/mind_maps/controllers/mind_map_viewport_controller.dart';
import 'package:node_diary/ui/mind_maps/layout/mind_map_layout.dart';
import 'package:node_diary/ui/mind_maps/layout/mind_map_text_cache.dart';
import 'package:node_diary/ui/mind_maps/viewmodels/mind_map_look.dart';
import 'package:node_diary/ui/mind_maps/widgets/mind_map_canvas.dart';
import 'package:node_diary/ui/mind_maps/widgets/mind_map_outline_view.dart';
import 'package:node_diary/ui/mind_maps/widgets/mind_map_starter_card.dart';
import 'package:node_diary/ui/mind_maps/widgets/mind_map_thumbnail.dart';
import 'package:node_diary/ui/mind_maps/widgets/mind_map_workspace.dart';
import 'package:node_diary/ui/settings/providers/app_features_provider.dart';

import '../../support/expressive_test_theme.dart';

/// 导图行内链接（#543 ③）：编辑态通过链接对话框写入、大纲点击打开与点击普通
/// 字编辑共存、画布只读直达 / 编辑态先选中再点击打开、日记本功能关闭兜底，
/// 以及 Markdown / XMind / OPML / FreeMind / 大纲文档导出。
void main() {
  MindMapDocument sampleTree() => MindMapOps.replaceRoot(
    MindMapDocument.blank(),
    mindMapNodeFromOutline('Plan\n  Read Flutter docs today\n  Plain')!,
  );

  String idOf(MindMapDocument doc, String text) =>
      doc.index.preorder.firstWhere((id) => doc.index[id]!.text == text);

  testWidgets('editing toolbar link action adds inline link to selected range '
      'and restores editing caret', (tester) async {
    final controller = MindMapEditingController(sampleTree())
      ..outlineView = true;
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: expressiveTestTheme(Brightness.light),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: MindMapWorkspace(controller: controller)),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final id = idOf(controller.document, 'Read Flutter docs today');
    controller.startEditing(id);
    await tester.pump();
    await tester.pump();
    // 选中 "Flutter"（5..12）。
    controller.textSession.current!.selection = const TextSelection(
      baseOffset: 5,
      extentOffset: 12,
    );
    await tester.pump();

    await tester.tap(find.byTooltip('Link'));
    await tester.pumpAndSettle();
    final dialogField = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(TextField),
    );
    await tester.enterText(dialogField, 'flutter.dev');
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();

    final runs = mindMapRunsOf(controller.document.index[id]!);
    expect(runs, <InlineTextRun>[
      const InlineTextRun('Read '),
      const InlineTextRun(
        'Flutter',
        InlineTextMarks(href: 'https://flutter.dev'),
      ),
      const InlineTextRun(' docs today'),
    ]);
    // 确认后自动恢复编辑态与光标在链接末尾 12。
    expect(controller.editingId, id);
    expect(controller.textSession.current!.selection.baseOffset, 12);
  });

  testWidgets('outline view opens inline link on tap while plain text enters '
      'editing, and respects notebookLinks flag', (tester) async {
    var doc = sampleTree();
    final id = idOf(doc, 'Read Flutter docs today');
    doc = MindMapOps.setRichText(doc, id, 'Read Flutter docs today', const [
      InlineTextRun('Read '),
      InlineTextRun('Flutter', InlineTextMarks(href: 'https://flutter.dev')),
      InlineTextRun(' '),
      InlineTextRun('docs', InlineTextMarks(href: 'jotsy://notebook/nb1')),
      InlineTextRun(' today'),
    ]);
    final controller = MindMapEditingController(doc);
    addTearDown(controller.dispose);
    final opened = <String>[];

    Future<void> pump({required bool notebookLinks}) async {
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: expressiveTestTheme(Brightness.light),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: MindMapOutlineView(
                controller: controller,
                notebookLinks: notebookLinks,
                onOpenInlineLink: opened.add,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await pump(notebookLinks: true);
    final richFinder = find.byWidgetPredicate(
      (w) => w is RichText && w.text.toPlainText() == 'Read Flutter docs today',
    );
    Offset centerOfRange(int start, int end) {
      final render = tester.renderObject<RenderParagraph>(richFinder);
      final box = render
          .getBoxesForSelection(
            TextSelection(baseOffset: start, extentOffset: end),
          )
          .first;
      return render.localToGlobal(box.toRect().center);
    }

    // 点中行内链接 "Flutter"（5..12）：直接打开链接，不进入编辑。
    await tester.tapAt(centerOfRange(5, 12));
    await tester.pump();
    expect(opened, <String>['https://flutter.dev']);
    expect(controller.editingId, isNull);

    // 点中普通文字 "Read"（0..4）：进入编辑。
    await tester.tapAt(centerOfRange(0, 4));
    await tester.pump();
    await tester.pump();
    expect(controller.editingId, id);
    controller.stopEditing();
    await tester.pump();

    // 关闭日记本功能时：日记本链接 "docs"（13..17）不再响应点击（而是进入编辑）。
    opened.clear();
    await pump(notebookLinks: false);
    await tester.tapAt(centerOfRange(13, 17));
    await tester.pump();
    expect(opened, isEmpty);
    expect(controller.editingId, id);
  });

  testWidgets('canvas opens inline link on tap only after node is selected '
      'in interactive mode, and directly in read-only mode', (tester) async {
    var doc = sampleTree();
    final id = idOf(doc, 'Plain');
    doc = MindMapOps.setRichText(doc, id, 'LinkOnly', const [
      InlineTextRun('LinkOnly', InlineTextMarks(href: 'https://example.com')),
    ]);
    final controller = MindMapEditingController(doc);
    final viewport = MindMapViewportController();
    addTearDown(controller.dispose);
    addTearDown(viewport.dispose);
    final opened = <String>[];
    final canvasKey = GlobalKey<MindMapCanvasState>();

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
              onOpenInlineLink: opened.add,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final nodeScreenRect = canvasKey.currentState!.screenRectOf(id)!;
    // 未选中时点一次：先选中节点，不误跳链接。
    await tester.tapAt(nodeScreenRect.center);
    await tester.pump();
    expect(controller.selectedId, id);
    expect(opened, isEmpty);

    // 等过双击窗口（MindMapCanvas 按 DateTime.now 判定双击）后再点：打开链接。
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 350)),
    );
    await tester.tapAt(nodeScreenRect.center);
    await tester.pump();
    expect(opened, <String>['https://example.com']);
    expect(controller.editingId, isNull);

    // 只读查看模式：无需先选中，直接单击打开。
    opened.clear();
    controller.select(null);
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
              interactive: false,
              onOpenInlineLink: opened.add,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 350)),
    );
    final roRect = canvasKey.currentState!.screenRectOf(id)!;
    await tester.tapAt(roRect.center);
    await tester.pump();
    expect(opened, <String>['https://example.com']);
  });

  test('inline links export cleanly to Markdown, XMind, OPML, FreeMind and '
      'outline ExportBlock without leaking jotsy:// links', () {
    var doc = MindMapDocument.blank(text: 'Notes');
    final (d1, id1) = MindMapOps.addChild(
      doc,
      doc.root.id,
      text: 'See Flutter and Diary',
    );
    doc = MindMapOps.setRichText(d1, id1!, 'See Flutter and Diary', const [
      InlineTextRun('See '),
      InlineTextRun('Flutter', InlineTextMarks(href: 'https://flutter.dev')),
      InlineTextRun(' and '),
      InlineTextRun('Diary', InlineTextMarks(href: 'jotsy://diary/abc')),
    ]);

    final md = mindMapToMarkdown(doc);
    expect(md, contains('- See [Flutter](https://flutter.dev) and Diary'));
    expect(md, isNot(contains('jotsy://')));

    final reparsed = mindMapFromMarkdown(md)!;
    final runs = mindMapRunsOf(reparsed.children.single);
    expect(runs, <InlineTextRun>[
      const InlineTextRun('See '),
      const InlineTextRun(
        'Flutter',
        InlineTextMarks(href: 'https://flutter.dev'),
      ),
      const InlineTextRun(' and Diary'),
    ]);

    expect(mindMapToOpml(doc), contains('https://flutter.dev'));
    expect(mindMapToOpml(doc), isNot(contains('jotsy://')));
    expect(mindMapToFreeMind(doc), contains('https://flutter.dev'));
    expect(mindMapToFreeMind(doc), isNot(contains('jotsy://')));

    final xmind = mindMapFromXmind(mindMapToXmind(doc))!;
    expect(xmind.root.children.single.href, 'https://flutter.dev');

    final blocks = ExportBlockParser.parseMindMapOutline(doc);
    final inlines = blocks.single.inlines;
    expect(
      inlines.any(
        (i) => i.text == 'Flutter' && i.link == 'https://flutter.dev',
      ),
      isTrue,
    );
    expect(inlines.any((i) => (i.link ?? '').contains('jotsy://')), isFalse);

    // clearMindMapFormattingMarks 清理样式但保留链接。
    final styled = <InlineTextRun>[
      const InlineTextRun(
        'Flutter',
        InlineTextMarks(
          bold: true,
          color: '#FFFF0000',
          href: 'https://flutter.dev',
        ),
      ),
    ];
    expect(clearMindMapFormattingMarks(styled), const <InlineTextRun>[
      InlineTextRun('Flutter', InlineTextMarks(href: 'https://flutter.dev')),
    ]);
  });

  testWidgets('editing a legacy node.href with caret in the middle preserves '
      'topic text when migrating to an inline link', (tester) async {
    var doc = sampleTree();
    final id = idOf(doc, 'Plain');
    doc = MindMapOps.updateNode(
      doc,
      id,
      (node) => node.copyWith(text: 'Old link', href: 'https://example.com'),
    );
    final controller = MindMapEditingController(doc)..outlineView = true;
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: expressiveTestTheme(Brightness.light),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: MindMapWorkspace(controller: controller)),
        ),
      ),
    );
    await tester.pumpAndSettle();

    controller.startEditing(id);
    await tester.pump();
    await tester.pump();
    // 把折叠光标放在 "Old| link" 中间。
    controller.textSession.current!.selection = const TextSelection.collapsed(
      offset: 3,
    );
    await tester.pump();

    await tester.tap(find.byTooltip('Link'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();

    final updated = controller.document.index[id]!;
    expect(updated.text, 'Old link');
    expect(updated.href, isNull);
    expect(mindMapRunsOf(updated), const <InlineTextRun>[
      InlineTextRun('Old link', InlineTextMarks(href: 'https://example.com')),
    ]);
  });

  testWidgets('root with inline link is treated as non-empty content and hides '
      'starter card / convert-back', (tester) async {
    var doc = MindMapDocument.blank(text: 'Center');
    expect(mindMapHasOnlyRoot(doc), isTrue);
    doc = MindMapOps.setRichText(doc, doc.root.id, 'Center', const [
      InlineTextRun('Center', InlineTextMarks(href: 'https://example.com')),
    ]);
    expect(mindMapHasOnlyRoot(doc), isFalse);
    expect(mindMapIsBlank(doc), isFalse);

    final controller = MindMapEditingController(doc);
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: expressiveTestTheme(Brightness.light),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: MindMapWorkspace(
              controller: controller,
              onConvertBack: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(MindMapStarterCard), findsNothing);
  });

  test('Markdown round-trips root external links, mailto/tel schemes, and URLs '
      'with parentheses while filtering internal jotsy:// links', () {
    var doc = MindMapDocument.blank(text: 'Center');
    doc = MindMapOps.setRichText(doc, doc.root.id, 'Center', const [
      InlineTextRun(
        'Center',
        InlineTextMarks(href: 'https://example.com/a_(b)'),
      ),
    ]);
    final (d1, c1) = MindMapOps.addChild(
      doc,
      doc.root.id,
      text: 'Email us or Call or Wiki',
    );
    doc = MindMapOps.setRichText(d1, c1!, 'Email us or Call or Wiki', const [
      InlineTextRun('Email us', InlineTextMarks(href: 'mailto:hi@example.com')),
      InlineTextRun(' or '),
      InlineTextRun('Call', InlineTextMarks(href: 'tel:+8613800138000')),
      InlineTextRun(' or '),
      InlineTextRun(
        'Wiki',
        InlineTextMarks(
          href: 'https://en.wikipedia.org/wiki/Dart_(programming_language)',
        ),
      ),
    ]);

    final md = mindMapToMarkdown(doc);
    expect(md, startsWith('# [Center](<https://example.com/a_(b)>)\n'));
    expect(md, contains('[Email us](mailto:hi@example.com)'));
    expect(md, contains('[Call](tel:+8613800138000)'));
    expect(
      md,
      contains(
        '[Wiki](<https://en.wikipedia.org/wiki/Dart_(programming_language)>)',
      ),
    );

    final back = mindMapFromMarkdown(md)!;
    expect(back.text, 'Center');
    expect(back.href, 'https://example.com/a_(b)');
    expect(mindMapRunsOf(back.children.single), const <InlineTextRun>[
      InlineTextRun('Email us', InlineTextMarks(href: 'mailto:hi@example.com')),
      InlineTextRun(' or '),
      InlineTextRun('Call', InlineTextMarks(href: 'tel:+8613800138000')),
      InlineTextRun(' or '),
      InlineTextRun(
        'Wiki',
        InlineTextMarks(
          href: 'https://en.wikipedia.org/wiki/Dart_(programming_language)',
        ),
      ),
    ]);

    // 也直接兼容外部 Markdown 手写的成对括号裸网址，不截断 URL 也不残留右括号。
    final bare = mindMapFromMarkdown(
      '# Title\n\n- See [Dart](https://en.wikipedia.org/wiki/Dart_(programming_language)) now\n'
      '- Skip [Bad](javascript:alert(1)) and [Inner](jotsy://diary/1)',
    )!;
    expect(mindMapRunsOf(bare.children[0]), const <InlineTextRun>[
      InlineTextRun('See '),
      InlineTextRun(
        'Dart',
        InlineTextMarks(
          href: 'https://en.wikipedia.org/wiki/Dart_(programming_language)',
        ),
      ),
      InlineTextRun(' now'),
    ]);
    expect(mindMapHasAnyLink(bare.children[1]), isFalse);
  });

  testWidgets('canvas inlineHrefAt hits multi-UTF-16 emoji links accurately', (
    tester,
  ) async {
    var doc = MindMapDocument.blank(text: '😀');
    doc = MindMapOps.setRichText(doc, doc.root.id, '😀', const [
      InlineTextRun('😀', InlineTextMarks(href: 'https://emoji.example')),
    ]);
    final (d1, pairId) = MindMapOps.addChild(doc, doc.root.id, text: '😀🚀');
    doc = MindMapOps.setRichText(d1, pairId!, '😀🚀', const [
      InlineTextRun('😀', InlineTextMarks(href: 'https://a.example')),
      InlineTextRun('🚀', InlineTextMarks(href: 'https://b.example')),
    ]);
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

    final rootScene = scene.byId[doc.root.id]!;
    final rootBoxes = rootScene.text.getBoxesForSelection(
      const TextSelection(baseOffset: 0, extentOffset: 2),
    );
    expect(rootBoxes, isNotEmpty);
    final hitPoint =
        rootScene.content.textRect.topLeft + rootBoxes.first.toRect().center;
    expect(
      rootScene.inlineHrefAt(hitPoint, notebookLinks: true),
      'https://emoji.example',
    );
    // 文本区外不命中。
    expect(
      rootScene.inlineHrefAt(
        rootScene.content.textRect.topLeft - const Offset(10, 10),
        notebookLinks: true,
      ),
      isNull,
    );

    // 相邻两个 emoji 链接各自精确命中对应地址。
    final pairScene = scene.byId[pairId]!;
    final boxA = pairScene.text
        .getBoxesForSelection(
          const TextSelection(baseOffset: 0, extentOffset: 2),
        )
        .first
        .toRect();
    final boxB = pairScene.text
        .getBoxesForSelection(
          const TextSelection(baseOffset: 2, extentOffset: 4),
        )
        .first
        .toRect();
    expect(
      pairScene.inlineHrefAt(
        pairScene.content.textRect.topLeft + boxA.center,
        notebookLinks: true,
      ),
      'https://a.example',
    );
    expect(
      pairScene.inlineHrefAt(
        pairScene.content.textRect.topLeft + boxB.center,
        notebookLinks: true,
      ),
      'https://b.example',
    );
  });

  testWidgets('MindMapWorkspace does not make notebook links consume taps in '
      'edit mode while keeping them clickable in read-only mode', (
    tester,
  ) async {
    var doc = sampleTree();
    final id = idOf(doc, 'Read Flutter docs today');
    doc = MindMapOps.setRichText(doc, id, 'Read Flutter docs today', const [
      InlineTextRun('Read '),
      InlineTextRun('Flutter', InlineTextMarks(href: 'https://flutter.dev')),
      InlineTextRun(' '),
      InlineTextRun('docs', InlineTextMarks(href: 'jotsy://notebook/nb1')),
      InlineTextRun(' today'),
    ]);

    final editController = MindMapEditingController(doc)..outlineView = true;
    addTearDown(editController.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appFeaturesProvider.overrideWith(
            () => _FixedFeatures(const AppFeatures(notebooks: true)),
          ),
        ],
        child: MaterialApp(
          theme: expressiveTestTheme(Brightness.light),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: MindMapWorkspace(controller: editController)),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 编辑态大纲：日记本链接不挂可点识别器，点按直接进入编辑而不是无响应吞掉点击。
    final richFinder = find.byWidgetPredicate(
      (w) => w is RichText && w.text.toPlainText() == 'Read Flutter docs today',
    );
    final render = tester.renderObject<RenderParagraph>(richFinder);
    final box = render
        .getBoxesForSelection(
          const TextSelection(baseOffset: 13, extentOffset: 17),
        )
        .first;
    await tester.tapAt(render.localToGlobal(box.toRect().center));
    await tester.pump();
    await tester.pump();
    expect(editController.editingId, id);

    // 切到只读查看态：MindMapOutlineView 收到 openNotebookLinks = true。
    final roController = MindMapEditingController(doc, readOnly: true)
      ..outlineView = true;
    addTearDown(roController.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appFeaturesProvider.overrideWith(
            () => _FixedFeatures(const AppFeatures(notebooks: true)),
          ),
        ],
        child: MaterialApp(
          theme: expressiveTestTheme(Brightness.light),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: MindMapWorkspace(controller: roController, readOnly: true),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final outlineView = tester.widget<MindMapOutlineView>(
      find.byType(MindMapOutlineView),
    );
    expect(outlineView.openNotebookLinks, isTrue);
  });

  testWidgets('MindMapThumbnail applies appFeaturesProvider.notebooks to '
      'notebook link styling', (tester) async {
    var doc = MindMapDocument.blank(text: 'Book');
    doc = MindMapOps.setRichText(doc, doc.root.id, 'Book', const [
      InlineTextRun('Book', InlineTextMarks(href: 'jotsy://notebook/nb1')),
    ]);

    TextStyle? inspectRootRunStyle() {
      final customPaint = tester.widget<CustomPaint>(
        find.descendant(
          of: find.byType(MindMapThumbnail),
          matching: find.byType(CustomPaint),
        ),
      );
      final dynamic painter = customPaint.painter;
      final rootText = painter.frame.nodes.first.scene.text.text as TextSpan;
      final firstRun = rootText.children!.first as TextSpan;
      return firstRun.style;
    }

    late _MutableFeatures notifier;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appFeaturesProvider.overrideWith(() {
            notifier = _MutableFeatures(const AppFeatures(notebooks: true));
            return notifier;
          }),
        ],
        child: MaterialApp(
          theme: expressiveTestTheme(Brightness.light),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SizedBox(
              width: 300,
              height: 200,
              child: MindMapThumbnail(document: doc),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(inspectRootRunStyle()?.decoration, TextDecoration.underline);

    // 实时关闭日记本功能后，缩略图立即去掉日记本链接下划线，按普通文字绘制。
    notifier.set(const AppFeatures(notebooks: false));
    await tester.pumpAndSettle();
    expect(inspectRootRunStyle()?.decoration, isNull);
  });
}

class _FixedFeatures extends AppFeaturesNotifier {
  _FixedFeatures(this._features);
  final AppFeatures _features;

  @override
  AppFeatures build() => _features;
}

class _MutableFeatures extends AppFeaturesNotifier {
  _MutableFeatures(this._initial);
  final AppFeatures _initial;

  @override
  AppFeatures build() => _initial;

  void set(AppFeatures value) => state = value;
}
