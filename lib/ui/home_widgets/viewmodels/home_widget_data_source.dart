// 快照构建读取的数据，全部经已有的查询（私密日记的排除口径与日历、首页
// 一致，见 docs/rules/notebooks.md）。抽成接口是为了让快照构建可以脱离
// 数据库单测（`test/ui/home_widgets/` 里的假数据源）。

import 'dart:io';

import 'package:drift/drift.dart' show Variable;

import '../../../core/database/app_database.dart';
import '../../../core/services/day_start_settings.dart';
import '../../../core/services/home_widgets/home_widget_content.dart';
import '../../notebooks/models/notebook_scope_resolver.dart';
import '../../notebooks/viewmodels/notebook_tree.dart';
import '../../notebooks/viewmodels/notebook_view.dart';

/// 当天的一段已完成专注记录（专注小组件 4×2 使用）。
class HomeWidgetFocusSession {
  const HomeWidgetFocusSession({
    required this.title,
    required this.focusedSeconds,
    required this.endedAt,
  });

  /// 关联待办的标题；未关联或已删除时为空字符串（由快照构建兜底为“自由专注”）。
  final String title;
  final int focusedSeconds;
  final DateTime endedAt;
}

/// 一本可写日记本的摘要（日记本小组件使用，只含普通、非私密、未合上的本子）。
class HomeWidgetNotebookSummary {
  const HomeWidgetNotebookSummary({
    required this.notebook,
    required this.entryCount,
    required this.lastEntryAt,
    required this.entryCreatedAts,
  });

  final NotebookView notebook;

  /// 未删除、未归档的篇数（与书架口径一致）。
  final int entryCount;

  /// 最近一篇可见日记的发表时间；空本子为 null。
  final DateTime? lastEntryAt;

  /// 全部未删除成员的发表时间（含归档与未解封胶囊，供 `NotebookGoalProgress` 算目标进度）。
  final List<DateTime> entryCreatedAts;
}

abstract class HomeWidgetDataSource {
  /// [day] 当天写下的字数（按 `TextStats` 口径，不含私密日记）。
  Future<int> wordsOn(
    DateTime day, {
    DayBoundary boundary = DayBoundary.midnight,
  });

  /// 未完成待办的截止日（`YYYY-MM-DD`；没有截止日为 null）。
  Future<List<String?>> openTodoDueDates();

  /// 能写进去的日记本：普通（非智能）、非私密（含继承）、未合上的本子，
  /// id → 名字。快速记录的“写进日记本”只认这里面的。
  Future<Map<String, String>> writableNotebooks();

  /// 各可写日记本当前有效的章节 id（日记本 id → 章节 id 集合）。
  /// 快速记录的“写进章节”只认这里面的，章节删除或转移后快照立即剔除。
  Future<Map<String, Set<String>>> writableNotebookChapters() async =>
      const <String, Set<String>>{};

  /// 全部纪念日（置顶在前）。
  Future<List<Anniversary>> anniversaries();

  /// 这天的心情（日期键 `YYYY-MM-DD` → 心情）；认不出的值不在其中。
  Future<Map<String, DayMood>> dayMoods();

  /// `[start, end)` 内的日历打点（不含私密日记，与日历同一查询）。
  Future<List<DiaryCalendarMarker>> markersBetween(
    DateTime start,
    DateTime end,
  );

  /// 未完成的待办。
  Future<List<TodoRow>> openTodos();

  /// 最近完成的待办（按完成时间倒序，最多几百条）。
  Future<List<TodoRow>> completedTodos();

  /// 待办清单。
  Future<List<TodoListRow>> todoLists();

  /// 发表时间落在任一 `[start, end)` 内的日记（不含私密日记，与日历的那年今日
  /// 同一查询；含未到期的胶囊，由调用方排除）。
  Future<List<DiaryWithTags>> diariesCreatedInRanges(
    List<(DateTime, DateTime)> ranges,
  );

  /// 最近日记的一个来源下按发表时间从新到旧的前 [limit] 篇：不含归档、私密日记与
  /// 未到期的胶囊。来源已失效（日记本被删除或变成私密、标签不存在）时为空。
  Future<List<DiaryWithTags>> recentDiaries(
    RecentDiariesSource source, {
    String? notebookId,
    String? tagName,
    required DateTime now,
    required int limit,
    DayBoundary boundary = DayBoundary.midnight,
  });

  /// 照片回忆的候选：全部（[notebookId] 为 null）或某个日记本里可能带图的日记
  /// （有封面或正文里有图片块），按发表时间从新到旧的前 [limit] 篇，含归档，不含
  /// 私密日记与未到期的胶囊。日记本已不能看时为空。
  Future<List<DiaryWithTags>> photoDiaries({
    String? notebookId,
    required DateTime now,
    required int limit,
    DayBoundary boundary = DayBoundary.midnight,
  });

  /// 能看的日记本：非私密（含继承）的普通与智能日记本，id → 名字。最近日记的
  /// “某个日记本”只认这里面的。
  Future<Map<String, String>> readableNotebooks();

  /// 现有标签的名字。
  Future<Set<String>> tagNames();

  /// 日记图片来源对应的本机文件：只认存在的本地文件（网络图片、内置示例图与
  /// base64 内嵌图不交给小组件），否则为 null。
  String? localImage(String source);

  /// [day] 当天开始的专注记录（按结束时间倒序）。
  Future<List<HomeWidgetFocusSession>> focusSessionsOn(
    DateTime day, {
    DayBoundary boundary = DayBoundary.midnight,
  }) async => const <HomeWidgetFocusSession>[];

  /// 可写（普通、非私密含继承、未合上）的日记本详情，按书架顺序。
  Future<List<HomeWidgetNotebookSummary>> writableNotebookDetails() async =>
      const <HomeWidgetNotebookSummary>[];

  /// 全部打卡行（按拖动顺序）。
  Future<List<TodoRow>> todoHabits() async => const <TodoRow>[];

  /// 全部打卡记录。
  Future<List<TodoCheckinRow>> todoCheckins() async => const <TodoCheckinRow>[];
}

class DatabaseHomeWidgetDataSource implements HomeWidgetDataSource {
  DatabaseHomeWidgetDataSource(this._db);

  final AppDatabase _db;

  @override
  Future<int> wordsOn(
    DateTime day, {
    DayBoundary boundary = DayBoundary.midnight,
  }) async {
    final (start, end) = boundary.dayRange(day);
    final markers = await markersBetween(start, end);
    var words = 0;
    for (final marker in markers) {
      words += marker.wordCount;
    }
    return words;
  }

  @override
  Future<List<String?>> openTodoDueDates() async {
    final rows = await _db.getOpenTodos();
    return <String?>[for (final row in rows) row.dueDate];
  }

  @override
  Future<List<TodoRow>> openTodos() => _db.getOpenTodos();

  @override
  Future<List<TodoRow>> completedTodos() =>
      _db.watchCompletedTodos(limit: 200).first;

  @override
  Future<List<TodoListRow>> todoLists() => _db.getTodoLists();

  @override
  Future<List<Anniversary>> anniversaries() => _db.watchAnniversaries().first;

  @override
  Future<Map<String, DayMood>> dayMoods() async {
    final rows = await _db.watchDayMoods().first;
    return <String, DayMood>{
      for (final row in rows)
        if (DayMood.parse(row.mood) case final DayMood mood) row.day: mood,
    };
  }

  @override
  Future<List<DiaryCalendarMarker>> markersBetween(
    DateTime start,
    DateTime end,
  ) => _db.watchDiaryMarkersInRange(start, end).first;

  @override
  Future<List<DiaryWithTags>> diariesCreatedInRanges(
    List<(DateTime, DateTime)> ranges,
  ) => _db.watchDiariesCreatedInRanges(ranges).first;

  @override
  Future<List<DiaryWithTags>> recentDiaries(
    RecentDiariesSource source, {
    String? notebookId,
    String? tagName,
    required DateTime now,
    required int limit,
    DayBoundary boundary = DayBoundary.midnight,
  }) async {
    var scope = DiaryListScope.all;
    var tagIds = const <int>[];
    if (source == RecentDiariesSource.notebook) {
      final notebookScope = await _readableNotebookScope(
        notebookId,
        boundary: boundary,
      );
      if (notebookScope == null) return const [];
      scope = notebookScope;
    } else if (source == RecentDiariesSource.tag) {
      final tags = await _db.watchAllTags().first;
      final tag = tags.where((tag) => tag.name == tagName).firstOrNull;
      if (tag == null) return const [];
      tagIds = <int>[tag.id];
    }
    // 未到期的胶囊发表时间就是解封日，按发表时间倒序会排在最前面，在 SQL 里排除，
    // 不让它们占掉 [limit]。
    final filter = DiaryScopePredicate(
      sql:
          '(d.capsule_unlock_at IS NULL OR d.capsule_unlock_at <= ?)'
          '${source == RecentDiariesSource.pinned ? ' AND d.is_pinned = 1' : ''}',
      variables: <Variable<Object>>[Variable<DateTime>(now)],
    );
    return _db
        .watchDiaries(
          scope: scope,
          requiredTagIds: tagIds,
          sortMode: DiarySortMode.createdDesc,
          filter: filter,
          limit: limit,
        )
        .first;
  }

  @override
  Future<List<DiaryWithTags>> photoDiaries({
    String? notebookId,
    required DateTime now,
    required int limit,
    DayBoundary boundary = DayBoundary.midnight,
  }) async {
    var scope = DiaryListScope.all;
    if (notebookId != null) {
      final notebookScope = await _readableNotebookScope(
        notebookId,
        boundary: boundary,
      );
      if (notebookScope == null) return const [];
      scope = notebookScope;
    }
    // 与探索页“最近带图的日记”同一个粗筛（有封面或正文里有图片块）；图片是否真是
    // 本机文件由快照构建逐篇判断。
    final filter = DiaryScopePredicate(
      sql:
          '(d.capsule_unlock_at IS NULL OR d.capsule_unlock_at <= ?) AND '
          '((d.cover IS NOT NULL AND trim(d.cover) <> \'\') '
          'OR d.content LIKE \'%"image"%\')',
      variables: <Variable<Object>>[Variable<DateTime>(now)],
    );
    return _db
        .watchDiaries(
          scope: scope,
          sortMode: DiarySortMode.createdDesc,
          includeArchived: true,
          filter: filter,
          limit: limit,
        )
        .first;
  }

  /// 能看的（非私密）日记本的查询范围：按发表时间而不是本子自己的排序（书序），
  /// 小组件上是“最近”。本子不存在或是私密的为 null。
  Future<DiaryListScope?> _readableNotebookScope(
    String? notebookId, {
    DayBoundary boundary = DayBoundary.midnight,
  }) async {
    final tree = NotebookTree(await _db.watchNotebooks().first);
    final notebook = notebookId == null ? null : tree[notebookId];
    if (notebook == null || notebook.isPrivate) return null;
    return resolveNotebookScope(
      notebook,
      tree: tree,
      sort: NotebookSort.createdDesc,
      boundary: boundary,
    );
  }

  @override
  Future<Map<String, String>> readableNotebooks() async {
    final rows = await _db.watchNotebooks().first;
    return <String, String>{
      for (final notebook in NotebookTree(rows).notebooks)
        if (!notebook.isPrivate) notebook.id: notebook.name,
    };
  }

  @override
  Future<Set<String>> tagNames() async => <String>{
    for (final tag in await _db.watchAllTags().first) tag.name,
  };

  @override
  String? localImage(String source) {
    final path = source.trim();
    if (path.isEmpty ||
        path.startsWith('asset:') ||
        path.contains('base64,') ||
        Uri.tryParse(path)?.hasScheme == true && !path.startsWith('/')) {
      return null;
    }
    try {
      return File(path).existsSync() ? path : null;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<Map<String, String>> writableNotebooks() async {
    final rows = await _db.watchNotebooks().first;
    return <String, String>{
      for (final notebook in NotebookTree(rows).notebooks)
        if (notebook.isManual && !notebook.isPrivate && !notebook.isClosed)
          notebook.id: notebook.name,
    };
  }

  @override
  Future<Map<String, Set<String>>> writableNotebookChapters() async {
    final rows = await _db.watchNotebooks().first;
    return <String, Set<String>>{
      for (final notebook in NotebookTree(rows).notebooks)
        if (notebook.isManual && !notebook.isPrivate && !notebook.isClosed)
          notebook.id: <String>{
            for (final chapter in notebook.payload.chapters) chapter.id,
          },
    };
  }

  @override
  Future<List<HomeWidgetFocusSession>> focusSessionsOn(
    DateTime day, {
    DayBoundary boundary = DayBoundary.midnight,
  }) async {
    final (start, end) = boundary.dayRange(day);
    final rows = await _db.watchTodoFocusSince(start).first;
    final todayRows = <TodoFocusRow>[
      for (final row in rows)
        if (!row.startedAt.toLocal().isBefore(start) &&
            row.startedAt.toLocal().isBefore(end))
          row,
    ]..sort((a, b) => b.endedAt.compareTo(a.endedAt));
    if (todayRows.isEmpty) return const <HomeWidgetFocusSession>[];
    final titles = <String, String>{};
    for (final row in todayRows) {
      final todoId = row.todoId;
      if (todoId != null && !titles.containsKey(todoId)) {
        final todo = await _db.getTodo(todoId);
        titles[todoId] = todo?.title.trim() ?? '';
      }
    }
    return <HomeWidgetFocusSession>[
      for (final row in todayRows)
        HomeWidgetFocusSession(
          title: row.todoId == null ? '' : (titles[row.todoId!] ?? ''),
          focusedSeconds: row.focusedSeconds,
          endedAt: row.endedAt,
        ),
    ];
  }

  @override
  Future<List<HomeWidgetNotebookSummary>> writableNotebookDetails() async {
    final tree = NotebookTree(await _db.watchNotebooks().first);
    final writable = <NotebookView>[
      for (final notebook in tree.notebooks)
        if (notebook.isManual && !notebook.isPrivate && !notebook.isClosed)
          notebook,
    ];
    if (writable.isEmpty) return const <HomeWidgetNotebookSummary>[];
    final counts = await _db.watchManualNotebookEntryCounts().first;
    final now = DateTime.now();
    final result = <HomeWidgetNotebookSummary>[];
    for (final notebook in writable) {
      final contents = await _db.getNotebookContents(notebook.id);
      DateTime? lastEntryAt;
      final createdAts = <DateTime>[];
      for (final entry in contents) {
        createdAts.add(entry.createdAt);
        final locked =
            entry.capsuleUnlockAt != null &&
            now.isBefore(entry.capsuleUnlockAt!);
        if (!entry.isArchived && !locked) {
          if (lastEntryAt == null || entry.createdAt.isAfter(lastEntryAt)) {
            lastEntryAt = entry.createdAt;
          }
        }
      }
      result.add(
        HomeWidgetNotebookSummary(
          notebook: notebook,
          entryCount: counts[notebook.id] ?? 0,
          lastEntryAt: lastEntryAt,
          entryCreatedAts: createdAts,
        ),
      );
    }
    return result;
  }

  @override
  Future<List<TodoRow>> todoHabits() => _db.getTodoHabits();

  @override
  Future<List<TodoCheckinRow>> todoCheckins() =>
      _db.watchAllTodoCheckins().first;
}
