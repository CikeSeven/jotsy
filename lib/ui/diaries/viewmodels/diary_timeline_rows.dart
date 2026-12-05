import 'package:flutter/material.dart';

import '../../../core/database/app_database.dart';
import '../../../utils/text_stats.dart';
import '../../anniversaries/viewmodels/anniversary_calendar_index.dart';
import '../../calendar/viewmodels/calendar_holiday_day.dart';
import '../../notebooks/viewmodels/notebook_book_layout.dart';
import '../../todos/viewmodels/todo_calendar_index.dart';
import '../../todos/viewmodels/todo_habit_calendar.dart';
import '../models/diary_card_style/diary_card_style.dart';
import '../models/diary_card_style/diary_timeline_behavior.dart';
import '../models/time_capsule.dart';
import 'diary_draft_list_item.dart';
import 'diary_timeline_stats.dart';

/// 时间线列表中的一行数据（纯数据模型，供 Sliver 列表与吸顶锚点共用）。
sealed class TimelineRow {
  const TimelineRow({required this.rowKey, this.groupDate});

  final String rowKey;

  /// 该行归属的日期（本地零点），供吸顶日期锚、拨盘与跳转落点追踪。
  final DateTime? groupDate;
}

/// 顶部置顶日记横条（置顶不插队，原位置照常出现）。
final class TimelinePinnedStripRow extends TimelineRow {
  const TimelinePinnedStripRow({required this.diaries})
    : super(rowKey: 'timeline_pinned_strip');

  final List<DiaryWithTags> diaries;
}

/// 顶部“此刻”快速新建入口 + 有草稿时的“继续写”胶囊。
final class TimelineComposerRow extends TimelineRow {
  const TimelineComposerRow({this.latestDraft, this.connectBottom = true})
    : super(rowKey: 'timeline_composer');

  final DiaryDraftListItem? latestDraft;
  final bool connectBottom;
}

/// “那年今日 / 那年这周”横向回忆卡片条。
final class TimelineOtdRow extends TimelineRow {
  const TimelineOtdRow({
    required this.items,
    required this.range,
    super.groupDate,
  }) : super(rowKey: 'timeline_otd');

  final List<TimelineOtdItem> items;
  final TimelineOtdRange range;
}

/// 月份分隔卡（心情色带 / 纯统计）。
final class TimelineMonthCardRow extends TimelineRow {
  TimelineMonthCardRow({
    required this.year,
    required this.month,
    required this.summary,
    required this.isFiltered,
  }) : super(
         rowKey: 'timeline_month_${year}_$month',
         groupDate: DateTime(year, month),
       );

  final int year;
  final int month;
  final TimelineMonthSummary summary;
  final bool isFiltered;
}

/// 成书顺序日记本的章节分隔锚点（替代时间锚）。
final class TimelineChapterAnchorRow extends TimelineRow {
  TimelineChapterAnchorRow({
    required this.chapterIndex,
    required this.chapterId,
    required this.title,
    required this.entryCount,
    this.dateRangeStart,
    this.dateRangeEnd,
  }) : super(
         rowKey: 'timeline_chapter_${chapterId ?? 'unassigned'}_$chapterIndex',
         groupDate: dateRangeStart,
       );

  /// 从 1 开始的章节序号（未分章为 0）。
  final int chapterIndex;
  final String? chapterId;
  final String? title;
  final int entryCount;
  final DateTime? dateRangeStart;
  final DateTime? dateRangeEnd;
}

/// 日期分组锚点（大号日期 / 日期标签）。
final class TimelineDateAnchorRow extends TimelineRow {
  TimelineDateAnchorRow({
    required this.date,
    this.groupEndDate,
    required this.isToday,
    this.weekNumber,
    required this.entryCount,
    required this.wordCount,
    required this.streakDays,
    this.anniversaries = const <AnniversaryDayMark>[],
    this.holiday,
    this.dayMood,
    required this.isFirstAnchor,
  }) : super(
         rowKey:
             'timeline_anchor_${date.year}_${date.month}_${date.day}_${weekNumber ?? 0}',
         groupDate: date,
       );

  final DateTime date;
  final DateTime? groupEndDate;
  final bool isToday;
  final int? weekNumber;
  final int entryCount;
  final int wordCount;
  final int streakDays;
  final List<AnniversaryDayMark> anniversaries;
  final CalendarHolidayDay? holiday;
  final DayMood? dayMood;
  final bool isFirstAnchor;
}

/// 一条普通日记正文卡片。
final class TimelinePostRow extends TimelineRow {
  TimelinePostRow({
    required this.item,
    required super.groupDate,
    required this.isToday,
    required this.isLatestPost,
    required this.connectTop,
    required this.connectBottom,
    required this.postIndex,
  }) : super(rowKey: 'timeline_post_${item.diary.diaryId}');

  final DiaryWithTags item;
  final bool isToday;
  final bool isLatestPost;
  final bool connectTop;
  final bool connectBottom;
  final int postIndex;
}

/// 一条时间胶囊行（未解封锁定态 OR 今天刚解封的拆信态）。
final class TimelineCapsuleRow extends TimelineRow {
  TimelineCapsuleRow({
    required this.item,
    required super.groupDate,
    required this.isToday,
    required this.isSealed,
    required this.isUnlockedToday,
    required this.connectTop,
    required this.connectBottom,
    required this.postIndex,
  }) : super(rowKey: 'timeline_capsule_${item.diary.diaryId}');

  final DiaryWithTags item;
  final bool isToday;
  final bool isSealed;
  final bool isUnlockedToday;
  final bool connectTop;
  final bool connectBottom;
  final int postIndex;
}

/// 当天完成的待办与打卡汇总行（可折成一行或逐条列出）。
final class TimelineTodoSummaryRow extends TimelineRow {
  TimelineTodoSummaryRow({
    required this.date,
    required this.isToday,
    required this.completedTodos,
    required this.completedHabits,
    required this.totalHabitsDue,
    required this.connectTop,
    required this.connectBottom,
  }) : super(
         rowKey: 'timeline_todos_${date.year}_${date.month}_${date.day}',
         groupDate: date,
       );

  final DateTime date;
  final bool isToday;
  final List<TodoCalendarEntry> completedTodos;
  final List<TodoHabitMoment> completedHabits;
  final int totalHabitsDue;
  final bool connectTop;
  final bool connectBottom;
}

/// 每周 AI 回顾横幅行（只在每周边界处出现）。
final class TimelineWeeklyRecapRow extends TimelineRow {
  TimelineWeeklyRecapRow({
    required this.weekStart,
    required this.weekEnd,
    required this.weekNumber,
    required this.isCurrentWeek,
    required this.entryCount,
    required this.wordCount,
  }) : super(
         rowKey:
             'timeline_weekly_${weekStart.year}_${weekStart.month}_${weekStart.day}',
         groupDate: weekStart,
       );

  final DateTime weekStart;
  final DateTime weekEnd;
  final int weekNumber;
  final bool isCurrentWeek;
  final int entryCount;
  final int wordCount;
}

/// 将已加载的日记与联动数据编排成时间线的线性行序列（纯函数，易于单测）。
List<TimelineRow> buildTimelineRows({
  required List<DiaryWithTags> diaries,
  required DiaryTimelineStyle style,
  required DiaryTimelineBehavior behavior,
  required DiarySortMode sortMode,
  required DateTime now,
  required int firstWeekday,
  bool isBookOrder = false,
  bool isFiltered = false,
  List<DiaryWithTags> pinnedDiaries = const <DiaryWithTags>[],
  DiaryDraftListItem? latestDraft,
  List<TimelineOtdItem> otdItems = const <TimelineOtdItem>[],
  bool otdDismissedToday = false,
  Map<(int, int), TimelineMonthSummary> monthSummaries =
      const <(int, int), TimelineMonthSummary>{},
  int streakDays = 0,
  AnniversaryCalendarIndex? anniversaryIndex,
  Map<DateTime, DayMood> dayMoods = const <DateTime, DayMood>{},
  TodoCalendarIndex? todoIndex,
  TodoHabitCalendarIndex? habitIndex,
  int todayHabitsDueCount = 0,
  bool showHolidays = true,
  bool todosEnabled = false,
  bool aiRecapAvailable = false,
  List<NotebookChapter> bookChapters = const <NotebookChapter>[],
  Map<String, String?> entryChapters = const <String, String?>{},
}) {
  final rows = <TimelineRow>[];
  final today = DateUtils.dateOnly(now.toLocal());

  // 1. 顶部置顶横条（成书顺序下不显示）
  if (!isBookOrder && behavior.pinned && pinnedDiaries.isNotEmpty) {
    rows.add(
      TimelinePinnedStripRow(
        diaries: pinnedDiaries.take(behavior.pinnedMax).toList(growable: false),
      ),
    );
  }

  // 2. “此刻”快速新建 + 草稿续写胶囊
  if (behavior.composer) {
    rows.add(
      TimelineComposerRow(
        latestDraft: behavior.drafts ? latestDraft : null,
        connectBottom: diaries.isNotEmpty,
      ),
    );
  }

  // 3. 成书顺序日记本：按章节分组（时间线锚点替换为“01 章 · 章节名”）
  if (isBookOrder) {
    _appendBookOrderRows(
      rows: rows,
      diaries: diaries,
      now: now,
      today: today,
      chapters: bookChapters,
      entryChapters: entryChapters,
    );
    return rows;
  }

  final showOtd =
      !isFiltered &&
      behavior.onThisDay &&
      !otdDismissedToday &&
      otdItems.isNotEmpty;
  var otdInserted = false;

  // 若今天还没有日记，但有“那年今日”，放在“此刻”正下方
  final useUpdated = sortMode.field == DiarySortField.updatedAt;
  DateTime timestampOf(DiaryWithTags item) =>
      (useUpdated ? item.diary.updatedAt : item.diary.createdAt).toLocal();

  final hasTodayDiary = diaries.any(
    (d) => DateUtils.dateOnly(timestampOf(d)) == today,
  );
  if (showOtd && !hasTodayDiary) {
    rows.add(
      TimelineOtdRow(
        items: otdItems,
        range: behavior.onThisDayRange,
        groupDate: today,
      ),
    );
    otdInserted = true;
  }

  if (diaries.isEmpty) {
    return rows;
  }

  // 按分组键切分（保持输入顺序，兼容正序与倒序）
  final groups = <_TimelineGroup>[];
  for (final item in diaries) {
    final ts = timestampOf(item);
    final key = _groupKeyFor(ts, style.group, firstWeekday);
    if (groups.isEmpty || groups.last.key != key) {
      groups.add(
        _TimelineGroup(
          key: key,
          anchorDate: key.startDate,
          endDate: key.endDate,
          weekNumber: key.weekNumber,
          items: <DiaryWithTags>[item],
        ),
      );
    } else {
      groups.last.items.add(item);
    }
  }

  // 预先按周汇总每周的篇数与字数（用于 weeklyRecap）
  final weekStats = <DateTime, ({int entries, int words})>{};
  if (behavior.weeklyRecap && aiRecapAvailable) {
    for (final item in diaries) {
      final d = DateUtils.dateOnly(timestampOf(item));
      final ws = _startOfWeek(d, firstWeekday);
      final prev = weekStats[ws] ?? (entries: 0, words: 0);
      weekStats[ws] = (
        entries: prev.entries + 1,
        words: prev.words + TextStats.countWords(item.diary.contentText),
      );
    }
  }

  (int, int)? lastMonthKey;
  DateTime? lastWeekStart;
  var postIndex = 0;

  for (var gIdx = 0; gIdx < groups.length; gIdx += 1) {
    final group = groups[gIdx];
    final anchorDate = group.anchorDate;
    final monthKey = (anchorDate.year, anchorDate.month);

    // 月份分隔卡：首月之后每次换月时出现（如果用户选了按月分组且隐藏锚点，也仍展示）
    if (style.monthCard != TimelineMonthCardStyle.none &&
        lastMonthKey != null &&
        lastMonthKey != monthKey) {
      final summary =
          monthSummaries[monthKey] ??
          _fallbackMonthSummary(monthKey.$1, monthKey.$2, group.items);
      rows.add(
        TimelineMonthCardRow(
          year: monthKey.$1,
          month: monthKey.$2,
          summary: summary,
          isFiltered: isFiltered,
        ),
      );
    }
    lastMonthKey = monthKey;

    // 每周 AI 回顾横幅：在每次跨周时插入
    if (behavior.weeklyRecap && aiRecapAvailable) {
      final ws = _startOfWeek(anchorDate, firstWeekday);
      if (lastWeekStart != ws) {
        final stats = weekStats[ws];
        if (stats != null && stats.entries > 0) {
          final currentWs = _startOfWeek(today, firstWeekday);
          rows.add(
            TimelineWeeklyRecapRow(
              weekStart: ws,
              weekEnd: ws.add(const Duration(days: 6)),
              weekNumber: _weekOfYear(ws, firstWeekday),
              isCurrentWeek: ws == currentWs,
              entryCount: stats.entries,
              wordCount: stats.words,
            ),
          );
        }
        lastWeekStart = ws;
      }
    }

    final isTodayGroup =
        style.group == TimelineGroupBy.day && anchorDate == today;
    var groupWords = 0;
    for (final item in group.items) {
      groupWords += TextStats.countWords(item.diary.contentText);
    }

    // 日期锚点
    if (style.anchor != TimelineAnchorStyle.none) {
      final anniversaries =
          behavior.dayChips &&
              style.group == TimelineGroupBy.day &&
              anniversaryIndex != null
          ? anniversaryIndex.marksOn(anchorDate)
          : const <AnniversaryDayMark>[];
      final holiday =
          behavior.dayChips &&
              style.group == TimelineGroupBy.day &&
              showHolidays
          ? CalendarHolidayDay.of(anchorDate)
          : null;
      final dayMood = behavior.dayChips && style.group == TimelineGroupBy.day
          ? dayMoods[anchorDate]
          : null;
      rows.add(
        TimelineDateAnchorRow(
          date: anchorDate,
          groupEndDate: group.endDate,
          isToday: isTodayGroup,
          weekNumber: group.weekNumber,
          entryCount: group.items.length,
          wordCount: groupWords,
          streakDays: isTodayGroup ? streakDays : 0,
          anniversaries: anniversaries,
          holiday: holiday,
          dayMood: dayMood,
          isFirstAnchor: gIdx == 0,
        ),
      );
    }

    // “那年今日”贴在今天日期锚之后、今天第一篇日记之前
    if (showOtd && !otdInserted && isTodayGroup) {
      rows.add(
        TimelineOtdRow(
          items: otdItems,
          range: behavior.onThisDayRange,
          groupDate: anchorDate,
        ),
      );
      otdInserted = true;
    }

    // 该分组下的日记与时间胶囊
    final completedTodos =
        todosEnabled &&
            behavior.todos != TimelineTodosMode.none &&
            style.group == TimelineGroupBy.day &&
            todoIndex != null
        ? todoIndex
              .entriesOn(anchorDate)
              .where((e) => e.done && !e.projected)
              .toList(growable: false)
        : const <TodoCalendarEntry>[];
    final completedHabits =
        todosEnabled &&
            behavior.todos != TimelineTodosMode.none &&
            style.group == TimelineGroupBy.day &&
            habitIndex != null
        ? habitIndex.momentsOn(anchorDate)
        : const <TodoHabitMoment>[];
    final hasTodoRow = completedTodos.isNotEmpty || completedHabits.isNotEmpty;

    for (var i = 0; i < group.items.length; i += 1) {
      final item = group.items[i];
      final capsule = TimeCapsuleState.fromFields(
        lockedAt: item.diary.capsuleLockedAt,
        unlockAt: item.diary.capsuleUnlockAt,
        now: now,
      );
      final isLastInTimeline =
          gIdx == groups.length - 1 &&
          i == group.items.length - 1 &&
          !hasTodoRow;
      final connectTop = !(gIdx == 0 && i == 0 && !behavior.composer);
      final connectBottom = !isLastInTimeline;
      final unlockedToday =
          capsule.isCapsule &&
          !capsule.isLocked &&
          capsule.unlockAt != null &&
          DateUtils.dateOnly(capsule.unlockAt!.toLocal()) == today;

      if (capsule.isLocked || unlockedToday) {
        rows.add(
          TimelineCapsuleRow(
            item: item,
            groupDate: anchorDate,
            isToday: isTodayGroup,
            isSealed: capsule.isLocked,
            isUnlockedToday: unlockedToday,
            connectTop: connectTop,
            connectBottom: connectBottom,
            postIndex: postIndex,
          ),
        );
      } else {
        rows.add(
          TimelinePostRow(
            item: item,
            groupDate: anchorDate,
            isToday: isTodayGroup,
            isLatestPost:
                postIndex == 0 &&
                sortMode.direction == DiarySortDirection.descending,
            connectTop: connectTop,
            connectBottom: connectBottom,
            postIndex: postIndex,
          ),
        );
      }
      postIndex += 1;
    }

    // 当天完成的待办与打卡行
    if (hasTodoRow) {
      rows.add(
        TimelineTodoSummaryRow(
          date: anchorDate,
          isToday: isTodayGroup,
          completedTodos: completedTodos,
          completedHabits: completedHabits,
          totalHabitsDue: isTodayGroup
              ? todayHabitsDueCount
              : completedHabits.length,
          connectTop: true,
          connectBottom: gIdx < groups.length - 1,
        ),
      );
    }
  }

  return rows;
}

void _appendBookOrderRows({
  required List<TimelineRow> rows,
  required List<DiaryWithTags> diaries,
  required DateTime now,
  required DateTime today,
  required List<NotebookChapter> chapters,
  required Map<String, String?> entryChapters,
}) {
  if (diaries.isEmpty) return;
  final chapterOrder = <String, int>{
    for (var i = 0; i < chapters.length; i += 1) chapters[i].id: i + 1,
  };
  final chapterTitleById = <String, String>{
    for (final c in chapters) c.id: c.title,
  };

  // 先统计每章的日期范围与篇数
  final chapterItems = <String?, List<DiaryWithTags>>{};
  for (final item in diaries) {
    final cid = validNotebookChapterId(
      chapters,
      entryChapters[item.diary.diaryId],
    );
    (chapterItems[cid] ??= <DiaryWithTags>[]).add(item);
  }

  String? lastChapterId = '__unset__';
  for (var i = 0; i < diaries.length; i += 1) {
    final item = diaries[i];
    final cid = validNotebookChapterId(
      chapters,
      entryChapters[item.diary.diaryId],
    );
    if (cid != lastChapterId) {
      final bucket = chapterItems[cid] ?? const <DiaryWithTags>[];
      DateTime? start;
      DateTime? end;
      for (final d in bucket) {
        final day = DateUtils.dateOnly(d.diary.createdAt.toLocal());
        if (start == null || day.isBefore(start)) start = day;
        if (end == null || day.isAfter(end)) end = day;
      }
      rows.add(
        TimelineChapterAnchorRow(
          chapterIndex: cid == null ? 0 : (chapterOrder[cid] ?? 0),
          chapterId: cid,
          title: cid == null ? null : chapterTitleById[cid],
          entryCount: bucket.length,
          dateRangeStart: start,
          dateRangeEnd: end,
        ),
      );
      lastChapterId = cid;
    }

    final day = DateUtils.dateOnly(item.diary.createdAt.toLocal());
    final capsule = TimeCapsuleState.fromFields(
      lockedAt: item.diary.capsuleLockedAt,
      unlockAt: item.diary.capsuleUnlockAt,
      now: now,
    );
    final unlockedToday =
        capsule.isCapsule &&
        !capsule.isLocked &&
        capsule.unlockAt != null &&
        DateUtils.dateOnly(capsule.unlockAt!.toLocal()) == today;

    if (capsule.isLocked || unlockedToday) {
      rows.add(
        TimelineCapsuleRow(
          item: item,
          groupDate: day,
          isToday: day == today,
          isSealed: capsule.isLocked,
          isUnlockedToday: unlockedToday,
          connectTop: i > 0,
          connectBottom: i < diaries.length - 1,
          postIndex: i,
        ),
      );
    } else {
      rows.add(
        TimelinePostRow(
          item: item,
          groupDate: day,
          isToday: day == today,
          isLatestPost: false,
          connectTop: i > 0,
          connectBottom: i < diaries.length - 1,
          postIndex: i,
        ),
      );
    }
  }
}

TimelineMonthSummary _fallbackMonthSummary(
  int year,
  int month,
  List<DiaryWithTags> items,
) {
  final daysInMonth = DateUtils.getDaysInMonth(year, month);
  var words = 0;
  var photos = 0;
  final counts = List<int>.filled(daysInMonth + 1, 0);
  for (final item in items) {
    final local = item.diary.createdAt.toLocal();
    if (local.year == year && local.month == month) {
      counts[local.day.clamp(1, daysInMonth)] += 1;
      words += TextStats.countWords(item.diary.contentText);
      if (item.diary.cover != null && item.diary.cover!.trim().isNotEmpty) {
        photos += 1;
      }
    }
  }
  return TimelineMonthSummary(
    year: year,
    month: month,
    entryCount: items.length,
    wordCount: words,
    photoCount: photos,
    days: List<TimelineMonthDayMood>.unmodifiable(<TimelineMonthDayMood>[
      for (var d = 1; d <= daysInMonth; d += 1)
        TimelineMonthDayMood(
          day: d,
          date: DateTime(year, month, d),
          entryCount: counts[d],
        ),
    ]),
  );
}

@immutable
class _GroupKey {
  const _GroupKey({required this.startDate, this.endDate, this.weekNumber});

  final DateTime startDate;
  final DateTime? endDate;
  final int? weekNumber;

  @override
  bool operator ==(Object other) =>
      other is _GroupKey &&
      other.startDate == startDate &&
      other.endDate == endDate &&
      other.weekNumber == weekNumber;

  @override
  int get hashCode => Object.hash(startDate, endDate, weekNumber);
}

class _TimelineGroup {
  _TimelineGroup({
    required this.key,
    required this.anchorDate,
    required this.endDate,
    required this.weekNumber,
    required this.items,
  });

  final _GroupKey key;
  final DateTime anchorDate;
  final DateTime? endDate;
  final int? weekNumber;
  final List<DiaryWithTags> items;
}

_GroupKey _groupKeyFor(DateTime ts, TimelineGroupBy group, int firstWeekday) {
  final day = DateUtils.dateOnly(ts);
  return switch (group) {
    TimelineGroupBy.day => _GroupKey(startDate: day),
    TimelineGroupBy.week => () {
      final start = _startOfWeek(day, firstWeekday);
      return _GroupKey(
        startDate: start,
        endDate: start.add(const Duration(days: 6)),
        weekNumber: _weekOfYear(start, firstWeekday),
      );
    }(),
    TimelineGroupBy.month => _GroupKey(
      startDate: DateTime(day.year, day.month),
      endDate: DateTime(
        day.year,
        day.month,
        DateUtils.getDaysInMonth(day.year, day.month),
      ),
    ),
  };
}

DateTime _startOfWeek(DateTime day, int firstWeekday) {
  final normalizedFirst = firstWeekday.clamp(DateTime.monday, DateTime.sunday);
  final delta = (day.weekday - normalizedFirst + 7) % 7;
  return day.subtract(Duration(days: delta));
}

int _weekOfYear(DateTime weekStart, int firstWeekday) {
  final jan1 = DateTime(weekStart.year, 1, 1);
  final firstWeekStart = _startOfWeek(jan1, firstWeekday);
  final diff = weekStart.difference(firstWeekStart).inDays;
  return (diff ~/ 7) + 1;
}
