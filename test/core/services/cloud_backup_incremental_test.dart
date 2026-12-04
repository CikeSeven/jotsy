import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/services/backup_archive_io.dart';
import 'package:node_diary/core/services/backup_import_models.dart';
import 'package:node_diary/core/services/cloud_backup_http.dart';
import 'package:node_diary/core/services/cloud_backup_incremental.dart';
import 'package:node_diary/core/services/cloud_backup_incremental_io.dart';
import 'package:node_diary/core/services/cloud_backup_incremental_packs.dart';
import 'package:node_diary/core/services/cloud_backup_incremental_format.dart';
import 'package:node_diary/core/services/cloud_backup_incremental_prune.dart';
import 'package:node_diary/core/services/cloud_backup_incremental_state.dart';
import 'package:node_diary/core/services/cloud_backup_models.dart';
import 'package:node_diary/core/services/cloud_backup_oauth.dart';
import 'package:node_diary/core/services/cloud_backup_service.dart';
import 'package:node_diary/core/services/cloud_backup_settings_service.dart';
import 'package:node_diary/core/services/cloud_backup_target.dart';
import 'package:path/path.dart' as p;

import '../../support/backup_test_fixture.dart';
import '../../support/memory_cloud_remote.dart';

class _RotatingDrive extends MemoryCloudDrive {
  _RotatingDrive(super.remote);

  late CloudOAuthSession session;

  @override
  CloudBackupRemote createRemote(
    CloudBackupHttp http,
    CloudOAuthSession session,
  ) {
    this.session = session;
    return super.createRemote(http, session);
  }

  @override
  Future<CloudOAuthToken> refresh(
    CloudBackupHttp http,
    CloudOAuthToken current,
  ) async {
    expect(current.refreshToken, 'r1');
    return const CloudOAuthToken(accessToken: 'media', refreshToken: 'r2');
  }
}

/// 增量备份端到端（内存网盘）：去重上传、没有变化不上传、同机恢复不下载
/// 媒体、新装恢复、加密、续传、限流重试、清理与自动备份。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late BackupTestFixture fixture;
  late CloudBackupSettingsService targets;
  late MemoryCloudRemote remote;
  late CloudBackupTarget target;
  late DateTime now;
  late List<Duration> sleeps;

  CloudBackupService newService({
    int? autoUploadLimit,
    MemoryCloudDrive? drive,
  }) => CloudBackupService(
    database: fixture.database,
    settingsService: fixture.settings,
    targets: targets,
    drives: {CloudBackupKind.googleDrive: drive ?? MemoryCloudDrive(remote)},
    temporaryDirectory: () async => fixture.temporary,
    sleep: (duration) async => sleeps.add(duration),
    clock: () => now,
    autoUploadLimit:
        autoUploadLimit ?? CloudIncrementalBackup.defaultAutoUploadLimit,
  );

  CloudIncrementalChainResolver newChain([String password = '']) =>
      (context) async => CloudIncrementalChainChoice(
        chain: context.newChainId(),
        password: password,
      );

  Future<IncrementalSnapshotRef> latestSnapshot(
    CloudBackupService service,
  ) async => (await service.listBackups(target)).incremental.snapshots.first;

  Future<File> addImage(String name, List<int> bytes) async {
    final file = File(
      p.join(fixture.documents.path, 'diary_images', 'media_new', name),
    );
    await file.parent.create(recursive: true);
    return file.writeAsBytes(bytes, flush: true);
  }

  setUp(() async {
    fixture = await BackupTestFixture.create();
    targets = await CloudBackupSettingsService.create();
    remote = MemoryCloudRemote();
    target = MemoryCloudDrive.target();
    await targets.saveTarget(target);
    now = DateTime(2026, 11, 3, 10);
    sleeps = <Duration>[];
    await fixture.seedCurrentData();
  });

  tearDown(() async {
    targets.dispose();
    await fixture.dispose();
  });

  test('first backup packs every media once and remembers the chain', () async {
    final service = newService();
    final result = await service.backupIncremental(
      target,
      resolveChain: newChain(),
    );

    expect(result.outcome, CloudIncrementalBackupOutcome.uploaded);
    expect(remote.namesEndingWith('.pack'), hasLength(1));
    expect(remote.namesEndingWith('.snap'), hasLength(1));
    expect(remote.namesEndingWith('.idx'), hasLength(1));
    // 索引最后上传：它是提交标记。
    expect(remote.uploads.last, endsWith('.idx'));
    expect(targets.targetById(target.id)!.options.hasChain, isTrue);
    expect(remote.files.keys.where((name) => name.endsWith('.zip')), isEmpty);
  });

  test('a second backup without changes uploads nothing', () async {
    final service = newService();
    await service.backupIncremental(target, resolveChain: newChain());
    final uploads = remote.uploads.length;

    final result = await service.backupIncremental(target);

    expect(result.outcome, CloudIncrementalBackupOutcome.unchanged);
    expect(remote.uploads, hasLength(uploads));
  });

  for (final extension in ['.snap', '.pack']) {
    test('an unchanged manual backup repairs a missing $extension', () async {
      final service = newService();
      await service.backupIncremental(target, resolveChain: newChain());
      remote.files.remove(remote.namesEndingWith(extension).single);
      now = now.add(const Duration(milliseconds: 1));

      final result = await service.backupIncremental(target);

      expect(result.outcome, CloudIncrementalBackupOutcome.uploaded);
      expect(remote.namesEndingWith(extension), hasLength(1));
      final latest = await latestSnapshot(service);
      final opened = await service.openIncrementalSnapshot(
        target,
        latest,
        password: null,
      );
      addTearDown(opened.dispose);
      expect(opened.index.packNames.every(remote.files.containsKey), isTrue);
    });
  }

  test(
    'a failed same-instant commit preserves the previous snapshot',
    () async {
      final service = newService();
      await service.backupIncremental(target, resolveChain: newChain());
      final previous = await latestSnapshot(service);
      final bytes = remote.files[previous.snapshot!.fileName];
      await addImage('changed.jpg', [1, 2, 3]);
      remote.beforeUpload = (name) {
        if (name.endsWith('.idx')) {
          throw const CloudBackupException(CloudBackupFailure.storageFull);
        }
      };
      await expectLater(service.backupIncremental(target), throwsException);

      expect(remote.files[previous.snapshot!.fileName], same(bytes));
      expect(remote.namesEndingWith('.snap'), hasLength(2));
      expect(remote.namesEndingWith('.idx'), hasLength(1));
      remote.beforeUpload = null;
      await service.backupIncremental(target);
      expect(
        (await service.listBackups(target)).incremental.snapshots,
        hasLength(2),
      );
    },
  );

  test(
    'a valid snapshot paired with another index fails before preview',
    () async {
      final service = newService();
      await service.backupIncremental(target, resolveChain: newChain());
      final previous = await latestSnapshot(service);
      await fixture.database.createDiary(
        title: 'another payload',
        contentDocJson: '[]',
        contentText: '',
        metadataJson: '{}',
      );
      now = now.add(const Duration(milliseconds: 1));
      await service.backupIncremental(target);
      final latest = await latestSnapshot(service);
      remote.files[latest.snapshot!.fileName] =
          remote.files[previous.snapshot!.fileName]!;
      await expectLater(
        service.openIncrementalSnapshot(target, latest, password: null),
        throwsFormatException,
      );
    },
  );

  test('new media uploads only a pack with the new content', () async {
    final service = newService();
    await service.backupIncremental(target, resolveChain: newChain());
    await addImage('new.jpg', List<int>.generate(64, (i) => i));
    final before = remote.uploads.length;

    final result = await service.backupIncremental(target);

    expect(result.outcome, CloudIncrementalBackupOutcome.uploaded);
    final added = remote.uploads.sublist(before);
    final packs = added.where((name) => name.endsWith('.pack')).toList();
    expect(packs, hasLength(1));
    final extracted = await fixture.temporary.createTemp('pack_check_');
    final packFile = File(p.join(fixture.temporary.path, 'check.pack'))
      ..writeAsBytesSync(remote.files[packs.single]!);
    await BackupArchiveIO.extract(packFile.path, extracted);
    expect(extracted.listSync(), hasLength(1));
  });

  test('restoring on the same device downloads no media packs', () async {
    final service = newService();
    await service.backupIncremental(target, resolveChain: newChain());
    await fixture.database.createDiary(
      title: 'written after the backup',
      contentDocJson: '[]',
      contentText: '',
      metadataJson: '{}',
    );
    remote.downloads.clear();

    final opened = await service.openIncrementalSnapshot(
      target,
      await latestSnapshot(service),
      password: null,
    );
    addTearDown(opened.dispose);
    await service.restoreIncremental(
      target,
      opened,
      mode: BackupImportMode.replaceAll,
    );

    expect(remote.downloads.where((name) => name.endsWith('.pack')), isEmpty);
    final titles =
        (await fixture.database.select(fixture.database.diaries).get()).map(
          (diary) => diary.title,
        );
    expect(titles, ['current diary']);
    for (final MapEntry(key: path, value: bytes)
        in fixture.originalMedia.entries) {
      expect(File(path).readAsBytesSync(), bytes, reason: path);
    }
  });

  test('restore reuses a media path outside the sync index rules', () async {
    final file = await addImage('diary_images/nested.jpg', [11, 22, 33]);
    final service = newService();
    await service.backupIncremental(target, resolveChain: newChain());
    final opened = await service.openIncrementalSnapshot(
      target,
      await latestSnapshot(service),
      password: null,
    );
    addTearDown(opened.dispose);
    remote.files.remove(remote.namesEndingWith('.pack').single);
    await service.restoreIncremental(
      target,
      opened,
      mode: BackupImportMode.replaceAll,
    );
    expect(await file.readAsBytes(), [11, 22, 33]);
    expect(remote.downloads.where((name) => name.endsWith('.pack')), isEmpty);
  });

  test(
    'restore rejects changed local bytes with the cached size and time',
    () async {
      final file = await addImage('replaced.jpg', [21, 22, 23]);
      final service = newService();
      await service.backupIncremental(target, resolveChain: newChain());
      final opened = await service.openIncrementalSnapshot(
        target,
        await latestSnapshot(service),
        password: null,
      );
      addTearDown(opened.dispose);
      final modified = await file.lastModified();
      await file.writeAsBytes([31, 32, 33], flush: true);
      await file.setLastModified(modified);

      await expectLater(
        service.restoreIncremental(
          target,
          opened,
          mode: BackupImportMode.replaceAll,
        ),
        throwsA(isA<IncrementalMediaChangedException>()),
      );
      expect(await file.readAsBytes(), [31, 32, 33]);
    },
  );

  test('a fresh install restores media from the packs', () async {
    await newService().backupIncremental(target, resolveChain: newChain());
    await targets.updateOptions(target.id, (options) => options.withoutChain());
    final relative = {
      for (final entry in fixture.originalMedia.entries)
        p.relative(entry.key, from: fixture.documents.path): entry.value,
    };
    fixture.documents = await Directory(
      p.join(fixture.root.path, 'fresh_install'),
    ).create();
    final service = newService();

    final opened = await service.openIncrementalSnapshot(
      target,
      await latestSnapshot(service),
      password: null,
    );
    addTearDown(opened.dispose);
    await service.restoreIncremental(
      target,
      opened,
      mode: BackupImportMode.replaceAll,
    );

    expect(
      remote.downloads.where((name) => name.endsWith('.pack')),
      isNotEmpty,
    );
    for (final MapEntry(key: path, value: bytes) in relative.entries) {
      expect(
        File(p.join(fixture.documents.path, path)).readAsBytesSync(),
        bytes,
        reason: path,
      );
    }
    // 恢复后接着这条链：再备份不重传任何媒体。
    expect(targets.targetById(target.id)!.options.hasChain, isTrue);
    final before = remote.uploads.length;
    await service.backupIncremental(target);
    expect(
      remote.uploads.sublist(before).where((name) => name.endsWith('.pack')),
      isEmpty,
    );
  });

  test(
    'restore releases each downloaded pack before requesting the next',
    () async {
      final original = newService();
      await original.backupIncremental(target, resolveChain: newChain());
      await addImage('second_pack.jpg', [10, 20, 30]);
      now = now.add(const Duration(minutes: 1));
      await original.backupIncremental(target);
      fixture.documents = await Directory(
        p.join(fixture.root.path, 'fresh_install'),
      ).create();
      final service = newService();
      final opened = await service.openIncrementalSnapshot(
        target,
        await latestSnapshot(service),
        password: null,
      );
      addTearDown(opened.dispose);
      final downloads = <File>[];
      remote.beforeDownload = (entry, destination) async {
        if (!entry.fileName.endsWith('.pack')) return;
        expect(downloads.every((file) => !file.existsSync()), isTrue);
        downloads.add(destination);
      };

      await service.restoreIncremental(
        target,
        opened,
        mode: BackupImportMode.replaceAll,
      );

      expect(downloads, hasLength(2));
      expect(downloads.every((file) => !file.existsSync()), isTrue);
    },
  );

  test(
    'restore opens the media session with the token saved during preview',
    () async {
      const token = CloudOAuthToken(accessToken: 'preview', refreshToken: 'r1');
      target = target.copyWith(
        config: const CloudDriveCredentials(token: token).toConfig(),
      );
      await targets.saveTarget(target);
      target = targets.targetById(target.id)!;
      await newService().backupIncremental(target, resolveChain: newChain());
      fixture.documents = await Directory(
        p.join(fixture.root.path, 'fresh_install'),
      ).create();
      final drive = _RotatingDrive(remote);
      final service = newService(drive: drive);
      remote.beforeDownload = (entry, _) async {
        if (entry.fileName.endsWith('.snap')) {
          await drive.session.refreshAfterRejection('preview');
        }
        if (entry.fileName.endsWith('.pack')) {
          expect(drive.session.token.refreshToken, 'r2');
        }
      };
      final opened = await service.openIncrementalSnapshot(
        target,
        await latestSnapshot(service),
        password: null,
      );
      addTearDown(opened.dispose);

      await service.restoreIncremental(
        target,
        opened,
        mode: BackupImportMode.replaceAll,
      );

      expect(
        remote.downloads.where((name) => name.endsWith('.pack')),
        isNotEmpty,
      );
    },
  );

  test(
    'merge restore brings back a deleted diary and keeps local ones',
    () async {
      final service = newService();
      await service.backupIncremental(target, resolveChain: newChain());
      final diary = await fixture.database
          .select(fixture.database.diaries)
          .getSingle();
      await fixture.database.hardDeleteDiary(diary.diaryId);
      await fixture.database.createDiary(
        title: 'local only',
        contentDocJson: '[]',
        contentText: '',
        metadataJson: '{}',
      );

      final opened = await service.openIncrementalSnapshot(
        target,
        await latestSnapshot(service),
        password: null,
      );
      addTearDown(opened.dispose);
      await service.restoreIncremental(
        target,
        opened,
        mode: BackupImportMode.merge,
      );

      final titles =
          (await fixture.database.select(fixture.database.diaries).get())
              .map((diary) => diary.title)
              .toSet();
      expect(titles, {'current diary', 'local only'});
    },
  );

  test('an encrypted chain needs its password to restore', () async {
    await newService().backupIncremental(
      target,
      resolveChain: newChain('secret'),
    );
    final pack = remote.namesEndingWith('.pack').single;
    final packFile = File(p.join(fixture.temporary.path, 'enc.pack'))
      ..writeAsBytesSync(remote.files[pack]!);
    expect(await BackupArchiveIO.isPasswordProtected(packFile.path), isTrue);

    // 另一台设备：没有缓存，也没有记住的密码。
    fixture.documents = await Directory(
      p.join(fixture.root.path, 'other_device'),
    ).create();
    final service = newService();
    final snapshot = await latestSnapshot(service);
    for (final password in [null, 'wrong']) {
      await expectLater(
        service.openIncrementalSnapshot(target, snapshot, password: password),
        throwsA(isA<CloudIncrementalPasswordException>()),
      );
    }
    final opened = await service.openIncrementalSnapshot(
      target,
      snapshot,
      password: 'secret',
    );
    await opened.dispose();
  });

  test(
    'opening an encrypted incremental preview leaves no plaintext snapshot on disk',
    () async {
      const secretTitle = 'confidential-preview-title-98765';
      await fixture.database.createDiary(
        title: secretTitle,
        contentDocJson: '[{"insert":"$secretTitle\\n"}]',
        contentText: secretTitle,
        metadataJson: '{}',
      );
      await newService().backupIncremental(
        target,
        resolveChain: newChain('secret'),
      );
      final service = newService();
      final snapshot = await latestSnapshot(service);
      final opened = await service.openIncrementalSnapshot(
        target,
        snapshot,
        password: 'secret',
      );
      addTearDown(opened.dispose);

      // 确认恢复前，临时目录中只保留原始加密归档，不得落盘明文 JSON。
      final tempFiles = fixture.temporary
          .listSync(recursive: true)
          .whereType<File>()
          .toList();
      for (final file in tempFiles) {
        expect(p.basename(file.path), isNot('backup_payload.json'));
        final rawText = latin1.decode(await file.readAsBytes());
        expect(rawText, isNot(contains(secretTitle)));
      }

      // 确认后再恢复，仍可从本地密文归档流式解出完整数据。
      await service.restoreIncremental(
        target,
        opened,
        mode: BackupImportMode.replaceAll,
      );
      final diaries = await fixture.database.watchAllActiveDiaries().first;
      expect(diaries.any((d) => d.diary.title == secretTitle), isTrue);
    },
  );

  test(
    'restore rejects a cached snapshot archive tampered with after preview',
    () async {
      await fixture.database.createDiary(
        title: 'original-snapshot',
        contentDocJson: '[{"insert":"original\\n"}]',
        contentText: 'original',
        metadataJson: '{}',
      );
      final service = newService();
      await service.backupIncremental(target, resolveChain: newChain('secret'));
      final firstSnapshot = await latestSnapshot(service);

      await fixture.database.createDiary(
        title: 'second-snapshot',
        contentDocJson: '[{"insert":"second\\n"}]',
        contentText: 'second',
        metadataJson: '{}',
      );
      now = now.add(const Duration(seconds: 1));
      await service.backupIncremental(target);
      final secondSnapshot = await latestSnapshot(service);

      final opened = await service.openIncrementalSnapshot(
        target,
        firstSnapshot,
        password: 'secret',
      );
      addTearDown(opened.dispose);

      // 模拟预览确认期间本地暂存的 .snap 归档被替换为另一份可正常解压的归档。
      final cachedSnap = fixture.temporary
          .listSync(recursive: true)
          .whereType<File>()
          .firstWhere((f) => f.path.endsWith('.snap'));
      await cachedSnap.writeAsBytes(
        remote.files[secondSnapshot.snapshot!.fileName]!,
        flush: true,
      );

      await expectLater(
        service.restoreIncremental(
          target,
          opened,
          mode: BackupImportMode.replaceAll,
        ),
        throwsFormatException,
      );
    },
  );

  test(
    'an interrupted first backup reuses the packs it already uploaded',
    () async {
      final service = newService();
      remote.beforeUpload = (name) {
        if (name.endsWith('.snap')) {
          throw const CloudBackupException(CloudBackupFailure.storageFull);
        }
      };
      await expectLater(
        service.backupIncremental(target, resolveChain: newChain()),
        throwsA(isA<CloudBackupException>()),
      );
      expect(remote.namesEndingWith('.pack'), hasLength(1));
      expect(remote.namesEndingWith('.idx'), isEmpty);
      remote.beforeUpload = null;
      final before = remote.uploads.length;

      final result = await service.backupIncremental(target);

      expect(result.outcome, CloudIncrementalBackupOutcome.uploaded);
      expect(
        remote.uploads.sublist(before).where((name) => name.endsWith('.pack')),
        isEmpty,
      );
      expect(remote.namesEndingWith('.idx'), hasLength(1));
    },
  );

  test('rate limited uploads are retried with back-off', () async {
    var failures = 1;
    remote.beforeUpload = (name) {
      if (name.endsWith('.pack') && failures-- > 0) {
        throw const CloudBackupException(CloudBackupFailure.rateLimited);
      }
    };

    final result = await newService().backupIncremental(
      target,
      resolveChain: newChain(),
    );

    expect(result.outcome, CloudIncrementalBackupOutcome.uploaded);
    expect(sleeps, [cloudRetryDelays.first]);
    // 重试换了新文件名；失败的那次没有落地，网盘上只有一个包。
    expect(remote.namesEndingWith('.pack'), hasLength(1));
  });

  test('resuming after the grace period uploads a new pack', () async {
    final service = newService();
    remote.beforeUpload = (name) {
      if (name.endsWith('.idx')) {
        throw const CloudBackupException(CloudBackupFailure.storageFull);
      }
    };
    await expectLater(
      service.backupIncremental(target, resolveChain: newChain()),
      throwsException,
    );
    final oldPack = remote.namesEndingWith('.pack').single;
    remote.beforeUpload = null;
    now = now.add(incrementalPruneGrace);

    await service.backupIncremental(target);

    expect(remote.deletes, contains(oldPack));
    expect(remote.namesEndingWith('.pack').single, isNot(oldPack));
  });

  test('cleanup sees an index another device commits during upload', () async {
    final service = newService();
    await service.backupIncremental(target, resolveChain: newChain());
    final other = await latestSnapshot(service);
    final pack = remote.namesEndingWith('.pack').single;
    final indexBytes = remote.files.remove(other.index.fileName)!;
    now = now.add(const Duration(days: 2));
    remote.beforeUpload = (name) {
      if (name.endsWith('.snap')) {
        remote.files[other.index.fileName] = indexBytes;
      }
    };

    await service.backupIncremental(target);

    expect(remote.files, contains(pack));
    expect(remote.files, contains(other.index.fileName));
  });

  test(
    'an unchanged manual backup prunes using a fresh reference list',
    () async {
      final service = newService();
      await service.backupIncremental(target, resolveChain: newChain());
      final snap = await latestSnapshot(service);
      final existing = remote.files[snap.index.fileName]!;
      final pack = remote.namesEndingWith('.pack').single;
      for (var i = 1; i <= 10; i++) {
        final stem = incrementalSnapshotStem(
          now.subtract(Duration(days: i)),
          snap.chain,
          i.toRadixString(16).padLeft(16, '0'),
        );
        remote.files['$stem.idx'] = existing;
        remote.files['$stem.snap'] = remote.files[snap.snapshot!.fileName]!;
      }
      await targets.updateOptions(
        target.id,
        (options) => options.copyWith(keepSnapshots: 10),
      );
      final listsBefore = remote.listCalls;
      final result = await service.backupIncremental(target);
      expect(result.outcome, CloudIncrementalBackupOutcome.unchanged);
      expect(remote.listCalls, greaterThanOrEqualTo(listsBefore + 2));
      expect(remote.namesEndingWith('.idx'), hasLength(10));
      expect(remote.files, contains(pack));
    },
  );

  test(
    'deleting the last successful index makes automatic backup check remotely',
    () async {
      final service = newService();
      await service.backupIncremental(target, resolveChain: newChain());
      await targets.updateOptions(
        target.id,
        (options) => options.copyWith(autoBackup: true),
      );
      await service.deleteIncrementalSnapshot(
        target,
        await latestSnapshot(service),
      );
      expect(
        (await service.readTargetState(target.id)).lastFingerprint,
        isNull,
      );
      final status = await service.runAutoBackup(target.id);
      expect(status?.outcome, CloudAutoBackupOutcome.uploaded);
      expect(remote.namesEndingWith('.idx'), hasLength(1));
    },
  );

  test(
    'deleting a backup removes packs only it used, after the grace period',
    () async {
      final service = newService();
      await service.backupIncremental(target, resolveChain: newChain());
      final firstPack = remote.namesEndingWith('.pack').single;
      now = now.add(const Duration(days: 1));
      await addImage('only_second.jpg', [9, 9, 9]);
      await service.backupIncremental(target);
      final secondPack = remote
          .namesEndingWith('.pack')
          .firstWhere((name) => name != firstPack);
      final second = await latestSnapshot(service);

      now = now.add(const Duration(days: 2));
      await service.deleteIncrementalSnapshot(target, second);

      expect(remote.files.containsKey(second.index.fileName), isFalse);
      expect(remote.files.containsKey(second.snapshot!.fileName), isFalse);
      expect(remote.files.containsKey(secondPack), isFalse);
      expect(remote.files.containsKey(firstPack), isTrue);
      expect(
        (await service.listBackups(target)).incremental.snapshots,
        hasLength(1),
      );
    },
  );

  test('automatic backup runs only when due and stays quiet', () async {
    final service = newService(autoUploadLimit: 16);
    expect(await service.runAutoBackup(target.id), isNull);
    await service.backupIncremental(target, resolveChain: newChain());
    await targets.updateOptions(
      target.id,
      (options) => options.copyWith(autoBackup: true),
    );

    now = now.add(const Duration(hours: 1));
    expect(await service.runAutoBackup(target.id), isNull);

    now = now.add(const Duration(days: 1));
    final listsBefore = remote.listCalls;
    final unchanged = await service.runAutoBackup(target.id);
    expect(unchanged!.outcome, CloudAutoBackupOutcome.unchanged);
    // 指纹没变：不联网。
    expect(remote.listCalls, listsBefore);

    now = now.add(const Duration(days: 1));
    await addImage('large.jpg', List<int>.filled(64, 7));
    final tooLarge = await service.runAutoBackup(target.id);
    expect(tooLarge!.outcome, CloudAutoBackupOutcome.needsManual);
    expect(tooLarge.bytes, greaterThan(64));
    expect(remote.namesEndingWith('.idx'), hasLength(1));

    now = now.add(const Duration(hours: 2));
    expect(await service.runAutoBackup(target.id), isNull);
    final state = await service.readTargetState(target.id);
    expect(state.lastAuto!.outcome, CloudAutoBackupOutcome.needsManual);
  });

  test('an automatic backup budgets metadata even without new media', () async {
    final service = newService(autoUploadLimit: 16);
    await service.backupIncremental(target, resolveChain: newChain());
    await targets.updateOptions(
      target.id,
      (options) => options.copyWith(autoBackup: true),
    );
    await fixture.database.createDiary(
      title: 'only metadata',
      contentDocJson: '[]',
      contentText: '',
      metadataJson: '{}',
    );
    now = now.add(const Duration(days: 1));
    final uploads = remote.uploads.length;
    final result = await service.runAutoBackup(target.id);
    expect(result?.outcome, CloudAutoBackupOutcome.needsManual);
    expect(remote.uploads, hasLength(uploads));
  });

  test(
    'a failing automatic backup is recorded and retried after an hour',
    () async {
      final service = newService();
      await service.backupIncremental(target, resolveChain: newChain());
      await targets.updateOptions(
        target.id,
        (options) => options.copyWith(autoBackup: true),
      );
      await addImage('new.jpg', [1, 2, 3]);
      remote.beforeUpload = (_) =>
          throw const CloudBackupException(CloudBackupFailure.sessionExpired);

      now = now.add(const Duration(days: 2));
      final failed = await service.runAutoBackup(target.id);
      expect(failed!.outcome, CloudAutoBackupOutcome.failed);
      expect(failed.failure, CloudBackupFailure.sessionExpired);

      now = now.add(const Duration(minutes: 30));
      expect(await service.runAutoBackup(target.id), isNull);
      remote.beforeUpload = null;
      now = now.add(const Duration(minutes: 31));
      final retried = await service.runAutoBackup(target.id);
      expect(retried!.outcome, CloudAutoBackupOutcome.uploaded);
    },
  );

  test('a cancelled chain choice uploads nothing', () async {
    final result = await newService().backupIncremental(
      target,
      resolveChain: (_) async => null,
    );

    expect(result.outcome, CloudIncrementalBackupOutcome.cancelled);
    expect(remote.uploads, isEmpty);
    expect(targets.targetById(target.id)!.options.hasChain, isFalse);
  });

  test(
    'a second device can continue an encrypted chain after verifying',
    () async {
      await newService().backupIncremental(
        target,
        resolveChain: newChain('secret'),
      );
      await targets.updateOptions(
        target.id,
        (options) => options.withoutChain(),
      );
      final service = newService();
      final before = remote.uploads.length;
      bool? encrypted;
      final verified = <String, bool>{};

      final result = await service.backupIncremental(
        target,
        resolveChain: (context) async {
          encrypted = await context.isExistingEncrypted();
          for (final password in ['wrong', 'secret']) {
            verified[password] = await context.verify(password);
          }
          return CloudIncrementalChainChoice(
            chain: context.existingChain!,
            password: 'secret',
          );
        },
      );

      expect(encrypted, isTrue);
      expect(verified, {'wrong': false, 'secret': true});
      expect(result.outcome, CloudIncrementalBackupOutcome.unchanged);
      expect(remote.uploads, hasLength(before));
    },
  );

  test(
    'manual backup creates a self-contained snapshot instead of reusing packs from an evicted restore point',
    () async {
      final service = newService();
      await service.backupIncremental(target, resolveChain: newChain());
      final snapA = await latestSnapshot(service);
      final packA = remote.namesEndingWith('.pack').single;
      const chainB = 'bbbbbbbb';
      for (var i = 1; i <= 10; i++) {
        final stemB = incrementalSnapshotStem(
          now.add(Duration(minutes: i)),
          chainB,
          i.toRadixString(16).padLeft(16, '0'),
        );
        remote.files['$stemB.idx'] = const [1];
        remote.files['$stemB.snap'] = const [1];
      }
      await targets.updateOptions(
        target.id,
        (options) => options.copyWith(keepSnapshots: 10),
      );
      // 超过 24 小时宽限期：另一台设备随时可回收已跌出保留窗口的 snapA 与 packA。
      now = now.add(const Duration(days: 2));
      remote.beforeUpload = (name) {
        if (name.endsWith('.snap')) {
          remote.files
            ..remove(snapA.index.fileName)
            ..remove(snapA.snapshot!.fileName)
            ..remove(packA);
        }
      };
      final uploadsBefore = remote.uploads.length;

      final result = await service.backupIncremental(target);

      expect(result.outcome, CloudIncrementalBackupOutcome.uploaded);
      final newPacks = remote.uploads
          .sublist(uploadsBefore)
          .where((name) => name.endsWith('.pack'))
          .toList();
      expect(newPacks, hasLength(1));
      expect(newPacks.single, isNot(packA));

      final listing = (await service.listBackups(target)).incremental;
      expect(listing.snapshots, hasLength(10));
      final newestA = listing.latestOf(snapA.chain);
      expect(newestA, isNotNull);
      expect(newestA!.stem, isNot(snapA.stem));

      // 即使 snapA 与 packA 已被另一台设备并发回收，新快照仍可在新设备上完整恢复。
      final expectedMedia = {
        for (final entry in fixture.originalMedia.entries)
          p.relative(entry.key, from: fixture.documents.path): entry.value,
      };
      fixture.documents = await Directory(
        p.join(fixture.root.path, 'fresh_after_eviction_race'),
      ).create();
      final freshService = newService();
      final opened = await freshService.openIncrementalSnapshot(
        target,
        newestA,
        password: null,
      );
      addTearDown(opened.dispose);
      expect(opened.index.packNames, {newPacks.single});
      await freshService.restoreIncremental(
        target,
        opened,
        mode: BackupImportMode.replaceAll,
      );
      for (final MapEntry(key: relative, value: bytes)
          in expectedMedia.entries) {
        expect(
          await File(p.join(fixture.documents.path, relative)).readAsBytes(),
          bytes,
          reason: relative,
        );
      }
    },
  );

  test(
    'skips pruning when the newly committed index is not yet visible in listFiles',
    () async {
      final service = newService();
      await service.backupIncremental(target, resolveChain: newChain());
      final first = await latestSnapshot(service);
      final firstPack = remote.namesEndingWith('.pack').single;
      // 9 份另一条链的较新快照：加上 first 刚好 10 份，first 仍在保留窗口内。
      const chainB = 'bbbbbbbb';
      for (var i = 1; i <= 9; i++) {
        final stemB = incrementalSnapshotStem(
          now.add(Duration(minutes: i)),
          chainB,
          i.toRadixString(16).padLeft(16, '0'),
        );
        remote.files['$stemB.idx'] = const [1];
        remote.files['$stemB.snap'] = const [1];
      }
      await targets.updateOptions(
        target.id,
        (options) => options.copyWith(keepSnapshots: 10),
      );
      await fixture.database.createDiary(
        title: 'reuses firstPack',
        contentDocJson: '[]',
        contentText: '',
        metadataJson: '{}',
      );
      now = now.add(const Duration(days: 2));

      String? committedIdx;
      remote.beforeUpload = (name) {
        if (name.endsWith('.idx')) committedIdx = name;
      };
      final listsBefore = remote.listCalls;
      remote.beforeListFiles = (call) {
        if (call == listsBefore + 2) {
          // 清理刷新清单时：链 B 并发多了一份快照把 first 挤出窗口，且网盘
          // 列表（最终一致）尚未返回刚刚上传的 committedIdx。
          final stemB10 = incrementalSnapshotStem(
            now.subtract(const Duration(minutes: 1)),
            chainB,
            '000000000000000a',
          );
          remote.files['$stemB10.idx'] = const [1];
          remote.files['$stemB10.snap'] = const [1];
        }
      };
      remote.isVisibleInList = (call, fileName) =>
          !(call == listsBefore + 2 && fileName == committedIdx);

      final result = await service.backupIncremental(target);

      expect(result.outcome, CloudIncrementalBackupOutcome.uploaded);
      expect(committedIdx, isNotNull);
      // 因为清单还没看到新索引，清理必须跳过：旧索引和被复用的 firstPack 均保留。
      expect(remote.deletes, isEmpty);
      expect(remote.files, contains(first.index.fileName));
      expect(remote.files, contains(firstPack));

      // 本地缓存的新索引也未被误清，新索引可见后可正常打开并恢复。
      final local = await service.localState();
      expect(
        await local.cachedIndex(target.id, committedIdx!, password: null),
        isNotNull,
      );
      remote.isVisibleInList = null;
      remote.beforeListFiles = null;
      final latest = (await service.listBackups(
        target,
      )).incremental.latestOf(first.chain)!;
      expect(latest.index.fileName, committedIdx);
      final opened = await service.openIncrementalSnapshot(
        target,
        latest,
        password: null,
      );
      addTearDown(opened.dispose);
      expect(opened.index.packNames, {firstPack});
    },
  );

  test(
    'unchanged manual backup protects its confirmed snapshot from a concurrent push-out',
    () async {
      final service = newService();
      await service.backupIncremental(target, resolveChain: newChain());
      final snapA = await latestSnapshot(service);
      final packA = remote.namesEndingWith('.pack').single;
      const chainB = 'bbbbbbbb';
      for (var i = 1; i <= 9; i++) {
        final stemB = incrementalSnapshotStem(
          now.add(Duration(minutes: i)),
          chainB,
          i.toRadixString(16).padLeft(16, '0'),
        );
        remote.files['$stemB.idx'] = const [1];
        remote.files['$stemB.snap'] = const [1];
      }
      await targets.updateOptions(
        target.id,
        (options) => options.copyWith(keepSnapshots: 10),
      );
      final listBefore = remote.listCalls;
      remote.beforeListFiles = (call) {
        if (call == listBefore + 2) {
          // 清理刷新清单时另一条链并发写入第 10 份更新的快照。
          final stemB10 = incrementalSnapshotStem(
            now.add(const Duration(minutes: 10)),
            chainB,
            '000000000000000a',
          );
          remote.files['$stemB10.idx'] = const [1];
          remote.files['$stemB10.snap'] = const [1];
        }
      };

      final result = await service.backupIncremental(target);

      expect(result.outcome, CloudIncrementalBackupOutcome.unchanged);
      expect(remote.files, contains(snapA.index.fileName));
      expect(remote.files, contains(snapA.snapshot!.fileName));
      expect(remote.files, contains(packA));
    },
  );

  test(
    'migrating from legacy packs moves media into the new namespace so old clients cannot delete it',
    () async {
      final service = newService();
      await service.backupIncremental(target, resolveChain: newChain());
      final initial = await latestSnapshot(service);
      final newPackName = remote.namesEndingWith('.pack').single;
      final openedInitial = await service.openIncrementalSnapshot(
        target,
        initial,
        password: null,
      );
      final initialIndex = openedInitial.index;
      await openedInitial.dispose();

      // 把远端改写成旧版客户端留下的旧格式快照、索引与媒体包。
      final legacyPack =
          'jotsy_pack_${initial.chain}_20261101100000_01234567.pack';
      final legacyStem = 'jotsy_inc_20261101_100000_${initial.chain}';
      final legacyIndex = IncrementalIndex(
        chain: initialIndex.chain,
        createdAt: initialIndex.createdAt,
        encrypted: false,
        payloadSha256: initialIndex.payloadSha256,
        snapshotSize: initialIndex.snapshotSize,
        media: initialIndex.media,
        packs: {for (final hash in initialIndex.packs.keys) hash: legacyPack},
      );
      final legacyIndexJson = File(
        p.join(fixture.temporary.path, incrementalIndexEntryName),
      )..writeAsStringSync(legacyIndex.encode(), flush: true);
      final legacyIndexZip = File(
        p.join(fixture.temporary.path, '$legacyStem.idx'),
      );
      await BackupArchiveIO.encodeEntries([
        (incrementalIndexEntryName, legacyIndexJson.path),
      ], outputZipPath: legacyIndexZip.path);

      final packBytes = remote.files[newPackName]!;
      final snapBytes = remote.files[initial.snapshot!.fileName]!;
      remote.files
        ..clear()
        ..[legacyPack] = packBytes
        ..['$legacyStem.snap'] = snapBytes
        ..['$legacyStem.idx'] = await legacyIndexZip.readAsBytes();
      final legacyTime = now.subtract(const Duration(days: 2));
      remote.updatedTimes
        ..[legacyPack] = legacyTime
        ..['$legacyStem.snap'] = legacyTime
        ..['$legacyStem.idx'] = legacyTime;

      // 仅改正文、不新增媒体：新版提交不得继续依赖旧格式媒体包。
      await fixture.database.createDiary(
        title: 'after upgrade',
        contentDocJson: '[]',
        contentText: '',
        metadataJson: '{}',
      );
      now = now.add(const Duration(hours: 1));
      final result = await service.backupIncremental(target);
      expect(result.outcome, CloudIncrementalBackupOutcome.uploaded);

      final latest = await latestSnapshot(service);
      expect(latest.usesCurrentFormat, isTrue);
      final openedLatest = await service.openIncrementalSnapshot(
        target,
        latest,
        password: null,
      );
      addTearDown(openedLatest.dispose);
      expect(openedLatest.index.packNames, isNot(contains(legacyPack)));
      for (final packName in openedLatest.index.packNames) {
        expect(IncrementalFileName.parse(packName)?.hasUtcTime, isTrue);
      }

      // 模拟旧客户端删除最后一份旧快照并回收旧格式媒体包。
      remote.files
        ..remove('$legacyStem.idx')
        ..remove('$legacyStem.snap')
        ..remove(legacyPack);

      // 全部设备升级后，新版快照依然可以完整恢复。
      final expectedMedia = {
        for (final entry in fixture.originalMedia.entries)
          p.relative(entry.key, from: fixture.documents.path): entry.value,
      };
      fixture.documents = await Directory(
        p.join(fixture.root.path, 'after_old_client_prune'),
      ).create();
      final freshService = newService();
      await freshService.restoreIncremental(
        target,
        openedLatest,
        mode: BackupImportMode.replaceAll,
      );
      for (final MapEntry(key: relative, value: bytes)
          in expectedMedia.entries) {
        expect(
          await File(p.join(fixture.documents.path, relative)).readAsBytes(),
          bytes,
          reason: relative,
        );
      }
    },
  );

  test(
    'interleaved old-client commits still reuse the latest new-namespace packs',
    () async {
      final service = newService();
      await service.backupIncremental(target, resolveChain: newChain());
      final newSnap = await latestSnapshot(service);
      final newPack = remote.namesEndingWith('.pack').single;
      final openedNew = await service.openIncrementalSnapshot(
        target,
        newSnap,
        password: null,
      );
      final newIndex = openedNew.index;
      await openedNew.dispose();

      // 模拟旧客户端在之后写入一份更新的旧格式快照（引用旧格式包）。
      final legacyPack =
          'jotsy_pack_${newSnap.chain}_20261103110000_abcdef01.pack';
      final legacyStem = 'jotsy_inc_20261103_110000_${newSnap.chain}';
      final legacyIndex = IncrementalIndex(
        chain: newIndex.chain,
        createdAt: newIndex.createdAt,
        encrypted: false,
        payloadSha256: newIndex.payloadSha256,
        snapshotSize: newIndex.snapshotSize,
        media: newIndex.media,
        packs: {for (final hash in newIndex.packs.keys) hash: legacyPack},
      );
      final legacyIndexJson = File(
        p.join(
          fixture.temporary.path,
          'interleaved_$incrementalIndexEntryName',
        ),
      )..writeAsStringSync(legacyIndex.encode(), flush: true);
      final legacyIndexZip = File(
        p.join(fixture.temporary.path, 'interleaved_$legacyStem.idx'),
      );
      await BackupArchiveIO.encodeEntries([
        (incrementalIndexEntryName, legacyIndexJson.path),
      ], outputZipPath: legacyIndexZip.path);
      final legacyTime = now.add(const Duration(minutes: 30));
      remote.files[legacyPack] = remote.files[newPack]!;
      remote.files['$legacyStem.snap'] =
          remote.files[newSnap.snapshot!.fileName]!;
      remote.files['$legacyStem.idx'] = await legacyIndexZip.readAsBytes();
      remote.updatedTimes[legacyPack] = legacyTime;
      remote.updatedTimes['$legacyStem.snap'] = legacyTime;
      remote.updatedTimes['$legacyStem.idx'] = legacyTime;

      await fixture.database.createDiary(
        title: 'next new commit',
        contentDocJson: '[]',
        contentText: '',
        metadataJson: '{}',
      );
      now = now.add(const Duration(hours: 1));
      final uploadsBefore = remote.uploads.length;

      final result = await service.backupIncremental(target);

      expect(result.outcome, CloudIncrementalBackupOutcome.uploaded);
      expect(
        remote.uploads
            .sublist(uploadsBefore)
            .where((name) => name.endsWith('.pack')),
        isEmpty,
      );
      final latest = await latestSnapshot(service);
      final openedLatest = await service.openIncrementalSnapshot(
        target,
        latest,
        password: null,
      );
      addTearDown(openedLatest.dispose);
      expect(openedLatest.index.packNames, {newPack});
    },
  );

  test('resuming after upgrade does not reuse a legacy pending pack', () async {
    final service = newService();
    await service.backupIncremental(target, resolveChain: newChain());
    final initial = await latestSnapshot(service);
    final opened = await service.openIncrementalSnapshot(
      target,
      initial,
      password: null,
    );
    final hashes = opened.index.packs.keys.toList();
    await opened.dispose();

    // 模拟旧客户端上传了一半的旧格式续传包，尚未提交任何索引。
    final legacyPack =
        'jotsy_pack_${initial.chain}_20261103100000_01234567.pack';
    final packBytes = remote.files[remote.namesEndingWith('.pack').single]!;
    remote.files
      ..clear()
      ..[legacyPack] = packBytes;
    remote.updatedTimes[legacyPack] = now;
    final local = await service.localState();
    await local.write(
      target.id,
      CloudBackupTargetState(pendingPacks: {legacyPack: hashes}),
    );

    final result = await service.backupIncremental(target);

    expect(result.outcome, CloudIncrementalBackupOutcome.uploaded);
    final latest = await latestSnapshot(service);
    final openedLatest = await service.openIncrementalSnapshot(
      target,
      latest,
      password: null,
    );
    addTearDown(openedLatest.dispose);
    expect(openedLatest.index.packNames, isNot(contains(legacyPack)));
    for (final packName in openedLatest.index.packNames) {
      expect(IncrementalFileName.parse(packName)?.hasUtcTime, isTrue);
    }
  });

  test(
    'upload timestamps are stamped when each file actually uploads',
    () async {
      final service = newService();
      final sleepUntil = now.add(const Duration(hours: 25));

      final result = await service.backupIncremental(
        target,
        resolveChain: newChain(),
        onPhase: (phase) {
          // 模拟打包后、开始上传前设备休眠 25 小时。
          if (phase == CloudIncrementalPhase.uploading) {
            now = sleepUntil;
          }
        },
      );

      expect(result.outcome, CloudIncrementalBackupOutcome.uploaded);
      final pack = IncrementalFileName.parse(
        remote.namesEndingWith('.pack').single,
      )!;
      final snap = IncrementalFileName.parse(
        remote.namesEndingWith('.snap').single,
      )!;
      final idx = IncrementalFileName.parse(
        remote.namesEndingWith('.idx').single,
      )!;
      expect(pack.time, sleepUntil.toUtc());
      expect(snap.time, sleepUntil.toUtc());
      expect(idx.time, sleepUntil.toUtc());
    },
  );

  test(
    'aborts commit when a pack uploaded in the same run passes the grace period',
    () async {
      final service = newService();
      remote.beforeUpload = (name) {
        if (name.endsWith('.pack')) {
          // 上传完这个包后推进 24 小时，模拟大备份跨天。
          now = now.add(incrementalPruneGrace);
        }
      };

      await expectLater(
        service.backupIncremental(target, resolveChain: newChain()),
        throwsA(
          isA<CloudBackupException>().having(
            (error) => error.failure,
            'failure',
            CloudBackupFailure.notFound,
          ),
        ),
      );
      expect(remote.namesEndingWith('.pack'), hasLength(1));
      expect(remote.namesEndingWith('.snap'), isEmpty);
      expect(remote.namesEndingWith('.idx'), isEmpty);
    },
  );

  test(
    'aborts commit when the uploaded snapshot passes the grace period before index upload',
    () async {
      final service = newService();
      await service.backupIncremental(target, resolveChain: newChain());
      await fixture.database.createDiary(
        title: 'slow snap to idx',
        contentDocJson: '[]',
        contentText: '',
        metadataJson: '{}',
      );
      now = now.add(const Duration(minutes: 1));
      remote.beforeUpload = (name) {
        if (name.endsWith('.snap')) {
          now = now.add(incrementalPruneGrace);
        }
      };

      await expectLater(
        service.backupIncremental(target),
        throwsA(
          isA<CloudBackupException>().having(
            (error) => error.failure,
            'failure',
            CloudBackupFailure.notFound,
          ),
        ),
      );
      expect(remote.namesEndingWith('.idx'), hasLength(1));
      expect(remote.namesEndingWith('.snap'), hasLength(2));
    },
  );

  test(
    'restore rejects an unverified OAuth target that was re-authorized during preview',
    () async {
      final service = newService();
      await service.backupIncremental(target, resolveChain: newChain());
      final opened = await service.openIncrementalSnapshot(
        target,
        await latestSnapshot(service),
        password: null,
      );
      addTearDown(opened.dispose);

      // 模拟预检期间重新授权，且 fetchAccount 失败导致仍无稳定账号 ID。
      await service.completeAuthorization(
        kind: CloudBackupKind.googleDrive,
        token: const CloudOAuthToken(accessToken: 'different-account'),
        existing: target,
      );

      await expectLater(
        service.restoreIncremental(
          target,
          opened,
          mode: BackupImportMode.replaceAll,
        ),
        throwsA(
          isA<CloudBackupException>().having(
            (error) => error.failure,
            'failure',
            CloudBackupFailure.notFound,
          ),
        ),
      );
    },
  );

  test(
    'token refresh on a re-authorized unverified OAuth target does not fail restore preview',
    () async {
      final drive = _RotatingDrive(remote);
      final service = newService(drive: drive);
      final staleBeforeReauth = targets.targetById(target.id)!;

      // 重新授权后 fetchAccount 返回 null：destinationVersion 升至 1。
      final reauthorized = await service.completeAuthorization(
        kind: CloudBackupKind.googleDrive,
        token: const CloudOAuthToken(accessToken: 'a1', refreshToken: 'r1'),
        existing: staleBeforeReauth,
      );
      expect(reauthorized.destinationVersion, 1);

      await service.backupIncremental(reauthorized, resolveChain: newChain());
      final snapshot = await latestSnapshot(service);

      // 模拟自动备份在持有位置锁期间刷新并落盘了新令牌，而恢复调用方手里仍是
      // 刷新前读取的同版本 target。
      await targets.updateConfig(
        reauthorized.id,
        (config) => <String, Object?>{
          ...config,
          'token': const CloudOAuthToken(
            accessToken: 'a2',
            refreshToken: 'r2',
          ).toJson(),
        },
      );

      // 重新授权前的旧版本 target 仍必须被拒绝。
      await expectLater(
        service.openIncrementalSnapshot(
          staleBeforeReauth,
          snapshot,
          password: null,
        ),
        throwsA(
          isA<CloudBackupException>().having(
            (error) => error.failure,
            'failure',
            CloudBackupFailure.notFound,
          ),
        ),
      );

      // 同一目的地版本下仅刷新令牌：预检与恢复必须成功并使用最新令牌。
      final opened = await service.openIncrementalSnapshot(
        reauthorized,
        snapshot,
        password: null,
      );
      addTearDown(opened.dispose);
      expect(drive.session.token.refreshToken, 'r2');

      await service.restoreIncremental(
        reauthorized,
        opened,
        mode: BackupImportMode.replaceAll,
      );
      expect(drive.session.token.refreshToken, 'r2');
    },
  );
}
