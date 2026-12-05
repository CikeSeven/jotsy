import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/expressive_motion.dart';
import '../../../core/database/app_database.dart';
import '../../widgets/container_transform/container_transform_source.dart';
import '../../ai/models/ai_preference_parts.dart';
import '../../ai/models/ai_recap_range.dart';
import '../../ai/pages/ai_recap_page.dart';
import '../../ai/providers/ai_providers.dart';
import '../../anniversaries/providers/anniversary_providers.dart';
import '../../calendar/providers/calendar_focus_request_provider.dart';
import '../../calendar/providers/day_mood_providers.dart';
import '../../home/models/home_tab.dart';
import '../../home/providers/home_tab_request_provider.dart';
import '../../notebooks/providers/notebook_insights_providers.dart';
import '../../notebooks/providers/notebook_providers.dart';
import '../../settings/providers/app_features_provider.dart';
import '../../todos/controllers/todo_navigation.dart';
import '../../todos/providers/todo_habit_providers.dart';
import '../../todos/providers/todo_providers.dart';
import '../../todos/sections/todo_habit_detail_sheet.dart';
import '../controllers/diary_list_switch_motion.dart';
import '../controllers/diary_tag_search_flow.dart';
import '../controllers/diary_timeline_controller.dart';
import '../models/diary_card_style/diary_card_style.dart';
import '../models/diary_card_style/diary_timeline_behavior.dart';
import '../models/diary_mood_palette.dart';
import '../providers/diary_card_style_provider.dart';
import '../providers/diary_comments_provider.dart';
import '../providers/diary_draft_providers.dart';
import '../providers/diary_filters.dart';
import '../providers/diary_timeline_data_providers.dart';
import '../viewmodels/diary_card_resolved_style.dart';
import '../viewmodels/diary_draft_list_item.dart';
import '../viewmodels/diary_timeline_rows.dart';
import '../viewmodels/diary_timeline_stats.dart';
import '../widgets/diaries_empty_state.dart';
import '../widgets/diary_card/diary_card.dart';
import '../widgets/diary_card/diary_card_context_menu.dart';
import '../widgets/diary_card/diary_card_reading_ring.dart';
import '../widgets/diary_list_switch_reveal.dart';
import '../widgets/diary_timeline/timeline_date_anchor.dart';
import '../widgets/diary_timeline/timeline_inline_rows.dart';
import '../widgets/diary_timeline/timeline_post_card.dart';
import '../widgets/diary_timeline/timeline_top_rows.dart';

/// 日记页主时间线 Sliver 区块。
///
/// 职责边界：
/// - 仅在首页日记 Tab 处于 `DiaryLayoutMode.timeline` 时挂载；
/// - 按需订阅置顶横条、草稿、轻量概览、纪念日、心情、待办/打卡与 AI 回顾可用性
///   （对应开关或功能关闭时不建立多余订阅）；
/// - 经 `buildTimelineRows` 生成行序列并以 `SliverList` 渲染，把日期锚 / 章节锚的
///   `GlobalKey` 注册给 [timelineController] 供吸顶锚点与“跳到…”使用。
class DiaryTimelineSection extends ConsumerWidget {
  const DiaryTimelineSection({
    super.key,
    required this.diaries,
    required this.query,
    required this.cardStyle,
    required this.moodPalette,
    required this.availableWidth,
    required this.selectedDiaryIds,
    required this.isSelectionMode,
    required this.readingDiaryId,
    required this.swipeArchiveEnabled,
    required this.commentCounts,
    required this.timelineController,
    required this.onOpenDiary,
    required this.onOpenDiaryId,
    required this.onToggleSelection,
    required this.onSelectDayEntries,
    required this.onCreateDiary,
    this.onCreatePhotoDiary,
    this.onCreateVoiceDiary,
    required this.onResumeDraft,
    required this.onJumpToDate,
    required this.onOpenJumpSheet,
    required this.onOpenChapterDirectory,
    this.onArchiveDiary,
    this.menuActions,
    this.readingCardLocator,
    this.switchMotion,
    this.bookChapters = const <NotebookChapter>[],
    this.notebookId,
    this.isBookOrder = false,
    this.emptyState,
    this.releaseStartSwipe = false,
  });

  final List<DiaryWithTags> diaries;
  final DiaryPageQuery query;
  final DiaryCardStyle cardStyle;
  final DiaryMoodPalette moodPalette;
  final double availableWidth;
  final Set<String> selectedDiaryIds;
  final bool isSelectionMode;
  final String? readingDiaryId;
  final bool swipeArchiveEnabled;
  final Map<String, int> commentCounts;
  final DiaryTimelineController timelineController;
  final DiaryOpenCallback onOpenDiary;
  final ValueChanged<String> onOpenDiaryId;
  final void Function(String noteId, bool forceSelect) onToggleSelection;
  final ValueChanged<DateTime> onSelectDayEntries;
  final VoidCallback onCreateDiary;
  final VoidCallback? onCreatePhotoDiary;
  final VoidCallback? onCreateVoiceDiary;
  final ValueChanged<DiaryDraftListItem> onResumeDraft;
  final ValueChanged<DateTime> onJumpToDate;
  final VoidCallback onOpenJumpSheet;
  final VoidCallback onOpenChapterDirectory;
  final ValueChanged<String>? onArchiveDiary;
  final DiaryCardMenuActions? menuActions;
  final DiaryReadingCardLocator? readingCardLocator;
  final DiaryListSwitchMotion? switchMotion;
  final List<NotebookChapter> bookChapters;
  final String? notebookId;
  final bool isBookOrder;
  final Widget? emptyState;
  final bool releaseStartSwipe;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final behavior = ref.watch(diaryTimelineBehaviorProvider);
    final features = ref.watch(appFeaturesProvider);
    final commentsEnabled = ref.watch(diaryCommentsEnabledProvider);
    final now = DateTime.now();
    final today = DateUtils.dateOnly(now);
    final firstWeekday = watchGoalFirstWeekday(context, ref);
    final isFiltered =
        query.requiredTagIds.isNotEmpty || query.keyword.trim().isNotEmpty;

    final pinnedDiaries = !isBookOrder && behavior.pinned
        ? ref
                  .watch(
                    pinnedDiariesProvider(
                      DiaryPageQuery(
                        keyword: query.keyword,
                        requiredTagIds: query.requiredTagIds,
                        limit: behavior.pinnedMax,
                        sortMode: query.sortMode,
                        scope: query.scope,
                        ignorePinned: true,
                      ),
                    ),
                  )
                  .value ??
              const <DiaryWithTags>[]
        : const <DiaryWithTags>[];

    final latestDraft = behavior.composer && behavior.drafts
        ? ref.watch(diaryDraftsProvider).value?.firstOrNull
        : null;

    final needsOverviews =
        !isBookOrder &&
        (behavior.onThisDay ||
            cardStyle.timeline.monthCard != TimelineMonthCardStyle.none ||
            behavior.dayChips);
    final overviews = needsOverviews
        ? ref.watch(timelineOverviewsProvider(query.scope)).value ??
              const <ExploreDiaryOverview>[]
        : const <ExploreDiaryOverview>[];

    final otdDismissedToday = ref
        .watch(timelineOtdDismissedDayProvider.notifier)
        .isDismissedOn(today);
    // 监听字符串状态本身，点击 ✕ 关闭时立即重建。
    ref.watch(timelineOtdDismissedDayProvider);

    final otdItems =
        !isBookOrder && !isFiltered && behavior.onThisDay && !otdDismissedToday
        ? computeTimelineOnThisDay(
            overviews: overviews,
            today: today,
            range: behavior.onThisDayRange,
            moodPalette: moodPalette,
          )
        : const <TimelineOtdItem>[];

    final dayMoods =
        !isBookOrder &&
            (behavior.dayChips ||
                cardStyle.timeline.monthCard == TimelineMonthCardStyle.mood)
        ? ref.watch(dayMoodsProvider).value ?? const <DateTime, DayMood>{}
        : const <DateTime, DayMood>{};

    final monthSummaries =
        !isBookOrder &&
            cardStyle.timeline.monthCard != TimelineMonthCardStyle.none
        ? computeTimelineMonthSummaries(
            overviews: overviews,
            dayMoods: dayMoods,
            moodPalette: moodPalette,
            requiredTagIds: query.requiredTagIds.toSet(),
            keyword: query.keyword,
          )
        : const <(int, int), TimelineMonthSummary>{};

    final streakDays = !isBookOrder
        ? computeTimelineStreak(overviews, today)
        : 0;

    final anniversaryIndex =
        !isBookOrder && behavior.dayChips && features.anniversariesEnabled
        ? ref.watch(anniversaryCalendarIndexProvider)
        : null;

    final todosActive =
        !isBookOrder &&
        features.todos &&
        behavior.todos != TimelineTodosMode.none;
    final todoIndex = todosActive ? ref.watch(todoCalendarIndexProvider) : null;
    final habitIndex = todosActive
        ? ref.watch(todoHabitCalendarIndexProvider)
        : null;
    final todayHabitsDueCount = todosActive
        ? (ref.watch(todoHabitBoardProvider)?.todayCount.total ?? 0)
        : 0;

    final aiRecapAvailable =
        !isBookOrder &&
        behavior.weeklyRecap &&
        ref.watch(aiModuleAvailableProvider(AiModule.recap));

    final entryChapters = isBookOrder && notebookId != null
        ? ref.watch(notebookEntryChaptersProvider(notebookId!)).value ??
              const <String, String?>{}
        : const <String, String?>{};

    final rows = buildTimelineRows(
      diaries: diaries,
      style: cardStyle.timeline,
      behavior: behavior,
      sortMode: query.sortMode,
      now: now,
      firstWeekday: firstWeekday,
      isBookOrder: isBookOrder,
      isFiltered: isFiltered,
      pinnedDiaries: pinnedDiaries,
      latestDraft: latestDraft,
      otdItems: otdItems,
      otdDismissedToday: otdDismissedToday,
      monthSummaries: monthSummaries,
      streakDays: streakDays,
      anniversaryIndex: anniversaryIndex,
      dayMoods: dayMoods,
      todoIndex: todoIndex,
      habitIndex: habitIndex,
      todayHabitsDueCount: todayHabitsDueCount,
      todosEnabled: features.todos,
      aiRecapAvailable: aiRecapAvailable,
      bookChapters: bookChapters,
      entryChapters: entryChapters,
    );

    if (diaries.isEmpty && rows.isEmpty) {
      return SliverFillRemaining(
        hasScrollBody: false,
        child: emptyState ?? const DiariesEmptyState(),
      );
    }

    final activeDates = <DateTime>{
      for (final row in rows)
        if (row is TimelineDateAnchorRow) DateUtils.dateOnly(row.date),
    };
    final activeChapters = <String>{
      for (final row in rows)
        if (row is TimelineChapterAnchorRow) row.chapterId ?? '__unassigned__',
    };
    timelineController.pruneKeys(
      activeDates: activeDates,
      activeChapters: activeChapters,
    );

    final theme = Theme.of(context);
    final resolvedStyle = DiaryCardResolvedStyle.resolve(
      style: cardStyle,
      mode: DiaryCardMode.timeline,
      theme: theme,
      screenWidth: availableWidth,
      textScale: MediaQuery.textScalerOf(context).scale(1),
      moodPalette: moodPalette,
    );
    final horizontalPad = cardStyle.list.sideMargin;

    return SliverPadding(
      padding: EdgeInsets.symmetric(horizontal: horizontalPad),
      sliver: SliverList.builder(
        itemCount: diaries.isEmpty ? rows.length + 1 : rows.length,
        findChildIndexCallback: (Key key) {
          if (key is! ValueKey<String>) return null;
          for (var i = 0; i < rows.length; i += 1) {
            if (rows[i].rowKey == key.value) return i;
          }
          return null;
        },
        itemBuilder: (BuildContext context, int index) {
          if (index >= rows.length) {
            return Padding(
              padding: const EdgeInsets.only(top: 32),
              child: emptyState ?? const DiariesEmptyState(),
            );
          }
          final row = rows[index];
          final child = _buildRow(
            context: context,
            ref: ref,
            row: row,
            behavior: behavior,
            resolvedStyle: resolvedStyle,
            commentsEnabled: commentsEnabled,
            calendarEnabled: features.calendar,
            now: now,
          );
          final itemKey = ValueKey<String>(row.rowKey);
          final wrapped = _TimelineEntranceWrapper(
            key: switchMotion == null ? itemKey : null,
            entrance: behavior.entrance,
            index: index,
            child: child,
          );
          if (switchMotion case final motion?) {
            return DiaryListSwitchReveal(
              key: itemKey,
              motion: motion,
              index: index,
              glass: cardStyle.surface.isGlass,
              child: wrapped,
            );
          }
          return wrapped;
        },
      ),
    );
  }

  Widget _buildRow({
    required BuildContext context,
    required WidgetRef ref,
    required TimelineRow row,
    required DiaryTimelineBehavior behavior,
    required DiaryCardResolvedStyle resolvedStyle,
    required bool commentsEnabled,
    required bool calendarEnabled,
    required DateTime now,
  }) {
    final tl = cardStyle.timeline;

    return switch (row) {
      TimelinePinnedStripRow() => TimelinePinnedStrip(
        diaries: row.diaries,
        onOpenDiary: (DiaryWithTags item) => onOpenDiary(item, null, null),
      ),
      TimelineComposerRow() => TimelineComposerRowWidget(
        railStyle: tl.rail,
        todayRail: tl.todayRail,
        connectBottom: row.connectBottom,
        latestDraft: row.latestDraft,
        onCreateDiary: onCreateDiary,
        onCreatePhotoDiary: onCreatePhotoDiary,
        onCreateVoiceDiary: onCreateVoiceDiary,
        onResumeDraft: onResumeDraft,
      ),
      TimelineOtdRow() => TimelineOtdStrip(
        railStyle: tl.rail,
        todayRail: tl.todayRail,
        items: row.items,
        range: row.range,
        onOpenDiaryId: onOpenDiaryId,
        onDismissToday: () =>
            ref.read(timelineOtdDismissedDayProvider.notifier).dismissFor(now),
      ),
      TimelineMonthCardRow() => TimelineMonthCard(
        row: row,
        cardStyle: tl.monthCard,
        onJumpToDate: onJumpToDate,
      ),
      TimelineChapterAnchorRow() => KeyedSubtree(
        key: timelineController.keyForChapter(
          row.chapterId ?? '__unassigned__',
        ),
        child: TimelineChapterAnchorWidget(
          row: row,
          onTapChapter: onOpenChapterDirectory,
        ),
      ),
      TimelineDateAnchorRow() => ListenableBuilder(
        listenable: timelineController,
        builder: (BuildContext context, Widget? _) {
          final highlighted =
              timelineController.highlightedDate ==
              DateUtils.dateOnly(row.date);
          return KeyedSubtree(
            key: timelineController.keyForDate(row.date),
            child: TimelineDateAnchorWidget(
              row: row,
              style: tl,
              showDayChips: behavior.dayChips,
              highlighted: highlighted,
              onTapAnchor: () => _handleAnchorTap(
                context,
                ref,
                row.date,
                behavior.anchorTap,
                calendarEnabled,
              ),
              onLongPressAnchor: () {
                if (isSelectionMode) {
                  onSelectDayEntries(row.date);
                } else {
                  onOpenJumpSheet();
                }
              },
              onTapDayMood: calendarEnabled
                  ? () => _openInCalendar(ref, row.date)
                  : null,
              onTapAnniversary: calendarEnabled
                  ? () => _openInCalendar(ref, row.date)
                  : null,
            ),
          );
        },
      ),
      TimelinePostRow() => TimelinePostCard(
        row: row,
        cardStyle: cardStyle,
        behavior: behavior,
        resolvedStyle: resolvedStyle,
        moodPalette: moodPalette,
        now: now,
        isSelectionMode: isSelectionMode,
        isSelected: selectedDiaryIds.contains(row.item.diary.diaryId),
        isReadingActive: readingDiaryId == row.item.diary.diaryId,
        swipeArchiveEnabled: swipeArchiveEnabled,
        commentsEnabled: commentsEnabled,
        commentCount: commentCounts[row.item.diary.diaryId] ?? 0,
        menuActions: menuActions,
        readingLocator: readingCardLocator,
        releaseStartSwipe: releaseStartSwipe,
        onTap: (BuildContext cardCtx, DiaryWithTags item) {
          if (isSelectionMode) {
            onToggleSelection(item.diary.diaryId, false);
          } else {
            onOpenDiary(item, null, ContainerTransformSource.capture(cardCtx));
          }
        },
        onLongPress: (DiaryWithTags item) =>
            onToggleSelection(item.diary.diaryId, true),
        onTapTag: (Tag tag) => unawaited(openDiaryTagSearch(context, tag.id)),
        onSwipeArchive: onArchiveDiary == null
            ? null
            : (DiaryWithTags item) => onArchiveDiary!(item.diary.diaryId),
      ),
      TimelineCapsuleRow() => TimelineCapsuleCard(
        row: row,
        style: tl,
        capsuleMode: behavior.capsule,
        now: now,
        onTap: () {
          if (isSelectionMode) {
            onToggleSelection(row.item.diary.diaryId, false);
          } else {
            onOpenDiary(row.item, null, null);
          }
        },
      ),
      TimelineTodoSummaryRow() => TimelineTodoSummaryRowWidget(
        row: row,
        railStyle: tl.rail,
        todayRail: tl.todayRail,
        mode: behavior.todos,
        onOpenTodo: (TodoRow todo) =>
            unawaited(openTodoDetail(context, todo.todoId)),
        onOpenHabit: (String todoId) =>
            unawaited(showTodoHabitDetailSheet(context, todoId)),
      ),
      TimelineWeeklyRecapRow() => TimelineWeeklyRecapBanner(
        row: row,
        onOpenRecap: () {
          Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (BuildContext _) => AiRecapPage(
                initialPreset: AiRecapPreset.custom,
                initialCustomRange: AiRecapRange(
                  preset: AiRecapPreset.custom,
                  start: row.weekStart,
                  end: row.weekEnd.add(const Duration(days: 1)),
                ),
              ),
            ),
          );
        },
      ),
    };
  }

  void _handleAnchorTap(
    BuildContext context,
    WidgetRef ref,
    DateTime date,
    TimelineAnchorTap action,
    bool calendarEnabled,
  ) {
    switch (action) {
      case TimelineAnchorTap.start:
        onJumpToDate(date);
      case TimelineAnchorTap.jump:
        onOpenJumpSheet();
      case TimelineAnchorTap.calendar:
        if (calendarEnabled) {
          _openInCalendar(ref, date);
        } else {
          onOpenJumpSheet();
        }
    }
  }

  void _openInCalendar(WidgetRef ref, DateTime date) {
    ref.read(calendarFocusRequestProvider.notifier).request(date);
    ref.read(homeTabRequestProvider.notifier).request(HomeTab.calendar);
  }
}

/// 时间线入场动效（`轨道生长` / `淡入` / `无`，系统减少动画时一律无）。
class _TimelineEntranceWrapper extends StatelessWidget {
  const _TimelineEntranceWrapper({
    super.key,
    required this.entrance,
    required this.index,
    required this.child,
  });

  final TimelineEntranceStyle entrance;
  final int index;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (entrance == TimelineEntranceStyle.none ||
        index > 10 ||
        ExpressiveMotion.reduceMotion(context)) {
      return child;
    }
    final duration = entrance == TimelineEntranceStyle.grow
        ? ExpressiveMotion.timelineCardSlideIn
        : ExpressiveMotion.fast;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: ExpressiveMotion.duration(context, duration),
      curve: ExpressiveMotion.effects,
      builder: (BuildContext context, double t, Widget? inner) {
        if (t >= 1) return inner!;
        final dy = entrance == TimelineEntranceStyle.grow ? (1 - t) * 14 : 0.0;
        return Transform.translate(offset: Offset(0, dy), child: inner);
      },
      child: child,
    );
  }
}
