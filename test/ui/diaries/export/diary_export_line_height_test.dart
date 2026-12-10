import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/services/diary_typography.dart';
import 'package:node_diary/ui/diaries/export/diary_export_entry.dart';
import 'package:node_diary/ui/diaries/export/diary_export_epub.dart';
import 'package:node_diary/ui/diaries/export/diary_export_epub_style.dart';
import 'package:node_diary/ui/diaries/export/diary_export_format.dart';
import 'package:node_diary/ui/diaries/export/diary_export_html.dart';
import 'package:node_diary/ui/diaries/export/diary_export_media.dart';
import 'package:path/path.dart' as p;

import 'diary_export_pdf_test_support.dart';
import 'diary_export_test_fixtures.dart';

/// 网页与 EPUB 导出的正文行间距：跟随 [DiaryTypography.lineHeight]，
/// 并对非法与越界值安全归一化。
void main() {
  final entry = pdfEntryOf(<Map<String, Object?>>[
    pdfTextBlock('paragraph', '第一行\n第二行'),
  ]);

  test('HTML writes typography.lineHeight on body in both memory and streaming '
      'paths', () async {
    final tempDir = await Directory.systemTemp.createTemp('jotsy_html_lh_');
    addTearDown(() => tempDir.delete(recursive: true));

    for (final (value, expected) in const <(double, String)>[
      (DiaryTypography.defaultLineHeight, '1.55'),
      (2.0, '2'),
      (2.35, '2.35'),
    ]) {
      final typography = DiaryTypography(lineHeight: value);
      final out = await DiaryHtmlWriter.write(
        <DiaryExportEntry>[entry],
        options: DiaryExportOptions.defaults.copyWith(includeMeta: false),
        labels: testExportLabels,
        media: DiaryExportMediaLibrary(),
        documentTitle: 'LineHeight',
        languageTag: 'zh-CN',
        typography: typography,
      );
      final html = utf8.decode(out.bytes!);
      expect(html, contains('font:16px/$expected '));

      final file = File(p.join(tempDir.path, 'out_$expected.html'));
      await DiaryHtmlWriter.writeSingleToFile(
        file,
        <DiaryExportEntry>[entry],
        options: DiaryExportOptions.defaults.copyWith(includeMeta: false),
        labels: testExportLabels,
        media: DiaryExportMediaLibrary(),
        documentTitle: 'LineHeight',
        languageTag: 'zh-CN',
        typography: typography,
      );
      expect(await file.readAsBytes(), equals(out.bytes!));
    }
  });

  test(
    'EPUB writes typography.lineHeight on body and normalizes invalid bounds',
    () async {
      Future<String> cssFor(DiaryTypography typography) async {
        final out = await DiaryEpubWriter.write(
          <DiaryExportEntry>[entry],
          options: DiaryExportOptions.defaults.copyWith(includeMeta: false),
          labels: testExportLabels,
          media: DiaryExportMediaLibrary(),
          documentTitle: 'LineHeight',
          languageTag: 'zh-CN',
          typography: typography,
          now: DateTime.utc(2026, 4, 6),
        );
        return utf8.decode(
          out.files!.firstWhere((f) => f.path == 'OEBPS/style.css').bytes!,
        );
      }

      expect(
        await cssFor(const DiaryTypography()),
        contains('body{line-height:1.55;overflow-wrap:break-word}'),
      );
      expect(
        await cssFor(const DiaryTypography(lineHeight: 2.2)),
        contains('body{line-height:2.2;overflow-wrap:break-word}'),
      );
      // 越界与非有限值归一化到合法区间，绝不写出 NaN / Infinity。
      expect(
        DiaryEpubStyle.css(lineHeight: double.nan),
        contains('body{line-height:1.55;overflow-wrap:break-word}'),
      );
      expect(
        DiaryEpubStyle.css(lineHeight: -5),
        contains('body{line-height:1;overflow-wrap:break-word}'),
      );
      expect(
        DiaryEpubStyle.css(lineHeight: 9),
        contains('body{line-height:3;overflow-wrap:break-word}'),
      );
    },
  );
}
