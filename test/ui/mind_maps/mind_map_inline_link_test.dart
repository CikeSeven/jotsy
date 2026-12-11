import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/mind_map/mind_map_document.dart';
import 'package:node_diary/core/database/mind_map/mind_map_ops.dart';
import 'package:node_diary/core/database/mind_map/mind_map_rich_text.dart';
import 'package:node_diary/core/database/mind_map/mind_map_text.dart';
import 'package:node_diary/core/services/mind_map_io/mind_map_markdown_io.dart';
import 'package:node_diary/core/services/mind_map_io/mind_map_xml_formats.dart';
import 'package:node_diary/core/services/mind_map_io/mind_map_xmind_io.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/diaries/export/diary_export_blocks.dart';
import 'package:node_diary/ui/mind_maps/controllers/mind_map_editing_controller.dart';
import 'package:node_diary/ui/mind_maps/controllers/mind_map_viewport_controller.dart';
import 'package:node_diary/ui/mind_maps/widgets/mind_map_canvas.dart';
import 'package:node_diary/ui/mind_maps/widgets/mind_map_outline_view.dart';
import 'package:node_diary/ui/mind_maps/widgets/mind_map_workspace.dart';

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
}
