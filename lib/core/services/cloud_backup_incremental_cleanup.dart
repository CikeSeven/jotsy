import 'package:flutter/foundation.dart' show debugPrint;

import 'cloud_backup_incremental_format.dart';
import 'cloud_backup_incremental_io.dart';
import 'cloud_backup_incremental_prune.dart';
import 'cloud_backup_incremental_state.dart';

/// 按保留份数清理增量备份（规划见 [planIncrementalPrune]）并同步本机的索引
/// 缓存。清理只是省空间：任何失败都只记日志，下次备份再试，不影响这次
/// 备份或删除的结果。只读本机记住的那条链（[chain]）的索引：别的链不知道
/// 密码，规划时整条链不动。
Future<void> pruneIncrementalQuietly({
  required CloudBackupLocalState state,
  required DateTime Function() clock,
  required CloudSleep sleep,
  required IncrementalRemoteIO io,
  required int keep,
  required String? chain,
  required String? password,
  String? protectStem,
}) async {
  try {
    // 以刷新引用清单前的时间为准。扫描索引期间才到期的待提交包留到下轮，
    // 给另一台设备在宽限期内完成续传的机会。
    final now = clock();
    final listing = IncrementalRemoteListing.of(await io.listFiles());
    // 刚确认或刚提交的索引尚未出现在远端清单里（网盘列表最终一致）时跳过本轮
    // 清理：否则清理规划看不到它的媒体包引用，可能删掉它复用的旧包。
    if (protectStem != null &&
        !listing.snapshots.any((snapshot) => snapshot.stem == protectStem)) {
      return;
    }
    final readable = <String, IncrementalIndex>{};
    for (final snapshot in retainedIncrementalSnapshots(
      listing,
      keep,
      protectStem: protectStem,
    )) {
      if (snapshot.chain != chain) continue;
      try {
        readable[snapshot.stem] = await io.readIndex(
          snapshot.index,
          password: password,
        );
      } on Object catch (error) {
        debugPrint('cloud backup prune skips ${snapshot.stem}: $error');
      }
    }
    final plan = planIncrementalPrune(
      listing: listing,
      keep: keep,
      retainedIndexes: readable,
      now: now,
      protectStem: protectStem,
    );
    final deleted = <String>{};
    for (final entry in plan.deletions) {
      await withCloudRetry((_) => io.remote.delete(entry), sleep: sleep);
      deleted.add(entry.fileName);
      if (IncrementalFileName.parse(entry.fileName)?.kind ==
          IncrementalFileKind.indexFile) {
        await invalidateIncrementalIndex(state, io.targetId, entry.fileName);
      }
    }
    await state.retainIndexes(io.targetId, {
      for (final snapshot in listing.snapshots)
        if (!deleted.contains(snapshot.index.fileName)) snapshot.index.fileName,
    });
  } on Object catch (error, stack) {
    debugPrint('cloud backup prune failed: $error\n$stack');
  }
}

Future<void> invalidateIncrementalIndex(
  CloudBackupLocalState state,
  String targetId,
  String indexName,
) async {
  final current = await state.read(targetId);
  final next = current.indexDeleted(indexName);
  if (!identical(current, next)) await state.write(targetId, next);
}
