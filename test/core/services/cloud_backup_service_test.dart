import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/services/cloud_backup_aliyun.dart';
import 'package:node_diary/core/services/cloud_backup_drive.dart';
import 'package:node_diary/core/services/cloud_backup_http.dart';
import 'package:node_diary/core/services/cloud_backup_incremental_state.dart';
import 'package:node_diary/core/services/cloud_backup_models.dart';
import 'package:node_diary/core/services/cloud_backup_oauth.dart';
import 'package:node_diary/core/services/cloud_backup_service.dart';
import 'package:node_diary/core/services/cloud_backup_settings_service.dart';
import 'package:node_diary/core/services/cloud_backup_target.dart';
import 'package:path/path.dart' as p;

import '../../support/backup_test_fixture.dart';
import '../../support/fake_drive_server.dart';

/// 编排层：授权后保存位置、令牌刷新落盘、临时文件清理、未配置密钥的网盘。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late BackupTestFixture fixture;
  late CloudBackupSettingsService targets;
  late _FakeDrive drive;
  late CloudBackupService service;

  setUp(() async {
    fixture = await BackupTestFixture.create();
    targets = await CloudBackupSettingsService.create();
    drive = _FakeDrive();
    service = CloudBackupService(
      database: fixture.database,
      settingsService: fixture.settings,
      targets: targets,
      drives: {CloudBackupKind.googleDrive: drive},
      temporaryDirectory: () async => fixture.temporary,
    );
  });

  tearDown(() async {
    targets.dispose();
    await fixture.dispose();
  });

  test(
    'authorization saves a verified target with the account id and name',
    () async {
      final session = service.beginAuthorization(CloudBackupKind.googleDrive);
      session.close();
      expect(session.method, isA<CloudCodePasteAuthorization>());

      final target = await service.completeAuthorization(
        kind: CloudBackupKind.googleDrive,
        token: const CloudOAuthToken(accessToken: 'a1', refreshToken: 'r1'),
      );

      expect(drive.remote.prepared, isTrue);
      expect(targets.targets.single.id, target.id);
      final credentials = CloudDriveCredentials.fromConfig(target.config);
      expect(credentials.accountId, 'uid-1');
      expect(credentials.account, 'me@example.com');
      expect(credentials.token.refreshToken, 'r1');
    },
  );

  test(
    'authorization saves nothing when the backup folder is unusable',
    () async {
      drive.remote.prepareError = const CloudBackupException(
        CloudBackupFailure.unauthorized,
      );
      await expectLater(
        service.completeAuthorization(
          kind: CloudBackupKind.googleDrive,
          token: const CloudOAuthToken(accessToken: 'a1'),
        ),
        throwsA(isA<CloudBackupException>()),
      );
      expect(targets.targets, isEmpty);
    },
  );

  Future<CloudBackupTarget> seedAuthorizedTarget({
    String? accountId = 'uid-1',
    String? account = 'me@example.com',
  }) async {
    final existing = CloudBackupTarget.create(
      kind: CloudBackupKind.googleDrive,
      config: CloudDriveCredentials(
        token: const CloudOAuthToken(accessToken: 'old'),
        account: account,
        accountId: accountId,
      ).toConfig(),
    );
    await service.saveTarget(existing);
    await targets.updateOptions(
      existing.id,
      (options) => options.withChain('01234567', '').copyWith(autoBackup: true),
    );
    final local = await service.localState();
    await local.write(
      existing.id,
      const CloudBackupTargetState(
        lastIndexName: 'old.idx',
        lastFingerprint: 'old fingerprint',
        pendingPacks: {
          'old.pack': ['hash'],
        },
      ),
    );
    return targets.targetById(existing.id)!;
  }

  test(
    're-authorizing the same account id after renaming keeps chain and auto backup',
    () async {
      final existing = await seedAuthorizedTarget(
        accountId: 'uid-1',
        account: 'old-nickname',
      );
      drive.account = const CloudDriveAccount(
        id: 'uid-1',
        displayName: 'new-nickname',
      );

      final updated = await service.completeAuthorization(
        kind: CloudBackupKind.googleDrive,
        token: const CloudOAuthToken(accessToken: 'fresh'),
        existing: existing,
      );

      expect(updated.id, existing.id);
      final credentials = CloudDriveCredentials.fromConfig(updated.config);
      expect(credentials.token.accessToken, 'fresh');
      expect(credentials.accountId, 'uid-1');
      expect(credentials.account, 'new-nickname');
      expect(updated.options.hasChain, isTrue);
      expect(updated.options.autoBackup, isTrue);
      expect(
        (await service.readTargetState(existing.id)).lastIndexName,
        'old.idx',
      );

      // 稳定 ID 确认是同一账号、仅展示名缺失时沿用旧展示名且不重置状态。
      drive.account = const CloudDriveAccount(id: 'uid-1');
      final withoutName = await service.completeAuthorization(
        kind: CloudBackupKind.googleDrive,
        token: const CloudOAuthToken(accessToken: 'fresh-2'),
        existing: updated,
      );
      expect(
        CloudDriveCredentials.fromConfig(withoutName.config).account,
        'new-nickname',
      );
      expect(withoutName.options.autoBackup, isTrue);
    },
  );

  test(
    're-authorizing a different account with the same display name clears state',
    () async {
      final existing = await seedAuthorizedTarget(
        accountId: 'uid-1',
        account: 'same-name',
      );
      drive.account = const CloudDriveAccount(
        id: 'uid-2',
        displayName: 'same-name',
      );

      final updated = await service.completeAuthorization(
        kind: CloudBackupKind.googleDrive,
        token: const CloudOAuthToken(accessToken: 'fresh'),
        existing: existing,
      );

      expect(updated.id, existing.id);
      final credentials = CloudDriveCredentials.fromConfig(updated.config);
      expect(credentials.accountId, 'uid-2');
      expect(credentials.account, 'same-name');
      expect(updated.options.hasChain, isFalse);
      expect(updated.options.autoBackup, isFalse);
      final reset = await service.readTargetState(existing.id);
      expect(reset.lastIndexName, isNull);
      expect(reset.lastFingerprint, isNull);
      expect(reset.pendingPacks, isEmpty);
    },
  );

  test(
    're-authorization clears auto backup and does not backfill name when identity is unknown',
    () async {
      final existing = await seedAuthorizedTarget(
        accountId: 'uid-1',
        account: 'kept@example.com',
      );
      drive.account = null;

      final updated = await service.completeAuthorization(
        kind: CloudBackupKind.googleDrive,
        token: const CloudOAuthToken(accessToken: 'fresh'),
        existing: existing,
      );

      expect(updated.id, existing.id);
      final credentials = CloudDriveCredentials.fromConfig(
        targets.targetById(existing.id)!.config,
      );
      expect(credentials.token.accessToken, 'fresh');
      expect(credentials.accountId, isNull);
      expect(credentials.account, isNull);
      expect(updated.options.hasChain, isFalse);
      expect(updated.options.autoBackup, isFalse);
      expect(
        (await service.readTargetState(existing.id)).lastIndexName,
        isNull,
      );
    },
  );

  test(
    're-authorizing a legacy target without stored account id clears auto backup',
    () async {
      final existing = await seedAuthorizedTarget(
        accountId: null,
        account: 'me@example.com',
      );
      drive.account = const CloudDriveAccount(
        id: 'uid-1',
        displayName: 'me@example.com',
      );

      final updated = await service.completeAuthorization(
        kind: CloudBackupKind.googleDrive,
        token: const CloudOAuthToken(accessToken: 'fresh'),
        existing: existing,
      );

      expect(updated.id, existing.id);
      expect(
        CloudDriveCredentials.fromConfig(updated.config).accountId,
        'uid-1',
      );
      expect(updated.options.hasChain, isFalse);
      expect(updated.options.autoBackup, isFalse);
      expect(
        (await service.readTargetState(existing.id)).lastIndexName,
        isNull,
      );
    },
  );

  test(
    'Aliyun re-authorization clears old state when getDriveInfo fails during fetchAccount',
    () async {
      final server = await FakeDriveServer.start();
      addTearDown(server.close);
      server.json(
        'GET',
        '/oauth/users/info',
        (_) => {'id': 'u1', 'name': 'Alice'},
      );
      var driveInfoCalls = 0;
      server.on('POST', '/adrive/v1.0/user/getDriveInfo', (request, response) {
        driveInfoCalls++;
        response.headers.contentType = ContentType.json;
        if (driveInfoCalls == 1) {
          response.statusCode = 500;
          response.write('{"code":"InternalError"}');
          return;
        }
        response.statusCode = 200;
        response.write(
          '{"user_id":"u1","default_drive_id":"d1","folder_id":"folder-b"}',
        );
      });
      final aliyunService = CloudBackupService(
        database: fixture.database,
        settingsService: fixture.settings,
        targets: targets,
        drives: {
          CloudBackupKind.aliyunDrive: AliyunDriveProvider(
            clientId: 'cid',
            apiBase: server.url(''),
          ),
        },
        httpFactory: server.http,
        temporaryDirectory: () async => fixture.temporary,
      );
      final existing = CloudBackupTarget.create(
        kind: CloudBackupKind.aliyunDrive,
        config: const CloudDriveCredentials(
          token: CloudOAuthToken(accessToken: 'old'),
          account: 'Alice',
          accountId: 'u1:d1',
        ).toConfig(),
      );
      await aliyunService.saveTarget(existing);
      await targets.updateOptions(
        existing.id,
        (options) =>
            options.withChain('01234567', '').copyWith(autoBackup: true),
      );
      final local = await aliyunService.localState();
      await local.write(
        existing.id,
        const CloudBackupTargetState(
          lastIndexName: 'old.idx',
          lastFingerprint: 'old fingerprint',
        ),
      );

      final updated = await aliyunService.completeAuthorization(
        kind: CloudBackupKind.aliyunDrive,
        token: const CloudOAuthToken(accessToken: 'fresh'),
        existing: targets.targetById(existing.id)!,
      );

      expect(driveInfoCalls, 2);
      final credentials = CloudDriveCredentials.fromConfig(updated.config);
      expect(credentials.accountId, isNull);
      expect(credentials.account, 'Alice');
      expect(updated.options.hasChain, isFalse);
      expect(updated.options.autoBackup, isFalse);
      final reset = await aliyunService.readTargetState(existing.id);
      expect(reset.lastIndexName, isNull);
      expect(reset.lastFingerprint, isNull);
    },
  );

  test('a refreshed token is persisted to the target', () async {
    final target = CloudBackupTarget.create(
      kind: CloudBackupKind.googleDrive,
      config: CloudDriveCredentials(
        token: CloudOAuthToken(
          accessToken: 'expiring',
          refreshToken: 'r1',
          expiresAt: DateTime.now().add(const Duration(seconds: 10)),
        ),
        account: 'me@example.com',
      ).toConfig(),
    );
    await targets.saveTarget(target);

    await service.listBackups(target);

    expect(drive.refreshes, 1);
    final saved = CloudDriveCredentials.fromConfig(
      targets.targetById(target.id)!.config,
    );
    expect(saved.token.accessToken, 'a2');
    expect(saved.token.refreshToken, 'r2');
    expect(saved.account, 'me@example.com');
    expect(drive.remote.closed, isTrue);
  });

  for (final (kind, config, credential, destination) in [
    (
      CloudBackupKind.webDav,
      {'serverUrl': 'https://dav.example.com/', 'remoteDirectory': '/jotsy/'},
      'password',
      'remoteDirectory',
    ),
    (
      CloudBackupKind.s3,
      {'endpoint': 'https://s3.example.com', 'bucket': 'original'},
      'secretAccessKey',
      'bucket',
    ),
  ]) {
    test(
      '${kind.id} keeps state for new credentials and clears it for a new destination',
      () async {
        final target = CloudBackupTarget.create(
          kind: kind,
          config: {...config, credential: 'old'},
        );
        await service.saveTarget(target);
        await targets.updateOptions(
          target.id,
          (options) =>
              options.withChain('01234567', '').copyWith(autoBackup: true),
        );
        final local = await service.localState();
        await local.write(
          target.id,
          const CloudBackupTargetState(
            lastIndexName: 'old.idx',
            lastFingerprint: 'old fingerprint',
            pendingPacks: {
              'old.pack': ['hash'],
            },
          ),
        );

        await service.saveTarget(
          target.copyWith(config: {...target.config, credential: 'new'}),
        );
        expect(targets.targetById(target.id)!.options.autoBackup, isTrue);
        expect((await local.read(target.id)).lastIndexName, 'old.idx');

        await service.saveTarget(
          target.copyWith(
            config: {
              ...target.config,
              destination: 'another',
              credential: 'new',
            },
          ),
        );
        final options = targets.targetById(target.id)!.options;
        expect(options.autoBackup, isFalse);
        expect(options.hasChain, isFalse);
        final reset = await local.read(target.id);
        expect(reset.lastIndexName, isNull);
        expect(reset.lastFingerprint, isNull);
        expect(reset.pendingPacks, isEmpty);
      },
    );
  }

  test(
    'upload sends a timestamped full backup and deletes the temp ZIP',
    () async {
      final target = CloudBackupTarget.create(
        kind: CloudBackupKind.googleDrive,
        config: const CloudDriveCredentials(
          token: CloudOAuthToken(accessToken: 'a1'),
        ).toConfig(),
      );

      final entry = await service.uploadCurrentBackup(
        target,
        now: DateTime(2026, 10, 16, 9, 5, 7),
      );

      expect(entry.fileName, 'jotsy_backup_20261016_090507.zip');
      expect(drive.remote.uploadedBytes, isNotEmpty);
      expect(await File(drive.remote.uploadedPath!).exists(), isFalse);

      // 上传失败同样清理临时 ZIP。
      drive.remote.uploadError = const CloudBackupException(
        CloudBackupFailure.storageFull,
      );
      await expectLater(
        service.uploadCurrentBackup(target),
        throwsA(isA<CloudBackupException>()),
      );
      expect(await File(drive.remote.uploadedPath!).exists(), isFalse);
    },
  );

  test('download lands in the temporary directory', () async {
    final target = CloudBackupTarget.create(
      kind: CloudBackupKind.googleDrive,
      config: const CloudDriveCredentials(
        token: CloudOAuthToken(accessToken: 'a1'),
      ).toConfig(),
    );
    final file = await service.downloadBackup(
      target,
      const CloudBackupEntry(fileName: '../evil.zip', remoteId: 'id'),
    );
    expect(p.dirname(file.path), fixture.temporary.path);
    expect(p.basename(file.path), endsWith('_evil.zip'));
    expect(await file.readAsBytes(), [1, 2, 3]);
  });

  test('drives without app keys are refused with appKeyMissing', () async {
    drive.available = false;
    expect(service.isDriveAvailable(CloudBackupKind.googleDrive), isFalse);
    expect(service.isDriveAvailable(CloudBackupKind.dropbox), isFalse);
    final target = CloudBackupTarget.create(
      kind: CloudBackupKind.googleDrive,
      config: const CloudDriveCredentials(
        token: CloudOAuthToken(accessToken: 'a1'),
      ).toConfig(),
    );
    for (final action in <Future<Object?> Function()>[
      () async => service.beginAuthorization(CloudBackupKind.googleDrive),
      () => service.listBackups(target),
    ]) {
      await expectLater(
        action(),
        throwsA(
          isA<CloudBackupException>().having(
            (e) => e.failure,
            'failure',
            CloudBackupFailure.appKeyMissing,
          ),
        ),
      );
    }
  });
}

class _FakeDrive extends CloudDriveProvider {
  bool available = true;
  CloudDriveAccount? account = const CloudDriveAccount(
    id: 'uid-1',
    displayName: 'me@example.com',
  );
  int refreshes = 0;
  final _FakeRemote remote = _FakeRemote();

  @override
  CloudBackupKind get kind => CloudBackupKind.googleDrive;

  @override
  bool get isAvailable => available;

  @override
  CloudDriveAuthorization beginAuthorization(CloudBackupHttp http) =>
      CloudCodePasteAuthorization(
        authorizeUri: Uri.parse('https://example.com/authorize'),
        exchange: (code) async => CloudOAuthToken(accessToken: code),
      );

  @override
  Future<CloudOAuthToken> refresh(
    CloudBackupHttp http,
    CloudOAuthToken token,
  ) async {
    refreshes++;
    return CloudOAuthToken(
      accessToken: 'a2',
      refreshToken: 'r2',
      expiresAt: DateTime.now().add(const Duration(hours: 1)),
    );
  }

  @override
  Future<CloudDriveAccount?> fetchAccount(
    CloudBackupHttp http,
    CloudOAuthSession session,
  ) async {
    final info = account;
    if (info == null) {
      throw const CloudBackupException(CloudBackupFailure.network);
    }
    return info;
  }

  @override
  CloudBackupRemote createRemote(
    CloudBackupHttp http,
    CloudOAuthSession session,
  ) => remote..session = session;
}

class _FakeRemote implements CloudBackupRemote {
  late CloudOAuthSession session;
  bool prepared = false;
  bool closed = false;
  CloudBackupException? prepareError;
  CloudBackupException? uploadError;
  List<int> uploadedBytes = const [];
  String? uploadedPath;

  @override
  Future<void> prepare() async {
    await session.accessToken();
    if (prepareError != null) throw prepareError!;
    prepared = true;
  }

  @override
  Future<List<CloudBackupEntry>> list() async {
    await session.accessToken();
    return const [];
  }

  @override
  Future<List<CloudBackupEntry>> listFiles() async {
    await session.accessToken();
    return const [];
  }

  @override
  Future<CloudBackupEntry> upload({
    required File file,
    required String fileName,
    CloudBackupProgress? onProgress,
  }) async {
    uploadedPath = file.path;
    if (uploadError != null) throw uploadError!;
    uploadedBytes = await file.readAsBytes();
    return CloudBackupEntry(
      fileName: fileName,
      remoteId: fileName,
      createdAt: cloudBackupCreatedAtFromFileName(fileName),
    );
  }

  @override
  Future<void> download({
    required CloudBackupEntry entry,
    required File target,
    CloudBackupProgress? onProgress,
  }) => target.writeAsBytes(const [1, 2, 3]);

  @override
  Future<void> delete(CloudBackupEntry entry) async {}

  @override
  void close() => closed = true;
}
