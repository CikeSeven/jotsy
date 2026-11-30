import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/services/ai/memory/ai_memory_types.dart';
import 'package:node_diary/core/services/app_service.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/ai/controllers/ai_chat_controller.dart';
import 'package:node_diary/ui/ai/controllers/ai_memory_migration.dart';
import 'package:node_diary/ui/ai/models/ai_conversation_options.dart';
import 'package:node_diary/ui/ai/models/ai_memory.dart';
import 'package:node_diary/ui/ai/models/ai_preference_parts.dart';
import 'package:node_diary/ui/ai/models/ai_preferences.dart';
import 'package:node_diary/ui/ai/pages/settings/ai_memory_entity_page.dart';
import 'package:node_diary/ui/ai/pages/settings/ai_memory_options_page.dart';
import 'package:node_diary/ui/ai/pages/settings/ai_memory_page.dart';
import 'package:node_diary/ui/ai/pages/settings/ai_memory_pending_page.dart';
import 'package:node_diary/ui/ai/pages/settings/ai_memory_report_page.dart';
import 'package:node_diary/ui/ai/pages/settings/ai_profile_page.dart';
import 'package:node_diary/ui/ai/pages/settings/ai_settings_page.dart';

import '../../support/diary_drafts_harness.dart';

/// AI 记忆页面与迁移测试：
/// - D1：记忆模块默认关闭；关闭时设置页仍提供入口，且默认不含欢迎页推广卡；
/// - D6：旧 `aboutMe` 幂等迁移进 `ai_memories`（`user_written` / `profile` / `pinned`）
///   并清空 `aboutMe`；`AiProfilePage` 聚焦文风并附记忆跳转横幅；
/// - `AiMemoryPendingPage` 审核接受（含冲突取代）与拒绝（写负样本）；
/// - 记忆全部页面在 320×720 窄屏、4 种语言及明暗主题下无溢出。
void main() {
  testWidgets(
    'D6: migrates legacy aboutMe idempotently and clears preference',
    (tester) async {
      final h = await DiaryDraftsHarness.create(tester);
      final legacy = AiPreferences.defaults.copyWith(
        aboutMe: '我住在杭州西湖区。\n养了一只叫团子的英短猫。',
        writingStyle: '语气克制平实',
      );
      await h.settings.setAiPrefsRaw(legacy.encode());

      final addedFirst = await migrateLegacyAboutMeToMemories(
        database: h.database,
        settings: h.settings,
        now: DateTime(2026, 11, 20),
      );
      expect(addedFirst, 2);

      final afterPrefs = AiPreferences.decode(h.settings.aiPrefsRaw);
      expect(afterPrefs.aboutMe, isEmpty);
      expect(afterPrefs.writingStyle, '语气克制平实');

      final memories = await h.database.getAllAiMemories();
      expect(memories, hasLength(2));
      for (final m in memories) {
        expect(m.origin, AiMemoryOrigin.userWritten.wire);
        expect(m.kind, AiMemoryKind.profile.wire);
        expect(m.pinned, isTrue);
      }

      // 再次调用完全幂等（即使旧备份又带回同样文案也不重复插入）。
      await h.settings.setAiPrefsRaw(legacy.encode());
      final addedSecond = await migrateLegacyAboutMeToMemories(
        database: h.database,
        settings: h.settings,
        now: DateTime(2026, 11, 20),
      );
      expect(addedSecond, 0);
      expect(await h.database.getAllAiMemories(), hasLength(2));
      await h.unmount();
    },
  );

  testWidgets(
    'D1 & D6: memory defaults off; AiProfilePage shows banner to AiMemoryPage',
    (tester) async {
      final h = await DiaryDraftsHarness.create(tester);
      expect(
        AiPreferences.decode(
          h.settings.aiPrefsRaw,
        ).isModuleEnabled(AiModule.memory),
        isFalse,
      );

      // AiSettingsPage 展示记忆入口与模块开关（默认关闭）。
      await h.pump(const AiSettingsPage());
      await tester.pumpAndSettle();
      expect(find.text(h.l10n.aiMemoryTitle), findsWidgets);

      // AiProfilePage 聚焦文风并含跳转 AiMemoryPage 的横幅。
      await h.pump(const AiProfilePage());
      await tester.pumpAndSettle();
      expect(find.text(h.l10n.aiProfileAboutMeMovedTitle), findsOneWidget);
      await tester.tap(find.text(h.l10n.aiProfileAboutMeMovedTitle));
      await tester.pumpAndSettle();
      expect(find.byType(AiMemoryPage), findsOneWidget);
      await h.unmount();
    },
  );

  testWidgets(
    'AiMemoryPendingPage approves conflict (supersedes old) and rejects as negative sample',
    (tester) async {
      final h = await DiaryDraftsHarness.create(tester);
      final oldId = await h.database.createAiMemory(
        kind: AiMemoryKind.profile.wire,
        content: '住在上海徐汇区',
        origin: AiMemoryOrigin.diaryInferred.wire,
        status: AiMemoryStatus.active.wire,
        sources: const <AiMemorySourceInput>[],
      );
      final candId = await h.database.createAiMemory(
        kind: AiMemoryKind.profile.wire,
        content: '搬到杭州西湖区了',
        attrsJson: jsonEncode(<String, Object?>{'conflictMemoryId': oldId}),
        origin: AiMemoryOrigin.diaryInferred.wire,
        status: AiMemoryStatus.pending.wire,
        sources: const <AiMemorySourceInput>[],
      );
      final rejId = await h.database.createAiMemory(
        kind: AiMemoryKind.note.wire,
        content: '周末喜欢爬山',
        origin: AiMemoryOrigin.diaryInferred.wire,
        status: AiMemoryStatus.pending.wire,
        sources: const <AiMemorySourceInput>[],
      );

      await h.pump(const AiMemoryPendingPage());
      await tester.pumpAndSettle();
      expect(find.text('搬到杭州西湖区了'), findsOneWidget);
      expect(find.text('周末喜欢爬山'), findsOneWidget);

      // 批准第一条带冲突的候选：旧条变 superseded，新条变 active。
      await tester.tap(find.text(h.l10n.aiMemorySaveAction).first);
      await tester.pumpAndSettle();
      expect(
        (await h.database.getAiMemory(candId))!.status,
        AiMemoryStatus.active.wire,
      );
      expect(
        (await h.database.getAiMemory(oldId))!.status,
        AiMemoryStatus.superseded.wire,
      );

      // 拒绝第二条：状态变 deleted 且写入 reject 负样本日志。
      await tester.tap(find.text(h.l10n.aiMemoryRejectAction).first);
      await tester.pumpAndSettle();
      expect(
        (await h.database.getAiMemory(rejId))!.status,
        AiMemoryStatus.deleted.wire,
      );
      final rejected = await h.database.getRejectedAiMemoryContents();
      expect(rejected, contains('周末喜欢爬山'));
      await h.unmount();
    },
  );

  for (final (locale, brightness) in const [
    (Locale('zh'), Brightness.light),
    (Locale('en'), Brightness.dark),
    (Locale('ja'), Brightness.light),
    (Locale('ru'), Brightness.dark),
  ]) {
    testWidgets(
      'memory pages lay out without overflow on 320x720 (${locale.languageCode}, ${brightness.name})',
      (tester) async {
        tester.view.physicalSize = const Size(320, 720);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final h = await DiaryDraftsHarness.create(tester);
        await h.settings.setAiPrefsRaw(
          AiPreferences.defaults.withModule(AiModule.memory, true).encode(),
        );
        final entId = await h.database.createAiMemoryEntity(
          kind: AiMemoryEntityKind.person.wire,
          name: '小林',
          aliases: const <String>['林远'],
          relation: '大学同学',
          summary: '一起准备马拉松训练的朋友',
          origin: AiMemoryOrigin.userWritten.wire,
        );
        await h.database.createAiMemory(
          kind: AiMemoryKind.preference.wire,
          content: '回答直接简洁，不要长篇大论说教',
          origin: AiMemoryOrigin.userWritten.wire,
          pinned: true,
          sources: const <AiMemorySourceInput>[],
        );
        await h.database.createAiMemory(
          kind: AiMemoryKind.event.wire,
          entityId: entId,
          content: '和林远一起完成了西湖十公里夜跑',
          origin: AiMemoryOrigin.diaryInferred.wire,
          status: AiMemoryStatus.pending.wire,
          sources: const <AiMemorySourceInput>[],
        );

        Future<void> pumpPage(Widget page) async {
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                appDatabaseProvider.overrideWithValue(h.database),
                settingsServiceProvider.overrideWith((ref) async => h.settings),
              ],
              child: MaterialApp(
                locale: locale,
                theme: ThemeData(
                  useMaterial3: true,
                  colorScheme: ColorScheme.fromSeed(
                    seedColor: Colors.teal,
                    brightness: brightness,
                  ),
                ),
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                home: page,
              ),
            ),
          );
          await h.settle();
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }

        await pumpPage(const AiMemoryPage());
        await pumpPage(const AiMemoryOptionsPage());
        await pumpPage(const AiMemoryPendingPage());
        await pumpPage(AiMemoryEntityPage(entityId: entId));
        await pumpPage(
          const AiMemoryReportPage(
            runId: 'run-test',
            stats: AiMemoryRunStats(
              added: 1,
              updated: 1,
              superseded: 0,
              pending: 1,
              skipped: 0,
              remainingDiaries: 3,
              inputTokens: 500,
              outputTokens: 120,
              items: <AiMemoryRunReportItem>[
                AiMemoryRunReportItem(
                  bucket: 'added',
                  memoryId: 'm1',
                  kind: 'event',
                  content: '和林远一起完成了西湖十公里夜跑',
                ),
              ],
            ),
          ),
        );
        await pumpPage(const AiMemoryLogsPage());

        await h.unmount();
      },
    );
  }

  test(
    'P2 #21: splitLegacyAboutMe preserves the entire tail of overlong punctuation-free text',
    () {
      final longSentence = List<String>.generate(450, (i) => '字').join();
      final parts = splitLegacyAboutMe(longSentence);
      expect(parts.length, 3);
      expect(parts.join(), longSentence);
      for (final p in parts) {
        expect(p.length, lessThanOrEqualTo(kAiMemoryMaxContentLength));
      }
    },
  );

  testWidgets(
    'P2 #11: AiMemoryPendingPage approves and rejects proposedForget on user_written memory',
    (tester) async {
      final h = await DiaryDraftsHarness.create(tester);
      final tOlder = DateTime(2026, 11, 20, 10, 0);
      final tNewer = DateTime(2026, 11, 20, 10, 5);
      final targetA = await h.database.createAiMemory(
        kind: AiMemoryKind.profile.wire,
        content: '手写记忆A',
        origin: AiMemoryOrigin.userWritten.wire,
        sources: const <AiMemorySourceInput>[],
        now: tOlder,
      );
      final propA = await h.database.createAiMemory(
        kind: AiMemoryKind.profile.wire,
        content: '手写记忆A',
        attrsJson: jsonEncode(<String, Object?>{
          'conflictMemoryId': targetA,
          'proposedForget': true,
        }),
        origin: AiMemoryOrigin.chatInferred.wire,
        status: AiMemoryStatus.pending.wire,
        sources: const <AiMemorySourceInput>[],
        now: tNewer,
      );
      final targetB = await h.database.createAiMemory(
        kind: AiMemoryKind.profile.wire,
        content: '手写记忆B',
        origin: AiMemoryOrigin.userWritten.wire,
        sources: const <AiMemorySourceInput>[],
        now: tOlder,
      );
      final propB = await h.database.createAiMemory(
        kind: AiMemoryKind.profile.wire,
        content: '手写记忆B',
        attrsJson: jsonEncode(<String, Object?>{
          'conflictMemoryId': targetB,
          'proposedForget': true,
        }),
        origin: AiMemoryOrigin.chatInferred.wire,
        status: AiMemoryStatus.pending.wire,
        sources: const <AiMemorySourceInput>[],
        now: tOlder,
      );

      await h.pump(const AiMemoryPendingPage());
      await tester.pumpAndSettle();

      // propA 的 updatedAt 更新，排在第一张：批准后原手写记忆A置 deleted、propA 被清除。
      await tester.tap(find.text(h.l10n.aiMemorySaveAction).first);
      await tester.pumpAndSettle();
      expect(
        (await h.database.getAiMemory(targetA))!.status,
        AiMemoryStatus.deleted.wire,
      );
      expect(await h.database.getAiMemory(propA), isNull);

      // 拒绝第二条删除提议：原手写记忆B保持 active、propB 被清除。
      await tester.tap(find.text(h.l10n.aiMemoryRejectAction).first);
      await tester.pumpAndSettle();
      expect(
        (await h.database.getAiMemory(targetB))!.status,
        AiMemoryStatus.active.wire,
      );
      expect(await h.database.getAiMemory(propB), isNull);
      await h.unmount();
    },
  );

  test(
    'P1 #5: seedFromReply marks conversations from private diaries as memoryOff',
    () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final zh = lookupAppLocalizations(const Locale('zh'));

      final privNb = await db.createNotebook(
        name: '私密日记本',
        visibility: NotebookVisibility.hidden,
      );
      final privDiary = await db.createDiary(
        title: '私密想法',
        contentDocJson: '',
        contentText: '私密正文',
        metadataJson: '{}',
      );
      await db.addDiariesToNotebook(privNb, <String>[privDiary]);
      await db.addAiResult(
        kind: AiResultKind.reply,
        diaryId: privDiary,
        content: '对私密日记的回应',
      );
      final reply = await (db.select(
        db.aiResults,
      )..where((t) => t.diaryId.equals(privDiary))).getSingle();

      final controller = AiChatController(database: db);
      addTearDown(controller.dispose);
      await controller.seedFromReply(zh, reply);

      expect(controller.options.memoryOff, isTrue);
      final saved = (await db.getAiConversation(controller.conversationId!))!;
      expect(AiConversationOptions.decode(saved.options).memoryOff, isTrue);
    },
  );
}
