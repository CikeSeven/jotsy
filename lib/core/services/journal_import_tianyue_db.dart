import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart' as crypto;
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

import 'journal_import_support.dart';
import 'journal_import_tianyue_body.dart';
import 'journal_import_tianyue_meta.dart';

/// 天悦日记数据库各关联表的只读加载（供 `journal_import_tianyue.dart` 使用）。
///
/// 所有表与列均先经 `sqlite_master` 与 `PRAGMA table_info` 探测，缺表或缺列时
/// 退回默认值，兼容不同版本导出的 `db.sqlite`。
class TianyueDatabaseSchema {
  TianyueDatabaseSchema(this.database)
    : tables = <String>{
        for (final row in database.select(
          "SELECT name FROM sqlite_master WHERE type = 'table'",
        ))
          row['name'] as String,
      };

  final Database database;
  final Set<String> tables;

  Set<String> columnsOf(String table) => tables.contains(table)
      ? <String>{
          for (final row in database.select('PRAGMA table_info("$table")'))
            row['name'] as String,
        }
      : const <String>{};

  String selectColumns(Set<String> columns, List<String> names) => names
      .map((name) => columns.contains(name) ? '"$name"' : 'NULL AS "$name"')
      .join(', ');
}

/// 生成天悦来源库的单向摘要标识（固定 24 位十六进制），绝不在 `sourceKey` 或
/// 元数据里暴露明文 `keystore` 密钥。
String tianyueDatabaseScopeHash(String kind, String material) {
  final digest = crypto.sha256
      .convert(utf8.encode('tianyue-db:$kind:$material'))
      .toString()
      .substring(0, 24);
  return '$kind:$digest';
}

/// 从数据库自身读取稳定的来源库身份（用于未加密或无 `keystore` 的数据库）：
///
/// 1. 优先读取真实天悦数据库 CRDT 列的建库节点 `node_id`（优先建库时一次性写入
///    的内置字典表 `feels` / `weathers`，再依次回退其他表最小 `id` 行），
///    同一库内增删改日记不会改变该值，不同独立安装的 `node_id` 各自唯一；
/// 2. 次选内置表 `feels` / `weathers` 首行的建库时间戳 `create_at`（标记为
///    `seed:`，需与单篇日记的不可变创建时间联合使用）。
/// 3. 均不存在时返回 null，交由调用方结合单篇日记的 `id` 与不可变创建时间区分。
String? readTianyueDatabaseIdentity(TianyueDatabaseSchema schema) {
  const nodeTables = <String>[
    'feels',
    'weathers',
    'configs',
    'categories',
    'tags',
    'diaries',
  ];
  for (final table in nodeTables) {
    final columns = schema.columnsOf(table);
    if (!columns.contains('node_id')) continue;
    final orderCol = columns.contains('id') ? 'id' : 'rowid';
    final rows = schema.database.select(
      'SELECT node_id FROM "$table" '
      "WHERE node_id IS NOT NULL AND TRIM(CAST(node_id AS TEXT)) != '' "
      'ORDER BY $orderCol LIMIT 1',
    );
    if (rows.isEmpty) continue;
    final nodeId = journalString(rows.first['node_id']?.toString());
    if (nodeId != null) {
      return tianyueDatabaseScopeHash('node', nodeId);
    }
  }

  for (final table in const <String>['feels', 'weathers']) {
    final columns = schema.columnsOf(table);
    if (!columns.contains('create_at')) continue;
    final orderCol = columns.contains('id') ? 'id' : 'rowid';
    final rows = schema.database.select(
      'SELECT create_at FROM "$table" '
      'WHERE create_at IS NOT NULL '
      'ORDER BY $orderCol LIMIT 1',
    );
    if (rows.isEmpty) continue;
    final seedTime = tianyueTime(rows.first['create_at']);
    if (seedTime != null) {
      return tianyueDatabaseScopeHash(
        'seed',
        '${seedTime.millisecondsSinceEpoch}',
      );
    }
  }
  return null;
}

/// 读取有效的模板日记 ID（`diary_templates.diary_id`），解析正文时排除。
Set<String> readTianyueTemplateDiaryIds(TianyueDatabaseSchema schema) {
  final columns = schema.columnsOf('diary_templates');
  if (!columns.contains('diary_id')) return const <String>{};
  final where = columns.contains('is_deleted')
      ? ' WHERE COALESCE(is_deleted, 0) = 0'
      : '';
  return <String>{
    for (final row in schema.database.select(
      'SELECT diary_id FROM diary_templates$where',
    ))
      if (journalId(row['diary_id']) case final id?) id,
  };
}

/// 读取有效分类树并展开多级父子路径（`父分类 / 子分类`），防止异常环路。
Map<String, String> readTianyueCategories(TianyueDatabaseSchema schema) {
  final columns = schema.columnsOf('categories');
  if (!columns.containsAll(const <String>{'id', 'title'})) {
    return const <String, String>{};
  }
  final where = columns.contains('is_deleted')
      ? ' WHERE COALESCE(is_deleted, 0) = 0'
      : '';
  final raw = <String, ({String title, String? parentId})>{};
  for (final row in schema.database.select(
    'SELECT ${schema.selectColumns(columns, const ['id', 'title', 'parent_id'])} '
    'FROM categories$where',
  )) {
    final id = journalId(row['id']);
    final title = journalString(row['title']);
    if (id == null || title == null) continue;
    raw[id] = (title: title, parentId: journalId(row['parent_id']));
  }
  return _resolveHierarchy(raw, separator: ' / ');
}

/// 读取每篇日记的有效标签列表（展开父子标签，按关联顺序去重）。
Map<String, List<String>> readTianyueDiaryTags(TianyueDatabaseSchema schema) {
  final tagColumns = schema.columnsOf('tags');
  final relColumns = schema.columnsOf('diaries_tags');
  if (!tagColumns.containsAll(const <String>{'id', 'title'}) ||
      !relColumns.containsAll(const <String>{'diary', 'tag'})) {
    return const <String, List<String>>{};
  }
  final tagWhere = tagColumns.contains('is_deleted')
      ? ' WHERE COALESCE(is_deleted, 0) = 0'
      : '';
  final rawTags = <String, ({String title, String? parentId})>{};
  for (final row in schema.database.select(
    'SELECT ${schema.selectColumns(tagColumns, const ['id', 'title', 'parent_id'])} '
    'FROM tags$tagWhere',
  )) {
    final id = journalId(row['id']);
    final title = journalString(row['title']);
    if (id == null || title == null) continue;
    rawTags[id] = (title: title, parentId: journalId(row['parent_id']));
  }
  final tagNames = _resolveHierarchy(rawTags, separator: '/');

  final relWhere = relColumns.contains('is_deleted')
      ? ' WHERE COALESCE(is_deleted, 0) = 0'
      : '';
  final result = <String, List<String>>{};
  for (final row in schema.database.select(
    'SELECT diary, tag FROM diaries_tags$relWhere ORDER BY rowid',
  )) {
    final diaryId = journalId(row['diary']);
    final tagId = journalId(row['tag']);
    final name = tagId == null ? null : tagNames[tagId];
    if (diaryId == null || name == null) continue;
    final list = result[diaryId] ??= <String>[];
    if (!list.contains(name)) list.add(name);
  }
  return result;
}

/// 读取全部 `feels` 字典行（不按 `is_deleted` 过滤，避免历史日记引用已删心情
/// 后丢失心情名称与等级）。
Map<String, TianyueFeel> readTianyueFeels(TianyueDatabaseSchema schema) {
  final columns = schema.columnsOf('feels');
  if (!columns.contains('id')) return const <String, TianyueFeel>{};
  final result = <String, TianyueFeel>{};
  for (final row in schema.database.select(
    'SELECT ${schema.selectColumns(columns, const ['id', 'feel_type', 'title'])} '
    'FROM feels',
  )) {
    final id = journalId(row['id']);
    if (id == null) continue;
    result[id] = TianyueFeel(
      feelType: journalNumber(row['feel_type'])?.toInt(),
      title: journalString(row['title']),
    );
  }
  return result;
}

/// 读取全部 `weathers` 字典行。
Map<String, TianyueWeather> readTianyueWeathers(TianyueDatabaseSchema schema) {
  final columns = schema.columnsOf('weathers');
  if (!columns.contains('id')) return const <String, TianyueWeather>{};
  final result = <String, TianyueWeather>{};
  for (final row in schema.database.select(
    'SELECT ${schema.selectColumns(columns, const ['id', 'weather_type', 'title', 'weather_text', 'temperature', 'winddirection', 'windpower', 'humidity'])} '
    'FROM weathers',
  )) {
    final id = journalId(row['id']);
    if (id == null) continue;
    result[id] = TianyueWeather(
      weatherType: journalNumber(row['weather_type'])?.toInt(),
      title: journalString(row['title']),
      weatherText: journalString(row['weather_text']),
      temperature: _stringish(row['temperature']),
      windDirection: journalString(row['winddirection']),
      windPower: _stringish(row['windpower']),
      humidity: _stringish(row['humidity']),
    );
  }
  return result;
}

/// 读取全部 `locations` 字典行。
Map<String, TianyueLocation> readTianyueLocations(
  TianyueDatabaseSchema schema,
) {
  final columns = schema.columnsOf('locations');
  if (!columns.contains('id')) return const <String, TianyueLocation>{};
  final result = <String, TianyueLocation>{};
  for (final row in schema.database.select(
    'SELECT ${schema.selectColumns(columns, const ['id', 'title', 'province', 'city', 'district', 'latitude', 'longitude', 'coord'])} '
    'FROM locations',
  )) {
    final id = journalId(row['id']);
    if (id == null) continue;
    result[id] = TianyueLocation(
      title: journalString(row['title']),
      province: journalString(row['province']),
      city: journalString(row['city']),
      district: journalString(row['district']),
      latitude: journalNumber(row['latitude'])?.toDouble(),
      longitude: journalNumber(row['longitude'])?.toDouble(),
      coord: journalNumber(row['coord'])?.toInt(),
    );
  }
  return result;
}

/// 读取有效媒体记录，分别按日记 ID、评论 ID 与小写文件名索引。
({
  Map<String, List<TianyueMediaRecord>> byDiary,
  Map<String, List<TianyueMediaRecord>> byComment,
  Map<String, TianyueMediaRecord> byKey,
})
readTianyueMedias(TianyueDatabaseSchema schema) {
  final columns = schema.columnsOf('medias');
  if (!columns.contains('path')) {
    return (
      byDiary: const <String, List<TianyueMediaRecord>>{},
      byComment: const <String, List<TianyueMediaRecord>>{},
      byKey: const <String, TianyueMediaRecord>{},
    );
  }
  final where = columns.contains('is_deleted')
      ? ' WHERE COALESCE(is_deleted, 0) = 0'
      : '';
  final order = <String>[
    if (columns.contains('application')) 'COALESCE(application, 0)',
    if (columns.contains('sequence')) 'COALESCE(sequence, 0)',
    if (columns.contains('id')) 'id',
    'rowid',
  ].join(', ');

  final byDiary = <String, List<TianyueMediaRecord>>{};
  final byComment = <String, List<TianyueMediaRecord>>{};
  final byKey = <String, TianyueMediaRecord>{};
  for (final row in schema.database.select(
    'SELECT ${schema.selectColumns(columns, const ['diary_id', 'comment_id', 'type', 'application', 'path', 'name', 'duration'])} '
    'FROM medias$where ORDER BY $order',
  )) {
    final path = journalString(row['path']);
    if (path == null) continue;
    final record = TianyueMediaRecord(
      path: path,
      type: journalNumber(row['type'])?.toInt(),
      application: journalNumber(row['application'])?.toInt(),
      name: journalString(row['name']),
      durationMs: journalNumber(row['duration'])?.toInt(),
    );
    final key = tianyueMediaKey(path);
    if (key.isNotEmpty) byKey.putIfAbsent(key, () => record);

    final commentId = journalId(row['comment_id']);
    if (commentId != null && commentId != '0') {
      (byComment[commentId] ??= <TianyueMediaRecord>[]).add(record);
      continue;
    }
    final diaryId = journalId(row['diary_id']);
    if (diaryId != null && diaryId != '0') {
      (byDiary[diaryId] ??= <TianyueMediaRecord>[]).add(record);
    }
  }
  return (byDiary: byDiary, byComment: byComment, byKey: byKey);
}

/// 读取每篇日记下的有效评论（按时间正序）并挂上对应评论媒体。
Map<String, List<TianyueCommentRecord>> readTianyueComments(
  TianyueDatabaseSchema schema,
  Map<String, List<TianyueMediaRecord>> commentMedias,
) {
  final columns = schema.columnsOf('comments');
  if (!columns.contains('diary_id') ||
      (!columns.contains('content') && !columns.contains('plain_content'))) {
    return const <String, List<TianyueCommentRecord>>{};
  }
  final where = columns.contains('is_deleted')
      ? ' WHERE COALESCE(is_deleted, 0) = 0'
      : '';
  final order = <String>[
    if (columns.contains('create_at')) 'COALESCE(create_at, 0)',
    if (columns.contains('id')) 'id',
    'rowid',
  ].join(', ');

  final result = <String, List<TianyueCommentRecord>>{};
  for (final row in schema.database.select(
    'SELECT ${schema.selectColumns(columns, const ['id', 'diary_id', 'content', 'plain_content', 'comment_role', 'create_at'])} '
    'FROM comments$where ORDER BY $order',
  )) {
    final diaryId = journalId(row['diary_id']);
    if (diaryId == null) continue;
    final commentId = journalId(row['id']);
    (result[diaryId] ??= <TianyueCommentRecord>[]).add(
      TianyueCommentRecord(
        content: tianyueColumnText(row['content']),
        plainContent: tianyueColumnText(row['plain_content']),
        medias: commentId == null
            ? const <TianyueMediaRecord>[]
            : commentMedias[commentId] ?? const <TianyueMediaRecord>[],
        createdAt: tianyueTime(row['create_at']),
        role: journalString(row['comment_role']),
      ),
    );
  }
  return result;
}

/// 为数据库压缩包里的 `Assets/{Images,Videos,Audios,Others}` 建立查找索引。
TianyueMediaIndex buildTianyueAssetIndex(
  List<File> files,
  String root,
  Map<String, TianyueMediaRecord> recordsByKey,
) {
  final images = <String, String>{};
  final videos = <String, String>{};
  final audios = <String, String>{};
  final others = <String, String>{};
  final all = <String, String>{};
  for (final file in files) {
    final segments = p
        .split(p.relative(file.path, from: root))
        .map((segment) => segment.toLowerCase())
        .toList();
    if (segments.isEmpty) continue;
    final name = segments.last;
    if (name == 'db.sqlite' || name == 'keystore' || name == 'appconfig.json') {
      continue;
    }
    final dirs = segments.sublist(0, segments.length - 1);
    if (dirs.contains('images')) {
      images.putIfAbsent(name, () => file.path);
    } else if (dirs.contains('videos')) {
      videos.putIfAbsent(name, () => file.path);
    } else if (dirs.contains('audios')) {
      audios.putIfAbsent(name, () => file.path);
    } else if (dirs.contains('others')) {
      others.putIfAbsent(name, () => file.path);
    }
    if (dirs.contains('assets') ||
        dirs.contains('images') ||
        dirs.contains('videos') ||
        dirs.contains('audios') ||
        dirs.contains('others')) {
      all.putIfAbsent(name, () => file.path);
    }
  }
  return TianyueMediaIndex(
    images: images,
    videos: videos,
    audios: audios,
    others: others,
    all: all,
    recordsByKey: recordsByKey,
  );
}

String tianyueColumnText(Object? value) => switch (value) {
  final String text => text,
  final List<int> bytes => utf8.decode(bytes, allowMalformed: true),
  _ => '',
};

Map<String, String> _resolveHierarchy(
  Map<String, ({String title, String? parentId})> nodes, {
  required String separator,
}) {
  final resolved = <String, String>{};
  for (final id in nodes.keys) {
    final parts = <String>[];
    final visited = <String>{};
    String? current = id;
    while (current != null && visited.add(current)) {
      final node = nodes[current];
      if (node == null) break;
      parts.add(node.title);
      final parent = node.parentId;
      current = parent == null || parent == '0' ? null : parent;
    }
    if (parts.isNotEmpty) {
      resolved[id] = parts.reversed.join(separator);
    }
  }
  return resolved;
}

String? _stringish(Object? value) => switch (value) {
  final String text => journalString(text),
  final num number when number.isFinite => '$number',
  _ => null,
};
