import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/services/backup_import_models.dart';
import 'package:node_diary/core/services/data_archive_service.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart' as sql;

import '../../support/backup_test_fixture.dart';

/// 引用评论的数据模型编解码、数据库 CRUD、v26→v27 迁移与备份往返。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('DiaryCommentQuote codec', () {
    test('encodes, decodes and normalizes line breaks deterministically', () {
      const quote = DiaryCommentQuote(
        text: '第一行\r\n第二行',
        prefix: '前文 ',
        suffix: ' 后文',
        blockIndex: 2,
        startOffset: 4,
        endOffset: 10,
      );
      final encoded = encodeDiaryCommentQuote(quote);
      expect(encoded, isNotNull);
      final decoded = decodeDiaryCommentQuote(encoded);
      expect(decoded, isNotNull);
      expect(decoded!.text, '第一行\n第二行');
      expect(decoded.prefix, '前文 ');
      expect(decoded.suffix, ' 后文');
      expect(decoded.blockIndex, 2);
      expect(decoded.startOffset, 4);
      expect(decoded.endOffset, 10);
      expect(decoded.singleLineExcerpt, '第一行 第二行');
      expect(normalizeDiaryCommentQuote(encoded), encoded);
    });

    test(
      'rejects blank text, malformed JSON and negative hints gracefully',
      () {
        expect(
          encodeDiaryCommentQuote(const DiaryCommentQuote(text: '   \n\t ')),
          isNull,
        );
        expect(decodeDiaryCommentQuote(null), isNull);
        expect(decodeDiaryCommentQuote(''), isNull);
        expect(decodeDiaryCommentQuote('{bad json'), isNull);
        expect(decodeDiaryCommentQuote('[]'), isNull);
        expect(decodeDiaryCommentQuote('{"text":"   "}'), isNull);

        final parsed = decodeDiaryCommentQuote(
          '{"text":"有效句子","blockIndex":-1,"startOffset":-5,"endOffset":"bad"}',
        );
        expect(parsed, isNotNull);
        expect(parsed!.text, '有效句子');
        expect(parsed.blockIndex, isNull);
        expect(parsed.startOffset, isNull);
        expect(parsed.endOffset, isNull);
      },
    );
  });

  group('DiaryComments database ops with quote', () {
    late AppDatabase db;

    setUp(() {
      db = AppDatabase.forTesting(NativeDatabase.memory());
    });

    tearDown(() async {
      await db.close();
    });

    Future<String> insertDiary() => db.createDiary(
      title: '测试日记',
      contentDocJson: '{"document":{"type":"page","children":[]}}',
      contentText: '今天去了海边看日落',
      metadataJson: '{}',
    );

    test(
      'adds, updates, preserves, clears and restores quoted comments',
      () async {
        final diaryId = await insertDiary();
        const quote = DiaryCommentQuote(
          text: '去了海边',
          prefix: '今天',
          suffix: '看日落',
          blockIndex: 0,
          startOffset: 2,
          endOffset: 6,
        );

        final commentId = await db.addDiaryComment(
          diaryId: diaryId,
          content: '那天的海风很轻',
          quote: quote,
        );

        var rows = await db.watchDiaryComments(diaryId).first;
        expect(rows, hasLength(1));
        expect(rows.single.parsedQuote, quote);
        expect(rows.single.hasQuote, isTrue);

        // 只改留言文字时默认保留原有引用。
        final editedText = await db.updateDiaryComment(
          commentId,
          content: '那天的海风真的很轻',
        );
        expect(editedText, isTrue);
        rows = await db.watchDiaryComments(diaryId).first;
        expect(rows.single.parsedQuote, quote);
        expect(rows.single.editedAt, isNotNull);

        // 无实质改动不记编辑。
        final unchanged = await db.updateDiaryComment(
          commentId,
          content: '那天的海风真的很轻',
          quote: quote,
        );
        expect(unchanged, isFalse);

        // 显式清除引用。
        final cleared = await db.updateDiaryComment(
          commentId,
          content: '那天的海风真的很轻',
          clearQuote: true,
        );
        expect(cleared, isTrue);
        rows = await db.watchDiaryComments(diaryId).first;
        expect(rows.single.parsedQuote, isNull);
        expect(rows.single.hasQuote, isFalse);

        // 删除并撤销恢复仍带回原记录。
        final quoteId2 = await db.addDiaryComment(
          diaryId: diaryId,
          content: '再补一条',
          quote: quote,
        );
        final removed = await db.deleteDiaryComment(quoteId2);
        expect(removed?.parsedQuote, quote);
        await db.restoreDiaryComment(removed!);
        rows = await db.watchDiaryComments(diaryId).first;
        expect(
          rows.firstWhere((r) => r.commentId == quoteId2).parsedQuote,
          quote,
        );

        // 最近留言摘要同样携带引用。
        final summaries = await db.watchRecentDiaryComments(limit: 5).first;
        expect(
          summaries.firstWhere((s) => s.commentId == quoteId2).quote,
          quote,
        );
      },
    );

    test(
      'backup payload round-trips quote and tolerates old backups without quote',
      () async {
        final fixture = await BackupTestFixture.create();
        addTearDown(fixture.dispose);
        await fixture.seedCurrentData();
        final diaryId =
            (await fixture.database
                    .select(fixture.database.diaries)
                    .getSingle())
                .diaryId;
        const quote = DiaryCommentQuote(text: '看日落', prefix: '海边');
        await fixture.database.addDiaryComment(
          diaryId: diaryId,
          content: '好美',
          quote: quote,
        );

        final payload = await fixture.capturePayload();
        await fixture.database.delete(fixture.database.diaryComments).go();
        final zip = await fixture.writeZip(payload);
        await DataArchiveService.importFromZip(
          database: fixture.database,
          settingsService: fixture.settings,
          zipPath: zip.path,
          mode: BackupImportMode.replaceAll,
        );
        final restored = await fixture.database
            .watchDiaryComments(diaryId)
            .first;
        expect(restored, hasLength(1));
        expect(restored.single.parsedQuote, quote);

        // 模拟旧版备份 JSON（不含 quote 字段）：仍能正常恢复。
        final dbMap = Map<String, Object?>.from(
          payload['database']! as Map<String, Object?>,
        );
        final legacyComments = (dbMap['diaryComments']! as List<Object?>).map((
          Object? row,
        ) {
          final copy = Map<String, Object?>.from(row! as Map<String, Object?>);
          copy.remove('quote');
          return copy;
        }).toList();
        final legacyPayload = <String, Object?>{
          ...payload,
          'database': <String, Object?>{
            ...dbMap,
            'diaryComments': legacyComments,
          },
        };
        final legacyZip = await fixture.writeZip(legacyPayload);
        await DataArchiveService.importFromZip(
          database: fixture.database,
          settingsService: fixture.settings,
          zipPath: legacyZip.path,
          mode: BackupImportMode.replaceAll,
        );
        final legacyRestored = await fixture.database
            .watchDiaryComments(diaryId)
            .first;
        expect(legacyRestored, hasLength(1));
        expect(legacyRestored.single.quote, isNull);
      },
    );
  });

  group('schema v26 -> v27 migration', () {
    test(
      'adds nullable quote column to diary_comments without losing rows',
      () async {
        final dir = await Directory.systemTemp.createTemp('jotsy_v27_test_');
        addTearDown(() async {
          if (await dir.exists()) await dir.delete(recursive: true);
        });
        final dbFile = File(p.join(dir.path, 'legacy_v26.sqlite'));

        // 先用最新库建表，再回退成 v26（去掉 quote 列）模拟老版本磁盘库。
        final seed = AppDatabase.openFile(dbFile);
        final diaryId = await seed.createDiary(
          title: '旧日记',
          contentDocJson: '{"document":{"type":"page","children":[]}}',
          contentText: '正文',
          metadataJson: '{}',
        );
        await seed.addDiaryComment(diaryId: diaryId, content: '旧留言');
        await seed.close();

        final raw = sql.sqlite3.open(dbFile.path);
        try {
          raw.execute('ALTER TABLE diary_comments DROP COLUMN quote');
          raw.execute('PRAGMA user_version = 26');
        } finally {
          raw.close();
        }

        final migrated = AppDatabase.openFile(dbFile);
        addTearDown(migrated.close);

        final version = await migrated
            .customSelect('PRAGMA user_version')
            .getSingle();
        expect(version.read<int>('user_version'), migrated.schemaVersion);

        final rows = await migrated.watchDiaryComments(diaryId).first;
        expect(rows, hasLength(1));
        expect(rows.single.content, '旧留言');
        expect(rows.single.quote, isNull);

        // 迁移后可正常写入引用评论。
        const quote = DiaryCommentQuote(text: '正文');
        await migrated.addDiaryComment(
          diaryId: diaryId,
          content: '新引用评论',
          quote: quote,
        );
        final after = await migrated.watchDiaryComments(diaryId).first;
        expect(after, hasLength(2));
        expect(after.last.parsedQuote, quote);
      },
    );
  });
}
