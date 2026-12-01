import 'dart:async';

import 'package:appflowy_editor/appflowy_editor.dart' as quill;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/services/ai/ai_client.dart';
import 'package:node_diary/core/services/ai/ai_failure.dart';
import 'package:node_diary/core/services/ai/ai_http.dart';
import 'package:node_diary/core/services/ai/ai_models.dart';
import 'package:node_diary/core/services/ai/ai_provider_config.dart';
import 'package:node_diary/core/services/ai/ai_provider_store.dart';
import 'package:node_diary/core/services/ai/ai_service.dart';
import 'package:node_diary/core/services/app_service.dart';
import 'package:node_diary/core/services/http_cancel_token.dart';
import 'package:node_diary/core/services/settings_service.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/ai/pages/ai_recap_view_page.dart';
import 'package:node_diary/ui/ai/providers/ai_memory_providers.dart';
import 'package:node_diary/ui/ai/providers/ai_providers.dart';
import 'package:node_diary/ui/ai/sections/settings/ai_memory_editor_sheet.dart';
import 'package:node_diary/ui/ai/widgets/ai_activity_pill.dart';
import 'package:node_diary/ui/diaries/controllers/diary_editor_controller.dart';
import 'package:node_diary/ui/diaries/models/new_diary_draft.dart';
import 'package:node_diary/ui/diaries/pages/edit_diary_page.dart';
import 'package:node_diary/ui/diaries/pages/publish_diary_page.dart';
import 'package:node_diary/ui/diaries/widgets/diary_ai/diary_ai_prompts_strip.dart';
import 'package:node_diary/ui/diaries/widgets/diary_ai/diary_image_ai_overlay.dart';
import 'package:node_diary/ui/diaries/widgets/diary_editor/diary_editor.dart';
import 'package:node_diary/ui/diaries/widgets/diary_embedded_image.dart';
import 'package:node_diary/ui/widgets/expressive_loading_indicator.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../support/expressive_test_theme.dart';
import '../../../support/fake_ai.dart';

/// 可控挂起与取消的假 AI 客户端：每次请求把 Completer 与 cancelToken 记入列表，
/// 便于在测试中精确断言生成中标识与停止取消链路。
class _ControllableAiClient extends AiChatClient {
  _ControllableAiClient(this.pending)
    : super(
        const AiProviderConfig(
          id: 'fake',
          name: 'Fake',
          protocol: AiProtocol.openAi,
          baseUrl: 'https://fake.test/v1',
        ),
        AiHttp(),
      );

  final List<_PendingAiCall> pending;

  @override
  Stream<AiChunk> stream(
    AiRequest request, {
    HttpCancelToken? cancelToken,
  }) async* {
    final call = _PendingAiCall(request: request, cancelToken: cancelToken);
    pending.add(call);
    if (cancelToken?.isCancelled ?? false) {
      throw const AiException(AiFailureKind.cancelled);
    }
    String? text;
    if (cancelToken == null) {
      text = await call.completer.future;
    } else {
      await Future.any<Object?>(<Future<Object?>>[
        call.completer.future.then((value) => text = value),
        cancelToken.whenCancelled,
      ]);
      if (cancelToken.isCancelled) {
        throw const AiException(AiFailureKind.cancelled);
      }
    }
    yield AiChunk(
      text: text ?? '',
      usage: const AiUsage(inputTokens: 10, outputTokens: 5),
      finishReason: AiFinishReason.stop,
    );
  }

  @override
  Future<List<AiRemoteModel>> listModels({
    HttpCancelToken? cancelToken,
  }) async => const <AiRemoteModel>[AiRemoteModel(id: 'fake-model')];
}

class _PendingAiCall {
  _PendingAiCall({required this.request, required this.cancelToken});

  final AiRequest request;
  final HttpCancelToken? cancelToken;
  final Completer<String> completer = Completer<String>();
}

class _RunningConsolidationNotifier extends AiMemoryConsolidationNotifier {
  _RunningConsolidationNotifier(this._initial);

  final AiMemoryConsolidationState _initial;
  int stopCalls = 0;

  @override
  AiMemoryConsolidationState build() => _initial;

  @override
  void stop() {
    stopCalls++;
    state = const AiMemoryConsolidationState(running: false);
  }
}

void main() {
  const onePixelPng =
      'data:image/png;base64,'
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAusB9Wl6l1sAAAAASUVORK5CYII=';

  late AppDatabase database;
  late SettingsService settings;
  late AiProviderStore store;
  late List<_PendingAiCall> pending;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    database = AppDatabase.forTesting(NativeDatabase.memory());
    settings = await SettingsService.create();
    store = await AiProviderStore.create();
    pending = <_PendingAiCall>[];
    await settings.setAppFeaturesRaw('{"ai":true}');
    await settings.setAiPrefsRaw(
      '{"on":["writing","suggest","vision","prompts","reply","recap","memory"],'
      '"autoSuggest":true}',
    );
    await seedFakeAiProvider(store);
  });

  tearDown(() async {
    store.dispose();
    await database.close();
  });

  Future<void> flushAsync(WidgetTester tester, {int ticks = 4}) async {
    for (var i = 0; i < ticks; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
  }

  Future<void> pumpApp(
    WidgetTester tester,
    Widget home, {
    List<dynamic> extraOverrides = const <dynamic>[],
  }) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(database),
          settingsServiceProvider.overrideWith((ref) async => settings),
          aiProviderStoreProvider.overrideWith((ref) async => store),
          aiServiceProvider.overrideWith(
            (ref) async => AiService(
              store: store,
              clientFactory: (config, http) => _ControllableAiClient(pending),
            ),
          ),
          ...extraOverrides.cast(),
        ],
        child: MaterialApp(
          theme: expressiveTestTheme(Brightness.light),
          locale: const Locale('en'),
          localizationsDelegates: const [
            ...AppLocalizations.localizationsDelegates,
            quill.AppFlowyEditorLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: Consumer(
            builder: (BuildContext context, WidgetRef ref, _) {
              // 与真实应用首页/编辑页一致：先订阅设置、AI 存储与标签列表。
              ref.watch(settingsServiceProvider);
              ref.watch(aiProviderStoreProvider);
              ref.watch(tagListProvider);
              return home;
            },
          ),
        ),
      ),
    );
    await flushAsync(tester, ticks: 6);
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(Duration.zero);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
  }

  final l10n = lookupAppLocalizations(const Locale('en'));

  testWidgets(
    'title generation shows title spinner and top activity pill, can stop, '
    'and applies title on completion',
    (tester) async {
      final diaryId = (await tester.runAsync(
        () => database.createDiary(
          title: '',
          contentDocJson: '[{"insert":"Walked along the river today.\\n"}]',
          contentText: 'Walked along the river today.',
          metadataJson: '{}',
        ),
      ))!;

      await pumpApp(tester, EditDiaryPage(diaryId: diaryId));
      await tester.pumpAndSettle();

      // 点标题旁魔法棒发起生成。
      await tester.tap(find.byTooltip(l10n.aiSuggestTitle));
      await flushAsync(tester);
      await tester.pump(const Duration(milliseconds: 200));

      expect(pending, hasLength(1));
      expect(find.byType(AiActivityPill), findsOneWidget);
      expect(find.text(l10n.aiGeneratingTitle), findsWidgets);
      expect(
        find.descendant(
          of: find.byType(AiActivityPill),
          matching: find.byType(ExpressiveLoadingIndicator),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(TextField),
          matching: find.byType(ExpressiveLoadingIndicator),
        ),
        findsOneWidget,
      );

      // 点顶部活动胶囊的停止按钮取消请求。
      await tester.tap(
        find.descendant(
          of: find.byType(AiActivityPill),
          matching: find.byTooltip(l10n.aiPanelStop),
        ),
      );
      await flushAsync(tester);
      await tester.pumpAndSettle();

      expect(pending.single.cancelToken?.isCancelled, isTrue);
      expect(find.text(l10n.aiGeneratingTitle), findsNothing);
      expect(find.byTooltip(l10n.aiPanelStop), findsNothing);
      expect(find.byTooltip(l10n.aiSuggestTitle), findsOneWidget);

      // 再次点击并让请求完成，标题应被填入且胶囊收起。
      await tester.tap(find.byTooltip(l10n.aiSuggestTitle));
      await flushAsync(tester);
      await tester.pump(const Duration(milliseconds: 200));
      expect(pending, hasLength(2));

      pending.last.completer.complete('{"title":"By the River"}');
      await flushAsync(tester);
      await tester.pumpAndSettle();

      expect(find.text('By the River'), findsOneWidget);
      expect(find.text(l10n.aiSuggestTitleApplied), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(AiActivityPill),
          matching: find.byType(ExpressiveLoadingIndicator),
        ),
        findsNothing,
      );
      await unmount(tester);
    },
  );

  testWidgets(
    'suggest tags & mood opens loading sheet immediately and applies',
    (tester) async {
      final draftId = (await tester.runAsync(() async {
        await database.createTag(name: 'Nature', color: 0xFF336699);
        final draft = const NewDiaryDraft(
          title: 'Afternoon',
          contentDocJson: '[{"insert":"Walked in the park.\\n"}]',
          contentText: 'Walked in the park.',
        ).toSnapshot();
        return database.saveDiaryDraft(
          title: draft.title,
          contentText: draft.contentText,
          payload: draft.payload,
        );
      }))!;

      await pumpApp(
        tester,
        EditDiaryPage(
          entryMode: EditDiaryEntryMode.create,
          createDraftId: draftId,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip(l10n.diaryEditorMoreActions));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10n.aiSuggestMeta));
      await flushAsync(tester);
      await tester.pump(const Duration(milliseconds: 250));

      // 请求挂起期间，建议面板已打开并显示加载态与停止按钮。
      expect(pending, hasLength(1));
      expect(find.text(l10n.aiSuggesting), findsOneWidget);
      expect(find.text(l10n.aiPanelStop), findsOneWidget);

      pending.single.completer.complete(
        '{"title":"Park Stroll","tags":["Nature"],"mood":"😊"}',
      );
      await flushAsync(tester);
      await tester.pumpAndSettle();

      expect(find.text('Park Stroll'), findsOneWidget);
      expect(find.text('#Nature'), findsOneWidget);
      await tester.tap(find.text(l10n.commonConfirm));
      await flushAsync(tester);
      await tester.pumpAndSettle();

      expect(find.text(l10n.aiSuggestApplied), findsOneWidget);
      await unmount(tester);
    },
  );

  testWidgets(
    'image description shows overlay badge and pill, prevents duplicates via '
    'stop menu item, and inserts description with undo',
    (tester) async {
      final diaryId = (await tester.runAsync(
        () => database.createDiary(
          title: 'Photo day',
          contentDocJson:
              '[{"insert":{"image":"$onePixelPng"}},{"insert":"\\n"}]',
          contentText: '',
          metadataJson: '{}',
        ),
      ))!;

      await pumpApp(tester, EditDiaryPage(diaryId: diaryId));
      await tester.pumpAndSettle();

      // 点按正文图片打开图片菜单 → 选择“AI 描述图片”。
      await tester.tap(find.byType(DiaryEmbeddedImage));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10n.aiImageDescribe));
      await flushAsync(tester);
      await tester.pump(const Duration(milliseconds: 250));

      expect(pending, hasLength(1));
      // 图片本体与顶部活动胶囊都显示生成中状态。
      expect(find.byType(DiaryImageAiOverlay), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(AiActivityPill),
          matching: find.text(l10n.aiImageDescribing),
        ),
        findsOneWidget,
      );

      // 再次点图片打开菜单：应变为“停止描述图片”而非重复发起（此时加载动画在转，用定长 pump）。
      await tester.tap(find.byType(DiaryEmbeddedImage));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text(l10n.aiImageStopDescribing), findsOneWidget);
      expect(find.text(l10n.aiImageDescribe), findsNothing);
      await tester.tap(find.text(l10n.aiImageStopDescribing));
      await flushAsync(tester);
      await tester.pumpAndSettle();

      expect(pending.single.cancelToken?.isCancelled, isTrue);
      expect(find.byType(DiaryImageAiOverlay), findsNothing);

      // 重新描述并完成：描述文字写入图片下方，且弹出可撤销提示。
      await tester.tap(find.byType(DiaryEmbeddedImage));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10n.aiImageDescribe));
      await flushAsync(tester);
      await tester.pump(const Duration(milliseconds: 250));
      expect(pending, hasLength(2));

      pending.last.completer.complete('A sunny afternoon sky.');
      await flushAsync(tester);
      await tester.pumpAndSettle();

      expect(find.byType(DiaryImageAiOverlay), findsNothing);
      expect(find.text(l10n.aiImageDescribed), findsOneWidget);
      final editor = tester
          .widget<DiaryEditor>(find.byType(DiaryEditor))
          .controller;
      expect(editor.plainText, contains('A sunny afternoon sky.'));
      await unmount(tester);
    },
  );

  testWidgets(
    'publish auto-suggest shows progress pill then ready pill without '
    'interrupting modal sheet until user taps view',
    (tester) async {
      await tester.runAsync(
        () => database.createTag(name: 'Travel', color: 0xFF228866),
      );
      const draft = NewDiaryDraft(
        title: 'Trip',
        contentDocJson: '[{"insert":"Visited Kyoto.\\n"}]',
        contentText: 'Visited Kyoto.',
      );

      // 模拟真实流程：先在宿主页预热 AI 存储与标签列表，再推入发布页。
      await pumpApp(
        tester,
        Builder(
          builder: (BuildContext context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () {
                  unawaited(
                    Navigator.of(context).push<void>(
                      MaterialPageRoute<void>(
                        builder: (_) =>
                            const PublishDiaryPage(initialDraft: draft),
                      ),
                    ),
                  );
                },
                child: const Text('open-publish'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open-publish'));
      await flushAsync(tester, ticks: 8);
      await tester.pump(const Duration(milliseconds: 350));

      // 自动建议正在进行时顶部显示胶囊，而不是无反馈。
      expect(pending, hasLength(1));
      expect(find.text(l10n.aiSuggestingMeta), findsOneWidget);

      // 完成后不强弹建议面板，而是切换为可点的“AI 建议已就绪 · 查看”胶囊。
      pending.single.completer.complete('{"tags":["Travel"],"mood":"😊"}');
      await flushAsync(tester);
      await tester.pumpAndSettle();

      expect(find.text(l10n.aiSuggestTagsHeader), findsNothing);
      expect(find.text(l10n.aiSuggestReady), findsOneWidget);
      expect(find.text(l10n.aiSuggestView), findsOneWidget);

      // 用户主动点击“查看”才弹出建议面板。
      await tester.tap(find.text(l10n.aiSuggestView));
      await tester.pumpAndSettle();
      expect(find.text(l10n.aiSuggestTagsHeader), findsOneWidget);
      expect(find.text('#Travel'), findsOneWidget);
      await tester.tap(find.text(l10n.commonConfirm));
      await flushAsync(tester);
      await tester.pumpAndSettle();
      expect(find.text(l10n.aiSuggestReady), findsNothing);
      await unmount(tester);
    },
  );

  testWidgets(
    'recap view page displays memory consolidation progress pill and stops it',
    (tester) async {
      final recapId = (await tester.runAsync(
        () => database.addAiResult(
          kind: AiResultKind.recap,
          title: 'This Week',
          content: '## Summary\nA peaceful week.',
          scopeJson: '{"preset":"thisWeek"}',
          periodStart: DateTime(2026, 11, 1),
          periodEnd: DateTime(2026, 11, 7),
        ),
      ))!;
      final notifier = _RunningConsolidationNotifier(
        AiMemoryConsolidationState(
          running: true,
          currentChunk: 1,
          totalChunks: 3,
          startedAt: DateTime.now(),
        ),
      );

      await pumpApp(
        tester,
        AiRecapViewPage(resultId: recapId),
        extraOverrides: [
          aiMemoryConsolidationProvider.overrideWith(() => notifier),
        ],
      );
      await tester.pump(const Duration(milliseconds: 250));

      expect(find.text(l10n.aiMemoryConsolidateRunning(1, 3)), findsOneWidget);
      await tester.tap(
        find.descendant(
          of: find.byType(AiActivityPill),
          matching: find.byTooltip(l10n.aiPanelStop),
        ),
      );
      await tester.pumpAndSettle();

      expect(notifier.stopCalls, 1);
      expect(find.text(l10n.aiMemoryConsolidateRunning(1, 3)), findsNothing);
      await unmount(tester);
    },
  );

  testWidgets('prompts strip refresh shows loading state and stops cleanly', (
    tester,
  ) async {
    final title = TextEditingController();
    final content = DiaryEditorController();
    addTearDown(() {
      title.dispose();
      content.dispose();
    });
    final calls = <(HttpCancelToken, Completer<List<String>?>)>[];

    await tester.pumpWidget(
      MaterialApp(
        theme: expressiveTestTheme(Brightness.light),
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: DiaryAiPromptsStrip(
            title: title,
            content: content,
            onGenerate: (HttpCancelToken token) {
              final completer = Completer<List<String>?>();
              calls.add((token, completer));
              return completer.future;
            },
            onPick: (_) {},
          ),
        ),
      ),
    );

    await tester.tap(find.text(l10n.aiPromptsStripLabel));
    await tester.pump();
    expect(find.text(l10n.aiPromptsLoading), findsOneWidget);
    expect(find.text(l10n.aiPanelStop), findsOneWidget);

    calls.first.$2.complete(<String>['What surprised you today?']);
    await tester.pumpAndSettle();
    expect(find.text('What surprised you today?'), findsOneWidget);

    // 点“换一批”进入刷新加载态，并可停止恢复原列表。
    await tester.tap(find.text(l10n.aiPromptsRefresh));
    await tester.pump();
    expect(find.text(l10n.aiPromptsLoading), findsOneWidget);
    expect(find.byType(ExpressiveLoadingIndicator), findsOneWidget);
    expect(find.text(l10n.aiPanelStop), findsOneWidget);

    await tester.tap(find.text(l10n.aiPanelStop));
    await tester.pumpAndSettle();
    expect(calls[1].$1.isCancelled, isTrue);
    expect(find.text('What surprised you today?'), findsOneWidget);
    expect(find.byType(ExpressiveLoadingIndicator), findsNothing);
  });

  testWidgets('external memory import sheet shows status and can stop', (
    tester,
  ) async {
    await pumpApp(
      tester,
      Consumer(
        builder: (BuildContext context, WidgetRef ref, _) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () => unawaited(showAiMemoryImportSheet(context, ref)),
              child: const Text('open-import'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open-import'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'I prefer warm coffee.');
    await tester.tap(find.text(l10n.aiMemoryImportStart));
    await flushAsync(tester);
    await tester.pump(const Duration(milliseconds: 200));

    expect(pending, hasLength(1));
    expect(find.text(l10n.aiMemoryImporting), findsOneWidget);
    expect(find.text(l10n.aiPanelStop), findsOneWidget);
    expect(tester.widget<TextField>(find.byType(TextField)).enabled, isFalse);

    await tester.tap(find.text(l10n.aiPanelStop));
    await flushAsync(tester);
    await tester.pumpAndSettle();

    expect(pending.single.cancelToken?.isCancelled, isTrue);
    expect(find.text(l10n.aiMemoryImporting), findsNothing);
    expect(tester.widget<TextField>(find.byType(TextField)).enabled, isTrue);
    await unmount(tester);
  });
}
