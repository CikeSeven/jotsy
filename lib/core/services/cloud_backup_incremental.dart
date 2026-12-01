import 'dart:io';
import 'dart:math';

import '../database/app_database.dart';
import 'cloud_backup_incremental_cleanup.dart';
import 'cloud_backup_incremental_format.dart';
import 'cloud_backup_incremental_models.dart';
import 'cloud_backup_incremental_io.dart';
import 'cloud_backup_incremental_packs.dart';
import 'cloud_backup_incremental_prune.dart';
import 'cloud_backup_incremental_scan.dart';
import 'cloud_backup_incremental_state.dart';
import 'cloud_backup_incremental_upload.dart';
import 'cloud_backup_models.dart';
import 'cloud_backup_options.dart';
import 'cloud_backup_target.dart';
import 'settings_service.dart';

export 'cloud_backup_incremental_models.dart';

/// 网盘增量备份的上传编排（docs/cloud_backup.md「增量备份」）。
///
/// 一次备份：
/// 1. 扫描本机（[IncrementalLocalScan]）：载荷与全部媒体的哈希；
/// 2. 自动备份且指纹与上次成功时相同 → 记为“没有变化”，不联网；
/// 3. 列出网盘文件；本机还没有增量链时经 [CloudIncrementalChainResolver]
///    让用户接上已有的链或开始新链（自动备份从不走到这一步）；
/// 4. 读这条链最新的索引（本机缓存优先），指纹相同且文件齐全 → “没有变化”；
/// 5. 网盘已有的内容 = 最新索引里、所在包仍在的哈希 + 续传日志里、包仍在的
///    哈希；其余内容打包上传，每传完一个包写一次续传日志；
/// 6. 上传快照，再上传索引（提交）；记住链与密码、更新本机状态；
/// 7. 按保留份数清理（失败只记日志，不影响这次备份的结果）。
///
/// 职责边界：不持有 BuildContext、不决定文案；同一备份位置的并发由
/// `CloudBackupService` 的锁保证。
class CloudIncrementalBackup {
  CloudIncrementalBackup({
    required this.database,
    required this.settingsService,
    required this.state,
    required this.dataRoot,
    required this.temporary,
    required this.saveOptions,
    required this.sleep,
    required this.clock,
    this.autoUploadLimit = defaultAutoUploadLimit,
    this.verifyRemoteBeforeAutoSkip = false,
    Random? random,
  }) : _random = random ?? Random.secure();

  /// 自动备份一次最多上传的字节；超过时留给用户手动备份（没有判断网络
  /// 类型的依赖，用大小兜住移动数据）。传入 null 时不设自动上传上限
  /// （供本地磁盘增量备份复用，本地磁盘改由剩余空间阈值兜底）。
  static const int defaultAutoUploadLimit = 50 * 1024 * 1024;
  final int? autoUploadLimit;

  /// 自动备份指纹未变化时，是否仍先列出远端/目录确认最新索引、快照与全部
  /// 媒体包依然存在（本地磁盘/挂载盘可能被外部删空或换盘，应设为 true；
  /// 网盘默认为 false 以避免无变更时的额外网络请求）。
  final bool verifyRemoteBeforeAutoSkip;

  final AppDatabase database;
  final SettingsService settingsService;
  final CloudBackupLocalState state;
  final Directory dataRoot;
  final Future<Directory> Function() temporary;
  final Future<void> Function(
    String targetId,
    CloudBackupOptions Function(CloudBackupOptions) update,
  )
  saveOptions;
  final CloudSleep sleep;
  final DateTime Function() clock;
  final Random _random;

  Future<CloudIncrementalBackupResult> backup({
    required CloudBackupTarget target,
    required CloudBackupRemote remote,
    bool auto = false,
    CloudIncrementalChainResolver? resolveChain,
    CloudIncrementalPhaseCallback? onPhase,
    CloudBackupProgress? onProgress,
  }) async {
    onPhase?.call(CloudIncrementalPhase.scanning);
    final scan = await IncrementalLocalScan.capture(
      database: database,
      settingsService: settingsService,
      mediaIndex: state.mediaIndex,
      dataRoot: dataRoot,
      temporary: await temporary(),
    );
    final scratch = await scan.working.createTemp('io_');
    try {
      var local = await state.read(target.id);
      final options = target.options;
      if (auto &&
          !verifyRemoteBeforeAutoSkip &&
          local.canAutoBackup(options) &&
          local.lastFingerprint == scan.fingerprint) {
        // 记为一次成功：自动备份按间隔计算，没变化也算“已是最新”，不必在
        // 每次切到后台时重新扫描。
        await state.write(
          target.id,
          local.succeeded(
            indexName: local.lastIndexName!,
            fingerprint: scan.fingerprint,
            at: clock(),
          ),
        );
        return const CloudIncrementalBackupResult.unchanged();
      }
      onPhase?.call(CloudIncrementalPhase.checking);
      final io = IncrementalRemoteIO(
        remote: remote,
        state: state,
        targetId: target.id,
        scratch: scratch,
        sleep: sleep,
      );
      final files = await io.listFiles();
      final listing = IncrementalRemoteListing.of(files);

      final String chain;
      final String password;
      if (options.hasChain) {
        chain = options.chain!;
        password = options.password!;
      } else {
        if (resolveChain == null) {
          throw StateError('incremental backup needs a chain');
        }
        final choice = await resolveChain(_chainContext(listing, io));
        if (choice == null) {
          return const CloudIncrementalBackupResult.cancelled();
        }
        chain = choice.chain;
        password = choice.password;
        local = local.forgetChain();
        // 选定就记住，而不是等提交成功：第一次上传可能很大，中途断网后下次
        // 备份要接着同一条链，续传日志里已上传的包才能沿用（换一条新链就
        // 得全部重传）。
        await _remember(target, chain, password);
      }
      final zipPassword = password.isEmpty ? null : password;

      final latest = listing.latestOf(chain);
      IncrementalIndex? latestIndex;
      if (latest != null) {
        try {
          latestIndex = await io.readIndex(
            latest.index,
            password: zipPassword,
            bypassCache: verifyRemoteBeforeAutoSkip,
          );
        } on FormatException {
          if (!verifyRemoteBeforeAutoSkip) rethrow;
          // 本地目录中的最新索引文件已损坏或被截断，视为缺失并重建完整恢复点。
          latestIndex = null;
        }
      }
      Future<void> prune({String? protectStem}) async {
        onPhase?.call(CloudIncrementalPhase.pruning);
        await pruneIncrementalQuietly(
          state: state,
          clock: clock,
          sleep: sleep,
          io: io,
          keep: options.keepSnapshots,
          chain: chain,
          password: zipPassword,
          protectStem: protectStem,
        );
      }

      final retainedStems = {
        for (final item in retainedIncrementalSnapshots(
          listing,
          options.keepSnapshots,
        ))
          item.stem,
      };
      final snapshot = latest?.snapshot;
      if (latestIndex != null &&
          snapshot != null &&
          retainedStems.contains(latest!.stem) &&
          (snapshot.size == null ||
              snapshot.size == latestIndex.snapshotSize) &&
          latestIndex.fingerprint == scan.fingerprint &&
          latestIndex.packNames.every((name) {
            final pack = listing.packs[name];
            return pack != null &&
                (!latest.usesCurrentFormat || pack.name.hasUtcTime);
          })) {
        await _remember(target, chain, password);
        await state.write(
          target.id,
          local.succeeded(
            indexName: latest.index.fileName,
            fingerprint: scan.fingerprint,
            at: clock(),
          ),
        );
        if (!auto) await prune(protectStem: latest.stem);
        return const CloudIncrementalBackupResult.unchanged();
      }

      // 网盘上已经有的内容：哈希 → 所在的包。
      // 只复用新版命名空间的包：旧客户端看不到新版索引，若新提交依赖旧格式包，
      // 旧客户端删掉最后一份引用它的旧快照后会把旧包当垃圾清理。
      final known = <String, String>{};
      void rememberKnownPacks(IncrementalIndex index) {
        for (final MapEntry(key: hash, value: pack) in index.packs.entries) {
          final remotePack = listing.packs[pack];
          if (remotePack != null &&
              remotePack.name.hasUtcTime &&
              !known.containsKey(hash)) {
            known[hash] = pack;
          }
        }
      }

      // 只复用仍处于保留窗口内的快照所引用的包：已跌出保留窗口的快照及其
      // 超过宽限期的包随时可能被另一台设备的清理回收。
      if (latestIndex != null && retainedStems.contains(latest!.stem)) {
        rememberKnownPacks(latestIndex);
      }
      if (latest != null && !latest.usesCurrentFormat) {
        // 逐台升级期间若旧客户端刚提交了更新的旧快照，继续复用同链最近一份
        // 保留的新版快照里的新格式包，避免交替备份时重复上传媒体。
        for (final candidate in listing.snapshots) {
          if (candidate.chain != chain ||
              !candidate.usesCurrentFormat ||
              !retainedStems.contains(candidate.stem)) {
            continue;
          }
          try {
            rememberKnownPacks(
              await io.readIndex(candidate.index, password: zipPassword),
            );
          } on Object {
            // 读不出时忽略，缺少的内容直接按本机文件重新打包上传。
          }
          break;
        }
      }
      final pendingTimes = <String, DateTime>{};
      final now = clock();
      for (final MapEntry(key: pack, value: hashes)
          in local.pendingPacks.entries) {
        final remotePack = listing.packs[pack];
        final writtenAt = remotePack?.writtenAt;
        if (remotePack == null ||
            !remotePack.name.hasUtcTime ||
            remotePack.name.chain != chain ||
            writtenAt == null ||
            now.difference(writtenAt) >= incrementalPruneGrace) {
          continue;
        }
        for (final hash in hashes) {
          if (!known.containsKey(hash)) {
            known[hash] = pack;
            pendingTimes[pack] = writtenAt;
          }
        }
      }

      final result =
          await IncrementalUpload(
            io: io,
            scan: scan,
            chain: chain,
            password: zipPassword,
            clock: clock,
            randomId: () => _randomHex(8),
          ).run(
            known: known,
            pendingTimes: pendingTimes,
            items: _missingItems(scan, known),
            limit: auto ? autoUploadLimit : null,
            recordPack: (name, hashes) async {
              local = local.withPendingPack(name, hashes);
              await state.write(target.id, local);
            },
            onPhase: onPhase,
            onProgress: onProgress,
          );
      final indexName = result.indexName;
      if (indexName == null) {
        return CloudIncrementalBackupResult.needsManual(result.bytes);
      }
      await state.cacheIndex(
        target.id,
        indexName,
        result.index!,
        password: zipPassword,
      );
      await _remember(target, chain, password);
      await state.write(
        target.id,
        local.succeeded(
          indexName: indexName,
          fingerprint: scan.fingerprint,
          at: clock(),
        ),
      );

      final committedStem = IncrementalFileName.parse(indexName)?.stem;
      await prune(protectStem: committedStem);
      return CloudIncrementalBackupResult.uploaded(result.bytes);
    } finally {
      await scan.dispose();
    }
  }

  /// 删除一份增量备份：先删索引（撤回提交）再删快照，然后清理不再被引用的
  /// 媒体包。
  Future<void> deleteSnapshot({
    required CloudBackupTarget target,
    required CloudBackupRemote remote,
    required IncrementalSnapshotRef snapshot,
  }) async {
    final scratch = await (await temporary()).createTemp('cloud_inc_del_');
    try {
      final io = IncrementalRemoteIO(
        remote: remote,
        state: state,
        targetId: target.id,
        scratch: scratch,
        sleep: sleep,
      );
      await withCloudRetry((_) => remote.delete(snapshot.index), sleep: sleep);
      await invalidateIncrementalIndex(
        state,
        target.id,
        snapshot.index.fileName,
      );
      final snap = snapshot.snapshot;
      if (snap != null) {
        await withCloudRetry((_) => remote.delete(snap), sleep: sleep);
      }
      final options = target.options;
      await pruneIncrementalQuietly(
        state: state,
        clock: clock,
        sleep: sleep,
        io: io,
        keep: options.keepSnapshots,
        chain: options.hasChain ? options.chain : null,
        password: options.zipPassword,
      );
    } finally {
      await scratch.delete(recursive: true);
    }
  }

  CloudIncrementalChainContext _chainContext(
    IncrementalRemoteListing listing,
    IncrementalRemoteIO io,
  ) {
    final latest = listing.snapshots.isEmpty ? null : listing.snapshots.first;
    return CloudIncrementalChainContext(
      existingChain: latest?.chain,
      isExistingEncrypted: latest == null
          ? () async => false
          : () => io.isEncrypted(latest.index),
      verify: latest == null
          ? (_) async => false
          : (password) => io.verifyPassword(
              latest.index,
              password.isEmpty ? null : password,
            ),
      newChainId: () => _randomHex(4),
    );
  }

  /// 每个哈希挑一个本机文件（按媒体键排序取第一个），组成要上传的内容。
  List<IncrementalPackItem> _missingItems(
    IncrementalLocalScan scan,
    Map<String, String> known,
  ) {
    final keys = scan.media.keys.toList()..sort();
    final picked = <String>{};
    return [
      for (final key in keys)
        if (!known.containsKey(scan.media[key]!.sha256) &&
            picked.add(scan.media[key]!.sha256))
          IncrementalPackItem(
            sha256: scan.media[key]!.sha256,
            path: scan.files[key]!.path,
            size: scan.media[key]!.size,
            modifiedAt: scan.files[key]!.modifiedAt,
          ),
    ];
  }

  Future<void> _remember(
    CloudBackupTarget target,
    String chain,
    String password,
  ) async {
    final options = target.options;
    if (options.chain == chain && options.password == password) return;
    await saveOptions(
      target.id,
      (current) => current.withChain(chain, password),
    );
  }

  String _randomHex(int bytes) => List<String>.generate(
    bytes,
    (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
}
