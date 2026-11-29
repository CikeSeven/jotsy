import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/services/ai/ai_failure.dart';
import 'package:node_diary/core/services/ai/ai_models.dart';
import 'package:node_diary/core/services/ai/ai_provider_config.dart';
import 'package:node_diary/core/services/ai/ai_provider_store.dart';
import 'package:node_diary/ui/ai/pages/ai_chat_page.dart';
import 'package:node_diary/ui/ai/providers/ai_providers.dart';
import 'package:node_diary/ui/ai/sections/ai_chat_message_view.dart';
import 'package:node_diary/ui/ai/sections/chat/ai_chat_error_card.dart';
import 'package:node_diary/ui/ai/sections/chat/ai_citation_preview_card.dart';
import 'package:node_diary/ui/ai/viewmodels/ai_labels.dart';
import 'package:node_diary/ui/ai/viewmodels/ai_parsed_message.dart';
import 'package:node_diary/ui/ai/viewmodels/ai_task_prompts.dart';
import 'package:node_diary/ui/ai/widgets/ai_chat_scroll_controller.dart';
import 'package:node_diary/ui/ai/widgets/ai_chat_viewport.dart';

import '../../support/diary_drafts_harness.dart';
import '../../support/fake_ai.dart';

/// 重设计后的 AI 对话页性能与核心交互验证：
/// - 500 条超长对话尾部分页 + O(viewport) 首次构建与解析；
/// - 向上滚动自动分页无跳动、重入视口 LRU 缓存命中不重复解析；
/// - 输入框打字严格隔离，不触发历史消息重建；
/// - 短对话顶部自然排起且命中测试准确，长对话底部锚定；
/// - 欢迎页“换一批”、级联“＋ → 对话范围”、内联引用预览卡、暗色错误恢复卡与
///   数据库尾窗 / 摘要查询。
void main() {
  late AiProviderStore store;

  Future<DiaryDraftsHarness> setUpHarness(
    WidgetTester tester, {
    ThemeMode themeMode = ThemeMode.light,
  }) async {
    final h = await DiaryDraftsHarness.create(tester);
    tester.view.physicalSize = const Size(600, 1400);
    store = (await tester.runAsync(AiProviderStore.create))!;
    addTearDown(store.dispose);
    await h.settings.setAppFeaturesRaw('{"ai":true}');
    await h.settings.setAiPrefsRaw('{"agent":{"enabled":false}}');
    if (themeMode == ThemeMode.dark) {
      await h.settings.setThemeMode(ThemeMode.dark);
    }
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

  group('database tail window and snippets', () {
    testWidgets('watchAiMessagesTail returns newest-first window with hasMore '
        'and snippets query skips empty rows', (tester) async {
      final h = await setUpHarness(tester);
      final (c1, c2) = (await tester.runAsync(() async {
        final db = h.database;
        final id1 = await db.createAiConversation(title: '长对话');
        final base = DateTime(2026, 11, 1, 8, 0);
        for (var i = 0; i < 85; i++) {
          await db.addAiMessage(
            conversationId: id1,
            role: i.isEven ? AiMessageRole.user : AiMessageRole.assistant,
            content: '消息内容 #$i',
            now: base.add(Duration(minutes: i)),
          );
        }
        final id2 = await db.createAiConversation(title: '带空消息');
        await db.addAiMessage(
          conversationId: id2,
          role: AiMessageRole.user,
          content: '最新有效正文',
          now: base.add(const Duration(minutes: 1)),
        );
        await db.addAiMessage(
          conversationId: id2,
          role: AiMessageRole.assistant,
          content: '   ',
          now: base.add(const Duration(minutes: 2)),
        );
        return (id1, id2);
      }))!;

      final firstPage = (await tester.runAsync(
        () => h.database.watchAiMessagesTail(c1, limit: 30).first,
      ))!;
      expect(firstPage.hasMore, isTrue);
      expect(firstPage.messages, hasLength(30));
      expect(firstPage.messages.first.content, '消息内容 #84');
      expect(firstPage.messages.last.content, '消息内容 #55');

      final fullPage = (await tester.runAsync(
        () => h.database.watchAiMessagesTail(c1, limit: 100).first,
      ))!;
      expect(fullPage.hasMore, isFalse);
      expect(fullPage.messages, hasLength(85));

      final snippets = (await tester.runAsync(
        () => h.database.watchAiConversationSnippets().first,
      ))!;
      expect(snippets[c1], '消息内容 #84');
      expect(snippets[c2], '最新有效正文');
      await h.unmount();
    });
  });

  group('super-long list performance and isolation', () {
    testWidgets('500-message chat opens O(1) at latest, parses only viewport '
        'items, caches on revisit, and typing causes zero history rebuilds', (
      tester,
    ) async {
      final h = await setUpHarness(tester);
      final id = (await tester.runAsync(() async {
        final db = h.database;
        final cid = await db.createAiConversation(title: '五百条超长对话');
        final base = DateTime(2026, 10, 1, 9, 0);
        for (var i = 0; i < 250; i++) {
          await db.addAiMessage(
            conversationId: cid,
            role: AiMessageRole.user,
            content: '超长对话问题 $i',
            now: base.add(Duration(minutes: i * 2)),
          );
          await db.addAiMessage(
            conversationId: cid,
            role: AiMessageRole.assistant,
            content:
                '## 回答 $i\n\n- 要点 A：关于第 $i 轮的记录。\n- 要点 B：**重点结论**。\n\n```dart\nfinal n = $i;\n```',
            now: base.add(Duration(minutes: i * 2 + 1)),
          );
        }
        return cid;
      }))!;

      final cache = AiParsedMessageCache();
      await h.pump(
        AiChatPage(conversationId: id, parseCache: cache),
        overrides: overrides(),
      );
      await settleMany(h);

      // 1. 立即锚定在最新消息底部，且只解析视口+缓存区的少量消息（远小于 500）。
      final pos = scrollPosition(tester);
      expect(pos.pixels, closeTo(0, 1));
      expect(pos.maxScrollExtent, greaterThan(0));
      expect(find.text('超长对话问题 249'), findsOneWidget);
      expect(find.text('超长对话问题 0'), findsNothing);
      final initialParses = cache.parseCount;
      expect(initialParses, greaterThan(0));
      expect(initialParses, lessThan(30));

      // 2. 输入框打字严格隔离：不会触发消息列表重算或解析缓存访问。
      final parsesBeforeTyping = cache.parseCount;
      final hitsBeforeTyping = cache.hitCount;
      await tester.enterText(find.byType(TextField).last, '测试输入隔离');
      await tester.pump();
      await tester.enterText(find.byType(TextField).last, '测试输入隔离继续打字');
      await tester.pump();
      expect(cache.parseCount, parsesBeforeTyping);
      expect(cache.hitCount, hitsBeforeTyping);

      // 3. 向上滚动超过视口 + 640px 缓存区触发真实回收，再滚回底部：
      // 之前底部的消息重新进入视口时全部命中 LRU 缓存，不再重复解析。
      pos.jumpTo(2600);
      await settleMany(h);
      expect(scrollPosition(tester).pixels, greaterThan(2000));
      expect(find.text('超长对话问题 249'), findsNothing);
      final parsesAfterScrollUp = cache.parseCount;

      // 滚回底部：之前底部的消息应全部命中缓存。
      pos.jumpTo(0);
      await settleMany(h);
      expect(find.text('超长对话问题 249'), findsOneWidget);
      expect(cache.hitCount, greaterThan(hitsBeforeTyping));
      expect(cache.parseCount, parsesAfterScrollUp);

      await h.unmount();
    });

    testWidgets('scrolling near top loads older message pages without jumping '
        'back to bottom', (tester) async {
      final h = await setUpHarness(tester);
      final id = (await tester.runAsync(() async {
        final db = h.database;
        final cid = await db.createAiConversation(title: '分页测试');
        final base = DateTime(2026, 10, 1, 9, 0);
        for (var i = 0; i < 90; i++) {
          await db.addAiMessage(
            conversationId: cid,
            role: i.isEven ? AiMessageRole.user : AiMessageRole.assistant,
            content: '分页消息 #$i',
            now: base.add(Duration(minutes: i)),
          );
        }
        return cid;
      }))!;

      await h.pump(AiChatPage(conversationId: id), overrides: overrides());
      await settleMany(h);

      // 初始窗口 60 条：最新 #89 在底，#0 不在当前窗口。
      expect(find.text('分页消息 #89'), findsOneWidget);
      expect(find.text('分页消息 #0'), findsNothing);

      // 快速滚到当前已加载窗口顶部触发向上分页。
      final pos = scrollPosition(tester);
      pos.jumpTo(pos.maxScrollExtent - 50);
      await settleMany(h, 5);
      await tester.pump(const Duration(milliseconds: 200));

      // 窗口扩大后位置保持在上方（没有跳回 0），并且总滚动范围增大。
      final afterPos = scrollPosition(tester);
      expect(afterPos.pixels, greaterThan(300));
      afterPos.jumpTo(afterPos.maxScrollExtent);
      await settleMany(h);
      expect(find.text('分页消息 #0'), findsOneWidget);
      await h.unmount();
    });

    testWidgets('short conversation aligns to top and hit-testing works '
        'accurately', (tester) async {
      final h = await setUpHarness(tester);
      final id = (await tester.runAsync(() async {
        final db = h.database;
        final cid = await db.createAiConversation(title: '短对话');
        await db.addAiMessage(
          conversationId: cid,
          role: AiMessageRole.user,
          content: '早上好',
        );
        await db.addAiMessage(
          conversationId: cid,
          role: AiMessageRole.assistant,
          content: '早上好，今天状态不错。',
        );
        return cid;
      }))!;

      await h.pump(AiChatPage(conversationId: id), overrides: overrides());
      await settleMany(h);

      final viewportTop = tester.getRect(find.byType(AiChatScrollView)).top;
      final firstBubbleTop = tester.getRect(find.text('早上好')).top;
      // 短对话应从视口顶部自然排起，而不是沉在底栏上方。
      expect(firstBubbleTop - viewportTop, lessThan(120));

      // 验证 paintOffset 上移后命中测试依然准确：点击更多菜单能精准弹出。
      await tester.tap(find.byTooltip(h.l10n.aiChatMore));
      await settleMany(h, 2);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text(h.l10n.aiRecapSaveAsDiary), findsOneWidget);
      expect(find.text(h.l10n.aiChatDeleteMessage), findsOneWidget);
      await tester.tapAt(const Offset(10, 500));
      await settleMany(h, 2);
      await tester.pump(const Duration(milliseconds: 400));
      await h.unmount();
    });

    testWidgets('reverse AiChatScrollController detaches on scroll up and '
        'returns to bottom on scrollToBottom', (tester) async {
      final controller = AiChatScrollController(reverse: true);
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AiChatScrollView(
              controller: controller,
              slivers: <Widget>[
                SliverList(
                  delegate: SliverChildBuilderDelegate(
                    (_, i) => SizedBox(height: 80, child: Text('item $i')),
                    childCount: 40,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      expect(controller.following, isTrue);
      expect(controller.position.pixels, 0);

      await tester.drag(find.byType(AiChatScrollView), const Offset(0, 500));
      await tester.pumpAndSettle();
      expect(controller.following, isFalse);
      expect(controller.position.pixels, greaterThan(200));

      controller.scrollToBottom(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
      );
      await tester.pumpAndSettle();
      expect(controller.following, isTrue);
      expect(controller.position.pixels, 0);
    });
  });

  group('redesign interactions and dark mode', () {
    testWidgets('welcome shuffle rotates prompts and plus cascading submenu '
        'sets and clears scope chip', (tester) async {
      final h = await setUpHarness(tester);
      await h.pump(const AiChatPage(), overrides: overrides());
      await settleMany(h);

      // 1. 欢迎页“换一批”切出另一组建议。
      expect(find.text(h.l10n.aiHubQuickMonth), findsOneWidget);
      expect(find.text(h.l10n.aiHubQuickLastYear), findsNothing);
      await tester.tap(find.text(h.l10n.aiPromptsRefresh));
      await settleMany(h);
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text(h.l10n.aiHubQuickLastYear), findsOneWidget);

      // 2. 点击“＋”打开菜单 → 点击“对话范围”展开级联二级菜单 → 选择“最近 30 天”。
      await tester.tap(find.byTooltip(h.l10n.aiChatComposerAdd));
      await settleMany(h, 2);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text(h.l10n.aiChatMenuScope), findsOneWidget);
      await tester.tap(find.text(h.l10n.aiChatMenuScope));
      await settleMany(h, 2);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text(h.l10n.aiChatScopePinDiary), findsOneWidget);
      await tester.tap(find.text(h.l10n.aiChatScopeRecent(30)));
      await settleMany(h, 2);
      await tester.pump(const Duration(milliseconds: 400));

      final chipLabel = h.l10n.aiChatScopeChipLabel(
        h.l10n.aiChatScopeRecent(30),
      );
      expect(find.text(chipLabel), findsOneWidget);

      // 点击 × 复原范围。
      await tester.tap(find.byTooltip(h.l10n.aiChatScopeClear));
      await settleMany(h, 2);
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text(chipLabel), findsNothing);
      await h.unmount();
    });

    testWidgets('tapping citation pill expands inline preview card and dark '
        'error card renders with switch-model option', (tester) async {
      final h = await setUpHarness(tester, themeMode: ThemeMode.dark);
      final (cid, diaryTitle) = (await tester.runAsync(() async {
        // 增加第二个模型用于验证错误卡下方“改用某模型重试”。
        final secondProvider = AiProviderConfig(
          id: 'p-second',
          name: 'SecondProvider',
          protocol: AiProtocol.openAi,
          baseUrl: 'https://second.example.com/v1',
          models: const [AiModelConfig(id: 'alt-model', name: 'Alt Model')],
        );
        await store.saveProvider(secondProvider);

        final diaryId = await h.database.createDiary(
          title: '雨夜散步',
          contentDocJson: '',
          contentText: '晚上雨停了，在公园走了一圈，空气很清新。',
          metadataJson: '{}',
        );
        final id = await h.database.createAiConversation(title: '引用与错误');
        await h.database.addAiMessage(
          conversationId: id,
          role: AiMessageRole.user,
          content: '我雨夜去哪了？',
        );
        await h.database.addAiMessage(
          conversationId: id,
          role: AiMessageRole.assistant,
          content: '你在公园散步 [D1]。',
          citationsJson: AiCitation.encodeList([
            AiCitation(
              ref: 'D1',
              diaryId: diaryId,
              date: DateTime(2026, 11, 20),
              title: '雨夜散步',
            ),
          ]),
          metaJson: jsonEncode({'contextEntries': 1, 'model': 'Fake'}),
        );
        await h.database.addAiMessage(
          conversationId: id,
          role: AiMessageRole.user,
          content: '再说说',
        );
        await h.database.addAiMessage(
          conversationId: id,
          role: AiMessageRole.assistant,
          content: '',
          status: AiMessageStatus.error,
          metaJson: jsonEncode({
            'errorKind': AiFailureKind.timeout.name,
            'statusCode': 504,
            'errorDetail': 'Gateway Timeout',
          }),
        );
        return (id, '雨夜散步');
      }))!;

      await h.pump(AiChatPage(conversationId: cid), overrides: overrides());
      await settleMany(h);

      // 暗色下错误卡与换模型恢复行完整渲染无溢出。
      expect(find.byType(AiChatErrorCard), findsOneWidget);
      expect(find.text(h.l10n.aiErrorTitleTimeout), findsOneWidget);
      expect(
        find.text(h.l10n.aiChatRetryWithModelAction('Alt Model')),
        findsOneWidget,
      );

      // 展开技术详情。
      await tester.tap(find.text(h.l10n.aiErrorDetails));
      await settleMany(h, 2);
      expect(find.textContaining('HTTP 504'), findsOneWidget);

      // 点击底部引用卡展开内联预览卡（Board 07）。
      await tester.tap(find.text(diaryTitle).first);
      await settleMany(h);
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.byType(AiCitationPreviewCard), findsOneWidget);
      expect(find.textContaining('空气很清新'), findsOneWidget);
      expect(find.text(h.l10n.aiChatCitationCopyQuote), findsOneWidget);
      expect(find.text(h.l10n.todoOpenDiary), findsOneWidget);

      // 关闭内联预览卡。
      await tester.tap(find.byTooltip(h.l10n.aiReplyDismiss));
      await settleMany(h);
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.byType(AiCitationPreviewCard), findsNothing);
      await h.unmount();
    });

    testWidgets('footer metadata wraps below actions on narrow screens '
        'without truncating model, thinking or token stats', (tester) async {
      final h = await setUpHarness(tester);
      // 模拟真实手机窄屏（360dp 逻辑宽），同时开启 token 统计。
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetDevicePixelRatio);
      await h.settings.setAiPrefsRaw(
        '{"agent":{"enabled":false},"tokens":true}',
      );

      final cid = (await tester.runAsync(() async {
        final id = await h.database.createAiConversation(title: '元信息换行');
        await h.database.addAiMessage(
          conversationId: id,
          role: AiMessageRole.user,
          content: '备份机制是什么？',
        );
        await h.database.addAiMessage(
          conversationId: id,
          role: AiMessageRole.assistant,
          content: '按增量方式同步变更文件。',
          metaJson: jsonEncode({
            'model': 'deepseek-v4.1-flash-preview',
            'thinking': 'medium',
            'inputTokens': 12300,
            'cachedTokens': 9100,
            'outputTokens': 1420,
          }),
        );
        await h.database.addAiMessage(
          conversationId: id,
          role: AiMessageRole.user,
          content: '收到',
        );
        await h.database.addAiMessage(
          conversationId: id,
          role: AiMessageRole.assistant,
          content: '好的。',
          metaJson: jsonEncode({'model': 'Fake', 'thinking': 'medium'}),
        );
        return id;
      }))!;

      await h.pump(AiChatPage(conversationId: cid), overrides: overrides());
      await settleMany(h);

      final expectedLongMeta = [
        'deepseek-v4.1-flash-preview',
        h.l10n.aiChatMetaThinking(h.l10n.aiThinkingMedium),
        h.l10n.aiChatTokensCached(
          aiCompactCount(12300),
          aiCompactCount(9100),
          aiCompactCount(1420),
        ),
      ].join(' · ');
      final longMetaFinder = find.text(expectedLongMeta);
      expect(longMetaFinder, findsOneWidget);

      final longMetaText = tester.widget<Text>(longMetaFinder);
      expect(longMetaText.maxLines, isNull);
      expect(longMetaText.overflow, isNull);

      // 窄屏下长元信息折到操作按钮下一行，避免与按钮抢占宽度。
      final longMessageView = find.ancestor(
        of: longMetaFinder,
        matching: find.byType(AiChatMessageView),
      );
      final firstCopyRect = tester.getRect(
        find.descendant(
          of: longMessageView,
          matching: find.byTooltip(h.l10n.aiPanelCopy),
        ),
      );
      final longMetaRect = tester.getRect(longMetaFinder);
      expect(longMetaRect.top, greaterThanOrEqualTo(firstCopyRect.bottom - 1));

      // 切到宽屏后，较短元信息与操作按钮并排在同一行，左右两端对齐。
      tester.view.physicalSize = const Size(900, 800);
      await settleMany(h);
      final expectedShortMeta = [
        'Fake',
        h.l10n.aiChatMetaThinking(h.l10n.aiThinkingMedium),
      ].join(' · ');
      final shortMetaFinder = find.text(expectedShortMeta);
      expect(shortMetaFinder, findsOneWidget);
      final shortMessageView = find.ancestor(
        of: shortMetaFinder,
        matching: find.byType(AiChatMessageView),
      );
      final secondCopyRect = tester.getRect(
        find.descendant(
          of: shortMessageView,
          matching: find.byTooltip(h.l10n.aiPanelCopy),
        ),
      );
      final shortMetaRect = tester.getRect(shortMetaFinder);
      expect(
        (shortMetaRect.center.dy - secondCopyRect.center.dy).abs(),
        lessThan(4),
      );
      expect(shortMetaRect.left, greaterThan(secondCopyRect.right));
      await h.unmount();
    });
  });
}
