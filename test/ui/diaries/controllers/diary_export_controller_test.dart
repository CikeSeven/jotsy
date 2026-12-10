import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/services/backup_constants.dart';
import 'package:node_diary/core/services/diary_typography.dart';
import 'package:node_diary/ui/diaries/controllers/diary_export_controller.dart';
import 'package:node_diary/ui/diaries/export/diary_export_epub_package.dart';
import 'package:node_diary/ui/diaries/export/diary_export_font.dart';
import 'package:node_diary/ui/diaries/export/diary_export_format.dart';
import 'package:path/path.dart' as p;

import '../../../support/backup_test_fixture.dart';
import '../export/diary_export_pdf_test_support.dart';
import '../export/diary_export_test_fixtures.dart';

/// 导出控制器：格式分发、胶囊过滤、排序、打包与暂存清理。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late BackupTestFixture fixture;
  late String seededId;
  final now = DateTime(2026, 10, 16, 12);

  setUp(() async {
    fixture = await BackupTestFixture.create();
    seededId = await fixture.seedCurrentData();
  });
  tearDown(() => fixture.dispose());

  Future<DiaryWithTags> diary(
    String title, {
    required DateTime createdAt,
    DateTime? capsuleUnlockAt,
    String content = '[{"insert":"正文\\n"}]',
  }) async {
    final id = await fixture.database.createDiary(
      title: title,
      contentDocJson: content,
      contentText: '正文',
      metadataJson: '{}',
      createdAtOverride: createdAt,
      capsuleLockedAt: capsuleUnlockAt == null ? null : createdAt,
      capsuleUnlockAt: capsuleUnlockAt,
    );
    return (await fixture.database.getDiaryWithTagsByDiaryId(id))!;
  }

  DiaryExportController controller({
    List<File>? shared,
    Future<String?> Function(File file, String fileName)? save,
  }) {
    return DiaryExportController(
      database: fixture.database,
      now: () => now,
      saveFile:
          ({
            required File file,
            required String fileName,
            required String dialogTitle,
            required String mimeType,
            required String extension,
          }) async => save == null ? null : await save(file, fileName),
      shareFile: (File file, {required String mimeType}) async =>
          shared?.add(file),
    );
  }

  Future<List<FileSystemEntity>> staged() async {
    final root = Directory(
      p.join(
        fixture.temporary.path,
        DiaryExportController.stagingDirectoryName,
      ),
    );
    return await root.exists()
        ? root.list(recursive: true).where((e) => e is File).toList()
        : <FileSystemEntity>[];
  }

  test(
    'sorts by date, skips sealed capsules and names the file by range',
    () async {
      final later = await diary('后来', createdAt: DateTime(2026, 5, 2));
      final earlier = await diary('先前', createdAt: DateTime(2026, 5, 1));
      final sealed = await diary(
        '胶囊',
        createdAt: DateTime(2026, 5, 3),
        capsuleUnlockAt: DateTime(2027, 1, 1),
      );

      final artifact = await controller().build(
        <DiaryWithTags>[later, sealed, earlier],
        options: const DiaryExportOptions(format: DiaryExportFormat.text),
        labels: testExportLabels,
        languageTag: 'zh',
      );

      expect(artifact.exportedCount, 2);
      expect(artifact.skippedCapsules, 1);
      expect(artifact.fileName, 'Jotsy 2026-05-01~2026-05-02.txt');
      final text = await artifact.file.readAsString();
      expect(text.indexOf('先前'), lessThan(text.indexOf('后来')));
      expect(text, isNot(contains('胶囊')));
    },
  );

  test('newest-first order reverses the diaries', () async {
    final a = await diary('一', createdAt: DateTime(2026, 5, 1));
    final b = await diary('二', createdAt: DateTime(2026, 5, 2));
    final artifact = await controller().build(
      <DiaryWithTags>[a, b],
      options: const DiaryExportOptions(
        format: DiaryExportFormat.csv,
        order: DiaryExportOrder.newestFirst,
      ),
      labels: testExportLabels,
      languageTag: 'zh',
    );
    final rows = (await artifact.file.readAsString()).split('\r\n');
    expect(rows[1], contains(',二,'));
    expect(rows[2], contains(',一,'));
  });

  test(
    'writes comments only when the feature and the switch are both on',
    () async {
      final d = await diary('回看', createdAt: DateTime(2026, 5, 1));
      await fixture.database.addDiaryComment(
        diaryId: d.diary.diaryId,
        content: '回头再看',
        mood: '😀',
      );
      Future<String> export({
        required bool enabled,
        bool include = true,
        DiaryExportFormat format = DiaryExportFormat.text,
      }) async {
        final artifact = await controller().build(
          <DiaryWithTags>[d],
          options: DiaryExportOptions(format: format, includeComments: include),
          labels: testExportLabels,
          languageTag: 'zh',
          commentsEnabled: enabled,
        );
        return artifact.file.readAsString();
      }

      // 功能关闭或开关关闭：与没有留言功能时完全相同。
      final off = await export(enabled: false);
      expect(off, isNot(contains('回头再看')));
      expect(await export(enabled: true, include: false), off);
      final on = await export(enabled: true);
      expect(on, startsWith(off.trimRight()));
      // 心情在说明行开头（“写下后 N 天”随运行日期变），文字另起一行。
      expect(on, contains('——— 留言 ———\n😀 写下后 '));
      expect(on, contains('\n回头再看\n'));
      expect(on, isNot(contains('😀 回头再看')));

      final csvOff = await export(
        enabled: false,
        format: DiaryExportFormat.csv,
      );
      expect(csvOff.split('\r\n').first, endsWith('字数,最后编辑'));
      final csvOn = await export(enabled: true, format: DiaryExportFormat.csv);
      expect(csvOn.split('\r\n').first, endsWith('字数,最后编辑,留言'));
      expect(csvOn, contains('"😀 写下后 '));
      expect(csvOn, contains('\n回头再看"'));
    },
  );

  test('only sealed capsules selected → nothing to export', () async {
    final sealed = await diary(
      '胶囊',
      createdAt: DateTime(2026, 5, 3),
      capsuleUnlockAt: DateTime(2027, 1, 1),
    );
    await expectLater(
      controller().build(
        <DiaryWithTags>[sealed],
        options: DiaryExportOptions.defaults,
        labels: testExportLabels,
        languageTag: 'zh',
      ),
      throwsA(
        isA<DiaryExportEmptyException>().having(
          (e) => e.skippedCapsules,
          'skippedCapsules',
          1,
        ),
      ),
    );
  });

  test('Markdown with media is zipped with the files under media/', () async {
    final seeded = (await fixture.database.getDiaryWithTagsByDiaryId(
      seededId,
    ))!;
    final artifact = await controller().build(
      <DiaryWithTags>[seeded],
      options: const DiaryExportOptions(format: DiaryExportFormat.markdown),
      labels: testExportLabels,
      languageTag: 'zh',
    );

    expect(artifact.extension, 'zip');
    expect(artifact.mimeType, 'application/zip');
    final archive = ZipDecoder().decodeBytes(await artifact.file.readAsBytes());
    final names = archive.files.map((ArchiveFile f) => f.name).toList();
    expect(names.where((n) => n.endsWith('.md')), hasLength(1));
    expect(names, contains('media/0001_keep.bin'));
    expect(names, contains('media/0002_keep.bin'));
    final markdown = utf8.decode(
      archive.files
              .firstWhere((ArchiveFile f) => f.name.endsWith('.md'))
              .content
          as List<int>,
    );
    expect(markdown, contains('](media/0001_keep.bin)'));
    expect(markdown, isNot(contains(fixture.documents.path)));
  });

  test(
    'a saved diary file holds the diary package and the stage is cleared',
    () async {
      final seeded = (await fixture.database.getDiaryWithTagsByDiaryId(
        seededId,
      ))!;
      final saved = File(p.join(fixture.root.path, 'saved.zip'));
      String? requestedName;
      final export = controller(
        save: (File file, String fileName) async {
          requestedName = fileName;
          await file.copy(saved.path);
          return saved.path;
        },
      );
      final artifact = await export.build(
        <DiaryWithTags>[seeded],
        options: const DiaryExportOptions(format: DiaryExportFormat.diaryFile),
        labels: testExportLabels,
        languageTag: 'zh',
      );

      expect(await export.save(artifact, dialogTitle: 'save'), isTrue);
      expect(requestedName, endsWith('current diary.zip'));
      final archive = ZipDecoder().decodeBytes(await saved.readAsBytes());
      expect(archive.findFile(diaryPackagePayloadFileName), isNotNull);
      expect(archive.findFile(backupPayloadFileName), isNull);
      expect(archive.findFile('diary_videos/keep.bin'), isNotNull);
      expect(await staged(), isEmpty);
      // 日记文件生成时的中间 zip 也已移走，缓存根目录不留残余。
      expect(
        fixture.temporary.listSync().whereType<File>().where(
          (File f) => f.path.endsWith('.zip'),
        ),
        isEmpty,
      );
    },
  );

  test('cancelled or failed saves still clear the stage', () async {
    final a = await diary('一', createdAt: DateTime(2026, 5, 1));
    final options = const DiaryExportOptions(format: DiaryExportFormat.html);

    final cancel = controller();
    final first = await cancel.build(
      <DiaryWithTags>[a],
      options: options,
      labels: testExportLabels,
      languageTag: 'zh',
    );
    expect(await cancel.save(first, dialogTitle: 'save'), isFalse);
    expect(await staged(), isEmpty);

    final failing = controller(
      save: (File file, String name) async =>
          throw PlatformException(code: 'copy_failed'),
    );
    final second = await failing.build(
      <DiaryWithTags>[a],
      options: options,
      labels: testExportLabels,
      languageTag: 'zh',
    );
    await expectLater(
      failing.save(second, dialogTitle: 'save'),
      throwsA(isA<PlatformException>()),
    );
    expect(await staged(), isEmpty);
  });

  test('shared files stay until the next export replaces the stage', () async {
    final a = await diary('一', createdAt: DateTime(2026, 5, 1));
    final shared = <File>[];
    final export = controller(shared: shared);
    final first = await export.build(
      <DiaryWithTags>[a],
      options: const DiaryExportOptions(format: DiaryExportFormat.word),
      labels: testExportLabels,
      languageTag: 'zh',
    );
    // Word 由包内文件流式打包而成，扩展名与类型仍是 docx。
    expect(first.fileName, endsWith('一.docx'));
    expect(first.mimeType, DiaryExportFormat.word.mimeType);
    await export.share(first);
    expect(shared.single.existsSync(), isTrue);

    await export.build(
      <DiaryWithTags>[a],
      options: const DiaryExportOptions(format: DiaryExportFormat.text),
      labels: testExportLabels,
      languageTag: 'zh',
    );
    expect(shared.single.existsSync(), isFalse);
    expect(await staged(), hasLength(1));
  });

  test('reads the body font once, only for formats that show it', () async {
    final a = await diary('一', createdAt: DateTime(2026, 5, 1));
    var reads = 0;
    final export = DiaryExportController(
      database: fixture.database,
      now: () => now,
      loadBodyFont: () async {
        reads += 1;
        return DiaryExportFont(
          bytes: Uint8List(0),
          families: const <String>['LXGW WenKai'],
        );
      },
      shareFile: (File file, {required String mimeType}) async {},
    );
    Future<DiaryExportArtifact> build(DiaryExportFormat format) => export.build(
      <DiaryWithTags>[a],
      options: DiaryExportOptions(format: format),
      labels: testExportLabels,
      languageTag: 'zh',
    );

    await build(DiaryExportFormat.markdown);
    await build(DiaryExportFormat.text);
    expect(reads, 0);

    final word = await build(DiaryExportFormat.word);
    final styles = ZipDecoder()
        .decodeBytes(await word.file.readAsBytes())
        .files
        .firstWhere((ArchiveFile f) => f.name == 'word/styles.xml');
    expect(
      utf8.decode(styles.content),
      contains('<w:rFonts w:ascii="LXGW WenKai"'),
    );
    final html = await build(DiaryExportFormat.html);
    expect(
      await html.file.readAsString(),
      contains('font-family:"LXGW WenKai",'),
    );
    expect(reads, 1);
  });

  test(
    'Word receives the typography snapshot through the export controller',
    () async {
      final a = await diary('排版', createdAt: DateTime(2026, 5, 1));
      final artifact = await controller().build(
        [a],
        options: const DiaryExportOptions(format: DiaryExportFormat.word),
        labels: testExportLabels,
        languageTag: 'zh',
        typography: const DiaryTypography(
          fontSize: 20,
          lineHeight: 2,
          letterSpacing: 1,
          paragraphSpacing: 16,
        ),
      );
      final styles = ZipDecoder()
          .decodeBytes(await artifact.file.readAsBytes())
          .files
          .singleWhere((f) => f.name == 'word/styles.xml');
      final xml = utf8.decode(styles.content);
      expect(
        xml,
        contains('<w:spacing w:after="240" w:line="480" w:lineRule="auto"/>'),
      );
      expect(xml, contains('<w:spacing w:val="15"/><w:sz w:val="30"/>'));
    },
  );

  test('PDF indents body paragraphs by the typography snapshot through the '
      'export controller', () async {
    final a = await diary(
      'Indent',
      createdAt: DateTime(2026, 5, 1),
      content: '[{"insert":"Body\\n"}]',
    );
    Future<String> commands(DiaryTypography typography) async {
      final artifact =
          await DiaryExportController(
            database: fixture.database,
            now: () => now,
            // 标准字体让 ASCII 正文原样写进页面流，才能按文字找到横坐标。
            loadFonts: (_) => pdfAsciiFonts(),
          ).build(
            [a],
            options: const DiaryExportOptions(
              format: DiaryExportFormat.pdf,
              includeMeta: false,
              includeMedia: false,
            ),
            labels: testExportLabels,
            languageTag: 'en',
            typography: typography,
          );
      return pdfPageCommands(await artifact.file.readAsBytes());
    }

    double bodyX(String commands) => double.parse(
      RegExp(
        r'([-\d.]+) [-\d.]+ Td \[\(Body\)\]TJ',
      ).firstMatch(commands)!.group(1)!,
    );
    expect(bodyX(await commands(const DiaryTypography())), 0);
    // 两个字 × PDF 正文字号 12pt。
    expect(
      bodyX(await commands(const DiaryTypography(firstLineIndent: 2))),
      24,
    );
  });

  test('PDF applies paragraphSpacing from the typography snapshot through the '
      'export controller', () async {
    final a = await diary(
      'Spacing',
      createdAt: DateTime(2026, 5, 1),
      content: '[{"insert":"First\\nSecond\\n"}]',
    );
    Future<double> gap(DiaryTypography typography) async {
      final artifact =
          await DiaryExportController(
            database: fixture.database,
            now: () => now,
            loadFonts: (_) => pdfAsciiFonts(),
          ).build(
            [a],
            options: const DiaryExportOptions(
              format: DiaryExportFormat.pdf,
              includeMeta: false,
              includeMedia: false,
            ),
            labels: testExportLabels,
            languageTag: 'en',
            typography: typography,
          );
      final commands = pdfPageCommands(await artifact.file.readAsBytes());
      return pdfPositionsOf(commands, 'First').single.y -
          pdfPositionsOf(commands, 'Second').single.y;
    }

    final defaultGap = await gap(const DiaryTypography());
    final spacedGap = await gap(const DiaryTypography(paragraphSpacing: 16));
    // 16px 按 96 DPI 折成 12pt。
    expect(spacedGap - defaultGap, closeTo(12, 0.01));
  });

  test('the web page indents body paragraphs by the typography snapshot '
      'through the export controller', () async {
    final a = await diary(
      'Indent',
      createdAt: DateTime(2026, 5, 1),
      content: '[{"insert":"Body\\n"}]',
    );
    final artifact =
        await DiaryExportController(
          database: fixture.database,
          now: () => now,
        ).build(
          [a],
          options: const DiaryExportOptions(
            format: DiaryExportFormat.html,
            includeMeta: false,
            includeMedia: false,
          ),
          labels: testExportLabels,
          languageTag: 'en',
          typography: const DiaryTypography(firstLineIndent: 3),
        );
    expect(
      await artifact.file.readAsString(),
      contains('<p style="text-indent:3em">Body</p>'),
    );
  });

  test('EPUB is written as a .epub whose first entry is the uncompressed '
      'mimetype, and carries the body font and typography', () async {
    final a = await diary(
      '电子书',
      createdAt: DateTime(2026, 5, 1),
      content: '[{"insert":"Body\\n"}]',
    );
    final artifact =
        await DiaryExportController(
          database: fixture.database,
          now: () => now,
          loadBodyFont: () async => DiaryExportFont(
            bytes: Uint8List(0),
            families: const <String>['LXGW WenKai'],
          ),
        ).build(
          [a],
          options: const DiaryExportOptions(format: DiaryExportFormat.epub),
          labels: testExportLabels,
          languageTag: 'zh-CN',
          typography: const DiaryTypography(firstLineIndent: 2),
        );
    expect(artifact.fileName, endsWith('电子书.epub'));
    expect(artifact.mimeType, 'application/epub+zip');

    // OCF：第一个本地文件头就是 mimetype，存储方式 0（不压缩），没有扩展
    // 字段，内容紧跟在第 38 字节处——阅读器按这个固定位置识别格式。
    final bytes = await artifact.file.readAsBytes();
    final header = ByteData.sublistView(bytes);
    expect(header.getUint32(0, Endian.little), 0x04034b50);
    expect(header.getUint16(8, Endian.little), 0);
    expect(header.getUint16(26, Endian.little), 'mimetype'.length);
    expect(header.getUint16(28, Endian.little), 0);
    expect(ascii.decode(bytes.sublist(30, 38)), 'mimetype');
    expect(ascii.decode(bytes.sublist(38, 58)), 'application/epub+zip');

    final files = <String, String>{
      for (final file in ZipDecoder().decodeBytes(bytes).files)
        file.name: utf8.decode(file.content),
    };
    expect(files.keys.first, 'mimetype');
    expect(files['OEBPS/style.css'], contains('font-family:"LXGW WenKai"'));
    expect(
      files['OEBPS/text/0001.xhtml'],
      contains('<p style="text-indent:2em">Body</p>'),
    );
    expect(
      files['OEBPS/content.opf'],
      contains(
        '<meta property="dcterms:modified">'
        '${DiaryEpubPackage.timestamp(now)}</meta>',
      ),
    );
  });

  test(
    'export controller forwards lineHeight to PDF, HTML, and EPUB outputs',
    () async {
      final a = await diary(
        'LineHeight',
        createdAt: DateTime(2026, 5, 1),
        content: '[{"insert":"Row1\\nRow2\\n"}]',
      );
      const typography = DiaryTypography(lineHeight: 2.2);

      // PDF 经控制器透传 lineHeight。
      Future<double> pdfGap(DiaryTypography t) async {
        final artifact =
            await DiaryExportController(
              database: fixture.database,
              now: () => now,
              loadFonts: (_) => pdfAsciiFonts(),
            ).build(
              [a],
              options: const DiaryExportOptions(
                format: DiaryExportFormat.pdf,
                includeMeta: false,
                includeMedia: false,
              ),
              labels: testExportLabels,
              languageTag: 'en',
              typography: t,
            );
        final commands = pdfPageCommands(await artifact.file.readAsBytes());
        return pdfPositionsOf(commands, 'Row1').single.y -
            pdfPositionsOf(commands, 'Row2').single.y;
      }

      expect(
        await pdfGap(typography) -
            await pdfGap(const DiaryTypography(lineHeight: 1.0)),
        closeTo(1.2 * 12, 0.01),
      );

      // HTML 与 EPUB 经控制器透传 lineHeight。
      final htmlArtifact = await controller().build(
        [a],
        options: const DiaryExportOptions(
          format: DiaryExportFormat.html,
          includeMeta: false,
          includeMedia: false,
        ),
        labels: testExportLabels,
        languageTag: 'en',
        typography: typography,
      );
      expect(
        await htmlArtifact.file.readAsString(),
        contains('font:16px/2.2 '),
      );

      final epubArtifact = await controller().build(
        [a],
        options: const DiaryExportOptions(
          format: DiaryExportFormat.epub,
          includeMeta: false,
          includeMedia: false,
        ),
        labels: testExportLabels,
        languageTag: 'en',
        typography: typography,
      );
      final epubCss = utf8.decode(
        ZipDecoder()
            .decodeBytes(await epubArtifact.file.readAsBytes())
            .files
            .singleWhere((ArchiveFile f) => f.name == 'OEBPS/style.css')
            .content,
      );
      expect(
        epubCss,
        contains('body{line-height:2.2;overflow-wrap:break-word}'),
      );
    },
  );
}
