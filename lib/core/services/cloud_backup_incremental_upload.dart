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

  Future<IncrementalUploadResult> run({
    required Map<String, String> known,
    required Map<String, DateTime> pendingTimes,
    required List<IncrementalPackItem> items,
    required int? limit,
    required Future<void> Function(String, List<String>) recordPack,
    CloudIncrementalPhaseCallback? onPhase,
    CloudBackupProgress? onProgress,
  }) async {
    final createdAt = clock();
    final stem = incrementalSnapshotStem(createdAt, chain, randomId());
    final snapFile = _file('$stem$snapshotExtension');
    await BackupArchiveIO.encodeEntries(
      [(incrementalSnapshotEntryName, scan.payloadFile.path)],
      outputZipPath: snapFile.path,
      password: password,
    );
    final snapshotSize = await snapFile.length();
    final indexFile = _file('$stem$indexExtension');
    final packs = [
      for (final (number, group) in groupIncrementalPackItems(items).indexed)
        (
          name: incrementalPackName(createdAt, chain, randomId()),
          file: _file('pack_$number.tmp'),
          items: group,
        ),
    ];
    final locations = {...known};
    for (final pack in packs) {
      for (final item in pack.items) {
        locations[item.sha256] = pack.name;
      }
    }

    Future<IncrementalIndex> writeIndex() async {
      final index = IncrementalIndex(
        chain: chain,
        createdAt: createdAt,
        encrypted: password != null,
        payloadSha256: scan.payloadSha256,
        snapshotSize: snapshotSize,
        media: scan.media,
        packs: {
          for (final ref in scan.media.values)
            ref.sha256: locations[ref.sha256]!,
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

    var index = await writeIndex();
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
    Future<String> upload(
      File file,
      String Function(int) nameForAttempt,
    ) async {
      final entry = await withCloudRetry((attempt) async {
        final name = nameForAttempt(attempt);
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
      return entry.fileName;
    }

    var indexChanged = false;
    for (final pack in packs) {
      if (limit == null) {
        await writeIncrementalPack(
          pack.items,
          outputPath: pack.file.path,
          password: password,
        );
      }
      final name = await upload(
        pack.file,
        (attempt) => attempt == 0
            ? pack.name
            : incrementalPackName(clock(), chain, randomId()),
      );
      await pack.file.delete();
      final hashes = [for (final item in pack.items) item.sha256];
      await recordPack(name, hashes);
      if (name != pack.name) {
        indexChanged = true;
        for (final hash in hashes) {
          locations[hash] = name;
        }
      }
    }
    if (indexChanged) {
      // 重试文件名的长度固定，索引用 STORE 保存，重写后上传预算不变。
      index = await writeIndex();
    }
    await upload(snapFile, (_) => '$stem$snapshotExtension');
    final indexName = await upload(indexFile, (_) {
      final now = clock();
      for (final name in index.packNames) {
        final writtenAt = pendingTimes[name];
        if (writtenAt != null &&
            now.difference(writtenAt) >= incrementalPruneGrace) {
          throw CloudBackupException(CloudBackupFailure.notFound, name);
        }
      }
      return '$stem$indexExtension';
    });
    return IncrementalUploadResult.committed(uploaded, indexName, index);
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
