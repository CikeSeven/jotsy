import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart' as crypto;
import 'package:path/path.dart' as p;
import 'package:pointycastle/export.dart' as pc;
import 'package:sqlite3/sqlite3.dart';

/// 天悦日记数据库导出 / 备份的测试夹具。
///
/// 表结构与天悦日记 v1.9.0（Drift schema v45）保持一致；默认通过初始化带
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
        'asset_path TEXT, '
        'asset_type INTEGER DEFAULT 0, '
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
    int? feelType, {
    String? title,
    String? assetPath,
    int assetType = 0,
    int isDeleted = 0,
  }) => database.execute(
    'INSERT INTO feels (id, feel_type, title, asset_path, asset_type, is_deleted) '
    'VALUES (?, ?, ?, ?, ?, ?)',
    [id, feelType, title, assetPath, assetType, isDeleted],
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
    List<int>? salt,
  }) {
    database.close();
    final plain = File(dbPath).readAsBytesSync();
    if (!encrypted) return plain;
    return encryptTianyueSqlCipher(plain, key, v3: sqlCipherV3, salt: salt);
  }

  /// 关闭数据库并打包为天悦日记 ZIP（默认 SQLCipher 4 加密 + `keystore`）。
  File pack({
    String name = 'TianYueDiaryBackup-20260401.zip',
    String rootDir = 'TianYueDiary',
    bool encrypted = true,
    String key = defaultKey,
    List<int>? salt,
    bool includeKeystore = true,
    String? keystoreContent,
  }) {
    final dbBytes = closeAndReadBytes(
      encrypted: encrypted,
      key: key,
      salt: salt,
    );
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
  List<int>? salt,
}) {
  final pageSize = v3 ? 1024 : 4096;
  final kdfIter = v3 ? 64000 : 256000;
  final hmacSize = v3 ? 20 : 64;
  final reserveSize = v3 ? 48 : 80;
  final hash = v3 ? crypto.sha1 : crypto.sha512;

  if (plaintext.isEmpty || plaintext.length % pageSize != 0) {
    throw ArgumentError('plaintext length must be a multiple of $pageSize');
  }
  if (salt != null && salt.length != 16) {
    throw ArgumentError.value(salt.length, 'salt', 'must be 16 bytes');
  }
  final resolvedSalt = salt != null
      ? Uint8List.fromList(salt)
      : Uint8List.fromList(
          List<int>.generate(16, (i) => (0xA1 + i * 17) & 0xFF),
        );
  final hmacSalt = Uint8List(16);
  for (var i = 0; i < 16; i++) {
    hmacSalt[i] = resolvedSalt[i] ^ 0x3A;
  }
  final encKey = _pbkdf2(
    Uint8List.fromList(passphrase.codeUnits),
    resolvedSalt,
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
      output.setRange(0, 16, resolvedSalt);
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

/// 生成与真实 SQLCipher 4 字节级兼容的加密主库 + 加密 `-wal` 日志（仅用于测试）：
///
/// - [basePlaintext] 为上次 checkpoint 后的主库快照；
/// - [committedPlaintext] 为已提交事务后的最新完整快照（对比差异页写入已提交 WAL 帧，
///   最后一帧写 `dbSize = committedPageCount`）；
/// - 可选 [uncommittedPlaintext] 会追加未以 `dbSize > 0` 收尾的未提交帧，用于验证
///   WAL 重放不会把未提交事务渗入结果。
({Uint8List dbBytes, Uint8List walBytes}) encryptTianyueSqlCipherWithWal({
  required Uint8List basePlaintext,
  required Uint8List committedPlaintext,
  required String passphrase,
  Uint8List? uncommittedPlaintext,
}) {
  const pageSize = 4096;
  const kdfIter = 256000;
  const hmacSize = 64;
  const reserveSize = 80;
  const hash = crypto.sha512;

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

  Uint8List encryptPage(Uint8List plainPage, int pgno, int ivSeed) {
    final out = Uint8List(pageSize);
    final dataStart = pgno == 1 ? 16 : 0;
    const dataEnd = pageSize - reserveSize;
    final iv = Uint8List.fromList(
      List<int>.generate(16, (i) => (ivSeed + pgno * 7 + i * 13) & 0xFF),
    );
    if (pgno == 1) out.setRange(0, 16, salt);
    final cipher = pc.CBCBlockCipher(pc.AESEngine())
      ..init(true, pc.ParametersWithIV(pc.KeyParameter(encKey), iv));
    final encryptedLen = dataEnd - dataStart;
    final encrypted = Uint8List(encryptedLen);
    for (var off = 0; off < encryptedLen; off += 16) {
      cipher.processBlock(plainPage, dataStart + off, encrypted, off);
    }
    out.setRange(dataStart, dataEnd, encrypted);
    out.setRange(dataEnd, dataEnd + 16, iv);
    final pgnoBytes = Uint8List(4);
    ByteData.sublistView(pgnoBytes).setUint32(0, pgno, Endian.little);
    final hmacInput = Uint8List(encryptedLen + 16 + 4)
      ..setRange(0, encryptedLen, encrypted)
      ..setRange(encryptedLen, encryptedLen + 16, iv)
      ..setRange(encryptedLen + 16, encryptedLen + 20, pgnoBytes);
    final mac = crypto.Hmac(hash, hmacKey).convert(hmacInput).bytes;
    out.setRange(dataEnd + 16, dataEnd + 16 + hmacSize, mac);
    return out;
  }

  // 主库设为 WAL 模式标志（page 1 bytes 18..19 = 2）并逐页加密。
  final baseCopy = Uint8List.fromList(basePlaintext);
  baseCopy[18] = 2;
  baseCopy[19] = 2;
  final basePages = baseCopy.length ~/ pageSize;
  final dbBytes = Uint8List(baseCopy.length);
  for (var i = 0; i < basePages; i++) {
    final enc = encryptPage(
      Uint8List.sublistView(baseCopy, i * pageSize, (i + 1) * pageSize),
      i + 1,
      0x31,
    );
    dbBytes.setRange(i * pageSize, (i + 1) * pageSize, enc);
  }

  // 构造 WAL 头 + 帧序列（小端 checksum，magic 0x377F0682）。
  const salt1 = 0x1AF004EC;
  const salt2 = 0xF2AEC63E;
  ({int s0, int s1}) walCksum(Uint8List data, int s0, int s1) {
    final view = ByteData.sublistView(data);
    var a = s0;
    var b = s1;
    for (var i = 0; i < data.length; i += 8) {
      final x0 = view.getUint32(i, Endian.little);
      final x1 = view.getUint32(i + 4, Endian.little);
      a = (a + x0 + b) & 0xFFFFFFFF;
      b = (b + x1 + a) & 0xFFFFFFFF;
    }
    return (s0: a, s1: b);
  }

  final walHeader = Uint8List(32);
  final hdrView = ByteData.sublistView(walHeader)
    ..setUint32(0, 0x377F0682, Endian.big)
    ..setUint32(4, 3007000, Endian.big)
    ..setUint32(8, pageSize, Endian.big)
    ..setUint32(12, 1, Endian.big)
    ..setUint32(16, salt1, Endian.big)
    ..setUint32(20, salt2, Endian.big);
  final hdrSum = walCksum(Uint8List.sublistView(walHeader, 0, 24), 0, 0);
  hdrView
    ..setUint32(24, hdrSum.s0, Endian.big)
    ..setUint32(28, hdrSum.s1, Endian.big);

  final committedCopy = Uint8List.fromList(committedPlaintext);
  committedCopy[18] = 2;
  committedCopy[19] = 2;
  final committedPages = committedCopy.length ~/ pageSize;
  final walBuilder = BytesBuilder(copy: false)..add(walHeader);
  var s0 = hdrSum.s0;
  var s1 = hdrSum.s1;

  void appendFrame(int pgno, int dbSize, Uint8List encPage) {
    final frameHdr = Uint8List(24);
    final fv = ByteData.sublistView(frameHdr)
      ..setUint32(0, pgno, Endian.big)
      ..setUint32(4, dbSize, Endian.big)
      ..setUint32(8, salt1, Endian.big)
      ..setUint32(12, salt2, Endian.big);
    var sum = walCksum(Uint8List.sublistView(frameHdr, 0, 8), s0, s1);
    sum = walCksum(encPage, sum.s0, sum.s1);
    s0 = sum.s0;
    s1 = sum.s1;
    fv
      ..setUint32(16, s0, Endian.big)
      ..setUint32(20, s1, Endian.big);
    walBuilder
      ..add(frameHdr)
      ..add(encPage);
  }

  for (var i = 0; i < committedPages; i++) {
    final pgno = i + 1;
    final dbSize = pgno == committedPages ? committedPages : 0;
    final enc = encryptPage(
      Uint8List.sublistView(committedCopy, i * pageSize, (i + 1) * pageSize),
      pgno,
      0x59,
    );
    appendFrame(pgno, dbSize, enc);
  }

  if (uncommittedPlaintext != null) {
    final unCopy = Uint8List.fromList(uncommittedPlaintext);
    unCopy[18] = 2;
    unCopy[19] = 2;
    final unPages = unCopy.length ~/ pageSize;
    for (var i = 0; i < unPages; i++) {
      final pgno = i + 1;
      // dbSize == 0：未提交事务，重放时不得生效。
      final enc = encryptPage(
        Uint8List.sublistView(unCopy, i * pageSize, (i + 1) * pageSize),
        pgno,
        0x77,
      );
      appendFrame(pgno, 0, enc);
    }
  }

  return (dbBytes: dbBytes, walBytes: walBuilder.takeBytes());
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
