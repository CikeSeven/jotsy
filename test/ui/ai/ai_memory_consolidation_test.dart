import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/services/ai/ai_models.dart';
import 'package:node_diary/core/services/ai/ai_provider_config.dart';
import 'package:node_diary/core/services/ai/ai_service.dart';
import 'package:node_diary/core/services/ai/memory/ai_memory_types.dart';
import 'package:node_diary/core/services/http_cancel_token.dart';
import 'package:node_diary/ui/ai/controllers/ai_memory_consolidation_flow.dart';
import 'package:node_diary/ui/ai/models/ai_chat_scope.dart';
import 'package:node_diary/ui/ai/models/ai_memory_options.dart';
import 'package:node_diary/ui/ai/models/ai_preference_parts.dart';
import 'package:node_diary/ui/ai/models/ai_preferences.dart';
import 'package:node_diary/ui/ai/models/ai_privacy_options.dart';

class _RecordedCall {
  const _RecordedCall(this.target, this.prompt);
  final AiResolvedModel target;
  final String prompt;
}

class _FakeAiService extends Fake implements AiService {
  _FakeAiService({
    required this.memoryModel,
    required this.chatModel,
    required this.onComplete,
  });

  final AiResolvedModel memoryModel;
  final AiResolvedModel chatModel;
  final Future<AiCompletion> Function(AiResolvedModel target, AiRequest request)
  onComplete;
  final List<_RecordedCall> calls = <_RecordedCall>[];

  @override
  AiResolvedModel? resolve(AiTaskKind task, {AiModelRef? override}) =>
      task == AiTaskKind.chat ? chatModel : memoryModel;

  @override
  Future<AiCompletion> complete(
    AiResolvedModel target,
    AiRequest request, {
    HttpCancelToken? cancelToken,
  }) async {
    final text = request.messages
        .expand((m) => m.parts)
        .whereType<AiTextPart>()
        .map((p) => p.text)
        .join('\n');
    calls.add(_RecordedCall(target, text));
    return onComplete(target, request);
  }
}

/// 记忆整理流程回归测试：
/// - P1 #1：二次裁决模型位于不同主机且未显式确认时复用已确认抽取主机；
/// - P1 #4：被排除日记产生的 pending 记忆不送入整理提示词；
/// - P1 #5：绑定私密日记的对话消息不进入整理；
/// - P1 #7：模型生成的实体摘要含敏感证件号或注入时不落盘；
/// - P2 #13：未开启自动确认时 supersede 候选不提前使旧记忆失效；
/// - P2 #14 / #15：按游标升序推进水位、未完成块不推水位、回顾无水位运行不覆盖旧水位。
void main() {
  const fastModel = AiResolvedModel(
    AiProviderConfig(
      id: 'p-fast',
      name: 'FastHost',
      protocol: AiProtocol.openAi,
      baseUrl: 'https://fast.example.com/v1',
      models: <AiModelConfig>[AiModelConfig(id: 'fast-1')],
    ),
    AiModelConfig(id: 'fast-1'),
  );
  const otherChatModel = AiResolvedModel(
    AiProviderConfig(
      id: 'p-chat',
      name: 'OtherHost',
      protocol: AiProtocol.openAi,
      baseUrl: 'https://other.example.com/v1',
      models: <AiModelConfig>[AiModelConfig(id: 'chat-1')],
    ),
    AiModelConfig(id: 'chat-1'),
  );

  late AppDatabase db;

  setUpAll(() async {
    await initializeDateFormatting('zh');
    await initializeDateFormatting('en');
  });

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
  });

  tearDown(() => db.close());

  test(
    'reuses confirmed host for reconciliation, filters excluded pending memories, blocks unsafe entity summary, and keeps old active on pending supersede',
    () async {
      final tOld = DateTime(2026, 3, 1, 10);
      final tNew = DateTime(2026, 5, 20, 10);

      // 1. 准备被排除日记本下的 pending 记忆（绝不能出现在提示词的“已有记忆”中）。
      final excludedNb = await db.createNotebook(name: '私下随记');
      final excludedDiary = await db.createDiary(
        title: '私下日记',
        contentDocJson: '',
        contentText: '不要发给 AI 的秘密安排',
        metadataJson: '{}',
        createdAtOverride: tOld,
      );
      await db.addDiariesToNotebook(excludedNb, <String>[excludedDiary]);
      await db.createAiMemory(
        kind: AiMemoryKind.note.wire,
        content: '绝密排除待确认记忆',
        origin: AiMemoryOrigin.diaryInferred.wire,
        status: AiMemoryStatus.pending.wire,
        sources: <AiMemorySourceInput>[
          AiMemorySourceInput(
            sourceKind: AiMemorySourceKind.diary.wire,
            sourceId: excludedDiary,
          ),
        ],
        now: tOld,
      );

      // 2. 准备一条公开旧记忆与一条新日记，使抽取触发 contradictions + 实体摘要刷新。
      final pubOldDiary = await db.createDiary(
        title: '旧日记',
        contentDocJson: '',
        contentText: '目前住在上海徐汇区。',
        metadataJson: '{}',
        createdAtOverride: tOld,
      );
      final oldMemId = await db.createAiMemory(
        kind: AiMemoryKind.profile.wire,
        content: '住在上海徐汇区',
        origin: AiMemoryOrigin.diaryInferred.wire,
        status: AiMemoryStatus.active.wire,
        observedAt: tOld,
        sources: <AiMemorySourceInput>[
          AiMemorySourceInput(
            sourceKind: AiMemorySourceKind.diary.wire,
            sourceId: pubOldDiary,
          ),
        ],
        now: tOld,
      );
      final pubNewDiary = await db.createDiary(
        title: '搬家日记',
        contentDocJson: '',
        contentText: '今天和小林一起把行李搬到了杭州西湖区的新家。',
        metadataJson: '{}',
        createdAtOverride: tNew,
      );

      final prefs = AiPreferences.defaults
          .withModule(AiModule.memory, true)
          .copyWith(
            memory: const AiMemoryOptions(autoConfirmInferred: false),
            privacy: AiPrivacyOptions(
              excludedNotebookIds: <String>{excludedNb},
            ),
          );

      final workload = await inspectAiMemoryPendingWorkload(
        database: db,
        prefs: prefs,
        now: tNew,
      );
      // 仅含公开日记且按从旧到新排布。
      expect(workload.diaries.map((d) => d.diaryId).toList(), <String>[
        pubOldDiary,
        pubNewDiary,
      ]);

      final fake = _FakeAiService(
        memoryModel: fastModel,
        chatModel: otherChatModel,
        onComplete: (target, request) async {
          final text = request.messages
              .expand((m) => m.parts)
              .whereType<AiTextPart>()
              .map((p) => p.text)
              .join('\n');
          if (text.contains('Group 1:')) {
            return const AiCompletion(
              text: '{"group":1,"decision":"supersede","reason":"moved"}',
            );
          }
          if (text.contains('新片段：') || text.contains('New excerpts:')) {
            // 模型在实体滚动摘要中吐出身份证号（应被硬拦截、不得覆盖摘要）。
            return const AiCompletion(
              text: '小林，身份证号 11010519491231002X，一起搬家的朋友。',
            );
          }
          // 抽取阶段：输出指向 [M1] 的矛盾项，并提及实体“小林”。
          return const AiCompletion(
            text:
                '{"kind":"profile","content":"现在住在杭州西湖区","entity":"小林","valid_from":"2026-05-20","evidence":["D2"],"quote":"今天和小林一起把行李搬到了杭州西湖区的新家","relation_to_existing":"contradicts:M1"}',
          );
        },
      );

      final outcome = await executeAiMemoryConsolidation(
        database: db,
        service: fake,
        prefs: prefs,
        locale: const Locale('zh'),
        workload: workload,
        cancelToken: HttpCancelToken(),
        now: tNew,
      );

      expect(outcome.error, isNull);
      // P1 #1：未显式传入跨主机确认过的 reconcileModel 时，所有调用都发往 fast.example.com，不触碰 other.example.com。
      expect(fake.calls, isNotEmpty);
      expect(
        fake.calls.every((c) => c.target.provider.host == 'fast.example.com'),
        isTrue,
      );
      // P1 #4：被排除日记的 pending 记忆从未出现在发给模型的提示词里。
      expect(fake.calls.any((c) => c.prompt.contains('绝密排除待确认记忆')), isFalse);
      // P2 #13：未开启 autoConfirmInferred 时，旧记忆保持 active，新候选为 pending 且带 conflictMemoryId。
      final oldAfter = (await db.getAiMemory(oldMemId))!;
      expect(oldAfter.status, AiMemoryStatus.active.wire);
      final pendingRows = await db.getAllAiMemories(
        statuses: <String>[AiMemoryStatus.pending.wire],
      );
      expect(
        pendingRows.any(
          (m) =>
              m.content == '现在住在杭州西湖区' &&
              m.attrs.contains('"conflictMemoryId":"$oldMemId"'),
        ),
        isTrue,
      );
      // P1 #7：含身份证号的模型摘要被硬拦截，未写入实体 summary。
      final entities = await db.getAllAiMemoryEntities();
      final lin = entities.where((e) => e.name == '小林').toList();
      expect(lin, hasLength(1));
      expect(lin.single.summary, isNot(contains('11010519491231002X')));
    },
  );

  test(
    'watermarks advance oldest-first only for completed chunks, ignore recap-only runs, and exclude private-diary chats',
    () async {
      final t1 = DateTime(2026, 5, 1, 9);
      final t2 = DateTime(2026, 5, 2, 9);
      final t3 = DateTime(2026, 5, 3, 9);

      final d1 = await db.createDiary(
        title: '第一天',
        contentDocJson: '',
        contentText: '第一天去西湖散步。' * 400,
        metadataJson: '{}',
        createdAtOverride: t1,
      );
      final d2 = await db.createDiary(
        title: '第二天',
        contentDocJson: '',
        contentText: '第二天去灵隐寺。' * 400,
        metadataJson: '{}',
        createdAtOverride: t2,
      );

      // 私密日记回应创建的对话（即使 memoryOff=false）也不应进入整理消息。
      final privNb = await db.createNotebook(
        name: '私密',
        visibility: NotebookVisibility.hidden,
      );
      final privDiary = await db.createDiary(
        title: '私密记录',
        contentDocJson: '',
        contentText: '绝密内容',
        metadataJson: '{}',
        createdAtOverride: t1,
      );
      await db.addDiariesToNotebook(privNb, <String>[privDiary]);
      final privConv = await db.createAiConversation(
        title: '关于私密记录',
        scopeJson: AiChatScope.diary(
          diaryId: privDiary,
          diaryTitle: '私密记录',
        ).encode(),
      );
      await db.addAiMessage(
        conversationId: privConv,
        role: AiMessageRole.assistant,
        content: '这是私密日记回应内容',
        now: t2,
      );

      final prefs = AiPreferences.defaults
          .withModule(AiModule.memory, true)
          .copyWith(privacy: const AiPrivacyOptions(contextBudget: 4000));

      final w1 = await inspectAiMemoryPendingWorkload(
        database: db,
        prefs: prefs,
        now: t3,
      );
      // 私密日记绑定的对话消息被排除。
      expect(w1.messages, isEmpty);
      // 日记按从旧到新排布（d1 在 d2 前）。
      expect(w1.diaries.map((d) => d.diaryId).toList(), <String>[d1, d2]);

      // 模拟第一块完成后立即取消，验证只推进到 d1 的游标，不跳过 d2，且 messageWatermarkTo 为 null。
      final token = HttpCancelToken();
      final fake = _FakeAiService(
        memoryModel: fastModel,
        chatModel: fastModel,
        onComplete: (target, request) async {
          token.cancel();
          return const AiCompletion(text: '');
        },
      );
      await executeAiMemoryConsolidation(
        database: db,
        service: fake,
        prefs: prefs,
        locale: const Locale('zh'),
        workload: w1,
        cancelToken: token,
        now: t3,
      );

      final wmAfterPartial = await db.getLatestAiMemoryWatermarks();
      expect(wmAfterPartial.diaryWatermarkTo, isNotNull);
      expect(wmAfterPartial.diaryWatermarkTo!.isBefore(t2), isTrue);
      expect(wmAfterPartial.messageWatermarkTo, isNull);

      // 插入一条类似“从回顾整理”的 run（updateWatermark=false，水位全空），
      // 下一次盘点仍能沿用刚才的 diaryWatermarkTo，只待处理 d2，不会重扫 d1。
      await db.createAiMemoryRun(
        status: 'done',
        now: t3.add(const Duration(minutes: 1)),
      );
      final w2 = await inspectAiMemoryPendingWorkload(
        database: db,
        prefs: prefs,
        now: t3.add(const Duration(minutes: 2)),
      );
      expect(w2.diaries.map((d) => d.diaryId).toList(), <String>[d2]);
    },
  );
}
