import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/services/editing_session_registry.dart';
import 'package:node_diary/core/services/lan_sync/lan_sync_session.dart';
import 'package:node_diary/core/services/lan_sync/sync/sync_apply.dart';
import 'package:node_diary/core/services/lan_sync/sync/sync_canonical_ai_reply.dart';
import 'package:node_diary/core/services/lan_sync/sync/sync_manifest_builder.dart';
import 'package:node_diary/core/services/lan_sync/sync/sync_model.dart';
import 'package:node_diary/core/services/lan_sync/sync/sync_plan.dart';

import '../../../../support/lan_sync_two_devices.dart';
import '../lan_sync_session_harness.dart';

/// AI 读后回应局域网同步（格式版本 12）：
/// - 规范记录往返（完整字段、可空字段、损坏 JSON 保留原文、非法结构拒收）；
/// - 哈希缓存命中与重算；`diary_id` 为空或 null 的脏行不进入同步清单；
/// - 两台设备各自新增取并集、单条删除经墓碑传播、删除后撤销保留、清空全部 AI 记录传播；
/// - 彻底删除日记时其读后回应一并删除并双向传播；
/// - 日记复活（改正文 / 新增留言）时带回保留侧原有读后回应；
/// - 一侧彻底删除日记、另一侧仅新增读后回应时不复活日记，随日记删除一并丢弃；
/// - 悬空读后回应清理；与同表 `recap` 互不干扰且同 id 碰撞不覆写；
/// - 所属日记不存在时写入跳过不落孤儿行；坏记录跳过不回滚同批；同 id 异常按创建时间收敛。
void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  setUp(EditingSessionRegistry.instance.debugReset);

  group('规范记录与边界', () {
    test('格式版本已提升至 12', () {
      expect(kSyncFormatVersion, 12);
    });

    test('完整字段与可空字段往返保持一致并固定 kind=reply 与回顾专属列默认值', () {
      const full = SyncRawAiReply(
        localId: 1,
        resultId: 'reply-1',
        diaryId: 'diary-1',
        content: '听起来今天心情很舒展。',
        personaId: 'warm',
        meta:
            '{"personaName":"温暖倾听者","personaEmoji":"🫶","model":"gpt-5","memoryCount":1,"memoryRefs":[{"memoryId":"m-1","kind":"profile","content":"喜欢海边"}]}',
        createdAt: 1700605000,
      );
      final record = syncAiReplyRecord(full);
      expect(record.key, const SyncKey(SyncEntity.aiReply, 'reply-1'));

      final columns = SyncAiReplyColumns.fromRecord(record);
      expect(columns.resultId, 'reply-1');
      expect(columns.diaryId, 'diary-1');
      expect(columns.content, '听起来今天心情很舒展。');
      expect(columns.personaId, 'warm');
      expect(
        columns.meta,
        '{"memoryCount":1,"memoryRefs":[{"content":"喜欢海边","kind":"profile","memoryId":"m-1"}],"model":"gpt-5","personaEmoji":"🫶","personaName":"温暖倾听者"}',
      );
      expect(columns.createdAt.millisecondsSinceEpoch, 1700605000 * 1000);

      final companion = columns.toCompanion();
      expect(companion.kind.value, AiResultKind.reply);
      expect(companion.diaryId.value, 'diary-1');
      expect(companion.periodStart.value, isNull);
      expect(companion.periodEnd.value, isNull);
      expect(companion.scope.value, '{}');
      expect(companion.title.value, '');

      const minimal = SyncRawAiReply(
        localId: 2,
        resultId: 'reply-2',
        diaryId: 'diary-2',
        content: '简短回应',
        personaId: null,
        meta: 'not-valid-json',
        createdAt: 1700606000,
      );
      final minimalRec = syncAiReplyRecord(minimal);
      final minimalCols = SyncAiReplyColumns.fromRecord(minimalRec);
      expect(minimalCols.personaId, isNull);
      // 非 JSON 对象原文保留，写回后再规范化逐字节一致。
      expect(minimalCols.meta, 'not-valid-json');
      final roundTrip = syncAiReplyRecord(
        SyncRawAiReply(
          localId: 9,
          resultId: minimalCols.resultId,
          diaryId: minimalCols.diaryId,
          content: minimalCols.content,
          personaId: minimalCols.personaId,
          meta: minimalCols.meta,
          createdAt: minimalCols.createdAt.millisecondsSinceEpoch ~/ 1000,
        ),
      );
      expect(roundTrip.hashes, minimalRec.hashes);
    });

    test('实体不符、空 id、空 diaryId 或字段类型非法时抛出异常', () {
      const validKey = SyncKey(SyncEntity.aiReply, 'reply-1');
      final validMain = <String, Object?>{
        'diaryId': 'diary-1',
        'content': 'C',
        'personaId': null,
        'meta': <String, Object?>{},
        'createdAt': 1700000000000,
      };
      expect(
        () => SyncAiReplyColumns.fromRecord(
          SyncRecord(const SyncKey(SyncEntity.aiRecap, 'reply-1'), {
            SyncFacet.main: validMain,
          }),
        ),
        throwsArgumentError,
      );
      expect(
        () => SyncAiReplyColumns.fromRecord(
          SyncRecord(const SyncKey(SyncEntity.aiReply, ''), {
            SyncFacet.main: validMain,
          }),
        ),
        throwsFormatException,
      );
      expect(
        () => SyncAiReplyColumns.fromRecord(
          SyncRecord(validKey, {
            SyncFacet.main: <String, Object?>{...validMain, 'diaryId': ''},
          }),
        ),
        throwsFormatException,
      );
      expect(
        () => SyncAiReplyColumns.fromRecord(
          SyncRecord(validKey, {
            SyncFacet.main: <String, Object?>{...validMain, 'diaryId': null},
          }),
        ),
        throwsFormatException,
      );
      expect(
        () => SyncAiReplyColumns.fromRecord(
          SyncRecord(validKey, {
            SyncFacet.main: <String, Object?>{...validMain, 'createdAt': 'bad'},
          }),
        ),
        throwsFormatException,
      );
      expect(
        () => SyncAiReplyColumns.fromRecord(
          SyncRecord(validKey, {
            SyncFacet.main: <String, Object?>{
              ...validMain,
              'meta': <int>[1, 2],
            },
          }),
        ),
        throwsFormatException,
      );
    });

    test('哈希缓存对未变更的回应命中并在内容变更后重算', () {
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
        aiReplies: <SyncRawAiReply>[
          SyncRawAiReply(
            localId: 1,
            resultId: 'reply-cache',
            diaryId: 'd-1',
            content: content,
            personaId: 'warm',
            meta: '{"model":"gpt-5"}',
            createdAt: 1700090000,
          ),
        ],
      );

      final first = syncObserveRows(snapshotWith('初版回应'));
      expect(first.cacheHits, 0);
      expect(first.cacheMisses, 1);

      final second = syncObserveRows(snapshotWith('初版回应'), cache: first.cache);
      expect(second.cacheHits, 1);
      expect(second.cacheMisses, 0);
      expect(
        second.observation.manifest[const SyncKey(
          SyncEntity.aiReply,
          'reply-cache',
        )],
        first.observation.manifest[const SyncKey(
          SyncEntity.aiReply,
          'reply-cache',
        )],
      );

      final third = syncObserveRows(snapshotWith('改过的回应'), cache: second.cache);
      expect(third.cacheHits, 0);
      expect(third.cacheMisses, 1);
      expect(
        third.observation.manifest[const SyncKey(
          SyncEntity.aiReply,
          'reply-cache',
        )],
        isNot(
          first.observation.manifest[const SyncKey(
            SyncEntity.aiReply,
            'reply-cache',
          )],
        ),
      );
    });
  });

  group('两台设备收敛与从属语义', () {
    late LanSyncTestDevice a;
    late LanSyncTestDevice b;
    late LanSyncTestClock clock;

    setUp(() async {
      clock = LanSyncTestClock();
      a = await LanSyncTestDevice.create('reply-a', clock: clock);
      b = await LanSyncTestDevice.create('reply-b', clock: clock);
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

    Future<String> seedDiary(LanSyncTestDevice d, String title) =>
        d.db.createDiary(
          title: title,
          contentDocJson: '[{"insert":"$title 正文\\n"}]',
          contentText: '$title 正文',
          metadataJson: '{}',
        );

    Future<Map<String, AiResultRow>> repliesOf(LanSyncTestDevice d) async => {
      for (final row in await d.db.select(d.db.aiResults).get())
        if (row.kind == AiResultKind.reply) row.resultId: row,
    };

    Future<Map<String, AiResultRow>> recapsOf(LanSyncTestDevice d) async => {
      for (final row in await d.db.select(d.db.aiResults).get())
        if (row.kind == AiResultKind.recap) row.resultId: row,
    };

    Future<Set<String>> diaryIdsOf(LanSyncTestDevice d) async => {
      for (final row in await d.db.select(d.db.diaries).get()) row.diaryId,
    };

    test('两侧新增取并集，单条删除经墓碑传播，删除后撤销保持存在，清空全部 AI 记录传播', () async {
      final diaryId = await seedDiary(a, '海边散步');
      await converge();

      final t1 = DateTime.utc(2026, 11, 20, 10);
      final t2 = DateTime.utc(2026, 11, 20, 11);

      final replyA = await a.db.addAiResult(
        kind: AiResultKind.reply,
        diaryId: diaryId,
        content: 'A 设备生成的温暖回应',
        personaId: 'warm',
        metaJson:
            '{"personaName":"温暖倾听者","personaEmoji":"🫶","provider":"OpenAI","model":"gpt-5","memoryCount":1,"memoryRefs":[{"memoryId":"m-1","kind":"profile","content":"爱看海"}]}',
        now: t1,
      );
      final replyB = await b.db.addAiResult(
        kind: AiResultKind.reply,
        diaryId: diaryId,
        content: 'B 设备生成的知心回应',
        personaId: null,
        metaJson: '{"personaName":"知心朋友","personaEmoji":"☕","model":"claude"}',
        now: t2,
      );

      final firstRound = await converge();
      expect(firstRound.initiatorResult!.summary[SyncEntity.aiReply], 1);
      expect(firstRound.responderResult!.summary[SyncEntity.aiReply], 1);

      for (final d in [a, b]) {
        final rows = await repliesOf(d);
        expect(rows.keys, unorderedEquals(<String>[replyA, replyB]));
        expect(rows[replyA]!.diaryId, diaryId);
        expect(rows[replyA]!.content, 'A 设备生成的温暖回应');
        expect(rows[replyA]!.personaId, 'warm');
        expect(rows[replyA]!.createdAt.toUtc(), t1);
        expect(rows[replyB]!.diaryId, diaryId);
        expect(rows[replyB]!.content, 'B 设备生成的知心回应');
        expect(rows[replyB]!.personaId, isNull);
        expect(rows[replyB]!.createdAt.toUtc(), t2);
      }

      // 一侧删除一条回应 → 墓碑传播到另一侧。
      final deleted = await b.db.deleteAiResult(replyA);
      expect(deleted, isNotNull);
      await converge();
      for (final d in [a, b]) {
        expect((await repliesOf(d)).keys, <String>[replyB]);
      }

      // 一侧删除后撤销 → 同步后两侧依然保留。
      final removedB = (await a.db.deleteAiResult(replyB))!;
      await a.db.restoreAiResult(removedB);
      await converge();
      for (final d in [a, b]) {
        expect((await repliesOf(d)).keys, <String>[replyB]);
      }

      // 一侧“清除全部 AI 记录” → 回应清空并同步传播到另一侧。
      await a.db.clearAllAiRecords();
      await converge();
      for (final d in [a, b]) {
        expect(await repliesOf(d), isEmpty);
      }
      // 日记本身完好无损。
      for (final d in [a, b]) {
        expect(await diaryIdsOf(d), <String>{diaryId});
      }
    });

    test('彻底删除日记时其读后回应一并删除并双向传播', () async {
      final diaryId = await seedDiary(a, '待删日记');
      final replyId = await a.db.addAiResult(
        kind: AiResultKind.reply,
        diaryId: diaryId,
        content: '随日记一起同步的回应',
        now: DateTime.utc(2026, 11, 20, 10),
      );
      await converge();
      expect((await repliesOf(b)).keys, <String>[replyId]);

      await a.db.hardDeleteDiary(diaryId);
      await converge();

      for (final d in [a, b]) {
        expect(await diaryIdsOf(d), isEmpty);
        expect(await repliesOf(d), isEmpty);
      }
    });

    test('日记因正文修改复活时，保留侧原本被对方连带删掉的读后回应一并带回', () async {
      final diaryId = await seedDiary(a, '原稿');
      final replyId = await a.db.addAiResult(
        kind: AiResultKind.reply,
        diaryId: diaryId,
        content: '原始读后回应',
        now: DateTime.utc(2026, 11, 20, 10),
      );
      await converge();

      // A 彻底删除日记（连带删掉 replyId，写下日记与回应两枚墓碑）。
      await a.db.hardDeleteDiary(diaryId);
      // B 修改了日记正文 → 同步时日记在 B 侧复活。
      await b.db.updateDiary(
        diaryId: diaryId,
        title: '改过的新标题',
        contentDocJson: '[{"insert":"B 修改了正文\\n"}]',
        contentText: 'B 修改了正文',
        metadataJson: '{}',
      );

      await converge();
      for (final d in [a, b]) {
        expect(await diaryIdsOf(d), <String>{diaryId});
        expect((await repliesOf(d)).keys, <String>[replyId]);
        expect((await repliesOf(d))[replyId]!.content, '原始读后回应');
      }
    });

    test('日记因新增留言复活时，保留侧原有的读后回应也一并带回', () async {
      final diaryId = await seedDiary(a, '留言复活的日记');
      final replyId = await a.db.addAiResult(
        kind: AiResultKind.reply,
        diaryId: diaryId,
        content: '原有读后回应',
        now: DateTime.utc(2026, 11, 20, 10),
      );
      await converge();

      // A 彻底删除日记（连带删掉 replyId）。
      await a.db.hardDeleteDiary(diaryId);
      // B 给日记新增一条留言（未改日记本身），留言复活日记。
      final commentId = await b.db.addDiaryComment(
        diaryId: diaryId,
        content: '补记一条留言',
      );

      await converge();
      for (final d in [a, b]) {
        expect(await diaryIdsOf(d), <String>{diaryId});
        expect((await repliesOf(d)).keys, <String>[replyId]);
        final comments = await d.db.watchDiaryComments(diaryId).first;
        expect(comments.map((c) => c.commentId), <String>[commentId]);
      }
    });

    test('一侧彻底删除日记，另一侧未改日记仅新增读后回应时：不复活日记，回应随日记删除一并丢弃', () async {
      final diaryId = await seedDiary(a, '准备彻底删除的日记');
      final oldReplyId = await a.db.addAiResult(
        kind: AiResultKind.reply,
        diaryId: diaryId,
        content: '旧回应',
        now: DateTime.utc(2026, 11, 20, 9),
      );
      await converge();

      // A 彻底删除日记（连带删 oldReplyId）。
      await a.db.hardDeleteDiary(diaryId);
      // B 未改日记正文也未新增留言，仅新增了一条 AI 读后回应。
      await b.db.addAiResult(
        kind: AiResultKind.reply,
        diaryId: diaryId,
        content: 'B 侧后生成的新回应',
        now: DateTime.utc(2026, 11, 20, 12),
      );

      await converge();
      for (final d in [a, b]) {
        expect(await diaryIdsOf(d), isEmpty);
        expect(await repliesOf(d), isEmpty);
      }
      expect(oldReplyId, isNotEmpty);
    });

    test('悬空读后回应与无 diaryId 的脏行不传播给对方', () async {
      // 写入一条指向不存在日记的悬空 reply 与一条 diaryId 为 null 的脏行。
      await a.db
          .into(a.db.aiResults)
          .insert(
            AiResultsCompanion.insert(
              resultId: 'orphan-reply',
              kind: AiResultKind.reply,
              diaryId: const Value<String?>('missing-diary'),
              content: '孤儿回应',
              createdAt: DateTime.utc(2026, 11, 20, 10),
            ),
          );
      await a.db
          .into(a.db.aiResults)
          .insert(
            AiResultsCompanion.insert(
              resultId: 'null-diary-reply',
              kind: AiResultKind.reply,
              diaryId: const Value<String?>(null),
              content: '无 diaryId 脏行',
              createdAt: DateTime.utc(2026, 11, 20, 11),
            ),
          );

      // diaryId 为 null 的脏行不进入清单。
      final rowsA = await a.db.readSyncRows();
      expect(rowsA.aiReplies.map((r) => r.resultId), <String>['orphan-reply']);

      await converge();
      // B 不会收到任何孤儿回应或脏行，A 上的孤儿回应也被悬空引用校验清理。
      expect(await repliesOf(b), isEmpty);
      expect((await repliesOf(a)).keys, <String>['null-diary-reply']);
    });

    test('删除读后回应不波及同表回顾，同 id 异常差异按创建时间较新者收敛', () async {
      final diaryId = await seedDiary(a, '同表测试');
      final recapId = await a.db.addAiResult(
        kind: AiResultKind.recap,
        title: '本周回顾',
        content: '回顾正文',
        now: DateTime.utc(2026, 11, 20, 8),
      );
      await converge();

      // 两侧异常构造同 id 的 reply，按 createdAt 较新者收敛。
      await a.db
          .into(a.db.aiResults)
          .insert(
            AiResultsCompanion.insert(
              resultId: 'same-reply-id',
              kind: AiResultKind.reply,
              diaryId: Value<String?>(diaryId),
              content: '较早的异常回应',
              createdAt: DateTime.utc(2026, 11, 20, 9),
            ),
          );
      await b.db
          .into(b.db.aiResults)
          .insert(
            AiResultsCompanion.insert(
              resultId: 'same-reply-id',
              kind: AiResultKind.reply,
              diaryId: Value<String?>(diaryId),
              content: '较晚的异常回应',
              createdAt: DateTime.utc(2026, 11, 20, 12),
            ),
          );

      await converge();
      for (final d in [a, b]) {
        expect((await repliesOf(d))['same-reply-id']!.content, '较晚的异常回应');
        expect((await recapsOf(d)).keys, <String>[recapId]);
      }

      // 删除该读后回应，同表回顾完好无损。
      await b.db.deleteAiResult('same-reply-id');
      await converge();
      for (final d in [a, b]) {
        expect(await repliesOf(d), isEmpty);
        expect((await recapsOf(d)).keys, <String>[recapId]);
      }
    });

    test('所属日记缺失、撞上同 id 的 recap 或坏记录均跳过且不回滚同批其他回应', () async {
      final diaryId = await seedDiary(b, '已存在的日记');
      // 本机先存在一条同 id 的 recap 行（模拟极端异常数据碰撞）。
      await b.db
          .into(b.db.aiResults)
          .insert(
            AiResultsCompanion.insert(
              resultId: 'collide-id',
              kind: AiResultKind.recap,
              title: const Value<String>('本地回顾'),
              content: '本地回顾不能被回应覆写',
              createdAt: DateTime.utc(2026, 11, 20, 8),
            ),
          );

      final goodRecord = SyncRecord(
        const SyncKey(SyncEntity.aiReply, 'good-reply'),
        <String, Object?>{
          SyncFacet.main: <String, Object?>{
            'diaryId': diaryId,
            'content': '应当成功落库',
            'personaId': 'warm',
            'meta': <String, Object?>{'model': 'gpt-5'},
            'createdAt': DateTime.utc(2026, 11, 20, 10).millisecondsSinceEpoch,
          },
        },
      );
      final missingDiaryRecord = SyncRecord(
        const SyncKey(SyncEntity.aiReply, 'missing-diary-reply'),
        <String, Object?>{
          SyncFacet.main: <String, Object?>{
            'diaryId': 'non-existent-diary',
            'content': '不应落成孤儿回应',
            'personaId': null,
            'meta': <String, Object?>{},
            'createdAt': DateTime.utc(2026, 11, 20, 10).millisecondsSinceEpoch,
          },
        },
      );
      final collideRecord = SyncRecord(
        const SyncKey(SyncEntity.aiReply, 'collide-id'),
        <String, Object?>{
          SyncFacet.main: <String, Object?>{
            'diaryId': diaryId,
            'content': '不应覆盖本地 recap',
            'personaId': null,
            'meta': <String, Object?>{},
            'createdAt': DateTime.utc(2026, 11, 20, 11).millisecondsSinceEpoch,
          },
        },
      );
      final badRecord = SyncRecord(
        const SyncKey(SyncEntity.aiReply, 'bad-reply'),
        <String, Object?>{
          SyncFacet.main: <String, Object?>{
            'diaryId': '',
            'content': '坏记录',
            'personaId': null,
            'meta': <String, Object?>{},
            'createdAt': DateTime.utc(2026, 11, 20, 12).millisecondsSinceEpoch,
          },
        },
      );

      final result = await b.applier.apply(
        SyncSidePlan(
          writes: <SyncWrite>[
            SyncWrite(key: badRecord.key, expected: null, record: badRecord),
            SyncWrite(
              key: missingDiaryRecord.key,
              expected: null,
              record: missingDiaryRecord,
            ),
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
          SyncApplySkip(
            missingDiaryRecord.key,
            SyncSkipReason.missingDependency,
          ),
          SyncApplySkip(collideRecord.key, SyncSkipReason.missingDependency),
        ]),
      );
      // 合法回应正常落库。
      expect((await repliesOf(b)).keys, <String>['good-reply']);
      // 碰撞的本地 recap 完好无损。
      final keptRecap = (await recapsOf(b))['collide-id']!;
      expect(keptRecap.kind, AiResultKind.recap);
      expect(keptRecap.content, '本地回顾不能被回应覆写');
    });

    test('日记删除因前置条件被跳过时，关联回应（含原有与新增）一并跳过并在下轮随日记恢复', () async {
      final diaryId = await seedDiary(a, '置顶保住的日记');
      final oldReplyId = await a.db.addAiResult(
        kind: AiResultKind.reply,
        diaryId: diaryId,
        content: '原有读后回应',
        now: DateTime.utc(2026, 11, 20, 9),
      );
      await converge();

      // A 彻底删除日记（连带删 oldReplyId），B 新增一条回应。
      await a.db.hardDeleteDiary(diaryId);
      final newReplyId = await b.db.addAiResult(
        kind: AiResultKind.reply,
        diaryId: diaryId,
        content: 'B 新增的读后回应',
        now: DateTime.utc(2026, 11, 20, 12),
      );

      // 规划完成：计划要求 B 删除日记以及两条回应。
      final plan = await planLanSyncRound(a, b);
      expect(
        plan.remote.writes.where((w) => w.record == null).map((w) => w.key),
        containsAll(<SyncKey>[
          SyncKey(SyncEntity.diary, diaryId),
          SyncKey(SyncEntity.aiReply, oldReplyId),
          SyncKey(SyncEntity.aiReply, newReplyId),
        ]),
      );

      // 计划生成后、写库前，B 置顶了这篇日记。
      await b.db.pinDiary(diaryId);

      // B 执行写库：日记删除前置条件不符被跳过，两条关联回应的删除随之跳过。
      final applied = await b.applier.apply(plan.remote);
      expect(applied.status, SyncApplyStatus.applied);
      expect(
        applied.skipped,
        containsAll(<SyncApplySkip>[
          SyncApplySkip(
            SyncKey(SyncEntity.diary, diaryId),
            SyncSkipReason.precondition,
          ),
          SyncApplySkip(
            SyncKey(SyncEntity.aiReply, oldReplyId),
            SyncSkipReason.precondition,
          ),
          SyncApplySkip(
            SyncKey(SyncEntity.aiReply, newReplyId),
            SyncSkipReason.precondition,
          ),
        ]),
      );
      expect(await diaryIdsOf(b), <String>{diaryId});
      expect(
        (await repliesOf(b)).keys,
        unorderedEquals(<String>[oldReplyId, newReplyId]),
      );

      // 下一轮完整同步后：日记在两端恢复并保持置顶，原有和新增两条回应全部保留。
      await converge();
      for (final d in [a, b]) {
        expect(await diaryIdsOf(d), <String>{diaryId});
        final diaryRow = (await d.db.getDiaryWithTagsByDiaryId(diaryId))!.diary;
        expect(diaryRow.isPinned, isTrue);
        expect(
          (await repliesOf(d)).keys,
          unorderedEquals(<String>[oldReplyId, newReplyId]),
        );
      }
    });

    test('两端同秒新增回应，同步后 watchAiRepliesForDiary 展示顺序完全一致', () async {
      final diaryId = await seedDiary(a, '同秒回应排序');
      await converge();

      final sameSecond = DateTime.utc(2026, 11, 20, 12, 0, 0);
      // 刻意让 A 先插入字典序较大的 resultId，B 先插入较小的 resultId，
      // 确保两端本地自增 id 顺序相反。
      await a.db
          .into(a.db.aiResults)
          .insert(
            AiResultsCompanion.insert(
              resultId: 'reply-z',
              kind: AiResultKind.reply,
              diaryId: Value<String?>(diaryId),
              content: '来自 A 的回应',
              createdAt: sameSecond,
            ),
          );
      await b.db
          .into(b.db.aiResults)
          .insert(
            AiResultsCompanion.insert(
              resultId: 'reply-a',
              kind: AiResultKind.reply,
              diaryId: Value<String?>(diaryId),
              content: '来自 B 的回应',
              createdAt: sameSecond,
            ),
          );

      await converge();
      final orderA = (await a.db.watchAiRepliesForDiary(diaryId).first)
          .map((r) => r.resultId)
          .toList();
      final orderB = (await b.db.watchAiRepliesForDiary(diaryId).first)
          .map((r) => r.resultId)
          .toList();
      expect(orderA, <String>['reply-a', 'reply-z']);
      expect(orderB, orderA);
    });
  });

  group('撤销窗口与真实会话并发', () {
    test('A 删除后在撤销窗口内 B 发起同步，A 点撤销并完成写库后，本轮与下轮同步两端均保留回应', () async {
      final clock = LanSyncTestClock();
      final regA = EditingSessionRegistry.forTesting();
      final regB = EditingSessionRegistry.forTesting();
      final a = await LanSyncTestDevice.create(
        'undo-a',
        clock: clock,
        registry: regA,
      );
      final b = await LanSyncTestDevice.create(
        'undo-b',
        clock: clock,
        registry: regB,
      );
      addTearDown(() async {
        await a.dispose();
        await b.dispose();
      });

      final diaryId = await a.db.createDiary(
        title: '撤销窗口日记',
        contentDocJson: '[{"insert":"正文\\n"}]',
        contentText: '正文',
        metadataJson: '{}',
      );
      final replyId = await a.db.addAiResult(
        kind: AiResultKind.reply,
        diaryId: diaryId,
        content: '珍贵的读后回应',
        now: DateTime.utc(2026, 11, 20, 10),
      );
      final init = await runSession(b, a, clock);
      expect(init.initiatorResult.failure, isNull);
      expect(init.responderResult.failure, isNull);
      expect(await b.db.watchAiRepliesForDiary(diaryId).first, hasLength(1));

      // A 删除回应并开启撤销窗口（模拟弹出撤销 SnackBar）。
      final snackLease = regA.beginUndoWindow();
      final removed = (await a.db.deleteAiResult(replyId))!;

      // B 立即发起同步：A 作为响应方在刷新检查点前等待撤销窗口关闭。
      final sessionFuture = runSession(b, a, clock);
      await Future<void>.delayed(const Duration(milliseconds: 60));

      // 用户点击撤销：同步申请恢复写库租约、关闭 SnackBar 窗口、异步写回并释放租约。
      final writeLease = regA.beginUndoWindow();
      snackLease.end();
      await Future<void>.delayed(const Duration(milliseconds: 30));
      await a.db.restoreAiResult(removed);
      writeLease.end();

      final duringUndo = await sessionFuture;
      expect(duringUndo.initiatorResult.failure, isNull);
      expect(duringUndo.responderResult.failure, isNull);
      expect(
        (await a.db.watchAiRepliesForDiary(diaryId).first).map(
          (r) => r.resultId,
        ),
        <String>[replyId],
      );
      expect(
        (await b.db.watchAiRepliesForDiary(diaryId).first).map(
          (r) => r.resultId,
        ),
        <String>[replyId],
      );

      // 再次同步：B 未获得删除墓碑，两端依然保留该回应。
      final nextRound = await runSession(b, a, clock);
      expect(nextRound.initiatorResult.failure, isNull);
      expect(nextRound.responderResult.failure, isNull);
      expect(
        (await a.db.watchAiRepliesForDiary(diaryId).first).map(
          (r) => r.resultId,
        ),
        <String>[replyId],
      );
      expect(
        (await b.db.watchAiRepliesForDiary(diaryId).first).map(
          (r) => r.resultId,
        ),
        <String>[replyId],
      );
    });

    test('撤销窗口超时未关闭时同步推迟（deferred），不向对方传播删除墓碑', () async {
      final clock = LanSyncTestClock();
      final regA = EditingSessionRegistry.forTesting();
      final regB = EditingSessionRegistry.forTesting();
      final a = await LanSyncTestDevice.create(
        'undo-timeout-a',
        clock: clock,
        registry: regA,
        undoWaitTimeout: const Duration(milliseconds: 120),
      );
      final b = await LanSyncTestDevice.create(
        'undo-timeout-b',
        clock: clock,
        registry: regB,
      );
      addTearDown(() async {
        await a.dispose();
        await b.dispose();
      });

      final diaryId = await a.db.createDiary(
        title: '超时推迟日记',
        contentDocJson: '[{"insert":"正文\\n"}]',
        contentText: '正文',
        metadataJson: '{}',
      );
      final replyId = await a.db.addAiResult(
        kind: AiResultKind.reply,
        diaryId: diaryId,
        content: '不应被过早删除的回应',
        now: DateTime.utc(2026, 11, 20, 10),
      );
      await runSession(b, a, clock);

      final lease = regA.beginUndoWindow();
      final removed = (await a.db.deleteAiResult(replyId))!;
      final deferredRun = await runSession(b, a, clock);
      expect(deferredRun.responderResult.failure, LanSyncFailure.deferred);
      expect(deferredRun.initiatorResult.failure, LanSyncFailure.deferred);
      // B 上回应未被删，也没有写墓碑。
      expect(await b.db.watchAiRepliesForDiary(diaryId).first, hasLength(1));

      // 撤销恢复并结束窗口后再次同步，两端仍完整保留。
      await a.db.restoreAiResult(removed);
      lease.end();
      final afterRestore = await runSession(b, a, clock);
      expect(afterRestore.initiatorResult.failure, isNull);
      expect(afterRestore.responderResult.failure, isNull);
      expect(await a.db.watchAiRepliesForDiary(diaryId).first, hasLength(1));
      expect(await b.db.watchAiRepliesForDiary(diaryId).first, hasLength(1));
    });
  });
}
