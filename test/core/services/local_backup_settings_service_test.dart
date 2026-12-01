import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/services/local_backup_models.dart';
import 'package:node_diary/core/services/local_backup_settings_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  test(
    'persists targets, renames, updates options, and resets chain on folder change',
    () async {
      final service = await LocalBackupSettingsService.create();
      addTearDown(service.dispose);

      final target = LocalBackupTarget.create(
        name: 'Backup A',
        storageKind: LocalBackupStorageKind.directoryPath,
        location: '/tmp/backup_a',
        displayPath: '/tmp/backup_a',
        options: const LocalBackupOptions(
          autoBackup: true,
          autoInterval: LocalAutoBackupInterval.daily,
        ).withChain('aabbccdd', 'pwd'),
      );
      await service.saveTarget(target);
      expect(service.targets, hasLength(1));
      expect(service.destinationVersionOf(target.id), 0);

      await service.renameTarget(target.id, 'External SSD');
      expect(service.targetById(target.id)!.name, 'External SSD');

      await service.updateOptions(
        target.id,
        (opts) => opts.copyWith(keepCount: 100),
      );
      expect(service.targetById(target.id)!.options.keepCount, 100);
      expect(service.targetById(target.id)!.options.hasChain, isTrue);

      // 更换目录必须遗忘旧增量链、关闭自动备份并递增 destinationVersion。
      await service.saveTarget(
        service
            .targetById(target.id)!
            .copyWith(location: '/tmp/backup_b', displayPath: '/tmp/backup_b'),
      );
      final moved = service.targetById(target.id)!;
      expect(moved.location, '/tmp/backup_b');
      expect(moved.options.hasChain, isFalse);
      expect(moved.options.autoBackup, isFalse);
      expect(service.destinationVersionOf(target.id), 1);

      // 重新实例化仍保留全部持久化内容。
      final reloaded = await LocalBackupSettingsService.create();
      addTearDown(reloaded.dispose);
      expect(reloaded.targets, hasLength(1));
      expect(reloaded.targets.single.name, 'External SSD');
      expect(reloaded.targets.single.location, '/tmp/backup_b');
      expect(reloaded.targets.single.options.keepCount, 100);

      await service.removeTarget(target.id);
      expect(service.targets, isEmpty);
      expect(service.destinationVersionOf(target.id), 2);
    },
  );

  test(
    'counts shared locations accurately for safe permission release',
    () async {
      final service = await LocalBackupSettingsService.create();
      addTearDown(service.dispose);

      final first = LocalBackupTarget.create(
        name: 'First',
        storageKind: LocalBackupStorageKind.androidSafTree,
        location: 'content://tree/same',
        displayPath: 'Documents/Backups',
      );
      final second = LocalBackupTarget.create(
        name: 'Second',
        storageKind: LocalBackupStorageKind.androidSafTree,
        location: 'content://tree/same',
        displayPath: 'Documents/Backups',
      );
      await service.saveTarget(first);
      await service.saveTarget(second);

      expect(
        service.countTargetsAtLocation(
          LocalBackupStorageKind.androidSafTree,
          'content://tree/same',
        ),
        2,
      );
      expect(
        service.countTargetsAtLocation(
          LocalBackupStorageKind.androidSafTree,
          'content://tree/same',
          excludingId: first.id,
        ),
        1,
      );
    },
  );
}
