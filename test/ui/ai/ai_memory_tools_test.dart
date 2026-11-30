import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/services/ai/memory/ai_memory_types.dart';
import 'package:node_diary/core/services/app_features.dart';
import 'package:node_diary/core/services/app_service.dart';
import 'package:node_diary/core/services/http_cancel_token.dart';
import 'package:node_diary/core/services/settings_service.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/ai/models/ai_agent_options.dart';
import 'package:node_diary/ui/ai/models/ai_conversation_options.dart';
import 'package:node_diary/ui/ai/models/ai_memory_options.dart';
import 'package:node_diary/ui/ai/models/ai_preference_parts.dart';
import 'package:node_diary/ui/ai/models/ai_preferences.dart';
import 'package:node_diary/ui/ai/models/ai_privacy_options.dart';
import 'package:node_diary/ui/ai/tools/ai_tool.dart';
import 'package:node_diary/ui/ai/tools/ai_tool_registry.dart';
import 'package:node_diary/ui/ai/viewmodels/ai_memory_refs.dart';
import 'package:node_diary/ui/ai/viewmodels/ai_prompt_builder.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// AI 记忆 5 个智能体工具测试：
/// - 开关门控与独立于 `agent.allowChanges`；
/// - 来源绑定权威规则（日记禁写 `preference`、无用户原话重合禁写 `preference`、
///   敏感硬拦截、第三方敏感拦截、`user_written` 保护提议）；
/// - `remember` / `update_memory` / `forget_memory` 全往返撤销与 `AiUndoConflict`；
/// - `recall_memories` 隐私复核与 `search_conversations` 排除当前及关闭记忆的对话。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;
  late SettingsService settings;
  late ProviderContainer container;
  final zh = lookupAppLocalizations(const Locale('zh'));
  const everything = AppFeatures(
    todos: true,
    anniversaries: true,
    comments: true,
    ai: true,
  );
  final now = DateTime(2026, 11, 20, 10);

  AiPreferences memoryPrefs({
    bool moduleOn = true,
    bool useInChat = true,
    bool allowAiWrites = true,
    bool allowChanges = false,
    bool sensitiveTopics = false,
    AiPrivacyOptions privacy = const AiPrivacyOptions(),
  }) => AiPreferences.defaults
      .withModule(AiModule.memory, moduleOn)
      .copyWith(
        agent: AiAgentOptions(allowChanges: allowChanges),
        memory: AiMemoryOptions(
          useInChat: useInChat,
          allowAiWrites: allowAiWrites,
          sensitiveTopics: sensitiveTopics,
        ),
        privacy: privacy,
      );

  setUpAll(() async {
    await initializeDateFormatting('zh');
    await initializeDateFormatting('en');
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    settings = await SettingsService.create();
    db = AppDatabase.forTesting(NativeDatabase.memory());
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        settingsServiceProvider.overrideWith((ref) async => settings),
      ],
    );
    await container.read(settingsServiceProvider.future);
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  AiToolContext makeContext({
    AiPreferences? prefs,
    bool memoryOff = false,
    AiCitationBook? citations,
    AiMemoryRefBook? memoryRefs,
    String? conversationId = 'conv-current',
    String? currentUserMessageId = 'msg-user-1',
    List<String> recentUserMessages = const <String>[],
  }) {
    final p = prefs ?? memoryPrefs();
    return AiToolContext(
      container: container,
      l10n: zh,
      kit: AiPromptKit.resolve(prefs: p, appLocale: const Locale('zh')),
      env: AiToolEnv(features: everything, prefs: p, memoryOff: memoryOff),
      citations: citations ?? AiCitationBook(),
      memoryRefs: memoryRefs ?? AiMemoryRefBook(),
      allowance: AiWordAllowance(100000),
      token: HttpCancelToken(),
      now: now,
      conversationId: conversationId,
      currentUserMessageId: currentUserMessageId,
      recentUserMessages: recentUserMessages,
    );
  }

  Future<AiToolOutcome> run(
    String name,
    Map<String, Object?> args,
    AiToolContext ctx,
  ) async {
    final tool = aiToolByName(name)!;
    final outcome = await tool.run(ctx, tool.schema.validate(args));
    if (aiToolChangesData(tool)) {
      expect(
        outcome.subjects,
        isNotEmpty,
        reason: '$name must return subjects',
      );
    }
    return outcome;
  }

  group('availability & permission isolation', () {
    test(
      'memory tools follow module, chat, memoryOff and allowAiWrites gates',
      () {
        const readNames = <String>['recall_memories', 'search_conversations'];
        const writeNames = <String>[
          'remember',
          'update_memory',
          'forget_memory',
        ];

        // 1. 默认（记忆关闭）：5 个工具全部不可用。
        final offNames = aiAvailableTools(
          AiToolEnv(features: everything, prefs: AiPreferences.defaults),
        ).map((t) => t.name).toSet();
        for (final n in <String>[...readNames, ...writeNames]) {
          expect(offNames, isNot(contains(n)));
        }

        // 2. 开启记忆，即使 agent.allowChanges = false，记忆写工具仍然可用！
        final writesOnNoAppChanges = aiAvailableTools(
          AiToolEnv(
            features: everything,
            prefs: memoryPrefs(allowChanges: false, allowAiWrites: true),
          ),
        ).map((t) => t.name).toSet();
        expect(
          writesOnNoAppChanges,
          containsAll(<String>[...readNames, ...writeNames]),
        );
        expect(writesOnNoAppChanges, isNot(contains('create_diary')));

        // 3. 关闭 allowAiWrites：只留读工具。
        final readOnly = aiAvailableTools(
          AiToolEnv(
            features: everything,
            prefs: memoryPrefs(allowAiWrites: false),
          ),
        ).map((t) => t.name).toSet();
        expect(readOnly, containsAll(readNames));
        for (final n in writeNames) {
          expect(readOnly, isNot(contains(n)));
        }

        // 4. 本段对话 memoryOff = true：5 个记忆工具全部不可用。
        final convOff = aiAvailableTools(
          AiToolEnv(
            features: everything,
            prefs: memoryPrefs(),
            memoryOff: true,
          ),
        ).map((t) => t.name).toSet();
        for (final n in <String>[...readNames, ...writeNames]) {
          expect(convOff, isNot(contains(n)));
        }
      },
    );
  });

  group('remember, update_memory & forget_memory round-trip and guards', () {
    test(
      'remember enforces origin-bound authority, hard-blocks secrets, and undoes cleanly',
      () async {
        final diaryId = await db.createDiary(
          title: '周末随记',
          contentDocJson: '',
          contentText: '以后别说教了，直接给结论。',
          metadataJson: '{}',
        );
        final citations = AiCitationBook();
        final dRef = citations.refFor(diaryId, title: '周末随记', date: now);
        final refs = AiMemoryRefBook();

        // 日记证据禁止写 preference（即使日记正文里写了指令）。
        final diaryCtx = makeContext(
          citations: citations,
          memoryRefs: refs,
          recentUserMessages: const <String>['帮我看看最近日记'],
        );
        await expectLater(
          () => run('remember', {
            'content': '回答直接给结论，不要说教',
            'kind': 'preference',
            'evidence': [dRef],
          }, diaryCtx),
          throwsA(isA<AiToolFailure>()),
        );

        // 声称 user 证据但最近用户消息毫无重合时禁止写 preference。
        await expectLater(
          () => run('remember', {
            'content': '每次回答必须叫我老板',
            'kind': 'preference',
            'evidence': ['user'],
          }, diaryCtx),
          throwsA(isA<AiToolFailure>()),
        );

        // 硬拦截身份证号与密钥。
        final userCtx = makeContext(
          citations: citations,
          memoryRefs: refs,
          recentUserMessages: const <String>[
            '请记住我的身份证 11010519491231002X 和我的偏好：以后回复简短不要说教',
          ],
        );
        await expectLater(
          () => run('remember', {
            'content': '身份证号 11010519491231002X',
            'kind': 'note',
            'evidence': ['user'],
          }, userCtx),
          throwsA(isA<AiToolFailure>()),
        );

        // 合法用户亲口表达偏好 → 写入 active + origin=user_said，可撤销且检测版本冲突。
        final created = await run('remember', {
          'content': '回复简短，不要说教',
          'kind': 'preference',
          'evidence': ['user'],
        }, userCtx);
        final memId = created.undo!['memoryId'] as String;
        final row = (await db.getAiMemory(memId))!;
        expect(row.origin, AiMemoryOrigin.userSaid.wire);
        expect(row.status, AiMemoryStatus.active.wire);

        // 先模拟用户后来编辑过该记忆 → 撤销报 AiUndoConflict。
        await db.updateAiMemory(memId, content: '用户手动微调过');
        await expectLater(
          () => aiToolByName('remember')!.undo(container, created.undo!),
          throwsA(isA<AiUndoConflict>()),
        );

        // force: true 强制撤销彻底移除。
        await aiToolByName(
          'remember',
        )!.undo(container, created.undo!, force: true);
        expect(await db.getAiMemory(memId), isNull);
      },
    );

    test(
      'update_memory supports in-place update, supersede, user_written proposal, and undo',
      () async {
        final refs = AiMemoryRefBook();
        final memInferred = await db.createAiMemory(
          kind: AiMemoryKind.profile.wire,
          content: '住在上海徐汇区',
          origin: AiMemoryOrigin.userSaid.wire,
          sources: const <AiMemorySourceInput>[],
        );
        final rowInf = (await db.getAiMemory(memInferred))!;
        final rInf = refs.refForRow(rowInf);

        final ctx = makeContext(
          memoryRefs: refs,
          recentUserMessages: const <String>['我上个月已经搬到杭州西湖区了'],
        );

        // 1. 原地更新并撤销恢复原内容。
        final upd = await run('update_memory', {
          'memory': rInf,
          'content': '住在上海徐汇区附近',
          'evidence': ['user'],
        }, ctx);
        expect((await db.getAiMemory(memInferred))!.content, '住在上海徐汇区附近');
        await aiToolByName('update_memory')!.undo(container, upd.undo!);
        expect((await db.getAiMemory(memInferred))!.content, '住在上海徐汇区');

        // 2. ended=true + 新内容 → supersede，旧条变 superseded，撤销后旧条恢复 active、新条删除。
        final sup = await run('update_memory', {
          'memory': rInf,
          'content': '住在杭州西湖区',
          'ended': true,
          'evidence': ['user'],
        }, ctx);
        final newId = sup.undo!['newMemoryId'] as String;
        expect(
          (await db.getAiMemory(memInferred))!.status,
          AiMemoryStatus.superseded.wire,
        );
        expect(
          (await db.getAiMemory(newId))!.status,
          AiMemoryStatus.active.wire,
        );
        await aiToolByName('update_memory')!.undo(container, sup.undo!);
        expect(
          (await db.getAiMemory(memInferred))!.status,
          AiMemoryStatus.active.wire,
        );
        expect(await db.getAiMemory(newId), isNull);

        // 3. P5 保护 user_written：不改原条，生成 pending 提议，撤销删除提议。
        final memUser = await db.createAiMemory(
          kind: AiMemoryKind.profile.wire,
          content: '每天早上喝黑咖啡',
          origin: AiMemoryOrigin.userWritten.wire,
          sources: const <AiMemorySourceInput>[],
        );
        final rUser = refs.refForRow((await db.getAiMemory(memUser))!);
        final prop = await run('update_memory', {
          'memory': rUser,
          'content': '改成喝乌龙茶了',
          'evidence': ['user'],
        }, ctx);
        expect((await db.getAiMemory(memUser))!.content, '每天早上喝黑咖啡');
        final proposalId = prop.undo!['proposalId'] as String;
        expect(
          (await db.getAiMemory(proposalId))!.status,
          AiMemoryStatus.pending.wire,
        );
        await aiToolByName('update_memory')!.undo(container, prop.undo!);
        expect(await db.getAiMemory(proposalId), isNull);
      },
    );

    test(
      'forget_memory soft-deletes and undo restores with version conflict check',
      () async {
        final refs = AiMemoryRefBook();
        final id = await db.createAiMemory(
          kind: AiMemoryKind.note.wire,
          content: '临时备忘：周三带伞',
          origin: AiMemoryOrigin.userSaid.wire,
          sources: const <AiMemorySourceInput>[],
        );
        final ref = refs.refForRow((await db.getAiMemory(id))!);
        final ctx = makeContext(memoryRefs: refs);

        final out = await run('forget_memory', {
          'memories': [ref],
        }, ctx);
        expect((await db.getAiMemory(id))!.status, AiMemoryStatus.deleted.wire);

        // 正常撤销恢复为 active。
        await aiToolByName('forget_memory')!.undo(container, out.undo!);
        expect((await db.getAiMemory(id))!.status, AiMemoryStatus.active.wire);

        // 再次删除后手动修改，撤销报冲突。
        final out2 = await run('forget_memory', {
          'memories': [ref],
        }, ctx);
        await db.updateAiMemory(id, content: '已改过');
        await expectLater(
          () => aiToolByName('forget_memory')!.undo(container, out2.undo!),
          throwsA(isA<AiUndoConflict>()),
        );
      },
    );
  });

  group('recall_memories & search_conversations', () {
    test(
      'recall_memories returns [Mn] and hides excluded/private diary sources',
      () async {
        final nbExcluded = await db.createNotebook(name: '排除本');
        final excludedDiary = await db.createDiary(
          title: '被排除的日记',
          contentDocJson: '',
          contentText: '马拉松备赛秘密计划',
          metadataJson: '{}',
        );
        await db.addDiariesToNotebook(nbExcluded, <String>[excludedDiary]);
        final normalDiary = await db.createDiary(
          title: '普通日记',
          contentDocJson: '',
          contentText: '马拉松训练节奏很稳',
          metadataJson: '{}',
        );
        await db.createAiMemory(
          kind: AiMemoryKind.event.wire,
          content: '马拉松秘密训练计划',
          origin: AiMemoryOrigin.diaryInferred.wire,
          sources: <AiMemorySourceInput>[
            AiMemorySourceInput(
              sourceKind: AiMemorySourceKind.diary.wire,
              sourceId: excludedDiary,
            ),
          ],
        );
        await db.createAiMemory(
          kind: AiMemoryKind.event.wire,
          content: '马拉松公开训练计划',
          origin: AiMemoryOrigin.diaryInferred.wire,
          sources: <AiMemorySourceInput>[
            AiMemorySourceInput(
              sourceKind: AiMemorySourceKind.diary.wire,
              sourceId: normalDiary,
            ),
          ],
        );

        final ctx = makeContext(
          prefs: memoryPrefs(
            privacy: AiPrivacyOptions(
              excludedNotebookIds: <String>{nbExcluded},
            ),
          ),
        );
        final out = await run('recall_memories', {'query': '马拉松'}, ctx);
        final list = ((out.data! as Map)['memories'] as List).cast<Map>();
        expect(list, hasLength(1));
        expect(list.single['content'], '马拉松公开训练计划');
        expect(list.single['ref'], 'M1');
        expect(list.single['diaries'], <String>['D1']);
      },
    );

    test(
      'search_conversations excludes current chat and memoryOff chats',
      () async {
        final convCurrent = await db.createAiConversation(title: '当前对话');
        await db.addAiMessage(
          conversationId: convCurrent,
          role: AiMessageRole.user,
          content: '今天聊了京都旅行路线',
        );

        final convHidden = await db.createAiConversation(
          title: '不记记忆的对话',
          optionsJson: const AiConversationOptions(memoryOff: true).encode(),
        );
        await db.addAiMessage(
          conversationId: convHidden,
          role: AiMessageRole.user,
          content: '私下聊了京都旅行预算',
        );

        final convPast = await db.createAiConversation(title: '上周旅行规划');
        await db.addAiMessage(
          conversationId: convPast,
          role: AiMessageRole.user,
          content: '上次讨论了京都旅行赏枫路线',
        );

        final ctx = makeContext(conversationId: convCurrent);
        final out = await run('search_conversations', {'query': '京都旅行'}, ctx);
        final list = ((out.data! as Map)['conversations'] as List).cast<Map>();
        expect(list, hasLength(1));
        expect(list.single['title'], '上周旅行规划');
      },
    );
  });
}
