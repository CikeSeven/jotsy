import 'dart:typed_data';

import 'package:flutter/widgets.dart' show TextDirection;
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/services/diary_typography.dart';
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
}
