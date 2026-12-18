import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/services/editing_session_registry.dart';
import 'package:node_diary/core/services/lan_sync/sync/sync_apply.dart';
import 'package:node_diary/core/services/lan_sync/sync/sync_canonical_ai_recap.dart';
import 'package:node_diary/core/services/lan_sync/sync/sync_manifest_builder.dart';
import 'package:node_diary/core/services/lan_sync/sync/sync_model.dart';
import 'package:node_diary/core/services/lan_sync/sync/sync_plan.dart';

import '../../../../support/lan_sync_two_devices.dart';

/// AI 回顾局域网同步（格式版本 8）：
/// - 规范记录往返（完整字段、可空字段、损坏 JSON 保留原文、非法结构拒收）；
/// - 两台设备各自新增取并集、删除经墓碑传播、删除后撤销保留；
/// - 与同表读后回应（`kind = 'reply'`）互不干扰，同 id 碰撞时不覆写；
/// - 哈希缓存命中与重算；非法记录跳过不回滚同批其他记录；同 id 冲突按创建时间收敛。
void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  setUp(EditingSessionRegistry.instance.debugReset);

  group('规范记录与边界', () {
    test('完整字段与可空字段往返保持一致并固定 kind=recap / diaryId=null', () {
      const full = SyncRawAiRecap(
        localId: 1,
        resultId: 'recap-1',
        periodStart: 1700000000,
        periodEnd: 1700604800,
        scope: '{"notebookId":"nb-1","preset":"thisWeek","notebookName":"日常"}',
        title: '2026年11月23日 – 11月29日',
        content: '## 本周小结\n\n过得很充实 [D1]。',
        personaId: 'assistant',
        meta: '{"model":"gpt-5","stats":{"entries":5,"words":1200}}',
        createdAt: 1700605000,
      );
      final record = syncAiRecapRecord(full);
      expect(record.key, const SyncKey(SyncEntity.aiRecap, 'recap-1'));

      final columns = SyncAiRecapColumns.fromRecord(record);
      expect(columns.resultId, 'recap-1');
      expect(columns.periodStart?.millisecondsSinceEpoch, 1700000000 * 1000);
      expect(columns.periodEnd?.millisecondsSinceEpoch, 1700604800 * 1000);
      expect(
        columns.scope,
        '{"notebookId":"nb-1","notebookName":"日常","preset":"thisWeek"}',
      );
      expect(columns.title, '2026年11月23日 – 11月29日');
      expect(columns.content, '## 本周小结\n\n过得很充实 [D1]。');
      expect(columns.personaId, 'assistant');
      expect(
        columns.meta,
        '{"model":"gpt-5","stats":{"entries":5,"words":1200}}',
      );
      expect(columns.createdAt.millisecondsSinceEpoch, 1700605000 * 1000);

      final companion = columns.toCompanion();
      expect(companion.kind.value, AiResultKind.recap);
      expect(companion.diaryId.value, isNull);

      const minimal = SyncRawAiRecap(
        localId: 2,
        resultId: 'recap-2',
        periodStart: null,
        periodEnd: null,
        scope: 'not-valid-json',
        title: '',
        content: '简短回顾',
        personaId: null,
        meta: '[1,2,3]',
        createdAt: 1700606000,
      );
      final minimalRec = syncAiRecapRecord(minimal);
      final minimalCols = SyncAiRecapColumns.fromRecord(minimalRec);
      expect(minimalCols.periodStart, isNull);
      expect(minimalCols.periodEnd, isNull);
      expect(minimalCols.personaId, isNull);
      // 非 JSON 对象原文保留，写回后再规范化逐字节一致。
      expect(minimalCols.scope, 'not-valid-json');
      expect(minimalCols.meta, '[1,2,3]');
      final roundTrip = syncAiRecapRecord(
        SyncRawAiRecap(
          localId: 9,
          resultId: minimalCols.resultId,
          periodStart: null,
          periodEnd: null,
          scope: minimalCols.scope,
          title: minimalCols.title,
          content: minimalCols.content,
          personaId: minimalCols.personaId,
          meta: minimalCols.meta,
          createdAt: minimalCols.createdAt.millisecondsSinceEpoch ~/ 1000,
        ),
      );
      expect(roundTrip.hashes, minimalRec.hashes);
    });

    test('实体不符、空 id 或字段类型非法时抛出异常', () {
      const validKey = SyncKey(SyncEntity.aiRecap, 'recap-1');
      final validMain = <String, Object?>{
        'periodStart': null,
        'periodEnd': null,
        'scope': <String, Object?>{},
        'title': 'T',
        'content': 'C',
        'personaId': null,
        'meta': <String, Object?>{},
        'createdAt': 1700000000000,
      };
      expect(
        () => SyncAiRecapColumns.fromRecord(
          SyncRecord(const SyncKey(SyncEntity.todoFocus, 'recap-1'), {
            SyncFacet.main: validMain,
          }),
        ),
        throwsArgumentError,
      );
      expect(
        () => SyncAiRecapColumns.fromRecord(
          SyncRecord(const SyncKey(SyncEntity.aiRecap, ''), {
            SyncFacet.main: validMain,
          }),
        ),
        throwsFormatException,
      );
      expect(
        () => SyncAiRecapColumns.fromRecord(
          SyncRecord(validKey, {
            SyncFacet.main: <String, Object?>{...validMain, 'createdAt': 'bad'},
          }),
        ),
        throwsFormatException,
      );
      expect(
        () => SyncAiRecapColumns.fromRecord(
          SyncRecord(validKey, {
            SyncFacet.main: <String, Object?>{
              ...validMain,
              'scope': <int>[1, 2],
            },
          }),
        ),
        throwsFormatException,
      );
    });

    test('哈希缓存对未变更的回顾命中并在内容变更后重算', () {
      SyncRawSnapshot snapshotWith(String content) => SyncRawSnapshot(
        diaries: const <SyncRawDiary>[],
        tags: const <SyncRawTag>[],
        diaryTags: const <SyncRawDiaryTag>[],
        notebooks: const <SyncRawNotebook>[],
        memberships: const <SyncRawMembership>[],
        comments: const <SyncRawComment>[],
        templates: const <SyncRawTemplate>[],
        anniversaries: const <SyncRawAnniversary>[],
        dayMoods: const <SyncRawDayMood>[],
        todoLists: const <SyncRawTodoList>[],
        todos: const <SyncRawTodo>[],
        aiRecaps: <SyncRawAiRecap>[
          SyncRawAiRecap(
            localId: 1,
            resultId: 'r-cache',
            periodStart: 1700000000,
            periodEnd: 1700086400,
            scope: '{"preset":"thisWeek"}',
            title: '本周',
            content: content,
            personaId: 'assistant',
            meta: '{"model":"gpt-5"}',
            createdAt: 1700090000,
          ),
        ],
      );

      final first = syncObserveRows(snapshotWith('初版回顾'));
      expect(first.cacheHits, 0);
      expect(first.cacheMisses, 1);

      final second = syncObserveRows(snapshotWith('初版回顾'), cache: first.cache);
      expect(second.cacheHits, 1);
      expect(second.cacheMisses, 0);
      expect(
        second.observation.manifest[const SyncKey(
          SyncEntity.aiRecap,
          'r-cache',
        )],
        first.observation.manifest[const SyncKey(
          SyncEntity.aiRecap,
          'r-cache',
        )],
      );

      final third = syncObserveRows(snapshotWith('改过的回顾'), cache: second.cache);
      expect(third.cacheHits, 0);
      expect(third.cacheMisses, 1);
      expect(
        third.observation.manifest[const SyncKey(
          SyncEntity.aiRecap,
          'r-cache',
        )],
        isNot(
          first.observation.manifest[const SyncKey(
            SyncEntity.aiRecap,
            'r-cache',
          )],
        ),
      );
    });
  });

  group('两台设备收敛', () {
    late LanSyncTestDevice a;
    late LanSyncTestDevice b;
    late LanSyncTestClock clock;

    setUp(() async {
      clock = LanSyncTestClock();
      a = await LanSyncTestDevice.create('recap-a', clock: clock);
      b = await LanSyncTestDevice.create('recap-b', clock: clock);
    });

    tearDown(() async {
      await a.dispose();
      await b.dispose();
    });

    Future<LanSyncRound> converge() async {
      final round = await runLanSyncRound(a, b);
      expect(round.initiatorResult?.skipped ?? const [], isEmpty);
      expect(round.responderResult?.skipped ?? const [], isEmpty);
      expect(await a.canonical(), await b.canonical());
      expect((await planLanSyncRound(a, b)).isEmpty, isTrue);
      return round;
    }

    Future<Map<String, AiResultRow>> recapsOf(LanSyncTestDevice d) async => {
      for (final row in await d.db.select(d.db.aiResults).get())
        if (row.kind == AiResultKind.recap) row.resultId: row,
    };

    Future<Map<String, AiResultRow>> repliesOf(LanSyncTestDevice d) async => {
      for (final row in await d.db.select(d.db.aiResults).get())
        if (row.kind == AiResultKind.reply) row.resultId: row,
    };

    test('两侧新增取并集，删除经墓碑双向传播，删除后撤销保持存在', () async {
      final t1 = DateTime.utc(2026, 11, 20, 10);
      final t2 = DateTime.utc(2026, 11, 27, 10);

      final recapA = await a.db.addAiResult(
        kind: AiResultKind.recap,
        periodStart: DateTime.utc(2026, 11, 16),
        periodEnd: DateTime.utc(2026, 11, 23),
        scopeJson:
            '{"preset":"thisWeek","notebookId":"nb-1","notebookName":"随笔"}',
        title: '2026年11月16日 – 11月22日',
        content: 'A 设备生成的本周回顾 [D1]',
        personaId: 'warm',
        metaJson:
            '{"personaName":"温暖","model":"claude","citations":[{"ref":"D1","id":"d-1","title":"周一日记","date":1700000000000}]}',
        now: t1,
      );
      final recapB = await b.db.addAiResult(
        kind: AiResultKind.recap,
        periodStart: DateTime.utc(2026, 11, 1),
        periodEnd: DateTime.utc(2026, 12, 1),
        scopeJson: '{"preset":"thisMonth"}',
        title: '2026年11月',
        content: 'B 设备生成的本月回顾',
        personaId: null,
        metaJson: '{"model":"gpt-5"}',
        now: t2,
      );

      final firstRound = await converge();
      expect(firstRound.initiatorResult!.summary[SyncEntity.aiRecap], 1);
      expect(firstRound.responderResult!.summary[SyncEntity.aiRecap], 1);

      for (final d in [a, b]) {
        final rows = await recapsOf(d);
        expect(rows.keys, unorderedEquals(<String>[recapA, recapB]));
        expect(rows[recapA]!.title, '2026年11月16日 – 11月22日');
        expect(rows[recapA]!.content, 'A 设备生成的本周回顾 [D1]');
        expect(rows[recapA]!.personaId, 'warm');
        expect(rows[recapA]!.diaryId, isNull);
        expect(rows[recapA]!.periodStart?.toUtc(), DateTime.utc(2026, 11, 16));
        expect(rows[recapA]!.periodEnd?.toUtc(), DateTime.utc(2026, 11, 23));
        expect(rows[recapA]!.createdAt.toUtc(), t1);
        expect(rows[recapB]!.content, 'B 设备生成的本月回顾');
        expect(rows[recapB]!.personaId, isNull);
      }

      // 一侧删除回顾 → 墓碑传播到另一侧。
      final deleted = await b.db.deleteAiResult(recapA);
      expect(deleted, isNotNull);
      await converge();
      for (final d in [a, b]) {
        expect((await recapsOf(d)).keys, <String>[recapB]);
      }

      // 一侧删除后撤销 → 同步后两侧依然保留。
      final removedB = (await a.db.deleteAiResult(recapB))!;
      await a.db.restoreAiResult(removedB);
      await converge();
      for (final d in [a, b]) {
        expect((await recapsOf(d)).keys, <String>[recapB]);
      }

      // 一侧“清除全部 AI 记录” → 回顾清空并同步传播到另一侧。
      await a.db.clearAllAiRecords();
      await converge();
      for (final d in [a, b]) {
        expect(await recapsOf(d), isEmpty);
      }
    });

    test('回顾删除不会波及同表的读后回应', () async {
      final diaryA = await a.db.createDiary(
        title: 'A 的日记',
        contentDocJson: '[{"insert":"内容 A\\n"}]',
        contentText: '内容 A',
        metadataJson: '{}',
      );
      final diaryB = await b.db.createDiary(
        title: 'B 的日记',
        contentDocJson: '[{"insert":"内容 B\\n"}]',
        contentText: '内容 B',
        metadataJson: '{}',
      );
      final replyA = await a.db.addAiResult(
        kind: AiResultKind.reply,
        diaryId: diaryA,
        content: 'A 的单篇读后回应',
        now: DateTime.utc(2026, 11, 20, 8),
      );
      final replyB = await b.db.addAiResult(
        kind: AiResultKind.reply,
        diaryId: diaryB,
        content: 'B 的单篇读后回应',
        now: DateTime.utc(2026, 11, 20, 9),
      );
      final recapA = await a.db.addAiResult(
        kind: AiResultKind.recap,
        title: '本周',
        content: '同步的回顾',
        now: DateTime.utc(2026, 11, 20, 10),
      );

      await converge();

      expect(
        (await repliesOf(a)).keys,
        unorderedEquals(<String>[replyA, replyB]),
      );
      expect(
        (await repliesOf(b)).keys,
        unorderedEquals(<String>[replyA, replyB]),
      );
      expect((await recapsOf(a)).keys, <String>[recapA]);
      expect((await recapsOf(b)).keys, <String>[recapA]);

      // 删除同步过去的回顾，两侧的读后回应完好无损。
      await b.db.deleteAiResult(recapA);
      await converge();
      expect(
        (await repliesOf(a)).keys,
        unorderedEquals(<String>[replyA, replyB]),
      );
      expect(
        (await repliesOf(b)).keys,
        unorderedEquals(<String>[replyA, replyB]),
      );
      expect(await recapsOf(a), isEmpty);
      expect(await recapsOf(b), isEmpty);
    });

    test('同 id 异常差异按创建时间较新者收敛', () async {
      await a.db
          .into(a.db.aiResults)
          .insert(
            AiResultsCompanion.insert(
              resultId: 'same-id',
              kind: AiResultKind.recap,
              title: const Value<String>('旧版本'),
              content: '较早的异常记录',
              createdAt: DateTime.utc(2026, 11, 20, 8),
            ),
          );
      await b.db
          .into(b.db.aiResults)
          .insert(
            AiResultsCompanion.insert(
              resultId: 'same-id',
              kind: AiResultKind.recap,
              title: const Value<String>('新版本'),
              content: '较晚的异常记录',
              createdAt: DateTime.utc(2026, 11, 20, 12),
            ),
          );

      await converge();
      for (final d in [a, b]) {
        final row = (await recapsOf(d))['same-id']!;
        expect(row.title, '新版本');
        expect(row.content, '较晚的异常记录');
      }
    });

    test('坏记录按 invalidRecord 跳过、撞上同 id 的 reply 时不覆写，均不影响同批其他回顾', () async {
      // 本机先存在一条同 id 的 reply 行（模拟极端异常数据碰撞）。
      await b.db
          .into(b.db.aiResults)
          .insert(
            AiResultsCompanion.insert(
              resultId: 'collide-id',
              kind: AiResultKind.reply,
              diaryId: const Value<String?>('d-keep'),
              content: '本地读后回应不能被覆写',
              createdAt: DateTime.utc(2026, 11, 20, 8),
            ),
          );

      final goodRecord = SyncRecord(
        const SyncKey(SyncEntity.aiRecap, 'good-recap'),
        <String, Object?>{
          SyncFacet.main: <String, Object?>{
            'periodStart': null,
            'periodEnd': null,
            'scope': <String, Object?>{'preset': 'thisWeek'},
            'title': '正常回顾',
            'content': '应当成功落库',
            'personaId': null,
            'meta': <String, Object?>{},
            'createdAt': DateTime.utc(2026, 11, 20, 10).millisecondsSinceEpoch,
          },
        },
      );
      final collideRecord = SyncRecord(
        const SyncKey(SyncEntity.aiRecap, 'collide-id'),
        <String, Object?>{
          SyncFacet.main: <String, Object?>{
            'periodStart': null,
            'periodEnd': null,
            'scope': <String, Object?>{},
            'title': '碰撞回顾',
            'content': '不应覆盖本地 reply',
            'personaId': null,
            'meta': <String, Object?>{},
            'createdAt': DateTime.utc(2026, 11, 20, 11).millisecondsSinceEpoch,
          },
        },
      );
      final badRecord = SyncRecord(
        const SyncKey(SyncEntity.aiRecap, 'bad-recap'),
        <String, Object?>{
          SyncFacet.main: <String, Object?>{'createdAt': 'not-a-timestamp'},
        },
      );

      final result = await b.applier.apply(
        SyncSidePlan(
          writes: <SyncWrite>[
            SyncWrite(key: badRecord.key, expected: null, record: badRecord),
            SyncWrite(
              key: collideRecord.key,
              expected: null,
              record: collideRecord,
            ),
            SyncWrite(key: goodRecord.key, expected: null, record: goodRecord),
          ],
          renames: const <SyncTagRenameOp>[],
          mediaNeeded: const <String>[],
          stats: const <SyncEntity, SyncEntityCounts>{},
        ),
      );

      expect(result.status, SyncApplyStatus.applied);
      expect(
        result.skipped,
        unorderedEquals(<SyncApplySkip>[
          SyncApplySkip(badRecord.key, SyncSkipReason.invalidRecord),
          SyncApplySkip(collideRecord.key, SyncSkipReason.missingDependency),
        ]),
      );
      // 合法回顾正常落库。
      expect((await recapsOf(b)).keys, <String>['good-recap']);
      // 碰撞的本地 reply 完好无损。
      final keptReply = (await repliesOf(b))['collide-id']!;
      expect(keptReply.kind, AiResultKind.reply);
      expect(keptReply.content, '本地读后回应不能被覆写');
    });
  });
}
