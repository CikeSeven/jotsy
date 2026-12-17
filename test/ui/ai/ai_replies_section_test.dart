import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/services/ai/ai_failure.dart';
import 'package:node_diary/core/services/ai/ai_models.dart';
import 'package:node_diary/core/services/ai/ai_provider_store.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/ai/controllers/ai_reply_flow.dart';
import 'package:node_diary/ui/ai/models/ai_preference_parts.dart';
import 'package:node_diary/ui/ai/models/ai_preferences.dart';
import 'package:node_diary/ui/ai/providers/ai_providers.dart';
import 'package:node_diary/ui/ai/sections/ai_replies_section.dart';
import 'package:node_diary/ui/diaries/controllers/diary_preview_extras.dart';
import 'package:node_diary/ui/diaries/widgets/diary_comments/diary_comment_sheet.dart';

import '../../support/diary_drafts_harness.dart';
import '../../support/fake_ai.dart';
import '../../support/expressive_test_theme.dart';

/// 预览页的 AI 回应：选人设后流式生成、完成即保存；删除可撤销；自动回应
/// 只在服务商确认过时发送。
void main() {
  late AiProviderStore store;
  late List<AiRequest> requests;

  Future<String> seedDiary(DiaryDraftsHarness h) async =>
      (await h.tester.runAsync(
        () => h.database.createDiary(
          title: '海边',
          contentDocJson: '[{"insert":"今天去了海边\\n"}]',
          contentText: '今天去了海边',
          metadataJson: '{}',
        ),
      ))!;

  Future<DiaryDraftsHarness> setUpHarness(WidgetTester tester) async {
    final h = await DiaryDraftsHarness.create(tester);
    store = (await tester.runAsync(AiProviderStore.create))!;
    addTearDown(store.dispose);
    requests = <AiRequest>[];
    await h.settings.setAppFeaturesRaw('{"ai":true}');
    return h;
  }

  List<Override> overrides() => [
    aiProviderStoreProvider.overrideWith((ref) async => store),
    aiServiceProvider.overrideWith(
      (ref) async =>
          fakeAiService(store, reply: (_) => '听起来是很放松的一天。', requests: requests),
    ),
  ];

  testWidgets('asking for a reflection streams and saves it', (tester) async {
    final h = await setUpHarness(tester);
    await tester.runAsync(() => seedFakeAiProvider(store));
    final diaryId = await seedDiary(h);
    await h.pump(
      Scaffold(
        body: SingleChildScrollView(
          child: AiRepliesSection(diaryId: diaryId, textColor: Colors.black87),
        ),
      ),
      overrides: overrides(),
    );
    final l10n = h.l10n;
    await tester.tap(find.text(l10n.aiReplyAsk));
    await h.settle();
    await tester.pumpAndSettle();
    // 人设面板：选“知心朋友”。
    await tester.tap(find.text(l10n.aiPersonaFriendName));
    await h.settle();
    await h.settle();

    expect(requests, hasLength(1));
    expect(requests.single.system, contains(l10n.aiPersonaFriendPrompt));
    expect(find.text('听起来是很放松的一天。'), findsOneWidget);
    expect(find.text(l10n.aiRepliesHeading(1)), findsOneWidget);
    final rows = await tester.runAsync(
      () => h.database.watchAiRepliesForDiary(diaryId).first,
    );
    expect(rows!.single.content, '听起来是很放松的一天。');
    await h.unmount();
  });

  testWidgets('deleting a reflection can be undone', (tester) async {
    final h = await setUpHarness(tester);
    await tester.runAsync(() => seedFakeAiProvider(store));
    final diaryId = await seedDiary(h);
    await tester.runAsync(
      () => h.database.addAiResult(
        kind: AiResultKind.reply,
        diaryId: diaryId,
        content: '一条回应',
        metaJson: '{"personaName":"倾听者","personaEmoji":"🫶"}',
      ),
    );
    await h.pump(
      Scaffold(
        body: SingleChildScrollView(
          child: AiRepliesSection(diaryId: diaryId, textColor: Colors.black87),
        ),
      ),
      overrides: overrides(),
    );
    expect(find.text('一条回应'), findsOneWidget);
    expect(find.text('倾听者'), findsOneWidget);

    // 回应从数据流读进来后回应区随高度展开，先等展开动画结束再点。
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('倾听者'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(h.l10n.commonDelete));
    await h.settle();
    expect(find.text('一条回应'), findsNothing);
    await tester.pumpAndSettle();
    await tester.tap(find.text(h.l10n.commonUndo));
    await h.settle();
    await h.settle();
    await tester.pumpAndSettle();
    expect(find.text('一条回应'), findsOneWidget);
    await h.unmount();
  });

  testWidgets('auto reflection waits for a confirmed provider', (tester) async {
    final h = await setUpHarness(tester);
    await tester.runAsync(() => store.saveProvider(fakeAiProvider));
    await h.settings.setAiPrefsRaw('{"autoReply":true}');
    final diaryId = await seedDiary(h);
    late WidgetRef capturedRef;
    await h.pump(
      Consumer(
        builder: (context, ref, _) {
          capturedRef = ref;
          return const SizedBox();
        },
      ),
      overrides: overrides(),
    );
    final l10n = lookupAppLocalizations(const Locale('zh'));
    await tester.runAsync(
      () => startAutoAiReply(
        capturedRef,
        diaryId: diaryId,
        locale: const Locale('zh'),
        l10n: l10n,
      ),
    );
    expect(requests, isEmpty);

    await tester.runAsync(() => store.acknowledgeHost(fakeAiProvider.host));
    await h.settle();
    await tester.runAsync(
      () => startAutoAiReply(
        capturedRef,
        diaryId: diaryId,
        locale: const Locale('zh'),
        l10n: l10n,
      ),
    );
    await h.settle();
    expect(requests, hasLength(1));
    await h.unmount();
  });

  for (final brightness in Brightness.values) {
    testWidgets(
      'saving a long reflection requires editing and confirmation in $brightness',
      (tester) async {
        final h = await setUpHarness(tester);
        await h.settings.setAppFeaturesRaw('{"ai":true,"comments":true}');
        await tester.runAsync(() => seedFakeAiProvider(store));
        final diaryId = await seedDiary(h);
        final long = '${'字' * (kDiaryCommentMaxLength + 20)}重要结尾';
        await tester.runAsync(
          () => h.database.addAiResult(
            kind: AiResultKind.reply,
            diaryId: diaryId,
            content: long,
            metaJson: '{"personaName":"倾听者","personaEmoji":"🫶"}',
          ),
        );
        await h.pump(
          Theme(
            data: expressiveTestTheme(brightness),
            child: Scaffold(
              body: SingleChildScrollView(
                child: AiRepliesSection(
                  diaryId: diaryId,
                  textColor: expressiveTestTheme(
                    brightness,
                  ).colorScheme.onSurface,
                ),
              ),
            ),
          ),
          overrides: overrides(),
        );
        await tester.pumpAndSettle();

        Future<void> openSheet() async {
          await tester.tap(find.byTooltip('倾听者'));
          await tester.pumpAndSettle();
          await tester.tap(find.text(h.l10n.aiReplySaveAsComment));
          await h.settle();
          await tester.pumpAndSettle();
        }

        await openSheet();
        expect(find.byType(DiaryCommentSheet), findsOneWidget);
        expect(
          tester.widget<TextField>(find.byType(TextField)).controller!.text,
          long,
        );
        expect(
          tester
              .widget<FilledButton>(
                find.widgetWithText(FilledButton, h.l10n.commonSave),
              )
              .onPressed,
          isNull,
        );
        expect(
          await tester.runAsync(
            () => h.database.watchDiaryComments(diaryId).first,
          ),
          isEmpty,
        );
        await tester.tap(find.text(h.l10n.commonCancel));
        await h.settle();
        await tester.pumpAndSettle();
        expect(
          await tester.runAsync(
            () => h.database.watchDiaryComments(diaryId).first,
          ),
          isEmpty,
        );

        await openSheet();
        const edited = '用户选择保留的重要结尾';
        await tester.enterText(find.byType(TextField), edited);
        await tester.pump();
        await tester.tap(find.text(h.l10n.commonSave));
        await h.settle();
        final comments = (await tester.runAsync(
          () => h.database.watchDiaryComments(diaryId).first,
        ))!;
        expect(comments.single.content, edited);
        await h.unmount();
      },
    );
  }

  for (final brightness in Brightness.values) {
    testWidgets(
      'read-only mode shows synced reflections without provider, hides ask/regenerate, and still supports undo delete in $brightness',
      (tester) async {
        final h = await setUpHarness(tester);
        // AI 总开关开启，但不配置服务商（模拟接收同步数据的另一台设备）。
        final diaryId = await seedDiary(h);
        await tester.runAsync(
          () => h.database.addAiResult(
            kind: AiResultKind.reply,
            diaryId: diaryId,
            content: '另一台设备同步来的读后回应',
            metaJson: '{"personaName":"倾听者","personaEmoji":"🫶"}',
          ),
        );
        await h.pump(
          Theme(
            data: expressiveTestTheme(brightness),
            child: Scaffold(
              body: SingleChildScrollView(
                child: AiRepliesSection(
                  diaryId: diaryId,
                  textColor: expressiveTestTheme(
                    brightness,
                  ).colorScheme.onSurface,
                  topSpacing: 28,
                ),
              ),
            ),
          ),
          overrides: overrides(),
        );
        await tester.pumpAndSettle();

        // 已保存的回应照常展示，但“让 AI 回应…”入口隐藏。
        expect(find.text('另一台设备同步来的读后回应'), findsOneWidget);
        expect(find.text(h.l10n.aiRepliesHeading(1)), findsOneWidget);
        expect(find.text(h.l10n.aiReplyAsk), findsNothing);

        // 打开菜单：保留复制与删除，隐藏“重新生成”。
        await tester.tap(find.byTooltip('倾听者'));
        await tester.pumpAndSettle();
        expect(find.text(h.l10n.aiPanelCopy), findsOneWidget);
        expect(find.text(h.l10n.aiReplyRegenerate), findsNothing);
        expect(find.text(h.l10n.commonDelete), findsOneWidget);

        // 删除最后一条回应：区块收缩至零高度，且撤销提示条仍可靠弹出并恢复。
        await tester.tap(find.text(h.l10n.commonDelete));
        await h.settle();
        await tester.pumpAndSettle();
        expect(find.text('另一台设备同步来的读后回应'), findsNothing);
        expect(tester.getSize(find.byType(AiRepliesSection)).height, 0);
        expect(find.text(h.l10n.commonUndo), findsOneWidget);

        await tester.tap(find.text(h.l10n.commonUndo));
        await h.settle();
        await tester.pumpAndSettle();
        expect(find.text('另一台设备同步来的读后回应'), findsOneWidget);
        await h.unmount();
      },
    );
  }

  testWidgets(
    'read-only mode collapses to zero height when diary has no reflections, and DiaryPreviewExtras gates by AI switch and privacy',
    (tester) async {
      final h = await setUpHarness(tester);
      final diaryId = await seedDiary(h);
      final diary = (await tester.runAsync(
        () => h.database.getDiaryWithTagsByDiaryId(diaryId),
      ))!.diary;

      String? repliesFor;
      bool? canAsk;
      await h.pump(
        Scaffold(
          body: Consumer(
            builder: (context, ref, _) {
              repliesFor = DiaryPreviewExtras.aiRepliesFor(ref, diary);
              canAsk = DiaryPreviewExtras.aiReplyAvailable(ref, diary);
              return AiRepliesSection(
                diaryId: diaryId,
                textColor: Colors.black87,
                topSpacing: 28,
              );
            },
          ),
        ),
        overrides: overrides(),
      );
      await tester.pumpAndSettle();

      // AI 总开关开启但未配服务商：允许挂载回应区以只读显示，但不可生成；无回应时不占位。
      expect(repliesFor, diaryId);
      expect(canAsk, isFalse);
      expect(find.text(h.l10n.aiReplyAsk), findsNothing);
      expect(tester.getSize(find.byType(AiRepliesSection)).height, 0);

      // 关闭 AI 功能总开关后，连挂载资格也为 null。
      await h.settings.setAppFeaturesRaw('{"ai":false}');
      await h.settle();
      await tester.pumpAndSettle();
      expect(repliesFor, isNull);
      expect(canAsk, isFalse);

      // 重新开启 AI 总开关，将日记归入私密日记本且未允许私密日记使用 AI 时同样为 null。
      await h.settings.setAppFeaturesRaw('{"ai":true}');
      final privateBook = (await tester.runAsync(
        () => h.database.createNotebook(
          name: '私密',
          visibility: NotebookVisibility.hidden,
        ),
      ))!;
      await tester.runAsync(
        () => h.database.addDiariesToNotebook(privateBook, <String>[diaryId]),
      );
      await h.settle();
      await tester.pumpAndSettle();
      expect(repliesFor, isNull);
      expect(canAsk, isFalse);

      // 允许对私密日记使用 AI 后，私密日记也恢复只读挂载资格。
      await h.settings.setAiPrefsRaw('{"privacy":{"allowPrivate":true}}');
      await h.settle();
      await tester.pumpAndSettle();
      expect(repliesFor, diaryId);
      expect(canAsk, isFalse);

      await h.unmount();
    },
  );

  testWidgets(
    'disabling reply module hides job retry buttons and blocks requestAiReply',
    (tester) async {
      final h = await setUpHarness(tester);
      await tester.runAsync(() => seedFakeAiProvider(store));
      final diaryId = await seedDiary(h);
      var shouldFail = true;
      late BuildContext capturedContext;
      late WidgetRef capturedRef;
      final failingOverrides = <Override>[
        aiProviderStoreProvider.overrideWith((ref) async => store),
        aiServiceProvider.overrideWith(
          (ref) async => fakeAiService(
            store,
            reply: (_) {
              if (shouldFail) {
                throw const AiException(
                  AiFailureKind.badRequest,
                  detail: 'bad request',
                );
              }
              return '成功回应';
            },
            requests: requests,
          ),
        ),
      ];

      await h.pump(
        Scaffold(
          body: Consumer(
            builder: (context, ref, _) {
              capturedContext = context;
              capturedRef = ref;
              return SingleChildScrollView(
                child: AiRepliesSection(
                  diaryId: diaryId,
                  textColor: Colors.black87,
                ),
              );
            },
          ),
        ),
        overrides: failingOverrides,
      );
      await tester.pumpAndSettle();

      // 触发一次请求并使其失败，留下失败的任务卡片。
      await tester.tap(find.text(h.l10n.aiReplyAsk));
      await h.settle();
      await tester.pumpAndSettle();
      await tester.tap(find.text(h.l10n.aiPersonaFriendName));
      await h.settle();
      await tester.pumpAndSettle();
      expect(requests, hasLength(1));
      expect(find.text(h.l10n.commonRetry), findsOneWidget);

      // 关闭读后回应模块后：失败卡不再显示“重试”，直接调 requestAiReply 也不会重发。
      shouldFail = false;
      await saveAiPreferences(
        h.settings,
        const AiPreferences(disabledModules: <AiModule>{AiModule.reply}),
      );
      await h.settle();
      await tester.pumpAndSettle();
      expect(find.text(h.l10n.commonRetry), findsNothing);
      expect(find.text(h.l10n.aiReplyDismiss), findsOneWidget);

      await requestAiReply(capturedContext, capturedRef, diaryId: diaryId);
      await h.settle();
      expect(requests, hasLength(1));

      // 同样验证已停止的任务卡在模块关闭时隐藏重试按钮。
      final job = capturedRef.read(aiReplyJobsProvider)[diaryId]!;
      job.run.stop();
      await tester.pumpAndSettle();
      expect(find.text(h.l10n.aiReplyStopped), findsNothing);

      await h.unmount();
    },
  );
}
