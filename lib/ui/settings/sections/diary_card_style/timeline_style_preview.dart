import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../../app/theme/expressive_motion.dart';
import '../../../../core/database/app_database.dart';
import '../../../../core/database/diary_blocks/diary_blocks_codec.dart';
import '../../../diaries/models/diary_card_style/diary_card_style.dart';
import '../../../diaries/models/diary_card_style/diary_timeline_behavior.dart';
import '../../../diaries/models/diary_mood_palette.dart';
import '../../../diaries/providers/diary_mood_palette_provider.dart';
import '../../../diaries/viewmodels/diary_card_resolved_style.dart';
import '../../../diaries/viewmodels/diary_draft_list_item.dart';
import '../../../diaries/viewmodels/diary_timeline_rows.dart';
import '../../../diaries/viewmodels/diary_timeline_stats.dart';
import '../../../diaries/widgets/diary_timeline/timeline_comments_block.dart';
import '../../../diaries/widgets/diary_timeline/timeline_date_anchor.dart';
import '../../../diaries/widgets/diary_timeline/timeline_inline_rows.dart';
import '../../../diaries/widgets/diary_timeline/timeline_post_card.dart';
import '../../../diaries/widgets/diary_timeline/timeline_top_rows.dart';
import '../../../todos/viewmodels/todo_calendar_index.dart';
import '../../controllers/diary_card_style_editor_controller.dart';

/// 时间线样式编辑器的实时交互预览（对齐设计稿《样式编辑器》右侧预览区）。
///
/// 展示完整时间线生态：置顶横条、“此刻”+草稿、今天锚点+纪念日+连续记录、
/// 那年今日、今日动态（含 1 条留言）、完成待办行、每周 AI 回顾、11 月心情色带、
/// 11 月 14 日丰富动态（含多图、标签、天气/地点/日记本与 4 条示例留言）。
/// 切换下方标签页时自动平滑滚动至对应锚点（`top` 或 `postA`）。
class TimelineStylePreview extends ConsumerStatefulWidget {
  const TimelineStylePreview({
    super.key,
    required this.controller,
    required this.bottomPadding,
  });

  final DiaryCardStyleEditorController controller;
  final double bottomPadding;

  @override
  ConsumerState<TimelineStylePreview> createState() =>
      _TimelineStylePreviewState();
}

class _TimelineStylePreviewState extends ConsumerState<TimelineStylePreview> {
  final GlobalKey _topAnchorKey = GlobalKey();
  final GlobalKey _postAAnchorKey = GlobalKey();
  final Set<String> _selected = <String>{};

  @override
  void initState() {
    super.initState();
    widget.controller.timelinePreviewAnchor.addListener(_scrollToAnchor);
  }

  @override
  void didUpdateWidget(TimelineStylePreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.timelinePreviewAnchor.removeListener(
        _scrollToAnchor,
      );
      widget.controller.timelinePreviewAnchor.addListener(_scrollToAnchor);
    }
  }

  @override
  void dispose() {
    widget.controller.timelinePreviewAnchor.removeListener(_scrollToAnchor);
    super.dispose();
  }

  void _scrollToAnchor() {
    final anchor = widget.controller.timelinePreviewAnchor.value;
    final targetKey = anchor == 'postA' ? _postAAnchorKey : _topAnchorKey;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final ctx = targetKey.currentContext;
      if (ctx == null) return;
      Scrollable.ensureVisible(
        ctx,
        alignment: 0.04,
        duration: ExpressiveMotion.duration(context, ExpressiveMotion.medium),
        curve: ExpressiveMotion.effects,
      );
    });
  }

  void _toggleSelect(String id) {
    setState(() {
      if (!_selected.remove(id)) {
        _selected.add(id);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final cardStyle = widget.controller.style;
    final tl = cardStyle.timeline;
    final beh = widget.controller.timelineBehavior;
    final moodPalette = ref.watch(diaryMoodPaletteProvider);
    final now = DateTime(2026, 12, 5, 21, 40);
    final today = DateUtils.dateOnly(now);
    final nov14 = DateTime(2026, 11, 14, 18, 25);

    final samples = _buildSampleData(l10n, moodPalette, now, today, nov14);
    final textScale = MediaQuery.textScalerOf(context).scale(1);

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final availableWidth = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : 400.0;
        final resolvedStyle = DiaryCardResolvedStyle.resolve(
          style: cardStyle,
          mode: DiaryCardMode.timeline,
          theme: theme,
          screenWidth: availableWidth,
          textScale: textScale,
          moodPalette: moodPalette,
        );

        return SingleChildScrollView(
          primary: false,
          padding: EdgeInsets.fromLTRB(12, 10, 12, 20 + widget.bottomPadding),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              SizedBox(key: _topAnchorKey, height: 0),
              if (beh.pinned)
                TimelinePinnedStrip(
                  diaries: samples.pinned.take(beh.pinnedMax).toList(),
                  onOpenDiary: (_) {},
                ),
              if (beh.composer)
                TimelineComposerRowWidget(
                  railStyle: tl.rail,
                  todayRail: tl.todayRail,
                  connectBottom: true,
                  latestDraft: beh.drafts ? samples.draft : null,
                  onCreateDiary: () {},
                  onCreatePhotoDiary: () {},
                  onCreateVoiceDiary: () {},
                ),
              if (tl.anchor != TimelineAnchorStyle.none)
                TimelineDateAnchorWidget(
                  row: samples.todayAnchor,
                  style: tl,
                  showDayChips: beh.dayChips,
                ),
              if (beh.onThisDay)
                TimelineOtdStrip(
                  railStyle: tl.rail,
                  todayRail: tl.todayRail,
                  items: samples.otdItems,
                  range: beh.onThisDayRange,
                  onOpenDiaryId: (_) {},
                  onDismissToday: () {},
                ),
              _PreviewPostWrapper(
                row: samples.postB,
                cardStyle: cardStyle,
                behavior: beh,
                resolvedStyle: resolvedStyle,
                moodPalette: moodPalette,
                now: now,
                selected: _selected.contains(samples.postB.item.diary.diaryId),
                isSelectionMode: _selected.isNotEmpty,
                sampleComments: samples.commentsB,
                onToggleSelect: () =>
                    _toggleSelect(samples.postB.item.diary.diaryId),
              ),
              if (beh.todos != TimelineTodosMode.none)
                TimelineTodoSummaryRowWidget(
                  row: samples.todoRow,
                  railStyle: tl.rail,
                  todayRail: tl.todayRail,
                  mode: beh.todos,
                ),
              if (beh.weeklyRecap)
                TimelineWeeklyRecapBanner(
                  row: samples.weeklyRecapRow,
                  onOpenRecap: () {},
                ),
              if (tl.monthCard != TimelineMonthCardStyle.none)
                TimelineMonthCard(
                  row: samples.novMonthRow,
                  cardStyle: tl.monthCard,
                ),
              SizedBox(key: _postAAnchorKey, height: 0),
              if (tl.anchor != TimelineAnchorStyle.none)
                TimelineDateAnchorWidget(
                  row: samples.nov14Anchor,
                  style: tl,
                  showDayChips: beh.dayChips,
                ),
              _PreviewPostWrapper(
                row: samples.postA,
                cardStyle: cardStyle,
                behavior: beh,
                resolvedStyle: resolvedStyle,
                moodPalette: moodPalette,
                now: now,
                selected: _selected.contains(samples.postA.item.diary.diaryId),
                isSelectionMode: _selected.isNotEmpty,
                sampleComments: samples.commentsA,
                onToggleSelect: () =>
                    _toggleSelect(samples.postA.item.diary.diaryId),
              ),
              TimelineCapsuleCard(
                row: samples.capsuleRow,
                style: tl,
                capsuleMode: beh.capsule,
                now: now,
                onTap: () {},
              ),
            ],
          ),
        );
      },
    );
  }
}

/// 预览专用帖子包装器：复用真实 `TimelinePostCard` 并传入预览样本留言。
class _PreviewPostWrapper extends StatelessWidget {
  const _PreviewPostWrapper({
    required this.row,
    required this.cardStyle,
    required this.behavior,
    required this.resolvedStyle,
    required this.moodPalette,
    required this.now,
    required this.selected,
    required this.isSelectionMode,
    required this.sampleComments,
    required this.onToggleSelect,
  });

  final TimelinePostRow row;
  final DiaryCardStyle cardStyle;
  final DiaryTimelineBehavior behavior;
  final DiaryCardResolvedStyle resolvedStyle;
  final DiaryMoodPalette moodPalette;
  final DateTime now;
  final bool selected;
  final bool isSelectionMode;
  final List<TimelineCommentPreviewData> sampleComments;
  final VoidCallback onToggleSelect;

  @override
  Widget build(BuildContext context) {
    return TimelinePostCard(
      row: row,
      cardStyle: cardStyle,
      behavior: behavior.copyWith(swipe: TimelineSwipeAction.none),
      resolvedStyle: resolvedStyle,
      moodPalette: moodPalette,
      now: now,
      isSelectionMode: isSelectionMode,
      isSelected: selected,
      isReadingActive: false,
      swipeArchiveEnabled: false,
      commentsEnabled: true,
      commentCount: sampleComments.length,
      overrideComments: sampleComments,
      onTap: (_, _) => onToggleSelect(),
      onLongPress: (_) => onToggleSelect(),
    );
  }
}

class _PreviewSampleBundle {
  const _PreviewSampleBundle({
    required this.pinned,
    required this.draft,
    required this.todayAnchor,
    required this.otdItems,
    required this.postB,
    required this.commentsB,
    required this.todoRow,
    required this.weeklyRecapRow,
    required this.novMonthRow,
    required this.nov14Anchor,
    required this.postA,
    required this.commentsA,
    required this.capsuleRow,
  });

  final List<DiaryWithTags> pinned;
  final DiaryDraftListItem draft;
  final TimelineDateAnchorRow todayAnchor;
  final List<TimelineOtdItem> otdItems;
  final TimelinePostRow postB;
  final List<TimelineCommentPreviewData> commentsB;
  final TimelineTodoSummaryRow todoRow;
  final TimelineWeeklyRecapRow weeklyRecapRow;
  final TimelineMonthCardRow novMonthRow;
  final TimelineDateAnchorRow nov14Anchor;
  final TimelinePostRow postA;
  final List<TimelineCommentPreviewData> commentsA;
  final TimelineCapsuleRow capsuleRow;
}

_PreviewSampleBundle _buildSampleData(
  AppLocalizations l10n,
  DiaryMoodPalette moodPalette,
  DateTime now,
  DateTime today,
  DateTime nov14,
) {
  final moodGood = moodPalette.moodOptions[7];
  final moodCalm = moodPalette.moodOptions[5];
  final moodGreat = moodPalette.moodOptions[9];

  Diary makeDiary({
    required int id,
    required String diaryId,
    required String title,
    required String body,
    required DateTime at,
    required String mood,
    String? weather,
    String? weatherCode,
    String? location,
    double? energy,
    bool pinned = false,
    DateTime? lockedAt,
    DateTime? unlockAt,
  }) {
    final doc = diaryBlocksFromPlainText(body);
    return Diary(
      id: id,
      diaryId: diaryId,
      title: title,
      content: encodeDiaryBlocks(doc),
      contentText: body,
      cover: null,
      metadata: jsonEncode(<String, Object?>{
        'context': <String, Object?>{
          'moodEmoji': mood,
          if (weather != null) 'weather': weather,
          if (weatherCode != null) 'weatherIconCode': weatherCode,
          if (location != null) 'location': location,
          if (energy != null) 'energyLevel': energy,
        },
      }),
      createdAt: at,
      updatedAt: at,
      isArchived: false,
      archivedAt: null,
      isPinned: pinned,
      capsuleUnlockAt: unlockAt,
      capsuleLockedAt: lockedAt,
      isDeleted: false,
      deletedAt: null,
    );
  }

  final pinnedItem = DiaryWithTags(
    diary: makeDiary(
      id: 1,
      diaryId: 'pv_pinned_1',
      title: l10n.timelinePreviewPinnedTitle,
      body: l10n.timelinePreviewPostBBody,
      at: DateTime(2026, 10, 20, 14, 0),
      mood: moodGood,
      pinned: true,
    ),
    tags: const <Tag>[],
  );

  final draft = DiaryDraftListItem.of(
    DiaryDraftRow(
      id: 1,
      draftId: 'pv_draft',
      title: l10n.timelinePreviewDraftTitle,
      contentText: '',
      payload: '{}',
      createdAt: DateTime(2026, 12, 5, 19, 0),
      updatedAt: DateTime(2026, 12, 5, 19, 15),
    ),
  );

  final postBDiary = DiaryWithTags(
    diary: makeDiary(
      id: 2,
      diaryId: 'pv_post_b',
      title: l10n.timelinePreviewPostBTitle,
      body: l10n.timelinePreviewPostBBody,
      at: DateTime(2026, 12, 5, 7, 45),
      mood: moodGreat,
      weather: '14°C',
      weatherCode: '100',
      location: l10n.timelinePreviewPostBLocation,
      energy: 4.5,
    ),
    tags: <Tag>[
      Tag(id: 1, name: l10n.timelinePreviewTagRun, color: 0xFF2E9488),
    ],
    notebooks: <DiaryNotebookRef>[
      DiaryNotebookRef(id: 'nb_1', name: l10n.timelinePreviewPostANotebook),
    ],
  );

  final postADiary = DiaryWithTags(
    diary: makeDiary(
      id: 3,
      diaryId: 'pv_post_a',
      title: l10n.timelinePreviewPostATitle,
      body: l10n.timelinePreviewPostABody,
      at: nov14,
      mood: moodGood,
      weather: '11°C',
      weatherCode: '101',
      location: l10n.timelinePreviewPostALocation,
      energy: 3.8,
      pinned: true,
    ),
    tags: <Tag>[
      Tag(id: 2, name: l10n.timelinePreviewTagWalk, color: 0xFF3E8AA8),
      Tag(id: 3, name: l10n.timelinePreviewTagWinter, color: 0xFF5B4B9A),
    ],
    notebooks: <DiaryNotebookRef>[
      DiaryNotebookRef(id: 'nb_1', name: l10n.timelinePreviewPostANotebook),
    ],
  );

  final capsuleDiary = DiaryWithTags(
    diary: makeDiary(
      id: 4,
      diaryId: 'pv_capsule',
      title: '',
      body: '',
      at: DateTime(2026, 11, 10, 22, 0),
      mood: moodCalm,
      lockedAt: DateTime(2026, 11, 10, 22, 0),
      unlockAt: DateTime(2027, 1, 1),
    ),
    tags: const <Tag>[],
  );

  final novDays = <TimelineMonthDayMood>[
    for (var d = 1; d <= 30; d += 1)
      TimelineMonthDayMood(
        day: d,
        date: DateTime(2026, 11, d),
        entryCount: d % 2 == 0 ? 1 : 0,
        moodBand: d % 2 == 0 ? (d % 5) : null,
      ),
  ];

  return _PreviewSampleBundle(
    pinned: <DiaryWithTags>[pinnedItem],
    draft: draft,
    todayAnchor: TimelineDateAnchorRow(
      date: today,
      isToday: true,
      entryCount: 1,
      wordCount: 86,
      streakDays: 12,
      dayMood: DayMood.great,
      isFirstAnchor: true,
    ),
    otdItems: <TimelineOtdItem>[
      TimelineOtdItem(
        diaryId: 'pv_otd_1',
        title: l10n.timelinePreviewOtdTitle,
        preview: l10n.timelinePreviewPostABody,
        createdAt: DateTime(2025, 12, 5, 20, 0),
        yearsAgo: 1,
      ),
    ],
    postB: TimelinePostRow(
      item: postBDiary,
      groupDate: today,
      isToday: true,
      isLatestPost: true,
      connectTop: true,
      connectBottom: true,
      postIndex: 0,
    ),
    commentsB: <TimelineCommentPreviewData>[
      TimelineCommentPreviewData(
        content: l10n.timelinePreviewCommentB1,
        createdAt: DateTime(2026, 12, 5, 21, 2),
        mood: moodGood,
      ),
    ],
    todoRow: TimelineTodoSummaryRow(
      date: today,
      isToday: true,
      completedTodos: <TodoCalendarEntry>[
        TodoCalendarEntry(
          row: TodoRow(
            id: 1,
            todoId: 'pv_todo_1',
            title: l10n.timelinePreviewTodo1,
            note: '',
            listId: null,
            dueDate: '2026-12-05',
            dueMinute: null,
            priority: 0,
            reminders: '[]',
            repeat: null,
            steps: '[]',
            completedAt: DateTime(2026, 12, 5, 10, 30),
            snoozedUntil: null,
            linkedDiaryId: null,
            sortOrder: 0,
            metadata: '{}',
            createdAt: DateTime(2026, 12, 4),
            updatedAt: DateTime(2026, 12, 5, 10, 30),
            habit: null,
          ),
          occurrence: today,
        ),
        TodoCalendarEntry(
          row: TodoRow(
            id: 2,
            todoId: 'pv_todo_2',
            title: l10n.timelinePreviewTodo2,
            note: '',
            listId: null,
            dueDate: '2026-12-05',
            dueMinute: null,
            priority: 0,
            reminders: '[]',
            repeat: null,
            steps: '[]',
            completedAt: DateTime(2026, 12, 5, 15, 20),
            snoozedUntil: null,
            linkedDiaryId: null,
            sortOrder: 1,
            metadata: '{}',
            createdAt: DateTime(2026, 12, 5),
            updatedAt: DateTime(2026, 12, 5, 15, 20),
            habit: null,
          ),
          occurrence: today,
        ),
      ],
      completedHabits: const [],
      totalHabitsDue: 0,
      connectTop: true,
      connectBottom: true,
    ),
    weeklyRecapRow: TimelineWeeklyRecapRow(
      weekStart: DateTime(2026, 11, 30),
      weekEnd: DateTime(2026, 12, 6),
      weekNumber: 49,
      isCurrentWeek: true,
      entryCount: 5,
      wordCount: 1240,
    ),
    novMonthRow: TimelineMonthCardRow(
      year: 2026,
      month: 11,
      summary: TimelineMonthSummary(
        year: 2026,
        month: 11,
        entryCount: 15,
        wordCount: 4820,
        photoCount: 9,
        days: novDays,
      ),
      isFiltered: false,
    ),
    nov14Anchor: TimelineDateAnchorRow(
      date: DateTime(2026, 11, 14),
      isToday: false,
      entryCount: 1,
      wordCount: 124,
      streakDays: 0,
      isFirstAnchor: false,
    ),
    postA: TimelinePostRow(
      item: postADiary,
      groupDate: DateTime(2026, 11, 14),
      isToday: false,
      isLatestPost: false,
      connectTop: true,
      connectBottom: true,
      postIndex: 1,
    ),
    commentsA: <TimelineCommentPreviewData>[
      TimelineCommentPreviewData(
        content: l10n.timelinePreviewCommentA1,
        createdAt: DateTime(2026, 11, 16, 12, 0),
        mood: moodCalm,
      ),
      TimelineCommentPreviewData(
        content: l10n.timelinePreviewCommentA2,
        createdAt: DateTime(2026, 11, 23, 18, 0),
        mood: moodGood,
        quoteText: l10n.timelinePreviewCommentA2Quote,
      ),
      TimelineCommentPreviewData(
        content: l10n.timelinePreviewCommentA3,
        createdAt: DateTime(2026, 11, 28, 16, 0),
        mood: moodCalm,
      ),
      TimelineCommentPreviewData(
        content: l10n.timelinePreviewCommentA4,
        createdAt: DateTime(2026, 12, 5, 20, 0),
        mood: moodGreat,
      ),
    ],
    capsuleRow: TimelineCapsuleRow(
      item: capsuleDiary,
      groupDate: DateTime(2026, 11, 10),
      isToday: false,
      isSealed: true,
      isUnlockedToday: false,
      connectTop: true,
      connectBottom: false,
      postIndex: 2,
    ),
  );
}
