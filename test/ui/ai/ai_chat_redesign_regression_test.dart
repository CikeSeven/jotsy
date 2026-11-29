import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/app/theme/expressive_motion.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/services/ai/ai_failure.dart';
import 'package:node_diary/core/services/ai/ai_provider_store.dart';
import 'package:node_diary/core/services/app_service.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/ai/controllers/ai_chat_flows.dart';
import 'package:node_diary/ui/ai/pages/ai_chat_page.dart';
import 'package:node_diary/ui/ai/providers/ai_providers.dart';
import 'package:node_diary/ui/ai/providers/ai_records_providers.dart';
import 'package:node_diary/ui/ai/sections/ai_chat_message_view.dart';
import 'package:node_diary/ui/ai/sections/chat/ai_chat_error_card.dart';
import 'package:node_diary/ui/ai/sections/chat/ai_citation_preview_card.dart';
import 'package:node_diary/ui/ai/viewmodels/ai_task_prompts.dart';
import 'package:node_diary/ui/ai/widgets/ai_chat_scroll_controller.dart';
import 'package:node_diary/ui/ai/widgets/ai_chat_viewport.dart';
import 'package:node_diary/ui/ai/widgets/ai_stream_reveal.dart';

import '../../support/diary_drafts_harness.dart';
import '../../support/fake_ai.dart';

/// 针对 PR #423 评审中发现的阻断、高/中优先级缺陷补充的回归测试：
/// 1. 向上分页加载更早历史时，历史用户消息 animateIn 为 false 且滚出再进不重播；
/// 2. 单篇私密日记引用点按预览不误报已删除、隐藏摘录但保留打开入口；
/// 3. AiChatErrorCard 在 360dp 窄屏 + 俄语/英语 + 大字号下同时展示重试/设置/详情无溢出；
/// 4. AiRevealedMarkdown 跨帧 [D1, D2]、未闭合 `[` 上限兜底与停顿慢呼吸周期重启；
/// 5. TopAlignedReverseViewport 历史阅读期间流式增长的 freezeAnchor 位置稳定与减量夹逼；
/// 6. aiMessagesWindowProvider 扩窗与切对话后旧订阅自动销毁释放；
/// 7. 固定日记选择器排除未解封时间胶囊与 AI 隐私排除日记本。
void main() {
  late AiProviderStore store;

  Future<DiaryDraftsHarness> setUpHarness(WidgetTester tester) async {
    final h = await DiaryDraftsHarness.create(tester);
    tester.view.physicalSize = const Size(600, 1400);
    store = (await tester.runAsync(AiProviderStore.create))!;
    addTearDown(store.dispose);
    await h.settings.setAppFeaturesRaw('{"ai":true,"notebooks":true}');
    await h.settings.setAiPrefsRaw('{"agent":{"enabled":false}}');
    await tester.runAsync(() async {
      await seedFakeAiProvider(store);
      await store.acknowledgeHost(fakeAiProvider.host);
    });
    return h;
  }

  List<Override> overrides() => [
    aiProviderStoreProvider.overrideWith((ref) async => store),
    aiServiceProvider.overrideWith(
      (ref) async => fakeAiService(store, reply: (_) => '好的。'),
    ),
  ];

  Future<void> settleMany(DiaryDraftsHarness h, [int rounds = 4]) async {
    for (var i = 0; i < rounds; i++) {
      await h.settle();
    }
  }

  ScrollPosition scrollPosition(WidgetTester tester) => tester
      .state<ScrollableState>(
        find
            .descendant(
              of: find.byType(AiChatScrollView),
              matching: find.byType(Scrollable),
            )
            .first,
      )
      .position;

  testWidgets(
    'paginated older user messages keep animateIn false and never replay on revisit',
    (tester) async {
      final h = await setUpHarness(tester);
      final cid = (await tester.runAsync(() async {
        final db = h.database;
        final id = await db.createAiConversation(title: '历史分页无动画');
        final base = DateTime(2026, 11, 1, 9, 0);
        for (var i = 0; i < 120; i++) {
          await db.addAiMessage(
            conversationId: id,
            role: i.isEven ? AiMessageRole.user : AiMessageRole.assistant,
            content: '历史消息 #$i',
            now: base.add(Duration(minutes: i)),
          );
        }
        return id;
      }))!;

      await h.pump(AiChatPage(conversationId: cid), overrides: overrides());
      await settleMany(h);

      // 初始窗口内所有已存在用户消息均不播发送入场动画。
      for (final view in tester.widgetList<AiChatMessageView>(
        find.byType(AiChatMessageView),
      )) {
        expect(view.animateIn, isFalse);
      }

      // 向上滚到顶部触发分页加载更早 60 条历史。
      final pos = scrollPosition(tester);
      pos.jumpTo(pos.maxScrollExtent - 50);
      await settleMany(h, 5);
      await tester.pump(const Duration(milliseconds: 200));

      final afterPos = scrollPosition(tester);
      afterPos.jumpTo(afterPos.maxScrollExtent);
      await settleMany(h);
      expect(find.text('历史消息 #0'), findsOneWidget);

      // 分页补进来的更早用户消息 animateIn 必须仍为 false。
      for (final view in tester.widgetList<AiChatMessageView>(
        find.byType(AiChatMessageView),
      )) {
        expect(view.animateIn, isFalse);
      }

      // 滚回底部再滚回顶部（因关闭 keepAlive 会重建），仍不重播动画。
      afterPos.jumpTo(0);
      await settleMany(h);
      afterPos.jumpTo(afterPos.maxScrollExtent);
      await settleMany(h);
      expect(find.text('历史消息 #0'), findsOneWidget);
      for (final view in tester.widgetList<AiChatMessageView>(
        find.byType(AiChatMessageView),
      )) {
        expect(view.animateIn, isFalse);
      }
      await h.unmount();
    },
  );

  testWidgets(
    'private diary citation shows private placeholder without missing error and keeps open button',
    (tester) async {
      final h = await setUpHarness(tester);
      final cid = (await tester.runAsync(() async {
        final db = h.database;
        final secretNb = await db.createNotebook(
          name: '私密手记',
          visibility: NotebookVisibility.locked,
        );
        final privateDiaryId = await db.createDiary(
          title: '不能外泄的秘密标题',
          contentDocJson: '',
          contentText: '绝不能在预览卡里露出的私密正文内容',
          metadataJson: '{}',
          notebookIds: [secretNb],
        );
        final id = await db.createAiConversation(title: '私密日记对话');
        await db.addAiMessage(
          conversationId: id,
          role: AiMessageRole.user,
          content: '帮我回顾这篇日记',
        );
        await db.addAiMessage(
          conversationId: id,
          role: AiMessageRole.assistant,
          content: '你在里面记录了这段心情 [D1]。',
          citationsJson: AiCitation.encodeList([
            AiCitation(
              ref: 'D1',
              diaryId: privateDiaryId,
              date: DateTime(2026, 11, 20),
              title: '不能外泄的秘密标题',
            ),
          ]),
          metaJson: jsonEncode({'contextEntries': 1, 'model': 'Fake'}),
        );
        return id;
      }))!;

      await h.pump(AiChatPage(conversationId: cid), overrides: overrides());
      await settleMany(h);

      // 底部引用卡不露出私密标题，点击后展开内联预览卡。
      expect(find.text('不能外泄的秘密标题'), findsNothing);
      await tester.tap(find.text(h.l10n.diaryLinkCardPrivate).first);
      await settleMany(h);
      await tester.pump(const Duration(milliseconds: 350));

      expect(find.byType(AiCitationPreviewCard), findsOneWidget);
      // 不误报已删除，不泄露私密正文，隐藏复制引文，但保留“打开日记”按钮。
      expect(find.text(h.l10n.aiChatCitationMissing), findsNothing);
      expect(find.textContaining('绝不能在预览卡里露出'), findsNothing);
      expect(find.text(h.l10n.aiChatCitationCopyQuote), findsNothing);
      expect(find.text(h.l10n.todoOpenDiary), findsOneWidget);
      await h.unmount();
    },
  );

  testWidgets(
    'AiChatErrorCard wraps cleanly on 360dp narrow width in Russian and English with large text scale',
    (tester) async {
      final errors = <FlutterErrorDetails>[];
      final previousOnError = FlutterError.onError;
      FlutterError.onError = (details) => errors.add(details);
      addTearDown(() => FlutterError.onError = previousOnError);

      const error = AiException(
        AiFailureKind.unauthorized,
        statusCode: 401,
        providerMessage: 'Invalid API key',
      );

      for (final locale in const [Locale('ru'), Locale('en')]) {
        await tester.pumpWidget(
          MaterialApp(
            locale: locale,
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(360, 800),
                textScaler: TextScaler.linear(1.25),
              ),
              child: Scaffold(
                body: Center(
                  child: SizedBox(
                    width: 328,
                    child: AiChatErrorCard(error: error, onRetry: () {}),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final ctx = tester.element(find.byType(AiChatErrorCard));
        final l10n = ctx.l10n;
        expect(find.text(l10n.commonRetry), findsOneWidget);
        expect(find.text(l10n.aiErrorOpenSettings), findsOneWidget);
        expect(find.text(l10n.aiErrorDetails), findsOneWidget);
      }

      expect(errors, isEmpty);
    },
  );

  testWidgets(
    'AiRevealedMarkdown handles cross-frame citations, unclosed bracket cap, and stall slow-breathing restart',
    (tester) async {
      var text = '前面有 [D1, ';
      final tapped = <String>[];
      late StateSetter setHostState;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) {
                setHostState = setState;
                return AiRevealedMarkdown(
                  text: text,
                  live: true,
                  showCaret: true,
                  onCitation: tapped.add,
                );
              },
            ),
          ),
        ),
      );
      Future<void> pumpRevealFrames([int count = 30]) async {
        for (var i = 0; i < count; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }
      }

      await pumpRevealFrames(10);

      // 跨帧补齐 `D2]`，确保 `[D1, D2]` 被正确拆成两个独立引用编号。
      setHostState(() => text = '前面有 [D1, D2]，随后出现未闭合 [');
      await pumpRevealFrames(20);
      expect(find.text('1'), findsOneWidget);
      expect(find.text('2'), findsOneWidget);

      // 未闭合 `[` 之后继续输出超过 64 字且跨行，再接 `[D3]` 仍能正常规范化。
      final longTail = 'a' * 80;
      setHostState(() => text = '$text$longTail\n以及后面的 [D3]');
      await pumpRevealFrames(40);
      expect(find.text('3'), findsOneWidget);

      // 刚过 2 秒无新字，此时已自动进入慢呼吸；再追加新字应切回 1s 正常闪烁，
      // 随后再次停顿超过 aiStallPause（1500ms）切回 1800ms 慢呼吸并验证真实步进速率。
      AnimationController caretController() {
        final fade = tester.widget<FadeTransition>(
          find.descendant(
            of: find.byType(AiRevealedMarkdown),
            matching: find.byType(FadeTransition),
          ),
        );
        final curved =
            (fade.opacity as AnimationWithParentMixin<double>).parent;
        return (curved as CurvedAnimation).parent as AnimationController;
      }

      expect(caretController().duration, ExpressiveMotion.aiCaretSlowLoop);
      setHostState(() => text = '$text。');
      await tester.pump();
      expect(caretController().duration, ExpressiveMotion.aiCaretLoop);

      await tester.pump(
        ExpressiveMotion.aiStallPause + const Duration(milliseconds: 100),
      );
      final ctrl = caretController();
      expect(ctrl.duration, ExpressiveMotion.aiCaretSlowLoop);
      final startVal = ctrl.value;
      // 推进 300ms：1800ms 周期下变化量约 0.167，绝不会达到旧 1000ms 周期的 0.30。
      await tester.pump(const Duration(milliseconds: 300));
      final delta = (ctrl.value - startVal).abs();
      expect(delta, greaterThan(0.10));
      expect(delta, lessThan(0.24));
    },
  );

  testWidgets(
    'TopAlignedReverseViewport freezeAnchor keeps history position stable while live sliver grows and clamps shrink to zero',
    (tester) async {
      final controller = AiChatScrollController(reverse: true);
      addTearDown(controller.dispose);
      var liveHeight = 100.0;
      var freeze = true;
      late StateSetter setHostState;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) {
                setHostState = setState;
                return SizedBox(
                  height: 600,
                  child: AiChatScrollView(
                    controller: controller,
                    freezeAnchorSliverIndex: 1,
                    freezeAnchorToken: 'live-1',
                    freezeAnchor: freeze,
                    slivers: <Widget>[
                      const SliverToBoxAdapter(child: SizedBox(height: 20)),
                      SliverToBoxAdapter(
                        child: SizedBox(
                          height: liveHeight,
                          child: const Text('live'),
                        ),
                      ),
                      SliverList(
                        delegate: SliverChildBuilderDelegate(
                          (_, i) =>
                              SizedBox(height: 80, child: Text('hist-$i')),
                          childCount: 30,
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      );

      // 向上滚离底部 300dp，记下某条可见历史消息的屏幕纵坐标。
      controller.jumpTo(300);
      await tester.pump();
      final target = find.text('hist-5');
      expect(target, findsOneWidget);
      final topBefore = tester.getRect(target).top;

      // 底部进行中 sliver 增高 160dp：历史消息应纹丝不动，pixels 自动补偿 +160。
      setHostState(() => liveHeight = 260);
      await tester.pump();
      expect(controller.position.pixels, closeTo(460, 1.0));
      expect(tester.getRect(target).top, closeTo(topBefore, 1.0));

      // 滚动到距底 40dp，然后让 live sliver 骤减 200dp：偏移应干净夹逼到 0 而非残留 40dp。
      controller.jumpTo(40);
      await tester.pump();
      setHostState(() => liveHeight = 60);
      await tester.pump();
      expect(controller.position.pixels, closeTo(0, 0.5));
    },
  );

  test(
    'aiMessagesWindowProvider autoDisposes old window and conversation streams on pagination and switch',
    () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final c1 = await db.createAiConversation(title: 'C1');
      final c2 = await db.createAiConversation(title: 'C2');
      await db.addAiMessage(
        conversationId: c1,
        role: AiMessageRole.user,
        content: 'hello 1',
      );
      await db.addAiMessage(
        conversationId: c2,
        role: AiMessageRole.user,
        content: 'hello 2',
      );

      final container = ProviderContainer(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
      );
      addTearDown(container.dispose);

      final q1 = (conversationId: c1, limit: 60);
      final q2 = (conversationId: c1, limit: 140);
      final q3 = (conversationId: c2, limit: 60);

      final sub1 = container.listen(aiMessagesWindowProvider(q1), (_, _) {});
      await container.read(aiMessagesWindowProvider(q1).future);
      expect(container.exists(aiMessagesWindowProvider(q1)), isTrue);

      // 扩窗到 140 并关闭旧窗口订阅后，旧 (c1, 60) provider 应立即自动释放。
      final sub2 = container.listen(aiMessagesWindowProvider(q2), (_, _) {});
      sub1.close();
      await container.read(aiMessagesWindowProvider(q2).future);
      await Future<void>.delayed(Duration.zero);
      expect(container.exists(aiMessagesWindowProvider(q1)), isFalse);
      expect(container.exists(aiMessagesWindowProvider(q2)), isTrue);

      // 切换到 c2 并关闭 c1 订阅后，c1 窗口也应自动释放。
      final sub3 = container.listen(aiMessagesWindowProvider(q3), (_, _) {});
      sub2.close();
      await container.read(aiMessagesWindowProvider(q3).future);
      await Future<void>.delayed(Duration.zero);
      expect(container.exists(aiMessagesWindowProvider(q2)), isFalse);
      expect(container.exists(aiMessagesWindowProvider(q3)), isTrue);
      sub3.close();
    },
  );

  testWidgets(
    'pickAiChatDiary excludes sealed time capsules and AI-privacy excluded notebooks',
    (tester) async {
      final h = await setUpHarness(tester);
      await tester.runAsync(() async {
        final db = h.database;
        final excludedNb = await db.createNotebook(name: '不给AI看的本子');
        await h.settings.setAiPrefsRaw(
          jsonEncode({
            'agent': {'enabled': false},
            'privacy': {
              'excludedNotebooks': [excludedNb],
            },
          }),
        );
        await db.createDiary(
          title: '可见普通日记',
          contentDocJson: '',
          contentText: '今天天气不错',
          metadataJson: '{}',
        );
        await db.createDiary(
          title: '未解封时间胶囊',
          contentDocJson: '',
          contentText: '给明年的自己',
          metadataJson: '{}',
          capsuleLockedAt: DateTime(2026, 1, 1),
          capsuleUnlockAt: DateTime.now().add(const Duration(days: 30)),
        );
        await db.createDiary(
          title: '被排除本子里的日记',
          contentDocJson: '',
          contentText: '隐私排除内容',
          metadataJson: '{}',
          notebookIds: [excludedNb],
        );
      });

      late BuildContext hostContext;
      await h.pump(
        Builder(
          builder: (context) {
            hostContext = context;
            return const SizedBox.shrink();
          },
        ),
        overrides: overrides(),
      );
      await settleMany(h);

      final future = pickAiChatDiary(hostContext);
      await settleMany(h);
      await tester.pump(const Duration(milliseconds: 250));

      expect(find.text('可见普通日记'), findsOneWidget);
      expect(find.text('未解封时间胶囊'), findsNothing);
      expect(find.text('被排除本子里的日记'), findsNothing);

      await tester.tap(find.text('可见普通日记'));
      await settleMany(h);
      final picked = await future;
      expect(picked?.diaryTitle, '可见普通日记');
      await h.unmount();
    },
  );
}
