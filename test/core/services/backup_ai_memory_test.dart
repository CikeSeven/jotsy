import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/services/ai/memory/ai_memory_types.dart';
import 'package:node_diary/core/services/backup_import_models.dart';
import 'package:node_diary/core/services/backup_payload.dart';
import 'package:node_diary/core/services/data_archive_service.dart';

import '../../support/backup_test_fixture.dart';

/// AI 记忆 5 张表（实体、记忆、来源、变更日志、整理批次）的完整备份导出、
/// 覆盖恢复、合并导入（含悬空日记来源清理与 FTS 重建）以及日记包隔离测试。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late BackupTestFixture fixture;
  late String diaryId;

  setUp(() async {
    fixture = await BackupTestFixture.create();
    await fixture.seedCurrentData();
    diaryId =
        (await fixture.database.select(fixture.database.diaries).getSingle())
            .diaryId;
  });

  tearDown(() => fixture.dispose());

  AppDatabase db() => fixture.database;

  Future<void> importWith(
    Map<String, Object?> payload,
    BackupImportMode mode,
  ) async {
    final zip = await fixture.writeZip(payload);
    await DataArchiveService.importFromZip(
      database: db(),
      settingsService: fixture.settings,
      zipPath: zip.path,
      mode: mode,
    );
  }

  test(
    'full backup captures and restores all 5 AI memory tables with working FTS',
    () async {
      final entityId = await db().createAiMemoryEntity(
        kind: AiMemoryEntityKind.person.wire,
        name: '小林',
        aliases: const <String>['林远'],
        relation: '同学',
        summary: '一起跑马拉松',
        origin: AiMemoryOrigin.diaryInferred.wire,
        sources: <AiMemorySourceInput>[
          AiMemorySourceInput(
            sourceKind: AiMemorySourceKind.diary.wire,
            sourceId: diaryId,
          ),
        ],
      );
      final memId = await db().createAiMemory(
        kind: AiMemoryKind.event.wire,
        entityId: entityId,
        content: '和小林一起备战杭州半程马拉松',
        origin: AiMemoryOrigin.diaryInferred.wire,
        sources: <AiMemorySourceInput>[
          AiMemorySourceInput(
            sourceKind: AiMemorySourceKind.diary.wire,
            sourceId: diaryId,
            quote: '备战半马',
          ),
        ],
      );
      await db().createAiMemoryRun(statsJson: '{"added":1}', status: 'done');

      final payload = await fixture.capturePayload();

      await db().clearAllAiMemories();
      expect(await db().getAllAiMemories(includeDeleted: true), isEmpty);
      expect(await db().getAllAiMemoryEntities(), isEmpty);

      await importWith(payload, BackupImportMode.replaceAll);

      expect((await db().getAiMemoryEntity(entityId))!.name, '小林');
      expect((await db().getAiMemory(memId))!.content, '和小林一起备战杭州半程马拉松');
      final sources = await db().getAiMemorySources(memId);
      expect(sources, hasLength(1));
      expect(sources.single.sourceId, diaryId);
      final logs = await (db().select(
        db().aiMemoryLogs,
      )..where((t) => t.targetId.equals(memId))).get();
      expect(logs, isNotEmpty);
      expect(await db().getLatestAiMemoryRun(), isNotNull);

      // 恢复后 FTS 索引已自动重建，可直接搜到记忆。
      final hits = await db().searchAiMemoriesLocal(query: '半程马拉松');
      expect(hits.map((h) => h.memory.memoryId), contains(memId));
    },
  );

  test(
    'merge keeps local memories, mergeOverwrite replaces, and drops dangling diary sources',
    () async {
      final sharedId = await db().createAiMemory(
        kind: AiMemoryKind.profile.wire,
        content: '本地版本：住在杭州',
        origin: AiMemoryOrigin.userWritten.wire,
        sources: const <AiMemorySourceInput>[],
      );
      final payload = await fixture.capturePayload();
      final tables = payload['database'] as Map;

      // 文件中修改已有条目的内容，并新增一条带悬空日记来源的记忆。
      final memRows = (tables['aiMemories'] as List).cast<Map>();
      memRows.first['content'] = '备份文件版本：住在苏州';
      memRows.add(<String, Object?>{
        'id': 999,
        'memoryId': 'mem-from-file',
        'kind': 'event',
        'entityId': null,
        'content': '备份里的新增记忆',
        'attrs': '{}',
        'origin': 'user_written',
        'authority': 5,
        'confidence': null,
        'importance': 3,
        'status': 'active',
        'pinned': false,
        'sensitive': false,
        'validFrom': null,
        'validTo': null,
        'observedAt': 1700000000000,
        'supersededBy': null,
        'useCount': 0,
        'lastUsedAt': null,
        'version': 1,
        'createdAt': 1700000000000,
        'updatedAt': 1700000000000,
        'deletedAt': null,
      });
      (tables['aiMemorySources'] as List).add(<String, Object?>{
        'memoryId': 'mem-from-file',
        'sourceKind': 'diary',
        'sourceId': 'non-existent-diary-id',
        'quote': '悬空引用',
        'createdAt': 1700000000000,
      });

      await importWith(payload, BackupImportMode.merge);
      expect((await db().getAiMemory(sharedId))!.content, '本地版本：住在杭州');
      expect((await db().getAiMemory('mem-from-file'))!.content, '备份里的新增记忆');
      // 悬空日记来源已被剔除。
      expect(await db().getAiMemorySources('mem-from-file'), isEmpty);

      await importWith(payload, BackupImportMode.mergeOverwrite);
      expect((await db().getAiMemory(sharedId))!.content, '备份文件版本：住在苏州');
    },
  );

  test('diary packages strictly exclude all AI memory tables', () async {
    await db().createAiMemory(
      kind: AiMemoryKind.profile.wire,
      content: '不应进日记包的记忆',
      origin: AiMemoryOrigin.userWritten.wire,
      sources: const <AiMemorySourceInput>[],
    );
    final package = await BackupPayload.captureDiaries(
      database: db(),
      diaryIds: <String>[diaryId],
    );
    final tables = package.json['database'] as Map;
    expect(tables.containsKey('aiMemoryEntities'), isFalse);
    expect(tables.containsKey('aiMemories'), isFalse);
    expect(tables.containsKey('aiMemorySources'), isFalse);
    expect(tables.containsKey('aiMemoryLogs'), isFalse);
    expect(tables.containsKey('aiMemoryRuns'), isFalse);
  });

  test(
    'inferred memory whose only diary source is missing is deactivated before dangling source cleanup',
    () async {
      final payload = await fixture.capturePayload();
      final tables = payload['database'] as Map;
      (tables['aiMemories'] as List).add(<String, Object?>{
        'id': 888,
        'memoryId': 'mem-dangling-inferred',
        'kind': 'event',
        'entityId': null,
        'content': '仅依赖缺失日记的推断记忆',
        'attrs': '{}',
        'origin': 'diary_inferred',
        'authority': 2,
        'confidence': 0.8,
        'importance': 3,
        'status': 'active',
        'pinned': false,
        'sensitive': false,
        'validFrom': null,
        'validTo': null,
        'observedAt': 1700000000000,
        'supersededBy': null,
        'useCount': 0,
        'lastUsedAt': null,
        'version': 1,
        'createdAt': 1700000000000,
        'updatedAt': 1700000000000,
        'deletedAt': null,
      });
      (tables['aiMemorySources'] as List).add(<String, Object?>{
        'memoryId': 'mem-dangling-inferred',
        'sourceKind': 'diary',
        'sourceId': 'missing-diary-id',
        'quote': '缺失日记摘句',
        'createdAt': 1700000000000,
      });

      // replaceAll 路径：推断记忆因唯一来源缺失被置为 deleted，且悬空来源行被清理。
      await importWith(payload, BackupImportMode.replaceAll);
      final restored = (await db().getAiMemory('mem-dangling-inferred'))!;
      expect(restored.status, AiMemoryStatus.deleted.wire);
      expect(await db().getAiMemorySources('mem-dangling-inferred'), isEmpty);

      // merge 路径同样先判定无源停用再清理悬空来源。
      await db().purgeAiMemoryNow('mem-dangling-inferred');
      await importWith(payload, BackupImportMode.merge);
      final merged = (await db().getAiMemory('mem-dangling-inferred'))!;
      expect(merged.status, AiMemoryStatus.deleted.wire);
      expect(await db().getAiMemorySources('mem-dangling-inferred'), isEmpty);
    },
  );

  test(
    'P2 #8: merging remote ai_memory_runs preserves reports without advancing local watermarks',
    () async {
      final localWatermark = DateTime(2026, 4, 1, 10, 0);
      final remoteWatermark = DateTime(2026, 6, 1, 18, 0);

      await db().createAiMemoryRun(
        runId: 'local-run-1',
        diaryWatermarkTo: localWatermark,
        messageWatermarkTo: localWatermark,
        statsJson: '{"added":1,"diaryCursorId":"local-d1","messageCursorId":7}',
        status: 'done',
        now: localWatermark,
      );

      final payload = await fixture.capturePayload();
      final tables = payload['database'] as Map;
      final runs = (tables['aiMemoryRuns'] as List).cast<Map>();
      runs.add(<String, Object?>{
        'id': 777,
        'runId': 'remote-run-newer',
        'diaryWatermarkFrom': localWatermark.millisecondsSinceEpoch,
        'diaryWatermarkTo': remoteWatermark.millisecondsSinceEpoch,
        'messageWatermarkTo': remoteWatermark.millisecondsSinceEpoch,
        'providerName': 'RemoteHost',
        'model': 'remote-m',
        'stats':
            '{"added":3,"diaryCursorId":"remote-d9","messageCursorId":999}',
        'status': 'done',
        'createdAt': remoteWatermark.millisecondsSinceEpoch,
      });

      await importWith(payload, BackupImportMode.merge);

      // 远端报告本身已合并保留可供查看。
      final allRuns = await db().select(db().aiMemoryRuns).get();
      final importedRun = allRuns
          .where((r) => r.runId == 'remote-run-newer')
          .single;
      expect(importedRun.diaryWatermarkTo, isNull);
      expect(importedRun.messageWatermarkTo, isNull);
      expect(importedRun.stats, isNot(contains('diaryCursorId')));
      expect(importedRun.stats, isNot(contains('messageCursorId')));

      // 本机水位保持 localWatermark，绝不会被较晚的远端报告推进覆盖。
      final wm = await db().getLatestAiMemoryWatermarks();
      expect(wm.diaryWatermarkTo, localWatermark);
      expect(wm.diaryCursorId, 'local-d1');
      expect(wm.messageWatermarkTo, localWatermark);
      expect(wm.messageCursorId, 7);
    },
  );
}
