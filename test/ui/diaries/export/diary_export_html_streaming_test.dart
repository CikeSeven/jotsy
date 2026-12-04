import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:node_diary/ui/diaries/export/diary_export_entry.dart';
import 'package:node_diary/ui/diaries/export/diary_export_format.dart';
import 'package:node_diary/ui/diaries/export/diary_export_html.dart';
import 'package:node_diary/ui/diaries/export/diary_export_media.dart';
import 'package:path/path.dart' as p;

import 'diary_export_pdf_test_support.dart';
import 'diary_export_test_fixtures.dart';

Uint8List _pngOfSize(int width, int height, {int seed = 1}) {
  final image = img.Image(width: width, height: height);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      image.setPixelRgba(
        x,
        y,
        (x * 17 + seed * 31) & 0xff,
        (y * 23 + seed * 13) & 0xff,
        ((x + y) * 7 + seed) & 0xff,
        255,
      );
    }
  }
  return Uint8List.fromList(img.encodePng(image));
}

void main() {
  test(
    'writeSingleToFile matches write byte-for-byte across multi-chunk images',
    () async {
      final tempDir = await Directory.systemTemp.createTemp(
        'jotsy_html_stream_test_',
      );
      addTearDown(() async {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });

      // Produce two valid PNGs of different sizes, including one > 48 KiB
      // so streaming base64 spans multiple chunks and remainder padding.
      final smallBytes = _pngOfSize(4, 4, seed: 3);
      final largeRaw = _pngOfSize(160, 160, seed: 11);
      // Append harmless PNG trailing bytes to guarantee > 64 KiB and
      // length % 3 != 0 for base64 chunk boundary coverage.
      final largeBytes = Uint8List(largeRaw.length + 65537)
        ..setAll(0, largeRaw);
      for (var i = largeRaw.length; i < largeBytes.length; i++) {
        largeBytes[i] = i & 0xff;
      }
      expect(largeBytes.length, greaterThan(48 * 1024));
      expect(largeBytes.length % 3, isNot(0));

      final smallFile = File(p.join(tempDir.path, 'small.png'))
        ..writeAsBytesSync(smallBytes);
      final largeFile = File(p.join(tempDir.path, 'large.png'))
        ..writeAsBytesSync(largeBytes);
      final badFile = File(p.join(tempDir.path, 'corrupt.bin'))
        ..writeAsBytesSync(const <int>[1, 2, 3, 4]);

      final entry = pdfEntryOf(<Map<String, Object?>>[
        pdfTextBlock('paragraph', 'Intro paragraph'),
        <String, Object?>{
          'type': 'image',
          'data': <String, Object?>{'url': smallFile.path},
        },
        <String, Object?>{
          'type': 'image',
          'data': <String, Object?>{'url': largeFile.path},
        },
        // Reused image verifies placeholder replacement handles duplicates.
        <String, Object?>{
          'type': 'image',
          'data': <String, Object?>{'url': smallFile.path},
        },
        // Unsupported / unreadable media must be skipped safely.
        <String, Object?>{
          'type': 'image',
          'data': <String, Object?>{'url': badFile.path},
        },
      ]);

      final expectedOutput = await DiaryHtmlWriter.write(
        <DiaryExportEntry>[entry],
        options: DiaryExportOptions.defaults.copyWith(
          includeMeta: false,
          includeMedia: true,
        ),
        labels: testExportLabels,
        media: DiaryExportMediaLibrary(),
        documentTitle: 'Stream Parity',
        languageTag: 'zh-CN',
      );
      final expectedBytes = expectedOutput.bytes!;

      final streamedFile = File(p.join(tempDir.path, 'streamed.html'));
      await DiaryHtmlWriter.writeSingleToFile(
        streamedFile,
        <DiaryExportEntry>[entry],
        options: DiaryExportOptions.defaults.copyWith(
          includeMeta: false,
          includeMedia: true,
        ),
        labels: testExportLabels,
        media: DiaryExportMediaLibrary(),
        documentTitle: 'Stream Parity',
        languageTag: 'zh-CN',
      );

      final actualBytes = await streamedFile.readAsBytes();
      expect(actualBytes, equals(expectedBytes));
      final html = utf8.decode(actualBytes);
      expect(html, isNot(contains('__JOTSY_INLINE_')));
      expect(html, contains('data:image/png;base64,'));
    },
  );

  test(
    'writeSingleToFile preserves literal placeholder text and streams large data URIs',
    () async {
      final tempDir = await Directory.systemTemp.createTemp(
        'jotsy_html_literal_test_',
      );
      addTearDown(() async {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });

      final largeRaw = _pngOfSize(140, 140, seed: 29);
      final largeBytes = Uint8List(largeRaw.length + 60001)
        ..setAll(0, largeRaw);
      for (var i = largeRaw.length; i < largeBytes.length; i++) {
        largeBytes[i] = (i * 13) & 0xff;
      }
      final dataUri = 'data:image/png;base64,${base64Encode(largeBytes)}';
      const literalSentinel = '__JOTSY_INLINE_DATA_URI_0__';

      final entry = pdfEntryOf(<Map<String, Object?>>[
        pdfTextBlock('paragraph', 'Literal text $literalSentinel must survive'),
        <String, Object?>{
          'type': 'code',
          'data': <String, Object?>{
            'language': 'plain',
            'delta': <Map<String, Object?>>[
              <String, Object?>{'insert': 'const s = "$literalSentinel";'},
            ],
          },
        },
        <String, Object?>{
          'type': 'image',
          'data': <String, Object?>{'url': dataUri},
        },
      ]);

      final expected = await DiaryHtmlWriter.write(
        <DiaryExportEntry>[entry],
        options: DiaryExportOptions.defaults.copyWith(
          includeMeta: false,
          includeMedia: true,
        ),
        labels: testExportLabels,
        media: DiaryExportMediaLibrary(),
        documentTitle: 'Title $literalSentinel',
        languageTag: 'en',
      );
      final outFile = File(p.join(tempDir.path, 'literal.html'));
      await DiaryHtmlWriter.writeSingleToFile(
        outFile,
        <DiaryExportEntry>[entry],
        options: DiaryExportOptions.defaults.copyWith(
          includeMeta: false,
          includeMedia: true,
        ),
        labels: testExportLabels,
        media: DiaryExportMediaLibrary(),
        documentTitle: 'Title $literalSentinel',
        languageTag: 'en',
      );

      final actualBytes = await outFile.readAsBytes();
      expect(actualBytes, equals(expected.bytes!));
      final html = utf8.decode(actualBytes);
      // All three literal occurrences (title, paragraph, code block) stay untouched.
      expect(literalSentinel.allMatches(html).length, 3);
      expect(html, contains(dataUri));
    },
  );

  test(
    'writeSingleToFile handles plain text diary with no embedded images',
    () async {
      final tempDir = await Directory.systemTemp.createTemp(
        'jotsy_html_plain_test_',
      );
      addTearDown(() async {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });

      final entry = pdfEntryOf(<Map<String, Object?>>[
        pdfTextBlock('paragraph', 'Only text here'),
      ]);

      final expected = await DiaryHtmlWriter.write(
        <DiaryExportEntry>[entry],
        options: DiaryExportOptions.defaults.copyWith(
          includeMeta: false,
          includeMedia: true,
        ),
        labels: testExportLabels,
        media: DiaryExportMediaLibrary(),
        documentTitle: 'Plain',
        languageTag: 'en',
      );
      final outFile = File(p.join(tempDir.path, 'plain.html'));
      await DiaryHtmlWriter.writeSingleToFile(
        outFile,
        <DiaryExportEntry>[entry],
        options: DiaryExportOptions.defaults.copyWith(
          includeMeta: false,
          includeMedia: true,
        ),
        labels: testExportLabels,
        media: DiaryExportMediaLibrary(),
        documentTitle: 'Plain',
        languageTag: 'en',
      );
      expect(await outFile.readAsBytes(), equals(expected.bytes!));
    },
  );

  test(
    'writeSingleToFile skips an image that disappears before streaming without corrupting HTML',
    () async {
      final tempDir = await Directory.systemTemp.createTemp(
        'jotsy_html_vanish_test_',
      );
      addTearDown(() async {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });

      final goodFile = File(p.join(tempDir.path, 'good.png'))
        ..writeAsBytesSync(_pngOfSize(8, 8, seed: 5));
      final vanishingFile = File(p.join(tempDir.path, 'vanish.png'))
        ..writeAsBytesSync(_pngOfSize(8, 8, seed: 9));

      final entry = pdfEntryOf(<Map<String, Object?>>[
        pdfTextBlock('paragraph', 'Before images'),
        <String, Object?>{
          'type': 'image',
          'data': <String, Object?>{'url': vanishingFile.path},
        },
        <String, Object?>{
          'type': 'image',
          'data': <String, Object?>{'url': goodFile.path},
        },
      ]);

      final media = _VanishingAfterProbeLibrary(vanishingFile.path);
      final outFile = File(p.join(tempDir.path, 'resilient.html'));
      await DiaryHtmlWriter.writeSingleToFile(
        outFile,
        <DiaryExportEntry>[entry],
        options: DiaryExportOptions.defaults.copyWith(
          includeMeta: false,
          includeMedia: true,
        ),
        labels: testExportLabels,
        media: media,
        documentTitle: 'Resilient',
        languageTag: 'en',
      );

      final html = await outFile.readAsString();
      expect(html, contains('Before images'));
      expect(html, isNot(contains('__JOTSY_INLINE_')));
      // Exactly one valid embedded image remains, with valid base64 data URI.
      expect('data:image/png;base64,'.allMatches(html).length, 1);
      expect(html, contains(base64Encode(await goodFile.readAsBytes())));
    },
  );
}

class _VanishingAfterProbeLibrary extends DiaryExportMediaLibrary {
  _VanishingAfterProbeLibrary(this.vanishPath);

  final String vanishPath;

  @override
  Future<ExportImageInfo?> imageInfoOf(String source) async {
    final info = await super.imageInfoOf(source);
    if (source == vanishPath) {
      final file = File(vanishPath);
      if (await file.exists()) {
        await file.delete();
      }
    }
    return info;
  }
}
