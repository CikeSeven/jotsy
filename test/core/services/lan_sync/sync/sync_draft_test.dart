import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/services/editing_session_registry.dart';
import 'package:node_diary/core/services/lan_sync/sync/sync_apply.dart';
import 'package:node_diary/core/services/lan_sync/sync/sync_canonical_draft.dart';
import 'package:node_diary/core/services/lan_sync/sync/sync_manifest_builder.dart';
import 'package:node_diary/core/services/lan_sync/sync/sync_model.dart';
import 'package:node_diary/core/services/lan_sync/sync/sync_plan.dart';
import 'package:node_diary/ui/diaries/models/new_diary_draft.dart';

import '../../../../support/lan_sync_two_devices.dart';

/// 草稿箱局域网同步（格式版本 9）：
/// - 规范记录往返（载荷字段、本机标签 id ↔ 标签名、封面与正文媒体路径归一、
///   纯文本标题/正文不改写、坏载荷原文保留、非法记录拒收）；
/// - 哈希缓存命中与标签改名/删除时现算 `tags` 分面即时感知；
/// - 两台设备同步：移动端新建草稿同步到 PC（含媒体传输与不同本机标签 id 映射）、
///   发布后删除经墓碑传播、删除与续写冲突时保留续写版本；
/// - 离线双端改同一草稿正文生成确定性草稿冲突副本、只改标签三方合并、标签改名
///   联动与引用保护、同键不同媒体改键照做；
/// - 非法记录跳过不回滚同批其他记录。
void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  setUp(EditingSessionRegistry.instance.debugReset);

  String blocksWithImage(String imagePath, {String text = '正文'}) =>
      jsonEncode(<String, Object?>{
        'document': <String, Object?>{
          'type': 'page',
          'children': <Object?>[
            <String, Object?>{
              'type': 'paragraph',
              'data': <String, Object?>{
                'delta': <Object?>[
                  <String, Object?>{'insert': text},
                ],
              },
            },
            <String, Object?>{
              'type': 'image',
              'data': <String, Object?>{'url': imagePath},
            },
          ],
        },
      });

  String draftPayloadJson({
    required String title,
    required String contentText,
    required String contentDocJson,
    String? cover,
    List<int> selectedTagIds = const <int>[],
    List<String> notebookIds = const <String>[],
    Map<String, String> notebookChapterIds = const <String, String>{},
    String? moodEmoji,
    String? location,
    Map<String, Object?> extra = const <String, Object?>{},
  }) => jsonEncode(<String, Object?>{
    'title': title,
    'contentDocJson': contentDocJson,
    'contentText': contentText,
    'createdAtOverride': null,
    'cover': cover,
    'metadataJson': '{}',
    'selectedTagIds': selectedTagIds,
    'notebookIds': notebookIds,
    'notebookChapterIds': notebookChapterIds,
    'location': location,
    'locationAddressComponent': null,
    'locationLatitude': null,
    'locationLongitude': null,
    'locationFromAuto': false,
    'locationPrecision': 'township',
    'weather': null,
    'weatherIconCode': null,
    'moodEmoji': moodEmoji,
    'energyLevel': null,
    'capsuleUnlockAt': null,
    'capsulePrecision': null,
    ...extra,
  });

  group('规范记录与边界', () {
    test('完整草稿往返一致：标签按名换算、媒体路径归一、纯文本标题与未知字段原样保留', () {
      const literalPathInTitle =
          '/data/user/0/app/diary_images/media_x/lit.jpg';
      final rawPayload = draftPayloadJson(
        title: literalPathInTitle,
        contentText: '文本里提到 /a/diary_images/media_x/lit.jpg',
        contentDocJson: blocksWithImage(
          'file:///Users/a/diary_images/media_1/pic.jpg',
          text: '草稿正文',
        ),
        cover: r'C:\Users\a\diary_covers\media_2\cov.jpg',
        selectedTagIds: const <int>[10, 20, 999],
        notebookIds: const <String>['nb-1'],
        notebookChapterIds: const <String, String>{'nb-1': 'ch-1'},
        moodEmoji: '😊',
        location: '杭州',
        extra: const <String, Object?>{'futureField': 'keep-me'},
      );
      final row = SyncRawDiaryDraft(
        localId: 1,
        draftId: 'draft-1',
        title: literalPathInTitle,
        contentText: '文本里提到 /a/diary_images/media_x/lit.jpg',
        payload: rawPayload,
        createdAt: 1700000000,
        updatedAt: 1700001000,
      );
      final tagsById = <int, SyncRawTag>{
        10: const SyncRawTag(localId: 10, name: '旅行', color: 0xFF112233),
        20: const SyncRawTag(localId: 20, name: '日记', color: 0xFF445566),
      };

      final record = SyncRecord(const SyncKey(SyncEntity.draft, 'draft-1'), {
        ...syncDraftRowFacets(row),
        SyncFacet.tags: syncDraftTagsFacet(row.payload, tagsById),
      });

      // 媒体键收集包含正文图与封面，不包含纯文本标题里的字面路径。
      expect(record.mediaKeys, <String>{
        'diary_images/media_1/pic.jpg',
        'diary_covers/media_2/cov.jpg',
      });
      final content = record.facets[SyncFacet.content]! as Map<String, Object?>;
      expect(content['title'], literalPathInTitle);
      final normPayload = content['payload']! as Map<String, Object?>;
      expect(normPayload.containsKey('selectedTagIds'), isFalse);
      expect(normPayload['title'], literalPathInTitle);
      expect(normPayload['cover'], 'jotsy-media:diary_covers/media_2/cov.jpg');
      expect(normPayload['futureField'], 'keep-me');
      expect(record.facets[SyncFacet.tags], <String, Object?>{
        'names': <String>['旅行', '日记'],
      });

      // 还原到另一台设备（不同数据根、不同本机标签 id）。
      final columns = SyncDraftColumns.fromRecord(
        record,
        dataRoot: '/home/pc/jotsy_data',
      );
      expect(columns.tagNames, <String>['旅行', '日记']);
      final companion = columns.toCompanion(const <int>[7, 88]);
      final restoredRow = SyncRawDiaryDraft(
        localId: 5,
        draftId: companion.draftId.value,
        title: companion.title.value,
        contentText: companion.contentText.value,
        payload: companion.payload.value,
        createdAt: companion.createdAt.value.millisecondsSinceEpoch ~/ 1000,
        updatedAt: companion.updatedAt.value.millisecondsSinceEpoch ~/ 1000,
      );
      final decodedRestored =
          jsonDecode(restoredRow.payload) as Map<String, Object?>;
      expect(decodedRestored['title'], literalPathInTitle);
      expect(
        decodedRestored['cover'],
        '/home/pc/jotsy_data/diary_covers/media_2/cov.jpg',
      );
      expect(decodedRestored['selectedTagIds'], const <int>[7, 88]);
      expect(decodedRestored['futureField'], 'keep-me');

      final pcTagsById = <int, SyncRawTag>{
        7: const SyncRawTag(localId: 7, name: '旅行', color: 0xFF112233),
        88: const SyncRawTag(localId: 88, name: '日记', color: 0xFF445566),
      };
      final roundTrip = SyncRecord(const SyncKey(SyncEntity.draft, 'draft-1'), {
        ...syncDraftRowFacets(restoredRow),
        SyncFacet.tags: syncDraftTagsFacet(restoredRow.payload, pcTagsById),
      });
      expect(roundTrip.hashes, record.hashes);
      expect(
        syncCanonicalJson(roundTrip.facets),
        syncCanonicalJson(record.facets),
      );
    });

    test('损坏的非 JSON 对象载荷原文保留且往返哈希一致', () {
      const broken = SyncRawDiaryDraft(
        localId: 1,
        draftId: 'draft-broken',
        title: '残缺草稿',
        contentText: '纯文本',
        payload: '{not-valid-json',
        createdAt: 1700000000,
        updatedAt: 1700000100,
      );
      final rec = syncDraftRecord(broken, const <String>[]);
      final cols = SyncDraftColumns.fromRecord(rec, dataRoot: '/tmp/root');
      expect(cols.payloadObject, isNull);
      expect(cols.rawPayload, '{not-valid-json');
      expect(cols.tagNames, isEmpty);
      final comp = cols.toCompanion(const <int>[]);
      expect(comp.payload.value, '{not-valid-json');
      final again = syncDraftRecord(
        SyncRawDiaryDraft(
          localId: 2,
          draftId: comp.draftId.value,
          title: comp.title.value,
          contentText: comp.contentText.value,
          payload: comp.payload.value,
          createdAt: comp.createdAt.value.millisecondsSinceEpoch ~/ 1000,
          updatedAt: comp.updatedAt.value.millisecondsSinceEpoch ~/ 1000,
        ),
        const <String>[],
      );
      expect(again.hashes, rec.hashes);
    });

    test('实体不符、空 id 或非法字段类型抛出异常', () {
      const validKey = SyncKey(SyncEntity.draft, 'draft-1');
      final validFacets = <String, Object?>{
        SyncFacet.content: <String, Object?>{
          'title': 'T',
          'contentText': 'B',
          'payload': <String, Object?>{'title': 'T'},
          'createdAt': 1700000000000,
        },
        SyncFacet.stamp: <String, Object?>{'updatedAt': 1700000100000},
        SyncFacet.tags: <String, Object?>{'names': <String>[]},
      };
      expect(
        () => SyncDraftColumns.fromRecord(
          SyncRecord(const SyncKey(SyncEntity.diary, 'draft-1'), validFacets),
          dataRoot: '/tmp',
        ),
        throwsArgumentError,
      );
      expect(
        () => SyncDraftColumns.fromRecord(
          SyncRecord(const SyncKey(SyncEntity.draft, ''), validFacets),
          dataRoot: '/tmp',
        ),
        throwsFormatException,
      );
      expect(
        () => SyncDraftColumns.fromRecord(
          SyncRecord(validKey, {
            ...validFacets,
            SyncFacet.content: <String, Object?>{
              ...(validFacets[SyncFacet.content]! as Map<String, Object?>),
              'payload': <int>[1, 2],
            },
          }),
          dataRoot: '/tmp',
        ),
        throwsFormatException,
      );
      expect(
        () => SyncDraftColumns.fromRecord(
          SyncRecord(validKey, {
            ...validFacets,
            SyncFacet.tags: <String, Object?>{'names': 'not-a-list'},
          }),
          dataRoot: '/tmp',
        ),
        throwsFormatException,
      );
    });

    test('哈希缓存对未变更草稿命中，但标签表改名/删除时 tags 分面即时感知', () {
      SyncRawSnapshot snapshot({required List<SyncRawTag> tags}) =>
          SyncRawSnapshot(
            diaries: const <SyncRawDiary>[],
            tags: tags,
            diaryTags: const <SyncRawDiaryTag>[],
            notebooks: const <SyncRawNotebook>[],
            memberships: const <SyncRawMembership>[],
            comments: const <SyncRawComment>[],
            templates: const <SyncRawTemplate>[],
            anniversaries: const <SyncRawAnniversary>[],
            dayMoods: const <SyncRawDayMood>[],
            todoLists: const <SyncRawTodoList>[],
            todos: const <SyncRawTodo>[],
            diaryDrafts: <SyncRawDiaryDraft>[
              SyncRawDiaryDraft(
                localId: 1,
                draftId: 'd-cache',
                title: '标题',
                contentText: '正文',
                payload: draftPayloadJson(
                  title: '标题',
                  contentText: '正文',
                  contentDocJson: '{}',
                  selectedTagIds: const <int>[1],
                ),
                createdAt: 1700000000,
                updatedAt: 1700000500,
              ),
            ],
          );

      final first = syncObserveRows(
        snapshot(tags: const [SyncRawTag(localId: 1, name: '旧名', color: 1)]),
      );
      expect(first.cacheMisses, 1);

      // 草稿行未变、仅标签表改名：content/stamp 命中缓存，但 tags 分面哈希变化。
      final renamed = syncObserveRows(
        snapshot(tags: const [SyncRawTag(localId: 1, name: '新名', color: 1)]),
        cache: first.cache,
      );
      const key = SyncKey(SyncEntity.draft, 'd-cache');
      expect(renamed.cacheHits, 1);
      expect(
        renamed.observation.manifest[key]![SyncFacet.content],
        first.observation.manifest[key]![SyncFacet.content],
      );
      expect(
        renamed.observation.manifest[key]![SyncFacet.tags],
        isNot(first.observation.manifest[key]![SyncFacet.tags]),
      );

      // 删除标签后 tags 变为 []。
      final deleted = syncObserveRows(
        snapshot(tags: const []),
        cache: renamed.cache,
      );
      expect(deleted.cacheHits, 1);
      expect(
        deleted.observation.trackedValues[key]![SyncFacet.tags],
        <String, Object?>{'names': <String>[]},
      );
    });
  });

  group('双设备同步流程', () {
    late LanSyncTestClock clock;
    late LanSyncTestDevice phone;
    late LanSyncTestDevice pc;

    setUp(() async {
      clock = LanSyncTestClock();
      phone = await LanSyncTestDevice.create('phone', clock: clock);
      pc = await LanSyncTestDevice.create('pc', clock: clock);
    });

    tearDown(() async {
      await phone.dispose();
      await pc.dispose();
    });

    test('移动端新建草稿（含图片、封面、标签与日记本）同步到 PC 端后可完整恢复且收敛', () async {
      // 故意在 PC 端先建占位标签，让同名标签在两端拥有不同的本地 tag id。
      await pc.db.createTag(name: '占位A', color: 0xFF111111);
      await pc.db.createTag(name: '占位B', color: 0xFF222222);
      final pcTravelId = await pc.db.createTag(name: '旅行', color: 0xFF123456);
      final phoneTravelId = await phone.db.createTag(
        name: '旅行',
        color: 0xFF123456,
      );
      final phoneNewTagId = await phone.db.createTag(
        name: '随笔',
        color: 0xFF654321,
      );
      expect(phoneTravelId, isNot(pcTravelId));

      final nbId = await phone.db.createNotebook(name: '游记');
      final imgPath = await phone.writeMedia('diary_images/media_d1/p.jpg', [
        1,
        2,
        3,
        4,
      ]);
      final coverPath = await phone.writeMedia('diary_covers/media_d1/c.jpg', [
        9,
        8,
        7,
      ]);
      final payload = draftPayloadJson(
        title: '移动端草稿',
        contentText: '还没写完',
        contentDocJson: blocksWithImage(imgPath, text: '还没写完'),
        cover: coverPath,
        selectedTagIds: <int>[phoneTravelId, phoneNewTagId],
        notebookIds: <String>[nbId],
        notebookChapterIds: <String, String>{nbId: 'ch-intro'},
        moodEmoji: '🌤️',
        location: '苏州',
      );
      await phone.db.saveDiaryDraft(
        draftId: 'draft-mobile-1',
        title: '移动端草稿',
        contentText: '还没写完',
        payload: payload,
        now: DateTime.utc(2026, 12, 4, 10),
      );

      final round = await runLanSyncRound(phone, pc);
      expect(
        round.responderResult!.counts[SyncEntity.draft],
        const SyncEntityCounts(added: 1),
      );
      expect(round.responderResult!.mediaFiles, 2);

      // PC 端读出草稿并用 NewDiaryDraft.fromJson 恢复验证。
      final pcRow = await pc.db.getDiaryDraft('draft-mobile-1');
      expect(pcRow, isNotNull);
      expect(pcRow!.title, '移动端草稿');
      expect(pcRow.contentText, '还没写完');
      final restored = NewDiaryDraft.fromJson(
        (jsonDecode(pcRow.payload) as Map).cast<String, Object?>(),
      );
      expect(restored.title, '移动端草稿');
      expect(restored.notebookIds, <String>[nbId]);
      expect(restored.notebookChapterIds, <String, String>{nbId: 'ch-intro'});
      expect(restored.moodEmoji, '🌤️');
      expect(restored.location, '苏州');
      expect(restored.cover, pc.mediaPath('diary_covers/media_d1/c.jpg'));
      expect(restored.contentDocJson, contains(pc.dataRoot.path));
      expect(
        File(pc.mediaPath('diary_images/media_d1/p.jpg')).readAsBytesSync(),
        [1, 2, 3, 4],
      );
      expect(
        File(pc.mediaPath('diary_covers/media_d1/c.jpg')).readAsBytesSync(),
        [9, 8, 7],
      );

      // 标签 id 已换算成 PC 本机的 tag id。
      final pcTags = {
        for (final tag in await pc.db.watchAllTags().first) tag.name: tag.id,
      };
      expect(restored.selectedTagIds, <int>{pcTags['旅行']!, pcTags['随笔']!});

      // 两端规范记录逐字节相同，第二轮同步零写入。
      expect(await phone.canonical(), await pc.canonical());
      final second = await runLanSyncRound(pc, phone);
      expect(second.plan.isEmpty, isTrue);
    });

    test('移动端发布草稿（写日记并删草稿）后，删除经墓碑传播到 PC 端', () async {
      await phone.db.saveDiaryDraft(
        draftId: 'draft-pub',
        title: '待发草稿',
        contentText: '内容',
        payload: draftPayloadJson(
          title: '待发草稿',
          contentText: '内容',
          contentDocJson: '{}',
        ),
        now: DateTime.utc(2026, 12, 4, 11),
      );
      await runLanSyncRound(phone, pc);
      expect(await pc.db.getDiaryDraft('draft-pub'), isNotNull);

      // 移动端发布：生成日记并删除草稿。
      await phone.db.createDiary(
        title: '待发草稿',
        contentDocJson: '{"document":{"type":"page","children":[]}}',
        contentText: '内容',
        metadataJson: '{}',
      );
      await phone.db.deleteDiaryDrafts(const <String>['draft-pub']);

      final round = await runLanSyncRound(phone, pc);
      expect(
        round.responderResult!.counts[SyncEntity.draft],
        const SyncEntityCounts(deleted: 1),
      );
      expect(await pc.db.getDiaryDraft('draft-pub'), isNull);
      expect(await phone.canonical(), await pc.canonical());
    });

    test('一侧删除草稿、另一侧同时继续编辑：保留编辑过的草稿不丢内容', () async {
      await phone.db.saveDiaryDraft(
        draftId: 'draft-revive',
        title: '初稿',
        contentText: '第一段',
        payload: draftPayloadJson(
          title: '初稿',
          contentText: '第一段',
          contentDocJson: '{}',
        ),
        now: DateTime.utc(2026, 12, 4, 11),
      );
      await runLanSyncRound(phone, pc);

      // 手机删掉草稿，同期电脑继续续写了第二段。
      await phone.db.deleteDiaryDrafts(const <String>['draft-revive']);
      await pc.db.saveDiaryDraft(
        draftId: 'draft-revive',
        title: '初稿',
        contentText: '第一段\n电脑续写第二段',
        payload: draftPayloadJson(
          title: '初稿',
          contentText: '第一段\n电脑续写第二段',
          contentDocJson: '{}',
        ),
        now: DateTime.utc(2026, 12, 4, 12),
      );

      await runLanSyncRound(phone, pc);
      final phoneRow = await phone.db.getDiaryDraft('draft-revive');
      final pcRow = await pc.db.getDiaryDraft('draft-revive');
      expect(phoneRow?.contentText, '第一段\n电脑续写第二段');
      expect(pcRow?.contentText, '第一段\n电脑续写第二段');
      expect(await phone.canonical(), await pc.canonical());
    });

    test('两台设备离线同时修改同一份草稿正文：保留较新版，败方存为冲突副本草稿且不重复生成', () async {
      await phone.db.saveDiaryDraft(
        draftId: 'draft-conflict',
        title: '周报',
        contentText: '初版',
        payload: draftPayloadJson(
          title: '周报',
          contentText: '初版',
          contentDocJson: '{}',
        ),
        now: DateTime.utc(2026, 12, 4, 10),
      );
      await runLanSyncRound(phone, pc);

      // 手机 11:00 改了正文，电脑 12:00 也改了正文。
      await phone.db.saveDiaryDraft(
        draftId: 'draft-conflict',
        title: '周报',
        contentText: '手机修改版本',
        payload: draftPayloadJson(
          title: '周报',
          contentText: '手机修改版本',
          contentDocJson: '{}',
        ),
        now: DateTime.utc(2026, 12, 4, 11),
      );
      await pc.db.saveDiaryDraft(
        draftId: 'draft-conflict',
        title: '周报',
        contentText: '电脑修改版本',
        payload: draftPayloadJson(
          title: '周报',
          contentText: '电脑修改版本',
          contentDocJson: '{}',
        ),
        now: DateTime.utc(2026, 12, 4, 12),
      );

      final round = await runLanSyncRound(
        phone,
        pc,
        options: const SyncPlanOptions(
          nowMillis: 0,
          localLoserTitleSuffix: '（冲突副本 · 手机）',
          remoteLoserTitleSuffix: '（冲突副本 · 电脑）',
        ),
      );

      expect(round.plan.conflictCopies, hasLength(1));
      final copyInfo = round.plan.conflictCopies.single;
      expect(copyInfo.entity, SyncEntity.draft);
      expect(copyInfo.originalId, 'draft-conflict');
      expect(copyInfo.title, '周报（冲突副本 · 手机）');

      final phoneOriginal = await phone.db.getDiaryDraft('draft-conflict');
      final phoneCopy = await phone.db.getDiaryDraft(copyInfo.copyId);
      final pcOriginal = await pc.db.getDiaryDraft('draft-conflict');
      final pcCopy = await pc.db.getDiaryDraft(copyInfo.copyId);
      expect(phoneOriginal!.contentText, '电脑修改版本');
      expect(pcOriginal!.contentText, '电脑修改版本');
      expect(phoneCopy!.title, '周报（冲突副本 · 手机）');
      expect(phoneCopy.contentText, '手机修改版本');
      expect(pcCopy!.title, '周报（冲突副本 · 手机）');
      expect((jsonDecode(pcCopy.payload) as Map)['title'], '周报（冲突副本 · 手机）');
      expect(await phone.canonical(), await pc.canonical());

      // 用户看完并删除冲突副本草稿，再次同步后删除传播且不再重新生成副本。
      await pc.db.deleteDiaryDrafts(<String>[copyInfo.copyId]);
      final cleanup = await runLanSyncRound(pc, phone);
      expect(cleanup.plan.conflictCopies, isEmpty);
      expect(await phone.db.getDiaryDraft(copyInfo.copyId), isNull);
      expect(await pc.db.getDiaryDraft(copyInfo.copyId), isNull);
    });

    test('同草稿标签三方合并与标签改名联动', () async {
      final tagA = await phone.db.createTag(name: '工作', color: 0xFF111111);
      final tagB = await phone.db.createTag(name: '生活', color: 0xFF222222);
      final tagC = await phone.db.createTag(name: '灵感', color: 0xFF333333);
      await phone.db.saveDiaryDraft(
        draftId: 'draft-tags',
        title: '标签草稿',
        contentText: '正文',
        payload: draftPayloadJson(
          title: '标签草稿',
          contentText: '正文',
          contentDocJson: '{}',
          selectedTagIds: <int>[tagA],
        ),
        now: DateTime.utc(2026, 12, 4, 10),
      );
      await runLanSyncRound(phone, pc);

      // 手机给草稿加上「生活」；电脑给草稿加上「灵感」（正文未变）。
      final pcTags = {
        for (final t in await pc.db.watchAllTags().first) t.name: t.id,
      };
      await phone.db.saveDiaryDraft(
        draftId: 'draft-tags',
        title: '标签草稿',
        contentText: '正文',
        payload: draftPayloadJson(
          title: '标签草稿',
          contentText: '正文',
          contentDocJson: '{}',
          selectedTagIds: <int>[tagA, tagB],
        ),
        now: DateTime.utc(2026, 12, 4, 10, 5),
      );
      await pc.db.saveDiaryDraft(
        draftId: 'draft-tags',
        title: '标签草稿',
        contentText: '正文',
        payload: draftPayloadJson(
          title: '标签草稿',
          contentText: '正文',
          contentDocJson: '{}',
          selectedTagIds: <int>[pcTags['工作']!, pcTags['灵感']!],
        ),
        now: DateTime.utc(2026, 12, 4, 10, 6),
      );
      expect(tagC, isNonZero);

      final mergedRound = await runLanSyncRound(phone, pc);
      // 正文未变，不应生成冲突副本；tags 合并为三个标签。
      expect(mergedRound.plan.conflictCopies, isEmpty);
      final pcDraftAfterMerge = NewDiaryDraft.fromJson(
        (jsonDecode((await pc.db.getDiaryDraft('draft-tags'))!.payload) as Map)
            .cast<String, Object?>(),
      );
      expect(pcDraftAfterMerge.selectedTagIds, <int>{
        pcTags['工作']!,
        pcTags['生活']!,
        pcTags['灵感']!,
      });

      // 手机把「工作」改名为「项目」，PC 同步后原地改名且草稿标签同步收敛。
      await phone.db.updateTag(tagId: tagA, name: '项目', color: 0xFF111111);
      final renameRound = await runLanSyncRound(phone, pc);
      expect(
        renameRound.plan.remote.renames.map((r) => '${r.from}->${r.to}'),
        <String>['工作->项目'],
      );
      expect(await phone.canonical(), await pc.canonical());
      final pcTagsAfterRename = {
        for (final t in await pc.db.watchAllTags().first) t.name: t.id,
      };
      expect(pcTagsAfterRename.containsKey('项目'), isTrue);
      expect(pcTagsAfterRename.containsKey('工作'), isFalse);
    });

    test('对方删除标签、本方新建草稿引用该标签：标签被保护保留且颜色不丢失', () async {
      final phoneTagId = await phone.db.createTag(
        name: '保留标签',
        color: 0xFFABCDEF,
      );
      await runLanSyncRound(phone, pc);

      // PC 删除「保留标签」，同期手机新建草稿引用它。
      final pcTag = (await pc.db.watchAllTags().first).singleWhere(
        (t) => t.name == '保留标签',
      );
      await pc.db.deleteTag(pcTag.id);
      await phone.db.saveDiaryDraft(
        draftId: 'draft-keeps-tag',
        title: '带标签草稿',
        contentText: '内容',
        payload: draftPayloadJson(
          title: '带标签草稿',
          contentText: '内容',
          contentDocJson: '{}',
          selectedTagIds: <int>[phoneTagId],
        ),
        now: DateTime.utc(2026, 12, 4, 10),
      );

      await runLanSyncRound(phone, pc);
      final pcTags = await pc.db.watchAllTags().first;
      expect(
        pcTags.any((t) => t.name == '保留标签' && t.color == 0xFFABCDEF),
        isTrue,
      );
      final pcDraft = NewDiaryDraft.fromJson(
        (jsonDecode((await pc.db.getDiaryDraft('draft-keeps-tag'))!.payload)
                as Map)
            .cast<String, Object?>(),
      );
      expect(pcDraft.selectedTagIds, hasLength(1));
      expect(await phone.canonical(), await pc.canonical());
    });

    test('首次同步无共同祖先的草稿冲突：支持以本机/对方为准且报告草稿冲突数', () async {
      await phone.db.saveDiaryDraft(
        draftId: 'draft-same-id',
        title: '草稿',
        contentText: '手机版',
        payload: draftPayloadJson(
          title: '草稿',
          contentText: '手机版',
          contentDocJson: '{}',
        ),
        now: DateTime.utc(2026, 12, 4, 10),
      );
      await pc.db.saveDiaryDraft(
        draftId: 'draft-same-id',
        title: '草稿',
        contentText: '电脑版',
        payload: draftPayloadJson(
          title: '草稿',
          contentText: '电脑版',
          contentDocJson: '{}',
        ),
        now: DateTime.utc(2026, 12, 4, 11),
      );

      final firstPlan = await planLanSyncRound(
        phone,
        pc,
        options: const SyncPlanOptions(nowMillis: 0, firstSyncWithPeer: true),
      );
      expect(firstPlan.confirmations.sideChoiceCounts, <SyncEntity, int>{
        SyncEntity.draft: 1,
      });

      // 选择以本机（手机）为准：不生成副本，两边都变成手机版。
      final preferPhone = await runLanSyncRound(
        phone,
        pc,
        options: const SyncPlanOptions(
          nowMillis: 0,
          firstSyncWithPeer: true,
          sideChoice: SyncSideChoice.preferLocal,
        ),
      );
      expect(preferPhone.plan.conflictCopies, isEmpty);
      expect((await pc.db.getDiaryDraft('draft-same-id'))?.contentText, '手机版');
      expect(await phone.canonical(), await pc.canonical());
    });

    test('同键不同文件的草稿媒体触发改键并两端照做收敛', () async {
      final phonePath = await phone.writeMedia(
        'diary_images/media_same/pic.jpg',
        <int>[1, 1, 1],
      );
      final pcPath = await pc.writeMedia(
        'diary_images/media_same/pic.jpg',
        <int>[2, 2, 2, 2],
      );
      await phone.db.saveDiaryDraft(
        draftId: 'draft-phone-media',
        title: '手机图',
        contentText: '图',
        payload: draftPayloadJson(
          title: '手机图',
          contentText: '图',
          contentDocJson: blocksWithImage(phonePath, text: '图'),
        ),
        now: DateTime.utc(2026, 12, 4, 10),
      );
      await pc.db.saveDiaryDraft(
        draftId: 'draft-pc-media',
        title: '电脑图',
        contentText: '图',
        payload: draftPayloadJson(
          title: '电脑图',
          contentText: '图',
          contentDocJson: blocksWithImage(pcPath, text: '图'),
        ),
        now: DateTime.utc(2026, 12, 4, 10),
      );

      final round = await runLanSyncRound(phone, pc);
      expect(round.responderResult!.rekeys, hasLength(1));
      expect(round.initiatorResult!.rekeys, hasLength(1));
      expect(await phone.canonical(), await pc.canonical());
      expect((await runLanSyncRound(phone, pc)).plan.isEmpty, isTrue);
    });

    test('非法草稿记录在写入层记为 invalidRecord 跳过，不回滚同批正常记录', () async {
      final bad = SyncRecord(const SyncKey(SyncEntity.draft, 'draft-bad'), {
        SyncFacet.content: <String, Object?>{
          'title': '坏记录',
          'contentText': '',
          'payload': 12345,
          'createdAt': 1700000000000,
        },
        SyncFacet.stamp: <String, Object?>{'updatedAt': 1700000000000},
        SyncFacet.tags: <String, Object?>{'names': <String>[]},
      });
      final good = syncDraftRecord(
        SyncRawDiaryDraft(
          localId: 1,
          draftId: 'draft-good',
          title: '好记录',
          contentText: '正常内容',
          payload: draftPayloadJson(
            title: '好记录',
            contentText: '正常内容',
            contentDocJson: '{}',
          ),
          createdAt: 1700000000,
          updatedAt: 1700000100,
        ),
        const <String>[],
      );

      final result = await pc.applier.apply(
        SyncSidePlan(
          writes: <SyncWrite>[
            SyncWrite(key: bad.key, expected: null, record: bad),
            SyncWrite(key: good.key, expected: null, record: good),
          ],
          renames: const <SyncTagRenameOp>[],
          mediaNeeded: const <String>[],
          stats: const <SyncEntity, SyncEntityCounts>{},
        ),
      );
      expect(result.skipped, <SyncApplySkip>[
        const SyncApplySkip(
          SyncKey(SyncEntity.draft, 'draft-bad'),
          SyncSkipReason.invalidRecord,
        ),
      ]);
      expect(await pc.db.getDiaryDraft('draft-bad'), isNull);
      expect((await pc.db.getDiaryDraft('draft-good'))?.title, '好记录');
    });
  });
}
