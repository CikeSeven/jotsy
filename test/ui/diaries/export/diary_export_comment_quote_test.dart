import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart' show Colors, ColorScheme;
import 'package:flutter_test/flutter_test.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/database/diary_blocks/diary_blocks_schema.dart';
import 'package:node_diary/ui/diaries/export/diary_export_code.dart';
import 'package:node_diary/ui/diaries/export/diary_export_docx.dart';
import 'package:node_diary/ui/diaries/export/diary_export_entry.dart';
import 'package:node_diary/ui/diaries/export/diary_export_epub.dart';
import 'package:node_diary/ui/diaries/export/diary_export_format.dart';
import 'package:node_diary/ui/diaries/export/diary_export_html.dart';
import 'package:node_diary/ui/diaries/export/diary_export_markdown.dart';
import 'package:node_diary/ui/diaries/export/diary_export_media.dart';
import 'package:node_diary/ui/diaries/export/diary_export_pdf.dart';
import 'package:node_diary/ui/diaries/export/diary_export_quotes.dart';
import 'package:node_diary/ui/diaries/export/diary_export_text.dart';
import 'package:node_diary/ui/diaries/models/diary_code_block/diary_code_block_style.dart';
import 'package:path/path.dart' as p;
import 'package:xml/xml.dart';

import 'diary_export_pdf_test_support.dart';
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

  group('body quote annotations across rich export formats (#545)', () {
    test('HTML and EPUB underline quoted body text, add bidirectional jump links, '
        'and match streaming HTML byte-for-byte', () async {
      final entry = buildEntry(<DiaryCommentRow>[quotedComment]);
      final htmlOut = await DiaryHtmlWriter.write(
        <DiaryExportEntry>[entry],
        options: DiaryExportOptions.defaults,
        labels: testExportLabels,
        media: DiaryExportMediaLibrary(),
        documentTitle: '海边夜游',
        languageTag: 'zh',
      );
      final html = utf8.decode(htmlOut.bytes!);
      expect(
        html,
        contains('<p><span id="qref_0_1" class="quote-ref">晚风吹过海面</span></p>'),
      );
      expect(
        html,
        contains(
          '<p><span class="quote-ref">远方灯塔亮了</span>'
          '<sup class="quote-badge"><a href="#qcmt_0_1">[1]</a></sup></p>',
        ),
      );
      expect(
        html,
        contains(
          '<a id="qcmt_0_1" class="comment-quote-num" href="#qref_0_1">[1]</a> ',
        ),
      );
      expect(html, contains('.quote-ref{'));
      expect(html, contains('sup.quote-badge{'));

      // 单篇流式写盘必须与内存写出逐字节完全一致。
      final tempDir = await Directory.systemTemp.createTemp(
        'jotsy_quote_html_',
      );
      addTearDown(() => tempDir.delete(recursive: true));
      final streamedFile = File(p.join(tempDir.path, 'single.html'));
      await DiaryHtmlWriter.writeSingleToFile(
        streamedFile,
        <DiaryExportEntry>[entry],
        options: DiaryExportOptions.defaults,
        labels: testExportLabels,
        media: DiaryExportMediaLibrary(),
        documentTitle: '海边夜游',
        languageTag: 'zh',
      );
      expect(await streamedFile.readAsBytes(), equals(htmlOut.bytes!));

      // EPUB XHTML 与 CSS 合规且无 CSS 变量。
      final epubOut = await DiaryEpubWriter.write(
        <DiaryExportEntry>[entry],
        options: DiaryExportOptions.defaults,
        labels: testExportLabels,
        media: DiaryExportMediaLibrary(),
        documentTitle: '海边夜游',
        languageTag: 'zh',
        now: DateTime.utc(2026, 4, 6),
      );
      final files = {for (final f in epubOut.files!) f.path: f};
      final xhtml = utf8.decode(files['OEBPS/text/0001.xhtml']!.bytes!);
      final css = utf8.decode(files['OEBPS/style.css']!.bytes!);
      expect(() => XmlDocument.parse(xhtml), returnsNormally);
      expect(xhtml, contains('id="qref_0_1" class="quote-ref"'));
      expect(
        xhtml,
        contains('<sup class="quote-badge"><a href="#qcmt_0_1">[1]</a></sup>'),
      );
      expect(
        xhtml,
        contains(
          '<a id="qcmt_0_1" class="comment-quote-num" href="#qref_0_1">[1]</a> ',
        ),
      );
      expect(css, contains('.quote-ref{'));
      expect(css, isNot(contains('var(')));
      expect(css, isNot(contains('prefers-color-scheme')));
    });

    test(
      'Word marks quoted body runs with dashed underline, tint, superscript badge, '
      'and valid paired bookmarks',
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
        final docXml = utf8.decode(
          docxOut.files!
              .firstWhere((f) => f.path == 'word/document.xml')
              .bytes!,
        );
        final doc = XmlDocument.parse(docXml);
        // 正文包含强调色虚线下划线与柔和淡底纹。
        expect(docXml, contains('<w:u w:val="dash" w:color="1E6586"/>'));
        expect(
          docXml,
          contains('<w:shd w:val="clear" w:color="auto" w:fill="E9F0F3"/>'),
        );
        // 正文与留言区书签及双向内部链接成对存在且 id 唯一。
        final starts = doc.findAllElements('w:bookmarkStart').toList();
        final ends = doc.findAllElements('w:bookmarkEnd').toList();
        expect(starts, hasLength(2));
        expect(ends, hasLength(2));
        expect(
          starts.map((e) => e.getAttribute('w:name')),
          containsAll(<String>['qref_0_1', 'qcmt_0_1']),
        );
        expect(
          starts.map((e) => e.getAttribute('w:id')).toSet(),
          equals(ends.map((e) => e.getAttribute('w:id')).toSet()),
        );
        final links = doc
            .findAllElements('w:hyperlink')
            .map((e) => e.getAttribute('w:anchor'))
            .toList();
        expect(links, containsAll(<String>['qcmt_0_1', 'qref_0_1']));
        expect(
          doc
              .findAllElements('w:vertAlign')
              .any((e) => e.getAttribute('w:val') == 'superscript'),
          isTrue,
        );
      },
    );

    test(
      'PDF draws dashed underline, superscript badge, and named link targets for '
      'quoted body text',
      () async {
        final entry = DiaryExportEntry.parse(
          diaryId: 'd-pdf-quote',
          title: 'Sea',
          createdAt: diaryAt,
          updatedAt: diaryAt,
          metadata: testMetadata,
          blockDocument: <String, Object?>{
            'document': <String, Object?>{
              'type': 'page',
              'children': <Map<String, Object?>>[
                pdfTextBlock('paragraph', 'Before TargetPhrase After'),
              ],
            },
          },
          comments: <DiaryCommentRow>[
            DiaryCommentRow(
              id: 10,
              commentId: 'cq-pdf-1',
              diaryId: 'd-pdf-quote',
              content: 'Note on target',
              createdAt: DateTime(2026, 4, 5, 21, 30),
              quote: encodeDiaryCommentQuote(
                const DiaryCommentQuote(
                  text: 'TargetPhrase',
                  prefix: 'Before ',
                  suffix: ' After',
                  blockIndex: 0,
                  startOffset: 7,
                  endOffset: 19,
                ),
              ),
            ),
          ],
        );
        final output = await DiaryPdfWriter.write(
          <DiaryExportEntry>[entry],
          options: DiaryExportOptions.defaults.copyWith(
            includeMeta: false,
            includeMedia: false,
          ),
          labels: testExportLabels,
          media: DiaryExportMediaLibrary(),
          fonts: await pdfAsciiFonts(),
          documentTitle: 'Sea',
        );
        final bytes = Uint8List.fromList(output.bytes!);
        final commands = pdfPageCommands(bytes);
        final rawPdf = latin1.decode(bytes);
        // 圆头虚线下划线与结束后的实线重置均写入页面绘制流。
        expect(commands, contains('[2.8 2.2] 0 d'));
        expect(commands, contains('[] 0 d'));
        // 正文与留言区均写出 [1]，且文档内包含双向命名目标。
        expect(pdfPositionsOf(commands, '[1]'), hasLength(2));
        expect(rawPdf, contains('(qref_0_1)'));
        expect(rawPdf, contains('(qcmt_0_1)'));
      },
    );

    test(
      'numbers quotes in body order, supports overlapping / shared-end / table / '
      'code / emoji quotes, and isolates multi-entry anchors',
      () async {
        final codeTheme = DiaryExportCodeTheme.resolve(
          DiaryCodeBlockStyle.defaults.copyWith(theme: DiaryCodeThemeId.github),
          ColorScheme.fromSeed(seedColor: Colors.teal),
        );
        final richDoc = <String, Object?>{
          'document': <String, Object?>{
            'type': 'page',
            'children': <Map<String, Object?>>[
              <String, Object?>{
                'type': 'paragraph',
                'data': <String, Object?>{
                  'delta': <Object?>[
                    <String, Object?>{'insert': '开头😀'},
                    <String, Object?>{
                      'insert': '高亮重叠',
                      'attributes': <String, Object?>{'bold': true},
                    },
                    <String, Object?>{'insert': '结尾'},
                  ],
                },
              },
              <String, Object?>{
                'type': 'code',
                'data': <String, Object?>{
                  'language': 'dart',
                  'delta': <Object?>[
                    <String, Object?>{'insert': 'final x = 42;\nreturn x;'},
                  ],
                },
              },
              <String, Object?>{
                'type': kDiaryBlockTable,
                'data': <String, Object?>{
                  kDiaryTableColsLenKey: 2,
                  kDiaryTableRowsLenKey: 1,
                  kDiaryTableHeaderRowKey: false,
                },
                'children': <Object?>[
                  <String, Object?>{
                    'type': kDiaryBlockTableCell,
                    'data': <String, Object?>{
                      kDiaryTableRowPositionKey: 0,
                      kDiaryTableColPositionKey: 0,
                    },
                    'children': <Object?>[pdfTextBlock('paragraph', '表格甲')],
                  },
                  <String, Object?>{
                    'type': kDiaryBlockTableCell,
                    'data': <String, Object?>{
                      kDiaryTableRowPositionKey: 0,
                      kDiaryTableColPositionKey: 1,
                    },
                    'children': <Object?>[pdfTextBlock('paragraph', '表格乙')],
                  },
                ],
              },
            ],
          },
        };
        // 刻意按正文逆序排留言时间，验证编号按正文位置 1..4 递增。
        final comments = <DiaryCommentRow>[
          DiaryCommentRow(
            id: 21,
            commentId: 'c-table',
            diaryId: 'd-rich',
            content: '表格批注',
            createdAt: DateTime(2026, 4, 4, 8),
            quote: encodeDiaryCommentQuote(
              const DiaryCommentQuote(text: '表格乙'),
            ),
          ),
          DiaryCommentRow(
            id: 22,
            commentId: 'c-code',
            diaryId: 'd-rich',
            content: '代码批注',
            createdAt: DateTime(2026, 4, 4, 9),
            quote: encodeDiaryCommentQuote(
              const DiaryCommentQuote(text: 'return x;'),
            ),
          ),
          DiaryCommentRow(
            id: 23,
            commentId: 'c-overlap-b',
            diaryId: 'd-rich',
            content: '重叠批注二',
            createdAt: DateTime(2026, 4, 4, 10),
            quote: encodeDiaryCommentQuote(const DiaryCommentQuote(text: '重叠')),
          ),
          DiaryCommentRow(
            id: 24,
            commentId: 'c-overlap-a',
            diaryId: 'd-rich',
            content: '重叠批注一',
            createdAt: DateTime(2026, 4, 4, 11),
            quote: encodeDiaryCommentQuote(
              const DiaryCommentQuote(text: '😀高亮重叠'),
            ),
          ),
        ];
        final firstEntry = DiaryExportEntry.parse(
          diaryId: 'd-rich',
          title: '综合篇',
          createdAt: diaryAt,
          updatedAt: diaryAt,
          blockDocument: richDoc,
          comments: comments,
        );
        final secondEntry = buildEntry(<DiaryCommentRow>[quotedComment]);

        final quotes = DiaryExportQuotes.resolve(firstEntry, entryIndex: 0);
        expect(quotes.refForComment('c-overlap-a')?.number, 1);
        expect(quotes.refForComment('c-overlap-b')?.number, 2);
        expect(quotes.refForComment('c-code')?.number, 3);
        expect(quotes.refForComment('c-table')?.number, 4);

        final htmlOut = await DiaryHtmlWriter.write(
          <DiaryExportEntry>[firstEntry, secondEntry],
          options: DiaryExportOptions.defaults,
          labels: testExportLabels,
          media: DiaryExportMediaLibrary(),
          documentTitle: '合集',
          languageTag: 'zh',
          code: codeTheme,
        );
        final html = utf8.decode(htmlOut.bytes!);
        // 共享终点同时输出 [1] 与 [2] 两个角标。
        expect(
          html,
          contains(
            '<sup class="quote-badge"><a href="#qcmt_0_1">[1]</a></sup>'
            '<sup class="quote-badge"><a href="#qcmt_0_2">[2]</a></sup>',
          ),
        );
        // 代码高亮与表格单元格均带上引用下划线与角标。
        expect(html, contains('href="#qcmt_0_3">[3]</a>'));
        expect(html, contains('hl-keyword'));
        expect(
          html,
          contains(
            '<td><span id="qref_0_4" class="quote-ref">表格乙</span>'
            '<sup class="quote-badge"><a href="#qcmt_0_4">[4]</a></sup></td>',
          ),
        );
        // 第二篇日记的锚点使用 entryIndex=1，绝不与第一篇冲突。
        expect(html, contains('id="qref_1_1"'));
        expect(html, contains('id="qcmt_1_1"'));

        // Word 导出同样产生合法 XML 且包含两篇的隔离书签。
        final docxOut = await DiaryDocxWriter.write(
          <DiaryExportEntry>[firstEntry, secondEntry],
          options: DiaryExportOptions.defaults,
          labels: testExportLabels,
          media: DiaryExportMediaLibrary(),
          documentTitle: '合集',
          languageTag: 'zh-CN',
          code: codeTheme,
        );
        final docxXml = utf8.decode(
          docxOut.files!
              .firstWhere((f) => f.path == 'word/document.xml')
              .bytes!,
        );
        final parsed = XmlDocument.parse(docxXml);
        final names = parsed
            .findAllElements('w:bookmarkStart')
            .map((e) => e.getAttribute('w:name'))
            .toSet();
        expect(
          names,
          containsAll(<String>[
            'qref_0_1',
            'qref_0_2',
            'qref_0_3',
            'qref_0_4',
            'qref_1_1',
            'qcmt_1_1',
          ]),
        );
      },
    );

    test(
      'unmatched / edited-away quotes keep comment quote block without marking '
      'body text, and plain formats never alter body text',
      () async {
        final orphanComment = DiaryCommentRow(
          id: 30,
          commentId: 'cq-orphan',
          diaryId: 'd-quote',
          content: '原文已经删改了',
          createdAt: DateTime(2026, 4, 5, 22, 0),
          quote: encodeDiaryCommentQuote(
            const DiaryCommentQuote(
              text: '早已被删掉的一句话',
              prefix: '前面',
              suffix: '后面',
              blockIndex: 0,
              startOffset: 0,
              endOffset: 9,
            ),
          ),
        );
        final orphanEntry = buildEntry(<DiaryCommentRow>[orphanComment]);
        expect(DiaryExportQuotes.resolve(orphanEntry).isEmpty, isTrue);

        final html = utf8.decode(
          (await DiaryHtmlWriter.write(
            <DiaryExportEntry>[orphanEntry],
            options: DiaryExportOptions.defaults,
            labels: testExportLabels,
            media: DiaryExportMediaLibrary(),
            documentTitle: '海边夜游',
            languageTag: 'zh',
          )).bytes!,
        );
        expect(
          html,
          contains('<blockquote class="comment-quote">早已被删掉的一句话</blockquote>'),
        );
        expect(html, isNot(contains('class="quote-ref"')));
        expect(html, isNot(contains('class="quote-badge"')));
        expect(html, isNot(contains('class="comment-quote-num"')));

        final docxOut = await DiaryDocxWriter.write(
          <DiaryExportEntry>[orphanEntry],
          options: DiaryExportOptions.defaults,
          labels: testExportLabels,
          media: DiaryExportMediaLibrary(),
          documentTitle: '海边夜游',
          languageTag: 'zh-CN',
        );
        final docxXml = utf8.decode(
          docxOut.files!
              .firstWhere((f) => f.path == 'word/document.xml')
              .bytes!,
        );
        expect(docxXml, contains('早已被删掉的一句话'));
        expect(docxXml, isNot(contains('w:val="dash"')));
        expect(docxXml, isNot(contains('qref_')));

        // Markdown、纯文本与 CSV 正文绝不插入 [1] 或 HTML 标注。
        final quotedEntry = buildEntry(<DiaryCommentRow>[quotedComment]);
        final mdText = utf8.decode(
          (await DiaryMarkdownWriter.write(
            <DiaryExportEntry>[quotedEntry],
            options: DiaryExportOptions.defaults,
            labels: testExportLabels,
            media: DiaryExportMediaLibrary(),
          )).bytes!,
        );
        expect(mdText, contains('晚风吹过海面\n\n远方灯塔亮了'));
        expect(mdText, isNot(contains('[1]')));
        final txt = utf8.decode(
          DiaryTextWriter.write(
            <DiaryExportEntry>[quotedEntry],
            options: DiaryExportOptions.defaults,
            labels: testExportLabels,
          ).bytes!,
        );
        expect(txt, isNot(contains('[1]')));
      },
    );
  });
}
