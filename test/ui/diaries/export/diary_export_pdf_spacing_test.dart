import 'dart:typed_data';

import 'package:flutter/widgets.dart' show TextDirection;
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/diary_blocks/diary_blocks_schema.dart';
import 'package:node_diary/core/services/diary_typography.dart';
import 'package:node_diary/ui/diaries/export/diary_export_pdf.dart'
    show DiaryPdfFonts;
import 'package:node_diary/ui/diaries/export/diary_export_pdf_body.dart';
import 'package:node_diary/ui/diaries/export/diary_export_pdf_rich_blocks.dart'
    show diaryPdfPt;
import 'package:node_diary/ui/diaries/export/diary_export_pdf_text_effects.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'diary_export_pdf_test_support.dart';

/// PDF 正文段间距：按页面流里各段文字的实际纵坐标验证是否跟随
/// [DiaryTypography.paragraphSpacing]，并与编辑器、Word 保持同一作用范围。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  double yOf(String commands, String word) =>
      pdfPositionsOf(commands, word).single.y;

  test('PDF adds paragraphSpacing in points after body paragraphs', () async {
    final children = <Map<String, Object?>>[
      pdfTextBlock('paragraph', 'First'),
      pdfTextBlock('paragraph', 'Second'),
      pdfTextBlock('paragraph', 'Third'),
    ];
    final zero = await exportPdfBlocks(children);
    final baseGap = yOf(zero, 'First') - yOf(zero, 'Second');
    expect(yOf(zero, 'Second') - yOf(zero, 'Third'), closeTo(baseGap, 0.01));

    for (final spacing in <double>[12, 20]) {
      final spaced = await exportPdfBlocks(
        children,
        typography: DiaryTypography(paragraphSpacing: spacing),
      );
      final expected = baseGap + spacing * diaryPdfPt;
      expect(
        yOf(spaced, 'First') - yOf(spaced, 'Second'),
        closeTo(expected, 0.01),
        reason: 'paragraphSpacing=$spacing',
      );
      expect(
        yOf(spaced, 'Second') - yOf(spaced, 'Third'),
        closeTo(expected, 0.01),
        reason: 'paragraphSpacing=$spacing',
      );
    }
  });

  test('PDF keeps soft line breaks tight and only adds paragraphSpacing after '
      'the paragraph ends', () async {
    final children = <Map<String, Object?>>[
      pdfTextBlock('paragraph', 'Alpha\nBeta'),
      pdfTextBlock('paragraph', 'Gamma'),
    ];
    final zero = await exportPdfBlocks(children);
    final spaced = await exportPdfBlocks(
      children,
      typography: const DiaryTypography(paragraphSpacing: 16),
    );
    final zeroSoftGap = yOf(zero, 'Alpha') - yOf(zero, 'Beta');
    final spacedSoftGap = yOf(spaced, 'Alpha') - yOf(spaced, 'Beta');
    expect(spacedSoftGap, closeTo(zeroSoftGap, 0.01));

    final zeroParaGap = yOf(zero, 'Beta') - yOf(zero, 'Gamma');
    final spacedParaGap = yOf(spaced, 'Beta') - yOf(spaced, 'Gamma');
    expect(spacedParaGap - zeroParaGap, closeTo(16 * diaryPdfPt, 0.01));
  });

  test('lists, quotes, callouts, toggles and stand-in lines do not receive '
      'extra paragraphSpacing', () async {
    final children = <Map<String, Object?>>[
      pdfTextBlock('bulleted_list', 'Bullet1'),
      pdfTextBlock('bulleted_list', 'Bullet2'),
      pdfTextBlock('todo_list', 'Todo1'),
      pdfTextBlock('todo_list', 'Todo2'),
      pdfTextBlock('toggle_list', 'Toggle1'),
      pdfTextBlock('toggle_list', 'Toggle2'),
      pdfTextBlock('quote', 'Quote1'),
      pdfTextBlock('quote', 'Quote2'),
      pdfTextBlock('callout', 'Callout1'),
      pdfTextBlock('callout', 'Callout2'),
      <String, Object?>{
        'type': 'link_card',
        'data': <String, Object?>{
          'target': 'jotsy://diary/1',
          'title': 'Card1',
        },
      },
      <String, Object?>{
        'type': 'link_card',
        'data': <String, Object?>{
          'target': 'jotsy://diary/2',
          'title': 'Card2',
        },
      },
      <String, Object?>{
        'type': 'video',
        'data': <String, Object?>{'url': '/private/a.mp4'},
      },
      <String, Object?>{
        'type': 'video',
        'data': <String, Object?>{'url': '/private/b.mp4'},
      },
    ];
    final zero = await exportPdfBlocks(children);
    final spaced = await exportPdfBlocks(
      children,
      typography: const DiaryTypography(paragraphSpacing: 24),
    );
    for (final pair in const <(String, String)>[
      ('Bullet1', 'Bullet2'),
      ('Todo1', 'Todo2'),
      ('Toggle1', 'Toggle2'),
      ('Quote1', 'Quote2'),
      ('Callout1', 'Callout2'),
      ('Card1', 'Card2'),
      ('a.mp4]', 'b.mp4]'),
    ]) {
      expect(
        yOf(spaced, pair.$1) - yOf(spaced, pair.$2),
        closeTo(yOf(zero, pair.$1) - yOf(zero, pair.$2), 0.01),
        reason: '${pair.$1} -> ${pair.$2}',
      );
    }
  });

  test('PDF paginates cleanly at max paragraphSpacing with long multi-page '
      'paragraphs', () async {
    final longParagraph = List<String>.filled(220, 'LongWord').join(' ');
    final children = <Map<String, Object?>>[
      for (var i = 0; i < 20; i++) pdfTextBlock('paragraph', 'Para$i'),
      pdfTextBlock('paragraph', 'StartLong $longParagraph EndLong'),
      pdfTextBlock('paragraph', 'FinalTail'),
    ];
    final commands = await exportPdfBlocks(
      children,
      typography: const DiaryTypography(
        paragraphSpacing: DiaryTypography.maxParagraphSpacing,
      ),
    );
    expect(pdfPositionsOf(commands, 'Para0'), hasLength(1));
    expect(pdfPositionsOf(commands, 'StartLong'), hasLength(1));
    expect(pdfPositionsOf(commands, 'EndLong'), hasLength(1));
    expect(pdfPositionsOf(commands, 'FinalTail'), hasLength(1));
  });

  test('buildDiaryPdfBody clamps negative and non-finite paragraphSpacing to '
      'zero', () async {
    final fonts = await pdfAsciiFonts();
    final theme = pw.ThemeData.withFont(
      base: fonts.regular,
      bold: fonts.bold,
      fontFallback: <pw.Font>[fonts.bundled],
    );
    final blocks = pdfEntryOf(<Map<String, Object?>>[
      pdfTextBlock('paragraph', 'Top'),
      pdfTextBlock('paragraph', 'Bottom'),
    ]).blocks;

    Future<double> gapFor(double spacing) async {
      final document = pw.Document()
        ..addPage(
          pw.MultiPage(
            pageFormat: PdfPageFormat.a4,
            theme: theme,
            build: (_) => buildDiaryPdfBody(
              blocks,
              theme: theme,
              codeFont: fonts.bundled,
              effects: DiaryPdfTextEffects(
                regular: fonts.regular,
                bold: fonts.bold,
                bundled: fonts.bundled,
              ),
              images: const <Uint8List>[],
              textDirection: TextDirection.ltr,
              paragraphSpacing: spacing,
            ),
          ),
        );
      final commands = pdfPageCommands(await document.save());
      return yOf(commands, 'Top') - yOf(commands, 'Bottom');
    }

    final baseline = await gapFor(0);
    expect(await gapFor(-12), closeTo(baseline, 0.01));
    expect(await gapFor(double.nan), closeTo(baseline, 0.01));
    expect(await gapFor(double.infinity), closeTo(baseline, 0.01));
  });

  group('lineHeight', () {
    test('PDF body soft breaks, wrapped lines, and single-line paragraph gaps '
        'scale with DiaryTypography.lineHeight', () async {
      final children = <Map<String, Object?>>[
        pdfTextBlock('paragraph', 'LineA\nLineB'),
        pdfTextBlock('paragraph', 'NextPara'),
      ];
      final tight = await exportPdfBlocks(
        children,
        typography: const DiaryTypography(lineHeight: 1.0),
      );
      final standard = await exportPdfBlocks(
        children,
        typography: const DiaryTypography(lineHeight: 1.55),
      );
      final loose = await exportPdfBlocks(
        children,
        typography: const DiaryTypography(lineHeight: 2.2),
      );

      final tightSoft = yOf(tight, 'LineA') - yOf(tight, 'LineB');
      final stdSoft = yOf(standard, 'LineA') - yOf(standard, 'LineB');
      final looseSoft = yOf(loose, 'LineA') - yOf(loose, 'LineB');
      // PDF 正文字号 12pt：每增加 Δ 倍行距，行间基线距精确增加 Δ * 12pt。
      expect(stdSoft - tightSoft, closeTo(0.55 * 12, 0.01));
      expect(looseSoft - tightSoft, closeTo(1.2 * 12, 0.01));

      final tightPara = yOf(tight, 'LineB') - yOf(tight, 'NextPara');
      final stdPara = yOf(standard, 'LineB') - yOf(standard, 'NextPara');
      final loosePara = yOf(loose, 'LineB') - yOf(loose, 'NextPara');
      expect(stdPara - tightPara, closeTo(0.55 * 12, 0.01));
      expect(loosePara - tightPara, closeTo(1.2 * 12, 0.01));
      // 即使 paragraphSpacing == 0，段间基线距仍宽于段内行距。
      expect(loosePara, greaterThan(looseSoft));
    });

    test('PDF applies lineHeight to list items, toggles, callouts, and tables, '
        'while keeping headings and code blocks fixed', () async {
      final asciiFonts = DiaryPdfFonts(
        pw.Font.helvetica(),
        pw.Font.helveticaBold(),
        bundled: pw.Font.courier(),
      );
      final children = <Map<String, Object?>>[
        pdfTextBlock('heading', 'Head1\nHead2', data: {'level': 1}),
        pdfTextBlock('bulleted_list', 'Item1A\nItem1B'),
        pdfTextBlock('bulleted_list', 'Item2'),
        pdfTextBlock('callout', 'CallA\nCallB'),
        <String, Object?>{
          'type': kDiaryBlockTable,
          'data': <String, Object?>{
            kDiaryTableColsLenKey: 1,
            kDiaryTableRowsLenKey: 1,
            kDiaryTableHeaderRowKey: false,
          },
          'children': <Map<String, Object?>>[
            <String, Object?>{
              'type': kDiaryBlockTableCell,
              'data': <String, Object?>{
                kDiaryTableRowPositionKey: 0,
                kDiaryTableColPositionKey: 0,
              },
              'children': <Map<String, Object?>>[
                pdfTextBlock('paragraph', 'CellA'),
                pdfTextBlock('paragraph', 'CellB'),
              ],
            },
          ],
        },
        pdfTextBlock('code', 'CodeA\nCodeB'),
      ];
      final tight = await exportPdfBlocks(
        children,
        fonts: asciiFonts,
        typography: const DiaryTypography(lineHeight: 1.0),
      );
      final loose = await exportPdfBlocks(
        children,
        fonts: asciiFonts,
        typography: const DiaryTypography(lineHeight: 2.0),
      );
      expect(
        (yOf(loose, 'Item1A') - yOf(loose, 'Item1B')) -
            (yOf(tight, 'Item1A') - yOf(tight, 'Item1B')),
        closeTo(12, 0.01),
      );
      expect(
        (yOf(loose, 'Item1B') - yOf(loose, 'Item2')) -
            (yOf(tight, 'Item1B') - yOf(tight, 'Item2')),
        closeTo(12, 0.01),
      );
      expect(
        (yOf(loose, 'CallA') - yOf(loose, 'CallB')) -
            (yOf(tight, 'CallA') - yOf(tight, 'CallB')),
        closeTo(12, 0.01),
      );
      expect(
        (yOf(loose, 'CellA') - yOf(loose, 'CellB')) -
            (yOf(tight, 'CellA') - yOf(tight, 'CellB')),
        closeTo(12, 0.01),
      );
      // 标题与代码块保持紧凑固定行距，不随正文行距拉伸。
      expect(
        yOf(loose, 'Head1') - yOf(loose, 'Head2'),
        closeTo(yOf(tight, 'Head1') - yOf(tight, 'Head2'), 0.01),
      );
      expect(
        yOf(loose, 'CodeA') - yOf(loose, 'CodeB'),
        closeTo(yOf(tight, 'CodeA') - yOf(tight, 'CodeB'), 0.01),
      );
    });

    test('PDF paginates cleanly at max lineHeight and clamps invalid values '
        'safely', () async {
      final longParagraph = List<String>.filled(200, 'Word').join(' ');
      final commands = await exportPdfBlocks(
        <Map<String, Object?>>[
          pdfTextBlock('paragraph', 'StartMax $longParagraph EndMax'),
        ],
        typography: const DiaryTypography(
          lineHeight: DiaryTypography.maxLineHeight,
        ),
      );
      expect(pdfPositionsOf(commands, 'StartMax'), hasLength(1));
      expect(pdfPositionsOf(commands, 'EndMax'), hasLength(1));

      final fonts = await pdfAsciiFonts();
      final theme = pw.ThemeData.withFont(
        base: fonts.regular,
        bold: fonts.bold,
        fontFallback: <pw.Font>[fonts.bundled],
      );
      final blocks = pdfEntryOf(<Map<String, Object?>>[
        pdfTextBlock('paragraph', 'Row1\nRow2'),
      ]).blocks;

      Future<double> gapFor(double lineHeight) async {
        final document = pw.Document()
          ..addPage(
            pw.MultiPage(
              pageFormat: PdfPageFormat.a4,
              theme: theme,
              build: (_) => buildDiaryPdfBody(
                blocks,
                theme: theme,
                codeFont: fonts.bundled,
                effects: DiaryPdfTextEffects(
                  regular: fonts.regular,
                  bold: fonts.bold,
                  bundled: fonts.bundled,
                ),
                images: const <Uint8List>[],
                textDirection: TextDirection.ltr,
                lineHeight: lineHeight,
              ),
            ),
          );
        final stream = pdfPageCommands(await document.save());
        return yOf(stream, 'Row1') - yOf(stream, 'Row2');
      }

      final minGap = await gapFor(DiaryTypography.minLineHeight);
      final defaultGap = await gapFor(DiaryTypography.defaultLineHeight);
      expect(await gapFor(-2), closeTo(minGap, 0.01));
      expect(await gapFor(0), closeTo(minGap, 0.01));
      expect(await gapFor(double.nan), closeTo(defaultGap, 0.01));
      expect(await gapFor(double.infinity), closeTo(defaultGap, 0.01));
    });
  });
}
