import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/database/diary_blocks/diary_blocks_codec.dart';
import 'package:node_diary/ui/diaries/controllers/diary_timeline_controller.dart';
import 'package:node_diary/ui/diaries/models/diary_card_style/diary_card_style.dart';
import 'package:node_diary/ui/diaries/models/diary_card_style/diary_timeline_behavior.dart';
import 'package:node_diary/ui/diaries/models/diary_mood_palette.dart';
import 'package:node_diary/ui/diaries/viewmodels/diary_draft_list_item.dart';
import 'package:node_diary/ui/diaries/viewmodels/diary_timeline_post_content.dart';
import 'package:node_diary/ui/diaries/viewmodels/diary_timeline_rows.dart';
import 'package:node_diary/ui/diaries/viewmodels/diary_timeline_stats.dart';
import 'package:node_diary/ui/diaries/widgets/diary_timeline/timeline_comments_block.dart';
import 'package:node_diary/ui/widgets/fast_scroller/fast_scroller.dart';

DiaryWithTags _makeDiary({
  required int id,
  required DateTime createdAt,
  String title = 'Title',
  String body = 'Hello timeline world',
  String? cover,
  bool pinned = false,
  DateTime? lockedAt,
  DateTime? unlockAt,
  String? contentJson,
}) {
  final meta = <String, Object?>{};
  if (lockedAt != null && unlockAt != null) {
    meta['timeCapsule'] = <String, Object?>{
      'lockedAt': lockedAt.toIso8601String(),
      'unlockAt': unlockAt.toIso8601String(),
    };
  }
  return DiaryWithTags(
    diary: Diary(
      id: id,
      diaryId: 'd_$id',
      title: title,
      content: contentJson ?? encodeDiaryBlocks(diaryBlocksFromPlainText(body)),
      contentText: body,
      cover: cover,
      createdAt: createdAt,
      updatedAt: createdAt,
      isArchived: false,
      isDeleted: false,
      isPinned: pinned,
      metadata: jsonEncode(meta),
      capsuleLockedAt: lockedAt,
      capsuleUnlockAt: unlockAt,
    ),
    tags: const <Tag>[],
  );
}

ExploreDiaryOverview _makeOverview({
  required int id,
  required DateTime createdAt,
  String title = 'Overview',
  String contentText = 'Some diary body',
}) {
  return ExploreDiaryOverview(
    diaryId: 'ov_$id',
    title: title,
    contentText: contentText,
    createdAt: createdAt,
    updatedAt: createdAt,
    metadata: '{}',
    cover: null,
    tags: const <Tag>[],
  );
}

void main() {
  group('TimelineJumpIndex.findNearestDate', () {
    test(
      'handles exact hit, nearest day, tie-break earlier day, and empty index',
      () {
        final empty = TimelineJumpIndex.fromOverviews(
          const <ExploreDiaryOverview>[],
        );
        expect(empty.findNearestDate(DateTime(2026, 12, 5)), isNull);

        final index = TimelineJumpIndex.fromOverviews(<ExploreDiaryOverview>[
          _makeOverview(id: 1, createdAt: DateTime(2026, 11, 10, 9, 0)),
          _makeOverview(id: 2, createdAt: DateTime(2026, 11, 14, 18, 0)),
          _makeOverview(id: 3, createdAt: DateTime(2026, 12, 5, 8, 0)),
        ]);

        final exact = index.findNearestDate(DateTime(2026, 11, 14));
        expect(exact, isNotNull);
        expect(exact!.wasEmpty, isFalse);
        expect(exact.date, DateTime(2026, 11, 14));

        // 11/12 距 11/10 与 11/14 都是 2 天，按规则落到较早的 11/10。
        final tie = index.findNearestDate(DateTime(2026, 11, 12));
        expect(tie, isNotNull);
        expect(tie!.wasEmpty, isTrue);
        expect(tie.date, DateTime(2026, 11, 10));

        // 11/13 更靠近 11/14。
        final closerLater = index.findNearestDate(DateTime(2026, 11, 13));
        expect(closerLater, isNotNull);
        expect(closerLater!.wasEmpty, isTrue);
        expect(closerLater.date, DateTime(2026, 11, 14));
      },
    );
  });

  group('computeTimelineStreak & computeTimelineOnThisDay', () {
    test(
      'counts consecutive days and respects grace when today has no entry',
      () {
        final today = DateTime(2026, 12, 5);
        final streakWithToday = computeTimelineStreak(<ExploreDiaryOverview>[
          _makeOverview(id: 1, createdAt: DateTime(2026, 12, 5, 8, 0)),
          _makeOverview(id: 2, createdAt: DateTime(2026, 12, 4, 21, 0)),
          _makeOverview(id: 3, createdAt: DateTime(2026, 12, 3, 12, 0)),
          _makeOverview(id: 4, createdAt: DateTime(2026, 12, 1, 12, 0)),
        ], today);
        expect(streakWithToday, 3);

        final streakFromYesterday =
            computeTimelineStreak(<ExploreDiaryOverview>[
              _makeOverview(id: 2, createdAt: DateTime(2026, 12, 4, 21, 0)),
              _makeOverview(id: 3, createdAt: DateTime(2026, 12, 3, 12, 0)),
            ], today);
        expect(streakFromYesterday, 2);

        final broken = computeTimelineStreak(<ExploreDiaryOverview>[
          _makeOverview(id: 4, createdAt: DateTime(2026, 12, 2, 12, 0)),
        ], today);
        expect(broken, 0);
      },
    );

    test(
      'computes On This Day for exact day and ±3-day week range across year boundary',
      () {
        final palette = DiaryMoodPalette.defaults;
        final overviews = <ExploreDiaryOverview>[
          _makeOverview(id: 1, createdAt: DateTime(2026, 1, 1, 10, 0)),
          _makeOverview(id: 2, createdAt: DateTime(2025, 1, 1, 10, 0)),
          _makeOverview(id: 3, createdAt: DateTime(2024, 12, 30, 10, 0)),
          _makeOverview(id: 4, createdAt: DateTime(2025, 1, 10, 10, 0)),
        ];

        final dayOnly = computeTimelineOnThisDay(
          overviews: overviews,
          today: DateTime(2026, 1, 1),
          range: TimelineOtdRange.day,
          moodPalette: palette,
        );
        expect(dayOnly.map((TimelineOtdItem e) => e.diaryId), <String>['ov_2']);

        final weekRange = computeTimelineOnThisDay(
          overviews: overviews,
          today: DateTime(2026, 1, 1),
          range: TimelineOtdRange.week,
          moodPalette: palette,
        );
        expect(
          weekRange.map((TimelineOtdItem e) => e.diaryId).toSet(),
          <String>{'ov_2', 'ov_3'},
        );
      },
    );
  });

  group('buildTimelineRows', () {
    test(
      'builds pinned, composer+draft, day anchors, posts, month cards and capsules',
      () {
        final now = DateTime(2026, 12, 5, 20, 0);
        final todayPost = _makeDiary(
          id: 1,
          createdAt: DateTime(2026, 12, 5, 9, 0),
        );
        final novPost = _makeDiary(
          id: 2,
          createdAt: DateTime(2026, 11, 14, 18, 0),
        );
        final sealedCapsule = _makeDiary(
          id: 3,
          createdAt: DateTime(2026, 11, 10, 22, 0),
          lockedAt: DateTime(2026, 11, 10, 22, 0),
          unlockAt: DateTime(2027, 1, 1),
        );
        final unlockedTodayCapsule = _makeDiary(
          id: 4,
          createdAt: DateTime(2026, 12, 5, 7, 0),
          lockedAt: DateTime(2025, 12, 5, 7, 0),
          unlockAt: DateTime(2026, 12, 5, 0, 0),
        );
        final draft = DiaryDraftListItem.of(
          DiaryDraftRow(
            id: 1,
            draftId: 'draft_1',
            title: 'Half written',
            contentText: '',
            payload: '{}',
            createdAt: DateTime(2026, 12, 5, 19, 0),
            updatedAt: DateTime(2026, 12, 5, 19, 30),
          ),
        );

        final rows = buildTimelineRows(
          diaries: <DiaryWithTags>[
            todayPost,
            unlockedTodayCapsule,
            novPost,
            sealedCapsule,
          ],
          style: const DiaryTimelineStyle(),
          behavior: const DiaryTimelineBehavior(),
          sortMode: DiarySortMode.createdDesc,
          now: now,
          firstWeekday: DateTime.monday,
          isBookOrder: false,
          isFiltered: false,
          pinnedDiaries: <DiaryWithTags>[todayPost],
          latestDraft: draft,
          otdItems: const <TimelineOtdItem>[],
          otdDismissedToday: false,
          monthSummaries: const <(int, int), TimelineMonthSummary>{},
          streakDays: 5,
          anniversaryIndex: null,
          dayMoods: const <DateTime, DayMood>{},
          todoIndex: null,
          habitIndex: null,
          todayHabitsDueCount: 0,
          todosEnabled: false,
          aiRecapAvailable: false,
          bookChapters: const <NotebookChapter>[],
          entryChapters: const <String, String?>{},
        );

        expect(rows.whereType<TimelinePinnedStripRow>().length, 1);
        expect(rows.whereType<TimelineComposerRow>().single.latestDraft, draft);
        expect(rows.whereType<TimelineDateAnchorRow>().length, 3);
        expect(rows.whereType<TimelineMonthCardRow>().length, 1);
        final capsules = rows.whereType<TimelineCapsuleRow>().toList();
        expect(capsules.length, 2);
        expect(
          capsules.any((TimelineCapsuleRow c) => c.isUnlockedToday),
          isTrue,
        );
        expect(capsules.any((TimelineCapsuleRow c) => c.isSealed), isTrue);
      },
    );

    test(
      'book order emits chapter anchors with pinned strip and suppresses time inserts',
      () {
        final now = DateTime(2026, 12, 5, 20, 0);
        final d1 = _makeDiary(
          id: 1,
          createdAt: DateTime(2026, 12, 5, 9, 0),
          pinned: true,
        );
        final d2 = _makeDiary(id: 2, createdAt: DateTime(2026, 11, 14, 18, 0));

        final rows = buildTimelineRows(
          diaries: <DiaryWithTags>[d1, d2],
          style: const DiaryTimelineStyle(),
          behavior: const DiaryTimelineBehavior(),
          sortMode: DiarySortMode.createdDesc,
          now: now,
          firstWeekday: DateTime.monday,
          isBookOrder: true,
          isFiltered: false,
          pinnedDiaries: <DiaryWithTags>[d1],
          latestDraft: null,
          otdItems: const <TimelineOtdItem>[],
          otdDismissedToday: false,
          monthSummaries: const <(int, int), TimelineMonthSummary>{},
          streakDays: 5,
          anniversaryIndex: null,
          dayMoods: const <DateTime, DayMood>{},
          todoIndex: null,
          habitIndex: null,
          todayHabitsDueCount: 0,
          todosEnabled: true,
          aiRecapAvailable: true,
          bookChapters: <NotebookChapter>[
            NotebookChapter(id: 'ch_1', title: 'Chapter One'),
          ],
          entryChapters: const <String, String?>{'d_1': 'ch_1', 'd_2': null},
        );

        final strips = rows.whereType<TimelinePinnedStripRow>().toList();
        expect(strips.length, 1);
        expect(strips.single.diaries.map((d) => d.diary.diaryId), <String>[
          'd_1',
        ]);
        expect(rows.whereType<TimelineMonthCardRow>(), isEmpty);
        expect(rows.whereType<TimelineDateAnchorRow>(), isEmpty);
        final chapters = rows.whereType<TimelineChapterAnchorRow>().toList();
        expect(chapters.length, 2);
        expect(chapters.first.chapterId, 'ch_1');
        expect(chapters.last.chapterId, isNull);

        final rowsWithPinnedOff = buildTimelineRows(
          diaries: <DiaryWithTags>[d1, d2],
          style: const DiaryTimelineStyle(),
          behavior: const DiaryTimelineBehavior(pinned: false),
          sortMode: DiarySortMode.createdDesc,
          now: now,
          firstWeekday: DateTime.monday,
          isBookOrder: true,
          isFiltered: false,
          pinnedDiaries: <DiaryWithTags>[d1],
          bookChapters: <NotebookChapter>[
            NotebookChapter(id: 'ch_1', title: 'Chapter One'),
          ],
          entryChapters: const <String, String?>{'d_1': 'ch_1', 'd_2': null},
        );
        expect(rowsWithPinnedOff.whereType<TimelinePinnedStripRow>(), isEmpty);
      },
    );
  });

  group('DiaryTimelinePostContent.of', () {
    test(
      'parses images, videos, audios, checklist, link and long article threshold',
      () {
        final longBody = '字' * 1550;
        final docJson = jsonEncode(<String, Object?>{
          'document': <String, Object?>{
            'type': 'page',
            'children': <Object?>[
              <String, Object?>{
                'type': 'paragraph',
                'data': <String, Object?>{
                  'delta': <Object?>[
                    <String, Object?>{'insert': 'First line\n$longBody'},
                  ],
                },
              },
              <String, Object?>{
                'type': 'todo_list',
                'data': <String, Object?>{
                  'checked': false,
                  'delta': <Object?>[
                    <String, Object?>{'insert': 'Buy milk'},
                  ],
                },
              },
              <String, Object?>{
                'type': 'image',
                'data': <String, Object?>{'url': '/tmp/a.jpg'},
              },
              <String, Object?>{
                'type': 'video',
                'data': <String, Object?>{'path': '/tmp/v.mp4'},
              },
              <String, Object?>{
                'type': 'audio',
                'data': <String, Object?>{
                  'path': '/tmp/a.m4a',
                  'durationMs': 42000,
                },
              },
              <String, Object?>{
                'type': 'link_card',
                'data': <String, Object?>{
                  'target': 'jotsy://diary/target_1',
                  'title': 'Linked Note',
                },
              },
            ],
          },
        });
        final item = _makeDiary(
          id: 10,
          createdAt: DateTime(2026, 12, 5, 10, 0),
          body: 'First line\n$longBody',
          cover: '/tmp/a.jpg', // 与正文同图，应去重
          contentJson: docJson,
        );

        final parsed = DiaryTimelinePostContent.of(item.diary);
        expect(parsed.isLongArticle, isTrue);
        expect(parsed.wordCount, greaterThan(1500));
        expect(parsed.images, <String>['/tmp/a.jpg']);
        expect(parsed.videos, <String>['/tmp/v.mp4']);
        expect(parsed.audios.length, 1);
        expect(
          parsed.audios.first.duration,
          const Duration(milliseconds: 42000),
        );
        expect(parsed.checklistItems.length, 1);
        expect(parsed.checklistItems.first.text, 'Buy milk');
        expect(parsed.checklistItems.first.checked, isFalse);
        expect(parsed.linkCard?.target.id, 'target_1');
      },
    );
  });

  group('selectTimelineComments', () {
    final samples = List<TimelineCommentPreviewData>.generate(
      5,
      (int i) => TimelineCommentPreviewData(
        content: 'c$i',
        createdAt: DateTime(2026, 12, 5, 10 + i),
      ),
    );

    test('supports latest, earliest, ends, asc/desc, 0, and -1 (all)', () {
      expect(
        selectTimelineComments(
          allAsc: samples,
          count: 0,
          pick: TimelineCommentPick.latest,
          order: TimelineCommentOrder.asc,
          expandedAll: false,
        ),
        isEmpty,
      );

      final latest3Asc = selectTimelineComments(
        allAsc: samples,
        count: 3,
        pick: TimelineCommentPick.latest,
        order: TimelineCommentOrder.asc,
        expandedAll: false,
      );
      expect(latest3Asc.map((c) => c.content), <String>['c2', 'c3', 'c4']);

      final latest3Desc = selectTimelineComments(
        allAsc: samples,
        count: 3,
        pick: TimelineCommentPick.latest,
        order: TimelineCommentOrder.desc,
        expandedAll: false,
      );
      expect(latest3Desc.map((c) => c.content), <String>['c4', 'c3', 'c2']);

      final earliest2 = selectTimelineComments(
        allAsc: samples,
        count: 2,
        pick: TimelineCommentPick.earliest,
        order: TimelineCommentOrder.asc,
        expandedAll: false,
      );
      expect(earliest2.map((c) => c.content), <String>['c0', 'c1']);

      final ends3 = selectTimelineComments(
        allAsc: samples,
        count: 3,
        pick: TimelineCommentPick.ends,
        order: TimelineCommentOrder.asc,
        expandedAll: false,
      );
      expect(ends3.map((c) => c.content), <String>['c0', 'c3', 'c4']);

      final all = selectTimelineComments(
        allAsc: samples,
        count: DiaryTimelineStyle.allValue,
        pick: TimelineCommentPick.latest,
        order: TimelineCommentOrder.asc,
        expandedAll: false,
      );
      expect(all.length, 5);
    });
  });

  group('buildTimelineRows reversed (oldest-first)', () {
    test(
      'places pinned, composer, OTD and latest halo at bottom while keeping anchors above days',
      () {
        final now = DateTime(2026, 12, 5, 22, 0);
        // 反向模式底层仍按 DESC 提供最新窗口，由 buildTimelineRows 输出自底向上行序列。
        final dTodayEvening = _makeDiary(
          id: 1,
          title: 'Evening',
          body: 'Tonight',
          createdAt: DateTime(2026, 12, 5, 21, 0),
        );
        final dTodayMorning = _makeDiary(
          id: 2,
          title: 'Morning',
          body: 'Breakfast',
          createdAt: DateTime(2026, 12, 5, 8, 0),
        );
        final dNov = _makeDiary(
          id: 3,
          title: 'Nov',
          body: 'Autumn',
          createdAt: DateTime(2026, 11, 14, 18, 0),
        );
        final otd = <TimelineOtdItem>[
          TimelineOtdItem(
            diaryId: 'last_year',
            title: 'Last year',
            preview: 'memory',
            createdAt: DateTime(2025, 12, 5, 20, 0),
            yearsAgo: 1,
          ),
        ];

        final rows = buildTimelineRows(
          diaries: <DiaryWithTags>[dTodayEvening, dTodayMorning, dNov],
          style: const DiaryTimelineStyle(),
          behavior: const DiaryTimelineBehavior(),
          sortMode: DiarySortMode.createdDesc,
          now: now,
          firstWeekday: DateTime.monday,
          reversed: true,
          pinnedDiaries: <DiaryWithTags>[dNov],
          otdItems: otd,
        );

        // 下标 0 在视觉最底，递增向上：
        // 0: Pinned -> 1: Composer(往上连) -> 2: OTD -> 3: TodayEvening(latest halo)
        // -> 4: TodayMorning -> 5: TodayAnchor -> 6: NovMonthCard -> 7: NovPost -> 8: NovAnchor
        expect(rows[0], isA<TimelinePinnedStripRow>());
        final composer = rows[1] as TimelineComposerRow;
        expect(composer.connectTop, isTrue);
        expect(composer.connectBottom, isFalse);
        expect(rows[2], isA<TimelineOtdRow>());
        final eveningRow = rows[3] as TimelinePostRow;
        expect(eveningRow.item.diary.title, 'Evening');
        expect(eveningRow.isLatestPost, isTrue);
        final morningRow = rows[4] as TimelinePostRow;
        expect(morningRow.item.diary.title, 'Morning');
        expect(morningRow.isLatestPost, isFalse);
        expect((rows[5] as TimelineDateAnchorRow).date, DateTime(2026, 12, 5));
        expect(rows[6], isA<TimelineMonthCardRow>());
        final novRow = rows[7] as TimelinePostRow;
        expect(novRow.connectTop, isFalse);
        expect(novRow.connectBottom, isTrue);
        final novAnchor = rows[8] as TimelineDateAnchorRow;
        expect(novAnchor.date, DateTime(2026, 11, 14));
        expect(novAnchor.isFirstAnchor, isTrue);
      },
    );
  });

  group('FastScrollItemMap', () {
    test(
      'maps diary indices and timeline sliver row indices monotonically',
      () {
        const map = FastScrollItemMap(
          sliverChildCount: 10,
          rowIndicesOfItems: <int>[2, 4, 5, 8],
        );
        expect(map.sliverIndexForItem(0), 2);
        expect(map.sliverIndexForItem(1), 4);
        expect(map.sliverIndexForItem(1.5), 4.5);
        expect(map.sliverIndexForItem(3), 8);
        expect(map.sliverIndexForItem(4), 10);

        expect(map.itemIndexForSliver(0), 0);
        expect(map.itemIndexForSliver(2), 0);
        expect(map.itemIndexForSliver(3), 0.5);
        expect(map.itemIndexForSliver(4), 1);
        expect(map.itemIndexForSliver(8), 3);
        expect(map.itemIndexForSliver(10), 4);
      },
    );
  });

  group('DiaryTimelineController back-to-today gating', () {
    ScrollMetrics metricsAt(double pixels, {double viewport = 800}) =>
        FixedScrollMetrics(
          minScrollExtent: 0,
          maxScrollExtent: 5000,
          pixels: pixels,
          viewportDimension: viewport,
          axisDirection: AxisDirection.down,
          devicePixelRatio: 1,
        );

    test(
      'stays hidden while scrolling away and appears only after scrolling toward today past threshold',
      () {
        final ctrl = DiaryTimelineController();
        addTearDown(ctrl.dispose);

        // 远离今天一路往下滚：即使超过 3 屏也不常驻显示“回到今天”。
        ctrl.handleScroll(
          metrics: metricsAt(2600),
          topBarBottomY: 100,
          trackReturnDismiss: true,
          scrollDelta: 400,
        );
        expect(ctrl.showBackToToday, isFalse);

        // 轻微回滑 60dp（未满阈值 120dp）：仍不显示。
        ctrl.handleScroll(
          metrics: metricsAt(2540),
          topBarBottomY: 100,
          trackReturnDismiss: true,
          scrollDelta: -60,
        );
        expect(ctrl.showBackToToday, isFalse);

        // 继续朝今天回滑 70dp（累计 130dp ≥ 120dp 且距今天 > 1.2 屏）：显示！
        ctrl.handleScroll(
          metrics: metricsAt(2470),
          topBarBottomY: 100,
          trackReturnDismiss: true,
          scrollDelta: -70,
        );
        expect(ctrl.showBackToToday, isTrue);

        // 又朝历史方向滚动超过 40dp：立即收起，避免长期遮挡。
        ctrl.handleScroll(
          metrics: metricsAt(2520),
          topBarBottomY: 100,
          trackReturnDismiss: true,
          scrollDelta: 50,
        );
        expect(ctrl.showBackToToday, isFalse);

        // 再次朝今天滚超过阈值后出现，接近今天（≤ 0.5 屏）自动收起。
        ctrl.handleScroll(
          metrics: metricsAt(2380),
          topBarBottomY: 100,
          trackReturnDismiss: true,
          scrollDelta: -140,
        );
        expect(ctrl.showBackToToday, isTrue);
        ctrl.handleScroll(
          metrics: metricsAt(300),
          topBarBottomY: 100,
          trackReturnDismiss: true,
          scrollDelta: -200,
        );
        expect(ctrl.showBackToToday, isFalse);
      },
    );
  });
}
