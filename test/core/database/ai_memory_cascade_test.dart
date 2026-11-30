import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/services/ai/memory/ai_memory_types.dart';

void main() {
  late AppDatabase db;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
  });

  tearDown(() async {
    await db.close();
  });

  Future<String> insertDiary({
    String title = '日常',
    String text = '和小林一起吃午饭',
    DateTime? createdAt,
    DateTime? capsuleUnlockAt,
  }) {
    return db.createDiary(
      title: title,
      contentDocJson: '{"document":{"type":"page","children":[]}}',
      contentText: text,
      metadataJson: '{}',
      createdAtOverride: createdAt ?? DateTime(2026, 6, 1),
      capsuleUnlockAt: capsuleUnlockAt,
    );
  }

  group('FTS5 trigram and local multi-channel search', () {
    test(
      'enables FTS5 trigram and retrieves CJK 2-char and 3+ char queries',
      () async {
        final supported = await db.ensureAiMemoryFts();
        expect(supported, isTrue);

        final entityId = await db.createAiMemoryEntity(
          kind: AiMemoryEntityKind.person.wire,
          name: '小林',
          aliases: const <String>['林姐'],
          relation: '同事',
          summary: '常一起午饭，十月起换了部门',
          origin: AiMemoryOrigin.diaryInferred.wire,
        );

        final m1 = await db.createAiMemory(
          kind: AiMemoryKind.profile.wire,
          entityId: entityId,
          content: '在杭州西湖边做产品经理，喜欢周末骑行',
          origin: AiMemoryOrigin.userWritten.wire,
          sources: const <AiMemorySourceInput>[
            AiMemorySourceInput(sourceKind: 'user', sourceId: ''),
          ],
        );
        final m2 = await db.createAiMemory(
          kind: AiMemoryKind.event.wire,
          entityId: entityId,
          content: '小林在十月调到了新的业务部门',
          origin: AiMemoryOrigin.diaryInferred.wire,
          validFrom: DateTime(2026, 10, 1),
          sources: const <AiMemorySourceInput>[
            AiMemorySourceInput(sourceKind: 'user', sourceId: ''),
          ],
        );

        // 3+ 字走 FTS5 trigram
        final longHits = await db.searchAiMemoriesLocal(query: '产品经理');
        expect(longHits.map((h) => h.memory.memoryId), contains(m1));

        // 2 字走 LIKE + 实体别名对齐兜底
        final aliasHits = await db.searchAiMemoriesLocal(query: '林姐');
        expect(aliasHits.map((h) => h.memory.memoryId), contains(m2));
      },
    );
  });

  group('Source cascades (hard delete, private, trash, capsule, conversation)', () {
    test(
      'hard deleting diary deletes sources and moves orphan inferred memory to deleted, keeps user_written',
      () async {
        final diaryId = await insertDiary();

        final inferredId = await db.createAiMemory(
          kind: AiMemoryKind.event.wire,
          content: '去杭州市区面试',
          origin: AiMemoryOrigin.diaryInferred.wire,
          sources: <AiMemorySourceInput>[
            AiMemorySourceInput(
              sourceKind: AiMemorySourceKind.diary.wire,
              sourceId: diaryId,
              quote: '今天去杭州市区面试',
            ),
          ],
        );

        final userWrittenId = await db.createAiMemory(
          kind: AiMemoryKind.profile.wire,
          content: '住在杭州',
          origin: AiMemoryOrigin.userWritten.wire,
          sources: <AiMemorySourceInput>[
            AiMemorySourceInput(
              sourceKind: AiMemorySourceKind.diary.wire,
              sourceId: diaryId,
              quote: '住在杭州',
            ),
          ],
        );

        await db.hardDeleteDiary(diaryId);

        expect(await db.getAiMemorySources(inferredId), isEmpty);
        expect(await db.getAiMemorySources(userWrittenId), isEmpty);

        final inferredAfter = await db.getAiMemory(inferredId);
        final userAfter = await db.getAiMemory(userWrittenId);
        expect(inferredAfter?.status, AiMemoryStatus.deleted.wire);
        expect(userAfter?.status, AiMemoryStatus.active.wire);
      },
    );

    test(
      'moving diary to private notebook suspends memory and removing restores active',
      () async {
        final diaryId = await insertDiary();
        final memId = await db.createAiMemory(
          kind: AiMemoryKind.profile.wire,
          content: '养了一只叫团子的橘猫',
          origin: AiMemoryOrigin.diaryInferred.wire,
          sources: <AiMemorySourceInput>[
            AiMemorySourceInput(
              sourceKind: AiMemorySourceKind.diary.wire,
              sourceId: diaryId,
            ),
          ],
        );

        final privateNbId = await db.createNotebook(
          name: '私密本',
          kind: NotebookKind.manual,
          visibility: NotebookVisibility.hidden,
        );

        await db.addDiariesToNotebook(privateNbId, <String>[diaryId]);
        expect(
          (await db.getAiMemory(memId))?.status,
          AiMemoryStatus.suspended.wire,
        );

        await db.removeDiariesFromNotebook(privateNbId, <String>[diaryId]);
        expect(
          (await db.getAiMemory(memId))?.status,
          AiMemoryStatus.active.wire,
        );
      },
    );

    test(
      'soft deleting diary suspends memory and restoring resumes active',
      () async {
        final diaryId = await insertDiary();
        final memId = await db.createAiMemory(
          kind: AiMemoryKind.event.wire,
          content: '完成了半程马拉松',
          origin: AiMemoryOrigin.diaryInferred.wire,
          sources: <AiMemorySourceInput>[
            AiMemorySourceInput(
              sourceKind: AiMemorySourceKind.diary.wire,
              sourceId: diaryId,
            ),
          ],
        );

        await db.softDeleteDiary(diaryId);
        expect(
          (await db.getAiMemory(memId))?.status,
          AiMemoryStatus.suspended.wire,
        );

        await db.restoreDiary(diaryId);
        expect(
          (await db.getAiMemory(memId))?.status,
          AiMemoryStatus.active.wire,
        );
      },
    );

    test(
      'excluded notebook or tag suspends memory via revalidateAiMemorySources',
      () async {
        final diaryId = await insertDiary();
        final nbId = await db.createNotebook(
          name: '工作笔记',
          kind: NotebookKind.manual,
        );
        await db.addDiariesToNotebook(nbId, <String>[diaryId]);

        final memId = await db.createAiMemory(
          kind: AiMemoryKind.note.wire,
          content: '负责 Q4 产品路线图',
          origin: AiMemoryOrigin.diaryInferred.wire,
          sources: <AiMemorySourceInput>[
            AiMemorySourceInput(
              sourceKind: AiMemorySourceKind.diary.wire,
              sourceId: diaryId,
            ),
          ],
        );

        await db.revalidateAiMemorySources(excludedNotebookIds: <String>{nbId});
        expect(
          (await db.getAiMemory(memId))?.status,
          AiMemoryStatus.suspended.wire,
        );

        await db.revalidateAiMemorySources(
          excludedNotebookIds: const <String>{},
        );
        expect(
          (await db.getAiMemory(memId))?.status,
          AiMemoryStatus.active.wire,
        );
      },
    );

    test(
      'D7: deleting AI conversation removes message sources but keeps memory active',
      () async {
        final convId = await db.createAiConversation(title: '聊聊偏好');
        final msgId = await db.addAiMessage(
          conversationId: convId,
          role: AiMessageRole.user,
          content: '以后请叫我阿七',
        );
        final memId = await db.createAiMemory(
          kind: AiMemoryKind.preference.wire,
          content: '称呼用户“阿七”',
          origin: AiMemoryOrigin.userSaid.wire,
          sources: <AiMemorySourceInput>[
            AiMemorySourceInput(
              sourceKind: AiMemorySourceKind.message.wire,
              sourceId: msgId,
              quote: '以后请叫我阿七',
            ),
          ],
        );

        await db.deleteAiConversation(convId);

        expect(await db.getAiMemorySources(memId), isEmpty);
        final after = await db.getAiMemory(memId);
        expect(after, isNotNull);
        expect(after!.status, AiMemoryStatus.active.wire);
      },
    );

    test(
      'cleanupMissingDiaries handles post-restore dangling diary sources',
      () async {
        final memId = await db.createAiMemory(
          kind: AiMemoryKind.event.wire,
          content: '去了大理旅行',
          origin: AiMemoryOrigin.diaryInferred.wire,
          sources: const <AiMemorySourceInput>[
            AiMemorySourceInput(
              sourceKind: 'diary',
              sourceId: 'non-existent-diary-id',
            ),
          ],
        );

        await db.revalidateAiMemorySources(cleanupMissingDiaries: true);
        expect(await db.getAiMemorySources(memId), isEmpty);
        expect(
          (await db.getAiMemory(memId))?.status,
          AiMemoryStatus.deleted.wire,
        );
      },
    );

    test(
      'purgeExpiredAiMemoriesAndLogs purges >30d deleted items and wipes log body',
      () async {
        final oldTime = DateTime(2026, 1, 1);
        final memId = await db.createAiMemory(
          kind: AiMemoryKind.note.wire,
          content: '旧秘密备忘',
          origin: AiMemoryOrigin.userWritten.wire,
          status: AiMemoryStatus.deleted.wire,
          sources: const <AiMemorySourceInput>[
            AiMemorySourceInput(sourceKind: 'user', sourceId: ''),
          ],
          now: oldTime,
        );

        final purged = await db.purgeExpiredAiMemoriesAndLogs(
          now: oldTime.add(const Duration(days: 35)),
        );
        expect(purged, 1);
        expect(await db.getAiMemory(memId), isNull);

        final logs = await db.watchAiMemoryLogs(targetId: memId).first;
        for (final log in logs) {
          expect(log.before, isNull);
          expect(log.after, isNull);
        }
      },
    );

    test(
      'undoAiMemoryConsolidationRun rolls back add, update, and supersede atomically',
      () async {
        final oldId = await db.createAiMemory(
          kind: AiMemoryKind.profile.wire,
          content: '在 A 公司上班',
          origin: AiMemoryOrigin.diaryInferred.wire,
          sources: const <AiMemorySourceInput>[
            AiMemorySourceInput(sourceKind: 'user', sourceId: ''),
          ],
        );

        const runId = 'run-test-1';
        final newId = await db.supersedeAiMemory(
          oldMemoryId: oldId,
          kind: AiMemoryKind.profile.wire,
          content: '入职 B 公司上班',
          origin: AiMemoryOrigin.diaryInferred.wire,
          sources: const <AiMemorySourceInput>[
            AiMemorySourceInput(sourceKind: 'user', sourceId: ''),
          ],
          actorKind: AiMemoryActorKind.consolidation.wire,
          actorId: runId,
        );

        expect(
          (await db.getAiMemory(oldId))?.status,
          AiMemoryStatus.superseded.wire,
        );
        expect(await db.getAiMemory(newId), isNotNull);

        await db.undoAiMemoryConsolidationRun(runId);
        expect(
          (await db.getAiMemory(oldId))?.status,
          AiMemoryStatus.active.wire,
        );
        expect(await db.getAiMemory(newId), isNull);
      },
    );

    test(
      'undoAiMemoryConsolidationRun preserves user edits/deletes made after the run and reverts reinforced sources',
      () async {
        final t1 = DateTime(2026, 5, 1, 9);
        final t2 = DateTime(2026, 5, 10, 9);
        final editedAfterId = await db.createAiMemory(
          kind: AiMemoryKind.profile.wire,
          content: '初始旧内容',
          origin: AiMemoryOrigin.diaryInferred.wire,
          sources: const <AiMemorySourceInput>[
            AiMemorySourceInput(sourceKind: 'diary', sourceId: 'd-old'),
          ],
          now: t1,
        );
        final reinforcedId = await db.createAiMemory(
          kind: AiMemoryKind.note.wire,
          content: '周末喜欢在公园慢跑',
          origin: AiMemoryOrigin.diaryInferred.wire,
          observedAt: t1,
          sources: const <AiMemorySourceInput>[
            AiMemorySourceInput(sourceKind: 'diary', sourceId: 'd-1'),
          ],
          now: t1,
        );

        const runId = 'run-conflict-test';
        final createdAndEditedId = await db.createAiMemory(
          kind: AiMemoryKind.note.wire,
          content: '整理新增条目',
          origin: AiMemoryOrigin.diaryInferred.wire,
          sources: const <AiMemorySourceInput>[
            AiMemorySourceInput(sourceKind: 'diary', sourceId: 'd-2'),
          ],
          actorKind: AiMemoryActorKind.consolidation.wire,
          actorId: runId,
          now: t2,
        );
        await db.updateAiMemory(
          editedAfterId,
          content: '整理改写后内容',
          actorKind: AiMemoryActorKind.consolidation.wire,
          actorId: runId,
          now: t2,
        );
        await db.reinforceAiMemorySource(
          memoryId: reinforcedId,
          sources: const <AiMemorySourceInput>[
            AiMemorySourceInput(sourceKind: 'diary', sourceId: 'd-2'),
          ],
          observedAt: t2,
          actorKind: AiMemoryActorKind.consolidation.wire,
          actorId: runId,
          now: t2,
        );

        // 整理之后，用户手动编辑了 createdAndEditedId，并软删了 editedAfterId。
        await db.updateAiMemory(
          createdAndEditedId,
          content: '用户手动润色后的内容',
          actorKind: AiMemoryActorKind.user.wire,
        );
        await db.updateAiMemory(
          editedAfterId,
          status: AiMemoryStatus.deleted.wire,
          logOp: AiMemoryLogOp.delete.wire,
          actorKind: AiMemoryActorKind.user.wire,
        );

        final res = await db.undoAiMemoryConsolidationRun(runId);
        expect(res.skipped, 2);
        // 用户后续编辑与删除均被保留，未被回滚覆盖或复活。
        expect(
          (await db.getAiMemory(createdAndEditedId))?.content,
          '用户手动润色后的内容',
        );
        expect(
          (await db.getAiMemory(editedAfterId))?.status,
          AiMemoryStatus.deleted.wire,
        );
        // 未被用户改动过的 reinforce 正常撤销：新增来源 d-2 被移除，observedAt 回到 t1。
        final rRow = (await db.getAiMemory(reinforcedId))!;
        expect(rRow.observedAt, t1);
        final rSources = await db.getAiMemorySources(reinforcedId);
        expect(rSources.map((s) => s.sourceId).toList(), <String>['d-1']);
      },
    );

    test(
      'revalidateAiMemorySources preserves updatedAt when toggling active and suspended',
      () async {
        final tCreate = DateTime(2026, 4, 1, 8);
        final tReval = DateTime(2026, 6, 1, 12);
        final nb = await db.createNotebook(name: '工作本');
        final diaryId = await db.createDiary(
          title: '工作记录',
          contentDocJson: '',
          contentText: '今天开会讨论发布计划',
          metadataJson: '{}',
        );
        await db.addDiariesToNotebook(nb, <String>[diaryId]);

        final entId = await db.createAiMemoryEntity(
          kind: AiMemoryEntityKind.person.wire,
          name: '阿杰',
          origin: AiMemoryOrigin.diaryInferred.wire,
          sources: <AiMemorySourceInput>[
            AiMemorySourceInput(sourceKind: 'diary', sourceId: diaryId),
          ],
          now: tCreate,
        );
        final memId = await db.createAiMemory(
          kind: AiMemoryKind.event.wire,
          entityId: entId,
          content: '和阿杰讨论发布计划',
          origin: AiMemoryOrigin.diaryInferred.wire,
          sources: <AiMemorySourceInput>[
            AiMemorySourceInput(sourceKind: 'diary', sourceId: diaryId),
          ],
          now: tCreate,
        );

        // 排除工作本 → 记为 suspended，但 updatedAt 保持 tCreate 不变。
        await db.revalidateAiMemorySources(
          excludedNotebookIds: <String>{nb},
          now: tReval,
        );
        final memSus = (await db.getAiMemory(memId))!;
        final entSus = (await db.getAiMemoryEntity(entId))!;
        expect(memSus.status, AiMemoryStatus.suspended.wire);
        expect(memSus.updatedAt, tCreate);
        expect(entSus.status, AiMemoryStatus.suspended.wire);
        expect(entSus.updatedAt, tCreate);

        // 取消排除 → 恢复 active，updatedAt 依旧保持 tCreate 不变。
        await db.revalidateAiMemorySources(now: tReval);
        final memRes = (await db.getAiMemory(memId))!;
        final entRes = (await db.getAiMemoryEntity(entId))!;
        expect(memRes.status, AiMemoryStatus.active.wire);
        expect(memRes.updatedAt, tCreate);
        expect(entRes.status, AiMemoryStatus.active.wire);
        expect(entRes.updatedAt, tCreate);
      },
    );

    test(
      'P2 #10: undoAiMemoryConsolidationRun restores added and overwritten sources from updateAiMemory',
      () async {
        final t1 = DateTime(2026, 5, 1, 9);
        final t2 = DateTime(2026, 5, 10, 9);
        final memId = await db.createAiMemory(
          kind: AiMemoryKind.profile.wire,
          content: '在 A 公司做开发',
          origin: AiMemoryOrigin.diaryInferred.wire,
          sources: <AiMemorySourceInput>[
            AiMemorySourceInput(
              sourceKind: AiMemorySourceKind.diary.wire,
              sourceId: 'd-orig',
              quote: '原始摘句',
              createdAt: t1,
            ),
          ],
          now: t1,
        );

        const runId = 'run-refine-undo';
        await db.updateAiMemory(
          memId,
          content: '在 A 公司负责客户端架构',
          addSources: <AiMemorySourceInput>[
            AiMemorySourceInput(
              sourceKind: AiMemorySourceKind.diary.wire,
              sourceId: 'd-orig',
              quote: '覆盖后的新摘句',
              createdAt: t2,
            ),
            AiMemorySourceInput(
              sourceKind: AiMemorySourceKind.diary.wire,
              sourceId: 'd-extra',
              quote: '新增来源摘句',
              createdAt: t2,
            ),
          ],
          actorKind: AiMemoryActorKind.consolidation.wire,
          actorId: runId,
          now: t2,
        );

        expect(await db.getAiMemorySources(memId), hasLength(2));

        final res = await db.undoAiMemoryConsolidationRun(runId);
        expect(res.reverted, 1);
        expect((await db.getAiMemory(memId))!.content, '在 A 公司做开发');
        final sources = await db.getAiMemorySources(memId);
        expect(sources, hasLength(1));
        expect(sources.single.sourceId, 'd-orig');
        expect(sources.single.quote, '原始摘句');
      },
    );

    test(
      'P2 #7: getAiMessagesForConsolidation paginates same-second messages using composite (createdAt, id) cursor',
      () async {
        final sameSec = DateTime(2026, 5, 12, 14, 0, 0);
        final convId = await db.createAiConversation(title: '同秒测试');
        for (var i = 1; i <= 5; i++) {
          await db.addAiMessage(
            conversationId: convId,
            role: AiMessageRole.user,
            content: '同秒消息 $i',
            now: sameSec,
          );
        }

        final page1 = await db.getAiMessagesForConsolidation(limit: 2);
        expect(page1.map((m) => m.content).toList(), <String>[
          '同秒消息 1',
          '同秒消息 2',
        ]);

        final page2 = await db.getAiMessagesForConsolidation(
          after: page1.last.createdAt,
          afterId: page1.last.id,
          limit: 2,
        );
        expect(page2.map((m) => m.content).toList(), <String>[
          '同秒消息 3',
          '同秒消息 4',
        ]);

        final page3 = await db.getAiMessagesForConsolidation(
          after: page2.last.createdAt,
          afterId: page2.last.id,
          limit: 2,
        );
        expect(page3.map((m) => m.content).toList(), <String>['同秒消息 5']);
      },
    );

    test(
      'P2 #14: getAvailableAiDiaryHeadersByIds filters requested IDs with full privacy predicate',
      () async {
        final now = DateTime(2026, 6, 1, 12);
        final publicDiary = await db.createDiary(
          title: '公开',
          contentDocJson: '',
          contentText: '公开正文',
          metadataJson: '{}',
        );
        final privateNb = await db.createNotebook(
          name: '私密本',
          visibility: NotebookVisibility.hidden,
        );
        final privateDiary = await db.createDiary(
          title: '私密',
          contentDocJson: '',
          contentText: '私密正文',
          metadataJson: '{}',
        );
        await db.addDiariesToNotebook(privateNb, <String>[privateDiary]);

        final parentExcluded = await db.createNotebook(name: '父排除本');
        final childExcluded = await db.createNotebook(
          name: '子排除本',
          parentId: parentExcluded,
        );
        final childExcludedDiary = await db.createDiary(
          title: '子排除',
          contentDocJson: '',
          contentText: '子排除正文',
          metadataJson: '{}',
        );
        await db.addDiariesToNotebook(childExcluded, <String>[
          childExcludedDiary,
        ]);

        final excludedTagId = await db.createTag(name: '保密', color: 0xFF0000FF);
        final taggedDiary = await db.createDiary(
          title: '标签排除',
          contentDocJson: '',
          contentText: '标签正文',
          metadataJson: '{}',
          tagIds: <int>[excludedTagId],
        );

        final trashedDiary = await db.createDiary(
          title: '回收站',
          contentDocJson: '',
          contentText: '已删正文',
          metadataJson: '{}',
        );
        await db.softDeleteDiary(trashedDiary);

        final sealedDiary = await db.createDiary(
          title: '胶囊',
          contentDocJson: '',
          contentText: '未解封正文',
          metadataJson: '{}',
          capsuleUnlockAt: now.add(const Duration(days: 7)),
        );

        final headers = await db.getAvailableAiDiaryHeadersByIds(
          <String>[
            publicDiary,
            privateDiary,
            childExcludedDiary,
            taggedDiary,
            trashedDiary,
            sealedDiary,
            'non-existent',
          ],
          excludedNotebookIds: <String>{parentExcluded},
          excludedTagNames: const <String>{'保密'},
          now: now,
        );
        expect(headers.keys, <String>{publicDiary});
        expect(headers[publicDiary]!.title, '公开');
      },
    );
  });
}
