import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:pointycastle/export.dart'
    show AESEngine, CBCBlockCipher, KeyParameter, ParametersWithIV;

import 'journal_import_tianyue_wal.dart';

/// 天悦日记数据库使用的 SQLCipher 文件解密（纯 Dart 实现）。
///
/// 天悦日记在打开 `TianYueDiary/db.sqlite` 时读取同目录 `keystore`（UUID v1
/// 明文字符串）并执行 `PRAGMA key = '<key>';`，不额外改写其他加密参数，
/// 对应 SQLCipher 4 默认配置：
/// - 页大小 4096 字节，页尾保留区 80 字节（16 字节 IV + 64 字节 HMAC-SHA512）；
/// - 首页前 16 字节为随机盐，PBKDF2-HMAC-SHA512 迭代 256000 次导出 32 字节
///   AES-256-CBC 密钥；盐按字节异或 `0x3a` 后再迭代 2 次导出 32 字节 HMAC 密钥；
/// - 每页校验 `HMAC(密文 || IV || 小端 uint32 页号)` 后解密，首页头部还原为
///   `SQLite format 3\0`，页尾保留区清零，产出的文件即可直接交给标准 sqlite3
///   打开。
///
/// 若 SQLCipher 4 校验失败且文件大小是 1024 的整数倍，还会按 SQLCipher 3
/// 默认参数（页大小 1024、PBKDF2-HMAC-SHA1 64000 次、HMAC-SHA1、保留区 48）
/// 兜底尝试，兼容早期历史备份。

const List<int> _sqliteHeader = <int>[
  0x53, 0x51, 0x4C, 0x69, 0x74, 0x65, 0x20, 0x66, // "SQLite f"
  0x6F, 0x72, 0x6D, 0x61, 0x74, 0x20, 0x33, 0x00, // "ormat 3\0"
];

const int _saltLength = 16;
const int _ivLength = 16;
const int _keyLength = 32;
const int _hmacSaltMask = 0x3A;
const int _fastKdfIterations = 2;

/// SQLCipher 解密失败：文件损坏、不是 SQLCipher 格式，或密钥不匹配。
class TianyueSqlCipherException implements Exception {
  const TianyueSqlCipherException(this.message, {this.wrongKey = false});

  final String message;

  /// 文件结构符合 SQLCipher 特征但密钥校验失败，界面据此提示“加密备份”。
  final bool wrongKey;

  @override
  String toString() => 'TianyueSqlCipherException($message)';
}

/// 判断文件头是否是未加密的标准 SQLite 3 数据库。
bool isPlainSqliteFile(File file) {
  if (!file.existsSync()) return false;
  final handle = file.openSync();
  try {
    final head = handle.readSync(_sqliteHeader.length);
    if (head.length != _sqliteHeader.length) return false;
    for (var i = 0; i < _sqliteHeader.length; i++) {
      if (head[i] != _sqliteHeader[i]) return false;
    }
    return true;
  } finally {
    handle.closeSync();
  }
}

/// 文件大小是否符合 SQLCipher 页对齐特征（用于缺少 `keystore` 时识别加密库）。
bool looksLikeSqlCipherFile(File file) {
  if (!file.existsSync()) return false;
  final length = file.lengthSync();
  return length >= 1024 && length % 1024 == 0 && !isPlainSqliteFile(file);
}

/// 把 SQLCipher 加密的 [source] 解密写出到 [destination]（同步流式逐页处理），
/// 并返回实际通过校验的密钥与首页 16 字节随机盐，供调用方派生来源库身份。
///
/// [passphrase] 为 `keystore` 原文；若原文含尾随换行且校验失败，会回退尝试
/// 去掉首尾空白后的值，兼容手工保存过 `keystore` 的情况。
///
/// 若同目录存在非空 [walSource]（`db.sqlite-wal`），会按 SQLite WAL 规范校验
/// 并解密其中全部已提交事务帧覆写到输出库；若 WAL 损坏、页大小不匹配或已提交帧
/// 校验失败则直接报错，绝不静默退回旧主库快照。
({String passphrase, Uint8List salt}) decryptTianyueSqlCipher(
  File source,
  File destination, {
  required String passphrase,
  File? walSource,
  void Function(int donePages, int totalPages)? onProgress,
}) {
  if (!source.existsSync()) {
    throw const TianyueSqlCipherException('数据库文件不存在');
  }
  if (passphrase.isEmpty) {
    throw const TianyueSqlCipherException('密钥为空', wrongKey: true);
  }
  // PBKDF2-HMAC-SHA512 256000 次迭代发生在逐页解密之前，先切入解密阶段提示。
  onProgress?.call(0, 0);
  final hasWal =
      walSource != null && walSource.existsSync() && walSource.lengthSync() > 0;
  final int? walPageSize;
  if (hasWal) {
    try {
      walPageSize = peekTianyueWalPageSize(walSource);
    } on TianyueWalException catch (error) {
      throw TianyueSqlCipherException(error.message);
    }
  } else {
    walPageSize = null;
  }

  final length = source.lengthSync();
  if (length == 0) {
    if (walPageSize == null) {
      throw const TianyueSqlCipherException('数据库文件为空');
    }
  } else if (length < 1024 || length % 1024 != 0) {
    throw const TianyueSqlCipherException('文件大小不符合 SQLCipher 页对齐');
  }

  final candidates = <String>[
    passphrase,
    if (passphrase.trim() case final trimmed
        when trimmed.isNotEmpty && trimmed != passphrase)
      trimmed,
  ];
  final profiles = <_SqlCipherProfile>[
    for (final profile in const [_SqlCipherProfile.v4, _SqlCipherProfile.v3])
      if ((length == 0 ||
              (length >= profile.pageSize && length % profile.pageSize == 0)) &&
          (walPageSize == null || walPageSize == profile.pageSize))
        profile,
  ];
  if (profiles.isEmpty) {
    throw const TianyueSqlCipherException('SQLCipher 主库与 WAL 页大小不兼容');
  }

  try {
    for (final profile in profiles) {
      final TianyueWalSnapshot? walSnapshot;
      if (hasWal) {
        try {
          walSnapshot = readTianyueWalSnapshot(
            walSource,
            expectedPageSize: profile.pageSize,
          );
        } on TianyueWalException catch (error) {
          throw TianyueSqlCipherException(error.message);
        }
      } else {
        walSnapshot = null;
      }

      for (final candidate in candidates) {
        final salt = _tryDecrypt(
          source,
          destination,
          candidate,
          profile,
          walSnapshot: walSnapshot,
          onProgress: onProgress,
        );
        if (salt != null) {
          return (passphrase: candidate, salt: salt);
        }
      }
    }
    throw const TianyueSqlCipherException('SQLCipher 密钥校验失败', wrongKey: true);
  } catch (_) {
    if (destination.existsSync()) {
      try {
        destination.deleteSync();
      } on FileSystemException {
        // 暂存区会在导入结束时统一清理。
      }
    }
    rethrow;
  }
}

Uint8List? _tryDecrypt(
  File source,
  File destination,
  String passphrase,
  _SqlCipherProfile profile, {
  TianyueWalSnapshot? walSnapshot,
  void Function(int donePages, int totalPages)? onProgress,
}) {
  final length = source.lengthSync();
  final pageSize = profile.pageSize;
  if (length > 0 && (length < pageSize || length % pageSize != 0)) {
    return null;
  }
  final pageCount = length ~/ pageSize;

  final reader = source.openSync();
  try {
    final Uint8List firstPage;
    if (pageCount > 0) {
      firstPage = Uint8List(pageSize);
      if (reader.readIntoSync(firstPage) != pageSize) return null;
    } else {
      final walPage1 = walSnapshot?.committedPages[1];
      if (walPage1 == null) {
        throw const TianyueSqlCipherException('主库为空且 WAL 缺少第 1 页');
      }
      firstPage = walPage1;
    }

    final salt = Uint8List.sublistView(firstPage, 0, _saltLength);
    final keys = _deriveKeys(passphrase, salt, profile);
    if (keys == null) return null;

    final hmac = crypto.Hmac(profile.hash, keys.hmacKey);
    final pageBuffer = Uint8List(pageSize);
    final hmacInput = Uint8List(pageSize - profile.reserveSize + _ivLength + 4);
    if (!_decryptPage(
      encrypted: firstPage,
      decrypted: pageBuffer,
      hmacInput: hmacInput,
      pageNumber: 1,
      profile: profile,
      encKey: keys.encKey,
      hmac: hmac,
    )) {
      return null;
    }
    if (!_validDecryptedHeader(pageBuffer, profile)) return null;

    // 明文单文件输出统一改为 legacy rollback 模式，避免只读打开时再寻找 -wal/-shm。
    _clearWalHeaderFlags(pageBuffer);

    final walPageCount = walSnapshot?.committedPages.length ?? 0;
    final totalPages = pageCount + walPageCount;
    var decryptedPages = 0;
    var lastReportedPages = 0;
    var lastReportMs = 0;
    final watch = onProgress != null && totalPages > 0
        ? (Stopwatch()..start())
        : null;
    void reportPages(int done, {bool force = false}) {
      if (watch == null) return;
      final clamped = done.clamp(0, totalPages);
      final elapsedMs = watch.elapsedMilliseconds;
      if (force ||
          clamped - lastReportedPages >= 64 ||
          elapsedMs - lastReportMs >= 80 ||
          clamped >= totalPages) {
        lastReportedPages = clamped;
        lastReportMs = elapsedMs;
        onProgress!(clamped, totalPages);
      }
    }

    destination.parent.createSync(recursive: true);
    final writer = destination.openSync(mode: FileMode.write);
    try {
      if (pageCount > 0) {
        writer.writeFromSync(pageBuffer);
        decryptedPages = 1;
        reportPages(decryptedPages, force: true);
        final encryptedPage = Uint8List(pageSize);
        for (var pageNumber = 2; pageNumber <= pageCount; pageNumber++) {
          if (reader.readIntoSync(encryptedPage) != pageSize) return null;
          if (!_decryptPage(
            encrypted: encryptedPage,
            decrypted: pageBuffer,
            hmacInput: hmacInput,
            pageNumber: pageNumber,
            profile: profile,
            encKey: keys.encKey,
            hmac: hmac,
          )) {
            return null;
          }
          writer.writeFromSync(pageBuffer);
          decryptedPages++;
          reportPages(decryptedPages);
        }
      }

      if (walSnapshot != null && !walSnapshot.isEmpty) {
        final finalLength = walSnapshot.committedDbSize * pageSize;
        if (finalLength > pageCount * pageSize) {
          writer.truncateSync(finalLength);
        }
        final orderedPages = walSnapshot.committedPages.keys.toList()..sort();
        for (final pgno in orderedPages) {
          final encryptedWalPage = walSnapshot.committedPages[pgno]!;
          if (!_decryptPage(
            encrypted: encryptedWalPage,
            decrypted: pageBuffer,
            hmacInput: hmacInput,
            pageNumber: pgno,
            profile: profile,
            encKey: keys.encKey,
            hmac: hmac,
          )) {
            // 主库首页已通过密钥校验，此时 WAL 已提交帧失败说明 WAL 损坏或
            // 与主库不匹配，立即中止，绝不静默忽略 WAL。
            throw TianyueSqlCipherException('SQLCipher WAL 第 $pgno 页校验失败');
          }
          if (pgno == 1) {
            if (!_validDecryptedHeader(pageBuffer, profile)) {
              throw const TianyueSqlCipherException('SQLCipher WAL 第 1 页头无效');
            }
            _clearWalHeaderFlags(pageBuffer);
          }
          writer.setPositionSync((pgno - 1) * pageSize);
          writer.writeFromSync(pageBuffer);
          decryptedPages++;
          reportPages(decryptedPages);
        }
        if (finalLength < pageCount * pageSize) {
          writer.truncateSync(finalLength);
        }
        // 更新第 1 页头中的数据库总页数字段（字节 28..31），保持与截断后长度一致。
        final sizeBytes = Uint8List(4);
        ByteData.sublistView(
          sizeBytes,
        ).setUint32(0, walSnapshot.committedDbSize, Endian.big);
        writer.setPositionSync(28);
        writer.writeFromSync(sizeBytes);
      }

      if (watch != null && lastReportedPages < totalPages) {
        reportPages(totalPages, force: true);
      }
      writer.flushSync();
      return Uint8List.fromList(salt);
    } finally {
      writer.closeSync();
    }
  } finally {
    reader.closeSync();
  }
}

void _clearWalHeaderFlags(Uint8List page1) {
  if (page1[18] == 2) page1[18] = 1;
  if (page1[19] == 2) page1[19] = 1;
}

/// 校验并解密单页：验证尾部 HMAC，再做 AES-256-CBC 解密并清零保留区。
bool _decryptPage({
  required Uint8List encrypted,
  required Uint8List decrypted,
  required Uint8List hmacInput,
  required int pageNumber,
  required _SqlCipherProfile profile,
  required Uint8List encKey,
  required crypto.Hmac hmac,
}) {
  final payloadStart = pageNumber == 1 ? _saltLength : 0;
  final ivOffset = profile.pageSize - profile.reserveSize;
  final hmacOffset = ivOffset + _ivLength;
  final payloadAndIvLength = hmacOffset - payloadStart;

  // HMAC 覆盖范围：密文 || 16 字节 IV || 4 字节小端页号（从 1 开始）。
  hmacInput.setRange(0, payloadAndIvLength, encrypted, payloadStart);
  hmacInput[payloadAndIvLength] = pageNumber & 0xFF;
  hmacInput[payloadAndIvLength + 1] = (pageNumber >> 8) & 0xFF;
  hmacInput[payloadAndIvLength + 2] = (pageNumber >> 16) & 0xFF;
  hmacInput[payloadAndIvLength + 3] = (pageNumber >> 24) & 0xFF;
  final digest = hmac.convert(
    Uint8List.sublistView(hmacInput, 0, payloadAndIvLength + 4),
  );

  var diff = 0;
  final computed = digest.bytes;
  for (var i = 0; i < profile.hmacLength; i++) {
    diff |= computed[i] ^ encrypted[hmacOffset + i];
  }
  if (diff != 0) return false;

  final iv = Uint8List.sublistView(encrypted, ivOffset, hmacOffset);
  final cipher = CBCBlockCipher(AESEngine())
    ..init(false, ParametersWithIV<KeyParameter>(KeyParameter(encKey), iv));

  if (pageNumber == 1) {
    decrypted.setRange(0, _sqliteHeader.length, _sqliteHeader);
  }
  for (var offset = payloadStart; offset < ivOffset; offset += 16) {
    cipher.processBlock(encrypted, offset, decrypted, offset);
  }
  decrypted.fillRange(ivOffset, profile.pageSize, 0);
  return true;
}

/// 校验还原后的 SQLite 3 首页头部关键常量（页大小、格式版本、保留区与负载系数）。
bool _validDecryptedHeader(Uint8List page1, _SqlCipherProfile profile) {
  final rawPageSize = (page1[16] << 8) | page1[17];
  final headerPageSize = rawPageSize == 1 ? 65536 : rawPageSize;
  if (headerPageSize != profile.pageSize) return false;
  if (page1[18] < 1 || page1[18] > 2 || page1[19] < 1 || page1[19] > 2) {
    return false;
  }
  return page1[20] >= profile.reserveSize &&
      page1[21] == 64 &&
      page1[22] == 32 &&
      page1[23] == 32;
}

({Uint8List encKey, Uint8List hmacKey})? _deriveKeys(
  String passphrase,
  Uint8List salt,
  _SqlCipherProfile profile,
) {
  final rawHex = RegExp(
    r"^[xX]'([0-9a-fA-F]{64})([0-9a-fA-F]{32})?'$",
  ).firstMatch(passphrase);
  final Uint8List encKey;
  if (rawHex != null) {
    final explicitSalt = rawHex.group(2);
    if (explicitSalt != null) {
      final expectedSalt = _decodeHex(explicitSalt);
      for (var i = 0; i < _saltLength; i++) {
        if (expectedSalt[i] != salt[i]) return null;
      }
    }
    encKey = _decodeHex(rawHex.group(1)!);
  } else {
    encKey = _pbkdf2(
      Uint8List.fromList(utf8.encode(passphrase)),
      salt,
      profile.kdfIterations,
      _keyLength,
      profile.hash,
    );
  }

  final hmacSalt = Uint8List(_saltLength);
  for (var i = 0; i < _saltLength; i++) {
    hmacSalt[i] = salt[i] ^ _hmacSaltMask;
  }
  final hmacKey = _pbkdf2(
    encKey,
    hmacSalt,
    _fastKdfIterations,
    _keyLength,
    profile.hash,
  );
  return (encKey: encKey, hmacKey: hmacKey);
}

/// 标准 RFC 2898 PBKDF2-HMAC（使用 `package:crypto`，速度较 pointycastle 快约 10 倍）。
Uint8List _pbkdf2(
  Uint8List password,
  Uint8List salt,
  int iterations,
  int keyLength,
  crypto.Hash hash,
) {
  final hmac = crypto.Hmac(hash, password);
  final blockLength = hash.convert(const <int>[]).bytes.length;
  final blocks = (keyLength + blockLength - 1) ~/ blockLength;
  final derived = Uint8List(keyLength);
  final saltBlock = Uint8List(salt.length + 4)..setRange(0, salt.length, salt);

  var offset = 0;
  for (var blockIndex = 1; blockIndex <= blocks; blockIndex++) {
    saltBlock[salt.length] = (blockIndex >> 24) & 0xFF;
    saltBlock[salt.length + 1] = (blockIndex >> 16) & 0xFF;
    saltBlock[salt.length + 2] = (blockIndex >> 8) & 0xFF;
    saltBlock[salt.length + 3] = blockIndex & 0xFF;

    var u = hmac.convert(saltBlock).bytes;
    final t = Uint8List.fromList(u);
    for (var i = 1; i < iterations; i++) {
      u = hmac.convert(u).bytes;
      for (var j = 0; j < t.length; j++) {
        t[j] ^= u[j];
      }
    }
    final take = (keyLength - offset).clamp(0, t.length);
    derived.setRange(offset, offset + take, t);
    offset += take;
  }
  return derived;
}

Uint8List _decodeHex(String hex) {
  final out = Uint8List(hex.length ~/ 2);
  for (var i = 0; i < out.length; i++) {
    out[i] = int.parse(hex.substring(i * 2, i * 2 + 2), radix: 16);
  }
  return out;
}

enum _SqlCipherProfile {
  v4(pageSize: 4096, kdfIterations: 256000, hmacLength: 64, reserveSize: 80),
  v3(pageSize: 1024, kdfIterations: 64000, hmacLength: 20, reserveSize: 48);

  const _SqlCipherProfile({
    required this.pageSize,
    required this.kdfIterations,
    required this.hmacLength,
    required this.reserveSize,
  });

  final int pageSize;
  final int kdfIterations;
  final int hmacLength;
  final int reserveSize;

  crypto.Hash get hash => switch (this) {
    v4 => crypto.sha512,
    v3 => crypto.sha1,
  };
}
