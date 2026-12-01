import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/services/backup_import_models.dart';
import 'package:node_diary/core/services/cloud_backup_incremental.dart';
import 'package:node_diary/core/services/cloud_backup_incremental_io.dart';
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
}
