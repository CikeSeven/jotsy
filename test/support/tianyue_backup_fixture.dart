import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart' as crypto;
import 'package:path/path.dart' as p;
import 'package:pointycastle/export.dart' as pc;
import 'package:sqlite3/sqlite3.dart';

/// 天悦日记数据库导出 / 备份的测试夹具。
///
/// 表结构与天悦日记 v1.9.0（Drift schema v37）保持一致；默认通过初始化带
/// reserved space 的 SQLite 文件头并按 SQLCipher 4（或 3）规范加密，产出
/// 与真实天悦日记字节级一致的 `db.sqlite` + `keystore` + `Assets/` 压缩包。
class TianyueBackupFixture {
  TianyueBackupFixture(
    this.directory, {
    this.sqlCipherV3 = false,
    bool reserveForEncryption = true,
  }) : dbPath = p.join(directory.path, 'db.sqlite') {
    if (reserveForEncryption) {
      File(dbPath).writeAsBytesSync(
        _emptySqliteWithReserve(
          pageSize: sqlCipherV3 ? 1024 : 4096,
          reserveSize: sqlCipherV3 ? 48 : 80,
        ),
      );
    }
    database = sqlite3.open(dbPath);
    for (final statement in schema) {
      database.execute(statement);
    }
  }

  final Directory directory;
  final String dbPath;
  final bool sqlCipherV3;
  late final Database database;
  final Map<String, List<int>> files = <String, List<int>>{};

  static const String defaultKey = '550e8400-e29b-11d4-a716-446655440000';

  static const List<String> schema = <String>[
    'CREATE TABLE IF NOT EXISTS categories ('
        'id INTEGER PRIMARY KEY AUTOINCREMENT, '
        'title TEXT, '
        'parent_id INTEGER, '
        'category_path TEXT, '
        'is_deleted INTEGER DEFAULT 0)',
    'CREATE TABLE IF NOT EXISTS tags ('
        'id INTEGER PRIMARY KEY AUTOINCREMENT, '
        'title TEXT, '
        'parent_id INTEGER, '
        'is_deleted INTEGER DEFAULT 0)',
    'CREATE TABLE IF NOT EXISTS diaries_tags ('
        'id INTEGER PRIMARY KEY AUTOINCREMENT, '
        'diary INTEGER, '
        'tag INTEGER, '
        'is_deleted INTEGER DEFAULT 0)',
    'CREATE TABLE IF NOT EXISTS feels ('
        'id INTEGER PRIMARY KEY AUTOINCREMENT, '
        'feel_type INTEGER, '
        'title TEXT, '
        'is_deleted INTEGER DEFAULT 0)',
    'CREATE TABLE IF NOT EXISTS weathers ('
        'id INTEGER PRIMARY KEY AUTOINCREMENT, '
        'weather_type INTEGER, '
        'title TEXT, '
        'weather_text TEXT, '
        'temperature TEXT, '
        'winddirection TEXT, '
        'windpower TEXT, '
        'humidity TEXT, '
        'is_deleted INTEGER DEFAULT 0)',
    'CREATE TABLE IF NOT EXISTS locations ('
        'id INTEGER PRIMARY KEY AUTOINCREMENT, '
        'title TEXT, '
        'province TEXT, '
        'city TEXT, '
        'district TEXT, '
        'latitude REAL, '
        'longitude REAL, '
        'coord INTEGER DEFAULT 0, '
        'is_deleted INTEGER DEFAULT 0)',
    'CREATE TABLE IF NOT EXISTS diaries ('
        'id INTEGER PRIMARY KEY AUTOINCREMENT, '
        'title TEXT, '
        'content TEXT, '
        'plain_content TEXT, '
        'category_id INTEGER, '
        'feel_id INTEGER, '
        'weather_id INTEGER, '
        'location_id INTEGER, '
        'sequence INTEGER DEFAULT 0, '
        'favorite INTEGER DEFAULT 0, '
        'score REAL DEFAULT 0, '
        'secret INTEGER DEFAULT 0, '
        'view_count INTEGER DEFAULT 0, '
        'diary_at INTEGER, '
        'create_at INTEGER, '
        'update_at INTEGER, '
        'is_deleted INTEGER DEFAULT 0)',
    'CREATE TABLE IF NOT EXISTS medias ('
        'id INTEGER PRIMARY KEY AUTOINCREMENT, '
        'diary_id INTEGER, '
        'comment_id INTEGER, '
        'type INTEGER, '
        'application INTEGER DEFAULT 0, '
        'sequence INTEGER DEFAULT 0, '
        'path TEXT, '
        'name TEXT, '
        'duration INTEGER DEFAULT 0, '
        'surface TEXT, '
        'is_deleted INTEGER DEFAULT 0)',
    'CREATE TABLE IF NOT EXISTS comments ('
        'id INTEGER PRIMARY KEY AUTOINCREMENT, '
        'diary_id INTEGER, '
        'parent_id INTEGER, '
        'content TEXT, '
        'plain_content TEXT, '
        'content_type INTEGER DEFAULT 0, '
        'comment_role TEXT, '
        'create_at INTEGER, '
        'is_deleted INTEGER DEFAULT 0)',
    'CREATE TABLE IF NOT EXISTS diary_templates ('
        'id INTEGER PRIMARY KEY AUTOINCREMENT, '
        'diary_id INTEGER, '
        'is_deleted INTEGER DEFAULT 0)',
  ];

  void category(
    int id,
    String title, {
    int? parentId,
    String? categoryPath,
    int isDeleted = 0,
  }) => database.execute(
    'INSERT INTO categories (id, title, parent_id, category_path, is_deleted) '
    'VALUES (?, ?, ?, ?, ?)',
    [id, title, parentId, categoryPath, isDeleted],
  );

  void tag(
    int id,
    String title, {
    int? parentId,
    int isDeleted = 0,
  }) => database.execute(
    'INSERT INTO tags (id, title, parent_id, is_deleted) VALUES (?, ?, ?, ?)',
    [id, title, parentId, isDeleted],
  );

  void tagDiary(int diaryId, int tagId, {int isDeleted = 0}) =>
      database.execute(
        'INSERT INTO diaries_tags (diary, tag, is_deleted) VALUES (?, ?, ?)',
        [diaryId, tagId, isDeleted],
      );

  void feel(
    int id,
    int feelType, {
    String? title,
    int isDeleted = 0,
  }) => database.execute(
    'INSERT INTO feels (id, feel_type, title, is_deleted) VALUES (?, ?, ?, ?)',
    [id, feelType, title, isDeleted],
  );

  void weather(
    int id, {
    int? weatherType,
    String? title,
    String? weatherText,
    String? temperature,
    String? windDirection,
    String? windPower,
    String? humidity,
    int isDeleted = 0,
  }) => database.execute(
    'INSERT INTO weathers (id, weather_type, title, weather_text, temperature, '
    'winddirection, windpower, humidity, is_deleted) '
    'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)',
    [
      id,
      weatherType,
      title,
      weatherText,
      temperature,
      windDirection,
      windPower,
      humidity,
      isDeleted,
    ],
  );

  void location(
    int id, {
    String? title,
    String? province,
    String? city,
    String? district,
    double? latitude,
    double? longitude,
    int coord = 0,
    int isDeleted = 0,
  }) => database.execute(
    'INSERT INTO locations (id, title, province, city, district, latitude, '
    'longitude, coord, is_deleted) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)',
    [
      id,
      title,
      province,
      city,
      district,
      latitude,
      longitude,
      coord,
      isDeleted,
    ],
  );

  void diary(
    int id, {
    String title = '',
    String content = '',
    String plainContent = '',
    int? categoryId,
    int? feelId,
    int? weatherId,
    int? locationId,
    int sequence = 0,
    int favorite = 0,
    double score = 0,
    int secret = 0,
    int viewCount = 0,
    Object? diaryAt,
    Object? createAt,
    Object? updateAt,
    int isDeleted = 0,
  }) => database.execute(
    'INSERT INTO diaries (id, title, content, plain_content, category_id, '
    'feel_id, weather_id, location_id, sequence, favorite, score, secret, '
    'view_count, diary_at, create_at, update_at, is_deleted) '
    'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
    [
      id,
      title,
      content,
      plainContent,
      categoryId,
      feelId,
      weatherId,
      locationId,
      sequence,
      favorite,
      score,
      secret,
      viewCount,
      diaryAt,
      createAt ?? diaryAt,
      updateAt ?? createAt ?? diaryAt,
      isDeleted,
    ],
  );

  void media(
    int id, {
    int? diaryId,
    int? commentId,
    required int type,
    int application = 0,
    int sequence = 0,
    required String path,
    String? name,
    int duration = 0,
    String? surface,
    int isDeleted = 0,
  }) => database.execute(
    'INSERT INTO medias (id, diary_id, comment_id, type, application, '
    'sequence, path, name, duration, surface, is_deleted) '
    'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
    [
      id,
      diaryId,
      commentId,
      type,
      application,
      sequence,
      path,
      name,
      duration,
      surface,
      isDeleted,
    ],
  );

  void comment(
    int id,
    int diaryId, {
    int? parentId,
    String content = '',
    String plainContent = '',
    int contentType = 0,
    String? commentRole,
    Object? createAt,
    int isDeleted = 0,
  }) => database.execute(
    'INSERT INTO comments (id, diary_id, parent_id, content, plain_content, '
    'content_type, comment_role, create_at, is_deleted) '
    'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)',
    [
      id,
      diaryId,
      parentId,
      content,
      plainContent,
      contentType,
      commentRole,
      createAt,
      isDeleted,
    ],
  );

  void template(int diaryId, {int isDeleted = 0}) => database.execute(
    'INSERT INTO diary_templates (diary_id, is_deleted) VALUES (?, ?)',
    [diaryId, isDeleted],
  );

  void asset(String relativePath, List<int> bytes) {
    files[relativePath] = bytes;
  }

  /// 关闭数据库并读取字节（需要加密时按 SQLCipher 4 / 3 加密）。
  Uint8List closeAndReadBytes({
    bool encrypted = true,
    String key = defaultKey,
  }) {
    database.close();
    final plain = File(dbPath).readAsBytesSync();
    if (!encrypted) return plain;
    return encryptTianyueSqlCipher(plain, key, v3: sqlCipherV3);
  }

  /// 关闭数据库并打包为天悦日记 ZIP（默认 SQLCipher 4 加密 + `keystore`）。
  File pack({
    String name = 'TianYueDiaryBackup-20260401.zip',
    String rootDir = 'TianYueDiary',
    bool encrypted = true,
    String key = defaultKey,
    bool includeKeystore = true,
    String? keystoreContent,
  }) {
    final dbBytes = closeAndReadBytes(encrypted: encrypted, key: key);
    final archive = Archive();
    String prefix(String rel) => rootDir.isEmpty ? rel : '$rootDir/$rel';
    void add(String rel, List<int> bytes) =>
        archive.addFile(ArchiveFile(prefix(rel), bytes.length, bytes));

    add('db.sqlite', dbBytes);
    if (includeKeystore) {
      add('keystore', (keystoreContent ?? key).codeUnits);
    }
    files.forEach(add);
    return File(p.join(directory.path, name))
      ..writeAsBytesSync(ZipEncoder().encode(archive));
  }
}

/// 构造一页空白但带 reserved space 的合法 SQLite 3 文件，使后续 `sqlite3.open`
/// 写入表和行时自动把每页尾部 [reserveSize] 字节留空，供 SQLCipher 加密填入
/// IV + HMAC。
Uint8List _emptySqliteWithReserve({
  required int pageSize,
  required int reserveSize,
}) {
  final page = Uint8List(pageSize);
  const magic = 'SQLite format 3\x00';
  for (var i = 0; i < magic.length; i++) {
    page[i] = magic.codeUnitAt(i);
  }
  final header = ByteData.sublistView(page);
  header.setUint16(16, pageSize == 65536 ? 1 : pageSize, Endian.big);
  page[18] = 1; // legacy write version
  page[19] = 1; // legacy read version
  page[20] = reserveSize;
  page[21] = 64;
  page[22] = 32;
  page[23] = 32;
  header.setUint32(28, 1, Endian.big); // 1 page
  header.setUint32(44, 4, Endian.big); // schema format 4
  header.setUint32(56, 1, Endian.big); // UTF-8
  header.setUint32(92, 1, Endian.big); // version-valid-for
  header.setUint32(96, 3045000, Endian.big); // SQLite version

  // Page 1 的 sqlite_schema 叶子 B-tree 头（偏移 100 起）。
  page[100] = 0x0D;
  header.setUint16(105, pageSize - reserveSize, Endian.big);
  return page;
}

/// 纯 Dart SQLCipher 4（默认）与 SQLCipher 3 加密器，仅用于测试夹具。
///
/// 加密后的字节流与 C 版 SQLCipher 4.x / 3.x 完全兼容。
Uint8List encryptTianyueSqlCipher(
  Uint8List plaintext,
  String passphrase, {
  bool v3 = false,
}) {
  final pageSize = v3 ? 1024 : 4096;
  final kdfIter = v3 ? 64000 : 256000;
  final hmacSize = v3 ? 20 : 64;
  final reserveSize = v3 ? 48 : 80;
  final hash = v3 ? crypto.sha1 : crypto.sha512;

  if (plaintext.isEmpty || plaintext.length % pageSize != 0) {
    throw ArgumentError('plaintext length must be a multiple of $pageSize');
  }
  final salt = Uint8List.fromList(
    List<int>.generate(16, (i) => (0xA1 + i * 17) & 0xFF),
  );
  final hmacSalt = Uint8List(16);
  for (var i = 0; i < 16; i++) {
    hmacSalt[i] = salt[i] ^ 0x3A;
  }
  final encKey = _pbkdf2(
    Uint8List.fromList(passphrase.codeUnits),
    salt,
    kdfIter,
    32,
    hash,
  );
  final hmacKey = _pbkdf2(encKey, hmacSalt, 2, 32, hash);

  final output = Uint8List(plaintext.length);
  final pageCount = plaintext.length ~/ pageSize;
  final cipher = pc.CBCBlockCipher(pc.AESEngine());
  final pgnoBytes = Uint8List(4);
  final pgnoView = ByteData.sublistView(pgnoBytes);

  for (var pageIndex = 0; pageIndex < pageCount; pageIndex++) {
    final pageStart = pageIndex * pageSize;
    final dataStart = pageIndex == 0 ? 16 : 0;
    final dataEnd = pageSize - reserveSize;
    final iv = Uint8List.fromList(
      List<int>.generate(16, (i) => (0x31 + pageIndex * 7 + i * 13) & 0xFF),
    );
    if (pageIndex == 0) {
      output.setRange(0, 16, salt);
    }

    cipher.init(true, pc.ParametersWithIV(pc.KeyParameter(encKey), iv));
    final encryptedLen = dataEnd - dataStart;
    final encrypted = Uint8List(encryptedLen);
    for (var off = 0; off < encryptedLen; off += 16) {
      cipher.processBlock(
        plaintext,
        pageStart + dataStart + off,
        encrypted,
        off,
      );
    }
    output.setRange(pageStart + dataStart, pageStart + dataEnd, encrypted);
    output.setRange(pageStart + dataEnd, pageStart + dataEnd + 16, iv);

    pgnoView.setUint32(0, pageIndex + 1, Endian.little);
    final hmacInput = Uint8List(encryptedLen + 16 + 4)
      ..setRange(0, encryptedLen, encrypted)
      ..setRange(encryptedLen, encryptedLen + 16, iv)
      ..setRange(encryptedLen + 16, encryptedLen + 20, pgnoBytes);
    final mac = crypto.Hmac(hash, hmacKey).convert(hmacInput).bytes;
    output.setRange(
      pageStart + dataEnd + 16,
      pageStart + dataEnd + 16 + hmacSize,
      mac,
    );
  }
  return output;
}

Uint8List _pbkdf2(
  Uint8List password,
  Uint8List salt,
  int iterations,
  int keyLength,
  crypto.Hash hash,
) {
  final hmac = crypto.Hmac(hash, password);
  final digestLen = hash == crypto.sha512 ? 64 : 20;
  final blockCount = (keyLength + digestLen - 1) ~/ digestLen;
  final out = Uint8List(blockCount * digestLen);
  final saltBlock = Uint8List(salt.length + 4)..setRange(0, salt.length, salt);
  final counter = ByteData.sublistView(saltBlock);

  for (var block = 1; block <= blockCount; block++) {
    counter.setUint32(salt.length, block, Endian.big);
    var u = hmac.convert(saltBlock).bytes;
    final t = Uint8List.fromList(u);
    for (var i = 1; i < iterations; i++) {
      u = hmac.convert(u).bytes;
      for (var j = 0; j < digestLen; j++) {
        t[j] ^= u[j];
      }
    }
    out.setRange((block - 1) * digestLen, block * digestLen, t);
  }
  return Uint8List.sublistView(out, 0, keyLength);
}
