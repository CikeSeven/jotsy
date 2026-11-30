import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/services/ai/ai_models.dart';
import 'package:node_diary/core/services/ai/ai_provider_config.dart';
import 'package:node_diary/core/services/ai/memory/ai_memory_types.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/ai/controllers/ai_memory_context_loader.dart';
import 'package:node_diary/ui/ai/models/ai_memory_options.dart';
import 'package:node_diary/ui/ai/models/ai_preference_parts.dart';
import 'package:node_diary/ui/ai/models/ai_preferences.dart';
import 'package:node_diary/ui/ai/models/ai_privacy_options.dart';
import 'package:node_diary/ui/ai/models/ai_agent_steps.dart';
import 'package:node_diary/ui/ai/viewmodels/ai_agent_history.dart';
import 'package:node_diary/ui/ai/viewmodels/ai_memory_refs.dart';
import 'package:node_diary/ui/ai/viewmodels/ai_memory_snapshot.dart';

/// 常驻记忆快照、7 层排序与预算截断、`[Mn]` 跨轮续编、历史窗口冻结、以及
/// 各 AI 功能最小化取用矩阵与私密日记隔离测试。
void main() {
  final now = DateTime(2026, 11, 20, 10);
  final zh = lookupAppLocalizations(const Locale('zh'));

  AiMemoryRow mem(
    String id, {
    required AiMemoryKind kind,
    required String content,
    AiMemoryOrigin origin = AiMemoryOrigin.diaryInferred,
    int importance = 3,
    bool pinned = false,
    bool sensitive = false,
    String? entityId,
    String attrs = '{}',
    DateTime? validFrom,
    DateTime? validTo,
    DateTime? observedAt,
    String status = 'active',
  }) => AiMemoryRow(
    id: id.hashCode.abs(),
    memoryId: id,
    kind: kind.wire,
    entityId: entityId,
    content: content,
    attrs: attrs,
    origin: origin.wire,
    authority: origin.authority,
    confidence: origin.isInferred ? 0.8 : null,
    importance: importance,
    status: status,
    pinned: pinned,
    sensitive: sensitive,
    validFrom: validFrom,
    validTo: validTo,
    observedAt: observedAt ?? now.subtract(const Duration(days: 2)),
    supersededBy: null,
    useCount: 0,
    lastUsedAt: null,
    version: 1,
    createdAt: now.subtract(const Duration(days: 5)),
    updatedAt: now.subtract(const Duration(days: 1)),
    deletedAt: null,
  );

  AiMemoryEntityRow ent(
    String id, {
    String kind = 'person',
    required String name,
    List<String> aliases = const <String>[],
    String? relation,
    String summary = '',
    int mentionCount = 3,
    bool pinned = false,
  }) => AiMemoryEntityRow(
    id: id.hashCode.abs(),
    entityId: id,
    kind: kind,
    name: name,
    aliases: jsonEncode(aliases),
    relation: relation,
    summary: summary,
    status: 'active',
    origin: AiMemoryOrigin.diaryInferred.wire,
    authority: AiMemoryOrigin.diaryInferred.authority,
    pinned: pinned,
    mentionCount: mentionCount,
    firstSeenAt: now.subtract(const Duration(days: 30)),
    lastSeenAt: now.subtract(const Duration(days: 1)),
    createdAt: now.subtract(const Duration(days: 30)),
    updatedAt: now.subtract(const Duration(days: 1)),
    deletedAt: null,
    version: 1,
  );

  group('buildAiMemorySnapshot', () {
    test('orders all 7 layers strictly and respects toggles', () {
      final memories = <AiMemoryRow>[
        mem(
          'm_pat',
          kind: AiMemoryKind.pattern,
          content: '跑步标签下心情更好的比例更高',
          origin: AiMemoryOrigin.patternInferred,
        ),
        mem(
          'm_follow_due',
          kind: AiMemoryKind.followup,
          content: '月底体检复查',
          attrs: jsonEncode({'due': '2026-11-25'}),
        ),
        mem(
          'm_follow_far',
          kind: AiMemoryKind.followup,
          content: '明年夏天再考驾照',
          attrs: jsonEncode({'due': '2027-07-01'}),
        ),
        mem(
          'm_period',
          kind: AiMemoryKind.period,
          content: '准备杭州半程马拉松',
          validFrom: DateTime(2026, 9, 1),
        ),
        mem(
          'm_period_ended',
          kind: AiMemoryKind.period,
          content: '去年搬家过渡期',
          validFrom: DateTime(2025, 3, 1),
          validTo: DateTime(2025, 5, 1),
        ),
        mem('m_profile', kind: AiMemoryKind.profile, content: '住在杭州西湖区'),
        mem('m_pinned', kind: AiMemoryKind.note, content: '猫叫团子', pinned: true),
        mem(
          'm_pref',
          kind: AiMemoryKind.preference,
          content: '回答简洁，不要说教',
          origin: AiMemoryOrigin.userSaid,
        ),
        mem(
          'm_sensitive',
          kind: AiMemoryKind.profile,
          content: '正在接受心理咨询',
          sensitive: true,
        ),
      ];
      final entities = <AiMemoryEntityRow>[
        ent(
          'e_lin',
          name: '小林',
          relation: '同学',
          summary: '一起跑步',
          mentionCount: 8,
        ),
      ];

      final snap = buildAiMemorySnapshot(
        activeMemories: memories,
        activeEntities: entities,
        sourcesByTarget: const <String, List<AiMemorySourceRow>>{},
        options: const AiMemoryOptions(
          snapshotBudget: 1500,
          sensitiveTopics: false,
          patterns: true,
        ),
        chinese: true,
        now: now,
      );

      expect(snap.isEmpty, isFalse);
      expect(snap.text, startsWith('<memory>'));
      expect(snap.text, endsWith('</memory>'));
      // 顺序：preference < pinned < profile < ongoing period < entity < due followup < pattern
      final iPref = snap.text.indexOf('回答简洁');
      final iPinned = snap.text.indexOf('猫叫团子');
      final iProfile = snap.text.indexOf('住在杭州西湖区');
      final iPeriod = snap.text.indexOf('准备杭州半程马拉松');
      final iEntity = snap.text.indexOf('小林');
      final iFollow = snap.text.indexOf('月底体检复查');
      final iPat = snap.text.indexOf('跑步标签下');
      expect(iPref, greaterThan(0));
      expect(iPinned, greaterThan(iPref));
      expect(iProfile, greaterThan(iPinned));
      expect(iPeriod, greaterThan(iProfile));
      expect(iEntity, greaterThan(iPeriod));
      expect(iFollow, greaterThan(iEntity));
      expect(iPat, greaterThan(iFollow));

      // 已结束时期、远期 followup、以及关闭 sensitiveTopics 时的敏感记忆均不进快照。
      expect(snap.text, isNot(contains('去年搬家过渡期')));
      expect(snap.text, isNot(contains('明年夏天再考驾照')));
      expect(snap.text, isNot(contains('心理咨询')));

      // 关闭 patterns 时不包含规律层；开启 sensitiveTopics 时允许敏感记忆。
      final snap2 = buildAiMemorySnapshot(
        activeMemories: memories,
        activeEntities: entities,
        sourcesByTarget: const <String, List<AiMemorySourceRow>>{},
        options: const AiMemoryOptions(
          snapshotBudget: 1500,
          sensitiveTopics: true,
          patterns: false,
        ),
        chinese: true,
        now: now,
      );
      expect(snap2.text, contains('心理咨询'));
      expect(snap2.text, isNot(contains('跑步标签下')));
    });

    test('truncates at snapshotBudget and hints recall_memories', () {
      final many = <AiMemoryRow>[
        for (var i = 0; i < 30; i++)
          mem(
            'm_$i',
            kind: AiMemoryKind.profile,
            content: '这是一条较长的个人画像记忆用于测试预算截断效果编号$i，包含足够多的字数以便触发截断',
          ),
      ];
      final snap = buildAiMemorySnapshot(
        activeMemories: many,
        activeEntities: const <AiMemoryEntityRow>[],
        sourcesByTarget: const <String, List<AiMemorySourceRow>>{},
        options: const AiMemoryOptions(snapshotBudget: 200),
        chinese: true,
        now: now,
      );
      expect(snap.includedCount, greaterThan(0));
      expect(snap.includedCount, lessThan(30));
      expect(snap.omittedCount, 30 - snap.includedCount);
      expect(snap.text, contains('recall_memories'));
    });
  });

  group('AiMemoryRefBook & aiAgentHistory', () {
    test('continues [Mn] numbering across turns without reusing numbers', () {
      final book1 = AiMemoryRefBook();
      final r1 = book1.refFor(
        memoryId: 'mem-a',
        kind: 'profile',
        content: '住在杭州',
        origin: 'user_written',
      );
      final r2 = book1.refFor(
        memoryId: 'mem-b',
        kind: 'preference',
        content: '回答简短',
        origin: 'user_said',
      );
      expect(r1, 'M1');
      expect(r2, 'M2');
      expect(book1.memoryIdOf('[m2]'), 'mem-b');

      final historyRows = <AiMessageRow>[
        AiMessageRow(
          id: 1,
          messageId: 'msg-1',
          conversationId: 'c1',
          role: AiMessageRole.assistant,
          content: '记得你住在杭州 [M1]。',
          reasoning: '',
          citations: '[]',
          steps: '[]',
          meta: jsonEncode(<String, Object?>{
            'memoryRefs': <Object?>[for (final r in book1.fresh) r.toJson()],
          }),
          status: AiMessageStatus.done,
          createdAt: now,
        ),
      ];
      final restored = aiAgentMemoryRefsOf(historyRows);
      final book2 = AiMemoryRefBook(restored);
      expect(
        book2.refFor(
          memoryId: 'mem-a',
          kind: 'profile',
          content: '住在杭州',
          origin: 'user_written',
        ),
        'M1',
      );
      expect(
        book2.refFor(
          memoryId: 'mem-c',
          kind: 'note',
          content: '养了猫',
          origin: 'user_said',
        ),
        'M3',
      );
      expect(book2.fresh.map((e) => e.ref), <String>['M3']);
    });

    test(
      'tracks hasMemorySnapshot in window and re-enables after eviction',
      () {
        const target = AiResolvedModel(
          AiProviderConfig(
            id: 'p1',
            name: 'Test',
            protocol: AiProtocol.openAi,
            baseUrl: 'https://example.com',
            models: <AiModelConfig>[AiModelConfig(id: 'm1')],
          ),
          AiModelConfig(id: 'm1'),
        );
        final rows = <AiMessageRow>[
          AiMessageRow(
            id: 1,
            messageId: 'u1',
            conversationId: 'c1',
            role: AiMessageRole.user,
            content: '第一轮问题',
            reasoning: '',
            citations: '[]',
            steps: '[]',
            meta: jsonEncode(<String, Object?>{
              'prompt': '<memory>快照</memory>\n第一轮问题',
              'memorySnapshot': true,
            }),
            status: AiMessageStatus.done,
            createdAt: now,
          ),
          AiMessageRow(
            id: 2,
            messageId: 'a1',
            conversationId: 'c1',
            role: AiMessageRole.assistant,
            content: '收到，记住了。',
            reasoning: '',
            citations: '[]',
            steps: '[]',
            meta: '{}',
            status: AiMessageStatus.done,
            createdAt: now.add(const Duration(seconds: 5)),
          ),
          AiMessageRow(
            id: 3,
            messageId: 'u2',
            conversationId: 'c1',
            role: AiMessageRole.user,
            content: '第二轮很长的问题' * 30,
            reasoning: '',
            citations: '[]',
            steps: '[]',
            meta: '{}',
            status: AiMessageStatus.done,
            createdAt: now.add(const Duration(seconds: 10)),
          ),
          AiMessageRow(
            id: 4,
            messageId: 'a2',
            conversationId: 'c1',
            role: AiMessageRole.assistant,
            content: '第二轮很长的回答' * 30,
            reasoning: '',
            citations: '[]',
            steps: '[]',
            meta: '{}',
            status: AiMessageStatus.done,
            createdAt: now.add(const Duration(seconds: 15)),
          ),
        ];

        final full = aiAgentHistory(
          rows,
          l10n: zh,
          target: target,
          budget: 10000,
        );
        expect(full.hasMemorySnapshot, isTrue);

        // 窗口收缩把带快照的首轮滚出后，hasMemorySnapshot 变为 false，下一轮可重新附带。
        final evicted = aiAgentHistory(
          rows,
          l10n: zh,
          target: target,
          budget: 200,
        );
        expect(evicted.hasMemorySnapshot, isFalse);
      },
    );
  });

  group('feature matrix & private diary isolation', () {
    test('builds minimized contexts per feature', () {
      final entities = <AiMemoryEntityRow>[
        ent('e_lin', name: '小林', aliases: <String>['林远'], mentionCount: 10),
        ent('e_wang', name: '老王', mentionCount: 2),
      ];
      final memories = <AiMemoryRow>[
        mem(
          'm_pref',
          kind: AiMemoryKind.preference,
          content: '不要说教',
          origin: AiMemoryOrigin.userSaid,
        ),
        mem(
          'm_lin',
          kind: AiMemoryKind.event,
          entityId: 'e_lin',
          content: '和林远一起训练',
          observedAt: DateTime(2026, 11, 10),
        ),
        mem(
          'm_wang',
          kind: AiMemoryKind.event,
          entityId: 'e_wang',
          content: '去年和老王出差',
          observedAt: DateTime(2025, 1, 10),
        ),
        mem(
          'm_period',
          kind: AiMemoryKind.period,
          content: '冲刺论文写作',
          validFrom: DateTime(2026, 11, 1),
        ),
        mem(
          'm_follow',
          kind: AiMemoryKind.followup,
          content: '下周复试结果',
          attrs: jsonEncode({'due': '2026-11-24'}),
        ),
      ];

      final reply = buildReplyMemoryContext(
        diaryText: '今天下午和林远一起去西湖边跑了 10 公里',
        activeMemories: memories,
        activeEntities: entities,
        options: AiMemoryOptions.defaults,
        chinese: true,
        now: now,
      );
      expect(reply.text, contains('不要说教'));
      expect(reply.text, contains('林远'));
      expect(reply.text, isNot(contains('老王')));

      final cues = pickPromptsMemoryCues(
        activeMemories: memories,
        options: AiMemoryOptions.defaults,
        now: now,
      );
      expect(
        cues.map((c) => c.memoryId),
        containsAll(<String>['m_follow', 'm_period']),
      );

      final recap = buildRecapMemoryContext(
        rangeStart: DateTime(2026, 11, 1),
        rangeEnd: DateTime(2026, 11, 30),
        activeMemories: memories,
        activeEntities: entities,
        options: AiMemoryOptions.defaults,
        chinese: true,
        now: now,
      );
      expect(recap.text, contains('林远'));
      expect(recap.text, isNot(contains('去年和老王出差')));

      final writing = buildWritingMemoryContext(
        activeMemories: memories,
        options: AiMemoryOptions.defaults,
        chinese: true,
        now: now,
      );
      expect(writing.text, contains('不要说教'));
      expect(writing.text, isNot(contains('林远')));

      final names = buildSuggestEntityNames(entities);
      expect(names, <String>['小林', '老王']);
    });

    test(
      'never loads memory for private diaries even when memory module is on',
      () async {
        final db = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(db.close);

        await db.createAiMemory(
          kind: AiMemoryKind.preference.wire,
          content: '语气温和简短',
          origin: AiMemoryOrigin.userWritten.wire,
          sources: const <AiMemorySourceInput>[],
        );
        await db.createAiMemoryEntity(
          kind: AiMemoryEntityKind.person.wire,
          name: '小林',
          origin: AiMemoryOrigin.userWritten.wire,
        );
        final privNb = await db.createNotebook(
          name: '私密本',
          visibility: NotebookVisibility.hidden,
        );
        final privDiaryId = await db.createDiary(
          title: '私密日记',
          contentDocJson: '',
          contentText: '今天见了小林',
          metadataJson: '{}',
        );
        await db.addDiariesToNotebook(privNb, <String>[privDiaryId]);
        final pubDiaryId = await db.createDiary(
          title: '普通日记',
          contentDocJson: '',
          contentText: '今天见了小林',
          metadataJson: '{}',
        );
        final prefsOn = AiPreferences.defaults.withModule(
          AiModule.memory,
          true,
        );

        final privReply = await loadReplyMemorySnapshot(
          database: db,
          prefs: prefsOn,
          diary: AiContextDiary(
            diaryId: privDiaryId,
            title: '私密日记',
            contentText: '今天见了小林',
            createdAt: now,
            tags: const <String>[],
            isArchived: false,
          ),
          chinese: true,
          now: now,
        );
        expect(privReply.isEmpty, isTrue);

        final privWrite = await loadWritingMemorySnapshot(
          database: db,
          prefs: prefsOn,
          diaryId: privDiaryId,
          chinese: true,
          now: now,
        );
        expect(privWrite.isEmpty, isTrue);

        final privSuggest = await loadSuggestEntityNames(
          database: db,
          prefs: prefsOn,
          diaryId: privDiaryId,
        );
        expect(privSuggest, isEmpty);

        // 非私密日记正常取用。
        final pubReply = await loadReplyMemorySnapshot(
          database: db,
          prefs: prefsOn,
          diary: AiContextDiary(
            diaryId: pubDiaryId,
            title: '普通日记',
            contentText: '今天见了小林',
            createdAt: now,
            tags: const <String>[],
            isArchived: false,
          ),
          chinese: true,
          now: now,
        );
        expect(pubReply.isEmpty, isFalse);
        expect(pubReply.text, contains('语气温和简短'));
        expect(
          await loadSuggestEntityNames(
            database: db,
            prefs: prefsOn,
            diaryId: pubDiaryId,
          ),
          <String>['小林'],
        );
      },
    );

    test(
      'P2 #23: pinned duplicate in preference layer does not skip other pinned memories',
      () {
        final memories = <AiMemoryRow>[
          mem(
            'm_pinned_pref',
            kind: AiMemoryKind.preference,
            content: '回答直接简洁',
            origin: AiMemoryOrigin.userWritten,
            pinned: true,
          ),
          mem(
            'm_pinned_note',
            kind: AiMemoryKind.note,
            content: '我的猫叫团子',
            origin: AiMemoryOrigin.userWritten,
            pinned: true,
            observedAt: now.subtract(const Duration(days: 5)),
          ),
          mem(
            'm_profile_other',
            kind: AiMemoryKind.profile,
            content: '住在杭州西湖区',
            origin: AiMemoryOrigin.userWritten,
            pinned: false,
          ),
        ];
        final snap = buildAiMemorySnapshot(
          activeMemories: memories,
          activeEntities: const <AiMemoryEntityRow>[],
          sourcesByTarget: const <String, List<AiMemorySourceRow>>{},
          options: const AiMemoryOptions(snapshotBudget: 1200),
          chinese: true,
          now: now,
        );
        expect(snap.text, contains('回答直接简洁'));
        expect(snap.text, contains('我的猫叫团子'));
        expect(snap.text, contains('住在杭州西湖区'));
      },
    );

    test(
      'P1 #2: aiAgentHistory with includeMemory=false strips old <memory> snapshot and memory tool results',
      () {
        const target = AiResolvedModel(
          AiProviderConfig(
            id: 'p1',
            name: 'Test',
            protocol: AiProtocol.openAi,
            baseUrl: 'https://example.com',
            models: <AiModelConfig>[AiModelConfig(id: 'm1')],
          ),
          AiModelConfig(id: 'm1'),
        );
        final rows = <AiMessageRow>[
          AiMessageRow(
            id: 1,
            messageId: 'u1',
            conversationId: 'c1',
            role: AiMessageRole.user,
            content: '帮我查一下日记',
            reasoning: '',
            citations: '[]',
            steps: '[]',
            meta: jsonEncode(<String, Object?>{
              'prompt': '<memory>\n[M1] 偏好：秘密偏好内容\n</memory>\n\n帮我查一下日记',
              'memorySnapshot': true,
            }),
            status: AiMessageStatus.done,
            createdAt: now,
          ),
          AiMessageRow(
            id: 2,
            messageId: 'a1',
            conversationId: 'c1',
            role: AiMessageRole.assistant,
            content: '查到了相关日记。',
            reasoning: '',
            citations: '[]',
            steps: AiAgentStepRecord.encodeList(<AiAgentStepRecord>[
              const AiAgentStepRecord(
                calls: <AiAgentCallRecord>[
                  AiAgentCallRecord(
                    id: 'call_mem',
                    tool: 'recall_memories',
                    args: <String, Object?>{'query': '秘密'},
                    status: AiToolCallStatus.succeeded,
                    result: '{"memories":[{"content":"不应泄露的旧记忆"}]}',
                  ),
                  AiAgentCallRecord(
                    id: 'call_diary',
                    tool: 'read_diaries',
                    args: <String, Object?>{
                      'ids': <String>['D1'],
                    },
                    status: AiToolCallStatus.succeeded,
                    result: '{"diaries":[{"title":"公开日记"}]}',
                  ),
                ],
              ),
            ]),
            meta: jsonEncode(<String, Object?>{
              'agent': true,
              'refs': const <Object?>[],
              'providerId': 'p1',
              'model': 'm1',
            }),
            status: AiMessageStatus.done,
            createdAt: now.add(const Duration(seconds: 5)),
          ),
        ];

        final stripped = aiAgentHistory(
          rows,
          l10n: zh,
          target: target,
          includeMemory: false,
        );
        expect(stripped.hasMemorySnapshot, isFalse);
        final serialized = stripped.messages
            .expand((m) => m.parts)
            .map(
              (p) => switch (p) {
                AiTextPart(:final text) => text,
                AiToolCallPart(:final call) =>
                  '${call.name}:${call.argumentsRaw}',
                AiToolResultPart(:final name, :final content) =>
                  '$name:$content',
                _ => '',
              },
            )
            .join('\n');
        expect(serialized, isNot(contains('秘密偏好内容')));
        expect(serialized, isNot(contains('recall_memories')));
        expect(serialized, isNot(contains('不应泄露的旧记忆')));
        expect(serialized, contains('read_diaries'));
        expect(serialized, contains('公开日记'));
      },
    );

    test(
      'P1 #3 & P2 #9: loadRetrievalMemoryContext and loadSuggestEntityNames filter active memories/entities from excluded diaries',
      () async {
        final db = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(db.close);

        final nbExcluded = await db.createNotebook(name: '隐藏笔记本');
        final excludedDiary = await db.createDiary(
          title: '隐藏记录',
          contentDocJson: '',
          contentText: '与火星人讨论秘密项目',
          metadataJson: '{}',
        );
        await db.addDiariesToNotebook(nbExcluded, <String>[excludedDiary]);
        final pubDiary = await db.createDiary(
          title: '公开记录',
          contentDocJson: '',
          contentText: '与小林讨论公开项目',
          metadataJson: '{}',
        );

        // 即使记忆与实体在库里仍是 active（如同步恢复后未带排除项重算），取用前仍须按隐私过滤。
        await db.createAiMemoryEntity(
          kind: AiMemoryEntityKind.person.wire,
          name: '火星人',
          origin: AiMemoryOrigin.diaryInferred.wire,
          sources: <AiMemorySourceInput>[
            AiMemorySourceInput(sourceKind: 'diary', sourceId: excludedDiary),
          ],
        );
        await db.createAiMemoryEntity(
          kind: AiMemoryEntityKind.person.wire,
          name: '小林',
          origin: AiMemoryOrigin.diaryInferred.wire,
          sources: <AiMemorySourceInput>[
            AiMemorySourceInput(sourceKind: 'diary', sourceId: pubDiary),
          ],
        );
        await db.createAiMemory(
          kind: AiMemoryKind.event.wire,
          content: '火星人秘密项目细节',
          origin: AiMemoryOrigin.diaryInferred.wire,
          sources: <AiMemorySourceInput>[
            AiMemorySourceInput(sourceKind: 'diary', sourceId: excludedDiary),
          ],
        );
        await db.createAiMemory(
          kind: AiMemoryKind.event.wire,
          content: '小林公开项目细节',
          origin: AiMemoryOrigin.diaryInferred.wire,
          sources: <AiMemorySourceInput>[
            AiMemorySourceInput(sourceKind: 'diary', sourceId: pubDiary),
          ],
        );

        final prefs = AiPreferences.defaults
            .withModule(AiModule.memory, true)
            .copyWith(
              privacy: AiPrivacyOptions(
                excludedNotebookIds: <String>{nbExcluded},
              ),
            );

        final retrieval = await loadRetrievalMemoryContext(
          database: db,
          prefs: prefs,
          question: '秘密项目',
          chinese: true,
          memoryOff: false,
          refBook: AiMemoryRefBook(),
          now: now,
        );
        expect(retrieval.text, isNot(contains('火星人秘密项目细节')));

        final suggestNames = await loadSuggestEntityNames(
          database: db,
          prefs: prefs,
          diaryId: pubDiary,
          now: now,
        );
        expect(suggestNames, <String>['小林']);
      },
    );
  });
}
