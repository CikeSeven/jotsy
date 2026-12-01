import 'dart:io';
import 'dart:typed_data';

/// 读取并校验 SQLite / SQLCipher 的 `-wal` 文件，按 SQLite WAL 规范提取全部
/// 已提交事务的最新页镜像。
///
/// 在 SQLCipher 4 / 3 中，WAL 的 32 字节文件头与每帧的 24 字节帧头都是明文，
/// 帧校验和覆盖的是帧头前 8 字节与紧随其后的密文页；每个已提交帧内的密文页
/// 与主库使用完全相同的密钥、页号和保留区结构。
///
/// - 0 字节 WAL 视作已截断的空日志，返回 null；
/// - 1~31 字节、头校验失败或页大小不匹配的 WAL 属于损坏日志，抛出
///   [TianyueWalException]，避免静默回退到旧主库快照而漏导数据；
/// - 遇到 salt 变更或尾部帧校验不匹配按 SQLite WAL 规范视为有效帧结束
///   （旧 checkpoint 轮次残余或崩溃未写完的尾部）；
/// - 仅保留以 `dbSize > 0` 收尾的已提交事务，丢弃未提交帧。
class TianyueWalSnapshot {
  const TianyueWalSnapshot({
    required this.committedPages,
    required this.committedDbSize,
  });

  /// 已提交事务中各页号（从 1 开始）对应的最新密文页。
  final Map<int, Uint8List> committedPages;

  /// 最后一个已提交事务记录的数据库总页数；0 表示 WAL 中没有已提交事务。
  final int committedDbSize;

  bool get isEmpty => committedPages.isEmpty || committedDbSize <= 0;
}

class TianyueWalException implements Exception {
  const TianyueWalException(this.message);

  final String message;

  @override
  String toString() => 'TianyueWalException($message)';
}

const int _walHeaderSize = 32;
const int _walFrameHeaderSize = 24;
const int _walMagicLittleEndian = 0x377F0682;
const int _walMagicBigEndian = 0x377F0683;
const int _walFormatVersion = 3007000;

/// 读取 WAL 文件头的页大小（仅用于主库 0 字节时探测 profile）；空 WAL 返回 null。
int? peekTianyueWalPageSize(File walFile) {
  if (!walFile.existsSync()) return null;
  final length = walFile.lengthSync();
  if (length == 0) return null;
  if (length < _walHeaderSize) {
    throw const TianyueWalException('SQLCipher WAL 文件头不完整');
  }
  final reader = walFile.openSync();
  try {
    final header = Uint8List(_walHeaderSize);
    if (reader.readIntoSync(header) != _walHeaderSize) {
      throw const TianyueWalException('无法读取 SQLCipher WAL 文件头');
    }
    return _parseWalHeader(header).pageSize;
  } finally {
    reader.closeSync();
  }
}

/// 解析 [walFile] 并返回其中全部已提交事务的加密页镜像；0 字节或不存在时返回 null。
TianyueWalSnapshot? readTianyueWalSnapshot(
  File walFile, {
  required int expectedPageSize,
}) {
  if (!walFile.existsSync()) return null;
  final length = walFile.lengthSync();
  if (length == 0) return null;
  if (length < _walHeaderSize) {
    throw const TianyueWalException('SQLCipher WAL 文件头不完整');
  }

  final reader = walFile.openSync();
  try {
    final headerBytes = Uint8List(_walHeaderSize);
    if (reader.readIntoSync(headerBytes) != _walHeaderSize) {
      throw const TianyueWalException('无法读取 SQLCipher WAL 文件头');
    }
    final header = _parseWalHeader(headerBytes);
    if (header.pageSize != expectedPageSize) {
      throw TianyueWalException(
        'SQLCipher WAL 页大小不匹配（期望 $expectedPageSize，实际 ${header.pageSize}）',
      );
    }

    final frameSize = _walFrameHeaderSize + header.pageSize;
    final frameBytes = Uint8List(frameSize);
    final committed = <int, Uint8List>{};
    final pending = <int, Uint8List>{};
    var committedDbSize = 0;
    var s0 = header.checksum1;
    var s1 = header.checksum2;

    var remaining = length - _walHeaderSize;
    while (remaining >= frameSize) {
      if (reader.readIntoSync(frameBytes) != frameSize) break;
      remaining -= frameSize;

      final view = ByteData.sublistView(frameBytes, 0, _walFrameHeaderSize);
      final pgno = view.getUint32(0, Endian.big);
      final dbSize = view.getUint32(4, Endian.big);
      final frameSalt1 = view.getUint32(8, Endian.big);
      final frameSalt2 = view.getUint32(12, Endian.big);
      final frameCksum1 = view.getUint32(16, Endian.big);
      final frameCksum2 = view.getUint32(20, Endian.big);

      // salt 变化表示进入上一轮 checkpoint 遗留的旧帧，按 SQLite 规范正常结束。
      if (pgno == 0 ||
          frameSalt1 != header.salt1 ||
          frameSalt2 != header.salt2) {
        break;
      }

      var sum = _walChecksum(
        Uint8List.sublistView(frameBytes, 0, 8),
        s0,
        s1,
        bigEndian: header.bigEndianChecksum,
      );
      final pageSlice = Uint8List.sublistView(
        frameBytes,
        _walFrameHeaderSize,
        frameSize,
      );
      sum = _walChecksum(
        pageSlice,
        sum.s0,
        sum.s1,
        bigEndian: header.bigEndianChecksum,
      );
      // 校验和不匹配表示崩溃截断或旧帧尾部，按 SQLite 规范停止并忽略未提交帧。
      if (sum.s0 != frameCksum1 || sum.s1 != frameCksum2) {
        break;
      }
      s0 = sum.s0;
      s1 = sum.s1;
      pending[pgno] = Uint8List.fromList(pageSlice);

      if (dbSize > 0) {
        committed.addAll(pending);
        pending.clear();
        committedDbSize = dbSize;
      }
    }

    // 丢弃超过最终 committedDbSize 的页（如事务内曾截断数据库）。
    if (committedDbSize > 0) {
      committed.removeWhere((pgno, _) => pgno > committedDbSize);
    } else {
      committed.clear();
    }
    return TianyueWalSnapshot(
      committedPages: committed,
      committedDbSize: committedDbSize,
    );
  } finally {
    reader.closeSync();
  }
}

({
  int pageSize,
  int salt1,
  int salt2,
  int checksum1,
  int checksum2,
  bool bigEndianChecksum,
})
_parseWalHeader(Uint8List header) {
  final view = ByteData.sublistView(header);
  final magic = view.getUint32(0, Endian.big);
  final bool bigEndianChecksum;
  if (magic == _walMagicLittleEndian) {
    bigEndianChecksum = false;
  } else if (magic == _walMagicBigEndian) {
    bigEndianChecksum = true;
  } else {
    throw const TianyueWalException('SQLCipher WAL 魔数无效');
  }

  final format = view.getUint32(4, Endian.big);
  if (format != _walFormatVersion) {
    throw TianyueWalException('不支持的 SQLCipher WAL 格式版本：$format');
  }
  final rawPageSize = view.getUint32(8, Endian.big);
  final pageSize = rawPageSize == 1 ? 65536 : rawPageSize;
  if (pageSize < 512 || (pageSize & (pageSize - 1)) != 0) {
    throw TianyueWalException('SQLCipher WAL 页大小非法：$pageSize');
  }

  final salt1 = view.getUint32(16, Endian.big);
  final salt2 = view.getUint32(20, Endian.big);
  final checksum1 = view.getUint32(24, Endian.big);
  final checksum2 = view.getUint32(28, Endian.big);
  final computed = _walChecksum(
    Uint8List.sublistView(header, 0, 24),
    0,
    0,
    bigEndian: bigEndianChecksum,
  );
  if (computed.s0 != checksum1 || computed.s1 != checksum2) {
    throw const TianyueWalException('SQLCipher WAL 文件头校验失败');
  }
  return (
    pageSize: pageSize,
    salt1: salt1,
    salt2: salt2,
    checksum1: checksum1,
    checksum2: checksum2,
    bigEndianChecksum: bigEndianChecksum,
  );
}

({int s0, int s1}) _walChecksum(
  Uint8List data,
  int initialS0,
  int initialS1, {
  required bool bigEndian,
}) {
  final view = ByteData.sublistView(data);
  final endian = bigEndian ? Endian.big : Endian.little;
  var s0 = initialS0;
  var s1 = initialS1;
  for (var i = 0; i < data.length; i += 8) {
    final x0 = view.getUint32(i, endian);
    final x1 = view.getUint32(i + 4, endian);
    s0 = (s0 + x0 + s1) & 0xFFFFFFFF;
    s1 = (s1 + x1 + s0) & 0xFFFFFFFF;
  }
  return (s0: s0, s1: s1);
}
