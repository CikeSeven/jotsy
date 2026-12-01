import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

import 'journal_import_block_writer.dart';
import 'journal_import_media.dart';
import 'journal_import_models.dart';
import 'journal_import_support.dart';
import 'journal_import_tianyue_body.dart';
import 'journal_import_tianyue_db.dart';
import 'journal_import_tianyue_files.dart';
import 'journal_import_tianyue_meta.dart';
import 'journal_import_tianyue_sqlcipher.dart';

/// 解析天悦日记（Tianyue Diary）的导出与备份（依据应用 1.9.0 反编译，数据库
/// 结构版本 37）：
///
/// 1. **数据库导出 / 备份（推荐，信息最完整）**：
///    - 「导出日记 › 数据库（.zip）」或云盘/本地备份（`TianYueDiaryBackup-*.zip`、
///      压缩后的 `TianYueDiary/` 文件夹）：内含 `db.sqlite`、`keystore` 与
///      `Assets/{Images,Videos,Audios,Others,Fonts}/`；
///    - 单独的未加密 `db.sqlite` 文件也可直接导入（若无 `keystore` 且为
///      SQLCipher 密文，则按加密备份提示）；
///    - `db.sqlite` 默认使用 SQLCipher 4 以同目录 `keystore` 内的 UUID v1
///      密钥加密，解析前经 `decryptTianyueSqlCipher` 在暂存区流式解密后打开。
/// 2. **其他导出格式**：
///    - 「导出日记 › JSON / TextBundle / Markdown / HTML / TXT（.zip）」及单个
///      天悦 Quill Delta `.json` 文件，见 `journal_import_tianyue_files.dart`。
///
/// 数据库映射（`diaries` 主表与关联表）：
/// - `id` → 稳定键；`diary_at`（Drift 默认 Unix 秒）→ 发表时间（缺省回退
///   `create_at`）；`update_at` → 更新时间；
/// - `title` → 标题；`content`（flutter_quill Delta JSON）→ 富文本正文（含
///   `image`/`video`/`audio`/`other`/`custom`/`divider` 嵌入，非法时回退
///   `plain_content`）；缩略图格媒体（`medias.application == 1`）接在正文后；
/// - `category_id` → 所在日记本（支持多级父子分类，拼作 `父分类 / 子分类`）；
///   `diaries_tags` → `tags` 标签（支持父子标签，去重）；
/// - `feel_id` → `feels`（内置 8 种心情映射 1~5 级，自定义原名保留在 metadata）；
///   `weather_id` → `weathers`（实况文案/名称 + 温度）；
///   `location_id` → `locations`（地名 + WGS-84 坐标，`coord == 0` 的历史
///   GCJ-02 坐标自动转回 WGS-84）；
/// - `sequence > 0` → 置顶；`comments`（含评论媒体 `medias.comment_id`）接在
///   正文末尾分割线后；
/// - 回收站（`is_deleted == 1`）、永久删除墓碑（`is_deleted == -1`）与模板
///   （`diary_templates.diary_id`）均不导入；`secret` 仅界面上锁、正文为明文，
///   照常导入并在 metadata 保留标记。
JournalImportParseResult parseTianyueDiaryExport(
  JournalImportInput input,
  JournalMediaStager media,
) {
  final root = input.extractedPath;
  if (root == null) {
    final file = File(input.filePath);
    if (isPlainSqliteFile(file)) {
      return _parseStandaloneDatabase(file, media);
    }
    if (_looksLikeSqliteExtension(input.filePath) &&
        looksLikeSqlCipherFile(file)) {
      throw const JournalImportFormatException(
        JournalImportSource.tianyueDiary,
        encrypted: true,
      );
    }
    return parseTianyueFileExport(input, media);
  }

  final files = listJournalExportFiles(root);
  final dbFile = _findDatabaseFile(root, files);
  if (dbFile == null) {
    return parseTianyueFileExport(input, media, prelistedFiles: files);
  }

  final openPath = _prepareReadableDatabase(
    dbFile,
    keystoreFile: _findKeystoreFile(dbFile, files),
    stagingPath: media.stagingPath,
  );
  final database = _openSqlite(openPath);
  try {
    return _parseDatabase(
      database,
      media: media,
      assetFiles: files,
      extractRoot: root,
    );
  } on SqliteException {
    throw const JournalImportFormatException(JournalImportSource.tianyueDiary);
  } finally {
    database.close();
  }
}

JournalImportParseResult _parseStandaloneDatabase(
  File source,
  JournalMediaStager media,
) {
  // 拷贝到暂存区再打开，避免只读失败或意外修改用户原文件。
  final copy = File(p.join(media.stagingPath, 'tianyue_plain.sqlite'));
  copy.parent.createSync(recursive: true);
  source.copySync(copy.path);
  final database = _openSqlite(copy.path);
  try {
    return _parseDatabase(
      database,
      media: media,
      assetFiles: const <File>[],
      extractRoot: media.stagingPath,
    );
  } on SqliteException {
    throw const JournalImportFormatException(JournalImportSource.tianyueDiary);
  } finally {
    database.close();
  }
}

Database _openSqlite(String path) {
  try {
    return sqlite3.open(path);
  } on SqliteException {
    throw const JournalImportFormatException(JournalImportSource.tianyueDiary);
  }
}

/// 准备可供标准 sqlite3 打开的数据库路径：未加密直接返回，SQLCipher 密文则
/// 结合 `keystore` 解密到暂存区。
String _prepareReadableDatabase(
  File dbFile, {
  required File? keystoreFile,
  required String stagingPath,
}) {
  if (isPlainSqliteFile(dbFile)) return dbFile.path;
  if (keystoreFile == null) {
    throw JournalImportFormatException(
      JournalImportSource.tianyueDiary,
      encrypted: looksLikeSqlCipherFile(dbFile),
    );
  }
  final String key;
  try {
    key = readJournalText(keystoreFile);
  } on FormatException {
    throw const JournalImportFormatException(
      JournalImportSource.tianyueDiary,
      encrypted: true,
    );
  }
  final decrypted = File(p.join(stagingPath, 'tianyue_decrypted.sqlite'));
  try {
    decryptTianyueSqlCipher(dbFile, decrypted, passphrase: key);
  } on TianyueSqlCipherException catch (error) {
    throw JournalImportFormatException(
      JournalImportSource.tianyueDiary,
      encrypted: error.wrongKey || looksLikeSqlCipherFile(dbFile),
    );
  }
  return decrypted.path;
}

File? _findDatabaseFile(String root, List<File> files) {
  final exact =
      files
          .where((file) => p.basename(file.path).toLowerCase() == 'db.sqlite')
          .toList()
        ..sort((a, b) => _depth(a.path, root).compareTo(_depth(b.path, root)));
  return exact.isEmpty ? null : exact.first;
}

File? _findKeystoreFile(File dbFile, List<File> files) {
  final sibling = File(p.join(p.dirname(dbFile.path), 'keystore'));
  if (sibling.existsSync()) return sibling;
  final candidates = files
      .where((file) => p.basename(file.path).toLowerCase() == 'keystore')
      .toList();
  return candidates.isEmpty ? null : candidates.first;
}

int _depth(String path, String root) =>
    p.split(p.relative(path, from: root)).length;

bool _looksLikeSqliteExtension(String path) {
  final ext = p.extension(path).toLowerCase();
  return ext == '.sqlite' || ext == '.sqlite3' || ext == '.db';
}

JournalImportParseResult _parseDatabase(
  Database database, {
  required JournalMediaStager media,
  required List<File> assetFiles,
  required String extractRoot,
}) {
  final schema = TianyueDatabaseSchema(database);
  final diaryColumns = schema.columnsOf('diaries');
  if (!diaryColumns.contains('id') ||
      (!diaryColumns.contains('content') &&
          !diaryColumns.contains('plain_content')) ||
      (!diaryColumns.contains('diary_at') &&
          !diaryColumns.contains('create_at'))) {
    throw const JournalImportFormatException(JournalImportSource.tianyueDiary);
  }

  final templateDiaryIds = readTianyueTemplateDiaryIds(schema);
  final categoryPaths = readTianyueCategories(schema);
  final diaryTags = readTianyueDiaryTags(schema);
  final feels = readTianyueFeels(schema);
  final weathers = readTianyueWeathers(schema);
  final locations = readTianyueLocations(schema);
  final medias = readTianyueMedias(schema);
  final comments = readTianyueComments(schema, medias.byComment);

  final body = TianyueDiaryBody(
    media: media,
    index: buildTianyueAssetIndex(assetFiles, extractRoot, medias.byKey),
  );

  final where = <String>[
    if (diaryColumns.contains('is_deleted')) 'COALESCE(is_deleted, 0) = 0',
  ];
  final orderBy = <String>[
    if (diaryColumns.contains('diary_at')) 'diary_at',
    if (diaryColumns.contains('create_at')) 'create_at',
    'id',
  ].join(', ');
  final rows = database.select(
    'SELECT ${schema.selectColumns(diaryColumns, _diaryColumns)} FROM diaries'
    '${where.isEmpty ? '' : ' WHERE ${where.join(' AND ')}'}'
    ' ORDER BY $orderBy',
  );

  final entries = <JournalImportEntry>[];
  final issues = JournalImportIssues();
  final keys = JournalKeyRegistry();
  for (final row in rows) {
    final id = journalId(row['id']);
    if (id != null && templateDiaryIds.contains(id)) continue;
    final createdAt =
        tianyueTime(row['diary_at']) ?? tianyueTime(row['create_at']);
    if (id == null || createdAt == null) {
      issues.skip(JournalSkipReason.unreadable);
      continue;
    }
    final modified = tianyueTime(row['update_at']);
    final writer = JournalBlockWriter();
    body.writeDiary(
      writer,
      content: tianyueColumnText(row['content']),
      plainContent: tianyueColumnText(row['plain_content']),
      diaryMedias: medias.byDiary[id] ?? const <TianyueMediaRecord>[],
    );
    body.writeComments(writer, comments[id] ?? const <TianyueCommentRecord>[]);
    final built = writer.build();

    final feel = _lookup(feels, row['feel_id']);
    final weather = _lookup(weathers, row['weather_id']);
    final location = _lookup(locations, row['location_id']);
    final coord = location?.wgs84Coordinate;
    final category = _lookup(categoryPaths, row['category_id']);

    entries.add(
      JournalImportEntry(
        sourceKey: keys.unique(id),
        title: journalString(row['title']) ?? '',
        contentJson: built.contentJson,
        contentText: built.contentText,
        createdAt: createdAt,
        updatedAt: modified != null && modified.isAfter(createdAt)
            ? modified
            : createdAt,
        tags: diaryTags[id] ?? const <String>[],
        notebooks: category == null ? const <String>[] : <String>[category],
        moodLevel: feel?.moodLevel,
        weather: weather?.format(),
        location: location?.displayName,
        latitude: coord?.latitude,
        longitude: coord?.longitude,
        pinned: (journalNumber(row['sequence']) ?? 0) > 0,
        sourceMetadata: tianyueDetails(row, feel: feel, weather: weather),
      ),
    );
  }
  return JournalImportParseResult(
    entries: entries,
    missingMediaCount: media.missingCount,
    skippedNotes: issues.skipped,
  );
}

const List<String> _diaryColumns = <String>[
  'id',
  'title',
  'content',
  'plain_content',
  'category_id',
  'feel_id',
  'weather_id',
  'location_id',
  'sequence',
  'favorite',
  'score',
  'secret',
  'view_count',
  'diary_at',
  'create_at',
  'update_at',
];

T? _lookup<T>(Map<String, T> map, Object? rawId) {
  final id = journalId(rawId);
  return id == null || id == '0' ? null : map[id];
}
