import 'dart:io';

import 'package:path/path.dart' as p;

import 'backup_archive_io.dart';
import 'cloud_backup_incremental_format.dart';
import 'cloud_backup_incremental_io.dart';
import 'cloud_backup_incremental_models.dart';
import 'cloud_backup_incremental_packs.dart';
import 'cloud_backup_incremental_prune.dart';
import 'cloud_backup_incremental_scan.dart';
import 'cloud_backup_models.dart';

/// 准备并上传一次提交。自动备份先在本机量好全部归档的大小，手动备份仅在
/// 磁盘上保留当前正在上传的包。包上传成功后由调用方更新续传日志。
class IncrementalUpload {
  IncrementalUpload({
    required this.io,
    required this.scan,
    required this.chain,
    required this.password,
    required this.clock,
    required this.randomId,
  });

  final IncrementalRemoteIO io;
  final IncrementalLocalScan scan;
  final String chain;
  final String? password;
  final DateTime Function() clock;
  final String Function() randomId;

  /// ISO-8601 UTC 最长表示（含微秒，27 字符），用于上传前估算索引大小上限。
  static final DateTime _maxIsoTimestamp = DateTime.utc(
    2026,
    1,
    1,
    0,
    0,
    0,
    1,
    1,
  );

  Future<IncrementalUploadResult> run({
    required Map<String, String> known,
    required Map<String, DateTime> pendingTimes,
    required List<IncrementalPackItem> items,
    required int? limit,
    required Future<void> Function(String, List<String>) recordPack,
    CloudIncrementalPhaseCallback? onPhase,
    CloudBackupProgress? onProgress,
  }) async {
    final snapFile = _file('snapshot.tmp');
    await BackupArchiveIO.encodeEntries(
      [(incrementalSnapshotEntryName, scan.payloadFile.path)],
      outputZipPath: snapFile.path,
      password: password,
    );
    final snapshotSize = await snapFile.length();
    final indexFile = _file('index.tmp');
    final packs = [
      for (final (number, group) in groupIncrementalPackItems(items).indexed)
        (file: _file('pack_$number.tmp'), items: group),
    ];
    final locations = {...known};
    final uncommittedTimes = <String, DateTime>{...pendingTimes};
    final budgetLocations = {
      ...known,
      for (final (number, pack) in packs.indexed)
        for (final item in pack.items)
          item.sha256: incrementalPackName(
            _maxIsoTimestamp,
            chain,
            number.toRadixString(16).padLeft(16, '0'),
          ),
    };

    Future<IncrementalIndex> writeIndex(
      DateTime createdAt,
      Map<String, String> packLocations,
    ) async {
      final index = IncrementalIndex(
        chain: chain,
        createdAt: createdAt,
        encrypted: password != null,
        payloadSha256: scan.payloadSha256,
        snapshotSize: snapshotSize,
        media: scan.media,
        packs: {
          for (final ref in scan.media.values)
            ref.sha256: packLocations[ref.sha256]!,
        },
      );
      final json = _file(incrementalIndexEntryName);
      await json.writeAsString(index.encode(), flush: true);
      await BackupArchiveIO.encodeEntries(
        [(incrementalIndexEntryName, json.path)],
        outputZipPath: indexFile.path,
        password: password,
      );
      return index;
    }

    // 索引用 STORE 且新版包名定长，按最长 UTC 时间戳提前量出索引大小上限。
    await writeIndex(_maxIsoTimestamp, budgetLocations);
    final indexSize = await indexFile.length();
    var total = snapshotSize + indexSize;
    final mediaBytes = items.fold<int>(0, (sum, item) => sum + item.size);
    if (limit != null) {
      // STORE 包比其中的媒体更大。明显超限时可以省去打包开销。
      if (total + mediaBytes > limit) {
        return IncrementalUploadResult.needsManual(total + mediaBytes);
      }
      for (final pack in packs) {
        await writeIncrementalPack(
          pack.items,
          outputPath: pack.file.path,
          password: password,
        );
        total += await pack.file.length();
      }
      if (total > limit) return IncrementalUploadResult.needsManual(total);
    } else {
      total += mediaBytes;
    }

    onPhase?.call(CloudIncrementalPhase.uploading);
    var uploaded = 0;
    Future<(CloudBackupEntry, DateTime)> upload(
      File file,
      String Function(int attempt, DateTime now) nameForAttempt,
    ) async {
      late DateTime startedAt;
      final entry = await withCloudRetry((attempt) async {
        startedAt = clock();
        final name = nameForAttempt(attempt, startedAt);
        final entry = await io.remote.upload(
          file: file,
          fileName: name,
          onProgress: (bytes, _) => onProgress?.call(uploaded + bytes, total),
        );
        if (entry.fileName != name) {
          throw FormatException('网盘更改了增量备份文件名：$name');
        }
        return entry;
      }, sleep: io.sleep);
      uploaded += await file.length();
      onProgress?.call(uploaded, total);
      return (entry, startedAt);
    }

    void ensureFresh(DateTime now, Iterable<String> names) {
      for (final name in names) {
        final writtenAt = uncommittedTimes[name];
        if (writtenAt != null &&
            now.difference(writtenAt) >= incrementalPruneGrace) {
          throw CloudBackupException(CloudBackupFailure.notFound, name);
        }
      }
    }

    for (final pack in packs) {
      if (limit == null) {
        await writeIncrementalPack(
          pack.items,
          outputPath: pack.file.path,
          password: password,
        );
      }
      final (entry, startedAt) = await upload(
        pack.file,
        (_, now) => incrementalPackName(now, chain, randomId()),
      );
      await pack.file.delete();
      final name = entry.fileName;
      final hashes = [for (final item in pack.items) item.sha256];
      await recordPack(name, hashes);
      uncommittedTimes[name] = startedAt;
      for (final hash in hashes) {
        locations[hash] = name;
      }
    }

    final referencedPacks = {
      for (final ref in scan.media.values) locations[ref.sha256]!,
    };
    late String stem;
    final (snapEntry, snapStartedAt) = await upload(snapFile, (_, now) {
      ensureFresh(now, referencedPacks);
      stem = incrementalSnapshotStem(now, chain, randomId());
      return '$stem$snapshotExtension';
    });
    uncommittedTimes[snapEntry.fileName] = snapStartedAt;

    final index = await writeIndex(snapStartedAt, locations);
    final (indexEntry, _) = await upload(indexFile, (_, now) {
      ensureFresh(now, [...index.packNames, snapEntry.fileName]);
      return '$stem$indexExtension';
    });
    return IncrementalUploadResult.committed(
      uploaded,
      indexEntry.fileName,
      index,
    );
  }

  File _file(String name) => File(p.join(io.scratch.path, name));
}

class IncrementalUploadResult {
  const IncrementalUploadResult.needsManual(this.bytes)
    : indexName = null,
      index = null;
  const IncrementalUploadResult.committed(
    this.bytes,
    this.indexName,
    this.index,
  );

  final int bytes;
  final String? indexName;
  final IncrementalIndex? index;
}
