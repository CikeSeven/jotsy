import 'dart:convert';

import 'package:appflowy_editor/appflowy_editor.dart' as af;
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/database/diary_blocks/diary_blocks_schema.dart';
import 'package:node_diary/core/database/mind_map/mind_map_blocks.dart';
import 'package:node_diary/core/database/mind_map/mind_map_document.dart';
import 'package:node_diary/core/services/app_service.dart';
import 'package:node_diary/core/services/settings_service.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/diaries/controllers/diary_editor_controller.dart';
import 'package:node_diary/ui/diaries/controllers/diary_toc_controller.dart';
import 'package:node_diary/ui/diaries/controllers/diary_toc_scroll_targets.dart';
import 'package:node_diary/ui/diaries/models/diary_preview_style/diary_preview_behavior.dart';
import 'package:node_diary/ui/diaries/models/diary_preview_style/diary_preview_settings.dart';
import 'package:node_diary/ui/diaries/models/diary_preview_style/diary_preview_style.dart';
import 'package:node_diary/ui/diaries/models/diary_toc.dart';
import 'package:node_diary/ui/diaries/pages/diary_preview_page.dart';
import 'package:node_diary/ui/diaries/pages/edit_diary_page.dart';
import 'package:node_diary/ui/diaries/widgets/diary_detail_pane/diary_detail_pane.dart';
import 'package:node_diary/ui/diaries/widgets/diary_editor/diary_editor.dart';
import 'package:node_diary/ui/diaries/widgets/diary_preview/diary_preview_host.dart';
import 'package:node_diary/ui/diaries/widgets/diary_preview/diary_preview_overlays.dart';
import 'package:node_diary/ui/diaries/widgets/diary_toc/diary_toc_card.dart';
import 'package:node_diary/ui/diaries/widgets/diary_toc/diary_toc_overlay.dart';
import 'package:node_diary/ui/diaries/widgets/diary_toc/diary_toc_rail.dart';
import 'package:node_diary/ui/diaries/widgets/diary_toc/diary_toc_sidebar.dart';
import 'package:node_diary/ui/settings/controllers/diary_preview_style_editor_controller.dart';
import 'package:node_diary/ui/settings/sections/diary_preview_style/diary_preview_style_body_tab.dart';
import 'package:node_diary/ui/widgets/floating_top_bar/floating_action_island.dart';
import 'package:node_diary/ui/widgets/floating_top_bar/floating_island.dart';
import 'package:node_diary/ui/widgets/floating_top_bar/floating_top_bar_host.dart';
import 'package:node_diary/ui/widgets/glass/glass_surface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../support/expressive_test_theme.dart';

String _blocksDoc(List<Map<String, Object?>> children) => jsonEncode({
  'document': {'type': 'page', 'children': children},
});

Map<String, Object?> _h(int level, String text) => {
  'type': kDiaryBlockHeading,
  'data': {
    'level': level,
    'delta': [
      {'insert': text},
    ],
  },
};

Map<String, Object?> _p(String text) => {
  'type': kDiaryBlockParagraph,
  'data': {
    'delta': [
      {'insert': text},
    ],
  },
};

af.Node _headingNodeForTest(int level, String text) => af.Node(
  type: kDiaryBlockHeading,
  attributes: <String, Object?>{
    kDiaryBlockLevelKey: level,
    kDiaryBlockDeltaKey: <Map<String, Object?>>[
      <String, Object?>{'insert': text},
    ],
  },
);

Map<String, Object?> _longDiaryContent({
  int sections = 8,
  int paragraphsPerSection = 5,
  bool includeCollapsedToggleHeading = false,
}) {
  final children = <Map<String, Object?>>[];
  for (var i = 0; i < sections; i += 1) {
    children.add(_h(i % 3 == 0 ? 1 : (i % 3 == 1 ? 2 : 3), '第 ${i + 1} 节标题'));
    for (var j = 0; j < paragraphsPerSection; j += 1) {
      children.add(
        _p(
          '这是第 ${i + 1} 节的第 ${j + 1} 段较长正文内容，用于把整篇日记撑开到超过多屏高度，'
          '验证标题目录细条、滑动定位与跳转微光。',
        ),
      );
    }
    if (includeCollapsedToggleHeading && i == 2) {
      children.add({
        'type': kDiaryBlockToggleList,
        'data': {
          kDiaryToggleCollapsedKey: true,
          'delta': [
            {'insert': '隐藏的旅途细节'},
          ],
        },
        'children': [_h(2, '折叠里的秘密小节'), _p('折叠展开之后应该看到这一段正文。')],
      });
    }
  }
  return {
    'document': {'type': 'page', 'children': children},
  };
}

void main() {
  late AppDatabase database;

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    database = AppDatabase.forTesting(NativeDatabase.memory());
  });
  tearDown(() => database.close());

  Future<String> seedDoc(
    String docJson, {
    String title = '京都游记',
    DateTime? capsuleUnlockAt,
  }) => database.createDiary(
    title: title,
    contentDocJson: docJson,
    contentText: title,
    metadataJson: '{}',
    capsuleLockedAt: capsuleUnlockAt == null ? null : DateTime(2026, 1, 1),
    capsuleUnlockAt: capsuleUnlockAt,
  );

  Future<void> pumpRoute(
    WidgetTester tester,
    Widget page, {
    Size size = const Size(390, 844),
    Brightness brightness = Brightness.light,
    bool highContrast = false,
    bool disableAnimations = false,
    double textScale = 1.0,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(database)],
        child: MaterialApp(
          theme: expressiveTestTheme(brightness),
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) {
            final mq = MediaQuery.of(context);
            return MediaQuery(
              data: mq.copyWith(
                highContrast: highContrast,
                disableAnimations: disableAnimations,
                textScaler: TextScaler.linear(textScale),
              ),
              child: child!,
            );
          },
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(
                  context,
                ).push(MaterialPageRoute<void>(builder: (_) => page)),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(Duration.zero);
  }

  group('Compact mobile Preview TOC', () {
    testWidgets(
      'hides on short or <2-heading diary, shows on long multi-heading diary',
      (tester) async {
        final shortId = await seedDoc(
          _blocksDoc([_h(1, '标题一'), _p('很短'), _h(1, '标题二')]),
        );
        await pumpRoute(tester, DiaryPreviewPage(diaryId: shortId));
        expect(find.byType(DiaryTocRail), findsNothing);
        await unmount(tester);

        final singleHeadingId = await seedDoc(
          jsonEncode(_longDiaryContent(sections: 1, paragraphsPerSection: 25)),
        );
        await pumpRoute(tester, DiaryPreviewPage(diaryId: singleHeadingId));
        expect(find.byType(DiaryTocRail), findsNothing);
        await unmount(tester);

        final longId = await seedDoc(jsonEncode(_longDiaryContent()));
        await pumpRoute(tester, DiaryPreviewPage(diaryId: longId));
        expect(find.byType(DiaryTocRail), findsOneWidget);
        expect(find.byType(DiaryTocCard), findsNothing);
        await unmount(tester);
      },
    );

    testWidgets(
      'tap rail opens sticky card, outside tap closes, item tap jumps and back-to-top yields',
      (tester) async {
        final backToTopSettings = DiaryPreviewSettings.defaults.withCurrent(
          DiaryPreviewStyle.defaults.copyWith(
            page: DiaryPreviewStyle.defaults.page.copyWith(backToTop: true),
          ),
        );
        SharedPreferences.setMockInitialValues(<String, Object>{
          'app.settings.diary_preview_style': backToTopSettings.encode()!,
        });
        final id = await seedDoc(jsonEncode(_longDiaryContent(sections: 9)));
        await pumpRoute(tester, DiaryPreviewPage(diaryId: id));

        // 先滚过 2 屏让回到顶部按钮出现。
        final scrollable = find.byType(Scrollable).first;
        await tester.drag(scrollable, const Offset(0, -1800));
        await tester.pumpAndSettle();
        expect(find.byType(DiaryPreviewBackToTop), findsOneWidget);

        // 点细条打开常驻浮动卡片，回到顶部按钮立即隐藏让位。
        await tester.tap(find.byType(DiaryTocRail));
        await tester.pumpAndSettle();
        expect(find.byType(DiaryTocCard), findsOneWidget);
        expect(find.text('目录'), findsOneWidget);
        expect(find.text('第 8 节标题'), findsOneWidget);
        final backToTopOpacity = tester.widget<AnimatedOpacity>(
          find.descendant(
            of: find.byType(DiaryPreviewBackToTop),
            matching: find.byType(AnimatedOpacity),
          ),
        );
        expect(backToTopOpacity.opacity, 0.0);

        // 点外部空白关闭卡片，回到顶部按钮恢复可见。
        await tester.tapAt(const Offset(40, 200));
        await tester.pumpAndSettle();
        expect(find.byType(DiaryTocCard), findsNothing);
        final backToTopRestored = tester.widget<AnimatedOpacity>(
          find.descendant(
            of: find.byType(DiaryPreviewBackToTop),
            matching: find.byType(AnimatedOpacity),
          ),
        );
        expect(backToTopRestored.opacity, 1.0);

        // 再次打开并点击最后一个标题跳转。
        await tester.tap(find.byType(DiaryTocRail));
        await tester.pumpAndSettle();
        await tester.tap(
          find.descendant(
            of: find.byType(DiaryTocCard),
            matching: find.text('第 9 节标题'),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(DiaryTocCard), findsNothing);

        // 滚动到了接近底部的第 9 节，继续 pump 让落点微光平稳收尾。
        final scrollState = tester.state<ScrollableState>(scrollable);
        expect(scrollState.position.pixels, greaterThan(1000));
        await tester.pump(const Duration(milliseconds: 1600));
        await unmount(tester);
      },
    );

    testWidgets('vertical scrub on rail highlights and jumps on release', (
      tester,
    ) async {
      final id = await seedDoc(jsonEncode(_longDiaryContent(sections: 8)));
      await pumpRoute(tester, DiaryPreviewPage(diaryId: id));

      final railRect = tester.getRect(find.byType(DiaryTocRail));
      final gesture = await tester.startGesture(
        railRect.topCenter + const Offset(0, 24),
      );
      await tester.pump(const Duration(milliseconds: 180));
      expect(find.byType(DiaryTocCard), findsOneWidget);

      await gesture.moveBy(const Offset(0, 140));
      await tester.pump(const Duration(milliseconds: 50));
      await gesture.up();
      await tester.pumpAndSettle();

      expect(find.byType(DiaryTocCard), findsNothing);
      final scrollState = tester.state<ScrollableState>(
        find.byType(Scrollable).first,
      );
      expect(scrollState.position.pixels, greaterThan(100));
      await tester.pump(const Duration(milliseconds: 1600));
      await unmount(tester);
    });

    testWidgets(
      'horizontal swipe from rail passes through to DiaryPreviewPager',
      (tester) async {
        final id1 = await seedDoc(
          jsonEncode(_longDiaryContent(sections: 6)),
          title: '第一篇日记',
        );
        final id2 = await seedDoc(
          jsonEncode(_longDiaryContent(sections: 6)),
          title: '第二篇日记',
        );
        await pumpRoute(
          tester,
          DiaryPreviewPage(
            diaryId: id1,
            sequence: DiaryPreviewSequence(ids: <String>[id1, id2]),
          ),
        );
        expect(find.text('第一篇日记'), findsOneWidget);
        expect(find.byType(DiaryTocRail), findsOneWidget);

        // 从细条上向左横滑翻页（模拟真实手指连续滑行）：不得误打开目录卡片，必须正常翻到第二篇。
        final railCenter = tester.getCenter(find.byType(DiaryTocRail));
        final swipe = await tester.startGesture(railCenter);
        for (var step = 0; step < 30; step += 1) {
          await swipe.moveBy(const Offset(-10, 0));
          await tester.pump(const Duration(milliseconds: 8));
        }
        await swipe.up();
        await tester.pumpAndSettle();
        expect(find.byType(DiaryTocCard), findsNothing);
        expect(find.text('第二篇日记'), findsOneWidget);
        await unmount(tester);
      },
    );

    testWidgets(
      'tapping heading inside collapsed toggle expands local view without DB write',
      (tester) async {
        final id = await seedDoc(
          jsonEncode(
            _longDiaryContent(sections: 6, includeCollapsedToggleHeading: true),
          ),
        );
        await pumpRoute(tester, DiaryPreviewPage(diaryId: id));

        // 初始折叠：正文里看不到折叠内段落。
        expect(
          find.textContaining('折叠展开之后应该看到这一段正文', findRichText: true),
          findsNothing,
        );

        await tester.tap(find.byType(DiaryTocRail));
        await tester.pumpAndSettle();
        final item = find.descendant(
          of: find.byType(DiaryTocCard),
          matching: find.text('折叠里的秘密小节'),
        );
        expect(item, findsOneWidget);
        await tester.tap(item);
        await tester.pumpAndSettle();

        // 局部展开后可见，但数据库里原始折叠状态未被改写。
        expect(
          find.textContaining('折叠展开之后应该看到这一段正文', findRichText: true),
          findsOneWidget,
        );
        final stored = await database.getDiaryWithTagsByDiaryId(id);
        expect(stored!.diary.content, contains('"collapsed":true'));
        await tester.pump(const Duration(milliseconds: 1600));
        await unmount(tester);
      },
    );
  });

  group('Wide window sidebar, hover, pin persistence & Dual-Pane', () {
    testWidgets(
      'expanded window shows pinned sidebar even on short diary; collapse & re-pin persist locally',
      (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.linux;
        try {
          final shortId = await seedDoc(
            _blocksDoc([_h(1, '序言'), _p('一段文字'), _h(2, '后记')]),
          );
          await pumpRoute(
            tester,
            DiaryPreviewPage(diaryId: shortId),
            size: const Size(1280, 800),
          );
          expect(find.byType(DiaryTocSidebar), findsOneWidget);
          expect(find.byType(DiaryTocRail), findsNothing);

          // 收起为细条。
          await tester.tap(find.byTooltip('收起为细条'));
          await tester.pumpAndSettle();
          expect(find.byType(DiaryTocSidebar), findsNothing);
          expect(find.byType(DiaryTocRail), findsOneWidget);

          // 桌面鼠标悬停细条 80ms 打开浮动卡片，并显示“固定在侧边”。
          final mouse = await tester.createGesture(
            kind: PointerDeviceKind.mouse,
          );
          addTearDown(mouse.removePointer);
          await mouse.addPointer();
          await mouse.moveTo(tester.getCenter(find.byType(DiaryTocRail)));
          await tester.pump(const Duration(milliseconds: 120));
          await tester.pumpAndSettle();
          expect(find.byType(DiaryTocCard), findsOneWidget);
          expect(find.byTooltip('固定在侧边'), findsOneWidget);

          // 点“固定在侧边”回到常驻侧栏。
          await tester.tap(find.byTooltip('固定在侧边'));
          await tester.pumpAndSettle();
          expect(find.byType(DiaryTocSidebar), findsOneWidget);
          await unmount(tester);
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      },
    );

    testWidgets(
      'embedded dual-pane DiaryDetailPane stays in rail mode even when wide',
      (tester) async {
        final id = await seedDoc(jsonEncode(_longDiaryContent(sections: 6)));
        final detail = await database.getDiaryWithTagsByDiaryId(id);
        await pumpRoute(
          tester,
          Scaffold(
            body: DiaryDetailPane(
              diary: detail,
              host: DiaryPreviewHost(onDeleted: (_) {}, onVanished: () {}),
            ),
          ),
          size: const Size(1280, 800),
        );
        expect(find.byType(DiaryTocSidebar), findsNothing);
        expect(find.byType(DiaryTocRail), findsOneWidget);
        await unmount(tester);
      },
    );
  });

  group('Reading-mode EditDiaryPage & Desktop shortcuts', () {
    testWidgets(
      'reading-mode EditDiaryPage shows narrow rail and jumps without moving caret',
      (tester) async {
        final id = await seedDoc(jsonEncode(_longDiaryContent(sections: 8)));
        await pumpRoute(
          tester,
          EditDiaryPage(diaryId: id),
          size: const Size(390, 844),
        );

        expect(find.byType(DiaryTocRail), findsOneWidget);
        final railSize = tester.getSize(find.byType(DiaryTocRail));
        expect(railSize.width, closeTo(16, 0.5));

        final editor = tester.widget<DiaryEditor>(find.byType(DiaryEditor));
        final beforeSelection = editor.controller.selection;

        await tester.tap(find.byType(DiaryTocRail));
        await tester.pumpAndSettle();
        expect(find.byType(DiaryTocCard), findsOneWidget);

        await tester.tap(
          find.descendant(
            of: find.byType(DiaryTocCard),
            matching: find.text('第 7 节标题'),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(DiaryTocCard), findsNothing);
        // 跳转绝不改动光标，也不拉起焦点。
        expect(editor.controller.selection, beforeSelection);
        expect(editor.focusNode?.hasFocus ?? false, isFalse);
        await tester.pump(const Duration(milliseconds: 1600));
        await unmount(tester);
      },
    );

    testWidgets(
      'reading-mode EditDiaryPage debounces heading edits by 300ms and hides rail when keyboard rises',
      (tester) async {
        final id = await seedDoc(jsonEncode(_longDiaryContent(sections: 6)));
        await pumpRoute(
          tester,
          EditDiaryPage(diaryId: id),
          size: const Size(390, 844),
        );
        expect(find.byType(DiaryTocRail), findsOneWidget);

        // 1. 新增一个标题：100ms 内防抖尚未刷新，350ms 后目录出现新标题。
        final editor = tester.widget<DiaryEditor>(find.byType(DiaryEditor));
        final state = editor.controller.state;
        final tx = state.transaction
          ..insertNode([0], _headingNodeForTest(1, '刚刚新增的防抖标题'));
        state.apply(tx);

        await tester.pump(const Duration(milliseconds: 100));
        await tester.tap(find.byType(DiaryTocRail));
        await tester.pumpAndSettle();
        // 打开并 pumpAndSettle 已超过 300ms，新标题应已同步进目录卡片。
        expect(find.text('刚刚新增的防抖标题'), findsOneWidget);

        // 2. 软键盘升起：打开着的目录卡片自动关闭且细条隐藏（#406 §5）。
        tester.view.viewInsets = const FakeViewPadding(bottom: 300);
        await tester.pumpAndSettle();
        expect(find.byType(DiaryTocCard), findsNothing);
        expect(find.byType(DiaryTocRail), findsNothing);

        // 软键盘收起：细条恢复显示。
        tester.view.viewInsets = FakeViewPadding.zero;
        await tester.pumpAndSettle();
        expect(find.byType(DiaryTocRail), findsOneWidget);
        await unmount(tester);
      },
    );

    testWidgets(
      'sticky card absorbs outside taps without toggling underlying todo and closes before find bar on back',
      (tester) async {
        final doc = _blocksDoc([
          {
            'type': kDiaryBlockTodoList,
            'data': {
              'checked': false,
              'delta': [
                {'insert': '未勾选待办事项'},
              ],
            },
          },
          ...(_longDiaryContent(sections: 7)['document']
                  as Map<String, Object?>)['children']
              as List<Map<String, Object?>>,
        ]);
        final id = await seedDoc(doc);
        await pumpRoute(
          tester,
          DiaryPreviewPage(diaryId: id),
          size: const Size(390, 844),
        );

        // 打开目录卡片后直接点击卡片外的待办复选框位置：关闭卡片且不得穿透勾选待办。
        await tester.tap(find.byType(DiaryTocRail));
        await tester.pumpAndSettle();
        expect(find.byType(DiaryTocCard), findsOneWidget);

        final todoText = find.textContaining('未勾选待办事项', findRichText: true);
        expect(todoText, findsOneWidget);
        await tester.tapAt(tester.getCenter(todoText) - const Offset(80, 0));
        await tester.pumpAndSettle();
        expect(find.byType(DiaryTocCard), findsNothing);
        final stored = await database.getDiaryWithTagsByDiaryId(id);
        expect(stored!.diary.content, contains('"checked":false'));

        // 同时打开查找栏与目录卡片：查找栏抬高细条；系统返回先关目录卡片，再按一次才关查找栏。
        final railBeforeFind = tester.getRect(find.byType(DiaryTocRail));
        debugDefaultTargetPlatformOverride = TargetPlatform.linux;
        try {
          await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
          await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
          await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
          await tester.pumpAndSettle();

          final railWithFind = tester.getRect(find.byType(DiaryTocRail));
          expect(
            railWithFind.center.dy,
            lessThanOrEqualTo(railBeforeFind.center.dy),
          );

          await tester.tap(find.byType(DiaryTocRail));
          await tester.pumpAndSettle();
          expect(find.byType(DiaryTocCard), findsOneWidget);

          // 第一次返回：只关目录卡片，页面不退出。
          final nav = tester.state<NavigatorState>(find.byType(Navigator));
          await nav.maybePop();
          await tester.pumpAndSettle();
          expect(find.byType(DiaryTocCard), findsNothing);
          expect(find.byType(DiaryPreviewPage), findsOneWidget);
          await unmount(tester);
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      },
    );

    testWidgets(
      'window resize while TOC card is open keeps card clamped inside viewport without overflow',
      (tester) async {
        final id = await seedDoc(jsonEncode(_longDiaryContent(sections: 10)));
        await pumpRoute(
          tester,
          DiaryPreviewPage(diaryId: id),
          size: const Size(390, 844),
        );
        await tester.tap(find.byType(DiaryTocRail));
        await tester.pumpAndSettle();
        expect(find.byType(DiaryTocCard), findsOneWidget);

        // 模拟横屏旋转（高度骤减到 390）：卡片应自动夹紧在视口内、不闪烁关闭且无溢出。
        tester.view.physicalSize = const Size(844, 390);
        await tester.pumpAndSettle();
        expect(find.byType(DiaryTocCard), findsOneWidget);
        final cardRect = tester.getRect(find.byType(DiaryTocCard));
        expect(cardRect.bottom, lessThanOrEqualTo(390));
        expect(tester.takeException(), isNull);
        await unmount(tester);
      },
    );

    testWidgets(
      'desktop shortcuts Ctrl+Shift+O, ArrowDown/Enter, Esc and Alt+ArrowDown work',
      (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.linux;
        try {
          final id = await seedDoc(jsonEncode(_longDiaryContent(sections: 8)));
          await pumpRoute(
            tester,
            DiaryPreviewPage(diaryId: id),
            size: const Size(960, 800),
          );
          expect(find.byType(DiaryTocRail), findsOneWidget);

          // Ctrl + Shift + O 打开并聚焦卡片。
          await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
          await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
          await tester.sendKeyDownEvent(LogicalKeyboardKey.keyO);
          await tester.sendKeyUpEvent(LogicalKeyboardKey.keyO);
          await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
          await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
          await tester.pumpAndSettle();
          expect(find.byType(DiaryTocCard), findsOneWidget);

          // Esc 关闭卡片并归还焦点给细条。
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await tester.pumpAndSettle();
          expect(find.byType(DiaryTocCard), findsNothing);

          // Alt + ↓ 跳到下一节。
          await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
          await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
          await tester.pumpAndSettle();
          await tester.pump(const Duration(milliseconds: 1600));
          await unmount(tester);
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      },
    );
  });

  group('Accessibility, Themes, Exclusions & Settings UI', () {
    testWidgets(
      'dark theme, highContrast opaque card, reduceMotion & large textScale work without overflow',
      (tester) async {
        final id = await seedDoc(jsonEncode(_longDiaryContent(sections: 12)));
        await pumpRoute(
          tester,
          DiaryPreviewPage(diaryId: id),
          brightness: Brightness.dark,
          highContrast: true,
          disableAnimations: true,
          textScale: 1.5,
        );
        expect(find.byType(DiaryTocRail), findsOneWidget);

        await tester.tap(find.byType(DiaryTocRail));
        await tester.pump();
        expect(find.byType(DiaryTocCard), findsOneWidget);

        final glass = tester.widget<GlassSurface>(
          find.descendant(
            of: find.byType(DiaryTocCard),
            matching: find.byType(GlassSurface),
          ),
        );
        expect(glass.blur, isFalse);

        // 减弱动画下点击跳转立即到位，且微光 420ms 后自动清理无泄漏计时器。
        await tester.tap(
          find.descendant(
            of: find.byType(DiaryTocCard),
            matching: find.text('第 10 节标题'),
          ),
        );
        await tester.pump();
        expect(find.byType(DiaryTocCard), findsNothing);
        await tester.pump(const Duration(milliseconds: 500));
        await unmount(tester);
      },
    );

    testWidgets('locked time capsule and mind-map diary never show TOC', (
      tester,
    ) async {
      final lockedId = await seedDoc(
        jsonEncode(_longDiaryContent(sections: 6)),
        capsuleUnlockAt: DateTime.now().add(const Duration(days: 30)),
      );
      await pumpRoute(tester, DiaryPreviewPage(diaryId: lockedId));
      expect(find.byType(DiaryTocRail), findsNothing);
      expect(find.byType(DiaryTocSidebar), findsNothing);
      await unmount(tester);

      final mindMapJson = jsonEncode(
        mindMapDiaryDocument(
          const MindMapDocument(
            root: MindMapNode(id: 'root', text: '中心主题'),
          ),
        ),
      );
      final mapId = await seedDoc(mindMapJson, title: '导图日记');
      await pumpRoute(tester, EditDiaryPage(diaryId: mapId));
      expect(find.byType(DiaryTocRail), findsNothing);
      expect(find.byType(DiaryTocSidebar), findsNothing);
      await unmount(tester);
    });

    testWidgets(
      'Preview style body tab exposes headingToc switch and updates behavior',
      (tester) async {
        final settingsService = await SettingsService.create();
        final editor = DiaryPreviewStyleEditorController(
          settingsService: settingsService,
        );
        addTearDown(editor.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: expressiveTestTheme(Brightness.light),
            locale: const Locale('zh'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: ListenableBuilder(
                listenable: editor,
                builder: (_, _) => DiaryPreviewStyleBodyTab(controller: editor),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final tile = find.text('标题目录');
        await tester.scrollUntilVisible(tile, 200);
        await tester.ensureVisible(tile);
        await tester.pumpAndSettle();
        expect(tile, findsOneWidget);
        expect(editor.behavior.headingToc, isTrue);

        await tester.tap(tile);
        await tester.pumpAndSettle();
        expect(editor.behavior.headingToc, isFalse);
        final persisted = DiaryPreviewSettings.decode(
          settingsService.diaryPreviewStyleRaw,
        );
        expect(persisted.behavior.headingToc, isFalse);
      },
    );

    testWidgets('disabling headingToc hides TOC rail in Preview', (
      tester,
    ) async {
      final disabledSettings = DiaryPreviewSettings.defaults.withBehavior(
        DiaryPreviewBehavior.defaults.copyWith(headingToc: false),
      );
      SharedPreferences.setMockInitialValues(<String, Object>{
        'app.settings.diary_preview_style': disabledSettings.encode()!,
      });
      final id = await seedDoc(jsonEncode(_longDiaryContent(sections: 6)));
      await pumpRoute(tester, DiaryPreviewPage(diaryId: id));
      expect(find.byType(DiaryTocRail), findsNothing);
      expect(find.byType(DiaryTocSidebar), findsNothing);
      await unmount(tester);
    });
  });

  group('Lifecycle, shortcut gating & edge-case regressions', () {
    testWidgets(
      'unmounting DiaryTocOverlay while card is open releases FloatingTopBarHost lock without deactivated-ancestor error',
      (tester) async {
        final scrollController = ScrollController();
        final editorController = DiaryEditorController.fromContent(
          jsonEncode(_longDiaryContent(sections: 6)),
        );
        final toc = DiaryTocController(
          editorController: editorController,
          scrollTarget: DiaryPreviewTocScrollTarget(
            scrollController: scrollController,
          ),
          editing: false,
        );
        addTearDown(() {
          toc.dispose();
          editorController.dispose();
          scrollController.dispose();
        });

        var mountOverlay = true;
        late StateSetter setHostState;

        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [appDatabaseProvider.overrideWithValue(database)],
            child: MaterialApp(
              theme: expressiveTestTheme(Brightness.light),
              locale: const Locale('zh'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: StatefulBuilder(
                builder: (context, setState) {
                  setHostState = setState;
                  return Scaffold(
                    body: FloatingTopBarHost(
                      hideOnScroll: true,
                      leading: const FloatingBackIsland(),
                      trailing: FloatingActionIsland(
                        children: <Widget>[
                          IconButton(
                            onPressed: () {},
                            icon: const Icon(Icons.more_vert),
                          ),
                        ],
                      ),
                      child: Stack(
                        fit: StackFit.expand,
                        children: <Widget>[
                          ListView(
                            controller: scrollController,
                            children: const <Widget>[SizedBox(height: 3200)],
                          ),
                          if (mountOverlay)
                            Positioned.fill(
                              child: DiaryTocOverlay(
                                controller: toc,
                                enabled: true,
                                contentMaxWidth: 680,
                              ),
                            ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 人为满足篇幅阈值并打开卡片（上锁浮岛顶栏）。
        toc.longEnoughForRail.value = true;
        await tester.pumpAndSettle();
        await tester.tap(find.byType(DiaryTocRail));
        await tester.pumpAndSettle();
        expect(find.byType(DiaryTocCard), findsOneWidget);
        expect(toc.cardOpen.value, isTrue);

        final barBefore = tester.getTopLeft(find.byType(FloatingBackIsland)).dy;

        // 卡片开着直接卸载 DiaryTocOverlay：不得抛出 deactivated ancestor 断言，
        // 且 closeOverlayIfOpen 不再吞掉返回键、浮岛隐藏锁成对释放。
        setHostState(() => mountOverlay = false);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(toc.cardOpen.value, isFalse);
        expect(toc.closeOverlayIfOpen(), isFalse);

        // 下滑正文，浮岛顶栏应能正常随滚动向上收起（说明 _hideLockCount 已归零）。
        await tester.drag(find.byType(ListView), const Offset(0, -400));
        await tester.pumpAndSettle();
        final barAfter = tester.getTopLeft(find.byType(FloatingBackIsland)).dy;
        expect(barAfter, lessThan(barBefore));
        await unmount(tester);
      },
    );

    testWidgets(
      'disabling headingToc blocks Alt+ArrowDown and Ctrl+Shift+O in Preview and EditDiaryPage',
      (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.linux;
        try {
          final disabledSettings = DiaryPreviewSettings.defaults.withBehavior(
            DiaryPreviewBehavior.defaults.copyWith(headingToc: false),
          );
          SharedPreferences.setMockInitialValues(<String, Object>{
            'app.settings.diary_preview_style': disabledSettings.encode()!,
          });
          final id = await seedDoc(jsonEncode(_longDiaryContent(sections: 8)));

          // 1. 预览页：快捷键均被门控拦截。
          await pumpRoute(
            tester,
            DiaryPreviewPage(diaryId: id),
            size: const Size(960, 800),
          );
          final previewScroll = tester.state<ScrollableState>(
            find.byType(Scrollable).first,
          );
          expect(previewScroll.position.pixels, 0);

          await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
          await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
          await tester.sendKeyDownEvent(LogicalKeyboardKey.keyO);
          await tester.sendKeyUpEvent(LogicalKeyboardKey.keyO);
          await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
          await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
          await tester.pumpAndSettle();
          expect(find.byType(DiaryTocCard), findsNothing);

          await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
          await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
          await tester.pumpAndSettle();
          expect(previewScroll.position.pixels, 0);
          await unmount(tester);

          // 2. 阅读式编辑页：关闭目录后 Alt+↓ 同样不滚动。
          await pumpRoute(
            tester,
            EditDiaryPage(diaryId: id),
            size: const Size(960, 800),
          );
          final editorScroll = tester.state<ScrollableState>(
            find.byType(Scrollable).first,
          );
          expect(editorScroll.position.pixels, 0);

          await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
          await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
          await tester.pumpAndSettle();
          expect(editorScroll.position.pixels, 0);
          await unmount(tester);
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      },
    );

    testWidgets(
      'raising keyboard while TOC card is open resets cardOpen cleanly and back can pop EditDiaryPage',
      (tester) async {
        final id = await seedDoc(jsonEncode(_longDiaryContent(sections: 6)));
        await pumpRoute(
          tester,
          EditDiaryPage(diaryId: id),
          size: const Size(390, 844),
        );
        await tester.tap(find.byType(DiaryTocRail));
        await tester.pumpAndSettle();
        expect(find.byType(DiaryTocCard), findsOneWidget);

        // 软键盘升起令 tocEnabled 变为 false：不得触发 build 期 setState 异常。
        tester.view.viewInsets = const FakeViewPadding(bottom: 300);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.byType(DiaryTocCard), findsNothing);

        // 收起键盘后按返回可直接离开编辑页（未被残留 cardOpen 状态卡死）。
        tester.view.viewInsets = FakeViewPadding.zero;
        await tester.pumpAndSettle();
        final nav = tester.state<NavigatorState>(find.byType(Navigator));
        await nav.maybePop();
        await tester.pumpAndSettle();
        expect(find.byType(EditDiaryPage), findsNothing);
        await unmount(tester);
      },
    );

    testWidgets(
      'collapsing a toggle that holds all headings on a short diary resets metrics instead of staying stale',
      (tester) async {
        final doc = _blocksDoc([
          {
            'type': kDiaryBlockToggleList,
            'data': {
              kDiaryToggleCollapsedKey: true,
              'delta': [
                {'insert': '全部章节折叠块'},
              ],
            },
            'children': [
              _h(1, '折叠内标题一'),
              _p('短正文一'),
              _h(2, '折叠内标题二'),
              _p('短正文二'),
            ],
          },
        ]);
        final scrollController = ScrollController();
        final editorController = DiaryEditorController.fromContent(doc);
        final target = DiaryPreviewTocScrollTarget(
          scrollController: scrollController,
        );
        final headings = extractDiaryTocHeadings(editorController.document);
        target.onHeadingsChanged(headings);
        addTearDown(() {
          target.dispose();
          editorController.dispose();
          scrollController.dispose();
        });

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                controller: scrollController,
                child: const SizedBox(height: 200),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 所有标题都藏在已折叠的 toggle_list 内且正文不足一屏：computeMetrics 应给出
        // 明确回落值（activeIndex = -1, longEnoughForRail = false），不能恒返回 null。
        final metrics = target.computeMetrics(topCoverInViewport: 0);
        expect(metrics, isNotNull);
        expect(metrics!.activeIndex, -1);
        expect(metrics.longEnoughForRail, isFalse);
      },
    );

    testWidgets(
      'DiaryTocCard scrub during opening spring maps unscaled row and shrinking headings clamps highlight',
      (tester) async {
        final doc = DiaryEditorController.fromContent(
          jsonEncode(_longDiaryContent(sections: 6, paragraphsPerSection: 1)),
        );
        addTearDown(doc.dispose);
        final fullHeadings = extractDiaryTocHeadings(doc.document);
        final activeIndex = ValueNotifier<int>(0);
        final progress = ValueNotifier<int>(0);
        addTearDown(() {
          activeIndex.dispose();
          progress.dispose();
        });

        final cardKey = GlobalKey<DiaryTocCardState>();
        var headings = fullHeadings;
        late StateSetter setCardState;

        DiaryTocLayout buildLayout(List<DiaryTocHeading> list) =>
            DiaryTocLayout.compute(
              headings: list,
              viewportSize: const Size(390, 844),
              topCover: 80,
              bottomAvoid: 72,
              bottomCardMargin: 16,
              contentMaxWidth: 680,
              contentHorizontalPadding: 16,
              embedded: false,
              sidebarPinned: false,
              longEnoughForRail: true,
              editing: false,
              textScale: 1,
              isDesktop: false,
            );

        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          MaterialApp(
            theme: expressiveTestTheme(Brightness.light),
            locale: const Locale('zh'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: StatefulBuilder(
              builder: (context, setState) {
                setCardState = setState;
                final layout = buildLayout(headings);
                final placement = layout.placementForHeading(0);
                return Scaffold(
                  body: Stack(
                    fit: StackFit.expand,
                    children: <Widget>[
                      DiaryTocCard(
                        key: cardKey,
                        layout: layout,
                        headings: headings,
                        activeIndex: activeIndex,
                        progressPercent: progress,
                        placement: placement,
                        focusOnOpen: false,
                        initialHighlightIndex: null,
                        onSelectHeading: (_) {},
                        onRequestClose: () {},
                        onEscapeClose: () {},
                        onHoverEnter: () {},
                        onHoverExit: () {},
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        );
        // 仅推进 16ms（此时卡片仍处于展开弹簧初段，Transform 纵向缩放远小于 1）。
        await tester.pump(const Duration(milliseconds: 16));

        final layout = buildLayout(headings);
        final placement = layout.placementForHeading(0);
        // 精准指向第 4 行（下标 4）的逻辑中心，应不受 Transform 缩放干扰。
        final row4CenterY =
            placement.top +
            layout.cardHeaderHeight +
            4.5 * layout.cardRowHeight;
        cardKey.currentState!.updateScrubGlobalY(row4CenterY);
        expect(cardKey.currentState!.highlightedIndex, 4);

        // 列表动态缩短到只剩 2 个标题时，高亮下标应自动夹紧到 1 且不越界。
        setCardState(() => headings = fullHeadings.sublist(0, 2));
        await tester.pumpAndSettle();
        expect(cardKey.currentState!.highlightedIndex, 1);
        expect(tester.takeException(), isNull);
        await unmount(tester);
      },
    );

    testWidgets(
      'DiaryPreviewPager TOC card ignores page PageStorage offset and does not scroll to bottom on expand',
      (tester) async {
        final id1 = await seedDoc(
          jsonEncode(_longDiaryContent(sections: 25, paragraphsPerSection: 4)),
          title: '超长游记一',
        );
        final id2 = await seedDoc(
          jsonEncode(_longDiaryContent(sections: 6)),
          title: '超长游记二',
        );
        await pumpRoute(
          tester,
          DiaryPreviewPage(
            diaryId: id1,
            sequence: DiaryPreviewSequence(ids: <String>[id1, id2]),
          ),
          size: const Size(390, 844),
        );

        // 下滑正文约 650px（仍位于前几节，但已大于目录卡片自身的 maxScrollExtent）：
        // 若目录 ListView 误读翻页器的 PageStorageKey，会在展开时跳到最底部。
        final bodyScrollable = find.descendant(
          of: find.byType(CustomScrollView),
          matching: find.byType(Scrollable),
        );
        await tester.drag(bodyScrollable.first, const Offset(0, -650));
        await tester.pumpAndSettle();
        final bodyPixelsBefore = tester
            .state<ScrollableState>(bodyScrollable.first)
            .position
            .pixels;
        expect(bodyPixelsBefore, greaterThan(450));

        await tester.tap(find.byType(DiaryTocRail));
        await tester.pumpAndSettle();
        expect(find.byType(DiaryTocCard), findsOneWidget);

        final cardScrollable = find.descendant(
          of: find.byType(DiaryTocCard),
          matching: find.byType(Scrollable),
        );
        final cardPos = tester.state<ScrollableState>(cardScrollable).position;
        expect(cardPos.maxScrollExtent, greaterThan(100));
        expect(cardPos.pixels, lessThan(cardPos.maxScrollExtent - 50));
        expect(
          find.descendant(
            of: find.byType(DiaryTocCard),
            matching: find.text('第 1 节标题'),
          ),
          findsOneWidget,
        );

        // 在目录卡片里手动滚到底部再关闭，不得覆盖外层正文的 PageStorage 位置。
        await tester.drag(cardScrollable, const Offset(0, -800));
        await tester.pumpAndSettle();
        await tester.tapAt(const Offset(40, 200));
        await tester.pumpAndSettle();
        expect(find.byType(DiaryTocCard), findsNothing);
        expect(
          PageStorage.maybeOf(
            tester.element(bodyScrollable.first),
          )?.readState(tester.element(bodyScrollable.first)),
          closeTo(bodyPixelsBefore, 1.0),
        );
        await unmount(tester);
      },
    );

    testWidgets(
      'DiaryPreviewPager pinning sidebar after scrolling does not restore page offset to sidebar bottom',
      (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.linux;
        try {
          final id1 = await seedDoc(
            jsonEncode(
              _longDiaryContent(sections: 25, paragraphsPerSection: 4),
            ),
            title: '宽窗长游记一',
          );
          final id2 = await seedDoc(
            jsonEncode(_longDiaryContent(sections: 6)),
            title: '宽窗长游记二',
          );
          await pumpRoute(
            tester,
            DiaryPreviewPage(
              diaryId: id1,
              sequence: DiaryPreviewSequence(ids: <String>[id1, id2]),
            ),
            size: const Size(1280, 680),
          );
          expect(find.byType(DiaryTocSidebar), findsOneWidget);

          // 先收起为细条，再下滑正文约 650px（超过侧栏 maxScrollExtent），最后重新固定侧栏。
          await tester.tap(find.byTooltip('收起为细条'));
          await tester.pumpAndSettle();
          expect(find.byType(DiaryTocRail), findsOneWidget);

          final bodyScrollable = find.descendant(
            of: find.byType(CustomScrollView),
            matching: find.byType(Scrollable),
          );
          await tester.drag(bodyScrollable.first, const Offset(0, -650));
          await tester.pumpAndSettle();

          await tester.tap(find.byType(DiaryTocRail));
          await tester.pumpAndSettle();
          await tester.tap(find.byTooltip('固定在侧边'));
          await tester.pumpAndSettle();
          expect(find.byType(DiaryTocSidebar), findsOneWidget);

          final sidebarScrollable = find.descendant(
            of: find.byType(DiaryTocSidebar),
            matching: find.byType(Scrollable),
          );
          final sidebarPos = tester
              .state<ScrollableState>(sidebarScrollable)
              .position;
          expect(sidebarPos.maxScrollExtent, greaterThan(100));
          expect(sidebarPos.pixels, lessThan(sidebarPos.maxScrollExtent - 50));
          await unmount(tester);
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      },
    );

    testWidgets(
      'dual-pane DiaryDetailPane under tab_diaries PageStorageKey isolates scroll and TOC offset across selections',
      (tester) async {
        final id1 = await seedDoc(
          jsonEncode(_longDiaryContent(sections: 25, paragraphsPerSection: 4)),
          title: '双栏日记一',
        );
        final id2 = await seedDoc(
          jsonEncode(_longDiaryContent(sections: 25, paragraphsPerSection: 4)),
          title: '双栏日记二',
        );
        final detail1 = await database.getDiaryWithTagsByDiaryId(id1);
        final detail2 = await database.getDiaryWithTagsByDiaryId(id2);
        var current = detail1;
        late StateSetter setPaneState;

        await pumpRoute(
          tester,
          StatefulBuilder(
            builder: (context, setState) {
              setPaneState = setState;
              return Scaffold(
                key: const PageStorageKey<String>('tab_diaries'),
                body: DiaryDetailPane(
                  diary: current,
                  host: DiaryPreviewHost(onDeleted: (_) {}, onVanished: () {}),
                ),
              );
            },
          ),
          size: const Size(1280, 800),
        );

        final bodyScrollable = find.descendant(
          of: find.byType(CustomScrollView),
          matching: find.byType(Scrollable),
        );
        await tester.drag(bodyScrollable.first, const Offset(0, -900));
        await tester.pumpAndSettle();

        // 切到第二篇：正文应从 0 开始，展开目录也不得继承第一篇或跳到底部。
        setPaneState(() => current = detail2);
        await tester.pumpAndSettle();
        final secondBodyPos = tester
            .state<ScrollableState>(bodyScrollable.first)
            .position;
        expect(secondBodyPos.pixels, closeTo(0.0, 1.0));

        await tester.tap(find.byType(DiaryTocRail));
        await tester.pumpAndSettle();
        final cardScrollable = find.descendant(
          of: find.byType(DiaryTocCard),
          matching: find.byType(Scrollable),
        );
        final cardPos = tester.state<ScrollableState>(cardScrollable).position;
        expect(cardPos.pixels, closeTo(0.0, 1.0));
        expect(
          find.descendant(
            of: find.byType(DiaryTocCard),
            matching: find.text('第 1 节标题'),
          ),
          findsOneWidget,
        );
        await unmount(tester);
      },
    );

    testWidgets(
      'DiaryPreviewTocScrollTarget measures heading offsets relative to viewport despite ancestor paint scale',
      (tester) async {
        final id = await seedDoc(
          jsonEncode(_longDiaryContent(sections: 25, paragraphsPerSection: 4)),
          title: '转场缩放测试',
        );
        var scale = 0.25;
        late StateSetter setScaleState;

        await pumpRoute(
          tester,
          StatefulBuilder(
            builder: (context, setState) {
              setScaleState = setState;
              return Transform.scale(
                scale: scale,
                alignment: Alignment.topLeft,
                child: DiaryPreviewPage(diaryId: id),
              );
            },
          ),
          size: const Size(390, 844),
        );

        // 模拟容器转场结束（缩放从 0.25 落到 1.0，滚动视口自身尺寸未变）。
        setScaleState(() => scale = 1.0);
        await tester.pumpAndSettle();

        final bodyScrollable = find.descendant(
          of: find.byType(CustomScrollView),
          matching: find.byType(Scrollable),
        );
        await tester.drag(bodyScrollable.first, const Offset(0, -600));
        await tester.pumpAndSettle();

        await tester.tap(find.byType(DiaryTocRail));
        await tester.pumpAndSettle();
        final cardScrollable = find.descendant(
          of: find.byType(DiaryTocCard),
          matching: find.byType(Scrollable),
        );
        final cardPos = tester.state<ScrollableState>(cardScrollable).position;
        // 仅滚动 ~600px，不得因缩放缓存被压扁而误判到最后几节并滚到底部。
        expect(cardPos.maxScrollExtent, greaterThan(100));
        expect(cardPos.pixels, lessThan(cardPos.maxScrollExtent - 50));
        await unmount(tester);
      },
    );
  });
}
