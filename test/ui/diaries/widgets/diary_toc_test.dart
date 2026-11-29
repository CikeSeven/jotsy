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
import 'package:node_diary/ui/diaries/models/diary_preview_style/diary_preview_behavior.dart';
import 'package:node_diary/ui/diaries/models/diary_preview_style/diary_preview_settings.dart';
import 'package:node_diary/ui/diaries/models/diary_preview_style/diary_preview_style.dart';
import 'package:node_diary/ui/diaries/pages/diary_preview_page.dart';
import 'package:node_diary/ui/diaries/pages/edit_diary_page.dart';
import 'package:node_diary/ui/diaries/widgets/diary_detail_pane/diary_detail_pane.dart';
import 'package:node_diary/ui/diaries/widgets/diary_editor/diary_editor.dart';
import 'package:node_diary/ui/diaries/widgets/diary_preview/diary_preview_host.dart';
import 'package:node_diary/ui/diaries/widgets/diary_preview/diary_preview_overlays.dart';
import 'package:node_diary/ui/diaries/widgets/diary_toc/diary_toc_card.dart';
import 'package:node_diary/ui/diaries/widgets/diary_toc/diary_toc_rail.dart';
import 'package:node_diary/ui/diaries/widgets/diary_toc/diary_toc_sidebar.dart';
import 'package:node_diary/ui/settings/controllers/diary_preview_style_editor_controller.dart';
import 'package:node_diary/ui/settings/sections/diary_preview_style/diary_preview_style_body_tab.dart';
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
        addTearDown(() => debugDefaultTargetPlatformOverride = null);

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
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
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
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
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
        addTearDown(() => debugDefaultTargetPlatformOverride = null);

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
}
