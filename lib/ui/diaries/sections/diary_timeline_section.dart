import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/expressive_motion.dart';
import '../../../core/database/app_database.dart';
import '../../app_surface/widgets/app_card_surface.dart';
import '../../widgets/container_transform/container_transform_source.dart';
import '../../widgets/fast_scroller/fast_scroller.dart';
import '../../widgets/glass/glass_reveal.dart';
import '../../widgets/launch_reveal.dart';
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
import '../../settings/providers/day_start_settings_provider.dart';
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
import '../providers/diary_link_providers.dart';
import '../providers/diary_timeline_data_providers.dart';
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
import '../widgets/diary_timeline/timeline_rail.dart';
import '../widgets/diary_timeline/timeline_top_rows.dart';

/// 日记页主时间线 Sliver 区块。
///
/// 职责边界：
/// - 仅在首页日记 Tab 处于 `DiaryLayoutMode.timeline` 时挂载；
/// - 完全读取独立的时间线样式 [timelineStyle]（不依赖列表 / 瀑布流卡片样式）；
/// - 按需订阅草稿、轻量概览、纪念日、心情、待办/打卡与 AI 回顾可用性；
/// - 经 `buildTimelineRows` 生成行序列并以 `SliverList` 渲染，把日期锚 / 章节锚的
///   `GlobalKey` 注册给 [timelineController]，并回报逻辑日记下标 ↔ sliver 行下标
///   映射 [onItemMapChanged] 供快速滚动条精确换算；
/// - 每行只在其首次出现时播一次入场动效，滚回顶部时不重播抖动。
class DiaryTimelineSection extends ConsumerStatefulWidget {
  const DiaryTimelineSection({
    super.key,
    required this.diaries,
    required this.query,
    required this.timelineStyle,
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
    this.reversed = false,
    this.hasMore = false,
    this.includePinnedStrip = true,
    this.onItemMapChanged,
    this.emptyState,
    this.releaseStartSwipe = false,
  });

  final List<DiaryWithTags> diaries;
  final DiaryPageQuery query;
  final DiaryTimelineStyle timelineStyle;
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

  /// 是否处于“最早的在前”反向模式（由外层 `CustomScrollView(reverse: true)` 渲染）。
  final bool reversed;

  /// 是否还有未加载的更早日记（决定视觉顶端轨道是否继续延伸）。
  final bool hasMore;

  /// 是否在 SliverList 内包含置顶横条；首页由独立 `SliverToBoxAdapter` 绘制时传 false，
  /// 避免长列表滚回顶部时受 `SliverList` 高度估算修正影响而闪现。
  final bool includePinnedStrip;

  /// 回报日记下标 ↔ sliver 行下标映射，供快速滚动条精准定位与防卡顿。
  final ValueChanged<FastScrollItemMap>? onItemMapChanged;
  final Widget? emptyState;
  final bool releaseStartSwipe;

  @override
  ConsumerState<DiaryTimelineSection> createState() =>
      _DiaryTimelineSectionState();

  /// 测试用：读取当前已记录播放过入场动效的行键数量，用于校验集合不会随滚
  /// 动大型时间线无限增长。
  @visibleForTesting
  static int debugEnteredRowKeyCount(State state) =>
      (state as _DiaryTimelineSectionState)._enteredRowKeys.length;
}

class _DiaryTimelineSectionState extends ConsumerState<DiaryTimelineSection> {
  /// 已播放过首屏入场动效的行键：滚走再滚回时不再重播入场位移动画。
  final Set<String> _enteredRowKeys = <String>{};

  @override
  void didUpdateWidget(covariant DiaryTimelineSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.reversed != widget.reversed ||
        oldWidget.query.scope != widget.query.scope) {
      _enteredRowKeys.clear();
    }
  }

  @override
  Widget build(BuildContext context) {
    final tl = widget.timelineStyle;
    final behavior = ref.watch(diaryTimelineBehaviorProvider);
    final features = ref.watch(appFeaturesProvider);
    final commentsEnabled = ref.watch(diaryCommentsEnabledProvider);
    final now = DateTime.now();
    final boundary = ref.watch(diaryDayBoundaryProvider);
    final today = ref.watch(diaryTodayProvider);
    final firstWeekday = watchGoalFirstWeekday(context, ref);
    final isFiltered =
        widget.query.requiredTagIds.isNotEmpty ||
        widget.query.keyword.trim().isNotEmpty;

    final pinnedDiaries = widget.includePinnedStrip && behavior.pinned
        ? ref
                  .watch(
                    pinnedDiariesProvider(
                      DiaryPageQuery(
                        keyword: widget.query.keyword,
                        requiredTagIds: widget.query.requiredTagIds,
                        limit: behavior.pinnedMax,
                        sortMode: widget.query.sortMode,
                        scope: widget.query.scope,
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
        !widget.isBookOrder &&
        (behavior.onThisDay ||
            tl.monthCard != TimelineMonthCardStyle.none ||
            behavior.dayChips);
    final overviews = needsOverviews
        ? ref.watch(timelineOverviewsProvider(widget.query.scope)).value ??
              const <ExploreDiaryOverview>[]
        : const <ExploreDiaryOverview>[];

    final otdDismissedToday = ref
        .watch(timelineOtdDismissedDayProvider.notifier)
        .isDismissedOn(today);
    // 监听字符串状态本身，点击 ✕ 关闭时立即重建。
    ref.watch(timelineOtdDismissedDayProvider);

    final otdItems =
        !widget.isBookOrder &&
            !isFiltered &&
            behavior.onThisDay &&
            !otdDismissedToday
        ? computeTimelineOnThisDay(
            overviews: overviews,
            today: today,
            range: behavior.onThisDayRange,
            moodPalette: widget.moodPalette,
            boundary: boundary,
          )
        : const <TimelineOtdItem>[];

    final dayMoods =
        !widget.isBookOrder &&
            (behavior.dayChips || tl.monthCard == TimelineMonthCardStyle.mood)
        ? ref.watch(dayMoodsProvider).value ?? const <DateTime, DayMood>{}
        : const <DateTime, DayMood>{};

    final monthSummaries =
        !widget.isBookOrder && tl.monthCard != TimelineMonthCardStyle.none
        ? computeTimelineMonthSummaries(
            overviews: overviews,
            dayMoods: dayMoods,
            moodPalette: widget.moodPalette,
            requiredTagIds: widget.query.requiredTagIds.toSet(),
            keyword: widget.query.keyword,
            boundary: boundary,
          )
        : const <(int, int), TimelineMonthSummary>{};

    final streakDays = !widget.isBookOrder
        ? computeTimelineStreak(overviews, today, boundary: boundary)
        : 0;

    final anniversaryIndex =
        !widget.isBookOrder &&
            behavior.dayChips &&
            features.anniversariesEnabled
        ? ref.watch(anniversaryCalendarIndexProvider)
        : null;

    final todosActive =
        !widget.isBookOrder &&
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
        !widget.isBookOrder &&
        behavior.weeklyRecap &&
        ref.watch(aiModuleAvailableProvider(AiModule.recap));

    final entryChapters = widget.isBookOrder && widget.notebookId != null
        ? ref.watch(notebookEntryChaptersProvider(widget.notebookId!)).value ??
              const <String, String?>{}
        : const <String, String?>{};
    final backlinkCounts = tl.showLinks
        ? ref.watch(diaryBacklinkCountsProvider).value ?? const <String, int>{}
        : const <String, int>{};

    final rows = buildTimelineRows(
      diaries: widget.diaries,
      style: tl,
      behavior: behavior,
      sortMode: widget.query.sortMode,
      now: now,
      firstWeekday: firstWeekday,
      isBookOrder: widget.isBookOrder,
      isFiltered: isFiltered,
      reversed: widget.reversed,
      hasMore: widget.hasMore,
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
      bookChapters: widget.bookChapters,
      entryChapters: entryChapters,
      boundary: boundary,
    );

    final itemRowIndices = <int>[
      for (var i = 0; i < rows.length; i += 1)
        if (rows[i] is TimelinePostRow || rows[i] is TimelineCapsuleRow) i,
    ];
    widget.onItemMapChanged?.call(
      FastScrollItemMap(
        sliverChildCount: rows.length,
        rowIndicesOfItems: itemRowIndices,
      ),
    );

    if (widget.diaries.isEmpty && rows.isEmpty) {
      return SliverFillRemaining(
        hasScrollBody: false,
        child: LaunchReveal(
          slot: LaunchRevealSlot.content(0),
          child: widget.emptyState ?? const DiariesEmptyState(),
        ),
      );
    }

    final anchorDatesInRowOrder = <DateTime>[
      for (final row in rows)
        if (row is TimelineDateAnchorRow) DateUtils.dateOnly(row.date),
    ];
    final activeDates = anchorDatesInRowOrder.toSet();
    final visualDatesTopToBottom = widget.reversed
        ? anchorDatesInRowOrder.reversed.toList(growable: false)
        : anchorDatesInRowOrder;
    final activeChapters = <String>{
      for (final row in rows)
        if (row is TimelineChapterAnchorRow) row.chapterId ?? '__unassigned__',
    };
    widget.timelineController.pruneKeys(
      activeDates: activeDates,
      activeChapters: activeChapters,
      visualDatesTopToBottom: visualDatesTopToBottom,
    );

    final appCardsGlass = AppCardSurface.isGlass(context);
    final postGlass = tl.glass && tl.material != TimelineCardMaterial.flat;
    final launchRevealProgress = LaunchRevealScope.maybeOf(context);
    final launchRevealing =
        launchRevealProgress != null && !launchRevealProgress.isCompleted;

    return SliverPadding(
      padding: const EdgeInsets.symmetric(
        horizontal: kTimelineHorizontalPadding,
      ),
      sliver: SliverList.builder(
        itemCount: widget.diaries.isEmpty ? rows.length + 1 : rows.length,
        findChildIndexCallback: (Key key) {
          if (key is! ValueKey<String>) return null;
          for (var i = 0; i < rows.length; i += 1) {
            if (rows[i].rowKey == key.value) return i;
          }
          return null;
        },
        itemBuilder: (BuildContext context, int index) {
          if (index >= rows.length) {
            final empty = Padding(
              padding: const EdgeInsets.only(top: 32),
              child: widget.emptyState ?? const DiariesEmptyState(),
            );
            final emptySlot = _launchRevealSlotFor(index, behavior.entrance);
            return emptySlot == null
                ? empty
                : LaunchReveal(slot: emptySlot, child: empty);
          }
          final row = rows[index];
          final child = _buildRow(
            context: context,
            ref: ref,
            row: row,
            behavior: behavior,
            commentsEnabled: commentsEnabled,
            calendarEnabled: features.calendar,
            backlinkCounts: backlinkCounts,
            now: now,
          );
          final itemKey = ValueKey<String>(row.rowKey);
          final isStaticEdgeRow =
              row is TimelinePinnedStripRow || row is TimelineComposerRow;
          final eligibleForEntrance = !isStaticEdgeRow && index <= 10;
          // 仅把有资格播放入场动效的前 11 项记录进 _enteredRowKeys，避免长时间
          // 浏览大型时间线时集合持续增长；冷启动揭幕期间同步记入，防止揭幕结束
          // 后首屏已露出的条目再次触发 _TimelineEntranceWrapper。
          final firstSeen =
              eligibleForEntrance && _enteredRowKeys.add(row.rowKey);
          final playEntrance = !launchRevealing && firstSeen;
          final entered = playEntrance
              ? _TimelineEntranceWrapper(
                  entrance: behavior.entrance,
                  child: child,
                )
              : child;
          // 按行类型与实际渲染表面分别判断是否使用玻璃揭幕（TimelinePostCard
          // 独立读取 tl.glass，AppCardSurface 跟随全局卡片玻璃，封存胶囊与锚点
          // 均为实色），避免实色卡片误入 GlassReveal 而跳过淡入。
          final rowUsesGlass = _rowUsesGlass(
            row,
            postGlass: postGlass,
            appCardsGlass: appCardsGlass,
          );
          final slot = _launchRevealSlotFor(index, behavior.entrance);
          final Widget revealed;
          if (slot == null) {
            revealed = widget.switchMotion == null
                ? KeyedSubtree(key: itemKey, child: entered)
                : entered;
          } else if (rowUsesGlass) {
            revealed = LaunchReveal.builder(
              key: widget.switchMotion == null ? itemKey : null,
              slot: slot,
              builder: (BuildContext context, double opacity, Widget? c) =>
                  GlassReveal(progress: opacity, child: c!),
              child: entered,
            );
          } else {
            revealed = LaunchReveal(
              key: widget.switchMotion == null ? itemKey : null,
              slot: slot,
              child: entered,
            );
          }
          if (widget.switchMotion case final motion?) {
            return DiaryListSwitchReveal(
              key: itemKey,
              motion: motion,
              index: index,
              glass: rowUsesGlass,
              child: revealed,
            );
          }
          return revealed;
        },
      ),
    );
  }

  static LaunchRevealSlot? _launchRevealSlotFor(
    int index,
    TimelineEntranceStyle entrance,
  ) => switch (entrance) {
    TimelineEntranceStyle.grow => LaunchRevealSlot.content(index),
    TimelineEntranceStyle.fade => LaunchRevealSlot.content(index, rise: 0),
    TimelineEntranceStyle.none => null,
  };

  static bool _rowUsesGlass(
    TimelineRow row, {
    required bool postGlass,
    required bool appCardsGlass,
  }) => switch (row) {
    TimelinePostRow() => postGlass,
    TimelinePinnedStripRow() ||
    TimelineComposerRow() ||
    TimelineOtdRow() ||
    TimelineMonthCardRow() ||
    TimelineTodoSummaryRow() ||
    TimelineWeeklyRecapRow() => appCardsGlass,
    TimelineCapsuleRow(:final isSealed) => !isSealed && appCardsGlass,
    TimelineDateAnchorRow() || TimelineChapterAnchorRow() => false,
  };

  Widget _buildRow({
    required BuildContext context,
    required WidgetRef ref,
    required TimelineRow row,
    required DiaryTimelineBehavior behavior,
    required bool commentsEnabled,
    required bool calendarEnabled,
    required Map<String, int> backlinkCounts,
    required DateTime now,
  }) {
    final tl = widget.timelineStyle;

    return switch (row) {
      TimelinePinnedStripRow() => TimelinePinnedStrip(
        diaries: row.diaries,
        onOpenDiary: (DiaryWithTags item) =>
            widget.onOpenDiary(item, null, null),
      ),
      TimelineComposerRow() => TimelineComposerRowWidget(
        railStyle: tl.rail,
        todayRail: tl.todayRail,
        connectTop: row.connectTop,
        connectBottom: row.connectBottom,
        latestDraft: row.latestDraft,
        onCreateDiary: widget.onCreateDiary,
        onCreatePhotoDiary: widget.onCreatePhotoDiary,
        onCreateVoiceDiary: widget.onCreateVoiceDiary,
        onResumeDraft: widget.onResumeDraft,
      ),
      TimelineOtdRow() => TimelineOtdStrip(
        railStyle: tl.rail,
        todayRail: tl.todayRail,
        items: row.items,
        range: row.range,
        connectTop: row.connectTop,
        connectBottom: row.connectBottom,
        onOpenDiaryId: widget.onOpenDiaryId,
        onDismissToday: () =>
            ref.read(timelineOtdDismissedDayProvider.notifier).dismissFor(now),
      ),
      TimelineMonthCardRow() => TimelineMonthCard(
        row: row,
        cardStyle: tl.monthCard,
        onJumpToDate: widget.onJumpToDate,
      ),
      TimelineChapterAnchorRow() => KeyedSubtree(
        key: widget.timelineController.keyForChapter(
          row.chapterId ?? '__unassigned__',
        ),
        child: TimelineChapterAnchorWidget(
          row: row,
          onTapChapter: widget.onOpenChapterDirectory,
        ),
      ),
      TimelineDateAnchorRow() => ListenableBuilder(
        listenable: widget.timelineController,
        builder: (BuildContext context, Widget? _) {
          final highlighted =
              widget.timelineController.highlightedDate ==
              DateUtils.dateOnly(row.date);
          return KeyedSubtree(
            key: widget.timelineController.keyForDate(row.date),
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
                if (widget.isSelectionMode) {
                  widget.onSelectDayEntries(row.date);
                } else {
                  widget.onOpenJumpSheet();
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
        timelineStyle: tl,
        behavior: behavior,
        moodPalette: widget.moodPalette,
        now: now,
        isSelectionMode: widget.isSelectionMode,
        isSelected: widget.selectedDiaryIds.contains(row.item.diary.diaryId),
        isReadingActive: widget.readingDiaryId == row.item.diary.diaryId,
        swipeArchiveEnabled: widget.swipeArchiveEnabled,
        commentsEnabled: commentsEnabled,
        commentCount: widget.commentCounts[row.item.diary.diaryId] ?? 0,
        backlinkCount: backlinkCounts[row.item.diary.diaryId] ?? 0,
        menuActions: widget.menuActions,
        readingLocator: widget.readingCardLocator,
        releaseStartSwipe: widget.releaseStartSwipe,
        onTap: (BuildContext cardCtx, DiaryWithTags item) {
          if (widget.isSelectionMode) {
            widget.onToggleSelection(item.diary.diaryId, false);
          } else {
            widget.onOpenDiary(
              item,
              null,
              ContainerTransformSource.capture(cardCtx),
            );
          }
        },
        onLongPress: (DiaryWithTags item) =>
            widget.onToggleSelection(item.diary.diaryId, true),
        onTapTag: (Tag tag) => unawaited(openDiaryTagSearch(context, tag.id)),
        onSwipeArchive: widget.onArchiveDiary == null
            ? null
            : (DiaryWithTags item) =>
                  widget.onArchiveDiary!(item.diary.diaryId),
      ),
      TimelineCapsuleRow() => TimelineCapsuleCard(
        row: row,
        style: tl,
        capsuleMode: behavior.capsule,
        now: now,
        onTap: () {
          if (widget.isSelectionMode) {
            widget.onToggleSelection(row.item.diary.diaryId, false);
          } else {
            widget.onOpenDiary(row.item, null, null);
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
        widget.onJumpToDate(date);
      case TimelineAnchorTap.jump:
        widget.onOpenJumpSheet();
      case TimelineAnchorTap.calendar:
        if (calendarEnabled) {
          _openInCalendar(ref, date);
        } else {
          widget.onOpenJumpSheet();
        }
    }
  }

  void _openInCalendar(WidgetRef ref, DateTime date) {
    ref.read(calendarFocusRequestProvider.notifier).request(date);
    ref.read(homeTabRequestProvider.notifier).request(HomeTab.calendar);
  }
}

/// 时间线首次入场动效（`轨道生长` / `淡入` / `无`，系统减少动画时一律无）。
class _TimelineEntranceWrapper extends StatelessWidget {
  const _TimelineEntranceWrapper({required this.entrance, required this.child});

  final TimelineEntranceStyle entrance;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (entrance == TimelineEntranceStyle.none ||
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
