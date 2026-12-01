import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/services/app_background_storage_service.dart';
import 'package:node_diary/core/services/backup_archive_io.dart';
import 'package:node_diary/core/services/backup_import_models.dart';
import 'package:node_diary/core/services/cloud_backup_incremental.dart';
import 'package:node_diary/core/services/cloud_backup_incremental_io.dart';
import 'package:node_diary/core/services/cloud_backup_incremental_scan.dart';
import 'package:node_diary/core/services/cloud_backup_incremental_state.dart';
import 'package:node_diary/core/services/data_archive_service.dart';
import 'package:node_diary/core/services/local_backup_dart_folder.dart';
import 'package:node_diary/core/services/local_backup_models.dart';
import 'package:node_diary/core/services/local_backup_policy.dart';
import 'package:node_diary/core/services/local_backup_service.dart';
import 'package:node_diary/core/services/local_backup_settings_service.dart';
import 'package:path/path.dart' as p;

import '../../support/backup_test_fixture.dart';

/// 本地备份端到端集成测试：完整 ZIP 与增量备份往返、AES-256 加密、流式完整性校验
/// 与篡改/缺包检出、历史快照重建独立 ZIP、双模式定时自动备份、剩余空间保护、
/// 路径安全拦截与冗余清理。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late BackupTestFixture fixture;
  late LocalBackupSettingsService targets;
  late Directory backupDir;
  late DateTime now;
  int? fakeFreeBytes;

  setUp(() async {
    fixture = await BackupTestFixture.create();
    targets = await LocalBackupSettingsService.create();
    backupDir = await Directory(
      p.join(fixture.root.path, 'local_backups'),
    ).create(recursive: true);
    now = DateTime.utc(2026, 7, 1, 9, 0, 0);
    fakeFreeBytes = 2 * 1024 * 1024 * 1024;
  });

  tearDown(() async {
    targets.dispose();
    await fixture.dispose();
  });

  LocalBackupService newService({String? pickedPath}) {
    final gateway = DartLocalBackupFolderGateway(
      directoryPicker: ({String? dialogTitle}) async =>
          pickedPath ?? backupDir.path,
      freeSpaceProvider: (_) async => fakeFreeBytes,
      executableDirectory: () => null,
    );
    return LocalBackupService(
      database: fixture.database,
      settingsService: fixture.settings,
      targets: targets,
      gateway: gateway,
      temporaryDirectory: () async => fixture.temporary,
      dataRoot: () async => fixture.documents,
      clock: () => now,
    );
  }

  Future<LocalBackupTarget> addDefaultTarget(
    LocalBackupService service, {
    LocalBackupOptions options = const LocalBackupOptions(),
  }) async {
    final picked = await service.pickAndValidateFolder();
    expect(picked, isNotNull);
    return service.addFolderTarget(picked!, options: options);
  }

  CloudIncrementalChainResolver newChain([String password = '']) =>
      (context) async => CloudIncrementalChainChoice(
        chain: context.newChainId(),
        password: password,
      );

  test('rejects selecting a backup folder inside app data root', () async {
    final nested = await Directory(
      p.join(fixture.documents.path, 'sub_backup'),
    ).create(recursive: true);
    final service = newService(pickedPath: nested.path);

    await expectLater(
      service.pickAndValidateFolder(),
      throwsA(
        isA<LocalBackupException>().having(
          (e) => e.failure,
          'failure',
          LocalBackupFailure.invalidPath,
        ),
      ),
    );
  });

  test(
    'full ZIP backup, AES encryption, integrity verify, tamper detection and restore',
    () async {
      await fixture.seedCurrentData();
      final service = newService();
      final target = await addDefaultTarget(service);

      final created = await service.backupFullZip(
        target,
        zipPassword: 'local-secret',
      );
      expect(created.entry, isNotNull);
      expect(created.bytes, greaterThan(0));

      // 不残留 .jotsy_tmp_*.part 临时文件
      final diskNames = backupDir
          .listSync()
          .map((e) => p.basename(e.path))
          .toList();
      expect(diskNames.any(isLocalBackupTempFileName), isFalse);

      final listing = await service.listBackups(target);
      expect(listing.zips, hasLength(1));
      expect(listing.totalBytes, created.bytes);
      expect(listing.availableBytes, fakeFreeBytes);

      // 错密码校验抛密码异常
      await expectLater(
        service.verifyZipBackup(
          target,
          listing.zips.single,
          password: 'wrong-password',
        ),
        throwsA(isA<CloudIncrementalPasswordException>()),
      );

      // 正确密码通过完整流式校验
      final report = await service.verifyZipBackup(
        target,
        listing.zips.single,
        password: 'local-secret',
      );
      expect(report.passed, isTrue);
      expect(report.encrypted, isTrue);
      expect(report.isIncremental, isFalse);
      expect(report.diaryCount, 1);
      expect(report.notebookCount, 1);
      expect(report.anniversaryCount, 1);
      expect(report.missingMediaCount, 0);

      // 破坏 ZIP 中部字节后校验检出损坏
      final zipOnDisk = File(
        p.join(backupDir.path, listing.zips.single.fileName),
      );
      final originalBytes = await zipOnDisk.readAsBytes();
      final tampered = List<int>.of(originalBytes);
      tampered[tampered.length ~/ 2] ^= 0xFF;
      await zipOnDisk.writeAsBytes(tampered, flush: true);

      final failedReport = await service.verifyZipBackup(
        target,
        listing.zips.single,
        password: 'local-secret',
      );
      expect(failedReport.passed, isFalse);

      // 还原完好 ZIP 并测试清空数据库后恢复
      await zipOnDisk.writeAsBytes(originalBytes, flush: true);
      await fixture.database.delete(fixture.database.diaries).go();
      expect(
        await fixture.database.select(fixture.database.diaries).get(),
        isEmpty,
      );

      final tempZip = await service.readZipToTemp(target, listing.zips.single);
      addTearDown(() async {
        if (await tempZip.exists()) await tempZip.delete();
      });
      expect(await service.isLocalBackupPasswordProtected(tempZip), isTrue);
      final preview = await service.inspectLocalBackup(
        zipFile: tempZip,
        zipPassword: 'local-secret',
      );
      expect(preview.diaryCount, 1);

      await service.restoreFromLocalZip(
        zipFile: tempZip,
        zipPassword: 'local-secret',
        mode: BackupImportMode.replaceAll,
      );
      await fixture.expectCurrentDataIntact();
    },
  );

  test(
    'incremental backup deduplicates, deep verifies, detects missing pack, and exports standalone ZIP',
    () async {
      await fixture.seedCurrentData();
      final service = newService();
      final target = await addDefaultTarget(service);

      // 首次增量备份（AES-256 加密）
      final first = await service.backupIncremental(
        target,
        resolveChain: newChain('inc-pass'),
      );
      expect(first.outcome, CloudIncrementalBackupOutcome.uploaded);
      expect(first.bytes, greaterThan(0));

      // 无变化跳过写入
      now = now.add(const Duration(minutes: 5));
      final second = await service.backupIncremental(target);
      expect(second.outcome, CloudIncrementalBackupOutcome.unchanged);
      expect(second.bytes, 0);

      // 新增一篇日记后再增量备份：只写新快照，媒体包完全去重
      now = now.add(const Duration(minutes: 5));
      await fixture.database.createDiary(
        title: 'second diary',
        contentDocJson: '[]',
        contentText: 'hello local incremental',
        metadataJson: '{}',
      );
      final third = await service.backupIncremental(target);
      expect(third.outcome, CloudIncrementalBackupOutcome.uploaded);

      final listing = await service.listBackups(target);
      expect(listing.incremental.snapshots, hasLength(2));
      expect(listing.incremental.packs, hasLength(1));

      // 深度校验最新增量快照通过
      final latest = listing.incremental.snapshots.first;
      final verifyOk = await service.verifyIncrementalSnapshot(
        target,
        latest,
        password: 'inc-pass',
        deep: true,
      );
      expect(verifyOk.passed, isTrue);
      expect(verifyOk.encrypted, isTrue);
      expect(verifyOk.isIncremental, isTrue);
      expect(verifyOk.diaryCount, 2);
      expect(verifyOk.verifiedMediaCount, verifyOk.mediaCount);
      expect(verifyOk.missingMediaCount, 0);

      // 导出历史增量快照为独立便携 ZIP，应可被 DataArchiveService 预检通过
      final exportedZip = await service.exportIncrementalSnapshotAsZip(
        target,
        latest,
        snapshotPassword: 'inc-pass',
        outputZipPassword: 'export-pwd',
      );
      addTearDown(() async {
        if (await exportedZip.exists()) await exportedZip.delete();
      });
      final exportedPreview = await DataArchiveService.inspectZip(
        database: fixture.database,
        zipPath: exportedZip.path,
        zipPassword: 'export-pwd',
      );
      expect(exportedPreview.diaryCount, 2);

      // 删除目录中的媒体包后，深度校验必须准确报告缺失包名
      final packFileName = listing.incremental.packs.keys.single;
      final packFile = File(p.join(backupDir.path, packFileName));
      await packFile.delete();

      final verifyMissing = await service.verifyIncrementalSnapshot(
        target,
        latest,
        password: 'inc-pass',
        deep: true,
      );
      expect(verifyMissing.passed, isFalse);
      expect(verifyMissing.missingPackNames, contains(packFileName));
      expect(verifyMissing.missingMediaCount, greaterThan(0));
    },
  );

  test(
    'scheduled auto backup works in full ZIP mode, skips unchanged, and prunes only Jotsy ZIPs',
    () async {
      await fixture.seedCurrentData();
      // 放一个用户的非 Jotsy ZIP 文件，自动清理绝不能删掉它。
      final foreignZip = File(p.join(backupDir.path, 'user_important.zip'));
      await foreignZip.writeAsString('do-not-delete', flush: true);

      final service = newService();
      final target = await addDefaultTarget(
        service,
        options: const LocalBackupOptions(
          mode: LocalBackupMode.fullZip,
          keepCount: 2,
          autoBackup: true,
          autoInterval: LocalAutoBackupInterval.onChange,
        ).withFullZipPassword('auto-pwd'),
      );

      // 第 1 次自动备份：写出加密 ZIP
      final r1 = await service.runAutoBackup(target.id);
      expect(r1?.outcome, CloudAutoBackupOutcome.uploaded);

      // 冷却期内（5 分钟）返回 null
      now = now.add(const Duration(minutes: 5));
      expect(await service.runAutoBackup(target.id), isNull);

      // 15 分钟后数据没变：标记 unchanged，不产生重复 ZIP
      now = now.add(const Duration(minutes: 15));
      final r2 = await service.runAutoBackup(target.id);
      expect(r2?.outcome, CloudAutoBackupOutcome.unchanged);
      expect(
        (await service.listBackups(
          target,
        )).zips.where((e) => e.fileName.startsWith('jotsy_backup_')).length,
        1,
      );

      // 连续改动触发第 2 次与第 3 次自动备份 -> 保留最近 2 份 Jotsy ZIP，用户 ZIP 完好
      now = now.add(const Duration(minutes: 20));
      await fixture.database.createDiary(
        title: 'change 2',
        contentDocJson: '[]',
        contentText: '2',
        metadataJson: '{}',
      );
      expect(
        (await service.runAutoBackup(target.id))?.outcome,
        CloudAutoBackupOutcome.uploaded,
      );

      now = now.add(const Duration(minutes: 20));
      await fixture.database.createDiary(
        title: 'change 3',
        contentDocJson: '[]',
        contentText: '3',
        metadataJson: '{}',
      );
      expect(
        (await service.runAutoBackup(target.id))?.outcome,
        CloudAutoBackupOutcome.uploaded,
      );

      final finalZips = (await service.listBackups(
        target,
      )).zips.map((e) => e.fileName).toList();
      expect(
        finalZips.where((name) => name.startsWith('jotsy_backup_')),
        hasLength(2),
      );
      expect(await foreignZip.exists(), isTrue);
    },
  );

  test(
    'low free disk space aborts cleanly without leaving partial files',
    () async {
      await fixture.seedCurrentData();
      fakeFreeBytes = 10 * 1024 * 1024; // 低于默认 100 MiB 余量
      final service = newService();
      final target = await addDefaultTarget(service);

      await expectLater(
        service.backupFullZip(target),
        throwsA(
          isA<LocalBackupException>().having(
            (e) => e.failure,
            'failure',
            LocalBackupFailure.storageFull,
          ),
        ),
      );
      expect(backupDir.listSync(), isEmpty);
    },
  );

  test(
    'cleanStaleFiles removes only expired temp parts and honors retention',
    () async {
      await fixture.seedCurrentData();
      final service = newService();
      final target = await addDefaultTarget(
        service,
        options: const LocalBackupOptions(keepCount: 10),
      );

      final stalePart = File(p.join(backupDir.path, '.jotsy_tmp_old.part'));
      await stalePart.writeAsString('stale-bytes', flush: true);
      await stalePart.setLastModified(now.subtract(const Duration(hours: 2)));

      final freshPart = File(p.join(backupDir.path, '.jotsy_tmp_fresh.part'));
      await freshPart.writeAsString('fresh-bytes', flush: true);
      await freshPart.setLastModified(now.subtract(const Duration(minutes: 5)));

      final cleaned = await service.cleanStaleFiles(target);
      expect(cleaned.deletedFiles, 1);
      expect(cleaned.freedBytes, greaterThan(0));
      expect(await stalePart.exists(), isFalse);
      expect(await freshPart.exists(), isTrue);
    },
  );

  test(
    'auto incremental backup rebuilds recovery point when folder contents are deleted even if diaries did not change',
    () async {
      await fixture.seedCurrentData();
      final service = newService();
      final target = await addDefaultTarget(
        service,
        options: const LocalBackupOptions(
          mode: LocalBackupMode.incremental,
          autoBackup: true,
          autoInterval: LocalAutoBackupInterval.onChange,
        ),
      );

      final first = await service.backupIncremental(
        target,
        resolveChain: newChain('inc-auto-pwd'),
      );
      expect(first.outcome, CloudIncrementalBackupOutcome.uploaded);
      expect(backupDir.listSync().isNotEmpty, isTrue);

      // 满 15 分钟且目录完好、日记未变动：跳过写盘，标记 unchanged。
      now = now.add(const Duration(minutes: 20));
      final unchanged = await service.runAutoBackup(target.id);
      expect(unchanged?.outcome, CloudAutoBackupOutcome.unchanged);

      // 模拟用户在文件管理器清空备份目录（或同挂载点换入一块空盘）。
      for (final entity in backupDir.listSync()) {
        await entity.delete(recursive: true);
      }
      expect(backupDir.listSync(), isEmpty);

      // 日记依然没有变化，满间隔后自动增量备份必须检测到目录为空并重建恢复点。
      now = now.add(const Duration(minutes: 20));
      final rebuilt = await service.runAutoBackup(target.id);
      expect(rebuilt?.outcome, CloudAutoBackupOutcome.uploaded);
      final rebuiltListing = await service.listBackups(target);
      expect(rebuiltListing.incremental.snapshots, isNotEmpty);

      // 再次删除一个媒体包文件：自动增量备份必须发现缺包并重新上传修复。
      final packFiles = backupDir
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.pack'))
          .toList();
      expect(packFiles, isNotEmpty);
      await packFiles.first.delete();

      now = now.add(const Duration(minutes: 20));
      final repaired = await service.runAutoBackup(target.id);
      expect(repaired?.outcome, CloudAutoBackupOutcome.uploaded);
      final latestSnap = (await service.listBackups(
        target,
      )).incremental.snapshots.first;
      final verified = await service.verifyIncrementalSnapshot(
        target,
        latestSnap,
        password: 'inc-auto-pwd',
      );
      expect(verified.passed, isTrue);
    },
  );

  test(
    'verifyIncremental reads real on-disk index (bypassing cache) and detects missing unindexed payload media',
    () async {
      await fixture.seedCurrentData();
      final service = newService();
      final target = await addDefaultTarget(service);

      // 1) 正常增量备份写入后，本机已缓存该 .idx；故意截断磁盘上的 .idx。
      await service.backupIncremental(target, resolveChain: newChain('pwd-1'));
      final initialSnap = (await service.listBackups(
        target,
      )).incremental.snapshots.first;
      final idxFile = File(p.join(backupDir.path, initialSnap.index.fileName));
      await idxFile.writeAsBytes(const <int>[1, 2, 3, 4], flush: true);

      final brokenIdxReport = await service.verifyIncrementalSnapshot(
        target,
        initialSnap,
        password: 'pwd-1',
      );
      expect(brokenIdxReport.passed, isFalse);

      // 2) 制造一篇引用托管图片但图片在备份前已从磁盘丢失的日记，执行新增量备份。
      final missingRefPath = p.join(
        fixture.documents.path,
        'diary_images',
        'gone_before_backup.jpg',
      );
      await fixture.database.createDiary(
        title: 'missing-media',
        contentDocJson: '[]',
        contentText: 'missing-media',
        cover: missingRefPath,
        metadataJson: '{}',
      );
      now = now.add(const Duration(minutes: 2));
      await service.backupIncremental(target, resolveChain: newChain('pwd-1'));
      final nextSnap = (await service.listBackups(
        target,
      )).incremental.snapshots.first;
      final missingMediaReport = await service.verifyIncrementalSnapshot(
        target,
        nextSnap,
        password: 'pwd-1',
      );
      expect(missingMediaReport.passed, isFalse);
      expect(missingMediaReport.missingMediaCount, greaterThanOrEqualTo(1));
    },
  );

  test(
    'verifyZip detects missing app background referenced by settings.appSurfaceRaw',
    () async {
      await fixture.seedCurrentData();
      final bgDir = await Directory(
        p.join(
          fixture.documents.path,
          AppBackgroundStorageService.directoryName,
        ),
      ).create(recursive: true);
      final bgFile = File(p.join(bgDir.path, 'custom_sky.jpg'));
      await bgFile.writeAsBytes(<int>[0xFF, 0xD8, 0xFF, 0xD9], flush: true);
      await fixture.settings.setAppSurfaceRaw(
        jsonEncode(<String, Object?>{
          'v': 1,
          'global': <String, Object?>{
            'kind': 'image',
            'image': 'custom_sky.jpg',
          },
        }),
      );

      final service = newService();
      final target = await addDefaultTarget(service);
      final backed = await service.backupFullZip(target);
      final zipEntry = backed.entry!;
      final okReport = await service.verifyZipBackup(target, zipEntry);
      expect(okReport.passed, isTrue);

      // 解压后移除 app_backgrounds/custom_sky.jpg 再重新打包：校验必须失败。
      final unpack = await fixture.temporary.createTemp('tamper_bg_');
      final origZip = File(p.join(backupDir.path, zipEntry.fileName));
      await BackupArchiveIO.extract(origZip.path, unpack);
      final extractedBg = File(
        p.join(
          unpack.path,
          AppBackgroundStorageService.directoryName,
          'custom_sky.jpg',
        ),
      );
      expect(await extractedBg.exists(), isTrue);
      await extractedBg.delete();
      await BackupArchiveIO.encodeDirectory(
        unpack,
        outputZipPath: origZip.path,
      );

      final missingBgReport = await service.verifyZipBackup(target, zipEntry);
      expect(missingBgReport.passed, isFalse);
      expect(missingBgReport.missingMediaCount, greaterThanOrEqualTo(1));
    },
  );

  test(
    'changeFolder rejects switching to a folder already configured by another target (including symlinks)',
    () async {
      final dirA = await Directory(
        p.join(fixture.root.path, 'folder_a'),
      ).create(recursive: true);
      final dirB = await Directory(
        p.join(fixture.root.path, 'folder_b'),
      ).create(recursive: true);
      final symlinkToB = Link(p.join(fixture.root.path, 'link_to_b'));
      await symlinkToB.create(dirB.path);

      var nextPicked = dirA.path;
      final gateway = DartLocalBackupFolderGateway(
        directoryPicker: ({String? dialogTitle}) async => nextPicked,
        freeSpaceProvider: (_) async => fakeFreeBytes,
        executableDirectory: () => null,
      );
      final service = LocalBackupService(
        database: fixture.database,
        settingsService: fixture.settings,
        targets: targets,
        gateway: gateway,
        temporaryDirectory: () async => fixture.temporary,
        dataRoot: () async => fixture.documents,
        clock: () => now,
      );

      final pickedA = (await service.pickAndValidateFolder())!;
      final targetA = await service.addFolderTarget(pickedA);

      nextPicked = dirB.path;
      final pickedB = (await service.pickAndValidateFolder())!;
      await service.addFolderTarget(pickedB);

      // 更换 targetA 到已由 targetB 占用的目录 B（直接路径与符号链接均应被拒绝）。
      nextPicked = dirB.path;
      await expectLater(
        service.changeFolder(targetA),
        throwsA(
          isA<LocalBackupException>().having(
            (e) => e.failure,
            'failure',
            LocalBackupFailure.duplicateFolder,
          ),
        ),
      );
      nextPicked = symlinkToB.path;
      await expectLater(
        service.changeFolder(targetA),
        throwsA(
          isA<LocalBackupException>().having(
            (e) => e.failure,
            'failure',
            LocalBackupFailure.duplicateFolder,
          ),
        ),
      );

      // 选回 targetA 自身目录（例如重新授权）允许成功。
      nextPicked = dirA.path;
      final reauthorized = await service.changeFolder(targetA);
      expect(reauthorized?.id, targetA.id);
    },
  );

  test(
    'DartLocalBackupRemote streams multi-chunk files with monotonic progress',
    () async {
      final source = File(p.join(fixture.temporary.path, 'large_sample.bin'));
      final payload = Uint8List(700 * 1024); // 跨 3 个 256 KiB 块
      for (var i = 0; i < payload.length; i++) {
        payload[i] = i & 0xFF;
      }
      await source.writeAsBytes(payload, flush: true);

      final remote = DartLocalBackupRemote(
        directoryPath: backupDir.path,
        dataRoot: () async => fixture.documents,
        executableDirectory: () => null,
        freeSpaceProvider: (_) async => fakeFreeBytes,
      );
      final progressTicks = <int>[];
      final entry = await remote.upload(
        file: source,
        fileName: 'jotsy_backup_20260701_120000.zip',
        onProgress: (done, total) {
          expect(total, payload.length);
          progressTicks.add(done);
        },
      );
      expect(progressTicks.length, greaterThanOrEqualTo(3));
      expect(progressTicks.last, payload.length);
      for (var i = 1; i < progressTicks.length; i++) {
        expect(progressTicks[i], greaterThanOrEqualTo(progressTicks[i - 1]));
      }

      final downloaded = File(p.join(fixture.temporary.path, 'dl_large.bin'));
      await remote.download(entry: entry, target: downloaded);
      expect(await downloaded.readAsBytes(), payload);
    },
  );

  test(
    'same-second full ZIP backups preserve both recovery points and rotate cleanly',
    () async {
      await fixture.seedCurrentData();
      final service = newService();
      final target = await addDefaultTarget(
        service,
        options: const LocalBackupOptions(
          mode: LocalBackupMode.fullZip,
          keepCount: 0, // 保留全部
        ),
      );

      final sameSecond = DateTime(2026, 7, 1, 12, 0, 0);
      final first = await service.backupFullZip(target, now: sameSecond);
      final second = await service.backupFullZip(target, now: sameSecond);
      final firstEntry = first.entry!;
      final secondEntry = second.entry!;
      expect(firstEntry.fileName, 'jotsy_backup_20260701_120000.zip');
      expect(secondEntry.fileName, 'jotsy_backup_20260701_120000_2.zip');

      final listed = await service.listBackups(target);
      expect(listed.zips.map((e) => e.fileName).toSet(), <String>{
        'jotsy_backup_20260701_120000.zip',
        'jotsy_backup_20260701_120000_2.zip',
      });
      expect(
        (await service.verifyZipBackup(target, firstEntry)).passed,
        isTrue,
      );
      expect(
        (await service.verifyZipBackup(target, secondEntry)).passed,
        isTrue,
      );

      // 调整保留份数为 1 并清理：旧的那份被轮转，更新的 _2.zip 保留。
      await service.targets.updateOptions(
        target.id,
        (opts) => opts.copyWith(keepCount: 1),
      );
      final cleaned = await service.cleanStaleFiles(target);
      expect(cleaned.deletedFiles, 1);
      final after = await service.listBackups(target);
      expect(after.zips.map((e) => e.fileName).toList(), <String>[
        'jotsy_backup_20260701_120000_2.zip',
      ]);
    },
  );

  test(
    'auto full ZIP re-runs when password policy is enabled, changed, or cleared even if data is unchanged',
    () async {
      await fixture.seedCurrentData();
      final service = newService();
      final target = await addDefaultTarget(
        service,
        options: const LocalBackupOptions(
          mode: LocalBackupMode.fullZip,
          autoBackup: true,
          autoInterval: LocalAutoBackupInterval.onChange,
          keepCount: 10,
        ),
      );

      // 1) 明文自动备份成功；满间隔且无变动时跳过。
      final r1 = await service.runAutoBackup(target.id);
      expect(r1?.outcome, CloudAutoBackupOutcome.uploaded);
      now = now.add(const Duration(minutes: 20));
      expect(
        (await service.runAutoBackup(target.id))?.outcome,
        CloudAutoBackupOutcome.unchanged,
      );

      // 2) 开启密码加密（笔记无任何改动）：下次自动备份必须重新执行并生成加密 ZIP。
      await service.targets.updateOptions(
        target.id,
        (opts) => opts.withFullZipPassword('pwd-alpha'),
      );
      now = now.add(const Duration(minutes: 20));
      final r2 = await service.runAutoBackup(target.id);
      expect(r2?.outcome, CloudAutoBackupOutcome.uploaded);
      final latestEncrypted = (await service.listBackups(target)).zips.first;
      expect(
        (await service.verifyZipBackup(
          target,
          latestEncrypted,
          password: 'pwd-alpha',
        )).encrypted,
        isTrue,
      );

      // 3) 更换为另一密码：跳过条件再次失效并写出新密码 ZIP。
      await service.targets.updateOptions(
        target.id,
        (opts) => opts.withFullZipPassword('pwd-beta'),
      );
      now = now.add(const Duration(minutes: 20));
      final r3 = await service.runAutoBackup(target.id);
      expect(r3?.outcome, CloudAutoBackupOutcome.uploaded);
      final latestBeta = (await service.listBackups(target)).zips.first;
      expect(
        (await service.verifyZipBackup(
          target,
          latestBeta,
          password: 'pwd-beta',
        )).passed,
        isTrue,
      );

      // 4) 关闭加密回到明文：跳过条件再次失效并写出明文 ZIP。
      await service.targets.updateOptions(
        target.id,
        (opts) => opts.withFullZipPassword(null),
      );
      now = now.add(const Duration(minutes: 20));
      final r4 = await service.runAutoBackup(target.id);
      expect(r4?.outcome, CloudAutoBackupOutcome.uploaded);
      final latestPlain = (await service.listBackups(target)).zips.first;
      expect(
        (await service.verifyZipBackup(target, latestPlain)).encrypted,
        isFalse,
      );
    },
  );

  test(
    'exportToZipWithFingerprint computes fingerprint from the exact exported snapshot',
    () async {
      await fixture.seedCurrentData();
      final service = newService();
      final exported = await DataArchiveService.exportToZipWithFingerprint(
        database: fixture.database,
        settingsService: fixture.settings,
      );
      addTearDown(() async {
        if (await exported.zipFile.exists()) await exported.zipFile.delete();
      });

      final state = await service.localState();
      final scan = await IncrementalLocalScan.capture(
        database: fixture.database,
        settingsService: fixture.settings,
        mediaIndex: state.mediaIndex,
        dataRoot: fixture.documents,
        temporary: fixture.temporary,
      );
      addTearDown(scan.dispose);

      expect(exported.fingerprint, scan.fingerprint);
    },
  );

  test(
    'verifyZip and verifyIncremental ignore plain text mentioning managed media paths',
    () async {
      await fixture.seedCurrentData();
      final plainTextDoc = jsonEncode(<String, Object?>{
        'document': <String, Object?>{
          'type': 'page',
          'children': <Object?>[
            <String, Object?>{
              'type': 'paragraph',
              'data': <String, Object?>{
                'delta': <Object?>[
                  <String, Object?>{
                    'insert':
                        '普通文字提到 diary_images/not_a_real_image.jpg 与 '
                        'file:///tmp/diary_audio/not_real.m4a',
                  },
                ],
              },
            },
          ],
        },
      });
      await fixture.database.createDiary(
        title: 'plain-text-path-mention',
        contentDocJson: plainTextDoc,
        contentText: 'diary_images/not_a_real_image.jpg',
        metadataJson: '{}',
      );

      final service = newService();
      final target = await addDefaultTarget(service);

      final zipRes = await service.backupFullZip(target);
      final zipReport = await service.verifyZipBackup(target, zipRes.entry!);
      expect(zipReport.passed, isTrue);
      expect(zipReport.missingMediaCount, 0);

      await service.backupIncremental(target, resolveChain: newChain('plain'));
      final incSnap = (await service.listBackups(
        target,
      )).incremental.snapshots.first;
      final incReport = await service.verifyIncrementalSnapshot(
        target,
        incSnap,
        password: 'plain',
      );
      expect(incReport.passed, isTrue);
      expect(incReport.missingMediaCount, 0);
    },
  );

  test(
    'full ZIP aborts before staging when volume cannot hold media copy plus ZIP peak plus reserve',
    () async {
      await fixture.seedCurrentData();
      final mediaDir = await Directory(
        p.join(fixture.documents.path, 'diary_images'),
      ).create(recursive: true);
      final bigFile = File(p.join(mediaDir.path, 'big_photo.bin'));
      await bigFile.writeAsBytes(Uint8List(2 * 1024 * 1024), flush: true);

      // 估算数据 >= 2 MiB，暂存峰值 >= 4 MiB；安全余量 1 MiB 时需 >= 5 MiB。
      // 4 MiB 高于单份 ZIP (2+1=3 MiB)，但低于暂存峰值 (4+1=5 MiB)，必须在暂存前拦截。
      fakeFreeBytes = 4 * 1024 * 1024;
      final service = newService();
      final target = await addDefaultTarget(
        service,
        options: const LocalBackupOptions(
          mode: LocalBackupMode.fullZip,
          minFreeSpaceBytes: 1 * 1024 * 1024,
        ),
      );

      final tempBefore = fixture.temporary
          .listSync()
          .map((e) => p.basename(e.path))
          .toSet();
      await expectLater(
        service.backupFullZip(target),
        throwsA(
          isA<LocalBackupException>().having(
            (e) => e.failure,
            'failure',
            LocalBackupFailure.storageFull,
          ),
        ),
      );
      final tempAfter = fixture.temporary
          .listSync()
          .map((e) => p.basename(e.path))
          .toSet();
      expect(tempAfter.difference(tempBefore), isEmpty);
      expect(backupDir.listSync(), isEmpty);
    },
  );
}
