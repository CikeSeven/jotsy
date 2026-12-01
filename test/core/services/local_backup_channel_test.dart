import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/services/cloud_backup_models.dart';
import 'package:node_diary/core/services/local_backup_channel_folder.dart';
import 'package:node_diary/core/services/local_backup_models.dart';
import 'package:path/path.dart' as p;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('com.jotsy.diary/local_backup_folder');
  late Directory tempDir;
  late List<MethodCall> calls;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('local_channel_test_');
    calls = <MethodCall>[];
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    if (await tempDir.exists()) await tempDir.delete(recursive: true);
  });

  void mockChannel(Future<Object?> Function(MethodCall call) handler) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) {
          calls.add(call);
          return handler(call);
        });
  }

  test(
    'picks SAF folder, checks health, and maps revoked permission cleanly',
    () async {
      mockChannel((call) async {
        switch (call.method) {
          case 'pickDirectory':
            return <String, Object?>{
              'uri':
                  'content://com.android.externalstorage.documents/tree/primary%3ABackups',
              'displayPath': 'Backups',
              'name': 'Backups',
              'storageKind': 'android_saf_tree',
            };
          case 'checkDirectory':
            return <String, Object?>{
              'accessible': false,
              'writable': false,
              'errorCode': 'permission_revoked',
            };
        }
        return null;
      });

      final gateway = ChannelLocalBackupFolderGateway(channel: channel);
      final picked = await gateway.pickFolder(dialogTitle: 'Select');
      expect(picked, isNotNull);
      expect(picked!.storageKind, LocalBackupStorageKind.androidSafTree);
      expect(picked.name, 'Backups');

      final target = LocalBackupTarget.create(
        name: picked.name,
        storageKind: picked.storageKind,
        location: picked.location,
        displayPath: picked.displayPath,
      );
      final health = await gateway.checkHealth(
        target,
        dataRoot: () async => tempDir,
      );
      expect(health.isHealthy, isFalse);
      expect(health.failure, LocalBackupFailure.permissionDenied);
    },
  );

  test(
    'uses custom non-bin MIME type for incremental files and enforces free space',
    () async {
      final sourceZip = File(p.join(tempDir.path, 'src.zip'))
        ..writeAsStringSync('zip-content');
      final sourceSnap = File(p.join(tempDir.path, 'src.snap'))
        ..writeAsStringSync('snap-content');

      var availableBytes = 500 * 1024 * 1024;
      final recordedMimes = <String, String>{};

      mockChannel((call) async {
        switch (call.method) {
          case 'checkDirectory':
            return <String, Object?>{
              'accessible': true,
              'writable': true,
              'availableBytes': availableBytes,
            };
          case 'writeFile':
            final args = (call.arguments as Map).cast<String, Object?>();
            final fileName = args['fileName'] as String;
            recordedMimes[fileName] = args['mimeType'] as String;
            return <String, Object?>{
              'fileName': fileName,
              'remoteId': 'content://doc/$fileName',
              'size': 12,
              'lastModifiedMs': 1700000000000,
            };
          case 'listFiles':
            return <Object?>[
              <String, Object?>{
                'fileName': 'jotsy_backup_20260701_090000.zip',
                'remoteId': 'content://doc/zip',
                'size': 12,
                'lastModifiedMs': 1700000000000,
              },
              <String, Object?>{
                'fileName': '.jotsy_tmp_partial.part',
                'remoteId': 'content://doc/tmp',
                'size': 4,
                'lastModifiedMs': 1700000000000,
              },
            ];
        }
        return null;
      });

      final remote = ChannelLocalBackupRemote(
        channel: channel,
        treeUri: 'content://tree/1',
      );
      await remote.upload(
        file: sourceZip,
        fileName: 'jotsy_backup_20260701_090000.zip',
      );
      await remote.upload(
        file: sourceSnap,
        fileName:
            'jotsy_inc_20260701_090000000000Z_deadbeef_0123456789abcdef.snap',
      );

      expect(
        recordedMimes['jotsy_backup_20260701_090000.zip'],
        'application/zip',
      );
      expect(
        recordedMimes['jotsy_inc_20260701_090000000000Z_deadbeef_0123456789abcdef.snap'],
        'application/vnd.jotsy.backup',
      );

      // 列表自动跳过临时 .part 文件
      final listed = await remote.listFiles();
      expect(listed.map((e) => e.fileName), <String>[
        'jotsy_backup_20260701_090000.zip',
      ]);

      // 剩余空间不足时提前拦截，不发起 writeFile
      availableBytes = 1024;
      calls.clear();
      await expectLater(
        remote.upload(
          file: sourceZip,
          fileName: 'jotsy_backup_20260701_090001.zip',
        ),
        throwsA(
          isA<CloudBackupException>().having(
            (e) => e.failure,
            'failure',
            CloudBackupFailure.storageFull,
          ),
        ),
      );
      expect(calls.where((c) => c.method == 'writeFile'), isEmpty);
    },
  );
}
