import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive_io.dart' hide ZLibDecoder;
import 'package:path/path.dart' as p;

import 'backup_zip_encryption.dart';

/// 只读取 ZIP 目录索引；正文按固定块解密/解压/写盘，逐条校验 CRC 与长度。
/// 完全校验结束后调用方才可换入媒体；损坏的 ZIP 不触碰原数据库或文件。
class BackupZipReader {
  const BackupZipReader._();

  /// [only] 非空时仍校验全部条目的路径与类型，但只写出其中列出的条目：导入
  /// 预检只需读载荷判断类型与冲突，不必为此解压整包视频。
  ///
  /// [keepModifiedTimes] 为 true 时把条目记录的修改时间写回解压出的文件：
  /// 其他应用导出的 Markdown 常只有文件时间可作日记日期。
  static void extract(
    String zipPath,
    String directoryPath, {
    String? password,
    Set<String>? only,
    void Function(int)? onChunkRead,
    void Function(int doneBytes, int totalBytes)? onProgress,
    bool keepModifiedTimes = false,
  }) {
    final input = InputFileStream(zipPath);
    try {
      final directory = ZipDirectory()..read(input, password: password);
      if (directory.fileHeaders.length !=
              directory.totalCentralDirectoryEntries ||
          directory.numberOfThisDisk != 0 ||
          directory.diskWithTheStartOfTheCentralDirectory != 0) {
        throw const FormatException('Incomplete or split backup ZIP directory');
      }
      final totalBytes = onProgress == null
          ? 0
          : _plannedBytes(directory, only);
      var writtenBytes = 0;
      var lastReportedBytes = 0;
      var lastReportMs = 0;
      final watch = onProgress != null && totalBytes > 0
          ? (Stopwatch()..start())
          : null;
      if (watch != null) {
        onProgress!(0, totalBytes);
      }
      void reportChunk(int chunkLength) {
        if (watch == null || chunkLength <= 0) return;
        writtenBytes += chunkLength;
        final clamped = writtenBytes > totalBytes ? totalBytes : writtenBytes;
        final elapsedMs = watch.elapsedMilliseconds;
        // 大压缩包（数 GB）按字节量与时间双阈值节流，既流畅又不给 isolate 端口施压。
        if (clamped - lastReportedBytes >= _progressByteStep ||
            elapsedMs - lastReportMs >= _progressIntervalMs) {
          lastReportedBytes = clamped;
          lastReportMs = elapsedMs;
          onProgress!(clamped, totalBytes);
        }
      }

      final paths = <String>{};
      for (final header in directory.fileHeaders) {
        final name = _safeName(header.filename);
        final mode = header.externalFileAttributes >> 16;
        if (header.versionMadeBy >> 8 == 3 && mode & 0xf000 == 0xa000) {
          throw const FormatException('Backup ZIP contains symbolic links');
        }
        if (name.endsWith('/') || (mode & 0xf000 == 0x4000)) continue;
        final normalized = p.posix.normalize(name);
        if (!paths.add(normalized)) {
          throw const FormatException('Duplicate ZIP entry');
        }
        final outputPath = p.joinAll([
          directoryPath,
          ...p.posix.split(normalized),
        ]);
        if (!p.isWithin(directoryPath, outputPath)) {
          throw const FormatException('ZIP entry escapes the backup directory');
        }
        if (only != null && !only.contains(normalized)) continue;
        final file = File(outputPath);
        if (file.existsSync()) {
          throw const FormatException('Duplicate ZIP file path');
        }
        file.parent.createSync(recursive: true);
        _extractEntry(
          input,
          header,
          file,
          password,
          onChunkRead,
          watch == null ? null : reportChunk,
        );
        if (keepModifiedTimes) _restoreModifiedTime(header, file);
      }
      if (watch != null && lastReportedBytes < totalBytes) {
        onProgress!(totalBytes, totalBytes);
      }
    } finally {
      input.closeSync();
    }
  }

  static const int _progressByteStep = 1024 * 1024;
  static const int _progressIntervalMs = 80;

  static int _plannedBytes(ZipDirectory directory, Set<String>? only) {
    var total = 0;
    for (final header in directory.fileHeaders) {
      final raw = header.filename.replaceAll('\\', '/');
      final mode = header.externalFileAttributes >> 16;
      if (raw.endsWith('/') || (mode & 0xf000 == 0x4000)) continue;
      if (only != null && !only.contains(p.posix.normalize(raw))) continue;
      if (header.uncompressedSize > 0) {
        total += header.uncompressedSize;
      }
    }
    return total;
  }

  /// 条目头里的 DOS 日期时间（本地墙钟，秒取偶数）；无效时保留解压时间。
  static void _restoreModifiedTime(ZipFileHeader header, File file) {
    final date = header.lastModifiedFileDate;
    final time = header.lastModifiedFileTime;
    final month = (date >> 5) & 0x0f;
    final day = date & 0x1f;
    if (month < 1 || month > 12 || day < 1) return;
    try {
      file.setLastModifiedSync(
        DateTime(
          1980 + (date >> 9),
          month,
          day,
          time >> 11,
          (time >> 5) & 0x3f,
          (time & 0x1f) * 2,
        ),
      );
    } on FileSystemException {
      // 部分文件系统不允许改时间，退回解压时间不影响导入。
    }
  }

  static String _safeName(String raw) {
    final name = raw.replaceAll('\\', '/');
    // 检查路径段，而不是整串包含 '..'，合法的 report..pdf 必须原样保留。
    if (name.isEmpty ||
        name.contains('\u0000') ||
        p.posix.isAbsolute(name) ||
        RegExp(r'^[a-zA-Z]:').hasMatch(name) ||
        name.split('/').contains('..') ||
        p.posix.normalize(name) == '.') {
      throw const FormatException('Invalid ZIP entry path');
    }
    return name;
  }

  static void _extractEntry(
    InputStream input,
    ZipFileHeader header,
    File file,
    String? password,
    void Function(int)? onChunkRead,
    void Function(int chunkLength)? onBytesWritten,
  ) {
    final payload = _payload(input, header);
    final encryption = BackupZipEncryption(
      header,
      password,
      payload.extra,
      payload.raw,
      payload.method,
    );
    // 不关闭 payload.raw：它和 [input] 共用文件句柄，关掉会把后续条目一起关掉。
    final compression = encryption.contentCompression;
    if (compression != ZipFile.zipCompressionStore &&
        compression != ZipFile.zipCompressionDeflate) {
      throw const FormatException('Unsupported backup ZIP compression');
    }
    final output = _CheckedFileSink(
      file,
      header.uncompressedSize,
      onBytesWritten: onBytesWritten,
    );
    ByteConversionSink? inflate;
    try {
      if (compression == ZipFile.zipCompressionDeflate) {
        inflate = ZLibDecoder(raw: true).startChunkedConversion(output);
      }
      for (final bytes in encryption.decode(onChunkRead: onChunkRead)) {
        if (inflate == null) {
          output.add(bytes);
        } else {
          inflate.add(bytes);
        }
      }
      inflate?.close();
      if (output.length != header.uncompressedSize ||
          (encryption.requiresCrc && output.crc != header.crc32)) {
        throw const FormatException('Invalid ZIP entry checksum or length');
      }
    } finally {
      output.close();
    }
  }

  static bool isPasswordProtected(String zipPath) {
    final input = InputFileStream(zipPath);
    try {
      final directory = ZipDirectory()..read(input);
      return directory.fileHeaders.any(
        (header) =>
            header.generalPurposeBitFlag & 1 != 0 ||
            header.compressionMethod == ZipFile.zipCompressionAexEncryption,
      );
    } finally {
      input.closeSync();
    }
  }

  /// 流式校验 ZIP 内全部条目的路径安全、解密 / HMAC、解压长度与 CRC32，
  /// 不向磁盘写出任何文件；返回通过校验的全部规范化条目路径集合。
  static Set<String> verifyAndListEntries(String zipPath, {String? password}) {
    final input = InputFileStream(zipPath);
    try {
      final directory = ZipDirectory()..read(input, password: password);
      if (directory.fileHeaders.length !=
              directory.totalCentralDirectoryEntries ||
          directory.numberOfThisDisk != 0 ||
          directory.diskWithTheStartOfTheCentralDirectory != 0) {
        throw const FormatException('Incomplete or split backup ZIP directory');
      }
      final paths = <String>{};
      for (final header in directory.fileHeaders) {
        final name = _safeName(header.filename);
        final mode = header.externalFileAttributes >> 16;
        if (header.versionMadeBy >> 8 == 3 && mode & 0xf000 == 0xa000) {
          throw const FormatException('Backup ZIP contains symbolic links');
        }
        if (name.endsWith('/') || (mode & 0xf000 == 0x4000)) continue;
        final normalized = p.posix.normalize(name);
        if (!paths.add(normalized)) {
          throw const FormatException('Duplicate ZIP entry');
        }
        _verifyEntry(input, header, password);
      }
      return paths;
    } finally {
      input.closeSync();
    }
  }

  static void _verifyEntry(
    InputStream input,
    ZipFileHeader header,
    String? password,
  ) {
    final payload = _payload(input, header);
    final encryption = BackupZipEncryption(
      header,
      password,
      payload.extra,
      payload.raw,
      payload.method,
    );
    final compression = encryption.contentCompression;
    if (compression != ZipFile.zipCompressionStore &&
        compression != ZipFile.zipCompressionDeflate) {
      throw const FormatException('Unsupported backup ZIP compression');
    }
    final sink = _NullCheckedSink(header.uncompressedSize);
    ByteConversionSink? inflate;
    if (compression == ZipFile.zipCompressionDeflate) {
      inflate = ZLibDecoder(raw: true).startChunkedConversion(sink);
    }
    for (final bytes in encryption.decode()) {
      if (inflate == null) {
        sink.add(bytes);
      } else {
        inflate.add(bytes);
      }
    }
    inflate?.close();
    if (sink.length != header.uncompressedSize ||
        (encryption.requiresCrc && sink.crc != header.crc32)) {
      throw const FormatException('Invalid ZIP entry checksum or length');
    }
  }
}

/// 本地头之后的原始数据。archive 4.x 不再公开 `ZipFile.rawContent`，
/// 而读 `file` 会把整段密文留在 ZipFile 里；这里只按中央目录的长度切一个窗口。
({InputStream raw, Uint8List extra, int method}) _payload(
  InputStream input,
  ZipFileHeader header,
) {
  input.setPosition(header.localHeaderOffset);
  if (input.length < 30 || input.readUint32() != ZipFile.zipSignature) {
    throw const FormatException('Invalid ZIP local header');
  }
  // 签名之后：版本、标志、方式、时间、日期、CRC、两个长度，再是两个长度字段。
  if (input.length < 26) {
    throw const FormatException('Invalid ZIP local header');
  }
  input.skip(4);
  final method = input.readUint16();
  input.skip(16);
  final nameLength = input.readUint16();
  final extraLength = input.readUint16();
  if (nameLength > input.length || extraLength > input.length - nameLength) {
    throw const FormatException('Invalid ZIP local header');
  }
  input.skip(nameLength);
  final extra = input.readBytes(extraLength).toUint8List();
  if (header.compressedSize > input.length) {
    throw const FormatException('Truncated ZIP entry');
  }
  return (
    raw: input.readBytes(header.compressedSize),
    extra: extra,
    method: method,
  );
}

class _CheckedFileSink implements Sink<List<int>> {
  _CheckedFileSink(File file, this.expectedLength, {this.onBytesWritten})
    : _file = file.openSync(mode: FileMode.write);

  final RandomAccessFile _file;
  final int expectedLength;
  final void Function(int chunkLength)? onBytesWritten;
  int length = 0;
  int crc = 0;
  bool _closed = false;

  @override
  void add(List<int> bytes) {
    if (length + bytes.length > expectedLength) {
      throw const FormatException('ZIP entry exceeds its declared length');
    }
    length += bytes.length;
    crc = getCrc32(bytes, crc);
    _file.writeFromSync(bytes);
    onBytesWritten?.call(bytes.length);
  }

  @override
  void close() {
    if (_closed) return;
    _closed = true;
    _file.closeSync();
  }
}

/// 仅统计长度与 CRC32、不写磁盘的校验 Sink（供完整性校验流式验证整包）。
class _NullCheckedSink implements Sink<List<int>> {
  _NullCheckedSink(this.expectedLength);

  final int expectedLength;
  int length = 0;
  int crc = 0;

  @override
  void add(List<int> bytes) {
    if (length + bytes.length > expectedLength) {
      throw const FormatException('ZIP entry exceeds its declared length');
    }
    length += bytes.length;
    crc = getCrc32(bytes, crc);
  }

  @override
  void close() {}
}
