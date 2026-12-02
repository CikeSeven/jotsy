import 'dart:async';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/services/cloud_backup_drive.dart';
import 'package:node_diary/core/services/cloud_backup_incremental_state.dart';
import 'package:node_diary/core/services/cloud_backup_models.dart';
import 'package:node_diary/core/services/cloud_backup_options.dart';
import 'package:node_diary/core/services/cloud_backup_service.dart';
import 'package:node_diary/core/services/cloud_backup_settings_service.dart';
import 'package:node_diary/core/services/cloud_backup_target.dart';
import 'package:node_diary/core/services/settings_service.dart';
import 'package:node_diary/core/services/webdav_client.dart';
import 'package:node_diary/core/services/webdav_models.dart';
import 'package:node_diary/ui/settings/controllers/cloud_backup_auto_scheduler.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _BlockingWebDavClient extends Fake implements WebDavClient {
  _BlockingWebDavClient(this._onRequest);

  final Future<void> Function() _onRequest;

  @override
  Future<void> ensureDirectory(String remoteDirectory) => _onRequest();

  @override
  Future<List<WebDavRemoteFile>> listFiles(String remoteDirectory) async {
    await _onRequest();
    return const <WebDavRemoteFile>[];
  }

  @override
  void close() {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'CloudBackupAutoScheduler.stopAllAndWaitForIdle stops scheduling and waits '
    'for an entire multi-step round to finish',
    () async {
      final step1Started = Completer<void>();
      final releaseStep1 = Completer<void>();
      final releaseStep2 = Completer<void>();
      var step2Done = false;
      var roundCount = 0;

      final scheduler = CloudBackupAutoScheduler(() async {
        roundCount++;
        step1Started.complete();
        await releaseStep1.future;
        await releaseStep2.future;
        step2Done = true;
      })..start();
      addTearDown(scheduler.dispose);

      scheduler.triggerNow();
      await step1Started.future;

      var idleCompleted = false;
      final waiting = CloudBackupAutoScheduler.stopAllAndWaitForIdle().then(
        (_) => idleCompleted = true,
      );

      expect(scheduler.isDisposed, isTrue);
      // 停掉后再次触发不会启动新一轮。
      scheduler.triggerNow();
      expect(roundCount, 1);

      releaseStep1.complete();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(idleCompleted, isFalse);

      releaseStep2.complete();
      await waiting;
      expect(step2Done, isTrue);
      expect(idleCompleted, isTrue);
    },
  );

  test(
    'CloudBackupService.waitForIdle loops until targets enqueued during wait '
    'also drain',
    () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final tempDir = Directory.systemTemp.createTempSync('jotsy_cb_idle_');
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      final settings = await SettingsService.create();
      final targets = await CloudBackupSettingsService.create();
      addTearDown(() async {
        targets.dispose();
        await db.close();
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });

      final targetA = CloudBackupTarget(
        id: 'target-a',
        kind: CloudBackupKind.webDav,
        config: const WebDavConfig(
          serverUrl: 'https://example.com/dav',
          username: 'u',
          password: 'p',
          remoteDirectory: '/jotsy/',
        ).toJson(),
        options: const CloudBackupOptions(
          autoBackup: true,
          autoInterval: CloudAutoBackupInterval.daily,
          chain: 'abcd1234',
          password: '',
        ),
      );
      final targetB = CloudBackupTarget(
        id: 'target-b',
        kind: targetA.kind,
        config: targetA.config,
        options: targetA.options,
      );
      await targets.saveTarget(targetA);
      await targets.saveTarget(targetB);

      final aStarted = Completer<void>();
      final releaseA = Completer<void>();
      final bStarted = Completer<void>();
      final releaseB = Completer<void>();
      var calls = 0;

      final service = CloudBackupService(
        database: db,
        settingsService: settings,
        targets: targets,
        drives: const <CloudBackupKind, CloudDriveProvider>{},
        dataRoot: () async => tempDir,
        temporaryDirectory: () async => tempDir,
        sleep: (_) async {},
        webDavClientFactory: (_) => _BlockingWebDavClient(() async {
          calls++;
          if (calls == 1) {
            aStarted.complete();
            await releaseA.future;
          } else {
            bStarted.complete();
            await releaseB.future;
          }
          throw const CloudBackupException(CloudBackupFailure.unauthorized);
        }),
      );

      // 给两个目标写入历史索引，让 isCloudAutoBackupDue 判定为到期需要备份。
      final localState = await service.localState();
      for (final id in <String>[targetA.id, targetB.id]) {
        await localState.write(
          id,
          const CloudBackupTargetState(lastIndexName: 'inc_abcd1234_0001.idx'),
        );
      }

      // 先启动目标 A 并开始 waitForIdle()；在 A 尚未结束时再入队目标 B，
      // 验证 waitForIdle() 会循环等待后来入队的目标 B 一起排空。
      final runA = service.runAutoBackup(targetA.id);
      await aStarted.future;

      var idleDone = false;
      final waiting = service.waitForIdle().then((_) => idleDone = true);

      final runB = service.runAutoBackup(targetB.id);
      await bStarted.future;

      releaseA.complete();
      await runA;
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(idleDone, isFalse);

      releaseB.complete();
      await waiting;
      await runB;
      expect(idleDone, isTrue);
    },
  );

  test(
    'CloudBackupSettingsService tolerates reads and writes after dispose',
    () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final targets = await CloudBackupSettingsService.create();
      final target = CloudBackupTarget(
        id: 't1',
        kind: CloudBackupKind.webDav,
        config: const <String, Object?>{'token': 'old'},
      );
      await targets.saveTarget(target);

      targets.dispose();
      // 模拟旧容器卸载后仍在收尾的后台备份刷新配置。
      await targets.updateConfig(
        't1',
        (Map<String, Object?> cfg) => <String, Object?>{...cfg, 'token': 'new'},
      );
      expect(targets.targetById('t1')?.config['token'], 'new');
    },
  );
}
