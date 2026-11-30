import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/services/ai/ai_provider_store.dart';
import 'package:node_diary/core/services/app_service.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/ai/pages/ai_chat_page.dart';
import 'package:node_diary/ui/ai/providers/ai_providers.dart';
import 'package:node_diary/ui/ai/sections/chat/ai_chat_composer.dart';
import 'package:node_diary/ui/ai/sections/chat/ai_chat_history_panel.dart';
import 'package:node_diary/ui/ai/sections/chat/ai_chat_top_bar.dart';
import 'package:node_diary/ui/ai/sections/chat/ai_scroll_to_bottom_button.dart';
import 'package:node_diary/ui/ai/viewmodels/ai_parsed_message.dart';
import 'package:node_diary/ui/ai/widgets/ai_chat_viewport.dart';
import 'package:node_diary/ui/app_surface/models/app_surface_settings.dart';
import 'package:node_diary/ui/app_surface/providers/app_surface_settings_provider.dart';
import 'package:node_diary/ui/app_surface/widgets/app_glass_scope.dart';
import 'package:node_diary/ui/app_surface/widgets/app_glass_surface.dart';
import 'package:node_diary/ui/home/widgets/home_hint_visibility_scope.dart';
import 'package:node_diary/ui/widgets/expressive_menu/expressive_menu.dart';
import 'package:node_diary/ui/widgets/floating_top_bar/floating_island.dart';
import 'package:node_diary/ui/widgets/floating_top_bar/floating_top_bar.dart';
import 'package:node_diary/ui/widgets/floating_top_bar/floating_top_bar_host.dart';
import 'package:node_diary/ui/widgets/glass/glass_reveal.dart';
import 'package:node_diary/ui/widgets/glass/glass_surface.dart';
import 'package:node_diary/ui/widgets/keyboard_visibility.dart';
import 'package:node_diary/ui/widgets/snack_bar_clearance.dart';

import '../../support/diary_drafts_harness.dart';
import '../../support/expressive_test_theme.dart';
import '../../support/fake_ai.dart';

class _FixedSurfaceNotifier extends AppSurfaceSettingsNotifier {
  _FixedSurfaceNotifier(this.value);

  final AppSurfaceSettings value;

  @override
  AppSurfaceSettings build() => value;
}

/// AI 对话页浮岛顶栏与悬浮圆角输入栏（含玻璃材质、触摸穿透、宽窄窗口与大字号边界）：
/// 1. 底部输入栏叠放于滚动视口之上，严格按 28dp 圆角裁切、外侧透明不遮挡背后内容；
/// 2. 开启玻璃材质后，顶部浮岛、底部输入栏与回到底部浮钮都具备对应毛玻璃效果；
/// 3. 顶栏经 FloatingTopBarHost 渲染浮岛，空白态/会话态菜单与动作槽交互完整；
/// 4. 宽窗口左侧历史栏不被截断、极窄大字号+键盘弹起 0 溢出、输入栏增高零历史重建。
void main() {
  late AiProviderStore store;

  Future<DiaryDraftsHarness> setUpHarness(
    WidgetTester tester, {
    Size size = const Size(420, 900),
  }) async {
    final h = await DiaryDraftsHarness.create(tester);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    store = (await tester.runAsync(AiProviderStore.create))!;
    addTearDown(store.dispose);
    await h.settings.setAppFeaturesRaw('{"ai":true}');
    await h.settings.setAiPrefsRaw('{"agent":{"enabled":false}}');
    await tester.runAsync(() async {
      await seedFakeAiProvider(store);
      await store.acknowledgeHost(fakeAiProvider.host);
    });
    return h;
  }

  List<Override> overrides({
    AppSurfaceSettings surface = AppSurfaceSettings.defaults,
  }) => <Override>[
    aiProviderStoreProvider.overrideWith((ref) async => store),
    aiServiceProvider.overrideWith(
      (ref) async => fakeAiService(store, reply: (_) => '好的。'),
    ),
    appSurfaceSettingsProvider.overrideWith(
      () => _FixedSurfaceNotifier(surface),
    ),
  ];

  Future<void> pumpChat(
    WidgetTester tester,
    DiaryDraftsHarness h,
    Widget page, {
    Brightness brightness = Brightness.light,
    AppGlassStyle glassStyle = AppGlassStyle.defaults,
    AppSurfaceSettings surface = AppSurfaceSettings.defaults,
    EdgeInsets viewPadding = const EdgeInsets.only(top: 24, bottom: 20),
    EdgeInsets padding = const EdgeInsets.only(top: 24, bottom: 20),
    EdgeInsets viewInsets = EdgeInsets.zero,
    TextScaler textScaler = TextScaler.noScaling,
    bool highContrast = false,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          appDatabaseProvider.overrideWithValue(h.database),
          settingsServiceProvider.overrideWith((ref) async => h.settings),
          diaryMediaCleanupServiceProvider.overrideWithValue(h.mediaCleanup),
          ...overrides(surface: surface),
        ],
        child: MaterialApp(
          theme: expressiveTestTheme(brightness),
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (BuildContext context, Widget? child) {
            final media = MediaQuery.of(context);
            return MediaQuery(
              data: media.copyWith(
                viewPadding: viewPadding,
                padding: padding,
                viewInsets: viewInsets,
                textScaler: textScaler,
                highContrast: highContrast,
              ),
              child: KeyboardVisibility(
                child: AppGlassScope(style: glassStyle, child: child!),
              ),
            );
          },
          home: page,
        ),
      ),
    );
    for (var i = 0; i < 4; i++) {
      await h.settle();
    }
    await tester.pump(const Duration(milliseconds: 350));
  }

  Future<String> seedLongChat(
    DiaryDraftsHarness h, {
    String title = '关于今天的一些想法',
    int pairs = 15,
  }) async => (await h.tester.runAsync(() async {
    final db = h.database;
    final id = await db.createAiConversation(title: title);
    final base = DateTime(2026, 11, 20, 9, 0);
    for (var i = 0; i < pairs; i++) {
      await db.addAiMessage(
        conversationId: id,
        role: AiMessageRole.user,
        content: '第 $i 个问题',
        now: base.add(Duration(minutes: i * 2)),
      );
      await db.addAiMessage(
        conversationId: id,
        role: AiMessageRole.assistant,
        content: '这是第 $i 轮的回答内容，用于测试消息流从悬浮输入栏和浮岛顶栏下方顺滑穿过。',
        now: base.add(Duration(minutes: i * 2 + 1)),
      );
    }
    return id;
  }))!;

  for (final brightness in Brightness.values) {
    testWidgets(
      'composer overlays scroll view with clipped 28dp corners and transparent exterior ($brightness)',
      (WidgetTester tester) async {
        final h = await setUpHarness(tester);
        final cid = await seedLongChat(h);
        await pumpChat(
          tester,
          h,
          AiChatPage(conversationId: cid),
          brightness: brightness,
        );

        // 顶栏与底栏均不再占用 Scaffold.appBar / bottomNavigationBar。
        final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
        expect(scaffold.appBar, isNull);
        expect(scaffold.bottomNavigationBar, isNull);
        expect(find.byType(FloatingTopBarHost), findsOneWidget);
        expect(find.byType(FloatingBackIsland), findsOneWidget);
        expect(find.byType(AiChatTitleIsland), findsOneWidget);
        expect(find.byType(AiChatActionsIsland), findsOneWidget);

        // 消息流视口铺满整页直到窗口底边，与底部输入栏存在真实叠层。
        final scrollRect = tester.getRect(find.byType(AiChatScrollView));
        final composerCard = find.descendant(
          of: find.byType(AiChatComposer),
          matching: find.byType(SnackBarClearanceArea),
        );
        final cardRect = tester.getRect(composerCard);
        expect(scrollRect.top, 0);
        expect(scrollRect.bottom, 900);
        expect(cardRect.top, lessThan(scrollRect.bottom));

        // 经典模式输入栏卡片使用 28 圆角 Material 且开启 Clip.antiAlias 剪切。
        final cardMaterial = tester.widget<Material>(
          find
              .descendant(of: composerCard, matching: find.byType(Material))
              .first,
        );
        expect(cardMaterial.clipBehavior, Clip.antiAlias);
        final shape = cardMaterial.shape as RoundedRectangleBorder;
        expect(shape.borderRadius, const BorderRadius.all(Radius.circular(28)));

        // 经典模式不挂载玻璃表面。
        expect(
          find.descendant(
            of: find.byType(AiChatComposer),
            matching: find.byType(AppGlassSurface),
          ),
          findsNothing,
        );

        // 初始贴底时，最新消息完全位于输入卡片顶边上方，不被遮挡。
        final latestBottom = tester
            .getRect(find.textContaining('第 14 轮'))
            .bottom;
        expect(latestBottom, lessThan(cardRect.top));

        // 圆角外侧缝隙（卡片左边缘外的留白以及底边下方空隙）不拦截触摸，
        // 能直接命中下层的滚动视口，证明没有矩形背景遮挡。
        final outsideCorner = Offset(cardRect.left - 4, cardRect.bottom + 4);
        final hit = tester.hitTestOnBinding(outsideCorner);
        final scrollRenderObject = tester.renderObject(
          find.byType(AiChatScrollView),
        );
        expect(
          hit.path.any((entry) => identical(entry.target, scrollRenderObject)),
          isTrue,
        );

        // 浮动 SnackBar 停在悬浮输入卡片顶边上方 16dp。
        unawaited(
          HomeHintVisibilityScope.showTrackedSnackBar(
            context: tester.element(find.byType(AiChatPage)),
            snackBar: const SnackBar(
              content: Text('已复制'),
              duration: Duration(seconds: 2),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final snackCard = find
            .descendant(
              of: find.byType(SnackBar),
              matching: find.byType(Material),
            )
            .first;
        expect(
          tester.getRect(snackCard).bottom,
          closeTo(cardRect.top - SnackBarClearanceHost.defaultGap, 1.5),
        );
        await tester.pump(const Duration(seconds: 3));
        await h.unmount();
      },
    );

    testWidgets(
      'glass mode applies blurred glass surfaces to islands, composer, and scroll-to-bottom button ($brightness)',
      (WidgetTester tester) async {
        final h = await setUpHarness(tester);
        final cid = await seedLongChat(h);
        const glassStyle = AppGlassStyle(mode: AppGlassMode.glass);
        const surface = AppSurfaceSettings(glass: glassStyle);
        await pumpChat(
          tester,
          h,
          AiChatPage(conversationId: cid),
          brightness: brightness,
          glassStyle: glassStyle,
          surface: surface,
        );

        // 顶栏状态栏渐隐带不模糊，浮岛均使用 always 模糊的玻璃表面。
        final stripGlass = tester.widget<GlassSurface>(
          find.descendant(
            of: find.byType(FloatingTopBarStatusStrip),
            matching: find.byType(GlassSurface),
          ),
        );
        expect(stripGlass.blur, isFalse);
        expect(stripGlass.fadeToBottom, isTrue);
        expect(stripGlass.fadeFraction, 1);
        expect(stripGlass.fill.a, closeTo(glassStyle.tintOpacity, 1e-6));
        expect(
          tester.getRect(find.byType(FloatingTopBarStatusStrip)).height,
          24 + FloatingTopBarStatusStrip.fadeExtent,
        );

        final topBarIslands = tester
            .widgetList<AppGlassSurface>(
              find.descendant(
                of: find.byType(FloatingTopBar),
                matching: find.byType(AppGlassSurface),
              ),
            )
            .toList();
        // 左返回岛、中间标题岛、右动作岛共 3 块玻璃。
        expect(topBarIslands, hasLength(3));
        for (final island in topBarIslands) {
          expect(island.component, AppGlassComponent.topBars);
          expect(island.blur, AppGlassBlur.always);
          expect(island.shadow, isTrue);
        }

        // 底部输入栏使用 28dp 圆角、always 模糊且带外侧投影的 AppGlassSurface。
        final composerAppGlass = tester.widget<AppGlassSurface>(
          find.descendant(
            of: find.byType(AiChatComposer),
            matching: find.byType(AppGlassSurface),
          ),
        );
        expect(composerAppGlass.component, AppGlassComponent.controls);
        expect(
          composerAppGlass.borderRadius,
          const BorderRadius.all(Radius.circular(28)),
        );
        expect(composerAppGlass.blur, AppGlassBlur.always);
        expect(composerAppGlass.shadow, isTrue);

        final composerGlassSurface = tester.widget<GlassSurface>(
          find.descendant(
            of: find.byType(AiChatComposer),
            matching: find.byType(GlassSurface),
          ),
        );
        expect(composerGlassSurface.blur, isTrue);
        expect(composerGlassSurface.fill.a, lessThan(1));
        expect(composerGlassSurface.shadowColor, isNotNull);

        // 聚焦输入栏时平滑补间描边且不丢焦点、不重建卸载 TextField。
        await tester.tap(find.byType(TextField));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        expect(
          tester.widget<TextField>(find.byType(TextField)).focusNode?.hasFocus,
          isTrue,
        );

        // 向上翻看历史后，回到底部浮钮经 GlassReveal 呈现玻璃表面且位于输入卡片上方。
        await tester.drag(find.byType(AiChatScrollView), const Offset(0, 600));
        await tester.pumpAndSettle();
        final buttonFinder = find.byType(AiScrollToBottomButton);
        final buttonGlass = tester.widget<AppGlassSurface>(
          find.descendant(
            of: buttonFinder,
            matching: find.byType(AppGlassSurface),
          ),
        );
        expect(buttonGlass.component, AppGlassComponent.controls);
        expect(buttonGlass.blur, AppGlassBlur.always);
        expect(buttonGlass.shadow, isTrue);
        expect(
          find.descendant(of: buttonFinder, matching: find.byType(GlassReveal)),
          findsOneWidget,
        );
        final cardTop = tester
            .getRect(
              find.descendant(
                of: find.byType(AiChatComposer),
                matching: find.byType(SnackBarClearanceArea),
              ),
            )
            .top;
        expect(
          tester.getRect(find.byTooltip(h.l10n.aiChatScrollToBottom)).bottom,
          lessThan(cardTop),
        );

        await h.unmount();
      },
    );
  }

  testWidgets('high contrast disables glass blur and status strip fade', (
    WidgetTester tester,
  ) async {
    final h = await setUpHarness(tester);
    final cid = await seedLongChat(h, pairs: 3);
    const glassStyle = AppGlassStyle(mode: AppGlassMode.glass);
    await pumpChat(
      tester,
      h,
      AiChatPage(conversationId: cid),
      glassStyle: glassStyle,
      surface: const AppSurfaceSettings(glass: glassStyle),
      highContrast: true,
    );

    final composerGlass = tester.widget<GlassSurface>(
      find.descendant(
        of: find.byType(AiChatComposer),
        matching: find.byType(GlassSurface),
      ),
    );
    expect(composerGlass.blur, isFalse);
    expect(composerGlass.fill.a, 1);

    final stripGlass = tester.widget<GlassSurface>(
      find.descendant(
        of: find.byType(FloatingTopBarStatusStrip),
        matching: find.byType(GlassSurface),
      ),
    );
    expect(stripGlass.fadeToBottom, isFalse);
    expect(stripGlass.fill.a, 1);
    expect(tester.getRect(find.byType(FloatingTopBarStatusStrip)).height, 24);
    await h.unmount();
  });

  testWidgets(
    'floating title island opens conversation menu without wrapping glass in FadeTransition',
    (WidgetTester tester) async {
      final h = await setUpHarness(tester);
      final cid = await seedLongChat(h, title: '周末小记', pairs: 2);
      const glassStyle = AppGlassStyle(mode: AppGlassMode.glass);
      await pumpChat(
        tester,
        h,
        AiChatPage(conversationId: cid),
        glassStyle: glassStyle,
        surface: const AppSurfaceSettings(glass: glassStyle),
      );

      // 浮岛本身在 ExpressiveMenuAnchor 之外，不得被菜单触发器的 FadeTransition 包裹。
      final titleIsland = find.descendant(
        of: find.byType(AiChatTitleIsland),
        matching: find.byType(FloatingIsland),
      );
      expect(
        find.descendant(
          of: titleIsland,
          matching: find.byType(ExpressiveMenuAnchor),
        ),
        findsOneWidget,
      );
      expect(
        find.ancestor(
          of: titleIsland,
          matching: find.descendant(
            of: find.byType(AiChatTitleIsland),
            matching: find.byType(FadeTransition),
          ),
        ),
        findsNothing,
      );

      await tester.tap(find.text('周末小记'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text(h.l10n.aiChatRename), findsOneWidget);
      expect(find.text(h.l10n.aiChatPin), findsOneWidget);
      expect(find.text(h.l10n.aiChatExport), findsOneWidget);
      expect(find.text(h.l10n.commonDelete), findsOneWidget);

      await tester.tapAt(const Offset(10, 400));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await h.unmount();
    },
  );

  testWidgets(
    'expanded width docks full-height history panel beside floating chat pane',
    (WidgetTester tester) async {
      final h = await setUpHarness(tester, size: const Size(1200, 800));
      final cid = await seedLongChat(h, title: '宽窗口测试', pairs: 3);
      await pumpChat(
        tester,
        h,
        AiChatPage(conversationId: cid),
        viewPadding: EdgeInsets.zero,
        padding: EdgeInsets.zero,
      );

      final panelRect = tester.getRect(find.byType(AiChatHistoryPanel));
      final hostRect = tester.getRect(find.byType(FloatingTopBarHost));
      final composerRect = tester.getRect(find.byType(AiChatComposer));
      // 左侧历史栏顶天立地，不被底部输入栏截断；浮岛与输入栏只属于右侧聊天区。
      expect(panelRect.top, 0);
      expect(panelRect.bottom, 800);
      expect(hostRect.left, greaterThanOrEqualTo(panelRect.right));
      expect(composerRect.left, greaterThanOrEqualTo(panelRect.right));
      await h.unmount();
    },
  );

  testWidgets(
    'composer growth updates clearance without rebuilding history and survives 320dp large text with keyboard',
    (WidgetTester tester) async {
      final h = await setUpHarness(tester, size: const Size(320, 640));
      final errors = <FlutterErrorDetails>[];
      final previousOnError = FlutterError.onError;
      FlutterError.onError = errors.add;
      addTearDown(() => FlutterError.onError = previousOnError);

      final cid = await seedLongChat(
        h,
        title: '一个非常长非常长用于测试三百二十宽大字号下浮岛标题绝不溢出的标题',
        pairs: 12,
      );
      final cache = AiParsedMessageCache();
      await pumpChat(
        tester,
        h,
        AiChatPage(conversationId: cid, parseCache: cache),
        viewPadding: const EdgeInsets.only(top: 24),
        padding: const EdgeInsets.only(top: 24),
        viewInsets: const EdgeInsets.only(bottom: 260),
        textScaler: const TextScaler.linear(1.8),
      );

      expect(errors, isEmpty);

      // 输入多行文字使输入栏增高，不得触发历史消息重新解析。
      final parsesBefore = cache.parseCount;
      final hitsBefore = cache.hitCount;
      final composerHeightBefore = tester
          .getSize(find.byType(AiChatComposer))
          .height;
      await tester.enterText(find.byType(TextField), '第一行\n第二行\n第三行\n第四行');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(
        tester.getSize(find.byType(AiChatComposer)).height,
        greaterThan(composerHeightBefore),
      );
      expect(cache.parseCount, parsesBefore);
      expect(cache.hitCount, hitsBefore);
      expect(errors, isEmpty);
      await h.unmount();
    },
  );

  testWidgets(
    'composer unfocuses when soft keyboard dismisses without dropping focus during height changes or desktop typing',
    (WidgetTester tester) async {
      final h = await setUpHarness(tester);
      final cid = await seedLongChat(h, pairs: 2);
      final insets = ValueNotifier<double>(0);
      addTearDown(insets.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: <Override>[
            appDatabaseProvider.overrideWithValue(h.database),
            settingsServiceProvider.overrideWith((ref) async => h.settings),
            diaryMediaCleanupServiceProvider.overrideWithValue(h.mediaCleanup),
            ...overrides(),
          ],
          child: MaterialApp(
            theme: expressiveTestTheme(Brightness.light),
            locale: const Locale('zh'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            builder: (BuildContext context, Widget? child) {
              final media = MediaQuery.of(context);
              return ValueListenableBuilder<double>(
                valueListenable: insets,
                builder: (BuildContext context, double bottom, Widget? _) =>
                    MediaQuery(
                      data: media.copyWith(
                        viewInsets: EdgeInsets.only(bottom: bottom),
                      ),
                      child: KeyboardVisibility(child: child!),
                    ),
              );
            },
            home: AiChatPage(conversationId: cid),
          ),
        ),
      );
      for (var i = 0; i < 4; i++) {
        await h.settle();
      }
      await tester.pump(const Duration(milliseconds: 350));

      FocusNode inputFocus() =>
          tester.widget<TextField>(find.byType(TextField)).focusNode!;

      // 无软键盘（桌面/物理键盘）下点击聚焦并输入，不应误失焦。
      await tester.tap(find.byType(TextField));
      await tester.pump();
      expect(inputFocus().hasFocus, isTrue);

      // 软键盘弹起后保持聚焦。
      insets.value = 320;
      await tester.pump();
      expect(inputFocus().hasFocus, isTrue);

      // 键盘高度变化但未收起（如切换输入法面板）时保持聚焦。
      insets.value = 240;
      await tester.pump();
      expect(inputFocus().hasFocus, isTrue);

      // 软键盘完全收起（viewInsets.bottom 归零）后自动释放焦点，光标不再闪烁。
      insets.value = 0;
      await tester.pump();
      await tester.pump();
      expect(inputFocus().hasFocus, isFalse);

      // 再次点按编辑框仍可正常重新获取焦点。
      await tester.tap(find.byType(TextField));
      await tester.pump();
      expect(inputFocus().hasFocus, isTrue);
      await h.unmount();
    },
  );
}
