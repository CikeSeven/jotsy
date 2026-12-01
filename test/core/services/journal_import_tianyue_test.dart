import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/database/audio_embed_codec.dart';
import 'package:node_diary/core/database/file_embed_codec.dart';
import 'package:node_diary/core/services/backup_import_models.dart';
import 'package:node_diary/core/services/journal_import_media.dart';
import 'package:node_diary/core/services/journal_import_models.dart';
import 'package:node_diary/core/services/journal_import_service.dart';
import 'package:node_diary/core/services/journal_import_support.dart';
import 'package:node_diary/core/services/journal_import_tianyue.dart';
import 'package:node_diary/core/services/journal_import_tianyue_body.dart';
import 'package:node_diary/core/services/journal_import_tianyue_meta.dart';
import 'package:node_diary/core/services/journal_import_tianyue_sqlcipher.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

import '../../support/backup_test_fixture.dart';
import '../../support/diary_content_test_helpers.dart';
import '../../support/tianyue_backup_fixture.dart';

const _jpeg = [0xFF, 0xD8, 0xFF, 0xE0, 0, 0x10, 0x4A, 0x46];
const _mp4 = [0, 0, 0, 0x18, 0x66, 0x74, 0x79, 0x70, 0x6D, 0x70, 0x34, 0x32];
const _m4a = [0, 0, 0, 0x20, 0x66, 0x74, 0x79, 0x70, 0x4D, 0x34, 0x41, 0x20];
final _pdf = utf8.encode('%PDF-1.4\n');

/// 2024-02-29 08:30:00（本地时间）的秒级 Unix 时间戳（Drift 默认格式）。
final int _dateSec =
    DateTime(2024, 2, 29, 8, 30).millisecondsSinceEpoch ~/ 1000;

/// 正文逐行摘要：图片 `[图]`、视频 `[视频]`、录音 `[录音]`、分隔线 `[---]`，
/// 其他附件 `[attachment]`。
List<String> _lines(JournalImportEntry entry) {
  final lines = <String>[];
  final current = StringBuffer();
  for (final op in diaryContentQuillOps(entry.contentJson)) {
    switch (op['insert']) {
      case final String text:
        final parts = text.split('\n');
        for (var i = 0; i < parts.length; i++) {
          if (i > 0) {
            lines.add('$current');
            current.clear();
          }
          current.write(parts[i]);
        }
      case final Map embed:
        current.write(switch (embed.keys.first) {
          'image' => '[图]',
          'video' => '[视频]',
          'audio' => '[录音]',
          'divider' => '[---]',
          final other => '[$other]',
        });
    }
  }
  if (current.isNotEmpty) lines.add('$current');
  return lines;
}

Map<String, Object?>? _attributesOf(JournalImportEntry entry, String text) =>
    diaryContentQuillOps(
          entry.contentJson,
        ).firstWhere((op) => op['insert'] == text)['attributes']
        as Map<String, Object?>?;

/// 返回文本内容恰好为 [lineText] 的那一行的块级属性（挂在行尾 `\n` 上）。
Map<String, Object?>? _lineAttributesFor(
  JournalImportEntry entry,
  String lineText,
) {
  final current = StringBuffer();
  for (final op in diaryContentQuillOps(entry.contentJson)) {
    final insert = op['insert'];
    if (insert is! String) continue;
    final attrs = op['attributes'] as Map<String, Object?>?;
    final parts = insert.split('\n');
    for (var i = 0; i < parts.length; i++) {
      if (i > 0) {
        if ('$current' == lineText) return attrs;
        current.clear();
      }
      current.write(parts[i]);
    }
  }
  return null;
}

List<Map<String, Object?>> _embedsOf(JournalImportEntry entry) => [
  for (final op in diaryContentQuillOps(entry.contentJson))
    if (op['insert'] is Map) Map<String, Object?>.from(op['insert'] as Map),
];

/// 在临时目录写出文件树，用于模拟已解压的导出 ZIP。
Directory _writeTree(Directory parent, String name, Map<String, Object> files) {
  final dir = Directory(p.join(parent.path, name))..createSync(recursive: true);
  for (final entry in files.entries) {
    final target = File(p.join(dir.path, entry.key));
    target.parent.createSync(recursive: true);
    final value = entry.value;
    if (value is List<int>) {
      target.writeAsBytesSync(value);
    } else if (value is String) {
      target.writeAsStringSync(value);
    } else {
      target.writeAsStringSync(jsonEncode(value));
    }
  }
  return dir;
}

/// 解压 ZIP 到独立目录，模拟 `JournalImportService.prepare` 的解压步骤。
Directory _extractZip(Directory parent, String name, File zipFile) {
  final dir = Directory(p.join(parent.path, name))..createSync(recursive: true);
  final archive = ZipDecoder().decodeBytes(zipFile.readAsBytesSync());
  for (final file in archive) {
    if (!file.isFile) continue;
    final out = File(p.join(dir.path, file.name));
    out.parent.createSync(recursive: true);
    out.writeAsBytesSync(file.content as List<int>);
  }
  return dir;
}

void main() {
  late Directory temp;
  late Directory export;
  late TianyueBackupFixture backup;
  late JournalMediaStager media;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('tianyue_import_test_');
    export = await Directory(p.join(temp.path, 'export')).create();
    backup = TianyueBackupFixture(export, reserveForEncryption: false);
    media = JournalMediaStager(
      (await Directory(p.join(temp.path, 'staging')).create()).path,
    );
  });

  tearDown(() async {
    try {
      backup.database.close();
    } on StateError {
      // 已在 parse() 里关闭。
    }
    await temp.delete(recursive: true);
  });

  void assetFile(String relative, List<int> bytes) {
    final target = File(p.join(export.path, relative));
    target.parent.createSync(recursive: true);
    target.writeAsBytesSync(bytes);
  }

  JournalImportParseResult parsePlainDir() {
    backup.database.close();
    return parseTianyueDiaryExport(
      JournalImportInput(filePath: export.path, extractedPath: export.path),
      media,
    );
  }

  group('database encryption & layouts', () {
    test('decrypts real SQLCipher 4 database ZIP with keystore', () {
      final work = Directory(p.join(temp.path, 'v4'))..createSync();
      final fixture = TianyueBackupFixture(work)
        ..category(1, '日常')
        ..diary(
          1,
          title: '加密日记',
          content: jsonEncode([
            {'insert': '密文中的正文\n'},
            {
              'insert': {'image': 'pic.jpg'},
            },
            {'insert': '\n'},
          ]),
          plainContent: '密文中的正文',
          categoryId: 1,
          diaryAt: _dateSec,
        )
        ..media(1, diaryId: 1, type: 0, application: 0, path: 'pic.jpg')
        ..asset('Assets/Images/pic.jpg', _jpeg);
      final zip = fixture.pack(
        rootDir: 'TYDiaryExport-db-Pixel-v1.9.0-20260401120000/TianYueDiary',
      );
      final extracted = _extractZip(temp, 'v4_extracted', zip);

      final result = parseTianyueDiaryExport(
        JournalImportInput(filePath: zip.path, extractedPath: extracted.path),
        media,
      );

      final entry = result.entries.single;
      expect(entry.title, '加密日记');
      expect(entry.notebooks, ['日常']);
      expect(_lines(entry), ['密文中的正文', '[图]']);
      expect(result.missingMediaCount, 0);
    });

    test('retries trimmed key when keystore has trailing newline', () {
      final work = Directory(p.join(temp.path, 'v4_nl'))..createSync();
      final fixture = TianyueBackupFixture(work)
        ..diary(1, content: '[{"insert":"带换行密钥\\n"}]', diaryAt: _dateSec);
      final zip = fixture.pack(
        keystoreContent: '${TianyueBackupFixture.defaultKey}\r\n',
      );
      final extracted = _extractZip(temp, 'v4_nl_extracted', zip);

      final result = parseTianyueDiaryExport(
        JournalImportInput(filePath: zip.path, extractedPath: extracted.path),
        media,
      );

      expect(result.entries.single.contentText, '带换行密钥');
    });

    test('falls back to SQLCipher 3 profile automatically', () {
      final work = Directory(p.join(temp.path, 'v3'))..createSync();
      final fixture = TianyueBackupFixture(work, sqlCipherV3: true)
        ..diary(1, content: '[{"insert":"旧版加密库\\n"}]', diaryAt: _dateSec);
      final zip = fixture.pack(rootDir: '');
      final extracted = _extractZip(temp, 'v3_extracted', zip);

      final result = parseTianyueDiaryExport(
        JournalImportInput(filePath: zip.path, extractedPath: extracted.path),
        media,
      );

      expect(result.entries.single.contentText, '旧版加密库');
    });

    test('imports standalone unencrypted db.sqlite directly', () {
      backup
        ..diary(1, content: '[{"insert":"明文单库\\n"}]', diaryAt: _dateSec)
        ..database.close();

      final result = parseTianyueDiaryExport(
        JournalImportInput(filePath: backup.dbPath),
        media,
      );

      expect(result.entries.single.contentText, '明文单库');
    });

    test('rejects encrypted db.sqlite when keystore is missing or wrong', () {
      final missingWork = Directory(p.join(temp.path, 'no_key'))..createSync();
      final missingFixture = TianyueBackupFixture(missingWork)
        ..diary(1, content: '[{"insert":"密文\\n"}]', diaryAt: _dateSec);
      final missingZip = missingFixture.pack(includeKeystore: false);
      final missingDir = _extractZip(temp, 'no_key_extracted', missingZip);

      expect(
        () => parseTianyueDiaryExport(
          JournalImportInput(
            filePath: missingZip.path,
            extractedPath: missingDir.path,
          ),
          media,
        ),
        throwsA(
          isA<JournalImportFormatException>()
              .having(
                (e) => e.source,
                'source',
                JournalImportSource.tianyueDiary,
              )
              .having((e) => e.encrypted, 'encrypted', isTrue),
        ),
      );

      // 单独选择的加密 db.sqlite 也明确报 encrypted。
      final standaloneEnc = File(
        p.join(missingDir.path, 'TianYueDiary', 'db.sqlite'),
      );
      expect(
        () => parseTianyueDiaryExport(
          JournalImportInput(filePath: standaloneEnc.path),
          media,
        ),
        throwsA(
          isA<JournalImportFormatException>().having(
            (e) => e.encrypted,
            'encrypted',
            isTrue,
          ),
        ),
      );

      // 错误密钥同样报 encrypted。
      final wrongWork = Directory(p.join(temp.path, 'wrong_key'))..createSync();
      final wrongFixture = TianyueBackupFixture(wrongWork)
        ..diary(1, content: '[{"insert":"密文\\n"}]', diaryAt: _dateSec);
      final wrongZip = wrongFixture.pack(keystoreContent: 'not-the-right-key');
      final wrongDir = _extractZip(temp, 'wrong_key_extracted', wrongZip);

      expect(
        () => parseTianyueDiaryExport(
          JournalImportInput(
            filePath: wrongZip.path,
            extractedPath: wrongDir.path,
          ),
          media,
        ),
        throwsA(
          isA<JournalImportFormatException>().having(
            (e) => e.encrypted,
            'encrypted',
            isTrue,
          ),
        ),
      );
    });

    test('rejects corrupted truncated file as unrecognized format', () {
      final dir = _writeTree(temp, 'corrupt_enc', {
        'TianYueDiary/db.sqlite': Uint8List.fromList(List.filled(300, 0xAB)),
        'TianYueDiary/keystore': TianyueBackupFixture.defaultKey,
      });

      expect(
        () => parseTianyueDiaryExport(
          JournalImportInput(filePath: dir.path, extractedPath: dir.path),
          media,
        ),
        throwsA(
          isA<JournalImportFormatException>().having(
            (e) => e.encrypted,
            'encrypted',
            isFalse,
          ),
        ),
      );
    });
  });

  group('body & embeds', () {
    test('preserves rich Quill Delta formatting, all custom embeds, audio '
        'duration, file display name, grid dedup and skips video surface', () {
      assetFile('Assets/Images/inline.jpg', _jpeg);
      assetFile('Assets/Images/grid1.jpg', _jpeg);
      assetFile('Assets/Images/grid2.jpg', _jpeg);
      assetFile('Assets/Images/poster.png', _jpeg);
      assetFile('Assets/Videos/clip.mp4', _mp4);
      assetFile('Assets/Audios/voice.m4a', _m4a);
      assetFile('Assets/Others/stored_123.pdf', _pdf);
      assetFile('Assets/Others/notes.pdf', _pdf);

      final dataUri = 'data:image/jpeg;base64,${base64.encode(_jpeg)}';
      backup
        ..diary(
          1,
          title: '富文本全量',
          content: jsonEncode([
            {'insert': '大标题'},
            {
              'insert': '\n',
              'attributes': {'header': 1},
            },
            {
              'insert': '红粗',
              'attributes': {
                'bold': true,
                'italic': true,
                'underline': true,
                'strike': true,
                'color': '#FFE91E63',
                'background': '#FFFFF59D',
                'size': 'large',
              },
            },
            {
              'insert': '黑字',
              'attributes': {'color': '#FF000000'},
            },
            {
              'insert': 'code',
              'attributes': {'code': true},
            },
            {
              'insert': '上标',
              'attributes': {'script': 'super'},
            },
            {
              'insert': '外链',
              'attributes': {'link': 'https://example.com'},
            },
            {'insert': '\n'},
            {'insert': '居中段落'},
            {
              'insert': '\n',
              'attributes': {'align': 'center'},
            },
            {'insert': '已完成待办'},
            {
              'insert': '\n',
              'attributes': {'list': 'checked', 'indent': 1},
            },
            {'insert': '引用内容'},
            {
              'insert': '\n',
              'attributes': {'blockquote': true},
            },
            {'insert': 'print(1)'},
            {
              'insert': '\n',
              'attributes': {'code-block': true},
            },
            {
              'insert': {'image': 'inline.jpg'},
            },
            {'insert': '\n'},
            {
              'insert': {'video': 'clip.mp4'},
            },
            {'insert': '\n'},
            {
              'insert': {'audio': 'voice.m4a'},
            },
            {'insert': '\n'},
            // 天悦 StringEx.toBlockEmbed 写出的嵌套 JSON custom embed。
            {
              'insert': {'custom': '{"custom":"stored_123.pdf"}'},
            },
            {'insert': '\n'},
            // 天悦 Markdown 导入写出的 other embed。
            {
              'insert': {'other': 'notes.pdf'},
            },
            {'insert': '\n'},
            {
              'insert': {'divider': 'solid'},
            },
            {'insert': '\n'},
            {
              'insert': {'image': 'https://example.com/remote.png'},
            },
            {'insert': '\n'},
            {
              'insert': {'image': dataUri},
            },
            {'insert': '\n'},
            {
              'insert': {'image': 'missing_inline.jpg'},
            },
            {'insert': '\n'},
          ]),
          plainContent: '不应使用纯文本副本',
          diaryAt: _dateSec,
        )
        // application == 0：正文内嵌（inline.jpg 已内嵌；orphan.jpg 已被正文删除，不应复活）。
        ..media(1, diaryId: 1, type: 0, application: 0, path: 'inline.jpg')
        ..media(2, diaryId: 1, type: 0, application: 0, path: 'orphan.jpg')
        ..media(
          3,
          diaryId: 1,
          type: 1,
          application: 0,
          path: 'clip.mp4',
          surface: 'poster.png',
        )
        ..media(
          4,
          diaryId: 1,
          type: 2,
          application: 0,
          path: 'voice.m4a',
          duration: 12500,
        )
        ..media(
          5,
          diaryId: 1,
          type: 3,
          application: 0,
          path: 'stored_123.pdf',
          name: '年度报告.pdf',
        )
        ..media(
          6,
          diaryId: 1,
          type: 3,
          application: 0,
          path: 'notes.pdf',
          name: '', // 空名应退回文件原名 notes.pdf，而不是空白。
        )
        // application == 1：缩略图格附件，按 sequence 排序；inline.jpg 已内嵌应去重。
        ..media(
          7,
          diaryId: 1,
          type: 0,
          application: 1,
          sequence: 2,
          path: 'grid2.jpg',
        )
        ..media(
          8,
          diaryId: 1,
          type: 0,
          application: 1,
          sequence: 1,
          path: 'grid1.jpg',
        )
        ..media(
          9,
          diaryId: 1,
          type: 0,
          application: 1,
          sequence: 0,
          path: 'inline.jpg',
        );

      final result = parsePlainDir();
      final entry = result.entries.single;

      expect(_lines(entry), [
        '大标题',
        '红粗黑字code上标外链',
        '居中段落',
        '已完成待办',
        '引用内容',
        'print(1)',
        '[图]',
        '[视频]',
        // 同步解析阶段所有音频先暂存为附件并登记待本机 probeAudioDuration 实测。
        '[attachment]',
        '[attachment]',
        '[attachment]',
        '[---]',
        '[图]',
        '[图]',
        '[图]',
        '[图]',
      ]);
      expect(_attributesOf(entry, '红粗'), {
        'bold': true,
        'italic': true,
        'underline': true,
        'strike': true,
        'color': '#FFE91E63',
        'background': '#FFFFF59D',
        'size': 'large',
      });
      // 默认黑色被滤掉，不再附带 color。
      expect(_attributesOf(entry, '黑字'), isNull);
      expect(_attributesOf(entry, 'code'), {'code': true});
      expect(_attributesOf(entry, '上标'), {'script': 'super'});
      expect(_attributesOf(entry, '外链'), {'link': 'https://example.com'});
      expect(_lineAttributesFor(entry, '大标题'), {'header': 1});
      expect(_lineAttributesFor(entry, '居中段落'), {'align': 'center'});
      expect(_lineAttributesFor(entry, '已完成待办'), {
        'list': 'checked',
        'indent': 1,
      });
      expect(_lineAttributesFor(entry, '引用内容'), {'blockquote': true});
      expect(_lineAttributesFor(entry, 'print(1)'), {'code-block': true});

      // 音频先进入待探测列表，附件保留原名（空名退回 notes.pdf）。
      final embeds = _embedsOf(entry);
      expect(result.pendingAudioAttachmentPaths, hasLength(1));

      final attachments = embeds
          .where((e) => e.containsKey(diaryAttachmentEmbedType))
          .map(
            (e) => DiaryFileAttachment.tryDecode(
              e[diaryAttachmentEmbedType] as String,
            )!,
          )
          .toList();
      expect(attachments.map((a) => a.name).toList(), [
        'voice.m4a',
        '年度报告.pdf',
        'notes.pdf',
      ]);

      // 远程图片保留原 URL，且视频封面 poster.png 未被当成图片导入。
      final imagePaths = embeds
          .where((e) => e.containsKey('image'))
          .map((e) => e['image'] as String)
          .toList();
      expect(imagePaths, contains('https://example.com/remote.png'));
      expect(imagePaths.any((path) => path.contains('poster')), isFalse);
      // 缩略图格顺序：grid1 在 grid2 前。
      final grid1Idx = imagePaths.indexWhere((path) => path.contains('grid1'));
      final grid2Idx = imagePaths.indexWhere((path) => path.contains('grid2'));
      expect(grid1Idx, greaterThan(0));
      expect(grid2Idx, greaterThan(grid1Idx));
      // 只有 missing_inline.jpg 缺失（orphan.jpg 已被正文删除，不计缺失）。
      expect(result.missingMediaCount, 1);
    });

    test('falls back to plain_content when Delta JSON is invalid and keeps '
        'all attached medias', () {
      assetFile('Assets/Images/a.jpg', _jpeg);
      backup
        ..diary(
          1,
          content: '{not-valid-delta',
          plainContent: '纯文本兜底\uFFFC\n第二行',
          diaryAt: _dateSec,
        )
        ..media(1, diaryId: 1, type: 0, application: 0, path: 'a.jpg');

      final result = parsePlainDir();
      expect(_lines(result.entries.single), ['纯文本兜底', '第二行', '[图]']);
      expect(result.missingMediaCount, 0);
    });

    test('photo-only diary does not start with a leading blank line', () {
      assetFile('Assets/Images/only.jpg', _jpeg);
      backup
        ..diary(1, content: '', plainContent: '', diaryAt: _dateSec)
        ..media(1, diaryId: 1, type: 0, application: 1, path: 'only.jpg');

      expect(_lines(parsePlainDir().entries.single), ['[图]']);
    });
  });

  group('metadata', () {
    test('maps nested categories, nested tags, moods, weathers, locations '
        '(GCJ-02 to WGS-84 & native WGS-84), pin and extra metadata', () {
      backup
        ..category(1, '旅行')
        ..category(2, '云南', parentId: 1)
        ..category(3, '大理', parentId: 2)
        // 循环分类，验证不死循环。
        ..category(10, '循环A', parentId: 11)
        ..category(11, '循环B', parentId: 10)
        // 已删除分类。
        ..category(12, '已删分类', isDeleted: 1)
        ..tag(1, '风景')
        ..tag(2, '洱海', parentId: 1)
        ..tag(3, '已删标签', isDeleted: 1)
        ..feel(1, 2) // 开心 -> 5
        ..feel(2, 99, title: '微醺') // 自定义心情 -> moodLevel null, sourceMetadata 保留
        ..feel(3, 6) // 大哭 -> 1
        ..weather(
          1,
          weatherType: 0,
          weatherText: '晴',
          temperature: '24',
          windDirection: '东南',
          windPower: '3级',
          humidity: '55%',
        )
        ..weather(2, weatherType: 4, temperature: '-2℃')
        ..location(
          1,
          title: '大理古城',
          province: '云南省',
          city: '大理白族自治州',
          district: '大理市',
          latitude: 25.6940,
          longitude: 100.1636,
          coord: 0, // 旧版高德 GCJ-02 -> 应转为 WGS-84
        )
        ..location(
          2,
          province: '北京市',
          city: '北京市',
          district: '朝阳区',
          latitude: 39.9042,
          longitude: 116.4074,
          coord: 1, // 已是 WGS-84 -> 保持原值
        )
        ..diary(
          1,
          title: '洱海日落',
          content: '[{"insert":"很美\\n"}]',
          categoryId: 3,
          feelId: 1,
          weatherId: 1,
          locationId: 1,
          sequence: 5,
          favorite: 1,
          score: 4.5,
          secret: 1,
          viewCount: 12,
          diaryAt: _dateSec,
          createAt: _dateSec + 60,
          updateAt: _dateSec + 3600,
        )
        ..diary(
          2,
          content: '[{"insert":"微醺夜\\n"}]',
          categoryId: 10,
          feelId: 2,
          weatherId: 2,
          locationId: 2,
          diaryAt: _dateSec + 10,
        )
        ..diary(
          3,
          content: '[{"insert":"未分类\\n"}]',
          categoryId: 12, // 指向已删除分类 -> 不归类
          feelId: 3,
          diaryAt: _dateSec + 20,
        )
        ..tagDiary(1, 2)
        ..tagDiary(1, 1)
        ..tagDiary(1, 2) // 重复关联应去重
        ..tagDiary(1, 3) // 已删标签
        ..tagDiary(2, 1, isDeleted: 1); // 已删关联

      final [a, b, c] = parsePlainDir().entries;

      expect(a.notebooks, ['旅行 / 云南 / 大理']);
      expect(a.tags, ['风景/洱海', '风景']);
      expect(a.moodLevel, 5);
      expect(a.weather, '晴 24℃');
      expect(a.location, '大理古城');
      // GCJ-02 -> WGS-84 后经纬度发生几百米级偏移（≠ 原值，且偏移 < 0.01°）。
      expect(a.latitude, isNot(closeTo(25.6940, 1e-6)));
      expect(a.longitude, isNot(closeTo(100.1636, 1e-6)));
      expect((a.latitude! - 25.6940).abs(), lessThan(0.01));
      expect((a.longitude! - 100.1636).abs(), lessThan(0.01));
      expect(a.pinned, isTrue);
      expect(a.createdAt, DateTime(2024, 2, 29, 8, 30));
      expect(a.updatedAt, DateTime(2024, 2, 29, 9, 30));
      expect(a.sourceMetadata, {
        'mood': '开心',
        'feelType': 2,
        'favorite': true,
        'score': 4.5,
        'locked': true,
        'viewCount': 12,
        'windDirection': '东南',
        'windPower': '3级',
        'humidity': '55%',
      });

      expect(b.notebooks, ['循环B / 循环A']);
      expect(b.tags, isEmpty);
      expect(b.moodLevel, isNull);
      expect(b.sourceMetadata, {'mood': '微醺', 'feelType': 99});
      expect(b.weather, '雨 -2℃');
      expect(b.location, '北京市 朝阳区');
      expect(b.latitude, closeTo(39.9042, 1e-9));
      expect(b.longitude, closeTo(116.4074, 1e-9));
      expect(b.pinned, isFalse);

      expect(c.notebooks, isEmpty);
      expect(c.moodLevel, 1);
      expect(c.sourceMetadata, {'mood': '大哭', 'feelType': 6});
    });

    test(
      'preserves a single category in notebooks (unlike forced default book)',
      () {
        backup
          ..category(1, '工作')
          ..diary(
            1,
            content: '[{"insert":"周报\\n"}]',
            categoryId: 1,
            diaryAt: _dateSec,
          );

        expect(parsePlainDir().entries.single.notebooks, ['工作']);
      },
    );
  });

  group('comments', () {
    test('appends active comments in time order with AI badge and comment '
        'medias, excluding deleted ones', () {
      assetFile('Assets/Images/reply.jpg', _jpeg);
      backup
        ..diary(1, content: '[{"insert":"原日记\\n"}]', diaryAt: _dateSec)
        ..comment(
          2,
          1,
          content:
              '[{"insert":"AI 的温暖回应","attributes":{"italic":true}},{"insert":"\\n"}]',
          commentRole: 'tian',
          createAt: DateTime(2024, 3, 2, 9, 5).millisecondsSinceEpoch ~/ 1000,
        )
        ..comment(
          1,
          1,
          plainContent: '补充记录',
          createAt: DateTime(2024, 3, 1, 21, 0).millisecondsSinceEpoch ~/ 1000,
        )
        ..comment(
          3,
          1,
          plainContent: '已删除评论',
          createAt: DateTime(2024, 3, 3, 10, 0).millisecondsSinceEpoch ~/ 1000,
          isDeleted: 1,
        )
        ..media(10, commentId: 1, type: 0, application: 1, path: 'reply.jpg');

      final entry = parsePlainDir().entries.single;
      expect(_lines(entry), [
        '原日记',
        '[---]',
        '2024-03-01 21:00',
        '补充记录',
        '[图]',
        '2024-03-02 09:05 · AI',
        'AI 的温暖回应',
      ]);
      expect(_attributesOf(entry, '2024-03-01 21:00'), {'bold': true});
      expect(_attributesOf(entry, '2024-03-02 09:05 · AI'), {'bold': true});
      expect(_attributesOf(entry, 'AI 的温暖回应'), {'italic': true});
    });
  });

  group('exclusions & legacy schemas', () {
    test(
      'skips trash, tombstones and active templates, counts undated rows',
      () {
        backup
          ..diary(1, content: '[{"insert":"保留\\n"}]', diaryAt: _dateSec)
          ..diary(
            2,
            content: '[{"insert":"回收站\\n"}]',
            diaryAt: _dateSec,
            isDeleted: 1,
          )
          ..diary(
            3,
            content: '[{"insert":"墓碑\\n"}]',
            diaryAt: _dateSec,
            isDeleted: -1,
          )
          ..diary(4, content: '[{"insert":"模板\\n"}]', diaryAt: _dateSec)
          ..template(4)
          // 已删除的模板记录不应误杀普通日记。
          ..diary(5, content: '[{"insert":"曾是模板\\n"}]', diaryAt: _dateSec)
          ..template(5, isDeleted: 1)
          ..diary(6, content: '[{"insert":"缺日期\\n"}]', diaryAt: 0, createAt: 0);

        final result = parsePlainDir();
        expect(result.entries.map((e) => e.sourceKey).toList(), ['1', '5']);
        expect(result.skippedNotes, {JournalSkipReason.unreadable: 1});
      },
    );

    test(
      'imports minimal legacy database missing newer tables and columns',
      () {
        backup.database.close();
        File(backup.dbPath).deleteSync();
        final legacy = sqlite3.open(backup.dbPath);
        legacy
          ..execute(
            'CREATE TABLE diaries (id INTEGER PRIMARY KEY, title TEXT, '
            'content TEXT, create_at INTEGER)',
          )
          ..execute('INSERT INTO diaries VALUES (1, ?, ?, ?)', [
            '老版本标题',
            '老版本纯文本',
            _dateSec * 1000,
          ])
          ..close();

        final result = parseTianyueDiaryExport(
          JournalImportInput(filePath: export.path, extractedPath: export.path),
          media,
        );
        final entry = result.entries.single;
        expect(entry.title, '老版本标题');
        expect(entry.contentText, '老版本纯文本');
        expect(entry.createdAt, DateTime(2024, 2, 29, 8, 30));
      },
    );
  });

  group('non-database exports', () {
    test('JSON export ZIP handles wrapper folder, nested categories, shared '
        'media and missing media count', () {
      final dir = _writeTree(temp, 'json_export', {
        'TYDiaryExport-json-Phone-v1.9.0-20260401120000/生活/日常/20240229083000.json':
            [
              {'insert': '第一篇\n'},
              {
                'insert': {'image': 'shared.jpg'},
              },
              {'insert': '\n'},
              {
                'insert': {'image': 'gone.jpg'},
              },
              {'insert': '\n'},
            ],
        'TYDiaryExport-json-Phone-v1.9.0-20260401120000/生活/日常/20240301090000.json':
            [
              {'insert': '第二篇共用图片\n'},
              {
                'insert': {'image': 'shared.jpg'},
              },
              {'insert': '\n'},
            ],
        'TYDiaryExport-json-Phone-v1.9.0-20260401120000/生活/日常/assets/shared.jpg':
            _jpeg,
      });

      final result = parseTianyueDiaryExport(
        JournalImportInput(filePath: dir.path, extractedPath: dir.path),
        media,
      );

      expect(result.entries, hasLength(2));
      expect(result.entries[0].notebooks, ['生活 / 日常']);
      expect(result.entries[0].createdAt, DateTime(2024, 2, 29, 8, 30));
      expect(_lines(result.entries[0]), ['第一篇', '[图]']);
      expect(_lines(result.entries[1]), ['第二篇共用图片', '[图]']);
      expect(result.missingMediaCount, 1);
    });

    test('imports standalone Tianyue Quill Delta .json file', () {
      final file = File(p.join(temp.path, '20240229083000.json'))
        ..writeAsStringSync(
          jsonEncode([
            {'insert': '单篇 JSON 导出\n'},
          ]),
        );

      final result = parseTianyueDiaryExport(
        JournalImportInput(filePath: file.path),
        media,
      );

      expect(result.entries.single.contentText, '单篇 JSON 导出');
      expect(result.entries.single.createdAt, DateTime(2024, 2, 29, 8, 30));
    });

    test('TextBundle export ZIP converts media links into embeds', () {
      final dir = _writeTree(temp, 'tb_export', {
        'TYDiaryExport-textbundle-Phone-v1.9.0-20260401/游记/20240229083000.textbundle/info.json':
            {
              'version': 2,
              'type': 'net.daringfireball.markdown',
              'creatorIdentifier': 'com.tianyueapp.diary',
            },
        'TYDiaryExport-textbundle-Phone-v1.9.0-20260401/游记/20240229083000.textbundle/text.md':
            '# 标题\n\n正文\n\n![](assets/p.jpg)\n\n[clip.mp4](assets/clip.mp4)\n\n[voice.m4a](assets/voice.m4a)\n',
        'TYDiaryExport-textbundle-Phone-v1.9.0-20260401/游记/20240229083000.textbundle/assets/p.jpg':
            _jpeg,
        'TYDiaryExport-textbundle-Phone-v1.9.0-20260401/游记/20240229083000.textbundle/assets/clip.mp4':
            _mp4,
        'TYDiaryExport-textbundle-Phone-v1.9.0-20260401/游记/20240229083000.textbundle/assets/voice.m4a':
            _m4a,
      });

      final result = parseTianyueDiaryExport(
        JournalImportInput(filePath: dir.path, extractedPath: dir.path),
        media,
      );

      final entry = result.entries.single;
      expect(entry.notebooks, ['游记']);
      // 同步解析阶段未知时长的 .m4a 先暂存为普通附件，待主 isolate 经
      // probeAudioDuration 读出正时长后再升为录音块。
      expect(_lines(entry), [
        '标题',
        '',
        '正文',
        '',
        '[图]',
        '',
        '[视频]',
        '',
        '[attachment]',
      ]);
      expect(result.pendingAudioAttachmentPaths, hasLength(1));
      expect(result.missingMediaCount, 0);
    });

    test('Markdown export ZIP preserves formatting, attachments and nested '
        'categories', () {
      final dir = _writeTree(temp, 'md_export', {
        'TYDiaryExport-md-Phone-v1.9.0-20260401/读书/20240229083000.md':
            '**摘录**\n\n![](assets/book.jpg)\n\n[doc.pdf](assets/doc.pdf)\n',
        'TYDiaryExport-md-Phone-v1.9.0-20260401/读书/assets/book.jpg': _jpeg,
        'TYDiaryExport-md-Phone-v1.9.0-20260401/读书/assets/doc.pdf': _pdf,
      });

      final result = parseTianyueDiaryExport(
        JournalImportInput(filePath: dir.path, extractedPath: dir.path),
        media,
      );

      final entry = result.entries.single;
      expect(entry.notebooks, ['读书']);
      expect(_lines(entry), ['摘录', '', '[图]', '', '[attachment]']);
      expect(_attributesOf(entry, '摘录'), {'bold': true});
    });

    test('HTML export ZIP maps ql-align / ql-size / checklist and ./assets', () {
      final dir = _writeTree(temp, 'html_export', {
        'TYDiaryExport-html-Phone-v1.9.0-20260401/20240229083000.html':
            '<p class="ql-align-center"><span class="ql-size-large">居中大字</span></p>'
            '<ul><li data-checked="true">做完</li><li data-checked="false">待办</li></ul>'
            '<p><img src="./assets/p.jpg"></p>'
            '<p><a href="./assets/voice.m4a">录音</a></p>',
        'TYDiaryExport-html-Phone-v1.9.0-20260401/assets/p.jpg': _jpeg,
        'TYDiaryExport-html-Phone-v1.9.0-20260401/assets/voice.m4a': _m4a,
      });

      final result = parseTianyueDiaryExport(
        JournalImportInput(filePath: dir.path, extractedPath: dir.path),
        media,
      );

      final entry = result.entries.single;
      expect(_lines(entry), ['居中大字', '做完', '待办', '[图]', '[attachment]']);
      expect(result.pendingAudioAttachmentPaths, hasLength(1));
      expect(_attributesOf(entry, '居中大字'), {'size': 'large'});
      expect(_lineAttributesFor(entry, '居中大字'), {'align': 'center'});
      expect(_lineAttributesFor(entry, '做完'), {'list': 'checked'});
      expect(_lineAttributesFor(entry, '待办'), {'list': 'unchecked'});
      expect(result.missingMediaCount, 0);
    });

    test('TXT export ZIP preserves leading whitespace and blank lines', () {
      final dir = _writeTree(temp, 'txt_export', {
        'TYDiaryExport-txt-Phone-v1.9.0-20260401/随笔/20240229083000.txt':
            '　　第一段\n\n  **原样符号**',
      });

      final result = parseTianyueDiaryExport(
        JournalImportInput(filePath: dir.path, extractedPath: dir.path),
        media,
      );

      final entry = result.entries.single;
      expect(entry.notebooks, ['随笔']);
      expect(_lines(entry), ['　　第一段', '', '  **原样符号**']);
    });

    test('rejects unrecognized ZIP and non-Tianyue JSON files', () {
      final randomDir = _writeTree(temp, 'random', {
        'readme.txt': 'hello world',
      });
      final dayOneJson = File(p.join(temp.path, '20240229083000.json'))
        ..writeAsStringSync(jsonEncode({'entries': []}));

      for (final input in [
        JournalImportInput(
          filePath: randomDir.path,
          extractedPath: randomDir.path,
        ),
        JournalImportInput(filePath: dayOneJson.path),
      ]) {
        expect(
          () => parseTianyueDiaryExport(input, media),
          throwsA(
            isA<JournalImportFormatException>().having(
              (e) => e.encrypted,
              'encrypted',
              isFalse,
            ),
          ),
        );
      }
    });

    test('does not move linked sibling diaries into media staging', () {
      final dir = _writeTree(temp, 'cross_links', {
        'TYDiaryExport-md-Phone-v1.9.0-20260401/20240229083000.md':
            '见明天：[明天](20240301090000.md) 与 ![图片](assets/p.jpg)\n',
        'TYDiaryExport-md-Phone-v1.9.0-20260401/20240301090000.md':
            '第二篇日记正文，反链：[昨天](20240229083000.md)\n',
        'TYDiaryExport-md-Phone-v1.9.0-20260401/assets/p.jpg': _jpeg,
      });

      final result = parseTianyueDiaryExport(
        JournalImportInput(filePath: dir.path, extractedPath: dir.path),
        media,
      );

      expect(result.entries, hasLength(2));
      expect(result.entries[0].contentText, contains('明天'));
      expect(result.entries[1].contentText, contains('第二篇日记正文'));
      expect(result.missingMediaCount, 0);
    });

    test('keeps user categories named Assets and lowercase assets as '
        'diaries instead of skipping them as asset folders', () {
      final dir = _writeTree(temp, 'assets_category', {
        'TYDiaryExport-md-Phone-v1.9.0-20260401/Assets/20240229083000.md':
            '大写 Assets 分类日记\n\n![](assets/pic.jpg)\n',
        'TYDiaryExport-md-Phone-v1.9.0-20260401/Assets/assets/pic.jpg': _jpeg,
        'TYDiaryExport-md-Phone-v1.9.0-20260401/assets/20240301090000.md':
            '小写 assets 分类日记\n',
      });

      final result = parseTianyueDiaryExport(
        JournalImportInput(filePath: dir.path, extractedPath: dir.path),
        media,
      );

      expect(result.entries, hasLength(2));
      final byNotebook = {
        for (final entry in result.entries) entry.notebooks.single: entry,
      };
      expect(byNotebook.keys, containsAll(['Assets', 'assets']));
      expect(_lines(byNotebook['Assets']!), ['大写 Assets 分类日记', '', '[图]']);
      expect(_lines(byNotebook['assets']!), ['小写 assets 分类日记']);
      expect(result.missingMediaCount, 0);
    });

    test('counts corrupted diaries encountered before source recognition in '
        'unwrapped JSON exports', () {
      final dir = _writeTree(temp, 'unwrapped_corrupt_first', {
        '20240228080000.json': '{not valid json',
        '20240229083000.json': [
          {'insert': '第二篇正常日记\n'},
        ],
      });

      final result = parseTianyueDiaryExport(
        JournalImportInput(filePath: dir.path, extractedPath: dir.path),
        media,
      );

      expect(result.entries.single.contentText, '第二篇正常日记');
      expect(result.skippedNotes, {JournalSkipReason.unreadable: 1});
    });

    test('handles many TextBundle entries in linear time', () {
      final files = <String, Object>{};
      for (var i = 0; i < 150; i++) {
        final hh = (i ~/ 60).toString().padLeft(2, '0');
        final mm = (i % 60).toString().padLeft(2, '0');
        final prefix =
            'TYDiaryExport-textbundle-v1.9.0/20240229$hh${mm}00.textbundle';
        files['$prefix/info.json'] = {
          'version': 2,
          'creatorIdentifier': 'com.tianyueapp.diary',
        };
        files['$prefix/text.md'] = '第 $i 篇\n';
        files['$prefix/assets/p_$i.jpg'] = _jpeg;
      }
      final dir = _writeTree(temp, 'many_bundles', files);

      final result = parseTianyueDiaryExport(
        JournalImportInput(filePath: dir.path, extractedPath: dir.path),
        media,
      );

      expect(result.entries, hasLength(150));
      expect(result.skippedNotes, isEmpty);
    });

    test('preserves legitimate categories whose names start with two dots', () {
      final dir = _writeTree(temp, 'dotdot_category', {
        'TYDiaryExport-md-Phone-v1.9.0-20260401/..旅行/20240229083000.md':
            '点点开头分类正文\n\n![](assets/p.jpg)\n',
        'TYDiaryExport-md-Phone-v1.9.0-20260401/..旅行/assets/p.jpg': _jpeg,
      });

      final result = parseTianyueDiaryExport(
        JournalImportInput(filePath: dir.path, extractedPath: dir.path),
        media,
      );

      final entry = result.entries.single;
      expect(entry.notebooks, ['..旅行']);
      expect(_lines(entry), ['点点开头分类正文', '', '[图]']);
      expect(result.missingMediaCount, 0);
    });

    test('resolves local directory assets before global fallback across many '
        'JSON diaries without duplicating global map', () {
      final files = <String, Object>{
        'TYDiaryExport-json-v1.9.0/共享/assets/shared_only.jpg': _jpeg,
      };
      for (var i = 0; i < 120; i++) {
        final hh = (i ~/ 60).toString().padLeft(2, '0');
        final mm = (i % 60).toString().padLeft(2, '0');
        final cat = i.isEven ? 'A' : 'B';
        files['TYDiaryExport-json-v1.9.0/$cat/20240229$hh${mm}00.json'] = [
          {'insert': '第 $i 篇\n'},
          {
            'insert': {'image': i == 0 ? 'shared_only.jpg' : 'img_$i.jpg'},
          },
          {'insert': '\n'},
        ];
        if (i > 0) {
          files['TYDiaryExport-json-v1.9.0/$cat/assets/img_$i.jpg'] = _jpeg;
        }
      }
      final dir = _writeTree(temp, 'many_json', files);

      final result = parseTianyueDiaryExport(
        JournalImportInput(filePath: dir.path, extractedPath: dir.path),
        media,
      );

      expect(result.entries, hasLength(120));
      expect(result.missingMediaCount, 0);
    });
  });

  group('review regressions (WAL, invalid Delta, locked diaries, audio probe)', () {
    test('replays committed encrypted SQLCipher WAL transactions and ignores '
        'uncommitted frames; rejects corrupted WAL', () {
      final work = Directory(p.join(temp.path, 'wal_work'))..createSync();
      final baseFixture = TianyueBackupFixture(work)
        ..diary(1, content: '[{"insert":"主库第一篇\\n"}]', diaryAt: _dateSec);
      baseFixture.database.close();
      final basePlain = File(baseFixture.dbPath).readAsBytesSync();

      // 继续往同一库写入第 2 篇（已提交）作为 WAL 提交快照。
      final committedDb = sqlite3.open(baseFixture.dbPath);
      committedDb.execute(
        'INSERT INTO diaries (id, title, content, plain_content, diary_at, create_at, update_at, is_deleted) '
        'VALUES (2, ?, ?, ?, ?, ?, ?, 0)',
        [
          'WAL第二篇',
          '[{"insert":"WAL 中已提交正文\\n"}]',
          'WAL 中已提交正文',
          _dateSec + 60,
          _dateSec + 60,
          _dateSec + 60,
        ],
      );
      committedDb.close();
      final committedPlain = File(baseFixture.dbPath).readAsBytesSync();

      // 再写入第 3 篇作为未提交帧（dbSize == 0），重放时不得出现。
      final uncommittedDb = sqlite3.open(baseFixture.dbPath);
      uncommittedDb.execute(
        'INSERT INTO diaries (id, title, content, plain_content, diary_at, create_at, update_at, is_deleted) '
        'VALUES (3, ?, ?, ?, ?, ?, ?, 0)',
        [
          '未提交',
          '[{"insert":"未提交不应出现\\n"}]',
          '未提交不应出现',
          _dateSec + 120,
          _dateSec + 120,
          _dateSec + 120,
        ],
      );
      uncommittedDb.close();
      final uncommittedPlain = File(baseFixture.dbPath).readAsBytesSync();

      final encrypted = encryptTianyueSqlCipherWithWal(
        basePlaintext: basePlain,
        committedPlaintext: committedPlain,
        uncommittedPlaintext: uncommittedPlain,
        passphrase: TianyueBackupFixture.defaultKey,
      );

      final walDir = _writeTree(temp, 'wal_extracted', {
        'TianYueDiary/db.sqlite': encrypted.dbBytes,
        'TianYueDiary/db.sqlite-wal': encrypted.walBytes,
        'TianYueDiary/keystore': TianyueBackupFixture.defaultKey,
      });

      final result = parseTianyueDiaryExport(
        JournalImportInput(filePath: walDir.path, extractedPath: walDir.path),
        media,
      );
      expect(result.entries.map((e) => e.sourceKey).toList(), ['1', '2']);
      expect(result.entries[1].title, 'WAL第二篇');
      expect(result.entries[1].contentText, 'WAL 中已提交正文');

      // WAL 头损坏时明确拒绝（不能静默退回只含 1 篇的旧主库快照）。
      final badWal = Uint8List.fromList(encrypted.walBytes)..[0] ^= 0xFF;
      final badWalDir = _writeTree(temp, 'wal_corrupt', {
        'TianYueDiary/db.sqlite': encrypted.dbBytes,
        'TianYueDiary/db.sqlite-wal': badWal,
        'TianYueDiary/keystore': TianyueBackupFixture.defaultKey,
      });
      expect(
        () => parseTianyueDiaryExport(
          JournalImportInput(
            filePath: badWalDir.path,
            extractedPath: badWalDir.path,
          ),
          media,
        ),
        throwsA(
          isA<JournalImportFormatException>().having(
            (e) => e.encrypted,
            'encrypted',
            isFalse,
          ),
        ),
      );
    });

    test('falls back to plain_content and preserves inline medias when Delta '
        'has invalid insert values like null or empty map', () {
      assetFile('Assets/Images/recover.jpg', _jpeg);
      backup
        ..diary(
          1,
          content: '[{"insert":null}]',
          plainContent: '从 null insert 恢复',
          diaryAt: _dateSec,
        )
        ..media(1, diaryId: 1, type: 0, application: 0, path: 'recover.jpg')
        ..diary(
          2,
          content: '[{"insert":123}]',
          plainContent: '从数字 insert 恢复',
          diaryAt: _dateSec + 10,
        )
        ..diary(
          3,
          content: '[{"insert":{}}]',
          plainContent: '从空对象 insert 恢复',
          diaryAt: _dateSec + 20,
        )
        ..diary(
          4,
          content: '[{"insert":{"image":null}}]',
          plainContent: '从空图片值恢复',
          diaryAt: _dateSec + 30,
        );

      final result = parsePlainDir();
      expect(result.entries, hasLength(4));
      expect(_lines(result.entries[0]), ['从 null insert 恢复', '[图]']);
      expect(result.entries[1].contentText, '从数字 insert 恢复');
      expect(result.entries[2].contentText, '从空对象 insert 恢复');
      expect(result.entries[3].contentText, '从空图片值恢复');
    });

    test('imports secret=1 diaries into a locked notebook hidden from Home and '
        'global search, and supports skipping locked diaries', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final appFixture = await BackupTestFixture.create();
      var appFixtureDisposed = false;
      addTearDown(() async {
        if (!appFixtureDisposed) await appFixture.dispose();
      });

      final srcDir = Directory(p.join(appFixture.temporary.path, 'ty_locked'))
        ..createSync();
      final ty = TianyueBackupFixture(srcDir)
        ..category(1, '日常')
        ..diary(
          1,
          title: '公开日记',
          content: '[{"insert":"大家都能看\\n"}]',
          categoryId: 1,
          secret: 0,
          diaryAt: _dateSec,
        )
        ..diary(
          2,
          title: '私密日记',
          content: '[{"insert":"只放上锁日记本\\n"}]',
          categoryId: 1,
          secret: 1,
          diaryAt: _dateSec + 60,
        );
      final zip = ty.pack();

      // 1. 默认 lockedNotebook 模式：上锁日记落入真实 NotebookVisibility.locked 本。
      final session = await JournalImportService.prepare(
        database: appFixture.database,
        source: JournalImportSource.tianyueDiary,
        filePath: zip.path,
        lockedNotebookName: '私密日记',
      );
      expect(session.hasLockedDiaries, isTrue);
      expect(session.lockedDiaryCount, 1);
      expect(session.preview.diaryCount, 2);

      // 切换到 skip 模式时预检立即可见跳过计数。
      final skipPreview = session.previewFor(
        JournalImportFolderMode.notebooks,
        lockedMode: JournalImportLockedMode.skip,
      );
      expect(skipPreview.diaryCount, 1);
      expect(skipPreview.skippedNotes[JournalSkipReason.encrypted], 1);

      await session.apply(
        database: appFixture.database,
        mode: BackupImportMode.merge,
      );
      await session.dispose();

      // 首页（全部日记）和全局搜索均不得露出 secret = 1 的上锁日记。
      final homeDiaries = await appFixture.database
          .watchDiaries(scope: DiaryListScope.all)
          .first;
      expect(homeDiaries.map((d) => d.diary.title).toList(), ['公开日记']);

      final searchDiaries = await appFixture.database
          .watchDiaries(scope: DiaryListScope.globalSearch)
          .first;
      expect(searchDiaries.map((d) => d.diary.title).toList(), ['公开日记']);

      // 只有在真实上锁日记本内可见。
      final notebooks = await appFixture.database.getNotebooks();
      final lockedBook = notebooks.singleWhere(
        (n) => n.notebookVisibility == NotebookVisibility.locked,
      );
      expect(lockedBook.name, '私密日记');
      final lockedEntries = await appFixture.database
          .watchDiaries(
            scope: DiaryNotebookScope(notebookId: lockedBook.notebookId),
          )
          .first;
      expect(lockedEntries.map((d) => d.diary.title).toList(), ['私密日记']);

      // 2. 用户若手动把那本上锁本改成了普通本，再次导入新的上锁日记不得
      // 复用该普通本，而应新建一本真正上锁的本子。
      await appFixture.database.updateNotebook(
        lockedBook.notebookId,
        visibility: NotebookVisibility.normal,
      );
      final srcDir2 = Directory(
        p.join(appFixture.temporary.path, 'ty_locked_2'),
      )..createSync();
      final ty2 = TianyueBackupFixture(srcDir2)
        ..diary(
          99,
          title: '新的私密日记',
          content: '[{"insert":"仍须受锁保护\\n"}]',
          secret: 1,
          diaryAt: _dateSec + 120,
        );
      final zip2 = ty2.pack(name: 'second.zip');
      final session2 = await JournalImportService.prepare(
        database: appFixture.database,
        source: JournalImportSource.tianyueDiary,
        filePath: zip2.path,
        lockedNotebookName: '私密日记',
      );
      await session2.apply(
        database: appFixture.database,
        mode: BackupImportMode.merge,
      );
      await session2.dispose();
      final homeAfter = await appFixture.database
          .watchDiaries(scope: DiaryListScope.all)
          .first;
      expect(homeAfter.any((d) => d.diary.title == '新的私密日记'), isFalse);

      // 3. skip 模式应用到新库：完全不导入上锁日记。
      final preservedZip = File(p.join(temp.path, 'locked_copy.zip'));
      zip.copySync(preservedZip.path);
      await appFixture.dispose();
      appFixtureDisposed = true;
      final appFixture2 = await BackupTestFixture.create();
      addTearDown(appFixture2.dispose);
      final skipSession = await JournalImportService.prepare(
        database: appFixture2.database,
        source: JournalImportSource.tianyueDiary,
        filePath: preservedZip.path,
        lockedMode: JournalImportLockedMode.skip,
      );
      final skipRes = await skipSession.apply(
        database: appFixture2.database,
        mode: BackupImportMode.merge,
      );
      await skipSession.dispose();
      expect(skipRes.addedDiaries, 1);
      final allRows = await appFixture2.database
          .select(appFixture2.database.diaries)
          .get();
      expect(allRows.map((d) => d.title).toList(), ['公开日记']);
    });

    test(
      'probes audio duration for file exports: promotes valid duration to '
      'diary_recordings audio block and keeps unprobed audio as attachment',
      () async {
        TestWidgetsFlutterBinding.ensureInitialized();
        final appFixture = await BackupTestFixture.create();
        addTearDown(appFixture.dispose);

        // 打一个含 .m4a 链接的 Markdown 导出 ZIP。
        final archive = Archive();
        void add(String path, List<int> bytes) =>
            archive.addFile(ArchiveFile(path, bytes.length, bytes));
        add(
          'TYDiaryExport-md-v1.9.0/20240229083000.md',
          utf8.encode(
            '两条语音\n\n[good.m4a](assets/good.m4a)\n\n[broken.m4a](assets/broken.m4a)\n',
          ),
        );
        add('TYDiaryExport-md-v1.9.0/assets/good.m4a', _m4a);
        add('TYDiaryExport-md-v1.9.0/assets/broken.m4a', _m4a);
        final zipFile = File(p.join(appFixture.temporary.path, 'audio_md.zip'))
          ..writeAsBytesSync(ZipEncoder().encode(archive));

        final session = await JournalImportService.prepare(
          database: appFixture.database,
          source: JournalImportSource.tianyueDiary,
          filePath: zipFile.path,
          audioDurationProbe: (path) async => p.basename(path) == 'good.m4a'
              ? const Duration(milliseconds: 9200)
              : null,
        );
        await session.apply(
          database: appFixture.database,
          mode: BackupImportMode.merge,
        );
        await session.dispose();

        final row = await appFixture.database
            .select(appFixture.database.diaries)
            .getSingle();
        final embeds = [
          for (final op in diaryContentQuillOps(row.content))
            if (op['insert'] is Map)
              Map<String, Object?>.from(op['insert'] as Map),
        ];
        expect(embeds, hasLength(2));

        // good.m4a 升级为录音块且位于 diary_recordings/，带真实时长。
        final audio = DiaryAudioAttachment.tryDecode(
          embeds[0][diaryAudioEmbedType],
        )!;
        expect(audio.duration, const Duration(milliseconds: 9200));
        expect(
          p.isWithin(
            p.join(appFixture.documents.path, 'diary_recordings'),
            audio.path,
          ),
          isTrue,
        );
        expect(File(audio.path).readAsBytesSync(), _m4a);

        // broken.m4a 探测不到时长，保留在 diary_attachments/ 作为普通附件。
        final attachment = DiaryFileAttachment.tryDecode(
          embeds[1][diaryAttachmentEmbedType],
        )!;
        expect(
          p.isWithin(
            p.join(appFixture.documents.path, 'diary_attachments'),
            attachment.path,
          ),
          isTrue,
        );
        expect(File(attachment.path).readAsBytesSync(), _m4a);
      },
    );

    test(
      'rechecks locked notebook visibility inside the merge transaction and '
      'exposes the actual reused locked notebook name during preview',
      () async {
        TestWidgetsFlutterBinding.ensureInitialized();
        final appFixture = await BackupTestFixture.create();
        addTearDown(appFixture.dispose);

        // 首次导入建立确定性 ID 的上锁本，随后用户重命名为“心事抽屉”。
        final firstDir = Directory(p.join(appFixture.temporary.path, 'ty_r1'))
          ..createSync();
        final firstZip =
            (TianyueBackupFixture(firstDir)..diary(
                  1,
                  title: '初版私密',
                  content: '[{"insert":"初版\\n"}]',
                  secret: 1,
                  diaryAt: _dateSec,
                ))
                .pack(name: 'first.zip');
        final s1 = await JournalImportService.prepare(
          database: appFixture.database,
          source: JournalImportSource.tianyueDiary,
          filePath: firstZip.path,
          lockedNotebookName: '私密日记',
        );
        await s1.apply(
          database: appFixture.database,
          mode: BackupImportMode.merge,
        );
        await s1.dispose();
        final firstBook = (await appFixture.database.getNotebooks()).single;
        await appFixture.database.updateNotebook(
          firstBook.notebookId,
          name: '心事抽屉',
        );

        // 第二次预检（模拟切换界面语言传入新默认名），应暴露实际复用的“心事抽屉”。
        final secondDir = Directory(p.join(appFixture.temporary.path, 'ty_r2'))
          ..createSync();
        final secondZip =
            (TianyueBackupFixture(secondDir)..diary(
                  2,
                  title: '同步竞态私密',
                  content: '[{"insert":"不能露出首页\\n"}]',
                  secret: 1,
                  diaryAt: _dateSec + 60,
                ))
                .pack(name: 'second.zip');
        final s2 = await JournalImportService.prepare(
          database: appFixture.database,
          source: JournalImportSource.tianyueDiary,
          filePath: secondZip.path,
          lockedNotebookName: 'Locked diaries',
        );
        expect(s2.resolvedLockedNotebookName, '心事抽屉');

        // 模拟预检后、确认前局域网同步把原上锁本改成了普通本。
        await appFixture.database.updateNotebook(
          firstBook.notebookId,
          visibility: NotebookVisibility.normal,
        );

        await s2.apply(
          database: appFixture.database,
          mode: BackupImportMode.merge,
        );
        await s2.dispose();

        // 新导入的私密日记不得出现在首页和全局搜索，而应落入事务内新建的上锁本。
        final homeTitles =
            (await appFixture.database
                    .watchDiaries(scope: DiaryListScope.all)
                    .first)
                .map((d) => d.diary.title)
                .toList();
        final searchTitles =
            (await appFixture.database
                    .watchDiaries(scope: DiaryListScope.globalSearch)
                    .first)
                .map((d) => d.diary.title)
                .toList();
        expect(homeTitles, isNot(contains('同步竞态私密')));
        expect(searchTitles, isNot(contains('同步竞态私密')));

        final allBooks = await appFixture.database.getNotebooks();
        final lockedBooks = allBooks
            .where((n) => n.notebookVisibility == NotebookVisibility.locked)
            .toList();
        expect(lockedBooks, hasLength(1));
        final lockedEntries = await appFixture.database
            .watchDiaries(
              scope: DiaryNotebookScope(
                notebookId: lockedBooks.single.notebookId,
              ),
            )
            .first;
        expect(lockedEntries.map((d) => d.diary.title).toList(), ['同步竞态私密']);
      },
    );

    test('probes database audio even when source medias.duration is positive: '
        'corrupt or unsupported audio stays an attachment', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final appFixture = await BackupTestFixture.create();
      addTearDown(appFixture.dispose);

      final dir = Directory(p.join(appFixture.temporary.path, 'ty_db_audio'))
        ..createSync();
      final fixture = TianyueBackupFixture(dir)
        ..diary(
          1,
          title: '数据库双音频',
          content: jsonEncode([
            {
              'insert': {'audio': 'playable.m4a'},
            },
            {'insert': '\n'},
            {
              'insert': {'audio': 'corrupt.m4a'},
            },
            {'insert': '\n'},
          ]),
          diaryAt: _dateSec,
        )
        // 两条在源库都记录了正时长 12500ms，但最终块类型必须以本机探测为准。
        ..media(
          1,
          diaryId: 1,
          type: 2,
          application: 0,
          path: 'playable.m4a',
          duration: 12500,
        )
        ..media(
          2,
          diaryId: 1,
          type: 2,
          application: 0,
          path: 'corrupt.m4a',
          duration: 12500,
        )
        ..asset('Assets/Audios/playable.m4a', _m4a)
        ..asset('Assets/Audios/corrupt.m4a', _m4a);
      final zip = fixture.pack();

      final session = await JournalImportService.prepare(
        database: appFixture.database,
        source: JournalImportSource.tianyueDiary,
        filePath: zip.path,
        audioDurationProbe: (path) async => p.basename(path) == 'playable.m4a'
            ? const Duration(milliseconds: 8400)
            : null,
      );
      await session.apply(
        database: appFixture.database,
        mode: BackupImportMode.merge,
      );
      await session.dispose();

      final row = await appFixture.database
          .select(appFixture.database.diaries)
          .getSingle();
      final embeds = [
        for (final op in diaryContentQuillOps(row.content))
          if (op['insert'] is Map)
            Map<String, Object?>.from(op['insert'] as Map),
      ];
      expect(embeds, hasLength(2));

      final audio = DiaryAudioAttachment.tryDecode(
        embeds[0][diaryAudioEmbedType],
      )!;
      expect(audio.duration, const Duration(milliseconds: 8400));
      expect(
        p.isWithin(
          p.join(appFixture.documents.path, 'diary_recordings'),
          audio.path,
        ),
        isTrue,
      );

      // corrupt.m4a 即使源库记了 12500ms，本机探测失败仍保留在 diary_attachments/。
      final attachment = DiaryFileAttachment.tryDecode(
        embeds[1][diaryAttachmentEmbedType],
      )!;
      expect(
        p.isWithin(
          p.join(appFixture.documents.path, 'diary_attachments'),
          attachment.path,
        ),
        isTrue,
      );
    });
  });

  group('unit helpers', () {
    test('maps all 8 built-in moods accurately', () {
      expect(
        [for (var i = 0; i <= 7; i++) TianyueFeel(feelType: i).moodLevel],
        [3, 4, 5, 5, 2, 2, 1, 1],
      );
      expect(const TianyueFeel(feelType: 8).moodLevel, isNull);
      expect(const TianyueFeel().moodLevel, isNull);
      expect(const TianyueFeel(feelType: 0).displayName, '平常');
      expect(const TianyueFeel(feelType: 7).displayName, '愤怒');
      expect(const TianyueFeel(feelType: 0, title: '平静').displayName, '平静');
    });

    test('formats weather and temperature variants cleanly', () {
      expect(
        const TianyueWeather(
          weatherType: 0,
          weatherText: '多云转晴',
          temperature: '26.5',
        ).format(),
        '多云转晴 27℃',
      );
      expect(
        const TianyueWeather(weatherType: 5, temperature: '-3℃').format(),
        '雪 -3℃',
      );
      expect(const TianyueWeather(temperature: '18').format(), '18℃');
      expect(const TianyueWeather().format(), isNull);
    });

    test('converts China GCJ-02 coordinates and leaves abroad untouched', () {
      final converted = gcj02ToWgs84(31.2304, 121.4737);
      expect((converted.latitude - 31.2304).abs(), greaterThan(1e-4));
      expect((converted.longitude - 121.4737).abs(), greaterThan(1e-4));

      // 海外（伦敦）不做偏移。
      final abroad = gcj02ToWgs84(51.5074, -0.1278);
      expect(abroad.latitude, 51.5074);
      expect(abroad.longitude, -0.1278);
    });

    test('parses timestamps across seconds, millis, micros and ISO-8601', () {
      final expected = DateTime(2024, 2, 29, 8, 30);
      expect(tianyueTime(_dateSec), expected);
      expect(tianyueTime(_dateSec * 1000), expected);
      expect(tianyueTime(_dateSec * 1000000), expected);
      expect(tianyueTime('2024-02-29 08:30:00'), expected);
      expect(tianyueTime(0), isNull);
      expect(tianyueTime(-1), isNull);
    });

    test('parses Tianyue export filename timestamps', () {
      expect(
        parseTianyueFileNameDate('20240229083015'),
        DateTime(2024, 2, 29, 8, 30, 15),
      );
      expect(
        parseTianyueFileNameDate('20240229083015_1'),
        DateTime(2024, 2, 29, 8, 30, 15),
      );
      expect(parseTianyueFileNameDate('20240230083015'), isNull);
      expect(parseTianyueFileNameDate('notes'), isNull);
    });

    test('detects plaintext SQLite vs page-aligned SQLCipher files', () {
      final plainFile = File(p.join(temp.path, 'plain.sqlite'))
        ..writeAsBytesSync(
          Uint8List(1024)..setRange(0, 16, 'SQLite format 3\x00'.codeUnits),
        );
      final encFile = File(p.join(temp.path, 'enc.sqlite'))
        ..writeAsBytesSync(Uint8List.fromList(List.filled(4096, 0x7E)));
      final tinyFile = File(p.join(temp.path, 'tiny.bin'))
        ..writeAsBytesSync(Uint8List(8));

      expect(isPlainSqliteFile(plainFile), isTrue);
      expect(looksLikeSqlCipherFile(plainFile), isFalse);
      expect(isPlainSqliteFile(encFile), isFalse);
      expect(looksLikeSqlCipherFile(encFile), isTrue);
      expect(isPlainSqliteFile(tinyFile), isFalse);
      expect(looksLikeSqlCipherFile(tinyFile), isFalse);
    });

    test('normalizes URL-encoded media keys and drops invalid Quill docs', () {
      expect(
        tianyueMediaKey('assets/2024%20%E7%85%A7%E7%89%87.JPG?v=1'),
        '2024 照片.jpg',
      );
      expect(decodeTianyueQuillOps(''), isNull);
      expect(decodeTianyueQuillOps('{"entries":[]}'), isNull);
      expect(decodeTianyueQuillOps('[{"retain": 3}]'), isNull);
      expect(
        decodeTianyueQuillOps(
          '[{"insert":"ok"},{"retain":1},{"insert":"\\n"}]',
        ),
        [
          {'insert': 'ok'},
          {'insert': '\n'},
        ],
      );
    });
  });
}
