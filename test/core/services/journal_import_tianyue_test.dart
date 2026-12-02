import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/database/audio_embed_codec.dart';
import 'package:node_diary/core/database/file_embed_codec.dart';
import 'package:node_diary/core/services/backup_import_models.dart';
import 'package:node_diary/core/services/journal_import_media.dart';
import 'package:node_diary/core/services/journal_import_models.dart';
import 'package:node_diary/core/services/journal_import_payload.dart';
import 'package:node_diary/core/services/journal_import_service.dart';
import 'package:node_diary/core/services/journal_import_support.dart';
import 'package:node_diary/core/services/journal_import_tianyue.dart';
import 'package:node_diary/core/services/journal_import_tianyue_body.dart';
import 'package:node_diary/core/services/journal_import_tianyue_db.dart';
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
        expect(result.entries.map((e) => e.contentText).toList(), [
          '保留',
          '曾是模板',
        ]);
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
      expect(entry.title, '标题');
      expect(entry.notebooks, ['游记']);
      // 同步解析阶段未知时长的 .m4a 先暂存为普通附件，待主 isolate 经
      // probeAudioDuration 读出正时长后再升为录音块。
      expect(_lines(entry), ['正文', '', '[图]', '', '[视频]', '', '[attachment]']);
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
      expect(result.entries, hasLength(2));
      expect(result.entries[0].sourceKey, endsWith(':1'));
      expect(result.entries[1].sourceKey, endsWith(':2'));
      expect(
        result.entries[0].sourceKey,
        isNot(contains(TianyueBackupFixture.defaultKey)),
      );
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

  group('round 3 review regressions', () {
    test('distinguishes same id=1 across independent databases while keeping '
        're-imports of the same database stable', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final appFixture = await BackupTestFixture.create();
      addTearDown(appFixture.dispose);

      // 1. 两个独立加密备份（不同 keystore，甚至同一 diary_at 与 id = 1）。
      const keyA = '11111111-1111-1111-1111-111111111111';
      const keyB = '22222222-2222-2222-2222-222222222222';
      final workA1 = Directory(p.join(temp.path, 'db_a_v1'))..createSync();
      final zipA1 =
          (TianyueBackupFixture(workA1)..diary(
                1,
                title: '库A初稿',
                content: '[{"insert":"来自库A初稿\\n"}]',
                diaryAt: _dateSec,
              ))
              .pack(name: 'db_a_v1.zip', key: keyA);

      final workB = Directory(p.join(temp.path, 'db_b'))..createSync();
      final zipB =
          (TianyueBackupFixture(workB)..diary(
                1,
                title: '库B独立日记',
                content: '[{"insert":"来自库B的同号日记\\n"}]',
                diaryAt: _dateSec,
              ))
              .pack(name: 'db_b.zip', key: keyB);

      // 先导入库 A。
      final sA1 = await JournalImportService.prepare(
        database: appFixture.database,
        source: JournalImportSource.tianyueDiary,
        filePath: zipA1.path,
      );
      try {
        expect(sA1.preview.diaryCount, 1);
        expect(sA1.preview.existingDiaryCount, 0);
        await sA1.apply(
          database: appFixture.database,
          mode: BackupImportMode.merge,
        );
      } finally {
        await sA1.dispose();
      }

      // 再导入库 B：即使 id=1 且时间相同，也不能误判为已导入或用合并覆盖替换库 A。
      final sB = await JournalImportService.prepare(
        database: appFixture.database,
        source: JournalImportSource.tianyueDiary,
        filePath: zipB.path,
      );
      try {
        expect(sB.preview.diaryCount, 1);
        expect(sB.preview.existingDiaryCount, 0);
        await sB.apply(
          database: appFixture.database,
          mode: BackupImportMode.mergeOverwrite,
        );
      } finally {
        await sB.dispose();
      }

      var stored = await appFixture.database
          .watchDiaries(scope: DiaryListScope.all)
          .first;
      expect(stored.map((d) => d.diary.title).toSet(), {'库A初稿', '库B独立日记'});
      // 元数据中绝不泄露明文 keystore 密钥。
      for (final item in stored) {
        expect(item.diary.metadata, isNot(contains(keyA)));
        expect(item.diary.metadata, isNot(contains(keyB)));
      }

      // 2. 同密码但 SQLCipher 16B 随机 salt 不同的独立加密库也互不碰撞。
      final workSameKey = Directory(p.join(temp.path, 'db_same_key'))
        ..createSync();
      final zipSameKey =
          (TianyueBackupFixture(workSameKey)..diary(
                1,
                title: '同密钥不同盐',
                content: '[{"insert":"另一台库的日记\\n"}]',
                diaryAt: _dateSec,
              ))
              .pack(
                name: 'db_same_key.zip',
                key: keyA,
                salt: List<int>.generate(16, (i) => (0x55 + i * 3) & 0xFF),
              );
      final sSameKey = await JournalImportService.prepare(
        database: appFixture.database,
        source: JournalImportSource.tianyueDiary,
        filePath: zipSameKey.path,
      );
      try {
        expect(sSameKey.preview.existingDiaryCount, 0);
        await sSameKey.apply(
          database: appFixture.database,
          mode: BackupImportMode.mergeOverwrite,
        );
      } finally {
        await sSameKey.dispose();
      }
      stored = await appFixture.database
          .watchDiaries(scope: DiaryListScope.all)
          .first;
      expect(stored.map((d) => d.diary.title).toSet(), {
        '库A初稿',
        '库B独立日记',
        '同密钥不同盐',
      });

      // 3. 同一来源库 A 演进（修改 id=1 正文与标题、新增 id=2）再导入：
      //    id=1 稳定识别为已存在，合并覆盖精确更新库 A 而保留库 B 与同密钥不同盐库。
      final workA2 = Directory(p.join(temp.path, 'db_a_v2'))..createSync();
      final zipA2 =
          (TianyueBackupFixture(workA2)
                ..diary(
                  1,
                  title: '库A修订版',
                  content: '[{"insert":"库A更新后的正文\\n"}]',
                  diaryAt: _dateSec,
                  updateAt: _dateSec + 3600,
                )
                ..diary(
                  2,
                  title: '库A第二篇',
                  content: '[{"insert":"新增日记\\n"}]',
                  diaryAt: _dateSec + 7200,
                ))
              .pack(name: 'db_a_v2.zip', key: keyA);

      final sA2 = await JournalImportService.prepare(
        database: appFixture.database,
        source: JournalImportSource.tianyueDiary,
        filePath: zipA2.path,
      );
      try {
        expect(sA2.preview.diaryCount, 2);
        expect(sA2.preview.existingDiaryCount, 1);
        await sA2.apply(
          database: appFixture.database,
          mode: BackupImportMode.mergeOverwrite,
        );
      } finally {
        await sA2.dispose();
      }

      stored = await appFixture.database
          .watchDiaries(scope: DiaryListScope.all)
          .first;
      expect(stored.map((d) => d.diary.title).toSet(), {
        '库A修订版',
        '库A第二篇',
        '库B独立日记',
        '同密钥不同盐',
      });

      // 4. 两个独立未加密单库：带不同 CRDT node_id 时即使同 id=1 同时间戳也区分；
      //    无 node_id 时结合不可变 create_at 区分，且编辑正文再导入保持稳定。
      File makeNodeDb(String name, String nodeId, String title) {
        final path = p.join(temp.path, name);
        final db = sqlite3.open(path);
        db
          ..execute(
            'CREATE TABLE feels (id INTEGER PRIMARY KEY, feel_type INTEGER, '
            'node_id TEXT)',
          )
          ..execute('INSERT INTO feels VALUES (1, 0, ?)', [nodeId])
          ..execute(
            'CREATE TABLE diaries (id INTEGER PRIMARY KEY, title TEXT, '
            'content TEXT, diary_at INTEGER, create_at INTEGER, update_at INTEGER)',
          )
          ..execute('INSERT INTO diaries VALUES (1, ?, ?, ?, ?, ?)', [
            title,
            '[{"insert":"$title\\n"}]',
            _dateSec,
            _dateSec,
            _dateSec,
          ])
          ..close();
        return File(path);
      }

      final nodeDb1 = makeNodeDb('node1.sqlite', 'device-uuid-1', '节点1初版');
      final nodeDb2 = makeNodeDb('node2.sqlite', 'device-uuid-2', '节点2日记');
      final nodeDb1Updated = makeNodeDb(
        'node1_v2.sqlite',
        'device-uuid-1',
        '节点1修订',
      );

      final parsedNode1 = parseTianyueDiaryExport(
        JournalImportInput(filePath: nodeDb1.path),
        media,
      );
      final parsedNode2 = parseTianyueDiaryExport(
        JournalImportInput(filePath: nodeDb2.path),
        media,
      );
      final parsedNode1Updated = parseTianyueDiaryExport(
        JournalImportInput(filePath: nodeDb1Updated.path),
        media,
      );
      expect(
        parsedNode1.entries.single.sourceKey,
        isNot(parsedNode2.entries.single.sourceKey),
      );
      expect(
        parsedNode1.entries.single.sourceKey,
        parsedNode1Updated.entries.single.sourceKey,
      );

      // 无 keystore / 无 node_id 的独立未加密库：按 create_at 区分，编辑正文稳定。
      File makeBarePlainDb(String name, int createAt, String title) {
        final path = p.join(temp.path, name);
        final db = sqlite3.open(path);
        db
          ..execute(
            'CREATE TABLE diaries (id INTEGER PRIMARY KEY, title TEXT, '
            'content TEXT, diary_at INTEGER, create_at INTEGER, update_at INTEGER)',
          )
          ..execute('INSERT INTO diaries VALUES (1, ?, ?, ?, ?, ?)', [
            title,
            '[{"insert":"$title\\n"}]',
            createAt,
            createAt,
            createAt + 60,
          ])
          ..close();
        return File(path);
      }

      final bare1 = makeBarePlainDb('bare1.sqlite', _dateSec, '裸库1初版');
      final bare1Edit = makeBarePlainDb('bare1_v2.sqlite', _dateSec, '裸库1改版');
      final bare2 = makeBarePlainDb('bare2.sqlite', _dateSec + 99, '裸库2日记');

      final pBare1 = parseTianyueDiaryExport(
        JournalImportInput(filePath: bare1.path),
        media,
      );
      final pBare1Edit = parseTianyueDiaryExport(
        JournalImportInput(filePath: bare1Edit.path),
        media,
      );
      final pBare2 = parseTianyueDiaryExport(
        JournalImportInput(filePath: bare2.path),
        media,
      );
      expect(
        pBare1.entries.single.sourceKey,
        pBare1Edit.entries.single.sourceKey,
      );
      expect(
        pBare1.entries.single.sourceKey,
        isNot(pBare2.entries.single.sourceKey),
      );
    });

    test(
      'ignores assets/db.sqlite inside Markdown, JSON and TextBundle exports '
      'instead of mistaking it for a database backup',
      () {
        // 1. Markdown 导出附带非 SQLite 内容的 assets/db.sqlite。
        final mdDir = _writeTree(temp, 'md_with_db_asset', {
          'TYDiaryExport-md-Pixel-v1.9.0-20260401/20240229083000.md':
              '附带同名数据库文件\n\n[备份文件](assets/db.sqlite)',
          'TYDiaryExport-md-Pixel-v1.9.0-20260401/assets/db.sqlite': utf8
              .encode('not-a-sqlite-file'),
        });
        final mdResult = parseTianyueDiaryExport(
          JournalImportInput(filePath: mdDir.path, extractedPath: mdDir.path),
          media,
        );
        expect(mdResult.entries, hasLength(1));
        expect(mdResult.missingMediaCount, 0);
        expect(_lines(mdResult.entries.single), [
          '附带同名数据库文件',
          '',
          '[attachment]',
        ]);

        // 2. JSON 导出附带 assets/db.sqlite。
        final jsonDir = _writeTree(temp, 'json_with_db_asset', {
          '20240229090000.json': jsonEncode([
            {'insert': 'JSON正文\n'},
            {
              'insert': {'other': 'db.sqlite'},
            },
            {'insert': '\n'},
          ]),
          'assets/db.sqlite': utf8.encode('dummy-attachment-bytes'),
        });
        final jsonResult = parseTianyueDiaryExport(
          JournalImportInput(
            filePath: jsonDir.path,
            extractedPath: jsonDir.path,
          ),
          media,
        );
        expect(jsonResult.entries, hasLength(1));
        expect(jsonResult.missingMediaCount, 0);
        expect(_lines(jsonResult.entries.single), ['JSON正文', '[attachment]']);

        // 3. TextBundle 导出附带 *.textbundle/assets/db.sqlite。
        final tbDir = _writeTree(temp, 'tb_with_db_asset', {
          '20240229100000.textbundle/info.json': {
            'version': 2,
            'type': 'net.daringfireball.markdown',
            'creatorIdentifier': 'com.tianyueapp.diary',
          },
          '20240229100000.textbundle/text.md':
              'TextBundle正文\n\n[db](assets/db.sqlite)',
          '20240229100000.textbundle/assets/db.sqlite': utf8.encode('tb-db'),
        });
        final tbResult = parseTianyueDiaryExport(
          JournalImportInput(filePath: tbDir.path, extractedPath: tbDir.path),
          media,
        );
        expect(tbResult.entries, hasLength(1));
        expect(tbResult.missingMediaCount, 0);
        expect(_lines(tbResult.entries.single), [
          'TextBundle正文',
          '',
          '[attachment]',
        ]);

        // 4. 数据库备份自身同时在 Assets/Others/ 下带了另一个 db.sqlite 附件时，
        //    仍准确打开主库，不误选附件目录里的 db.sqlite。
        final dbWork = Directory(p.join(temp.path, 'db_with_db_asset'))
          ..createSync();
        final dbZip =
            (TianyueBackupFixture(dbWork)
                  ..diary(
                    1,
                    title: '含同名附件的数据库备份',
                    content: '[{"insert":"主库正文\\n"}]',
                    diaryAt: _dateSec,
                  )
                  ..asset('Assets/Others/db.sqlite', utf8.encode('not-main')))
                .pack(name: 'db_with_db_asset.zip');
        final dbExtracted = _extractZip(temp, 'db_with_db_asset_ext', dbZip);
        final dbResult = parseTianyueDiaryExport(
          JournalImportInput(
            filePath: dbZip.path,
            extractedPath: dbExtracted.path,
          ),
          media,
        );
        expect(dbResult.entries.single.title, '含同名附件的数据库备份');
      },
    );

    test(
      'keeps unlocked category with the same name out of the dedicated locked '
      'import notebook end-to-end',
      () async {
        TestWidgetsFlutterBinding.ensureInitialized();
        final appFixture = await BackupTestFixture.create();
        addTearDown(appFixture.dispose);

        // 第一次导入：创建专用的「私密日记」上锁本并放入上锁日记。
        final work1 = Directory(p.join(temp.path, 'locked_first'))
          ..createSync();
        final zip1 =
            (TianyueBackupFixture(work1)..diary(
                  1,
                  title: '真正的上锁日记',
                  content: '[{"insert":"上锁正文\\n"}]',
                  diaryAt: _dateSec,
                  secret: 1,
                ))
                .pack(
                  name: 'locked_first.zip',
                  key: '33333333-3333-3333-3333-333333333333',
                );
        final session1 = await JournalImportService.prepare(
          database: appFixture.database,
          source: JournalImportSource.tianyueDiary,
          filePath: zip1.path,
          lockedMode: JournalImportLockedMode.lockedNotebook,
          lockedNotebookName: '私密日记',
        );
        try {
          await session1.apply(
            database: appFixture.database,
            mode: BackupImportMode.merge,
          );
        } finally {
          await session1.dispose();
        }

        // 第二次导入：存在与上锁本同名的普通分类「私密日记」，内含未上锁日记。
        final work2 = Directory(p.join(temp.path, 'normal_same_name'))
          ..createSync();
        final zip2 =
            (TianyueBackupFixture(work2)
                  ..category(1, '私密日记')
                  ..diary(
                    1,
                    title: '同名普通分类里的公开日记',
                    content: '[{"insert":"应出现在首页和全局搜索\\n"}]',
                    categoryId: 1,
                    diaryAt: _dateSec + 3600,
                    secret: 0,
                  ))
                .pack(
                  name: 'normal_same_name.zip',
                  key: '44444444-4444-4444-4444-444444444444',
                );
        final session2 = await JournalImportService.prepare(
          database: appFixture.database,
          source: JournalImportSource.tianyueDiary,
          filePath: zip2.path,
        );
        try {
          await session2.apply(
            database: appFixture.database,
            mode: BackupImportMode.merge,
          );
        } finally {
          await session2.dispose();
        }

        final notebooks = await appFixture.database.getNotebooks();
        final sameNamed = notebooks.where((n) => n.name == '私密日记').toList();
        expect(sameNamed, hasLength(2));
        expect(sameNamed.map((n) => n.notebookVisibility).toSet(), {
          NotebookVisibility.locked,
          NotebookVisibility.normal,
        });

        // 普通日记必须正常出现在首页与全局搜索，上锁日记仍保持隔离。
        final homeDiaries = await appFixture.database
            .watchDiaries(scope: DiaryListScope.all)
            .first;
        expect(homeDiaries.map((d) => d.diary.title).toList(), [
          '同名普通分类里的公开日记',
        ]);
        final searchDiaries = await appFixture.database
            .watchDiaries(scope: DiaryListScope.globalSearch)
            .first;
        expect(searchDiaries.map((d) => d.diary.title).toList(), [
          '同名普通分类里的公开日记',
        ]);
      },
    );

    test(
      'probes data:audio URIs in Quill, HTML, Markdown and single JSON before '
      'promoting to audio blocks, keeping unprobed audio as attachments',
      () async {
        TestWidgetsFlutterBinding.ensureInitialized();
        final appFixture = await BackupTestFixture.create();
        addTearDown(appFixture.dispose);

        final playableDataUri = 'data:audio/mp4;base64,${base64.encode(_m4a)}';
        final brokenDataUri =
            'data:audio/mpeg;base64,${base64.encode(utf8.encode('corrupt-audio'))}';

        // 1. 数据库 Quill 嵌入里的 data:audio/*。
        final dbWork = Directory(p.join(temp.path, 'data_audio_db'))
          ..createSync();
        final dbZip =
            (TianyueBackupFixture(dbWork)..diary(
                  1,
                  title: 'Quill内联音频',
                  content: jsonEncode([
                    {'insert': '可播与坏音频\n'},
                    {
                      'insert': {'audio': playableDataUri},
                    },
                    {'insert': '\n'},
                    {
                      'insert': {'audio': brokenDataUri},
                    },
                    {'insert': '\n'},
                  ]),
                  diaryAt: _dateSec,
                ))
                .pack(
                  name: 'data_audio_db.zip',
                  key: '55555555-5555-5555-5555-555555555555',
                );

        final dbSession = await JournalImportService.prepare(
          database: appFixture.database,
          source: JournalImportSource.tianyueDiary,
          filePath: dbZip.path,
          audioDurationProbe: (path) async =>
              path.endsWith('.m4a') ? const Duration(seconds: 7) : null,
        );
        try {
          final embeds = [
            for (final op in diaryContentQuillOps(
              dbSession
                  .payloadFor(JournalImportFolderMode.notebooks)
                  .diaries
                  .single
                  .content,
            ))
              if (op['insert'] is Map)
                Map<String, Object?>.from(op['insert'] as Map),
          ];
          expect(embeds, hasLength(2));
          final audioEmbed = DiaryAudioAttachment.tryDecode(embeds[0]['audio']);
          expect(audioEmbed, isNotNull);
          expect(audioEmbed!.duration, const Duration(seconds: 7));
          expect(audioEmbed.path, contains('diary_recordings'));
          final fallbackAttachment = DiaryFileAttachment.tryDecode(
            embeds[1]['attachment'],
          );
          expect(fallbackAttachment, isNotNull);
          expect(fallbackAttachment!.path, contains('diary_attachments'));
        } finally {
          await dbSession.dispose();
        }

        // 2. HTML 导出里的 <audio src="data:audio/...">。
        final htmlArchive = Archive();
        final htmlBytes = utf8.encode(
          '<p>HTML内联音频</p>'
          '<audio src="$playableDataUri"></audio>'
          '<audio><source src="$brokenDataUri"></audio>',
        );
        htmlArchive.addFile(
          ArchiveFile(
            'TYDiaryExport-html-v1.9.0/20240229110000.html',
            htmlBytes.length,
            htmlBytes,
          ),
        );
        final htmlZip = File(p.join(temp.path, 'data_audio_html.zip'))
          ..writeAsBytesSync(ZipEncoder().encode(htmlArchive));

        final htmlSession = await JournalImportService.prepare(
          database: appFixture.database,
          source: JournalImportSource.tianyueDiary,
          filePath: htmlZip.path,
          audioDurationProbe: (path) async =>
              path.endsWith('.m4a') ? const Duration(seconds: 4) : null,
        );
        try {
          final embeds = [
            for (final op in diaryContentQuillOps(
              htmlSession
                  .payloadFor(JournalImportFolderMode.notebooks)
                  .diaries
                  .single
                  .content,
            ))
              if (op['insert'] is Map)
                Map<String, Object?>.from(op['insert'] as Map),
          ];
          expect(embeds, hasLength(2));
          final audioEmbed = DiaryAudioAttachment.tryDecode(embeds[0]['audio']);
          expect(audioEmbed, isNotNull);
          expect(audioEmbed!.duration, const Duration(seconds: 4));
          expect(audioEmbed.path, contains('diary_recordings'));
          final attachment = DiaryFileAttachment.tryDecode(
            embeds[1]['attachment'],
          );
          expect(attachment, isNotNull);
          expect(attachment!.path, contains('diary_attachments'));
        } finally {
          await htmlSession.dispose();
        }

        // 3. 单 JSON 文件导出中的 data:audio/* 同样登记待探测路径。
        final singleJson = File(p.join(temp.path, '20240229120000.json'))
          ..writeAsStringSync(
            jsonEncode([
              {'insert': '单文件内联音频\n'},
              {
                'insert': {'audio': playableDataUri},
              },
              {'insert': '\n'},
            ]),
          );
        final singleParsed = parseTianyueDiaryExport(
          JournalImportInput(filePath: singleJson.path),
          media,
        );
        expect(singleParsed.pendingAudioAttachmentPaths, hasLength(1));
        expect(_lines(singleParsed.entries.single), [
          '单文件内联音频',
          '[attachment]',
        ]);
      },
    );

    test(
      'preserves pre-1970 negative timestamps for both diary_at and create_at',
      () {
        final date1965 = DateTime(1965, 6, 15, 9, 30);
        final date1958 = DateTime(1958, 10, 1, 8, 0);
        final sec1965 = date1965.millisecondsSinceEpoch ~/ 1000;
        final sec1958 = date1958.millisecondsSinceEpoch ~/ 1000;
        expect(sec1965, lessThan(0));
        expect(sec1958, lessThan(0));

        backup
          // diary_at 为 1965 负秒、create_at 为 2024 正秒：应保留 1965 原日期。
          ..diary(
            1,
            title: '补录1965',
            content: '[{"insert":"1965年的回忆\\n"}]',
            diaryAt: sec1965,
            createAt: _dateSec,
            updateAt: _dateSec,
          )
          // diary_at 与 create_at 同为 1958 负秒：不能整篇跳过。
          ..diary(
            2,
            title: '补录1958',
            content: '[{"insert":"1958年的记录\\n"}]',
            diaryAt: sec1958,
            createAt: sec1958,
            updateAt: sec1958,
          );

        final result = parsePlainDir();
        expect(result.skippedNotes, isEmpty);
        expect(result.entries, hasLength(2));
        expect(result.entries[0].title, '补录1958');
        expect(result.entries[0].createdAt, date1958);
        expect(result.entries[0].updatedAt, date1958);
        expect(result.entries[1].title, '补录1965');
        expect(result.entries[1].createdAt, date1965);
        expect(result.entries[1].updatedAt, DateTime(2024, 2, 29, 8, 30));
      },
    );

    test('treats date-named files under assets/ referenced by diaries as '
        'attachments instead of importing them as extra diaries, while preserving '
        'unreferenced diaries inside an assets category', () {
      // 1. Markdown：原日记引用 assets/20240101120000.txt，同时存在用户分类
      //    assets/20240103083000.md（且该日记互链兄弟日记并引用更深层的日期附件）。
      final mdDir = _writeTree(temp, 'date_named_assets_md', {
        'TYDiaryExport-md-Pixel-v1.9.0-20260401/20240201083000.md':
            '主日记正文\n\n[原始日志](assets/20240101120000.txt)',
        'TYDiaryExport-md-Pixel-v1.9.0-20260401/assets/20240101120000.txt':
            '我是附件文本内容',
        'TYDiaryExport-md-Pixel-v1.9.0-20260401/assets/20240103083000.md':
            'assets分类日记1，链接[兄弟](20240104083000.md)\n\n'
            '[嵌套附件](assets/20240105120000.txt)',
        'TYDiaryExport-md-Pixel-v1.9.0-20260401/assets/20240104083000.md':
            'assets分类日记2',
        'TYDiaryExport-md-Pixel-v1.9.0-20260401/assets/assets/20240105120000.txt':
            '嵌套附件内容',
        'TYDiaryExport-md-Pixel-v1.9.0-20260401/Assets/20240106083000.md':
            '大写Assets分类日记',
      });

      final mdResult = parseTianyueDiaryExport(
        JournalImportInput(filePath: mdDir.path, extractedPath: mdDir.path),
        media,
      );
      expect(mdResult.missingMediaCount, 0);
      // 仅导入 4 篇真正的日记，2 个日期命名附件均不产生多余日记。
      expect(mdResult.entries, hasLength(4));
      final byPath = {
        for (final e in mdResult.entries) e.sourceKey.split('#').first: e,
      };
      expect(byPath.keys.toSet(), {
        '20240201083000.md',
        'assets/20240103083000.md',
        'assets/20240104083000.md',
        'Assets/20240106083000.md',
      });
      expect(_lines(byPath['20240201083000.md']!), [
        '主日记正文',
        '',
        '[attachment]',
      ]);
      expect(byPath['assets/20240103083000.md']!.notebooks, ['assets']);
      expect(_lines(byPath['assets/20240103083000.md']!), [
        'assets分类日记1，链接兄弟',
        '',
        '[attachment]',
      ]);
      expect(byPath['assets/20240104083000.md']!.contentText, 'assets分类日记2');
      expect(byPath['Assets/20240106083000.md']!.notebooks, ['Assets']);

      // 2. HTML 导出引用 ./assets/20240101120000.txt。
      final htmlDir = _writeTree(temp, 'date_named_assets_html', {
        '20240201090000.html':
            '<p>HTML正文</p><p><a href="./assets/20240101120000.txt">日志</a></p>',
        'assets/20240101120000.txt': 'HTML附件内容',
      });
      final htmlResult = parseTianyueDiaryExport(
        JournalImportInput(filePath: htmlDir.path, extractedPath: htmlDir.path),
        media,
      );
      expect(htmlResult.missingMediaCount, 0);
      expect(htmlResult.entries, hasLength(1));
      expect(_lines(htmlResult.entries.single), ['HTML正文', '[attachment]']);

      // 3. JSON 导出通过裸文件名引用 assets/20240101120000.txt。
      final jsonDir = _writeTree(temp, 'date_named_assets_json', {
        '20240201100000.json': jsonEncode([
          {'insert': 'JSON正文\n'},
          {
            'insert': {'other': '20240101120000.txt'},
          },
          {'insert': '\n'},
        ]),
        'assets/20240101120000.txt': 'JSON附件内容',
      });
      final jsonResult = parseTianyueDiaryExport(
        JournalImportInput(filePath: jsonDir.path, extractedPath: jsonDir.path),
        media,
      );
      expect(jsonResult.missingMediaCount, 0);
      expect(jsonResult.entries, hasLength(1));
      expect(_lines(jsonResult.entries.single), ['JSON正文', '[attachment]']);
    });
  });

  group('round 4 review regressions', () {
    test(
      'strips non-locked memberships (such as hidden notebooks) in the same '
      'transaction when overwriting a previously unlocked diary with a locked one',
      () async {
        TestWidgetsFlutterBinding.ensureInitialized();
        final appFixture = await BackupTestFixture.create();
        addTearDown(appFixture.dispose);

        const key = '66666666-6666-6666-6666-666666666666';
        // 1. 初次导入时该日记未上锁。
        final v1Work = Directory(p.join(temp.path, 'lock_upgrade_v1'))
          ..createSync();
        final v1Zip =
            (TianyueBackupFixture(v1Work)..diary(
                  1,
                  title: '日记A',
                  content: '[{"insert":"早期普通正文\\n"}]',
                  diaryAt: _dateSec,
                  secret: 0,
                ))
                .pack(name: 'lock_upgrade_v1.zip', key: key);

        final s1 = await JournalImportService.prepare(
          database: appFixture.database,
          source: JournalImportSource.tianyueDiary,
          filePath: v1Zip.path,
        );
        try {
          await s1.apply(
            database: appFixture.database,
            mode: BackupImportMode.merge,
          );
        } finally {
          await s1.dispose();
        }

        final importedDiary =
            (await appFixture.database
                    .watchDiaries(scope: DiaryListScope.all)
                    .first)
                .single
                .diary;
        // 用户在本机把这篇日记收进隐藏本、普通本，以及另一本自建上锁本。
        final hiddenId = await appFixture.database.createNotebook(
          name: '本机隐藏本',
          visibility: NotebookVisibility.hidden,
        );
        final normalId = await appFixture.database.createNotebook(
          name: '本机普通本',
          visibility: NotebookVisibility.normal,
        );
        final ownLockedId = await appFixture.database.createNotebook(
          name: '本机自建上锁本',
          visibility: NotebookVisibility.locked,
        );
        await appFixture.database.addDiariesToNotebook(hiddenId, [
          importedDiary.diaryId,
        ]);
        await appFixture.database.addDiariesToNotebook(normalId, [
          importedDiary.diaryId,
        ]);
        await appFixture.database.addDiariesToNotebook(ownLockedId, [
          importedDiary.diaryId,
        ]);

        // 2. 后来这篇日记在天悦上锁并改写正文；先用“合并跳过”验证不动旧归属。
        final v2Work = Directory(p.join(temp.path, 'lock_upgrade_v2'))
          ..createSync();
        final v2Zip =
            (TianyueBackupFixture(v2Work)..diary(
                  1,
                  title: '日记A',
                  content: '[{"insert":"覆盖后的绝密正文\\n"}]',
                  diaryAt: _dateSec,
                  updateAt: _dateSec + 3600,
                  secret: 1,
                ))
                .pack(name: 'lock_upgrade_v2.zip', key: key);

        final sSkip = await JournalImportService.prepare(
          database: appFixture.database,
          source: JournalImportSource.tianyueDiary,
          filePath: v2Zip.path,
          lockedMode: JournalImportLockedMode.lockedNotebook,
          lockedNotebookName: '私密日记',
        );
        try {
          expect(sSkip.preview.existingDiaryCount, 1);
          await sSkip.apply(
            database: appFixture.database,
            mode: BackupImportMode.merge,
          );
        } finally {
          await sSkip.dispose();
        }
        // 跳过时旧正文与原有隐藏本成员关系均保持不变。
        final hiddenAfterSkip = await appFixture.database
            .watchDiaries(scope: DiaryNotebookScope(notebookId: hiddenId))
            .first;
        expect(hiddenAfterSkip.map((d) => d.diary.contentText).toList(), [
          '早期普通正文',
        ]);

        // 3. 选择「放入上锁日记本」+「合并并覆盖」：正文被覆盖的同时，必须从
        //    隐藏本与普通本中移除，防止绕过身份验证打开上锁正文。
        final sOverwrite = await JournalImportService.prepare(
          database: appFixture.database,
          source: JournalImportSource.tianyueDiary,
          filePath: v2Zip.path,
          lockedMode: JournalImportLockedMode.lockedNotebook,
          lockedNotebookName: '私密日记',
        );
        try {
          await sOverwrite.apply(
            database: appFixture.database,
            mode: BackupImportMode.mergeOverwrite,
          );
        } finally {
          await sOverwrite.dispose();
        }

        // 原有隐藏本（不需身份验证即可打开）与普通本绝不能再看到该日记。
        final hiddenAfterOverwrite = await appFixture.database
            .watchDiaries(scope: DiaryNotebookScope(notebookId: hiddenId))
            .first;
        expect(hiddenAfterOverwrite, isEmpty);
        final normalAfterOverwrite = await appFixture.database
            .watchDiaries(scope: DiaryNotebookScope(notebookId: normalId))
            .first;
        expect(normalAfterOverwrite, isEmpty);
        final homeAfter = await appFixture.database
            .watchDiaries(scope: DiaryListScope.all)
            .first;
        expect(homeAfter, isEmpty);
        final searchAfter = await appFixture.database
            .watchDiaries(scope: DiaryListScope.globalSearch)
            .first;
        expect(searchAfter, isEmpty);

        // 专用上锁本与本机原有上锁本均需身份验证，可正常保留并读到覆盖后正文。
        final memberNotebookIds = await appFixture.database.getDiaryNotebookIds(
          importedDiary.diaryId,
        );
        expect(memberNotebookIds, isNot(contains(hiddenId)));
        expect(memberNotebookIds, isNot(contains(normalId)));
        expect(memberNotebookIds, contains(ownLockedId));
        final ownLockedEntries = await appFixture.database
            .watchDiaries(scope: DiaryNotebookScope(notebookId: ownLockedId))
            .first;
        expect(ownLockedEntries.single.diary.contentText, '覆盖后的绝密正文');
      },
    );

    test(
      'distinguishes same-timestamp file exports with different content across '
      'archives while deduplicating identical re-imports',
      () async {
        TestWidgetsFlutterBinding.ensureInitialized();
        final appFixture = await BackupTestFixture.create();
        addTearDown(appFixture.dispose);

        File packZip(String name, Map<String, String> textFiles) {
          final archive = Archive();
          for (final entry in textFiles.entries) {
            final bytes = utf8.encode(entry.value);
            archive.addFile(ArchiveFile(entry.key, bytes.length, bytes));
          }
          return File(p.join(temp.path, name))
            ..writeAsBytesSync(ZipEncoder().encode(archive));
        }

        // 两个独立导出包，含完全相同的分类路径与秒级文件名，但正文不同。
        final zip1 = packZip('md_pack_1.zip', {
          'TYDiaryExport-md-v1.9.0/旅行/20240229083000.md': '第一篇：出发去海边',
        });
        final zip1Crlf = packZip('md_pack_1_crlf.zip', {
          'TYDiaryExport-md-v1.9.0/旅行/20240229083000.md': '第一篇：出发去海边',
        });
        final zip2 = packZip('md_pack_2.zip', {
          'TYDiaryExport-md-v1.9.0/旅行/20240229083000.md': '第二篇：完全不同的另一篇',
        });

        final s1 = await JournalImportService.prepare(
          database: appFixture.database,
          source: JournalImportSource.tianyueDiary,
          filePath: zip1.path,
        );
        try {
          expect(s1.preview.existingDiaryCount, 0);
          await s1.apply(
            database: appFixture.database,
            mode: BackupImportMode.merge,
          );
        } finally {
          await s1.dispose();
        }

        // 重复导入同一内容文件：应准确去重。
        final sDup = await JournalImportService.prepare(
          database: appFixture.database,
          source: JournalImportSource.tianyueDiary,
          filePath: zip1Crlf.path,
        );
        try {
          expect(sDup.preview.existingDiaryCount, 1);
          final res = await sDup.apply(
            database: appFixture.database,
            mode: BackupImportMode.merge,
          );
          expect(res.addedDiaries, 0);
          expect(res.skippedDiaries, 1);
        } finally {
          await sDup.dispose();
        }

        // 导入不同正文的同名文件：不能判为重复，覆盖模式也不应替换第一篇。
        final s2 = await JournalImportService.prepare(
          database: appFixture.database,
          source: JournalImportSource.tianyueDiary,
          filePath: zip2.path,
        );
        try {
          expect(s2.preview.existingDiaryCount, 0);
          final res = await s2.apply(
            database: appFixture.database,
            mode: BackupImportMode.mergeOverwrite,
          );
          expect(res.addedDiaries, 1);
          expect(res.replacedDiaries, 0);
        } finally {
          await s2.dispose();
        }

        final stored = await appFixture.database
            .watchDiaries(scope: DiaryListScope.all)
            .first;
        expect(stored.map((d) => d.diary.contentText).toSet(), {
          '第一篇：出发去海边',
          '第二篇：完全不同的另一篇',
        });

        // 单个 JSON 文件与 TextBundle 同理区分同路径不同正文。
        final jsonA = File(p.join(temp.path, 'single_a', '20240229083000.json'))
          ..parent.createSync(recursive: true)
          ..writeAsStringSync('[{"insert":"单文件A\\n"}]');
        final jsonB = File(p.join(temp.path, 'single_b', '20240229083000.json'))
          ..parent.createSync(recursive: true)
          ..writeAsStringSync('[{"insert":"单文件B\\n"}]');
        final pA = parseTianyueDiaryExport(
          JournalImportInput(filePath: jsonA.path),
          media,
        );
        final pB = parseTianyueDiaryExport(
          JournalImportInput(filePath: jsonB.path),
          media,
        );
        expect(pA.entries.single.sourceKey, isNot(pB.entries.single.sourceKey));
      },
    );

    test('uses identical diary identity when importing the same plaintext '
        'db.sqlite via a ZIP with keystore vs as a standalone file', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final appFixture = await BackupTestFixture.create();
      addTearDown(appFixture.dispose);

      // 分别验证带 CRDT node_id 的明文库与无 node_id 的极简明文库。
      final work = Directory(p.join(temp.path, 'plain_zip_vs_standalone'))
        ..createSync();
      final fixture = TianyueBackupFixture(work, reserveForEncryption: false)
        ..diary(
          1,
          title: '明文同库日记',
          content: '[{"insert":"无论ZIP还是单库都应是同一篇\\n"}]',
          diaryAt: _dateSec,
        );
      final plainZip = fixture.pack(
        name: 'plain_with_keystore.zip',
        encrypted: false,
        includeKeystore: true,
        key: '77777777-7777-7777-7777-777777777777',
      );
      // fixture.dbPath 是同一个未加密 db.sqlite。
      final standaloneDb = File(fixture.dbPath);

      // 先经明文 ZIP（带 keystore）导入。
      final sZip = await JournalImportService.prepare(
        database: appFixture.database,
        source: JournalImportSource.tianyueDiary,
        filePath: plainZip.path,
      );
      try {
        expect(sZip.preview.existingDiaryCount, 0);
        await sZip.apply(
          database: appFixture.database,
          mode: BackupImportMode.merge,
        );
      } finally {
        await sZip.dispose();
      }

      // 再直接导入同一个明文 db.sqlite：必须识别为已存在，不重复新增。
      final sStandalone = await JournalImportService.prepare(
        database: appFixture.database,
        source: JournalImportSource.tianyueDiary,
        filePath: standaloneDb.path,
      );
      try {
        expect(sStandalone.preview.diaryCount, 1);
        expect(sStandalone.preview.existingDiaryCount, 1);
        final res = await sStandalone.apply(
          database: appFixture.database,
          mode: BackupImportMode.merge,
        );
        expect(res.addedDiaries, 0);
        expect(res.skippedDiaries, 1);
      } finally {
        await sStandalone.dispose();
      }

      // 带 node_id 的明文库同样在 ZIP（带 keystore）与单库间保持一致。
      final nodeDir = Directory(p.join(temp.path, 'plain_node_same'))
        ..createSync();
      final nodeDbPath = p.join(nodeDir.path, 'db.sqlite');
      sqlite3.open(nodeDbPath)
        ..execute(
          'CREATE TABLE feels (id INTEGER PRIMARY KEY, feel_type INTEGER, '
          'node_id TEXT)',
        )
        ..execute('INSERT INTO feels VALUES (1, 0, ?)', ['node-same-123'])
        ..execute(
          'CREATE TABLE diaries (id INTEGER PRIMARY KEY, title TEXT, '
          'content TEXT, diary_at INTEGER, create_at INTEGER)',
        )
        ..execute('INSERT INTO diaries VALUES (1, ?, ?, ?, ?)', [
          '带节点明文',
          '[{"insert":"一致\\n"}]',
          _dateSec,
          _dateSec,
        ])
        ..close();
      final nodeZipDir = _writeTree(temp, 'plain_node_zip_ext', {
        'TianYueDiary/db.sqlite': File(nodeDbPath).readAsBytesSync(),
        'TianYueDiary/keystore': '88888888-8888-8888-8888-888888888888',
      });
      final fromZip = parseTianyueDiaryExport(
        JournalImportInput(
          filePath: nodeZipDir.path,
          extractedPath: nodeZipDir.path,
        ),
        media,
      );
      final fromStandalone = parseTianyueDiaryExport(
        JournalImportInput(filePath: nodeDbPath),
        media,
      );
      expect(
        fromZip.entries.single.sourceKey,
        fromStandalone.entries.single.sourceKey,
      );
    });

    test('does not hijack another category\'s assets-folder diary when a '
        'relative assets link is missing', () {
      // 分类 A 的 Markdown 日记引用缺失的 assets/20240101120000.md，
      // 分类 B 下恰好有同名子分类日记 B/assets/20240101120000.md。
      final mdDir = _writeTree(temp, 'cross_cat_missing_md', {
        'TYDiaryExport-md-v1.9.0/A/20240201083000.md':
            '分类A正文\n\n[缺失附件](assets/20240101120000.md)',
        'TYDiaryExport-md-v1.9.0/B/assets/20240101120000.md':
            '分类B下assets子分类的珍贵日记',
      });
      final mdResult = parseTianyueDiaryExport(
        JournalImportInput(filePath: mdDir.path, extractedPath: mdDir.path),
        media,
      );
      expect(mdResult.missingMediaCount, 1);
      expect(mdResult.entries, hasLength(2));
      final byPath = {
        for (final e in mdResult.entries) e.sourceKey.split('#').first: e,
      };
      expect(byPath.keys.toSet(), {
        'A/20240201083000.md',
        'B/assets/20240101120000.md',
      });
      expect(_lines(byPath['A/20240201083000.md']!), ['分类A正文', '', '缺失附件']);
      expect(
        byPath['B/assets/20240101120000.md']!.contentText,
        '分类B下assets子分类的珍贵日记',
      );
      expect(byPath['B/assets/20240101120000.md']!.notebooks, ['B / assets']);

      // JSON 导出同理：A 的 JSON 引用缺失文件名时，不得吞掉 B/assets 下的日记。
      final jsonDir = _writeTree(temp, 'cross_cat_missing_json', {
        'A/20240201090000.json': jsonEncode([
          {'insert': '分类A的JSON\n'},
          {
            'insert': {'other': '20240101120000.md'},
          },
          {'insert': '\n'},
        ]),
        'B/assets/20240101120000.md': '分类B下assets子分类的日记',
      });
      final jsonResult = parseTianyueDiaryExport(
        JournalImportInput(filePath: jsonDir.path, extractedPath: jsonDir.path),
        media,
      );
      expect(jsonResult.entries, hasLength(2));
      expect(jsonResult.entries.map((e) => e.contentText).toSet(), {
        '分类A的JSON',
        '分类B下assets子分类的日记',
      });
    });

    test('rejects type-mismatched known Quill embeds so plain_content fallback '
        'and application=0 inline medias are preserved', () {
      assetFile('Assets/Images/recover.jpg', _jpeg);
      backup
        ..diary(
          1,
          content: '[{"insert":{"image":42}},{"insert":"\\n"}]',
          plainContent: '坏图片值回退正文',
          diaryAt: _dateSec,
        )
        ..media(1, diaryId: 1, type: 0, application: 0, path: 'recover.jpg')
        ..diary(
          2,
          content: '[{"insert":{"video":true}},{"insert":"\\n"}]',
          plainContent: '坏视频值回退正文',
          diaryAt: _dateSec + 10,
        )
        ..diary(
          3,
          content: '[{"insert":{"audio":0}},{"insert":"\\n"}]',
          plainContent: '坏音频值回退正文',
          diaryAt: _dateSec + 20,
        )
        ..diary(
          4,
          content:
              '[{"insert":{"custom":"{\\"image\\":42}"}},{"insert":"\\n"}]',
          plainContent: '坏自定义嵌入回退正文',
          diaryAt: _dateSec + 30,
        )
        ..diary(
          5,
          content: '[{"insert":{"divider":null}},{"insert":"\\n"}]',
          plainContent: '坏分割线回退正文',
          diaryAt: _dateSec + 40,
        );

      final result = parsePlainDir();
      expect(result.entries, hasLength(5));
      expect(_lines(result.entries[0]), ['坏图片值回退正文', '[图]']);
      expect(result.entries[1].contentText, '坏视频值回退正文');
      expect(result.entries[2].contentText, '坏音频值回退正文');
      expect(result.entries[3].contentText, '坏自定义嵌入回退正文');
      expect(result.entries[4].contentText, '坏分割线回退正文');
    });

    test(
      'probes audio identified only by original attachment name when DB type '
      'is null and stored file has no extension or known magic bytes',
      () async {
        TestWidgetsFlutterBinding.ensureInitialized();
        final appFixture = await BackupTestFixture.create();
        addTearDown(appFixture.dispose);

        final work = Directory(p.join(temp.path, 'audio_by_name_only'))
          ..createSync();
        final unknownHeaderBytes = utf8.encode('custom-unrecognized-audio-raw');
        final fixture = TianyueBackupFixture(work)
          ..diary(
            1,
            title: '仅凭原名识别的音频',
            content: jsonEncode([
              {'insert': '两条旧库音频\n'},
              {
                'insert': {'other': 'raw_blob_playable'},
              },
              {'insert': '\n'},
              {
                'insert': {'other': 'raw_blob_broken'},
              },
              {'insert': '\n'},
            ]),
            diaryAt: _dateSec,
          )
          ..asset('Assets/Others/raw_blob_playable', unknownHeaderBytes)
          ..asset('Assets/Others/raw_blob_broken', unknownHeaderBytes);
        // 旧库记录：type 为 NULL、实际文件名无扩展名且字节头无法识别，仅 name 为 .m4a。
        fixture.database.execute(
          'INSERT INTO medias (id, diary_id, type, application, path, name) '
          'VALUES (1, 1, NULL, 0, ?, ?)',
          ['raw_blob_playable', 'playable.m4a'],
        );
        fixture.database.execute(
          'INSERT INTO medias (id, diary_id, type, application, path, name) '
          'VALUES (2, 1, NULL, 0, ?, ?)',
          ['raw_blob_broken', 'broken.m4a'],
        );
        final zip = fixture.pack(name: 'audio_by_name_only.zip');

        // 先确认解析阶段未生成 duration=0 录音块，且两条均登记进待探测路径。
        final extracted = _extractZip(temp, 'audio_by_name_only_ext', zip);
        final parsed = parseTianyueDiaryExport(
          JournalImportInput(filePath: zip.path, extractedPath: extracted.path),
          media,
        );
        expect(parsed.pendingAudioAttachmentPaths, hasLength(2));
        expect(_lines(parsed.entries.single), [
          '两条旧库音频',
          '[attachment]',
          '[attachment]',
        ]);

        // 再经完整 prepare 实测：可探测的升为录音块，测不出时长的保留为普通附件。
        final session = await JournalImportService.prepare(
          database: appFixture.database,
          source: JournalImportSource.tianyueDiary,
          filePath: zip.path,
          audioDurationProbe: (path) async => p.basename(path) == 'playable.m4a'
              ? const Duration(seconds: 6)
              : null,
        );
        try {
          final embeds = [
            for (final op in diaryContentQuillOps(
              session
                  .payloadFor(JournalImportFolderMode.notebooks)
                  .diaries
                  .single
                  .content,
            ))
              if (op['insert'] is Map)
                Map<String, Object?>.from(op['insert'] as Map),
          ];
          expect(embeds, hasLength(2));
          final audio = DiaryAudioAttachment.tryDecode(embeds[0]['audio']);
          expect(audio, isNotNull);
          expect(audio!.duration, const Duration(seconds: 6));
          expect(audio.path, contains('diary_recordings'));
          final fallback = DiaryFileAttachment.tryDecode(
            embeds[1]['attachment'],
          );
          expect(fallback, isNotNull);
          expect(fallback!.name, 'broken.m4a');
          expect(fallback.path, contains('diary_attachments'));
        } finally {
          await session.dispose();
        }
      },
    );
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

      // 1970 年以前的负时间戳（秒 / 毫秒 / 微秒）均按绝对值判单位并保留原符号。
      final preEpoch = DateTime(1965, 5, 1, 12, 30);
      final preEpochSec = preEpoch.millisecondsSinceEpoch ~/ 1000;
      expect(preEpochSec, lessThan(0));
      expect(tianyueTime(preEpochSec), preEpoch);
      expect(tianyueTime(preEpochSec * 1000), preEpoch);
      expect(tianyueTime(preEpochSec * 1000000), preEpoch);
      expect(tianyueTime(-1), DateTime.fromMillisecondsSinceEpoch(-1000));
      expect(tianyueTime(-1e20), isNull);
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

    test('resolves feels from asset_path stems and built-in Chinese names', () {
      const assets = <String>[
        'assets/rivs/feel_pingchang.riv',
        'assets/rivs/feel_weixiao.riv',
        'assets/rivs/feel_kaixin.riv',
        'assets/rivs/feel_kaihuai.riv',
        'assets/rivs/feel_beishang.riv',
        'assets/rivs/feel_weiqu.riv',
        'assets/rivs/feel_daku.riv',
        'assets/rivs/feel_fennv.riv',
      ];
      expect(
        [for (final path in assets) TianyueFeel(assetPath: path).moodLevel],
        [3, 4, 5, 5, 2, 2, 1, 1],
      );
      expect(
        const TianyueFeel(
          assetPath: r'assets\rivs\FEEL_DAKU.RIV',
        ).resolvedFeelType,
        6,
      );
      expect(const TianyueFeel(title: '委屈').moodLevel, 2);
      expect(const TianyueFeel(title: '委屈').resolvedFeelType, 5);
      // 显式未知 feel_type 时不做中文名猜测，避免误映射自定义编号。
      expect(const TianyueFeel(feelType: 99, title: '开心').moodLevel, isNull);
      expect(const TianyueFeel(assetPath: '.hidden').moodLevel, isNull);
      expect(
        const TianyueFeel(assetPath: 'custom_123.png', assetType: 1).moodLevel,
        isNull,
      );
    });

    test(
      'formats coordinate-only TianyueLocation displayName with fallback',
      () {
        const wgsOnly = TianyueLocation(
          latitude: 39.9042,
          longitude: 116.4074,
          coord: 1,
        );
        expect(wgsOnly.displayName, '39.9042, 116.4074');

        const gcjOnly = TianyueLocation(
          latitude: 25.6940,
          longitude: 100.1636,
          coord: 0,
        );
        final converted = gcjOnly.wgs84Coordinate!;
        expect(
          gcjOnly.displayName,
          '${converted.latitude.toStringAsFixed(4)}, '
          '${converted.longitude.toStringAsFixed(4)}',
        );
        expect(gcjOnly.displayName, isNot('25.6940, 100.1636'));

        expect(
          const TianyueLocation(
            latitude: 0,
            longitude: 0,
            coord: 1,
          ).displayName,
          isNull,
        );
        expect(
          const TianyueLocation(
            latitude: 999,
            longitude: 999,
            coord: 1,
          ).displayName,
          isNull,
        );
        expect(const TianyueLocation().displayName, isNull);
      },
    );

    test('extracts leading pure-text Quill H1 and preserves edge cases', () {
      final leadingBlankAndBold = extractTianyueLeadingQuillH1([
        {'insert': '\n  \n秋日'},
        {
          'insert': '散步',
          'attributes': {'bold': true},
        },
        {
          'insert': '\n',
          'attributes': {'header': 1, 'align': 'center'},
        },
        {'insert': '\n正文第一行\n'},
      ]);
      expect(leadingBlankAndBold.title, '秋日散步');
      expect(leadingBlankAndBold.ops, [
        {'insert': '\n正文第一行\n'},
      ]);

      // 单个 insert 包含多个换行且挂 header: 1 时，只剥离第一行并保留后续行属性。
      final multiLineOp = extractTianyueLeadingQuillH1([
        {
          'insert': '主标题\n次级一级标题\n',
          'attributes': {'header': 1},
        },
        {'insert': '正文\n'},
      ]);
      expect(multiLineOp.title, '主标题');
      expect(multiLineOp.ops, [
        {
          'insert': '次级一级标题\n',
          'attributes': {'header': 1},
        },
        {'insert': '正文\n'},
      ]);

      // 含图片嵌入的 H1、首行是图片、H2、普通段落与纯空白 H1 均不剥离。
      final embedInH1 = [
        {
          'insert': {'image': 'a.jpg'},
        },
        {'insert': '带图标题'},
        {
          'insert': '\n',
          'attributes': {'header': 1},
        },
      ];
      expect(extractTianyueLeadingQuillH1(embedInH1).title, '');
      expect(extractTianyueLeadingQuillH1(embedInH1).ops, embedInH1);

      final imageFirst = [
        {
          'insert': {'image': 'a.jpg'},
        },
        {'insert': '\n'},
        {'insert': '后置标题'},
        {
          'insert': '\n',
          'attributes': {'header': 1},
        },
      ];
      expect(extractTianyueLeadingQuillH1(imageFirst).title, '');

      final h2First = [
        {'insert': '二级标题'},
        {
          'insert': '\n',
          'attributes': {'header': 2},
        },
      ];
      expect(extractTianyueLeadingQuillH1(h2First).title, '');

      final blankH1 = [
        {'insert': '   '},
        {
          'insert': '\n',
          'attributes': {'header': 1},
        },
        {'insert': '正文\n'},
      ];
      expect(extractTianyueLeadingQuillH1(blankH1).title, '');

      // 含有效网页或邮件链接的 H1 留在正文中，避免剥离后丢失链接地址。
      final webLinkH1 = [
        {
          'insert': '活动报名',
          'attributes': {'link': 'https://example.com/signup'},
        },
        {
          'insert': '\n',
          'attributes': {'header': 1},
        },
        {'insert': '周六集合\n'},
      ];
      expect(extractTianyueLeadingQuillH1(webLinkH1).title, '');
      expect(extractTianyueLeadingQuillH1(webLinkH1).ops, webLinkH1);

      final partialMailtoH1 = [
        {'insert': '联系'},
        {
          'insert': '主办方',
          'attributes': {'link': 'mailto:team@example.com'},
        },
        {
          'insert': '\n',
          'attributes': {'header': 1},
        },
      ];
      expect(extractTianyueLeadingQuillH1(partialMailtoH1).title, '');

      // appendJournalQuillOps 本就会忽略的无效链接（如 javascript:）不阻断提取，
      // 且正文后续行的链接不受首行纯文本提取影响。
      final invalidLinkH1 = [
        {
          'insert': '安全标题',
          'attributes': {'link': 'javascript:alert(1)'},
        },
        {
          'insert': '\n',
          'attributes': {'header': 1},
        },
        {
          'insert': '正文链接',
          'attributes': {'link': 'https://example.com/body'},
        },
        {'insert': '\n'},
      ];
      final extractedInvalidLink = extractTianyueLeadingQuillH1(invalidLinkH1);
      expect(extractedInvalidLink.title, '安全标题');
      expect(extractedInvalidLink.ops, [
        {
          'insert': '正文链接',
          'attributes': {'link': 'https://example.com/body'},
        },
        {'insert': '\n'},
      ]);
    });
  });

  group('v1.9.0 title, mood, location and schema compatibility', () {
    test('extracts leading H1 only when diaries.title is empty, handles BLOB '
        'titles, and keeps H1-only + thumbnail photo diaries intact', () {
      backup
        ..diary(
          1,
          title: '',
          content: jsonEncode([
            {'insert': '\n\n周末'},
            {
              'insert': '露营',
              'attributes': {'bold': true},
            },
            {
              'insert': '\n',
              'attributes': {'header': 1},
            },
            {'insert': '\n湖边风很轻\n'},
          ]),
          plainContent: '周末露营\n湖边风很轻',
          diaryAt: _dateSec,
        )
        ..diary(
          2,
          title: '显式标题',
          content: jsonEncode([
            {'insert': '正文里的一级标题'},
            {
              'insert': '\n',
              'attributes': {'header': 1},
            },
            {'insert': '正文内容\n'},
          ]),
          diaryAt: _dateSec + 10,
        )
        ..diary(
          3,
          title: '',
          content: jsonEncode([
            {'insert': '仅有标题的相册日记'},
            {
              'insert': '\n',
              'attributes': {'header': 1},
            },
          ]),
          plainContent: '仅有标题的相册日记',
          diaryAt: _dateSec + 20,
        )
        ..media(1, diaryId: 3, type: 0, application: 1, path: 'album.jpg')
        ..diary(
          4,
          title: '',
          content: jsonEncode([
            {
              'insert': {'image': 'inline.jpg'},
            },
            {'insert': '带图一级标题'},
            {
              'insert': '\n',
              'attributes': {'header': 1},
            },
          ]),
          diaryAt: _dateSec + 30,
        );
      assetFile('Assets/Images/album.jpg', _jpeg);
      assetFile('Assets/Images/inline.jpg', _jpeg);
      // 写入 UTF-8 BLOB 形态的 title，验证容错解码。
      backup.database.execute(
        'INSERT INTO diaries (id, title, content, diary_at, create_at) '
        'VALUES (?, ?, ?, ?, ?)',
        [
          5,
          Uint8List.fromList(utf8.encode('二进制标题')),
          '[{"insert":"正文\\n"}]',
          _dateSec + 40,
          _dateSec + 40,
        ],
      );

      final [a, b, c, d, e] = parsePlainDir().entries;

      expect(a.title, '周末露营');
      expect(_lines(a), ['湖边风很轻']);

      expect(b.title, '显式标题');
      expect(_lines(b), ['正文里的一级标题', '正文内容']);
      expect(_lineAttributesFor(b, '正文里的一级标题'), {'header': 1});

      // H1-only 不会错误回退 plain_content 造成标题重复，且缩略图格照片保留。
      expect(c.title, '仅有标题的相册日记');
      expect(_lines(c), ['[图]']);

      // 含嵌入的 H1 不剥离，图片和文字均保留在正文。
      expect(d.title, '');
      expect(_lines(d), ['[图]', '带图一级标题']);

      expect(e.title, '二进制标题');
      expect(_lines(e), ['正文']);
    });

    test('resolves asset_path feels, custom image feels and coordinate-only '
        'locations from database export', () {
      backup
        ..feel(1, null, assetPath: 'assets/rivs/feel_kaixin.riv', assetType: 0)
        ..feel(2, null, assetPath: 'custom_mood_1.png', assetType: 1)
        ..feel(3, 2, assetPath: 'replaced_happy.png', assetType: 1)
        ..location(1, latitude: 31.2304, longitude: 121.4737, coord: 1)
        ..location(2, latitude: 25.6940, longitude: 100.1636, coord: 0)
        ..location(3, latitude: 0, longitude: 0, coord: 1)
        ..diary(
          1,
          content: '[{"insert":"内置资源心情\\n"}]',
          feelId: 1,
          locationId: 1,
          diaryAt: _dateSec,
        )
        ..diary(
          2,
          content: '[{"insert":"自定义图片心情\\n"}]',
          feelId: 2,
          locationId: 2,
          diaryAt: _dateSec + 10,
        )
        ..diary(
          3,
          content: '[{"insert":"改图标内置心情\\n"}]',
          feelId: 3,
          locationId: 3,
          diaryAt: _dateSec + 20,
        );

      final [a, b, c] = parsePlainDir().entries;

      expect(a.moodLevel, 5);
      expect(a.sourceMetadata, {'mood': '开心', 'feelType': 2});
      expect(a.location, '31.2304, 121.4737');
      expect(a.latitude, closeTo(31.2304, 1e-9));
      expect(a.longitude, closeTo(121.4737, 1e-9));

      expect(b.moodLevel, isNull);
      expect(b.sourceMetadata, {'feelAsset': 'custom_mood_1.png'});
      final expectedB = gcj02ToWgs84(25.6940, 100.1636);
      expect(
        b.location,
        '${expectedB.latitude.toStringAsFixed(4)}, '
        '${expectedB.longitude.toStringAsFixed(4)}',
      );

      expect(c.moodLevel, 5);
      expect(c.sourceMetadata, {
        'mood': '开心',
        'feelType': 2,
        'feelAsset': 'replaced_happy.png',
      });
      expect(c.location, isNull);
      expect(c.latitude, isNull);
      expect(c.longitude, isNull);
    });

    test('extracts leading H1 across JSON, single JSON, Markdown and HTML '
        'file exports while protecting media-bearing headings', () {
      final jsonDir = _writeTree(temp, 'json_h1', {
        'TYDiaryExport-json-Phone-v1.9.0-20260401/20240229083000.json': [
          {'insert': 'JSON 主标题'},
          {
            'insert': '\n',
            'attributes': {'header': 1},
          },
          {'insert': '\nJSON 正文\n'},
        ],
        'TYDiaryExport-json-Phone-v1.9.0-20260401/20240229093000.json': [
          {'insert': '只是二级标题'},
          {
            'insert': '\n',
            'attributes': {'header': 2},
          },
          {'insert': '正文\n'},
        ],
      });
      final jsonRes = parseTianyueDiaryExport(
        JournalImportInput(filePath: jsonDir.path, extractedPath: jsonDir.path),
        media,
      );
      expect(jsonRes.entries, hasLength(2));
      expect(jsonRes.entries[0].title, 'JSON 主标题');
      expect(_lines(jsonRes.entries[0]), ['JSON 正文']);
      expect(jsonRes.entries[1].title, '');
      expect(_lines(jsonRes.entries[1]), ['只是二级标题', '正文']);

      final singleJson = File(p.join(temp.path, '20240229103000.json'))
        ..writeAsStringSync(
          jsonEncode([
            {'insert': '单文件标题'},
            {
              'insert': '\n',
              'attributes': {'header': 1},
            },
            {'insert': '单文件正文\n'},
          ]),
        );
      final singleRes = parseTianyueDiaryExport(
        JournalImportInput(filePath: singleJson.path),
        media,
      );
      expect(singleRes.entries.single.title, '单文件标题');
      expect(_lines(singleRes.entries.single), ['单文件正文']);

      final mdDir = _writeTree(temp, 'md_h1', {
        'TYDiaryExport-md-Phone-v1.9.0-20260401/20240229083000.md':
            '\n# **C#** 学习笔记 ##\n\n第一段\n',
        'TYDiaryExport-md-Phone-v1.9.0-20260401/20240229093000.md':
            '# ![](assets/p.jpg) 带图标题\n\n正文\n',
        'TYDiaryExport-md-Phone-v1.9.0-20260401/20240229103000.md':
            '# [clip.mp4](assets/clip.mp4)\n\n正文\n',
        'TYDiaryExport-md-Phone-v1.9.0-20260401/20240229113000.md':
            '## 二级标题\n\n正文\n',
        'TYDiaryExport-md-Phone-v1.9.0-20260401/assets/p.jpg': _jpeg,
        'TYDiaryExport-md-Phone-v1.9.0-20260401/assets/clip.mp4': _mp4,
      });
      final mdRes = parseTianyueDiaryExport(
        JournalImportInput(filePath: mdDir.path, extractedPath: mdDir.path),
        media,
      );
      expect(mdRes.entries, hasLength(4));
      expect(mdRes.entries[0].title, 'C# 学习笔记');
      expect(_lines(mdRes.entries[0]), ['第一段']);
      expect(mdRes.entries[1].title, '');
      expect(_lines(mdRes.entries[1]), ['[图]', '带图标题', '', '正文']);
      expect(mdRes.entries[2].title, '');
      expect(_lines(mdRes.entries[2]), ['[视频]', '', '正文']);
      expect(mdRes.entries[3].title, '');
      expect(_lines(mdRes.entries[3]), ['二级标题', '', '正文']);

      final htmlDir = _writeTree(temp, 'html_h1', {
        'TYDiaryExport-html-Phone-v1.9.0-20260401/20240229083000.html':
            '<div class="ql-editor"><p><br></p>'
            '<h1><strong>HTML</strong> 标题</h1><p>正文内容</p></div>',
        'TYDiaryExport-html-Phone-v1.9.0-20260401/20240229093000.html':
            '<h1><img src="./assets/p.jpg">含图标题</h1><p>正文</p>',
        'TYDiaryExport-html-Phone-v1.9.0-20260401/20240229103000.html':
            '<h1><a href="./assets/voice.m4a">录音标题</a></h1><p>正文</p>',
        'TYDiaryExport-html-Phone-v1.9.0-20260401/20240229113000.html':
            '<h2>二级标题</h2><p>正文</p>',
        'TYDiaryExport-html-Phone-v1.9.0-20260401/assets/p.jpg': _jpeg,
        'TYDiaryExport-html-Phone-v1.9.0-20260401/assets/voice.m4a': _m4a,
      });
      final htmlRes = parseTianyueDiaryExport(
        JournalImportInput(filePath: htmlDir.path, extractedPath: htmlDir.path),
        media,
      );
      expect(htmlRes.entries, hasLength(4));
      expect(htmlRes.entries[0].title, 'HTML 标题');
      expect(_lines(htmlRes.entries[0]), ['正文内容']);
      expect(htmlRes.entries[1].title, '');
      expect(_lines(htmlRes.entries[1]), ['[图]', '含图标题', '正文']);
      expect(htmlRes.entries[2].title, '');
      expect(_lines(htmlRes.entries[2]), ['[attachment]', '正文']);
      expect(htmlRes.entries[3].title, '');
      expect(_lines(htmlRes.entries[3]), ['二级标题', '正文']);
    });

    test('filters deleted and tombstone rows on legacy schema <= 42 using '
        'delete_state column', () {
      final legacyDir = Directory(p.join(temp.path, 'legacy_v42'))
        ..createSync();
      final dbPath = p.join(legacyDir.path, 'db.sqlite');
      Directory(
        p.join(legacyDir.path, 'Assets', 'Images'),
      ).createSync(recursive: true);
      File(
        p.join(legacyDir.path, 'Assets', 'Images', 'keep.jpg'),
      ).writeAsBytesSync(_jpeg);
      File(
        p.join(legacyDir.path, 'Assets', 'Images', 'drop.jpg'),
      ).writeAsBytesSync(_jpeg);

      sqlite3.open(dbPath)
        ..execute(
          'CREATE TABLE categories (id INTEGER PRIMARY KEY, title TEXT, '
          'parent_id INTEGER, delete_state INTEGER DEFAULT 0)',
        )
        ..execute("INSERT INTO categories VALUES (1, '有效分类', NULL, 0)")
        ..execute("INSERT INTO categories VALUES (2, '已删分类', NULL, 1)")
        ..execute(
          'CREATE TABLE tags (id INTEGER PRIMARY KEY, title TEXT, '
          'parent_id INTEGER, delete_state INTEGER DEFAULT 0)',
        )
        ..execute("INSERT INTO tags VALUES (1, '有效标签', NULL, 0)")
        ..execute("INSERT INTO tags VALUES (2, '墓碑标签', NULL, -1)")
        ..execute(
          'CREATE TABLE diaries_tags (diary INTEGER, tag INTEGER, '
          'delete_state INTEGER DEFAULT 0)',
        )
        ..execute('INSERT INTO diaries_tags VALUES (1, 1, 0)')
        ..execute('INSERT INTO diaries_tags VALUES (1, 2, 0)')
        ..execute('INSERT INTO diaries_tags VALUES (1, 1, 1)')
        ..execute(
          'CREATE TABLE diary_templates (id INTEGER PRIMARY KEY, '
          'diary_id INTEGER, delete_state INTEGER DEFAULT 0)',
        )
        ..execute('INSERT INTO diary_templates VALUES (1, 4, 0)')
        ..execute('INSERT INTO diary_templates VALUES (2, 1, 1)')
        ..execute(
          'CREATE TABLE medias (id INTEGER PRIMARY KEY, diary_id INTEGER, '
          'comment_id INTEGER, type INTEGER, application INTEGER, path TEXT, '
          'delete_state INTEGER DEFAULT 0)',
        )
        ..execute("INSERT INTO medias VALUES (1, 1, NULL, 0, 1, 'keep.jpg', 0)")
        ..execute("INSERT INTO medias VALUES (2, 1, NULL, 0, 1, 'drop.jpg', 1)")
        ..execute(
          'CREATE TABLE comments (id INTEGER PRIMARY KEY, diary_id INTEGER, '
          'content TEXT, plain_content TEXT, create_at INTEGER, '
          'delete_state INTEGER DEFAULT 0)',
        )
        ..execute('INSERT INTO comments VALUES (1, 1, ?, ?, ?, 0)', [
          '[{"insert":"有效评论\\n"}]',
          '有效评论',
          _dateSec + 60,
        ])
        ..execute('INSERT INTO comments VALUES (2, 1, ?, ?, ?, 1)', [
          '[{"insert":"已删评论\\n"}]',
          '已删评论',
          _dateSec + 120,
        ])
        ..execute(
          'CREATE TABLE diaries (id INTEGER PRIMARY KEY, title TEXT, '
          'content TEXT, category_id INTEGER, diary_at INTEGER, '
          'create_at INTEGER, delete_state INTEGER DEFAULT 0)',
        )
        ..execute('INSERT INTO diaries VALUES (1, ?, ?, 1, ?, ?, 0)', [
          '保留日记',
          '[{"insert":"正文\\n"}]',
          _dateSec,
          _dateSec,
        ])
        ..execute('INSERT INTO diaries VALUES (2, ?, ?, 2, ?, ?, 1)', [
          '回收站日记',
          '[{"insert":"不应导入\\n"}]',
          _dateSec + 10,
          _dateSec + 10,
        ])
        ..execute('INSERT INTO diaries VALUES (3, ?, ?, 1, ?, ?, -1)', [
          '永久墓碑日记',
          '[{"insert":"不应导入\\n"}]',
          _dateSec + 20,
          _dateSec + 20,
        ])
        ..execute('INSERT INTO diaries VALUES (4, ?, ?, 1, ?, ?, 0)', [
          '有效模板日记',
          '[{"insert":"不应导入\\n"}]',
          _dateSec + 30,
          _dateSec + 30,
        ])
        ..close();

      final result = parseTianyueDiaryExport(
        JournalImportInput(
          filePath: legacyDir.path,
          extractedPath: legacyDir.path,
        ),
        media,
      );

      expect(result.entries, hasLength(1));
      final entry = result.entries.single;
      expect(entry.title, '保留日记');
      expect(entry.notebooks, ['有效分类']);
      expect(entry.tags, ['有效标签']);
      expect(_lines(entry), ['正文', '[图]', '[---]', '2024-02-29 08:31', '有效评论']);
    });

    test('skips Tianyue shared seed node_id when deriving plaintext DB '
        'identity to avoid cross-database sourceKey collisions', () {
      const sharedSeedNodeId = 'b53f4da2-e6c9-4d6c-be6d-6eca66d3503b';

      File makeDb(
        String name, {
        required String? diaryNodeId,
        required int createAt,
      }) {
        final path = p.join(temp.path, name);
        sqlite3.open(path)
          ..execute(
            'CREATE TABLE feels (id INTEGER PRIMARY KEY, feel_type INTEGER, '
            'node_id TEXT, create_at INTEGER)',
          )
          ..execute('INSERT INTO feels VALUES (1, 0, ?, ?)', [
            sharedSeedNodeId,
            createAt,
          ])
          ..execute(
            'CREATE TABLE diaries (id INTEGER PRIMARY KEY, title TEXT, '
            'content TEXT, diary_at INTEGER, create_at INTEGER, node_id TEXT)',
          )
          ..execute('INSERT INTO diaries VALUES (1, ?, ?, ?, ?, ?)', [
            name,
            '[{"insert":"$name\\n"}]',
            _dateSec,
            createAt,
            diaryNodeId,
          ])
          ..close();
        return File(path);
      }

      // 1. feels 都是共享固定 seed node_id 时，应读取 diaries 的真实设备 node_id。
      final devA = makeDb(
        'seed_dev_a.sqlite',
        diaryNodeId: 'real-device-a',
        createAt: _dateSec,
      );
      final devB = makeDb(
        'seed_dev_b.sqlite',
        diaryNodeId: 'real-device-b',
        createAt: _dateSec,
      );
      final parsedA = parseTianyueDiaryExport(
        JournalImportInput(filePath: devA.path),
        media,
      );
      final parsedB = parseTianyueDiaryExport(
        JournalImportInput(filePath: devB.path),
        media,
      );
      expect(
        parsedA.entries.single.sourceKey,
        isNot(parsedB.entries.single.sourceKey),
      );

      // 2. 全表都只有共享 seed node_id 时，退回 seed create_at + 日记 create_at，
      //    两个独立库不会因同一固定 seed UUID 撞键。
      final onlySeedA = makeDb(
        'only_seed_a.sqlite',
        diaryNodeId: sharedSeedNodeId,
        createAt: _dateSec,
      );
      final onlySeedB = makeDb(
        'only_seed_b.sqlite',
        diaryNodeId: sharedSeedNodeId,
        createAt: _dateSec + 123,
      );
      final parsedSeedA = parseTianyueDiaryExport(
        JournalImportInput(filePath: onlySeedA.path),
        media,
      );
      final parsedSeedB = parseTianyueDiaryExport(
        JournalImportInput(filePath: onlySeedB.path),
        media,
      );
      expect(
        parsedSeedA.entries.single.sourceKey,
        isNot(parsedSeedB.entries.single.sourceKey),
      );
    });

    test('persists extracted H1 title, asset-resolved mood and coordinate '
        'location end-to-end via JournalImportService', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final appFixture = await BackupTestFixture.create();
      addTearDown(appFixture.dispose);

      final work = Directory(p.join(temp.path, 'e2e_v190'))..createSync();
      final zip =
          (TianyueBackupFixture(work)
                ..feel(
                  1,
                  null,
                  assetPath: 'assets/rivs/feel_weixiao.riv',
                  assetType: 0,
                )
                ..location(1, latitude: 31.2304, longitude: 121.4737, coord: 1)
                ..diary(
                  1,
                  title: '',
                  content: jsonEncode([
                    {'insert': '秋日散步'},
                    {
                      'insert': '\n',
                      'attributes': {'header': 1},
                    },
                    {'insert': '\n梧桐叶落了一地\n'},
                  ]),
                  feelId: 1,
                  locationId: 1,
                  diaryAt: _dateSec,
                ))
              .pack();

      final session = await JournalImportService.prepare(
        database: appFixture.database,
        source: JournalImportSource.tianyueDiary,
        filePath: zip.path,
      );
      try {
        await session.apply(
          database: appFixture.database,
          mode: BackupImportMode.merge,
        );
      } finally {
        await session.dispose();
      }

      final row = await appFixture.database
          .select(appFixture.database.diaries)
          .getSingle();
      expect(row.title, '秋日散步');
      expect(row.contentText, '梧桐叶落了一地');

      final meta = jsonDecode(row.metadata) as Map<String, Object?>;
      final context = meta['context'] as Map<String, Object?>;
      expect(context['moodEmoji'], isA<String>());
      expect((context['moodEmoji'] as String).isNotEmpty, isTrue);
      expect(context['location'], '31.2304, 121.4737');
      final geo = context['geo'] as Map<String, Object?>;
      expect(geo['latitude'], closeTo(31.2304, 1e-6));
      expect(geo['longitude'], closeTo(121.4737, 1e-6));
      final importInfo = meta['import'] as Map<String, Object?>;
      expect(importInfo['details'], {'mood': '微笑', 'feelType': 1});
    });

    test(
      'preserves legacy diaryId when re-importing a plaintext DB previously '
      'imported under shared seed node_id without colliding with independent DBs',
      () async {
        TestWidgetsFlutterBinding.ensureInitialized();
        final appFixture = await BackupTestFixture.create();
        addTearDown(appFixture.dispose);

        const sharedSeedNodeId = 'b53f4da2-e6c9-4d6c-be6d-6eca66d3503b';
        final legacyScope = tianyueDatabaseScopeHash('node', sharedSeedNodeId);
        final legacySourceKey = '$legacyScope:1';
        final legacyDiaryId = journalImportDiaryId(
          JournalImportSource.tianyueDiary,
          legacySourceKey,
        );

        // 模拟升级前已导入过的旧记录（共享种子 node_id 生成的 diaryId，缺标题/心情/定位）。
        await appFixture.database
            .into(appFixture.database.diaries)
            .insert(
              DiariesCompanion.insert(
                diaryId: legacyDiaryId,
                title: const Value(''),
                content: '[{"insert":"秋日散步\\n旧正文\\n"}]',
                contentText: '秋日散步\n旧正文',
                metadata: Value(
                  jsonEncode({
                    'schemaVersion': 1,
                    'import': {
                      'source': JournalImportSource.tianyueDiary.name,
                      'sourceKey': legacySourceKey,
                    },
                  }),
                ),
                createdAt: DateTime(2024, 2, 29, 8, 30),
                updatedAt: DateTime(2024, 2, 29, 8, 30),
              ),
            );

        File buildPlainDb(
          String name, {
          required String diaryNodeId,
          required int diaryAt,
          required String h1Title,
          required String bodyText,
        }) {
          final path = p.join(temp.path, name);
          sqlite3.open(path)
            ..execute(
              'CREATE TABLE feels (id INTEGER PRIMARY KEY, feel_type INTEGER, '
              'title TEXT, asset_path TEXT, asset_type INTEGER, node_id TEXT, '
              'create_at INTEGER)',
            )
            ..execute('INSERT INTO feels VALUES (1, NULL, NULL, ?, 0, ?, ?)', [
              'assets/rivs/feel_kaixin.riv',
              sharedSeedNodeId,
              diaryAt,
            ])
            ..execute(
              'CREATE TABLE locations (id INTEGER PRIMARY KEY, title TEXT, '
              'province TEXT, city TEXT, district TEXT, latitude REAL, '
              'longitude REAL, coord INTEGER)',
            )
            ..execute(
              'INSERT INTO locations VALUES (1, NULL, NULL, NULL, NULL, ?, ?, 1)',
              [31.2304, 121.4737],
            )
            ..execute(
              'CREATE TABLE diaries (id INTEGER PRIMARY KEY, title TEXT, '
              'content TEXT, feel_id INTEGER, location_id INTEGER, '
              'diary_at INTEGER, create_at INTEGER, update_at INTEGER, '
              'node_id TEXT)',
            )
            ..execute(
              'INSERT INTO diaries VALUES (1, ?, ?, 1, 1, ?, ?, ?, ?)',
              [
                '',
                jsonEncode([
                  {'insert': h1Title},
                  {
                    'insert': '\n',
                    'attributes': {'header': 1},
                  },
                  {'insert': '$bodyText\n'},
                ]),
                diaryAt,
                diaryAt,
                diaryAt + 60,
                diaryNodeId,
              ],
            )
            ..close();
          return File(path);
        }

        final originalDb = buildPlainDb(
          'legacy_reimport.sqlite',
          diaryNodeId: 'real-device-a',
          diaryAt: _dateSec,
          h1Title: '秋日散步',
          bodyText: '修复后正文',
        );

        // 1. 重导原文件走 merge：识别为已存在并跳过，不插副本。
        final mergeSession = await JournalImportService.prepare(
          database: appFixture.database,
          source: JournalImportSource.tianyueDiary,
          filePath: originalDb.path,
        );
        try {
          expect(mergeSession.preview.diaryCount, 1);
          expect(mergeSession.preview.existingDiaryCount, 1);
          final res = await mergeSession.apply(
            database: appFixture.database,
            mode: BackupImportMode.merge,
          );
          expect(res.addedDiaries, 0);
          expect(res.skippedDiaries, 1);
        } finally {
          await mergeSession.dispose();
        }

        // 2. 重导原文件走 mergeOverwrite：原地更新旧记录，补齐标题、心情与定位。
        final overwriteSession = await JournalImportService.prepare(
          database: appFixture.database,
          source: JournalImportSource.tianyueDiary,
          filePath: originalDb.path,
        );
        try {
          expect(overwriteSession.preview.existingDiaryCount, 1);
          final res = await overwriteSession.apply(
            database: appFixture.database,
            mode: BackupImportMode.mergeOverwrite,
          );
          expect(res.addedDiaries, 0);
          expect(res.replacedDiaries, 1);
        } finally {
          await overwriteSession.dispose();
        }

        var rows = await appFixture.database
            .select(appFixture.database.diaries)
            .get();
        expect(rows, hasLength(1));
        expect(rows.single.diaryId, legacyDiaryId);
        expect(rows.single.title, '秋日散步');
        expect(rows.single.contentText, '修复后正文');
        final updatedMeta =
            jsonDecode(rows.single.metadata) as Map<String, Object?>;
        final updatedContext = updatedMeta['context'] as Map<String, Object?>;
        expect((updatedContext['moodEmoji'] as String).isNotEmpty, isTrue);
        expect(updatedContext['location'], '31.2304, 121.4737');

        // 3. 导入另一份独立的明文库（同样含共享种子 node_id 且同 id=1，但时间不同）：
        //    不得误匹配旧记录，应按新作用域键新增为第二篇日记。
        final independentDb = buildPlainDb(
          'independent_plain.sqlite',
          diaryNodeId: 'real-device-b',
          diaryAt: _dateSec + 3600,
          h1Title: '独立库日记',
          bodyText: '来自另一台设备',
        );
        final independentSession = await JournalImportService.prepare(
          database: appFixture.database,
          source: JournalImportSource.tianyueDiary,
          filePath: independentDb.path,
        );
        try {
          expect(independentSession.preview.diaryCount, 1);
          expect(independentSession.preview.existingDiaryCount, 0);
          final res = await independentSession.apply(
            database: appFixture.database,
            mode: BackupImportMode.mergeOverwrite,
          );
          expect(res.addedDiaries, 1);
          expect(res.replacedDiaries, 0);
        } finally {
          await independentSession.dispose();
        }

        rows = await appFixture.database
            .select(appFixture.database.diaries)
            .get();
        expect(rows, hasLength(2));
        expect(rows.map((r) => r.title).toSet(), {'秋日散步', '独立库日记'});
      },
    );

    test('keeps Markdown and TextBundle H1 intact when referencing full-document '
        'link definitions (attachments, images or web links)', () {
      final mdDir = _writeTree(temp, 'md_ref_h1', {
        // 引用后文定义的本地 PDF：必须保留在正文并成功转成附件，不得被静默丢弃。
        'TYDiaryExport-md-Phone-v1.9.0-20260401/20240229083000.md':
            '# [说明书][pdf]\n\n正文内容\n\n[pdf]: assets/guide.pdf\n',
        // 引用后文定义的图片：必须保留在正文并转成图片块。
        'TYDiaryExport-md-Phone-v1.9.0-20260401/20240229093000.md':
            '# ![封面][img]\n\n正文\n\n[img]: assets/p.jpg\n',
        // 引用后文定义的网页链接与行内网页链接：必须保留在正文，避免丢失 URL。
        'TYDiaryExport-md-Phone-v1.9.0-20260401/20240229103000.md':
            '# [活动报名][web]\n\n周六集合\n\n[web]: https://example.com/signup\n',
        'TYDiaryExport-md-Phone-v1.9.0-20260401/20240229113000.md':
            '# [活动主页](https://example.com/home)\n\n简介\n',
        // 代码围栏里的假定义不算引用定义，普通字面量括号标题仍正常提取。
        'TYDiaryExport-md-Phone-v1.9.0-20260401/20240229123000.md':
            '# 笔记[1][2]\n\n```\n[2]: assets/guide.pdf\n```\n',
        'TYDiaryExport-md-Phone-v1.9.0-20260401/assets/guide.pdf': _pdf,
        'TYDiaryExport-md-Phone-v1.9.0-20260401/assets/p.jpg': _jpeg,
      });

      final mdRes = parseTianyueDiaryExport(
        JournalImportInput(filePath: mdDir.path, extractedPath: mdDir.path),
        media,
      );
      expect(mdRes.missingMediaCount, 0);
      expect(mdRes.entries, hasLength(5));

      expect(mdRes.entries[0].title, '');
      expect(_lines(mdRes.entries[0]), ['[attachment]', '', '正文内容']);

      expect(mdRes.entries[1].title, '');
      expect(_lines(mdRes.entries[1]), ['[图]', '', '正文']);

      expect(mdRes.entries[2].title, '');
      expect(_lines(mdRes.entries[2]), ['活动报名', '', '周六集合']);
      expect(_attributesOf(mdRes.entries[2], '活动报名'), {
        'link': 'https://example.com/signup',
      });

      expect(mdRes.entries[3].title, '');
      expect(_lines(mdRes.entries[3]), ['活动主页', '', '简介']);
      expect(_attributesOf(mdRes.entries[3], '活动主页'), {
        'link': 'https://example.com/home',
      });

      expect(mdRes.entries[4].title, '笔记[1][2]');
      expect(_lines(mdRes.entries[4]), ['[2]: assets/guide.pdf']);

      // TextBundle 中引用式本地 PDF 缺失时，必须保留正文并计入缺失附件数。
      final tbMissingDir = _writeTree(temp, 'tb_ref_missing', {
        'TYDiaryExport-textbundle-Phone-v1.9.0-20260401/20240229083000.textbundle/info.json':
            {
              'version': 2,
              'type': 'net.daringfireball.markdown',
              'creatorIdentifier': 'com.tianyueapp.diary',
            },
        'TYDiaryExport-textbundle-Phone-v1.9.0-20260401/20240229083000.textbundle/text.md':
            '# [说明书][pdf]\n\n正文\n\n[pdf]: assets/missing.pdf\n',
      });
      final tbMissingStaging = Directory(
        p.join(temp.path, 'tb_missing_staging'),
      )..createSync();
      final tbMissingMedia = JournalMediaStager(tbMissingStaging.path);
      final tbRes = parseTianyueDiaryExport(
        JournalImportInput(
          filePath: tbMissingDir.path,
          extractedPath: tbMissingDir.path,
        ),
        tbMissingMedia,
      );
      expect(tbRes.entries.single.title, '');
      expect(tbRes.missingMediaCount, 1);
    });

    test(
      'preserves Quill and HTML leading H1 in body when it contains a valid link',
      () {
        backup.diary(
          1,
          title: '',
          content: jsonEncode([
            {
              'insert': '活动报名',
              'attributes': {'link': 'https://example.com/signup'},
            },
            {
              'insert': '\n',
              'attributes': {'header': 1},
            },
            {'insert': '周六见\n'},
          ]),
          diaryAt: _dateSec,
        );
        final dbEntry = parsePlainDir().entries.single;
        expect(dbEntry.title, '');
        expect(_lines(dbEntry), ['活动报名', '周六见']);
        expect(_attributesOf(dbEntry, '活动报名'), {
          'link': 'https://example.com/signup',
        });
        expect(_lineAttributesFor(dbEntry, '活动报名'), {'header': 1});

        final htmlDir = _writeTree(temp, 'html_link_h1', {
          'TYDiaryExport-html-Phone-v1.9.0-20260401/20240229083000.html':
              '<h1><a href="https://example.com/signup">活动报名</a></h1>'
              '<p>周六见</p>',
        });
        final htmlRes = parseTianyueDiaryExport(
          JournalImportInput(
            filePath: htmlDir.path,
            extractedPath: htmlDir.path,
          ),
          media,
        );
        final htmlEntry = htmlRes.entries.single;
        expect(htmlEntry.title, '');
        expect(_lines(htmlEntry), ['活动报名', '周六见']);
        expect(_attributesOf(htmlEntry, '活动报名'), {
          'link': 'https://example.com/signup',
        });
      },
    );
  });
}
