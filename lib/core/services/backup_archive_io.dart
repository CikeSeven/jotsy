import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive_io.dart';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import 'backup_zip_reader.dart';
import 'backup_zip_writer.dart';
import 'diary_media_storage_service.dart';
import 'isolate_progress_runner.dart';

/// 文件归档 IO：后台编码/流式解压，及导出时复制托管目录。
/// 不修改当前数据库或设置，不把整个 ZIP 的字节跨 isolate 传递。
class BackupArchiveIO {
  const BackupArchiveIO._();

  /// JSON 编码、UTF-8 和文件写入同处 worker；转换器直接分块写文件，避免在
  /// UI 同步构造整份 JSON 字符串后再多留一份 UTF-8 字节。载荷是已经取得的
  /// 一致事务快照，不把数据库或设置服务发送到 isolate。
  static Future<void> writeJson(String path, Map<String, Object?> payload) =>
      Isolate.run<void>(() {
        final output = File(path).openSync(mode: FileMode.write);
        final encoder = const JsonEncoder.withIndent(
          '  ',
        ).fuse(utf8.encoder).startChunkedConversion(_JsonFileSink(output));
        try {
          encoder.add(payload);
          encoder.close();
          output.flushSync();
        } finally {
          output.closeSync();
        }
      }, debugName: 'backup.json');

  /// 用同一份紧凑 JSON 字节计算哈希并写入 gzip。
  static Future<String> writeJsonGzipAndHash(
    String path,
    Map<String, Object?> payload,
  ) => Isolate.run<String>(() {
    Digest? digest;
    final hash = sha256.startChunkedConversion(
      ChunkedConversionSink<Digest>.withCallback((values) {
        digest = values.single;
      }),
    );
    final file = File(path).openSync(mode: FileMode.write);
    try {
      final compressed = gzip.encoder.startChunkedConversion(
        _JsonFileSink(file),
      );
      final encoder = const JsonEncoder()
          .fuse(utf8.encoder)
          .startChunkedConversion(_JsonHashingSink(compressed, hash));
      encoder.add(payload);
      encoder.close();
      file.flushSync();
      return digest!.toString();
    } finally {
      file.closeSync();
    }
  }, debugName: 'backup.snapshot');

  static Future<void> encodeDirectory(
    Directory root, {
    required String outputZipPath,
    String? password,
  }) => Isolate.run<void>(
    () => _encodeSync(
      root.path,
      outputZipPath: outputZipPath,
      password: password,
    ),
  );

  /// 把 [entries]（条目名, 本地文件路径）写成一个 ZIP，条目一律 STORE：
  /// 增量备份的媒体包与快照里放的都是已压缩的内容（照片、视频、gzip），
  /// 再 Deflate 只费时间。有 [password] 时为 WinZip AES，与完整备份同一套。
  static Future<void> encodeEntries(
    List<(String, String)> entries, {
    required String outputZipPath,
    String? password,
  }) => Isolate.run<void>(
    () => _encodeEntriesSync(
      entries,
      outputZipPath: outputZipPath,
      password: password,
    ),
  );

  static void _encodeEntriesSync(
    List<(String, String)> entries, {
    required String outputZipPath,
    String? password,
  }) {
    if (password != null) {
      BackupZipWriter.writeEncryptedEntries(entries, outputZipPath, password);
      return;
    }
    final output = OutputFileStream(outputZipPath);
    final encoder = ZipEncoder()..startEncode(output);
    try {
      for (final (name, path) in entries) {
        final input = InputFileStream(path);
        try {
          final entry = ArchiveFile.stream(name, input)
            ..lastModTime =
                File(path).lastModifiedSync().millisecondsSinceEpoch ~/ 1000
            ..compression = CompressionType.none;
          encoder.add(entry, autoClose: false);
        } finally {
          input.closeSync();
        }
      }
      encoder.endEncode();
    } catch (_) {
      output.closeSync();
      File(outputZipPath).deleteSync();
      rethrow;
    } finally {
      output.closeSync();
    }
  }

  static Future<void> extract(
    String zipPath,
    Directory directory, {
    String? password,
    Set<String>? only,
    bool keepModifiedTimes = false,
    void Function(int doneBytes, int totalBytes)? onProgress,
  }) => runIsolateWithProgress<_ExtractArgs, (int, int), void>(
    args: (
      zipPath: zipPath,
      directoryPath: directory.path,
      password: password,
      only: only,
      keepModifiedTimes: keepModifiedTimes,
      trackProgress: onProgress != null,
    ),
    compute: _extractInIsolate,
    onProgress: onProgress == null
        ? null
        : (progress) => onProgress(progress.$1, progress.$2),
    debugName: 'backup.extract',
  );

  static void _extractInIsolate(
    _ExtractArgs args,
    void Function((int, int) progress) report,
  ) {
    BackupZipReader.extract(
      args.zipPath,
      args.directoryPath,
      password: args.password,
      only: args.only,
      keepModifiedTimes: args.keepModifiedTimes,
      onProgress: args.trackProgress
          ? (done, total) => report((done, total))
          : null,
    );
  }

  static Future<bool> isPasswordProtected(String zipPath) =>
      Isolate.run<bool>(() => BackupZipReader.isPasswordProtected(zipPath));

  /// 在后台 isolate 中流式校验整份 ZIP（AES HMAC / CRC32 / 路径安全），
  /// 不写临时媒体文件，返回已通过校验的全部条目相对路径集合。
  static Future<Set<String>> verifyZipEntries(
    String zipPath, {
    String? password,
  }) => Isolate.run<Set<String>>(
    () => BackupZipReader.verifyAndListEntries(zipPath, password: password),
    debugName: 'backup.verifyZip',
  );

  /// 按托管媒体键（如 `diary_images/media_x/a.jpg`）把文件复制到 [target] 下的
  /// 同一相对位置，日记包因此只携带被引用的媒体。键已由 `diaryMediaKeyOf`
  /// 排除 `..`；文件已不存在或不是普通文件（如符号链接）时跳过，正文里残留
  /// 的失效引用不应阻断导出。
  static Future<void> copyMediaFiles(
    Directory documents,
    Directory target,
    Iterable<String> mediaKeys,
  ) async {
    for (final key in mediaKeys) {
      final segments = key.split('/');
      final source = p.joinAll([documents.path, ...segments]);
      final type = await FileSystemEntity.type(source, followLinks: false);
      if (type != FileSystemEntityType.file) continue;
      final destination = File(p.joinAll([target.path, ...segments]));
      await destination.parent.create(recursive: true);
      await File(source).copy(destination.path);
    }
  }

  static Future<void> copyDirectory(Directory source, Directory target) async {
    if (!await target.exists()) {
      await target.create(recursive: true);
    }

    await for (final entity in source.list(
      recursive: false,
      followLinks: false,
    )) {
      final targetPath = p.join(target.path, p.basename(entity.path));
      if (entity is Directory) {
        await copyDirectory(entity, Directory(targetPath));
        continue;
      }
      if (entity is File) {
        await File(entity.path).copy(targetPath);
      }
    }
  }

  static void _encodeSync(
    String rootPath, {
    required String outputZipPath,
    String? password,
  }) {
    if (password != null) {
      BackupZipWriter.writeEncryptedDirectory(
        rootPath,
        outputZipPath,
        password,
      );
      return;
    }
    final normalizedRootPath = p.normalize(rootPath);
    final output = OutputFileStream(outputZipPath);
    final encoder = ZipEncoder()..startEncode(output);
    try {
      for (final entity in Directory(
        rootPath,
      ).listSync(recursive: true, followLinks: false)) {
        if (entity is! File) continue;
        final relativePath = p
            .relative(p.normalize(entity.path), from: normalizedRootPath)
            .replaceAll('\\', '/');
        final input = InputFileStream(entity.path);
        try {
          // 4.x 的 ArchiveFile.stream 从流的剩余长度取大小，不再另传长度。
          final entry = ArchiveFile.stream(relativePath, input)
            ..lastModTime =
                entity.lastModifiedSync().millisecondsSinceEpoch ~/ 1000;
          // 视频、附件以及常见已压缩图片/录音/背景走 STORE 保持纯文件流，避免
          // Deflate 把整张照片或整段音频读进内存缓冲再徒劳压缩；JSON 与未压缩
          // 资源仍走 Deflate。加密包走独立的流式 AES 编码。
          if (_shouldStoreEntry(relativePath)) {
            entry.compression = CompressionType.none;
          }
          // 流由这里关闭。add 的默认 autoClose 会先关掉同一句柄。
          encoder.add(entry, autoClose: false);
        } finally {
          input.closeSync();
        }
      }
      encoder.endEncode();
    } catch (_) {
      output.closeSync();
      File(outputZipPath).deleteSync();
      rethrow;
    } finally {
      output.closeSync();
    }
  }

  static const Set<String> _precompressedExtensions = <String>{
    '.jpg',
    '.jpeg',
    '.png',
    '.webp',
    '.gif',
    '.heic',
    '.heif',
    '.avif',
    '.mp4',
    '.mov',
    '.m4v',
    '.mkv',
    '.webm',
    '.m4a',
    '.mp3',
    '.aac',
    '.ogg',
    '.opus',
    '.flac',
    '.pdf',
    '.zip',
    '.gz',
    '.7z',
    '.rar',
  };

  static bool _shouldStoreEntry(String relativePath) {
    if (relativePath.startsWith(
          '${DiaryMediaStorageService.videosDirectoryName}/',
        ) ||
        relativePath.startsWith(
          '${DiaryMediaStorageService.attachmentsDirectoryName}/',
        )) {
      return true;
    }
    return _precompressedExtensions.contains(
      p.extension(relativePath).toLowerCase(),
    );
  }
}

/// 同步写发生在 worker：每块写完再接下一块，避免 IOSink 在同步 JSON 转换
/// 期间把整份 UTF-8 输出排入内存队列。文件生命周期由 writeJson 的 finally 管。
class _JsonFileSink implements Sink<List<int>> {
  _JsonFileSink(this.file);
  final RandomAccessFile file;

  @override
  void add(List<int> bytes) => file.writeFromSync(bytes);

  @override
  void close() {}
}

class _JsonHashingSink implements Sink<List<int>> {
  _JsonHashingSink(this.output, this.hash);

  final Sink<List<int>> output;
  final Sink<List<int>> hash;

  @override
  void add(List<int> bytes) {
    hash.add(bytes);
    output.add(bytes);
  }

  @override
  void close() {
    output.close();
    hash.close();
  }
}

typedef _ExtractArgs = ({
  String zipPath,
  String directoryPath,
  String? password,
  Set<String>? only,
  bool keepModifiedTimes,
  bool trackProgress,
});
