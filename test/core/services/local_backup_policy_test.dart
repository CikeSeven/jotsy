import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/services/cloud_backup_incremental_state.dart';
import 'package:node_diary/core/services/cloud_backup_models.dart';
import 'package:node_diary/core/services/local_backup_models.dart';
import 'package:node_diary/core/services/local_backup_policy.dart';
import 'package:path/path.dart' as p;

void main() {
  group('LocalBackupModels JSON codec', () {
    test('LocalBackupOptions encodes sparsely and parses tolerantly', () {
      const defaults = LocalBackupOptions();
      expect(defaults.toJson(), isEmpty);

      final custom = const LocalBackupOptions(
        mode: LocalBackupMode.fullZip,
        keepCount: 100,
        autoBackup: true,
        autoInterval: LocalAutoBackupInterval.onChange,
        pruneFullZips: false,
      ).withChain('a1b2c3d4', 'secret').withFullZipPassword('zip-pass');

      final roundtrip = LocalBackupOptions.fromJson(custom.toJson());
      expect(roundtrip.mode, LocalBackupMode.fullZip);
      expect(roundtrip.keepCount, 100);
      expect(roundtrip.autoBackup, isTrue);
      expect(roundtrip.autoInterval, LocalAutoBackupInterval.onChange);
      expect(roundtrip.pruneFullZips, isFalse);
      expect(roundtrip.chain, 'a1b2c3d4');
      expect(roundtrip.chainPassword, 'secret');
      expect(roundtrip.fullZipPassword, 'zip-pass');
      expect(roundtrip.isIncrementalEncrypted, isTrue);
      expect(roundtrip.isFullZipEncrypted, isTrue);

      final malformed = LocalBackupOptions.fromJson(<String, Object?>{
        'mode': 'unknown',
        'keep': 999,
        'auto': 'yes',
        'interval': 'hourly',
        'chain': 'NOT_HEX!',
        'chainPassword': 'pwd',
        'minFreeSpaceBytes': -5,
      });
      expect(malformed.mode, LocalBackupMode.incremental);
      expect(malformed.keepCount, LocalBackupOptions.defaultKeepCount);
      expect(malformed.autoBackup, isFalse);
      expect(malformed.autoInterval, LocalAutoBackupInterval.daily);
      expect(malformed.hasChain, isFalse);
      expect(
        malformed.minFreeSpaceBytes,
        LocalBackupOptions.defaultMinFreeSpaceBytes,
      );
    });

    test('LocalBackupTarget encodeList/decodeList skips corrupt entries', () {
      final t1 = LocalBackupTarget.create(
        name: 'SD Card',
        storageKind: LocalBackupStorageKind.androidSafTree,
        location: 'content://tree/1',
        displayPath: 'SD/Jotsy',
        now: DateTime.utc(2026, 5, 1, 12, 0),
      );
      final encoded = LocalBackupTarget.encodeList(<LocalBackupTarget>[t1]);
      final decoded = LocalBackupTarget.decodeList(encoded);
      expect(decoded, hasLength(1));
      expect(decoded.single.id, t1.id);
      expect(decoded.single.name, 'SD Card');
      expect(decoded.single.storageKind, LocalBackupStorageKind.androidSafTree);
      expect(decoded.single.sameDestinationAs(t1), isTrue);

      final mixed = LocalBackupTarget.decodeList(
        '[{"id":"","kind":"x"},'
        '{"id":"local_1","storageKind":"directory_path","location":"/tmp/b"},'
        '42]',
      );
      expect(mixed, hasLength(1));
      expect(mixed.single.location, '/tmp/b');
      expect(mixed.single.name, '/tmp/b');
      expect(LocalBackupTarget.decodeList('{broken'), isEmpty);
    });
  });

  group('validateLocalBackupPath', () {
    test('rejects unsafe paths and accepts valid external folder', () {
      final root = Directory.systemTemp.createTempSync('local_policy_test_');
      addTearDown(() => root.deleteSync(recursive: true));
      final dataRoot = p.join(root.path, 'jotsy_data');
      final exeDir = Directory(p.join(root.path, 'app_bin'))..createSync();
      final backupDir = p.join(root.path, 'my_backups');

      expect(
        validateLocalBackupPath('', dataRootPath: dataRoot),
        LocalBackupFailure.invalidPath,
      );
      expect(
        validateLocalBackupPath('relative/backups', dataRootPath: dataRoot),
        LocalBackupFailure.invalidPath,
      );
      expect(
        validateLocalBackupPath(
          p.rootPrefix(root.path),
          dataRootPath: dataRoot,
        ),
        LocalBackupFailure.invalidPath,
      );
      expect(
        validateLocalBackupPath(dataRoot, dataRootPath: dataRoot),
        LocalBackupFailure.invalidPath,
      );
      expect(
        validateLocalBackupPath(
          p.join(dataRoot, 'diary_images'),
          dataRootPath: dataRoot,
        ),
        LocalBackupFailure.invalidPath,
      );
      expect(
        validateLocalBackupPath(
          p.join(exeDir.path, 'data', 'nested'),
          dataRootPath: dataRoot,
          executableDirectory: exeDir,
        ),
        LocalBackupFailure.invalidPath,
      );
      expect(
        validateLocalBackupPath(
          backupDir,
          dataRootPath: dataRoot,
          executableDirectory: exeDir,
        ),
        isNull,
      );
    });
  });

  group('isLocalAutoBackupDue', () {
    final now = DateTime.utc(2026, 6, 10, 12, 0);

    test('incremental mode requires initialized chain and honors interval', () {
      const noChain = LocalBackupOptions(
        mode: LocalBackupMode.incremental,
        autoBackup: true,
        autoInterval: LocalAutoBackupInterval.daily,
      );
      expect(
        isLocalAutoBackupDue(
          options: noChain,
          state: const CloudBackupTargetState(),
          now: now,
        ),
        isFalse,
      );

      final withChain = noChain.withChain('deadbeef', '');
      final initialized = CloudBackupTargetState(
        lastIndexName:
            'jotsy_inc_20260609_120000000000Z_deadbeef_0123456789abcdef.idx',
        lastSuccessAt: now.subtract(const Duration(hours: 23)),
      );
      expect(
        isLocalAutoBackupDue(options: withChain, state: initialized, now: now),
        isFalse,
      );
      expect(
        isLocalAutoBackupDue(
          options: withChain,
          state: initialized,
          now: now.add(const Duration(hours: 1)),
        ),
        isTrue,
      );
    });

    test(
      'full ZIP mode can start without chain and honors backoff and intervals',
      () {
        const fullOnChange = LocalBackupOptions(
          mode: LocalBackupMode.fullZip,
          autoBackup: true,
          autoInterval: LocalAutoBackupInterval.onChange,
        );
        expect(
          isLocalAutoBackupDue(
            options: fullOnChange,
            state: const CloudBackupTargetState(),
            now: now,
          ),
          isTrue,
        );

        // 刚完成不到 15 分钟冷却期
        expect(
          isLocalAutoBackupDue(
            options: fullOnChange,
            state: CloudBackupTargetState(
              lastSuccessAt: now.subtract(const Duration(minutes: 10)),
            ),
            now: now,
          ),
          isFalse,
        );
        expect(
          isLocalAutoBackupDue(
            options: fullOnChange,
            state: CloudBackupTargetState(
              lastSuccessAt: now.subtract(const Duration(minutes: 15)),
            ),
            now: now,
          ),
          isTrue,
        );

        // 失败后 1 小时退避
        expect(
          isLocalAutoBackupDue(
            options: fullOnChange,
            state: CloudBackupTargetState(
              lastFailureAt: now.subtract(const Duration(minutes: 30)),
            ),
            now: now,
          ),
          isFalse,
        );
        expect(
          isLocalAutoBackupDue(
            options: fullOnChange,
            state: CloudBackupTargetState(
              lastFailureAt: now.subtract(const Duration(hours: 1)),
            ),
            now: now,
          ),
          isTrue,
        );

        // 每月周期
        const monthly = LocalBackupOptions(
          mode: LocalBackupMode.fullZip,
          autoBackup: true,
          autoInterval: LocalAutoBackupInterval.monthly,
        );
        expect(
          isLocalAutoBackupDue(
            options: monthly,
            state: CloudBackupTargetState(
              lastSuccessAt: now.subtract(const Duration(days: 29)),
            ),
            now: now,
          ),
          isFalse,
        );
        expect(
          isLocalAutoBackupDue(
            options: monthly,
            state: CloudBackupTargetState(
              lastSuccessAt: now.subtract(const Duration(days: 30)),
            ),
            now: now,
          ),
          isTrue,
        );
      },
    );
  });

  group('planLocalFullZipPrune & free space guard', () {
    CloudBackupEntry zip(String name, DateTime time) => CloudBackupEntry(
      fileName: name,
      remoteId: name,
      size: 1024,
      createdAt: time,
      updatedAt: time,
    );

    test(
      'prunes only oldest Jotsy-named ZIPs and never touches foreign ZIPs',
      () {
        final entries = <CloudBackupEntry>[
          zip('jotsy_backup_20260601_100000.zip', DateTime(2026, 6, 1, 10)),
          zip('jotsy_backup_20260602_100000.zip', DateTime(2026, 6, 2, 10)),
          zip('jotsy_backup_20260603_100000.zip', DateTime(2026, 6, 3, 10)),
          zip('jotsy_backup_20260604_100000.zip', DateTime(2026, 6, 4, 10)),
          zip(
            'project-jotsy_backup_20250101_000000.zip',
            DateTime(2025, 1, 1, 0),
          ),
          zip('copy_jotsy_backup_20250102_000000.zip', DateTime(2025, 1, 2, 0)),
          zip('my_personal_photos.zip', DateTime(2020, 1, 1)),
          zip('archive.zip', DateTime(2019, 1, 1)),
        ];

        expect(
          isManagedLocalFullZipFileName('jotsy_backup_20260601_100000.zip'),
          isTrue,
        );
        expect(
          isManagedLocalFullZipFileName('jotsy_backup_20260601_100000_2.zip'),
          isTrue,
        );
        expect(
          isManagedLocalFullZipFileName('jotsy_backup_20260601_100000_10.zip'),
          isTrue,
        );
        expect(
          isManagedLocalFullZipFileName('jotsy_backup_20260601_100000_1.zip'),
          isFalse,
        );
        expect(
          isManagedLocalFullZipFileName(
            'project-jotsy_backup_20250101_000000.zip',
          ),
          isFalse,
        );
        expect(
          isManagedLocalFullZipFileName('jotsy_backup_20251340_999999.zip'),
          isFalse,
        );
        expect(
          localBackupZipCreatedAtFromFileName(
            'jotsy_backup_20260601_100000_2.zip',
          ),
          DateTime(2026, 6, 1, 10),
        );

        // 同秒冲突序号应按数值倒序保留（_10 > _2 > 无后缀），且被轮转识别。
        final sameSecond = <CloudBackupEntry>[
          zip('jotsy_backup_20260605_100000.zip', DateTime(2026, 6, 5, 10)),
          zip('jotsy_backup_20260605_100000_2.zip', DateTime(2026, 6, 5, 10)),
          zip('jotsy_backup_20260605_100000_10.zip', DateTime(2026, 6, 5, 10)),
        ];
        expect(
          planLocalFullZipPrune(
            zips: sameSecond,
            keep: 2,
          ).map((e) => e.fileName).toList(),
          <String>['jotsy_backup_20260605_100000.zip'],
        );

        final deletions = planLocalFullZipPrune(zips: entries, keep: 2);
        expect(deletions.map((e) => e.fileName).toList(), <String>[
          'jotsy_backup_20260602_100000.zip',
          'jotsy_backup_20260601_100000.zip',
        ]);

        // 保护已跌出前 keep 份的文件时，保留前 keep 份 + 受保护文件（与增量清理同口径）
        final protectedOld = planLocalFullZipPrune(
          zips: entries,
          keep: 2,
          protectFileName: 'jotsy_backup_20260601_100000.zip',
        );
        expect(protectedOld.map((e) => e.fileName).toList(), <String>[
          'jotsy_backup_20260602_100000.zip',
        ]);

        // 受保护文件本身在前 keep 份内时正常计入配额
        final protectedNewest = planLocalFullZipPrune(
          zips: entries,
          keep: 2,
          protectFileName: 'jotsy_backup_20260604_100000.zip',
        );
        expect(protectedNewest.map((e) => e.fileName).toList(), <String>[
          'jotsy_backup_20260602_100000.zip',
          'jotsy_backup_20260601_100000.zip',
        ]);

        // keep == 0 全部保留
        expect(planLocalFullZipPrune(zips: entries, keep: 0), isEmpty);
      },
    );

    test('hasEnoughLocalBackupFreeSpace enforces safety reserve', () {
      expect(
        hasEnoughLocalBackupFreeSpace(
          availableBytes: null,
          requiredBytes: 5000,
        ),
        isTrue,
      );
      expect(
        hasEnoughLocalBackupFreeSpace(
          availableBytes: 150,
          requiredBytes: 50,
          minReserveBytes: 100,
        ),
        isTrue,
      );
      expect(
        hasEnoughLocalBackupFreeSpace(
          availableBytes: 149,
          requiredBytes: 50,
          minReserveBytes: 100,
        ),
        isFalse,
      );
    });

    test('identifies temp files and sums managed backup bytes', () {
      expect(isLocalBackupTempFileName('.jotsy_tmp_abc123.part'), isTrue);
      expect(
        isLocalBackupTempFileName('jotsy_backup_20260601_100000.zip'),
        isFalse,
      );

      final total = localBackupManagedTotalBytes(<CloudBackupEntry>[
        const CloudBackupEntry(
          fileName: 'jotsy_backup_20260601_100000.zip',
          remoteId: '1',
          size: 2000,
        ),
        const CloudBackupEntry(
          fileName: 'jotsy_pack_deadbeef_20260601100000Z_0123456789abcdef.pack',
          remoteId: '2',
          size: 3000,
        ),
        const CloudBackupEntry(
          fileName: 'readme.txt',
          remoteId: '3',
          size: 99999,
        ),
      ]);
      expect(total, 5000);
    });

    test(
      'validateResolvedLocalBackupPath rejects symlinks pointing into data root or app bundle',
      () async {
        final root = await Directory.systemTemp.createTemp('jotsy_symlink_');
        addTearDown(() async {
          if (await root.exists()) await root.delete(recursive: true);
        });
        final dataRoot = await Directory(
          '${root.path}/app_data',
        ).create(recursive: true);
        final mediaDir = await Directory(
          '${dataRoot.path}/diary_images',
        ).create(recursive: true);
        final appBundle = await Directory(
          '${root.path}/Jotsy.app/Contents/MacOS',
        ).create(recursive: true);
        final bundleResources = await Directory(
          '${root.path}/Jotsy.app/Contents/Resources',
        ).create(recursive: true);
        final externalDir = await Directory(
          '${root.path}/external_backups',
        ).create(recursive: true);

        final linkToMedia = Link('${root.path}/alias_to_media');
        final linkToDataRoot = Link('${root.path}/alias_to_data');
        final linkToBundle = Link('${root.path}/alias_to_bundle');
        final linkToExternal = Link('${root.path}/alias_to_external');
        final brokenLink = Link('${root.path}/broken_alias');
        await linkToMedia.create(mediaDir.path);
        await linkToDataRoot.create(dataRoot.path);
        await linkToBundle.create(bundleResources.path);
        await linkToExternal.create(externalDir.path);
        await brokenLink.create('${root.path}/does_not_exist');

        expect(
          validateResolvedLocalBackupPath(
            linkToMedia.path,
            dataRootPath: dataRoot.path,
            executableDirectory: appBundle,
          ),
          LocalBackupFailure.invalidPath,
        );
        expect(
          validateResolvedLocalBackupPath(
            linkToDataRoot.path,
            dataRootPath: dataRoot.path,
            executableDirectory: appBundle,
          ),
          LocalBackupFailure.invalidPath,
        );
        expect(
          validateResolvedLocalBackupPath(
            linkToBundle.path,
            dataRootPath: dataRoot.path,
            executableDirectory: appBundle,
          ),
          LocalBackupFailure.invalidPath,
        );
        expect(
          validateResolvedLocalBackupPath(
            brokenLink.path,
            dataRootPath: dataRoot.path,
            executableDirectory: appBundle,
          ),
          LocalBackupFailure.invalidPath,
        );
        expect(
          validateResolvedLocalBackupPath(
            linkToExternal.path,
            dataRootPath: dataRoot.path,
            executableDirectory: appBundle,
          ),
          isNull,
        );
      },
    );
  });
}
