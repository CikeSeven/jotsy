import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/services/app_service.dart';
import 'package:node_diary/core/services/settings_service.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/diaries/models/diary_card_style/diary_card_style.dart';
import 'package:node_diary/ui/diaries/models/diary_card_style/diary_card_style_settings.dart';
import 'package:node_diary/ui/diaries/pages/diaries_page.dart';
import 'package:node_diary/ui/diaries/providers/diary_draft_providers.dart';
import 'package:node_diary/ui/diaries/providers/diary_filters.dart';
import 'package:node_diary/ui/diaries/providers/diary_timeline_provider.dart';
import 'package:node_diary/ui/diaries/sections/diary_head_section.dart';
import 'package:node_diary/ui/diaries/sections/diary_timeline_section.dart';
import 'package:node_diary/ui/diaries/widgets/diary_timeline/timeline_post_card.dart';
import 'package:node_diary/ui/diaries/widgets/diary_timeline/timeline_sticky_anchor.dart';
import 'package:node_diary/ui/diaries/widgets/diary_timeline/timeline_top_rows.dart';
import 'package:node_diary/ui/notebooks/providers/notebook_providers.dart';
import 'package:node_diary/ui/notebooks/viewmodels/notebook_view.dart';
import 'package:node_diary/ui/notebooks/widgets/notebook_switcher_chip.dart';
import 'package:node_diary/ui/widgets/fast_scroller/fast_scroller_parts.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../support/expressive_test_theme.dart';

List<DiaryWithTags> _makeDiaries(int count) {
  final base = DateTime(2026, 12, 5, 21, 0);
  const sampleTag = Tag(id: 1, name: '日常', color: 0xFF5B8DEF);
  return List<DiaryWithTags>.generate(count, (int i) {
    final at = base.subtract(Duration(days: i));
    return DiaryWithTags(
      diary: Diary(
        id: i + 1,
        diaryId: 'd_$i',
        title: 'Entry $i',
        content: '',
        contentText: 'Body text for entry $i across multiple timeline days.',
        createdAt: at,
        updatedAt: at,
        isArchived: false,
        isPinned: i == 0 || i == 10,
        isDeleted: false,
        metadata: '{}',
      ),
      tags: const <Tag>[sampleTag],
    );
  });
}

Future<AppDatabase> _pumpTimelinePage(
  WidgetTester tester, {
  required DiarySortMode sortMode,
  required List<DiaryWithTags> diariesDesc,
  Brightness brightness = Brightness.light,
}) async {
  tester.view.physicalSize = const Size(390, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  SharedPreferences.setMockInitialValues(const <String, Object>{});
  final settings = await SettingsService.create();
  await settings.setDiaryLayoutModeRaw(DiaryLayoutMode.timeline.name);
  await settings.setDiarySortModeRaw(sortMode.name);
  await settings.setDiaryCardStyleRaw(
    const DiaryCardStyleSettings(
      timelineStyle: DiaryTimelineStyle(halo: false),
    ).encode(),
  );

  final db = AppDatabase.forTesting(NativeDatabase.memory());
  addTearDown(db.close);

  final pinned = diariesDesc.where((d) => d.diary.isPinned).toList();
  final theme = expressiveTestTheme(
    brightness,
  ).copyWith(platform: TargetPlatform.android);

  const sampleTag = Tag(id: 1, name: '日常', color: 0xFF5B8DEF);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        settingsServiceProvider.overrideWith((ref) async => settings),
        diaryDraftCountProvider.overrideWith((ref) => Stream.value(0)),
        notebooksProvider.overrideWith(
          (ref) => Stream.value(const <NotebookView>[]),
        ),
        // 提供一个标签，使顶部的“全部日记”日记本切换胶囊 + 标签行保持真实可见，
        // 从而验证吸顶日期锚跟随日记本行一起移动且永不重叠。
        tagListProvider.overrideWith(
          (ref) => Stream.value(const <Tag>[sampleTag]),
        ),
        pinnedDiariesProvider.overrideWith(
          (ref, query) => Stream.value(pinned.take(query.limit).toList()),
        ),
        pagedDiariesProvider.overrideWith((ref, query) {
          final slice = diariesDesc.take(query.limit).toList(growable: false);
          return Stream.value(
            PagedDiariesResult(
              items: slice,
              limit: query.limit,
              hasMore: diariesDesc.length > slice.length,
            ),
          );
        }),
        diaryTimelineProvider.overrideWith((ref, query) {
          final ordered =
              query.sortMode.direction == DiarySortDirection.ascending
              ? diariesDesc.reversed
              : diariesDesc;
          return Stream.value(<DiaryTimelineEntry>[
            for (final item in ordered)
              DiaryTimelineEntry(
                diaryId: item.diary.diaryId,
                isPinned: item.diary.isPinned,
                createdAt: item.diary.createdAt,
                updatedAt: item.diary.updatedAt,
                title: item.diary.title,
              ),
          ]);
        }),
      ],
      child: MaterialApp(
        theme: theme,
        locale: const Locale('zh'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: DiariesPage(pageBackgroundColor: theme.colorScheme.surface),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return db;
}

ScrollPosition _scrollPosition(WidgetTester tester) => tester
    .state<ScrollableState>(
      find
          .descendant(
            of: find.byType(CustomScrollView),
            matching: find.byType(Scrollable),
          )
          .first,
    )
    .position;

Future<void> _unmount(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(Duration.zero);
}

void main() {
  testWidgets(
    'newest-first: sticky anchor moves in lockstep below notebook row and back-to-today only appears after scrolling back up',
    (WidgetTester tester) async {
      final diaries = _makeDiaries(45);
      await _pumpTimelinePage(
        tester,
        sortMode: DiarySortMode.createdDesc,
        diariesDesc: diaries,
      );

      final scrollView = tester.widget<CustomScrollView>(
        find.byType(CustomScrollView),
      );
      expect(scrollView.reverse, isFalse);

      // 初始位置在顶部，置顶横条可见，“回到今天”隐藏。
      expect(find.byType(TimelinePinnedStrip), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('timeline_back_to_today')),
        findsNothing,
      );

      // 一路向下滚超过 2 屏（远离今天）：刊头收起，不常驻显示“回到今天”。
      final pos = _scrollPosition(tester);
      for (var i = 0; i < 6; i += 1) {
        await tester.drag(find.byType(CustomScrollView), const Offset(0, -420));
        await tester.pump();
      }
      await tester.pumpAndSettle();
      expect(pos.pixels, greaterThan(1200));
      expect(
        find.byKey(const ValueKey<String>('timeline_back_to_today')),
        findsNothing,
      );

      final stickyFinder = find.byType(TimelineStickyAnchor);
      final chipFinder = find.byType(NotebookSwitcherChip);
      expect(stickyFinder, findsOneWidget);
      expect(chipFinder, findsOneWidget);
      final chipBottomCollapsed = tester.getBottomLeft(chipFinder).dy;
      final stickyTopCollapsed = tester.getTopLeft(stickyFinder).dy;
      expect(
        stickyTopCollapsed,
        greaterThanOrEqualTo(chipBottomCollapsed),
        reason: 'Collapsed header: sticky anchor must sit below notebook row',
      );
      final collapsedGap = stickyTopCollapsed - chipBottomCollapsed;

      // 朝今天方向（向上）逐帧拖动 220dp（模拟真实手指滑动，触发浮动刊头滑出）：
      // 日记本行与吸顶日期锚同步下移、间距保持一致且绝不重叠，同时“回到今天”出现。
      final dragUp = await tester.startGesture(
        tester.getCenter(find.byType(CustomScrollView)),
      );
      for (var step = 0; step < 5; step += 1) {
        await dragUp.moveBy(const Offset(0, 44));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await dragUp.up();
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('timeline_back_to_today')),
        findsOneWidget,
      );
      final chipBottomExpanded = tester.getBottomLeft(chipFinder).dy;
      final stickyTopExpanded = tester.getTopLeft(stickyFinder).dy;
      expect(
        chipBottomExpanded,
        greaterThan(chipBottomCollapsed + 20),
        reason: 'Notebook row should slide down when header reveals',
      );
      expect(
        stickyTopExpanded,
        greaterThanOrEqualTo(chipBottomExpanded),
        reason: 'Expanded header: sticky anchor must sit below notebook row',
      );
      expect(
        (stickyTopExpanded - chipBottomExpanded - collapsedGap).abs(),
        lessThanOrEqualTo(1.5),
        reason:
            'Sticky anchor must move together with notebook row in lockstep',
      );

      // 点“回到今天”平滑回顶，置顶横条稳定在顶部可见且不闪空。
      await tester.tap(
        find.byKey(const ValueKey<String>('timeline_back_to_today')),
      );
      await tester.pumpAndSettle();
      expect(pos.pixels, lessThanOrEqualTo(1));
      expect(find.byType(TimelinePinnedStrip), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('timeline_back_to_today')),
        findsNothing,
      );

      await _unmount(tester);
    },
  );

  testWidgets(
    'oldest-first: reverses timeline layout, lands at bottom (today), moves sticky anchor with notebook row, and back-to-today scrolls down to bottom',
    (WidgetTester tester) async {
      final diaries = _makeDiaries(45);
      await _pumpTimelinePage(
        tester,
        sortMode: DiarySortMode.createdAsc,
        diariesDesc: diaries,
      );

      final scrollView = tester.widget<CustomScrollView>(
        find.byType(CustomScrollView),
      );
      expect(scrollView.reverse, isTrue);

      final pos = _scrollPosition(tester);
      // 默认停在列表最底部（偏移 0 即今天所在端），最新日记、此刻与置顶都在底部。
      expect(pos.pixels, 0);
      final latestCardTitle = find.descendant(
        of: find.byType(TimelinePostCard),
        matching: find.text('Entry 0'),
      );
      expect(latestCardTitle, findsOneWidget);
      expect(find.byType(TimelineComposerRowWidget), findsOneWidget);
      expect(find.byType(TimelinePinnedStrip), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('timeline_back_to_today')),
        findsNothing,
      );

      // 视觉上置顶横条在此刻下方，此刻在最新日记下方。
      final entryBottom = tester.getBottomLeft(latestCardTitle).dy;
      final composerTop = tester
          .getTopLeft(find.byType(TimelineComposerRowWidget))
          .dy;
      final pinnedTop = tester.getTopLeft(find.byType(TimelinePinnedStrip)).dy;
      expect(composerTop, greaterThanOrEqualTo(entryBottom - 4));
      expect(pinnedTop, greaterThanOrEqualTo(composerTop));

      // 向上滚入历史（手指下滑，pixels 增大）：不常驻显示“回到今天”。
      for (var i = 0; i < 6; i += 1) {
        await tester.drag(find.byType(CustomScrollView), const Offset(0, 420));
        await tester.pump();
      }
      await tester.pumpAndSettle();
      expect(pos.pixels, greaterThan(1200));
      expect(
        find.byKey(const ValueKey<String>('timeline_back_to_today')),
        findsNothing,
      );

      final stickyFinder = find.byType(TimelineStickyAnchor);
      final chipFinder = find.byType(NotebookSwitcherChip);
      expect(stickyFinder, findsOneWidget);
      expect(chipFinder, findsOneWidget);
      final chipBottomCollapsed = tester.getBottomLeft(chipFinder).dy;
      final stickyTopCollapsed = tester.getTopLeft(stickyFinder).dy;
      expect(stickyTopCollapsed, greaterThanOrEqualTo(chipBottomCollapsed));
      final collapsedGap = stickyTopCollapsed - chipBottomCollapsed;

      // 朝今天方向（向下，手指上滑）滚动超过 120dp：顶栏滑出，吸顶锚随日记本行
      // 同步下移不重叠，同时显示朝下箭头的“回到今天”。
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -220));
      await tester.pumpAndSettle();

      final backTodayFinder = find.byKey(
        const ValueKey<String>('timeline_back_to_today'),
      );
      expect(backTodayFinder, findsOneWidget);
      final backIcon = tester.widget<FaIcon>(
        find.descendant(of: backTodayFinder, matching: find.byType(FaIcon)),
      );
      expect(backIcon.icon, FontAwesomeIcons.arrowDown.data);

      final chipBottomExpanded = tester.getBottomLeft(chipFinder).dy;
      final stickyTopExpanded = tester.getTopLeft(stickyFinder).dy;
      expect(chipBottomExpanded, greaterThan(chipBottomCollapsed + 20));
      expect(stickyTopExpanded, greaterThanOrEqualTo(chipBottomExpanded));
      expect(
        (stickyTopExpanded - chipBottomExpanded - collapsedGap).abs(),
        lessThanOrEqualTo(1.5),
      );

      // 点“回到今天”回到列表最底部（偏移 0，今天），而不是滚到最早。
      await tester.tap(backTodayFinder);
      await tester.pumpAndSettle();
      expect(pos.pixels, lessThanOrEqualTo(1));
      expect(latestCardTitle, findsOneWidget);
      expect(find.byType(TimelinePinnedStrip), findsOneWidget);

      await _unmount(tester);
    },
  );

  testWidgets(
    'fast scrollbar in newest-first timeline loads all pages and reaches the final diary',
    (WidgetTester tester) async {
      final diaries = _makeDiaries(60);
      await _pumpTimelinePage(
        tester,
        sortMode: DiarySortMode.createdDesc,
        diariesDesc: diaries,
      );

      // 先轻滑一段让快速滚动条滑入并订阅完整时间轴。
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -240));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      final thumbFinder = find.byType(FastScrollThumb);
      expect(thumbFinder, findsOneWidget);

      final start = tester.getCenter(thumbFinder);
      final gesture = await tester.startGesture(start);
      await tester.pump();
      // 沿轨道一口气拖到最底端。
      const steps = 12;
      final dy = (740 - start.dy) / steps;
      for (var i = 0; i < steps; i += 1) {
        await gesture.moveBy(Offset(0, dy));
        await tester.pump(const Duration(milliseconds: 24));
      }
      await gesture.up();
      for (var i = 0; i < 40; i += 1) {
        await tester.pump(const Duration(milliseconds: 24));
      }
      await tester.pumpAndSettle();

      // 应已把 60 篇全部加载并抵达最末尾（Entry 59 可见），不再半途停住。
      expect(find.text('Entry 59'), findsOneWidget);
      final pos = _scrollPosition(tester);
      expect(pos.pixels, greaterThan(pos.maxScrollExtent - 40));

      await _unmount(tester);
    },
  );

  testWidgets(
    'fast scrollbar in oldest-first timeline loads all pages and reaches the earliest diary at top',
    (WidgetTester tester) async {
      final diaries = _makeDiaries(60);
      await _pumpTimelinePage(
        tester,
        sortMode: DiarySortMode.createdAsc,
        diariesDesc: diaries,
      );

      // 先向上轻滑一段让快速滚动条出现。
      await tester.drag(find.byType(CustomScrollView), const Offset(0, 240));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      final thumbFinder = find.byType(FastScrollThumb);
      expect(thumbFinder, findsOneWidget);

      final start = tester.getCenter(thumbFinder);
      final gesture = await tester.startGesture(start);
      await tester.pump();
      // 反向时间线里最早的日记在轨道最顶端：拖到轨道顶部。
      const steps = 12;
      final dy = (120 - start.dy) / steps;
      for (var i = 0; i < steps; i += 1) {
        await gesture.moveBy(Offset(0, dy));
        await tester.pump(const Duration(milliseconds: 24));
      }
      await gesture.up();
      for (var i = 0; i < 40; i += 1) {
        await tester.pump(const Duration(milliseconds: 24));
      }
      await tester.pumpAndSettle();

      // 应已加载全部 60 篇并滚到最顶端的最早日记（Entry 59 可见）。
      expect(find.text('Entry 59'), findsOneWidget);
      final pos = _scrollPosition(tester);
      expect(pos.pixels, greaterThan(pos.maxScrollExtent - 40));

      await _unmount(tester);
    },
  );

  testWidgets(
    'sticky anchor stays visible across a tall day even after its inline date anchor scrolls past cacheExtent',
    (WidgetTester tester) async {
      // 同一天塞入 6 条较长日记（高度 > 1000dp，远超 SliverList 250dp cacheExtent），
      // 随后再跟 5 天较早日记，验证该天日期锚被回收后吸顶日期锚绝不会消失。
      const sampleTag = Tag(id: 1, name: '日常', color: 0xFF5B8DEF);
      final longBody = List<String>.filled(
        6,
        '这是一段用于拉高时间线卡片高度的较长日记正文内容，确保单日高度超过缓存区。',
      ).join('\n');
      final tallDay = DateTime(2026, 12, 5, 22, 0);
      final diaries = <DiaryWithTags>[
        for (var i = 0; i < 6; i += 1)
          DiaryWithTags(
            diary: Diary(
              id: i + 1,
              diaryId: 'tall_$i',
              title: 'Today Post $i',
              content: '',
              contentText: longBody,
              createdAt: tallDay.subtract(Duration(hours: i)),
              updatedAt: tallDay.subtract(Duration(hours: i)),
              isArchived: false,
              isPinned: false,
              isDeleted: false,
              metadata: '{}',
            ),
            tags: const <Tag>[sampleTag],
          ),
        for (var d = 1; d <= 5; d += 1)
          DiaryWithTags(
            diary: Diary(
              id: 10 + d,
              diaryId: 'older_$d',
              title: 'Older Day $d',
              content: '',
              contentText: longBody,
              createdAt: tallDay.subtract(Duration(days: d)),
              updatedAt: tallDay.subtract(Duration(days: d)),
              isArchived: false,
              isPinned: false,
              isDeleted: false,
              metadata: '{}',
            ),
            tags: const <Tag>[sampleTag],
          ),
      ];

      await _pumpTimelinePage(
        tester,
        sortMode: DiarySortMode.createdDesc,
        diariesDesc: diaries,
      );

      // 先滚过顶部“此刻”与今天日期锚，确认吸顶锚点出现。
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -260));
      await tester.pumpAndSettle();
      expect(find.byType(TimelineStickyAnchor), findsOneWidget);
      expect(
        tester
            .widget<TimelineStickyAnchor>(find.byType(TimelineStickyAnchor))
            .date,
        DateTime(2026, 12, 5),
      );

      // 连续向下滚动多段（越过 250dp cacheExtent 甚至一整屏），每一步吸顶锚点都必须保持可见。
      for (var step = 0; step < 8; step += 1) {
        await tester.drag(find.byType(CustomScrollView), const Offset(0, -180));
        await tester.pumpAndSettle();
        expect(
          find.byType(TimelineStickyAnchor),
          findsOneWidget,
          reason: 'Sticky anchor vanished at scroll step $step',
        );
      }

      await _unmount(tester);
    },
  );

  testWidgets(
    'scrolling a large timeline keeps entered row tracking bounded to eligible rows',
    (tester) async {
      await _pumpTimelinePage(
        tester,
        sortMode: DiarySortMode.createdDesc,
        diariesDesc: _makeDiaries(30),
      );

      final scroll = find.byType(CustomScrollView);
      for (var step = 0; step < 12; step += 1) {
        await tester.drag(scroll, const Offset(0, -420));
        await tester.pumpAndSettle();
      }

      final state = tester.state(find.byType(DiaryTimelineSection));
      // 只有非顶部静态行且下标 <= 10 的行会进入 _enteredRowKeys，集合上限不超过 11。
      expect(
        DiaryTimelineSection.debugEnteredRowKeyCount(state),
        lessThanOrEqualTo(11),
      );
      await _unmount(tester);
    },
  );
}
