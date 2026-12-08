part of 'app_database.dart';

/// 日记查询与映射实现。
///
/// 该分区负责：
/// - 列表监听（普通/归档/回收站）；
/// - 日历页月份打点与按日列表查询；
/// - metadata 条件检索；
/// - SQL 行记录映射为领域对象。
///
/// 除回收站外的全局查询都经 [_privateDiaryExclusionSql] 排除私密日记，并在
/// `readsFrom` 里订阅日记本两表（规则见 [_AppDatabaseDiaryScopeSql]）。
mixin _AppDatabaseDiaryQueries on _$AppDatabase, _AppDatabaseDiaryScopeSql {
  /// 监听全部未删除日记（包含归档与未归档）。
  ///
  /// 用于探索页这类“全量回顾/统计”场景，避免被列表筛选条件影响；也是导出
  /// 的候选集，私密日记不在其中。
  Stream<List<DiaryWithTags>> watchAllActiveDiaries() {
    return customSelect(
      '''
SELECT
  d.id,
  d.diary_id,
  d.title,
  d.content,
  d.content_text,
  d.cover,
  d.metadata,
  d.created_at,
  d.updated_at,
  d.is_archived,
  d.archived_at,
  d.is_pinned,
  d.capsule_unlock_at,
  d.capsule_locked_at,
  d.is_deleted,
  d.deleted_at,
  COALESCE(
    json_group_array(
      CASE
        WHEN t.id IS NOT NULL THEN json_object('id', t.id, 'name', t.name, 'color', t.color)
      END
    ),
    '[]'
  ) AS tags_json
FROM diaries d
LEFT JOIN diary_tags dt ON dt.diary_id = d.id
LEFT JOIN tags t ON t.id = dt.tag_id
WHERE d.is_deleted = 0
  AND (d.capsule_unlock_at IS NULL OR d.capsule_unlock_at <= ?)
  AND ${_privateDiaryExclusionSql('d.id')}
GROUP BY d.id
ORDER BY d.is_pinned DESC, d.updated_at DESC
''',
      variables: <Variable<Object>>[Variable<DateTime>(DateTime.now())],
      readsFrom: _diaryScopeReadsFrom(DiaryListScope.all, <TableInfo>[
        diaries,
        diaryTags,
        tags,
      ]),
    ).watch().map(_mapDiaryWithTagsRows);
  }

  /// 监听“导出日记”筛选页的轻量候选条目（含归档，不含已删除、未解封胶囊与私密日记）。
  ///
  /// 与 [watchAllActiveDiaries] 口径完全一致，但不读取正文 `content` / `content_text`
  /// 与 `metadata`，仅在用户确认导出后再按需用 [getActiveDiariesByIds] 载入完整篇目。
  Stream<List<DiaryExportCandidate>> watchActiveDiaryExportCandidates() {
    return customSelect(
      '''
SELECT
  d.diary_id,
  d.created_at,
  d.is_archived,
  (
    SELECT group_concat(dt.tag_id)
    FROM diary_tags dt
    WHERE dt.diary_id = d.id
  ) AS tag_ids
FROM diaries d
WHERE d.is_deleted = 0
  AND (d.capsule_unlock_at IS NULL OR d.capsule_unlock_at <= ?)
  AND ${_privateDiaryExclusionSql('d.id')}
ORDER BY d.is_pinned DESC, d.updated_at DESC
''',
      variables: <Variable<Object>>[Variable<DateTime>(DateTime.now())],
      readsFrom: _diaryScopeReadsFrom(DiaryListScope.all, <TableInfo>[
        diaries,
        diaryTags,
      ]),
    ).watch().map(
      (List<QueryRow> rows) => List<DiaryExportCandidate>.unmodifiable(
        rows.map(
          (QueryRow row) => DiaryExportCandidate(
            diaryId: row.read<String>('diary_id'),
            createdAt: _readDateTime(row, 'created_at'),
            isArchived: _readBool(row, 'is_archived'),
            tagIds: _parseIntList(row.data['tag_ids']),
          ),
        ),
      ),
    );
  }

  /// 按 `diaryId` 集合一次性读取完整的未删除非私密日记，保持与 [watchAllActiveDiaries]
  /// 一致的排序与胶囊/私密过滤口径。分批绑定参数以避开 SQLite 变量上限。
  Future<List<DiaryWithTags>> getActiveDiariesByIds(
    List<String> diaryIds,
  ) async {
    if (diaryIds.isEmpty) {
      return const <DiaryWithTags>[];
    }
    final now = DateTime.now();
    final byId = <String, DiaryWithTags>{};
    const batchSize = 400;
    for (var start = 0; start < diaryIds.length; start += batchSize) {
      final end = min(start + batchSize, diaryIds.length);
      final batch = diaryIds.sublist(start, end);
      final placeholders = List<String>.filled(batch.length, '?').join(', ');
      final rows = await customSelect(
        '''
SELECT
  d.id,
  d.diary_id,
  d.title,
  d.content,
  d.content_text,
  d.cover,
  d.metadata,
  d.created_at,
  d.updated_at,
  d.is_archived,
  d.archived_at,
  d.is_pinned,
  d.capsule_unlock_at,
  d.capsule_locked_at,
  d.is_deleted,
  d.deleted_at,
  COALESCE(
    json_group_array(
      CASE
        WHEN t.id IS NOT NULL THEN json_object('id', t.id, 'name', t.name, 'color', t.color)
      END
    ),
    '[]'
  ) AS tags_json
FROM diaries d
LEFT JOIN diary_tags dt ON dt.diary_id = d.id
LEFT JOIN tags t ON t.id = dt.tag_id
WHERE d.is_deleted = 0
  AND (d.capsule_unlock_at IS NULL OR d.capsule_unlock_at <= ?)
  AND ${_privateDiaryExclusionSql('d.id')}
  AND d.diary_id IN ($placeholders)
GROUP BY d.id
ORDER BY d.is_pinned DESC, d.updated_at DESC
''',
        variables: <Variable<Object>>[
          Variable<DateTime>(now),
          for (final id in batch) Variable<String>(id),
        ],
        readsFrom: _diaryScopeReadsFrom(DiaryListScope.all, <TableInfo>[
          diaries,
          diaryTags,
          tags,
        ]),
      ).get();
      for (final detail in _mapDiaryWithTagsRows(rows)) {
        byId[detail.diary.diaryId] = detail;
      }
    }
    // 保持传入的候选顺序（已按 is_pinned DESC, updated_at DESC 排好），并去重。
    final ordered = <DiaryWithTags>[];
    final seen = <String>{};
    for (final id in diaryIds) {
      if (!seen.add(id)) continue;
      final detail = byId[id];
      if (detail != null) ordered.add(detail);
    }
    return ordered;
  }

  /// 监听探索页轻量概览数据。
  ///
  /// 只读取统计与卡片展示需要的字段，刻意避开富文本 Delta `content`，
  /// 让探索页切入/刷新时不再被全量正文传输和正文图片解析拖慢。
  ///
  /// 默认含归档，不含已删除与未解封的胶囊。[scope] 默认全部日记（排除私密
  /// 日记）；日记本统计传日记本范围复用同一口径（成书顺序不影响这里的排序）。
  /// [includeArchived] 为 false 时只要未归档的（与首页列表的篇目一致，供
  /// 日记本头部卡片统计字数与时间跨度）。
  /// 标签在相关子查询里按日记聚合：主查询可沿更新时间索引读取，避免
  /// JOIN + GROUP BY 后把包含长正文纯文本的全库行再次放进临时排序表。
  Stream<List<ExploreDiaryOverview>> watchExploreDiaryOverviews({
    DiaryListScope scope = DiaryListScope.all,
    bool includeArchived = true,
  }) {
    final variables = <Variable<Object>>[Variable<DateTime>(DateTime.now())];
    final sql = StringBuffer('''
SELECT
  d.diary_id,
  d.title,
  d.content_text,
  d.cover,
  d.metadata,
  d.created_at,
  d.updated_at,
  (
    SELECT json_group_array(json_object('id', t.id, 'name', t.name, 'color', t.color))
    FROM diary_tags dt
    JOIN tags t ON t.id = dt.tag_id
    WHERE dt.diary_id = d.id
  ) AS tags_json
FROM diaries d
${_diaryScopeJoinSql(scope)}
WHERE d.is_deleted = 0
  AND (d.capsule_unlock_at IS NULL OR d.capsule_unlock_at <= ?)
''');
    if (!includeArchived) {
      sql.write('  AND d.is_archived = 0\n');
    }
    _writeDiaryScopeFilter(sql, variables, scope);
    sql.write('''
ORDER BY d.updated_at DESC, d.id DESC
''');
    return customSelect(
      sql.toString(),
      variables: variables,
      readsFrom: _diaryScopeReadsFrom(scope, <TableInfo>[
        diaries,
        diaryTags,
        tags,
      ]),
    ).watch().map(_mapExploreOverviewRows);
  }

  /// 分页读取媒体画廊的候选日记（含归档，不含回收站、未解封的时间胶囊与
  /// 私密日记），按发表时间排序，只取封面、正文原文与发表时间。
  ///
  /// 只取可能带图的行（有封面，或正文含 `"image"` 片段，与日记本统计页的
  /// [watchScopedMediaContents] 同一口径）：纯文字日记在数据库线程就排除，
  /// 画廊建全量图片索引时不必逐篇解析它们的正文。画廊按发表日期分组，必须
  /// 按发表时间分页，后来的一页才只会接在已有分组的末尾。[scope] 为“日记本
  /// 图片”筛选（全部 / 未收录 / 某本，经 [_writeDiaryScopeFilter]，私密口径
  /// 与首页列表一致）；[from] / [to] 为发表时间范围（含两端），为 null 时
  /// 不限；[newestFirst] 为 false 时从最早的一篇起。
  Future<List<DiaryMediaContent>> getGalleryMediaPage({
    required int limit,
    required int offset,
    DiaryListScope scope = DiaryListScope.all,
    bool newestFirst = true,
    DateTime? from,
    DateTime? to,
  }) {
    final variables = <Variable<Object>>[Variable<DateTime>(DateTime.now())];
    final sql = StringBuffer()
      ..writeln('SELECT d.diary_id, d.cover, d.content, d.created_at')
      ..writeln('FROM diaries d')
      ..write(_diaryScopeJoinSql(scope))
      ..writeln('WHERE d.is_deleted = 0')
      ..writeln(
        '  AND (d.capsule_unlock_at IS NULL OR d.capsule_unlock_at <= ?)',
      )
      ..writeln(
        '''  AND ((d.cover IS NOT NULL AND trim(d.cover) <> '') OR d.content LIKE '%"image"%')''',
      );
    _writeDiaryScopeFilter(sql, variables, scope);
    if (from != null) {
      sql.writeln('  AND d.created_at >= ?');
      variables.add(Variable<DateTime>(from));
    }
    if (to != null) {
      sql.writeln('  AND d.created_at <= ?');
      variables.add(Variable<DateTime>(to));
    }
    final direction = newestFirst ? 'DESC' : 'ASC';
    sql
      ..writeln('ORDER BY d.created_at $direction, d.id $direction')
      ..writeln('LIMIT ? OFFSET ?');
    variables
      ..add(Variable<int>(limit < 0 ? 0 : limit))
      ..add(Variable<int>(offset < 0 ? 0 : offset));
    return customSelect(
      sql.toString(),
      variables: variables,
      readsFrom: _diaryScopeReadsFrom(scope, <TableInfo>[diaries]),
    ).get().then(
      (rows) => List<DiaryMediaContent>.unmodifiable(<DiaryMediaContent>[
        for (final row in rows)
          DiaryMediaContent(
            diaryId: row.read<String>('diary_id'),
            cover: row.readNullable<String>('cover'),
            content: row.read<String>('content'),
            createdAt: _readDateTime(row, 'created_at'),
          ),
      ]),
    );
  }

  /// 监听已归档日记列表（仅归档且未删除，不含私密日记）。
  Stream<List<DiaryWithTags>> watchArchivedDiaries() {
    return customSelect(
      '''
SELECT
  d.id,
  d.diary_id,
  d.title,
  d.content,
  d.content_text,
  d.cover,
  d.metadata,
  d.created_at,
  d.updated_at,
  d.is_archived,
  d.archived_at,
  d.is_pinned,
  d.capsule_unlock_at,
  d.capsule_locked_at,
  d.is_deleted,
  d.deleted_at,
  COALESCE(
    json_group_array(
      CASE
        WHEN t.id IS NOT NULL THEN json_object('id', t.id, 'name', t.name, 'color', t.color)
      END
    ),
    '[]'
  ) AS tags_json,
  ${_diaryNotebooksJsonColumn('d.id')}
FROM diaries d
LEFT JOIN diary_tags dt ON dt.diary_id = d.id
LEFT JOIN tags t ON t.id = dt.tag_id
WHERE d.is_deleted = 0
  AND d.is_archived = 1
  AND ${_privateDiaryExclusionSql('d.id')}
GROUP BY d.id
ORDER BY d.is_pinned DESC, d.updated_at DESC
''',
      readsFrom: _diaryScopeReadsFrom(DiaryListScope.all, <TableInfo>[
        diaries,
        diaryTags,
        tags,
      ]),
    ).watch().map(_mapDiaryWithTagsRows);
  }

  /// 监听回收站日记列表（仅软删除记录）。
  ///
  /// 刻意不排除私密日记：回收站是唯一能恢复或彻底删除它们的地方，藏起来
  /// 就再也清不掉；界面经 [watchPrivateDiaryIds] 把私密日记显示为占位。
  Stream<List<DiaryWithTags>> watchDeletedDiaries() {
    return customSelect(
      '''
SELECT
  d.id,
  d.diary_id,
  d.title,
  d.content,
  d.content_text,
  d.cover,
  d.metadata,
  d.created_at,
  d.updated_at,
  d.is_archived,
  d.archived_at,
  d.is_pinned,
  d.capsule_unlock_at,
  d.capsule_locked_at,
  d.is_deleted,
  d.deleted_at,
  COALESCE(
    json_group_array(
      CASE
        WHEN t.id IS NOT NULL THEN json_object('id', t.id, 'name', t.name, 'color', t.color)
      END
    ),
    '[]'
  ) AS tags_json
FROM diaries d
LEFT JOIN diary_tags dt ON dt.diary_id = d.id
LEFT JOIN tags t ON t.id = dt.tag_id
WHERE d.is_deleted = 1
GROUP BY d.id
ORDER BY d.deleted_at DESC, d.updated_at DESC
''',
      readsFrom: <TableInfo<Table, Object>>{diaries, diaryTags, tags},
    ).watch().map(_mapDiaryWithTagsRows);
  }

  /// 日历按日期范围查询日记时共用的列与标签聚合（含归档，不含已删除与私密
  /// 日记，带所在日记本）。用到它的查询 `readsFrom` 须为 [_calendarReadsFrom]。
  String get _calendarDiaryWithTagsSelect =>
      '''
SELECT
  d.id,
  d.diary_id,
  d.title,
  d.content,
  d.content_text,
  d.cover,
  d.metadata,
  d.created_at,
  d.updated_at,
  d.is_archived,
  d.archived_at,
  d.is_pinned,
  d.capsule_unlock_at,
  d.capsule_locked_at,
  d.is_deleted,
  d.deleted_at,
  COALESCE(
    json_group_array(
      CASE
        WHEN t.id IS NOT NULL THEN json_object('id', t.id, 'name', t.name, 'color', t.color)
      END
    ),
    '[]'
  ) AS tags_json,
  ${_diaryNotebooksJsonColumn('d.id')}
FROM diaries d
LEFT JOIN diary_tags dt ON dt.diary_id = d.id
LEFT JOIN tags t ON t.id = dt.tag_id
WHERE d.is_deleted = 0
  AND ${_privateDiaryExclusionSql('d.id')}
''';

  Set<ResultSetImplementation<HasResultSet, dynamic>> get _calendarReadsFrom =>
      _diaryScopeReadsFrom(DiaryListScope.all, <TableInfo>[
        diaries,
        diaryTags,
        tags,
      ]);

  /// 监听“某天创建的日记列表”（含归档，不含已删除）。
  ///
  /// 日期按本地时区与 [boundary] 边界切分；开启跨日分界时，纯日期时间胶囊
  /// 仍保留在其解封日（`00:00` 哨兵不做跨日平移），查询窗口覆盖两者的并集后
  /// 在 Dart 侧按 [calendarDayOfDiary] 精确归日。
  Stream<List<DiaryWithTags>> watchDiariesCreatedOnDay(
    DateTime day, {
    DayBoundary boundary = DayBoundary.midnight,
  }) {
    final targetDay = _dateOnly(day);
    final queryStart = boundary.isShifted
        ? targetDay
        : boundary.dayStart(targetDay);
    final queryEnd = boundary.dayEndExclusive(targetDay);
    return customSelect(
      '''
$_calendarDiaryWithTagsSelect
  AND d.created_at >= ?
  AND d.created_at < ?
GROUP BY d.id
ORDER BY d.created_at ASC, d.updated_at ASC, d.id ASC
''',
      variables: <Variable<Object>>[
        Variable<DateTime>(queryStart),
        Variable<DateTime>(queryEnd),
      ],
      readsFrom: _calendarReadsFrom,
    ).watch().map((List<QueryRow> rows) {
      final mapped = _mapDiaryWithTagsRows(rows);
      if (!boundary.isShifted) return mapped;
      return mapped
          .where(
            (DiaryWithTags item) =>
                calendarDayOfDiary(item.diary, boundary: boundary) == targetDay,
          )
          .toList(growable: false);
    });
  }

  /// 监听单篇日记及其标签（含归档，不含回收站中的）；不存在或已删除时推送
  /// null。用于纪念日关联的日记：日记进回收站后关联显示为“已删除”，从回收站
  /// 恢复后自动回来。私密日记同样推送 null（纪念日不能成为看到私密日记的
  /// 入口），界面经 [isDiaryPrivate] 区分“已删除”与“私密”。
  Stream<DiaryWithTags?> watchActiveDiaryWithTags(String diaryId) {
    return customSelect(
      '''
$_calendarDiaryWithTagsSelect
  AND d.diary_id = ?
GROUP BY d.id
''',
      variables: <Variable<Object>>[Variable<String>(diaryId)],
      readsFrom: _calendarReadsFrom,
    ).watch().map((List<QueryRow> rows) {
      final mapped = _mapDiaryWithTagsRows(rows);
      return mapped.isEmpty ? null : mapped.first;
    });
  }

  /// 监听落在任一 `[start, end)` 区间内的日记（含归档，不含已删除与私密日记），
  /// 按创建时间倒序。
  ///
  /// 用于日历“那年今日”：区间由调用方按本地日期逐年算好再传入，而不是在
  /// SQL 里用 `strftime(..., 'localtime')` 取月日——时区换算交给 Dart 与
  /// 其他日历查询保持同一口径，也兼容早期以毫秒存储的时间戳。
  Stream<List<DiaryWithTags>> watchDiariesCreatedInRanges(
    List<(DateTime, DateTime)> ranges,
  ) {
    if (ranges.isEmpty) {
      return Stream<List<DiaryWithTags>>.value(const <DiaryWithTags>[]);
    }
    final conditions = List<String>.filled(
      ranges.length,
      '(d.created_at >= ? AND d.created_at < ?)',
    ).join(' OR ');
    return customSelect(
      '''
$_calendarDiaryWithTagsSelect
  AND ($conditions)
GROUP BY d.id
ORDER BY d.created_at DESC, d.id DESC
''',
      variables: <Variable<Object>>[
        for (final (start, end) in ranges) ...<Variable<Object>>[
          Variable<DateTime>(start),
          Variable<DateTime>(end),
        ],
      ],
      readsFrom: _calendarReadsFrom,
    ).watch().map(_mapDiaryWithTagsRows);
  }

  /// 监听“某月的日历打点元数据”（含归档，不含已删除）。
  ///
  /// 返回轻量结构 `DiaryCalendarMarker`，只用于月历标记渲染。
  Stream<List<DiaryCalendarMarker>> watchDiaryMarkersByMonth(
    DateTime month, {
    DayBoundary boundary = DayBoundary.midnight,
  }) {
    return watchDiaryMarkersForDaySpan(
      DateTime(month.year, month.month),
      DateTime(month.year, month.month + 1),
      boundary: boundary,
    );
  }

  /// 监听逻辑日期区间 `[startDay, endDayExclusive)` 内的日历打点元数据。
  ///
  /// 开启跨日分界时，普通日记按 `[boundary.dayStart(startDay), boundary.dayStart(endDayExclusive))`
  /// 归日，纯日期时间胶囊按解封日 `[startDay, endDayExclusive)` 保留，查询窗口覆盖
  /// 两者并集 `[startDay, boundary.dayStart(endDayExclusive))` 后在 Dart 侧精确过滤。
  Stream<List<DiaryCalendarMarker>> watchDiaryMarkersForDaySpan(
    DateTime startDay,
    DateTime endDayExclusive, {
    DayBoundary boundary = DayBoundary.midnight,
  }) {
    final start = _dateOnly(startDay);
    final end = _dateOnly(endDayExclusive);
    if (!boundary.isShifted) {
      return watchDiaryMarkersInRange(start, end);
    }
    return watchDiaryMarkersInRange(start, boundary.dayStart(end)).map(
      (List<DiaryCalendarMarker> markers) => markers
          .where((DiaryCalendarMarker marker) {
            final day = marker.calendarDay(boundary: boundary);
            return !day.isBefore(start) && day.isBefore(end);
          })
          .toList(growable: false),
    );
  }

  /// 监听 `[start, end)` 内的日历打点元数据（含归档，不含已删除）。
  ///
  /// 私密日记不留任何打点（连“这天写过”都不能透露）；普通日记里未解封的
  /// 胶囊仍照常打点显示锁，那是用户自己设下、本就知道的。
  ///
  /// 字数要按 `TextStats` 的口径（汉字与全角标点各算 1、非中文按词）计算，
  /// SQL 做不到，所以读出纯文本在映射时计数，并按 (diaryId, updatedAt) 缓存，
  /// 数据库流再次推送时未改动的日记不再重新扫描。
  ///
  /// 标签色与标签 id（日历按标签筛选用）各用一个相关子查询拼接，而不是
  /// JOIN + GROUP BY：每篇日记仍是一行，且打点不需要标签名。group_concat
  /// 本身不保证顺序，内层按标签 id 排序后再拼接，同一天的标签色点不会随
  /// 查询计划变化而换位。readsFrom 包含标签两表，增删标签或改标签色后日期
  /// 格会刷新。
  ///
  /// 所在的普通日记本（日历按日记本筛选用）同样是一个相关子查询，走
  /// `diary_notebooks` 复合主键的 diary_id 前缀；业务 id 是文本，用
  /// json_group_array 而不是逗号拼接，不依赖 id 里没有逗号。只收普通日记本：
  /// 智能日记本没有成员行，按规则现算不在打点范围内。私密日记整篇已被排除，
  /// 所以这里不会出现隐藏 / 上锁的本子。readsFrom 已含日记本两表（私密排除
  /// 依赖它们），加入 / 移出本子后日期格会刷新。
  Stream<List<DiaryCalendarMarker>> watchDiaryMarkersInRange(
    DateTime start,
    DateTime end,
  ) {
    return customSelect(
      '''
SELECT
  d.diary_id,
  d.created_at,
  d.cover,
  d.capsule_unlock_at,
  json_extract(d.metadata, '\$.capsule.precision') AS capsule_precision,
  d.updated_at,
  d.content_text,
  json_extract(d.metadata, '\$.context.moodEmoji') AS mood_emoji,
  json_extract(d.metadata, '\$.context.weather') AS weather,
  json_extract(d.metadata, '\$.context.weatherIconCode') AS weather_icon_code,
  (
    SELECT group_concat(color)
    FROM (
      SELECT t.color AS color
      FROM diary_tags dt
      JOIN tags t ON t.id = dt.tag_id
      WHERE dt.diary_id = d.id
      ORDER BY dt.tag_id
    )
  ) AS tag_colors,
  (
    SELECT group_concat(tag_id)
    FROM (
      SELECT dt.tag_id AS tag_id
      FROM diary_tags dt
      WHERE dt.diary_id = d.id
      ORDER BY dt.tag_id
    )
  ) AS tag_ids,
  (
    SELECT json_group_array(notebook_id)
    FROM (
      SELECT n.notebook_id AS notebook_id
      FROM diary_notebooks dn
      JOIN notebooks n ON n.id = dn.notebook_id
      WHERE dn.diary_id = d.id
        AND n.kind = '${NotebookKind.manual.name}'
      ORDER BY n.notebook_id
    )
  ) AS notebook_ids
FROM diaries d
WHERE d.is_deleted = 0
  AND d.created_at >= ?
  AND d.created_at < ?
  AND ${_privateDiaryExclusionSql('d.id')}
ORDER BY d.created_at ASC, d.id ASC
''',
      variables: <Variable<Object>>[
        Variable<DateTime>(start),
        Variable<DateTime>(end),
      ],
      readsFrom: _calendarReadsFrom,
    ).watch().map((rows) {
      return rows
          .map((row) {
            final diaryId = row.read<String>('diary_id');
            return DiaryCalendarMarker(
              diaryId: diaryId,
              createdAt: _readDateTime(row, 'created_at'),
              moodEmoji: _readTrimmedText(row, 'mood_emoji'),
              wordCount: DiaryWordCounts.of(
                diaryId: diaryId,
                updatedAt: _readDateTime(row, 'updated_at'),
                text: row.readNullable<String>('content_text') ?? '',
              ),
              cover: _readTrimmedText(row, 'cover'),
              weather: _readTrimmedText(row, 'weather'),
              weatherIconCode: _readTrimmedText(row, 'weather_icon_code'),
              capsuleUnlockAt: _readNullableDateTime(row, 'capsule_unlock_at'),
              capsulePrecision: _readTrimmedText(row, 'capsule_precision'),
              tagColors: _parseIntList(row.data['tag_colors']),
              tagIds: _parseIntList(row.data['tag_ids']),
              notebookIds: _parseStringArray(row.data['notebook_ids']),
            );
          })
          .toList(growable: false);
    });
  }

  /// 监听 `[start, end)` 内可能带正文图片、且没有显式封面的日记正文。
  ///
  /// 只在日历照片样式下订阅：`LIKE '%"image"%'` 先在数据库线程（后台
  /// isolate）里排除纯文字日记，UI 层只需解析少量候选正文。Quill 的
  /// `{"insert":{"image":…}}` 与旧版 AppFlowy 的 `"type":"image"` 都含该
  /// 片段，取图规则与日记卡片一致（见 DiaryCardViewData）。私密日记的图片
  /// 不进日历照片。
  Stream<List<DiaryImageCandidate>> watchDiaryImageCandidatesInRange(
    DateTime start,
    DateTime end,
  ) {
    return customSelect(
      '''
SELECT
  diary_id,
  updated_at,
  content
FROM diaries
WHERE is_deleted = 0
  AND created_at >= ?
  AND created_at < ?
  AND (cover IS NULL OR trim(cover) = '')
  AND content LIKE '%"image"%'
  AND ${_privateDiaryExclusionSql('diaries.id')}
ORDER BY created_at ASC, id ASC
''',
      variables: <Variable<Object>>[
        Variable<DateTime>(start),
        Variable<DateTime>(end),
      ],
      readsFrom: _diaryScopeReadsFrom(DiaryListScope.all, <TableInfo>[diaries]),
    ).watch().map((rows) {
      return rows
          .map((row) {
            return DiaryImageCandidate(
              diaryId: row.read<String>('diary_id'),
              updatedAt: _readDateTime(row, 'updated_at'),
              content: row.read<String>('content'),
            );
          })
          .toList(growable: false);
    });
  }

  /// 读取可空文本列并去首尾空白；非字符串（如 metadata 里写成数字）按
  /// toString 处理，空串视为 null。
  String? _readTrimmedText(QueryRow row, String columnName) {
    final value = row.data[columnName]?.toString().trim();
    return value == null || value.isEmpty ? null : value;
  }

  /// 解析 `group_concat` 拼出的逗号分隔整数；无标签时为 NULL。
  /// 解析 json_group_array 拼出的文本数组；没有元素时 SQLite 给 `[]`。
  List<String> _parseStringArray(Object? raw) {
    if (raw == null) {
      return const <String>[];
    }
    final decoded = jsonDecode(raw.toString());
    if (decoded is! List) {
      return const <String>[];
    }
    return List<String>.unmodifiable(decoded.whereType<String>());
  }

  List<int> _parseIntList(Object? raw) {
    if (raw == null) {
      return const <int>[];
    }
    return raw
        .toString()
        .split(',')
        .map((String part) => int.tryParse(part.trim()))
        .whereType<int>()
        .toList(growable: false);
  }

  /// 示例：按 metadata 指定路径和值检索日记。
  ///
  /// `jsonPath` 形如 `$.weather`，底层使用 SQLite JSON1 的 `json_extract`。
  /// 与其他全局查询一样不含私密日记。
  Future<List<Diary>> findDiariesByMetadataValue({
    required String jsonPath,
    required String expectedValue,
  }) async {
    final rows = await customSelect(
      '''
SELECT *
FROM diaries
WHERE is_deleted = 0
  AND is_archived = 0
  AND json_extract(metadata, ?) = ?
  AND ${_privateDiaryExclusionSql('diaries.id')}
ORDER BY updated_at DESC
''',
      variables: <Variable<Object>>[
        Variable<String>(jsonPath),
        Variable<String>(expectedValue),
      ],
      readsFrom: _diaryScopeReadsFrom(DiaryListScope.all, <TableInfo>[diaries]),
    ).get();

    return rows.map(_mapDiaryFromRow).toList();
  }

  /// 映射“日记 + 标签”聚合行。
  List<DiaryWithTags> _mapDiaryWithTagsRows(List<QueryRow> rows) {
    return rows
        .map((row) {
          final notebooksJson = row.readNullable<String>('notebooks_json');
          return DiaryWithTags(
            diary: _mapDiaryFromRow(row),
            tags: _parseTagsJson(row.read<String>('tags_json')),
            notebooks: notebooksJson == null
                ? const <DiaryNotebookRef>[]
                : _parseDiaryNotebooksJson(notebooksJson),
          );
        })
        .toList(growable: false);
  }

  /// 映射探索页轻量概览行。
  List<ExploreDiaryOverview> _mapExploreOverviewRows(List<QueryRow> rows) {
    return rows
        .map((row) {
          return ExploreDiaryOverview(
            diaryId: row.read<String>('diary_id'),
            title: row.read<String>('title'),
            contentText: row.read<String>('content_text'),
            cover: row.readNullable<String>('cover'),
            metadata: row.read<String>('metadata'),
            createdAt: _readDateTime(row, 'created_at'),
            updatedAt: _readDateTime(row, 'updated_at'),
            tags: _parseTagsJson(row.read<String>('tags_json')),
          );
        })
        .toList(growable: false);
  }

  /// 列表行里“这篇在哪些日记本里”的一列 `notebooks_json`（给日记卡片的
  /// “显示所属日记本”）：手动日记本的成员行连上日记本，按书架的置顶与手动
  /// 顺序排，每本只带业务 id、名称与 payload 里的图标、强调色。
  ///
  /// 相关子查询走 `diary_notebooks` 的复合主键前缀（`diary_id`），每行一次
  /// 索引查找。调用方的 `readsFrom` 须含 `notebooks` 与 `diary_notebooks`
  /// （[_diaryScopeReadsFrom] 已带上），改名、换色或移入移出时列表随之刷新。
  /// 私密日记本里的日记在全局列表里已被排除，只有进了那本才会看到它的名字。
  String _diaryNotebooksJsonColumn(String diaryIdColumn) =>
      '''
COALESCE((
    SELECT json_group_array(json_object(
      'id', nb.notebook_id,
      'name', nb.name,
      'icon', json_extract(nb.payload, '\$.icon'),
      'color', json_extract(nb.payload, '\$.color')
    ))
    FROM (
      SELECT n.notebook_id, n.name, n.payload
      FROM diary_notebooks dnb
      JOIN notebooks n ON n.id = dnb.notebook_id
      WHERE dnb.diary_id = $diaryIdColumn
      ORDER BY n.is_pinned DESC, n.sort_order ASC, n.id ASC
    ) nb
  ), '[]') AS notebooks_json''';

  /// 解析 [_diaryNotebooksJsonColumn] 的结果；损坏或缺字段的项跳过，整列
  /// 损坏时按没有日记本处理（卡片少画胶囊，不影响列表）。
  List<DiaryNotebookRef> _parseDiaryNotebooksJson(String rawJson) {
    try {
      final decoded = jsonDecode(rawJson);
      if (decoded is! List<dynamic>) {
        return const <DiaryNotebookRef>[];
      }
      final refs = <DiaryNotebookRef>[];
      for (final entry in decoded) {
        if (entry is! Map<String, dynamic>) continue;
        final id = entry['id'];
        final name = entry['name'];
        if (id is! String || name is! String) continue;
        final icon = entry['icon'];
        final color = entry['color'];
        refs.add(
          DiaryNotebookRef(
            id: id,
            name: name,
            icon: icon is String && icon.isNotEmpty ? icon : null,
            color: color is num ? color.toInt() : null,
          ),
        );
      }
      return List<DiaryNotebookRef>.unmodifiable(refs);
    } catch (_) {
      return const <DiaryNotebookRef>[];
    }
  }

  /// 解析 SQL 聚合得到的标签 JSON 字符串。
  List<Tag> _parseTagsJson(String rawJson) {
    try {
      final decoded = jsonDecode(rawJson);
      if (decoded is! List<dynamic>) {
        return const <Tag>[];
      }

      return decoded
          .whereType<Map<String, dynamic>>()
          .map((entry) {
            return Tag(
              id: (entry['id'] as num).toInt(),
              name: entry['name'] as String,
              color: (entry['color'] as num).toInt(),
            );
          })
          .toList(growable: false);
    } catch (_) {
      return const <Tag>[];
    }
  }

  /// 将 `customSelect` 行记录映射为 Drift 的 `Diary` 数据对象。
  Diary _mapDiaryFromRow(QueryRow row) {
    return Diary(
      id: row.read<int>('id'),
      diaryId: row.read<String>('diary_id'),
      title: row.read<String>('title'),
      content: row.read<String>('content'),
      contentText: row.read<String>('content_text'),
      cover: row.readNullable<String>('cover'),
      metadata: row.read<String>('metadata'),
      createdAt: _readDateTime(row, 'created_at'),
      updatedAt: _readDateTime(row, 'updated_at'),
      isArchived: _readBool(row, 'is_archived'),
      archivedAt: _readNullableDateTime(row, 'archived_at'),
      isPinned: _readBool(row, 'is_pinned'),
      capsuleUnlockAt: _readNullableDateTime(row, 'capsule_unlock_at'),
      capsuleLockedAt: _readNullableDateTime(row, 'capsule_locked_at'),
      isDeleted: _readBool(row, 'is_deleted'),
      deletedAt: _readNullableDateTime(row, 'deleted_at'),
    );
  }

  /// 兼容 bool 在不同 SQL 场景下的读取类型（bool/int）。
  bool _readBool(QueryRow row, String columnName) {
    final boolValue = row.readNullable<bool>(columnName);
    if (boolValue != null) {
      return boolValue;
    }
    return row.read<int>(columnName) != 0;
  }

  /// 兼容 DateTime 在不同 SQL 场景下的读取类型（DateTime/int）。
  DateTime _readDateTime(QueryRow row, String columnName) {
    final dateTimeValue = row.readNullable<DateTime>(columnName);
    if (dateTimeValue != null) {
      return dateTimeValue;
    }
    final intValue = row.read<int>(columnName);
    if (intValue > 1000000000000) {
      return DateTime.fromMillisecondsSinceEpoch(intValue);
    }
    return DateTime.fromMillisecondsSinceEpoch(intValue * 1000);
  }

  /// 读取可空 DateTime 字段。
  DateTime? _readNullableDateTime(QueryRow row, String columnName) {
    final dateTimeValue = row.readNullable<DateTime>(columnName);
    if (dateTimeValue != null) {
      return dateTimeValue;
    }
    final intValue = row.readNullable<int>(columnName);
    if (intValue == null) {
      return null;
    }
    if (intValue > 1000000000000) {
      return DateTime.fromMillisecondsSinceEpoch(intValue);
    }
    return DateTime.fromMillisecondsSinceEpoch(intValue * 1000);
  }

  DateTime _dateOnly(DateTime input) {
    return DateTime(input.year, input.month, input.day);
  }
}
