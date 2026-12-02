import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

import 'backup_import_models.dart';
import 'journal_import_block_writer.dart';
import 'journal_import_media.dart';
import 'journal_import_models.dart';
import 'journal_import_support.dart';
import 'journal_import_tianyue_body.dart';
import 'journal_import_tianyue_db.dart';
import 'journal_import_tianyue_files.dart';
import 'journal_import_tianyue_meta.dart';
import 'journal_import_tianyue_sqlcipher.dart';
import 'journal_import_tianyue_wal.dart';

/// 解析天悦日记（Tianyue Diary）的导出与备份（依据应用 1.9.0 反编译，数据库
/// 结构版本 45，兼容 ≤ 42 的 `delete_state` 列）：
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
/// - `title` → 标题（`title` 为空时若正文首个非空行为纯文本一级标题则回退提取，
///   并从正文剥离以免重复展示）；`content`（flutter_quill Delta JSON）→ 富文本
///   正文（含 `image`/`video`/`audio`/`other`/`custom`/`divider` 嵌入，非法时
///   回退 `plain_content`）；缩略图格媒体（`medias.application == 1`）接在正文后；
/// - `category_id` → 所在日记本（支持多级父子分类，拼作 `父分类 / 子分类`）；
///   `diaries_tags` → `tags` 标签（支持父子标签，去重）；
/// - `feel_id` → `feels`（内置 8 种心情映射 1~5 级，支持按 `asset_path` 补判，
///   自定义原名与自定义图标路径保留在 metadata）；
///   `weather_id` → `weathers`（实况文案/名称 + 温度）；
///   `location_id` → `locations`（地名 + WGS-84 坐标，`coord == 0` 的历史
///   GCJ-02 坐标自动转回 WGS-84；仅含经纬度时回退格式化坐标作地名）；
/// - `sequence > 0` → 置顶；`comments`（含评论媒体 `medias.comment_id`）接在
///   正文末尾分割线后；
/// - 回收站（`is_deleted == 1` / 旧版 `delete_state == 1`）、永久删除墓碑
///   （`-1`）与模板（`diary_templates.diary_id`）均不导入；`secret == 1` 的上锁
///   日记标记为 `locked: true`，由导入会话按用户选择放入受保护的上锁日记本、
///   跳过或明确提示后导入，绝不在未告知的情况下暴露到首页或全局搜索。
JournalImportParseResult parseTianyueDiaryExport(
  JournalImportInput input,
  JournalMediaStager media, {
  BackupImportProgressCallback? onProgress,
}) {
  final root = input.extractedPath;
  if (root == null) {
    final file = File(input.filePath);
    if (isPlainSqliteFile(file)) {
      return _parseStandaloneDatabase(file, media, onProgress: onProgress);
    }
    if (_looksLikeSqliteExtension(input.filePath) &&
        looksLikeSqlCipherFile(file)) {
      throw const JournalImportFormatException(
        JournalImportSource.tianyueDiary,
        encrypted: true,
      );
    }
    return parseTianyueFileExport(input, media, onProgress: onProgress);
  }

  final files = listJournalExportFiles(root);
  final dbFile = _findDatabaseFile(root, files);
  if (dbFile == null) {
    return parseTianyueFileExport(
      input,
      media,
      prelistedFiles: files,
      onProgress: onProgress,
    );
  }

  final prepared = _prepareReadableDatabase(
    dbFile,
    walFile: _findWalFile(dbFile, files),
    keystoreFile: _findKeystoreFile(dbFile, root, files),
    stagingPath: media.stagingPath,
    onProgress: onProgress,
  );
  final database = _openSqlite(prepared.path);
  try {
    return _parseDatabase(
      database,
      media: media,
      assetFiles: files,
      extractRoot: root,
      databaseIdentity: prepared.databaseIdentity,
      onProgress: onProgress,
    );
  } on SqliteException {
    throw const JournalImportFormatException(JournalImportSource.tianyueDiary);
  } finally {
    database.close();
  }
}

JournalImportParseResult _parseStandaloneDatabase(
  File source,
  JournalMediaStager media, {
  BackupImportProgressCallback? onProgress,
}) {
  // 拷贝到暂存区再打开，避免只读失败或意外修改用户原文件；若同目录带有
  // -wal / -shm，一并带入暂存区以免漏掉未 checkpoint 的已提交写入。
  final copy = File(p.join(media.stagingPath, 'tianyue_plain.sqlite'));
  copy.parent.createSync(recursive: true);
  source.copySync(copy.path);
  for (final suffix in const <String>['-wal', '-shm']) {
    final sidecar = File('${source.path}$suffix');
    if (sidecar.existsSync()) {
      sidecar.copySync('${copy.path}$suffix');
    }
  }
  final database = _openSqlite(copy.path);
  try {
    return _parseDatabase(
      database,
      media: media,
      assetFiles: const <File>[],
      extractRoot: media.stagingPath,
      onProgress: onProgress,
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

/// 准备可供标准 sqlite3 打开的数据库路径及来源库身份：
/// - 未加密明文库直接返回且不依赖包内 `keystore`，保证明文 ZIP 与单独明文
///   `db.sqlite` 两条路径统一优先使用相同的库内身份（`node_id` / 建库时间与
///   不可变 `create_at`）；
/// - SQLCipher 密文结合 `keystore` 与同目录 `db.sqlite-wal`（如有）解密重放到
///   暂存区，并以匹配成功的密钥和首页 16 字节盐派生单向哈希身份。
({String path, String? databaseIdentity}) _prepareReadableDatabase(
  File dbFile, {
  required File? walFile,
  required File? keystoreFile,
  required String stagingPath,
  BackupImportProgressCallback? onProgress,
}) {
  if (isPlainSqliteFile(dbFile)) {
    return (path: dbFile.path, databaseIdentity: null);
  }
  final hasWal =
      walFile != null && walFile.existsSync() && walFile.lengthSync() > 0;
  if (keystoreFile == null) {
    final looksEncrypted =
        looksLikeSqlCipherFile(dbFile) ||
        (dbFile.lengthSync() == 0 &&
            hasWal &&
            _looksLikeValidWalHeader(walFile));
    throw JournalImportFormatException(
      JournalImportSource.tianyueDiary,
      encrypted: looksEncrypted,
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
  final ({String passphrase, List<int> salt}) cipherMeta;
  try {
    cipherMeta = decryptTianyueSqlCipher(
      dbFile,
      decrypted,
      passphrase: key,
      walSource: walFile,
      onProgress: onProgress == null
          ? null
          : (donePages, totalPages) => onProgress(
              BackupImportProgress(
                stage: BackupImportStage.decrypting,
                done: totalPages > 0 ? donePages : null,
                total: totalPages > 0 ? totalPages : null,
              ),
            ),
    );
  } on TianyueSqlCipherException catch (error) {
    // 只有明确密钥失败才报 encrypted（引导补齐 keystore）；WAL 损坏或格式
    // 截断按格式错误拒绝，避免误导用户以为是密钥问题。
    throw JournalImportFormatException(
      JournalImportSource.tianyueDiary,
      encrypted: error.wrongKey,
    );
  }
  return (
    path: decrypted.path,
    databaseIdentity: tianyueDatabaseScopeHash(
      'cipher',
      '${cipherMeta.passphrase}:${_hexBytes(cipherMeta.salt)}',
    ),
  );
}

String _hexBytes(List<int> bytes) =>
    bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();

bool _looksLikeValidWalHeader(File walFile) {
  try {
    return peekTianyueWalPageSize(walFile) != null;
  } on TianyueWalException {
    return false;
  }
}

File? _findDatabaseFile(String root, List<File> files) {
  final exact =
      files
          .where(
            (file) =>
                p.basename(file.path).toLowerCase() == 'db.sqlite' &&
                !_isInsideExportAssetDirectory(file.path, root),
          )
          .toList()
        ..sort((a, b) {
          final byDepth = _depth(a.path, root).compareTo(_depth(b.path, root));
          return byDepth != 0 ? byDepth : a.path.compareTo(b.path);
        });
  return exact.isEmpty ? null : exact.first;
}

File? _findWalFile(File dbFile, List<File> files) {
  final dir = p.normalize(p.dirname(dbFile.path));
  final targetName = '${p.basename(dbFile.path)}-wal'.toLowerCase();
  for (final file in files) {
    if (p.normalize(p.dirname(file.path)) == dir &&
        p.basename(file.path).toLowerCase() == targetName) {
      return file;
    }
  }
  final direct = File('${dbFile.path}-wal');
  return direct.existsSync() ? direct : null;
}

File? _findKeystoreFile(File dbFile, String root, List<File> files) {
  final sibling = File(p.join(p.dirname(dbFile.path), 'keystore'));
  if (sibling.existsSync()) return sibling;
  final candidates = files
      .where(
        (file) =>
            p.basename(file.path).toLowerCase() == 'keystore' &&
            !_isInsideExportAssetDirectory(file.path, root),
      )
      .toList();
  return candidates.isEmpty ? null : candidates.first;
}

/// 位于导出附件目录（`assets/`、`Assets/` 或 `*.textbundle/`）下的文件属于
/// 日记附件，绝不当作数据库备份主库或密钥文件。
bool _isInsideExportAssetDirectory(String filePath, String root) {
  final rel = p.relative(filePath, from: root);
  final segments = p.split(rel);
  if (segments.length <= 1) return false;
  for (var i = 0; i < segments.length - 1; i++) {
    final lower = segments[i].toLowerCase();
    if (lower == 'assets' || lower.endsWith('.textbundle')) {
      return true;
    }
  }
  return false;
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
  String? databaseIdentity,
  BackupImportProgressCallback? onProgress,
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

  final dbIdentity = databaseIdentity ?? readTianyueDatabaseIdentity(schema);
  final legacySharedSeedIdentity = databaseIdentity == null
      ? readLegacyTianyueSharedSeedIdentity(schema)
      : null;
  final hasStrongDbScope =
      dbIdentity != null && !dbIdentity.startsWith('seed:');

  final templateDiaryIds = readTianyueTemplateDiaryIds(schema);
  final categoryPaths = readTianyueCategories(schema);
  final diaryTags = readTianyueDiaryTags(schema);
  final feels = readTianyueFeels(schema);
  final weathers = readTianyueWeathers(schema);
  final locations = readTianyueLocations(schema);
  final medias = readTianyueMedias(schema);
  final comments = readTianyueComments(schema, medias.byComment);

  final pendingAudioPaths = <String>{};
  final body = TianyueDiaryBody(
    media: media,
    index: buildTianyueAssetIndex(assetFiles, extractRoot, medias.byKey),
    pendingAudioPaths: pendingAudioPaths,
  );

  final activeFilter = schema.activeFilter(diaryColumns);
  final where = <String>[?activeFilter];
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
  final legacyKeys = JournalKeyRegistry();
  final progress = ImportProgressThrottler(
    stage: BackupImportStage.parsing,
    total: rows.length,
    onProgress: onProgress,
  );
  var processedRows = 0;
  for (final row in rows) {
    processedRows++;
    final id = journalId(row['id']);
    if (id != null && templateDiaryIds.contains(id)) {
      progress.update(processedRows);
      continue;
    }
    final createdAt =
        tianyueTime(row['diary_at']) ?? tianyueTime(row['create_at']);
    if (id == null || createdAt == null) {
      issues.skip(JournalSkipReason.unreadable);
      progress.update(processedRows);
      continue;
    }
    final modified = tianyueTime(row['update_at']);
    final explicitTitle = journalString(tianyueColumnText(row['title'])) ?? '';
    final writer = JournalBlockWriter();
    final extractedTitle = body.writeDiary(
      writer,
      content: tianyueColumnText(row['content']),
      plainContent: tianyueColumnText(row['plain_content']),
      diaryMedias: medias.byDiary[id] ?? const <TianyueMediaRecord>[],
      extractLeadingTitle: explicitTitle.isEmpty,
    );
    body.writeComments(writer, comments[id] ?? const <TianyueCommentRecord>[]);
    final built = writer.build();

    final feel = _lookup(feels, row['feel_id']);
    final weather = _lookup(weathers, row['weather_id']);
    final location = _lookup(locations, row['location_id']);
    final coord = location?.wgs84Coordinate;
    final category = _lookup(categoryPaths, row['category_id']);

    // diaries.id 是单库内自增主键：用来源库身份限定作用域，避免先后导入两个
    // 独立天悦数据库时同号日记（如 id = 1）互相撞键或被覆盖；同一库内重复
    // 导入与增量演进则保持稳定键。无强库级 UUID 时结合不可变 create_at 锚定。
    final String rawSourceKey;
    if (hasStrongDbScope) {
      rawSourceKey = '$dbIdentity:$id';
    } else {
      final anchor = tianyueTime(row['create_at']) ?? createdAt;
      final prefix = dbIdentity ?? 'plain';
      rawSourceKey = '$prefix:$id:${anchor.millisecondsSinceEpoch}';
    }

    final legacySourceKeys = legacySharedSeedIdentity == null
        ? const <String>[]
        : <String>[legacyKeys.unique('$legacySharedSeedIdentity:$id')];

    entries.add(
      JournalImportEntry(
        sourceKey: keys.unique(rawSourceKey),
        legacySourceKeys: legacySourceKeys,
        title: explicitTitle.isNotEmpty ? explicitTitle : extractedTitle,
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
        locked: (journalNumber(row['secret']) ?? 0) != 0,
        sourceMetadata: tianyueDetails(row, feel: feel, weather: weather),
      ),
    );
    progress.update(processedRows);
  }
  progress.complete();
  return JournalImportParseResult(
    entries: entries,
    missingMediaCount: media.missingCount,
    skippedNotes: issues.skipped,
    pendingAudioAttachmentPaths: pendingAudioPaths,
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
