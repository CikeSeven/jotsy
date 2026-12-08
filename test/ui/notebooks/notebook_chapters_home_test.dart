import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/services/device_auth_service.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/diaries/models/diary_card_style/diary_card_style.dart';
import 'package:node_diary/ui/diaries/models/diary_card_style/diary_card_style_settings.dart';
import 'package:node_diary/ui/diaries/pages/diaries_page.dart';
import 'package:node_diary/ui/diaries/pages/edit_diary_page.dart';
import 'package:node_diary/ui/diaries/widgets/diary_selection_surface.dart';
import 'package:node_diary/ui/diaries/widgets/diary_timeline/timeline_post_card.dart';
import 'package:node_diary/ui/diaries/widgets/diary_timeline/timeline_top_rows.dart';
import 'package:node_diary/ui/notebooks/pages/notebook_contents_page.dart';
import 'package:node_diary/ui/notebooks/providers/home_notebook_scope_provider.dart';
import 'package:node_diary/ui/notebooks/widgets/notebook_chapter_chips.dart';
import 'package:node_diary/ui/notebooks/widgets/notebook_chapter_divider.dart';
import 'package:node_diary/ui/notebooks/widgets/notebook_header_card.dart';

import '../../support/diary_drafts_harness.dart';
import 'notebook_test_support.dart';

/// 首页日记本里的章节：头部章节胶囊（篇数、筛选、在某章里写日记）、
/// “目录”入口、书序时列表里的章节分隔行。
void main() {
  final tokyo = NotebookChapter(id: 'c1', title: '东京');
  final kyoto = NotebookChapter(id: 'c2', title: '京都');

  Future<DiaryDraftsHarness> pumpHome(
    WidgetTester tester,
    Future<void> Function(DiaryDraftsHarness h) seed,
  ) async {
    final h = await DiaryDraftsHarness.create(tester);
    await seed(h);
    await h.pump(
      const DiariesPage(),
      overrides: [
        deviceAuthServiceProvider.overrideWithValue(FakeDeviceAuth()),
      ],
    );
    await h.settleAll();
    return h;
  }

  Future<void> enter(DiaryDraftsHarness h, String notebookId) async {
    ProviderScope.containerOf(
      h.tester.element(find.byType(DiariesPage)),
    ).read(homeNotebookScopeProvider.notifier).enter(notebookId);
    await h.settleAll();
  }

  Future<String> chaptered(
    DiaryDraftsHarness h, {
    NotebookSort sort = NotebookSort.createdDesc,
    List<NotebookChapter>? chapters,
  }) => h.notebook(
    '旅行',
    payload: NotebookPayload(
      chapters: chapters ?? <NotebookChapter>[tokyo, kyoto],
      sort: sort,
    ),
  );

  Future<void> place(
    DiaryDraftsHarness h,
    String notebookId,
    String diaryId,
    String? chapterId,
  ) async {
    await h.tester.runAsync(
      () => h.database.setNotebookEntriesChapter(notebookId, <String>[
        diaryId,
      ], chapterId),
    );
  }

  Finder chip(String key) =>
      find.byKey(ValueKey<String>('notebook_chapter_chip_$key'));

  /// 胶囊行可横向滚动：先把胶囊滚进屏幕再点。
  Future<void> tapChip(DiaryDraftsHarness h, String key) async {
    await h.tester.ensureVisible(chip(key));
    await h.tester.pumpAndSettle();
    await h.tester.tap(chip(key));
    await h.settleAll();
  }

  Finder card(String title) => find.ancestor(
    of: find.text(title),
    matching: find.byType(DiarySelectionSurface),
  );

  Finder chipText(String text) => find.descendant(
    of: find.byType(NotebookChapterChips),
    matching: find.text(text),
  );

  testWidgets('chips show only for notebooks with chapters, with counts', (
    tester,
  ) async {
    late String travel;
    late String plain;
    final h = await pumpHome(tester, (h) async {
      travel = await chaptered(h);
      plain = await h.notebook('工作');
      final a = await h.diary('甲', notebookIds: <String>[travel]);
      final b = await h.diary('乙', notebookIds: <String>[travel]);
      await h.diary('丙', notebookIds: <String>[travel]);
      await h.diary('丁', notebookIds: <String>[plain]);
      await place(h, travel, a, 'c1');
      await place(h, travel, b, 'c1');
    });
    await enter(h, plain);
    expect(find.byType(NotebookChapterChips), findsNothing);
    expect(find.text('目录'), findsOneWidget);

    ProviderScope.containerOf(
      tester.element(find.byType(DiariesPage)),
    ).read(homeNotebookScopeProvider.notifier).showAll();
    await h.settleAll();
    await enter(h, travel);
    expect(chipText('全部 · 3'), findsOneWidget);
    expect(chipText('东京 · 2'), findsOneWidget);
    expect(chipText('京都 · 0'), findsOneWidget);
    expect(chipText('未分章 · 1'), findsOneWidget);
    await h.unmount();
  });

  testWidgets('the all chip counts sub-notebook entries like the list does, '
      'chapter chips count only the notebook itself', (tester) async {
    late String travel;
    final h = await pumpHome(tester, (h) async {
      travel = await chaptered(h);
      final japan = await h.notebook('日本', parentId: travel);
      final own = await h.diary('自己的', notebookIds: <String>[travel]);
      await place(h, travel, own, 'c1');
      // 目录整份转到子本后父本自己只剩一篇，列表“全部”仍连同子本列出。
      await h.diary('子本一', notebookIds: <String>[japan]);
      await h.diary('子本二', notebookIds: <String>[japan]);
    });
    await enter(h, travel);
    expect(chipText('全部 · 3'), findsOneWidget);
    expect(card('子本一'), findsOneWidget);
    expect(chipText('东京 · 1'), findsOneWidget);
    expect(chipText('京都 · 0'), findsOneWidget);
    await h.unmount();
  });

  testWidgets('the chip row scrolls edge to edge of the header card', (
    tester,
  ) async {
    late String travel;
    final h = await pumpHome(tester, (h) async {
      travel = await chaptered(
        h,
        chapters: <NotebookChapter>[
          for (var i = 1; i <= 6; i++)
            NotebookChapter(id: 'c$i', title: '第$i章的名字'),
        ],
      );
      await h.diary('甲', notebookIds: <String>[travel]);
    });
    await enter(h, travel);
    final cardRect = tester.getRect(
      find
          .descendant(
            of: find.byType(NotebookHeaderCard),
            matching: find.byType(Material),
          )
          .first,
    );
    final scroller = tester.getRect(
      find.descendant(
        of: find.byType(NotebookChapterChips),
        matching: find.byType(SingleChildScrollView),
      ),
    );
    expect(scroller.left, cardRect.left);
    expect(scroller.right, cardRect.right);
    // 第一个胶囊仍与卡片里的文字对齐。
    expect(
      tester.getRect(chip('all')).left,
      cardRect.left + NotebookHeaderCard.contentPadding,
    );
    await h.unmount();
  });

  testWidgets('selecting a chapter filters the list and new entries go into '
      'it', (tester) async {
    late String travel;
    final h = await pumpHome(tester, (h) async {
      travel = await chaptered(h);
      final a = await h.diary('甲', notebookIds: <String>[travel]);
      await h.diary('乙', notebookIds: <String>[travel]);
      await place(h, travel, a, 'c1');
    });
    await enter(h, travel);
    expect(card('甲'), findsOneWidget);
    expect(card('乙'), findsOneWidget);

    await tapChip(h, 'c1');
    expect(card('甲'), findsOneWidget);
    expect(card('乙'), findsNothing);

    await tapChip(h, 'unassigned');
    expect(card('甲'), findsNothing);
    expect(card('乙'), findsOneWidget);

    // 空的一章：空状态的“写第一篇”把新日记放进这一章。
    await tapChip(h, 'c2');
    await tester.tap(find.text('写第一篇'));
    await h.settleAll();
    final editor = tester.widget<EditDiaryPage>(find.byType(EditDiaryPage));
    expect(editor.createNotebookId, travel);
    expect(editor.createNotebookChapterId, 'c2');
    await h.unmount();
  });

  testWidgets('a deleted selected chapter falls back to all chapters', (
    tester,
  ) async {
    late String travel;
    final h = await pumpHome(tester, (h) async {
      travel = await chaptered(h);
      final a = await h.diary('甲', notebookIds: <String>[travel]);
      await h.diary('乙', notebookIds: <String>[travel]);
      await place(h, travel, a, 'c1');
    });
    await enter(h, travel);
    await tapChip(h, 'c1');
    expect(card('乙'), findsNothing);

    await tester.runAsync(
      () => h.database.updateNotebook(
        travel,
        payload: NotebookPayload(chapters: <NotebookChapter>[kyoto]),
      ),
    );
    await h.settleAll();
    final state = ProviderScope.containerOf(
      tester.element(find.byType(DiariesPage)),
    ).read(homeNotebookScopeProvider);
    expect(state.chapterId, isNull);
    expect(card('甲'), findsOneWidget);
    expect(card('乙'), findsOneWidget);
    await h.unmount();
  });

  testWidgets('the contents button opens the contents page', (tester) async {
    late String travel;
    final h = await pumpHome(tester, (h) async {
      travel = await chaptered(h);
      await h.diary('甲', notebookIds: <String>[travel]);
    });
    await enter(h, travel);
    await tester.tap(find.text('目录'));
    await h.settleAll();
    expect(find.byType(NotebookContentsPage), findsOneWidget);
    await h.unmount();
  });

  testWidgets('book order shows chapter dividers in list layout only when all '
      'chapters are shown', (tester) async {
    late String travel;
    final h = await pumpHome(tester, (h) async {
      await h.settings.setDiaryLayoutModeRaw('list');
      travel = await chaptered(h, sort: NotebookSort.book);
      final a = await h.diary('甲', notebookIds: <String>[travel]);
      final b = await h.diary('乙', notebookIds: <String>[travel]);
      await h.diary('丙', notebookIds: <String>[travel]);
      await place(h, travel, a, 'c2');
      await place(h, travel, b, 'c1');
    });
    await enter(h, travel);
    final dividers = find.byType(NotebookChapterDivider);
    expect(dividers, findsNWidgets(3));
    double top(Finder f) => tester.getTopLeft(f).dy;
    final tokyoDivider = find.byKey(
      const ValueKey<String>('notebook_chapter_divider_c1'),
    );
    final kyotoDivider = find.byKey(
      const ValueKey<String>('notebook_chapter_divider_c2'),
    );
    final unassignedDivider = find.byKey(
      const ValueKey<String>('notebook_chapter_divider_unassigned'),
    );
    // 东京（乙）→ 京都（甲）→ 未分章（丙）。
    expect(top(tokyoDivider), lessThan(top(card('乙'))));
    expect(top(card('乙')), lessThan(top(kyotoDivider)));
    expect(top(kyotoDivider), lessThan(top(card('甲'))));
    expect(top(card('甲')), lessThan(top(unassignedDivider)));
    expect(top(unassignedDivider), lessThan(top(card('丙'))));

    // 选了某一章：不再分隔。
    await tapChip(h, 'c1');
    expect(dividers, findsNothing);
    await h.unmount();
  });

  testWidgets('the waterfall layout has no dividers', (tester) async {
    late String travel;
    final h = await pumpHome(tester, (h) async {
      await h.settings.setDiaryLayoutModeRaw('waterfall');
      travel = await chaptered(h, sort: NotebookSort.book);
      final a = await h.diary('甲', notebookIds: <String>[travel]);
      await place(h, travel, a, 'c1');
    });
    await enter(h, travel);
    expect(find.text('甲'), findsOneWidget);
    expect(find.byType(NotebookChapterDivider), findsNothing);
    await h.unmount();
  });

  testWidgets('non-book sorts have no dividers', (tester) async {
    late String travel;
    final h = await pumpHome(tester, (h) async {
      travel = await chaptered(h);
      final a = await h.diary('甲', notebookIds: <String>[travel]);
      await place(h, travel, a, 'c1');
    });
    await enter(h, travel);
    expect(find.byType(NotebookChapterDivider), findsNothing);
    await h.unmount();
  });

  testWidgets(
    'book order in list layout floats pinned entries into a dedicated top section without splitting chapters',
    (tester) async {
      late String travel;
      final h = await pumpHome(tester, (h) async {
        await h.settings.setDiaryLayoutModeRaw('list');
        travel = await chaptered(h, sort: NotebookSort.book);
        final a = await h.diary('甲', notebookIds: <String>[travel]);
        final b = await h.diary('乙', notebookIds: <String>[travel]);
        await h.diary('丙', notebookIds: <String>[travel]);
        final d = await h.diary('丁', notebookIds: <String>[travel]);
        // c1: 乙(置顶)、丁；c2: 甲(置顶)；未分章: 丙。
        await place(h, travel, a, 'c2');
        await place(h, travel, b, 'c1');
        await place(h, travel, d, 'c1');
        await h.database.pinDiary(a);
        await h.database.pinDiary(b);
      });
      await enter(h, travel);
      double top(Finder f) => tester.getTopLeft(f).dy;
      final pinnedDivider = find.byKey(
        const ValueKey<String>('notebook_chapter_divider_pinned'),
      );
      final tokyoDivider = find.byKey(
        const ValueKey<String>('notebook_chapter_divider_c1'),
      );
      final kyotoDivider = find.byKey(
        const ValueKey<String>('notebook_chapter_divider_c2'),
      );
      final unassignedDivider = find.byKey(
        const ValueKey<String>('notebook_chapter_divider_unassigned'),
      );

      // c2 的甲全部被置顶，所以底部只剩 置顶 / 东京 / 未分章 三个分隔行，不重复拆章。
      expect(pinnedDivider, findsOneWidget);
      expect(tokyoDivider, findsOneWidget);
      expect(kyotoDivider, findsNothing);
      expect(unassignedDivider, findsOneWidget);

      // 置顶区内按书序：乙（c1）在甲（c2）前；之后东京（丁）→ 未分章（丙）。
      expect(top(pinnedDivider), lessThan(top(card('乙'))));
      expect(top(card('乙')), lessThan(top(card('甲'))));
      expect(top(card('甲')), lessThan(top(tokyoDivider)));
      expect(top(tokyoDivider), lessThan(top(card('丁'))));
      expect(top(card('丁')), lessThan(top(unassignedDivider)));
      expect(top(unassignedDivider), lessThan(top(card('丙'))));

      // 切到 c1 章节：只看本章且无分隔行，本章置顶的乙仍在最前。
      await tapChip(h, 'c1');
      expect(find.byType(NotebookChapterDivider), findsNothing);
      expect(top(card('乙')), lessThan(top(card('丁'))));
      await h.unmount();
    },
  );

  testWidgets(
    'book order in timeline layout shows pinned strip at top while keeping chapters intact',
    (tester) async {
      late String travel;
      final h = await pumpHome(tester, (h) async {
        await h.settings.setDiaryLayoutModeRaw('timeline');
        // 关闭循环呼吸光晕动画，避免 pumpAndSettle 超时。
        await h.settings.setDiaryCardStyleRaw(
          const DiaryCardStyleSettings(
            timelineStyle: DiaryTimelineStyle(halo: false),
          ).encode(),
        );
        travel = await chaptered(h, sort: NotebookSort.book);
        final a = await h.diary('甲', notebookIds: <String>[travel]);
        final b = await h.diary('乙', notebookIds: <String>[travel]);
        // c1: 乙；c2: 甲（置顶）。
        await place(h, travel, a, 'c2');
        await place(h, travel, b, 'c1');
        await h.database.pinDiary(a);
      });
      await enter(h, travel);

      final strip = find.byType(TimelinePinnedStrip);
      expect(strip, findsOneWidget);
      expect(
        find.descendant(of: strip, matching: find.text('甲')),
        findsOneWidget,
      );
      // 主时间轴仍按章节顺序排列：乙（c1）在甲（c2）上方，不跨章插队。
      final postB = find.ancestor(
        of: find.descendant(
          of: find.byType(TimelinePostCard),
          matching: find.text('乙'),
        ),
        matching: find.byType(TimelinePostCard),
      );
      final postA = find.ancestor(
        of: find.descendant(
          of: find.byType(TimelinePostCard),
          matching: find.text('甲'),
        ),
        matching: find.byType(TimelinePostCard),
      );
      expect(
        tester.getTopLeft(postB).dy,
        lessThan(tester.getTopLeft(postA).dy),
      );
      await h.unmount();
    },
  );

  testWidgets(
    'notebookBookSectionHeaders omits pinned count when hasMore and all loaded entries are pinned',
    (tester) async {
      final d1 = DiaryWithTags(
        diary: Diary(
          id: 1,
          diaryId: 'd1',
          title: '甲',
          content: '[]',
          contentText: '',
          metadata: '{}',
          createdAt: DateTime(2026, 3, 1),
          updatedAt: DateTime(2026, 3, 1),
          isArchived: false,
          isPinned: true,
          isDeleted: false,
        ),
        tags: const <Tag>[],
      );
      final builder = notebookBookSectionHeaders(
        diaries: <DiaryWithTags>[d1],
        chapters: <NotebookChapter>[tokyo],
        entryChapters: const <String, String?>{'d1': 'c1'},
        hasMore: true,
      );
      late NotebookChapterDivider divider;
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (BuildContext context) {
              divider = builder(context, 0)! as NotebookChapterDivider;
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      expect(divider.count, isNull);
    },
  );
}
