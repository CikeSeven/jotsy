import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/ui/diaries/export/diary_export_docx.dart';
import 'package:node_diary/ui/diaries/export/diary_export_entry.dart';
import 'package:node_diary/ui/diaries/export/diary_export_epub.dart';
import 'package:node_diary/ui/diaries/export/diary_export_format.dart';
import 'package:node_diary/ui/diaries/export/diary_export_html.dart';
import 'package:node_diary/ui/diaries/export/diary_export_markdown.dart';
import 'package:node_diary/ui/diaries/export/diary_export_media.dart';
import 'package:node_diary/ui/diaries/export/diary_export_pdf.dart';
import 'package:node_diary/ui/diaries/export/diary_export_text.dart';

import 'diary_export_test_fixtures.dart';

/// 引用评论在全格式导出中的输出，以及无引用留言保持原样。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final diaryAt = DateTime(2026, 4, 3, 9, 5);
  final quoteJson = encodeDiaryCommentQuote(
    const DiaryCommentQuote(text: '晚风吹过海面\n远方灯塔亮了'),
  )!;
  final quotedComment = DiaryCommentRow(
    id: 1,
    commentId: 'cq-1',
    diaryId: 'd-quote',
    content: '这一幕记了好久',
    mood: '🌙',
    createdAt: DateTime(2026, 4, 5, 21, 30),
    quote: quoteJson,
  );
  final plainComment = DiaryCommentRow(
    id: 2,
    commentId: 'cp-1',
    diaryId: 'd-quote',
    content: '普通留言',
    createdAt: DateTime(2026, 4, 5, 22, 0),
  );

  DiaryExportEntry buildEntry(List<DiaryCommentRow> comments) =>
      DiaryExportEntry.parse(
        diaryId: 'd-quote',
        title: '海边夜游',
        createdAt: diaryAt,
        updatedAt: diaryAt,
        metadata: testMetadata,
        deltaOps: <dynamic>[
          <String, dynamic>{'insert': '晚风吹过海面\n远方灯塔亮了\n'},
        ],
        comments: comments,
      );

  test('plain text and CSV export quote lines with > prefix', () {
    final entry = buildEntry(<DiaryCommentRow>[quotedComment]);
    final txt = utf8.decode(
      DiaryTextWriter.write(
        <DiaryExportEntry>[entry],
        options: DiaryExportOptions.defaults,
        labels: testExportLabels,
      ).bytes!,
    );
    expect(txt, contains('> 晚风吹过海面\n> 远方灯塔亮了\n这一幕记了好久'));

    final csv = utf8.decode(
      DiaryCsvWriter.write(
        <DiaryExportEntry>[entry],
        labels: testExportLabels,
        includeComments: true,
      ).bytes!,
    );
    expect(csv, contains('> 晚风吹过海面'));
    expect(csv, contains('这一幕记了好久'));
  });

  test('Markdown exports indented quote block before comment text', () async {
    final output = await DiaryMarkdownWriter.write(
      <DiaryExportEntry>[
        buildEntry(<DiaryCommentRow>[quotedComment]),
      ],
      options: DiaryExportOptions.defaults,
      labels: testExportLabels,
      media: DiaryExportMediaLibrary(),
    );
    final mdText = utf8.decode(output.bytes!);
    expect(mdText, contains('  > 晚风吹过海面\n  > 远方灯塔亮了'));
    expect(mdText, contains('  这一幕记了好久'));
  });

  test(
    'Markdown escapes block-syntax line starts inside comment quotes so parsed result stays plain text',
    () async {
      final syntaxComment = DiaryCommentRow(
        id: 3,
        commentId: 'cq-md-syntax',
        diaryId: 'd-quote',
        content: '原文就是这些字符',
        createdAt: DateTime(2026, 4, 5, 22, 10),
        quote: encodeDiaryCommentQuote(
          const DiaryCommentQuote(text: '# 标题\n1. 条目\n- 项目\n---\n> 嵌套'),
        ),
      );
      final output = await DiaryMarkdownWriter.write(
        <DiaryExportEntry>[
          buildEntry(<DiaryCommentRow>[syntaxComment]),
        ],
        options: DiaryExportOptions.defaults,
        labels: testExportLabels,
        media: DiaryExportMediaLibrary(),
      );
      final exported = utf8.decode(output.bytes!);
      final html = md.markdownToHtml(
        exported,
        extensionSet: md.ExtensionSet.gitHubFlavored,
      );
      final blockquoteMatch = RegExp(
        r'<blockquote>([\s\S]*?)</blockquote>',
      ).firstMatch(html);
      expect(blockquoteMatch, isNotNull);
      final insideQuote = blockquoteMatch!.group(1)!;
      expect(insideQuote, isNot(contains('<h1')));
      expect(insideQuote, isNot(contains('<ol')));
      expect(insideQuote, isNot(contains('<ul')));
      expect(insideQuote, isNot(contains('<hr')));
      expect(insideQuote, isNot(contains('<blockquote>')));
      expect(insideQuote, contains('# 标题'));
      expect(insideQuote, contains('1. 条目'));
      expect(insideQuote, isNot(contains(r'\1.')));
      expect(insideQuote, contains('- 项目'));
      expect(insideQuote, contains('---'));
      expect(insideQuote, contains('&gt; 嵌套'));
    },
  );

  test(
    'HTML emits comment-quote element and CSS only when quotes exist',
    () async {
      final plainOut = await DiaryHtmlWriter.write(
        <DiaryExportEntry>[
          buildEntry(<DiaryCommentRow>[plainComment]),
        ],
        options: DiaryExportOptions.defaults,
        labels: testExportLabels,
        media: DiaryExportMediaLibrary(),
        documentTitle: '海边夜游',
        languageTag: 'zh',
      );
      final plainHtml = utf8.decode(plainOut.bytes!);
      expect(plainHtml, isNot(contains('comment-quote')));

      final quotedOut = await DiaryHtmlWriter.write(
        <DiaryExportEntry>[
          buildEntry(<DiaryCommentRow>[quotedComment]),
        ],
        options: DiaryExportOptions.defaults,
        labels: testExportLabels,
        media: DiaryExportMediaLibrary(),
        documentTitle: '海边夜游',
        languageTag: 'zh',
      );
      final quotedHtml = utf8.decode(quotedOut.bytes!);
      expect(
        quotedHtml,
        contains(
          '<blockquote class="comment-quote">晚风吹过海面\n远方灯塔亮了</blockquote>',
        ),
      );
      expect(quotedHtml, contains('.comment-quote{'));
    },
  );

  test(
    'EPUB emits comment-quote CSS only when exported entries contain quote comments',
    () async {
      final noCommentsOut = await DiaryEpubWriter.write(
        <DiaryExportEntry>[buildEntry(const <DiaryCommentRow>[])],
        options: DiaryExportOptions.defaults,
        labels: testExportLabels,
        media: DiaryExportMediaLibrary(),
        documentTitle: '海边夜游',
        languageTag: 'zh',
        now: DateTime(2026, 4, 6),
      );
      final noCommentsCss = utf8.decode(
        noCommentsOut.files!
            .firstWhere((f) => f.path == 'OEBPS/style.css')
            .bytes!,
      );
      expect(noCommentsCss, isNot(contains('.comment-quote')));

      final plainOut = await DiaryEpubWriter.write(
        <DiaryExportEntry>[
          buildEntry(<DiaryCommentRow>[plainComment]),
        ],
        options: DiaryExportOptions.defaults,
        labels: testExportLabels,
        media: DiaryExportMediaLibrary(),
        documentTitle: '海边夜游',
        languageTag: 'zh',
        now: DateTime(2026, 4, 6),
      );
      final plainCss = utf8.decode(
        plainOut.files!.firstWhere((f) => f.path == 'OEBPS/style.css').bytes!,
      );
      expect(plainCss, isNot(contains('.comment-quote')));
      expect(plainCss, noCommentsCss);

      final epubOut = await DiaryEpubWriter.write(
        <DiaryExportEntry>[
          buildEntry(<DiaryCommentRow>[quotedComment]),
        ],
        options: DiaryExportOptions.defaults,
        labels: testExportLabels,
        media: DiaryExportMediaLibrary(),
        documentTitle: '海边夜游',
        languageTag: 'zh',
        now: DateTime(2026, 4, 6),
      );
      final files = {for (final f in epubOut.files!) f.path: f};
      final xhtml = utf8.decode(files['OEBPS/text/0001.xhtml']!.bytes!);
      final css = utf8.decode(files['OEBPS/style.css']!.bytes!);
      expect(
        xhtml,
        contains(
          '<blockquote class="comment-quote">晚风吹过海面\n远方灯塔亮了</blockquote>',
        ),
      );
      expect(css, contains('.comment-quote{'));
    },
  );

  test(
    'DOCX writes Quote paragraph and PDF generates valid document',
    () async {
      final docxOut = await DiaryDocxWriter.write(
        <DiaryExportEntry>[
          buildEntry(<DiaryCommentRow>[quotedComment]),
        ],
        options: DiaryExportOptions.defaults,
        labels: testExportLabels,
        media: DiaryExportMediaLibrary(),
        documentTitle: '海边夜游',
        languageTag: 'zh-CN',
        now: DateTime.utc(2026, 4, 6),
      );
      final docPart = docxOut.files!.firstWhere(
        (f) => f.path == 'word/document.xml',
      );
      final docXml = utf8.decode(docPart.bytes!);
      expect(docXml, contains('w:pStyle w:val="Quote"'));
      expect(docXml, contains('晚风吹过海面'));
      expect(docXml, contains('这一幕记了好久'));

      final fonts = await DiaryPdfFonts.load();
      final pdfOut = await DiaryPdfWriter.write(
        <DiaryExportEntry>[
          buildEntry(<DiaryCommentRow>[quotedComment]),
        ],
        options: DiaryExportOptions.defaults,
        labels: testExportLabels,
        media: DiaryExportMediaLibrary(),
        fonts: fonts,
        documentTitle: '海边夜游',
      );
      expect(pdfOut.bytes, isNotEmpty);
      expect(ascii.decode(pdfOut.bytes!.sublist(0, 5)), '%PDF-');
    },
  );

  test(
    'PDF paginates an unbounded single-line quote restored from backup without PdfException',
    () async {
      // 模拟旧备份导入的超长无换行引用（远超一页高度，且混排中文与西文/emoji）。
      final hugeSingleLine = List<String>.filled(
        400,
        '这是一段没有换行的超长备份引用摘录，测试MultiPage自动跨页与中文逐字断行🌙',
      ).join();
      final hugeQuoteComment = DiaryCommentRow(
        id: 9,
        commentId: 'cq-huge-pdf',
        diaryId: 'd-quote',
        content: '超长引用对应的留言',
        createdAt: DateTime(2026, 4, 5, 22, 30),
        quote: encodeDiaryCommentQuote(DiaryCommentQuote(text: hugeSingleLine)),
      );
      final fonts = await DiaryPdfFonts.load();
      final pdfOut = await DiaryPdfWriter.write(
        <DiaryExportEntry>[
          buildEntry(<DiaryCommentRow>[hugeQuoteComment]),
        ],
        options: DiaryExportOptions.defaults,
        labels: testExportLabels,
        media: DiaryExportMediaLibrary(),
        fonts: fonts,
        documentTitle: '超长引用导出测试',
      );
      expect(pdfOut.bytes, isNotEmpty);
      expect(ascii.decode(pdfOut.bytes!.sublist(0, 5)), '%PDF-');
      // 确认跨越多页（PDF 页对象数量 > 1，排除 /Type /Pages）。
      final pdfLatin = latin1.decode(pdfOut.bytes!);
      expect(
        RegExp(r'/Type\s*/Page\b(?!s)').allMatches(pdfLatin).length,
        greaterThan(1),
      );
    },
  );
}
