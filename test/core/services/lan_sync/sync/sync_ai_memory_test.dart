import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/services/ai/memory/ai_memory_types.dart';
import 'package:node_diary/core/services/editing_session_registry.dart';
import 'package:node_diary/core/services/lan_sync/sync/sync_canonical_ai_memory.dart';
import 'package:node_diary/core/services/lan_sync/sync/sync_model.dart';

import '../../../../support/lan_sync_two_devices.dart';

/// AI 记忆局域网同步（格式版本 7，决策 D5）：
/// - 规范记录往返：来源稳定排序、本地 `suspended` 归一为 `active`、不含本地派生统计；
/// - 两台设备各自新增取并集、并发修改按 `updatedAt` 胜出、软删与彻底删除（墓碑）
///   均双向收敛，且同步后 FTS 可立即搜到新同步过来的记忆。
void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  setUp(EditingSessionRegistry.instance.debugReset);

  test(
    'canonical records round-trip with sorted sources and suspended normalized to active',
    () {
      const entityRow = SyncRawAiMemoryEntity(
        localId: 1,
        entityId: 'ent-1',
        kind: 'person',
        name: '小林',
        aliases: '["林远"]',
        relation: '大学同学',
        summary: '一起跑步的朋友',
        status: 'suspended',
        origin: 'diary_inferred',
        pinned: true,
        createdAt: 1700000000,
        updatedAt: 1700000100,
        deletedAt: 1700000150,
      );
      const sourcesUnsorted = <SyncRawAiMemorySource>[
        SyncRawAiMemorySource(
          memoryId: 'ent-1',
          sourceKind: 'message',
          sourceId: 'msg-2',
          quote: '聊到小林',
          createdAt: 1700000050,
        ),
        SyncRawAiMemorySource(
          memoryId: 'ent-1',
          sourceKind: 'diary',
          sourceId: 'd-1',
          quote: '和小林跑步',
          createdAt: 1700000010,
        ),
      ];

      final entRec = syncAiMemoryEntityRecord(entityRow, sourcesUnsorted);
      expect(entRec.key, const SyncKey(SyncEntity.aiMemoryEntity, 'ent-1'));
      final entCols = SyncAiMemoryEntityColumns.fromRecord(entRec);
      expect(entCols.status, 'active', reason: 'suspended 归一为 active');
      expect(entCols.deletedAt?.millisecondsSinceEpoch, 1700000150 * 1000);
      expect(entCols.sources.map((s) => s.sourceKind.value).toList(), <String>[
        'diary',
        'message',
      ]);

      const memRow = SyncRawAiMemory(
        localId: 2,
        memoryId: 'mem-1',
        kind: 'profile',
        entityId: 'ent-1',
        content: '住在杭州西湖区',
        attrs: '{"granularity":"month"}',
        origin: 'diary_inferred',
        authority: 3,
        confidence: 0.85,
        importance: 4,
        status: 'suspended',
        pinned: false,
        sensitive: false,
        validFrom: 1700000000,
        validTo: null,
        observedAt: 1700000050,
        supersededBy: null,
        createdAt: 1700000000,
        updatedAt: 1700000200,
        deletedAt: null,
      );
      final memRec = syncAiMemoryRecord(memRow, sourcesUnsorted);
      expect(memRec.key, const SyncKey(SyncEntity.aiMemory, 'mem-1'));
      final memCols = SyncAiMemoryColumns.fromRecord(memRec);
      expect(memCols.content, '住在杭州西湖区');
      expect(memCols.status, 'active');
      expect(memCols.confidence, 0.85);
      expect(memCols.sources, hasLength(2));
    },
  );

  group('两台设备收敛', () {
    late LanSyncTestDevice a;
    late LanSyncTestDevice b;
    late LanSyncTestClock clock;

    setUp(() async {
      clock = LanSyncTestClock();
      a = await LanSyncTestDevice.create('mem-a', clock: clock);
      b = await LanSyncTestDevice.create('mem-b', clock: clock);
    });

    tearDown(() async {
      await a.dispose();
      await b.dispose();
    });

    Future<void> converge() async {
      final round = await runLanSyncRound(a, b);
      expect(round.initiatorResult?.skipped ?? const [], isEmpty);
      expect(round.responderResult?.skipped ?? const [], isEmpty);
      expect(await a.canonical(), await b.canonical());
      expect((await planLanSyncRound(a, b)).isEmpty, isTrue);
    }

    test(
      'unions new entities and memories, propagates edits, soft-deletes, and purges',
      () async {
        final t1 = DateTime.utc(2026, 11, 20, 10, 0);
        final t2 = DateTime.utc(2026, 11, 20, 10, 5);
        final t3 = DateTime.utc(2026, 11, 20, 10, 10);

        // 1. 两侧各自创建实体与记忆 → 同步后取并集且 B 可直接 FTS 搜到 A 的记忆。
        final entA = await a.db.createAiMemoryEntity(
          kind: AiMemoryEntityKind.person.wire,
          name: '小林',
          origin: AiMemoryOrigin.userWritten.wire,
          now: t1,
        );
        final memA = await a.db.createAiMemory(
          kind: AiMemoryKind.profile.wire,
          entityId: entA,
          content: '住在杭州西湖区，喜欢早起跑步',
          origin: AiMemoryOrigin.userWritten.wire,
          sources: <AiMemorySourceInput>[
            AiMemorySourceInput(
              sourceKind: AiMemorySourceKind.user.wire,
              sourceId: '',
              createdAt: t1,
            ),
          ],
          now: t1,
        );
        final memB = await b.db.createAiMemory(
          kind: AiMemoryKind.preference.wire,
          content: '回复简短，不讲大道理',
          origin: AiMemoryOrigin.userWritten.wire,
          sources: const <AiMemorySourceInput>[],
          now: t1,
        );

        await converge();

        for (final d in [a, b]) {
          expect((await d.db.getAiMemoryEntity(entA))!.name, '小林');
          expect((await d.db.getAiMemory(memA))!.content, '住在杭州西湖区，喜欢早起跑步');
          expect((await d.db.getAiMemory(memB))!.content, '回复简短，不讲大道理');
        }
        // 同步落盘后 FTS 已重建，B 端可搜到 A 端创建的记忆。
        final ftsHits = await b.db.searchAiMemoriesLocal(query: '西湖区');
        expect(ftsHits.map((h) => h.memory.memoryId), contains(memA));

        // 2. 并发修改同一条记忆 → 更新时间较晚的 B 胜出。
        await a.db.updateAiMemory(memA, content: 'A 的较旧修改', now: t2);
        await b.db.updateAiMemory(memA, content: 'B 的较新修改', now: t3);
        await converge();
        for (final d in [a, b]) {
          expect((await d.db.getAiMemory(memA))!.content, 'B 的较新修改');
        }

        // 3. 软删（进入最近删除）双向传播。
        await a.db.updateAiMemory(
          memB,
          status: AiMemoryStatus.deleted.wire,
          logOp: AiMemoryLogOp.delete.wire,
          now: DateTime.utc(2026, 11, 20, 10, 15),
        );
        await converge();
        for (final d in [a, b]) {
          expect(
            (await d.db.getAiMemory(memB))!.status,
            AiMemoryStatus.deleted.wire,
          );
        }

        // 4. 彻底清除（墓碑）双向传播。
        await b.db.purgeAiMemoryNow(memB);
        await converge();
        for (final d in [a, b]) {
          expect(await d.db.getAiMemory(memB), isNull);
        }

        // 5. 实体软删除连同 deletedAt 时间戳双向同步（P2 #19）。
        final delTime = DateTime.utc(2026, 11, 20, 10, 20);
        await a.db.deleteAiMemoryEntity(entA, now: delTime);
        await converge();
        for (final d in [a, b]) {
          final ent = (await d.db.getAiMemoryEntity(entA))!;
          expect(ent.status, AiMemoryStatus.deleted.wire);
          expect(ent.deletedAt?.toUtc(), delTime);
        }
      },
    );
  });
}
