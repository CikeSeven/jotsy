import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 本地备份的源码约束：配置与密码不进入备份、大文件一律流式读写、页面交互与
/// 服务注册符合规范（docs/rules/backup_import.md）。
void main() {
  Future<List<File>> localBackupServiceSources() async => <File>[
    await for (final entity in Directory('lib/core/services').list())
      if (entity is File && entity.path.contains('local_backup_')) entity,
  ];

  test(
    'local backup config and secrets are not exported by DataArchiveService',
    () async {
      final source = await File(
        'lib/core/services/data_archive_service.dart',
      ).readAsString();
      final settingsSource = await File(
        'lib/core/services/backup_settings.dart',
      ).readAsString();

      for (final secret in const <String>[
        'local_backup',
        'LocalBackup',
        'app.local_backup',
        'fullZipPassword',
        'chainPassword',
      ]) {
        expect(
          source,
          isNot(contains(secret)),
          reason: 'data_archive: $secret',
        );
        expect(
          settingsSource,
          isNot(contains(secret)),
          reason: 'backup_settings: $secret',
        );
      }
    },
  );

  test(
    'local backup transfers stream files instead of reading them whole',
    () async {
      final sources = await localBackupServiceSources();
      expect(sources, isNotEmpty);
      for (final file in sources) {
        final source = await file.readAsString();
        expect(source, isNot(contains('readAsBytes')), reason: file.path);
      }
      final dartFolder = await File(
        'lib/core/services/local_backup_dart_folder.dart',
      ).readAsString();
      expect(dartFolder, contains('readInto('));
      expect(dartFolder, contains('writeFrom('));
      expect(dartFolder, isNot(contains('.openWrite()')));

      // iOS 与 macOS 原生通道均须使用安全作用域书签与 NSFileCoordinator 协调文件提供者读写。
      for (final swiftPath in const <String>[
        'ios/Runner/LocalBackupFolder.swift',
        'macos/Runner/LocalBackupFolder.swift',
      ]) {
        final swift = await File(swiftPath).readAsString();
        expect(swift, contains('NSFileCoordinator'), reason: swiftPath);
        expect(
          swift,
          contains('startAccessingSecurityScopedResource'),
          reason: swiftPath,
        );
      }
      for (final entPath in const <String>[
        'macos/Runner/DebugProfile.entitlements',
        'macos/Runner/Release.entitlements',
      ]) {
        final ent = await File(entPath).readAsString();
        expect(
          ent,
          contains('com.apple.security.files.bookmarks.app-scope'),
          reason: entPath,
        );
      }
    },
  );

  test(
    'iOS folder picker resolves a scene window or reports unavailable',
    () async {
      final source = await File(
        'ios/Runner/LocalBackupFolder.swift',
      ).readAsString();
      expect(source, contains('UIApplication.shared.connectedScenes'));
      expect(source, contains('activationState == .foregroundActive'));
      expect(source, contains(r'activeWindows.first { $0.isKeyWindow }'));
      expect(source, contains(r'allSceneWindows.first { !$0.isHidden }'));
      expect(
        source,
        contains('guard var presenter = window?.rootViewController'),
      );
      expect(source, contains('code: "picker_unavailable"'));
    },
  );

  test(
    'app service registers local backup providers and data location migrates state',
    () async {
      final appService = await File(
        'lib/core/services/app_service.dart',
      ).readAsString();
      expect(appService, contains('localBackupSettingsServiceProvider'));
      expect(appService, contains('localBackupFolderGatewayProvider'));
      expect(appService, contains('localBackupServiceProvider'));

      final dataLocation = await File(
        'lib/core/services/app_data_location.dart',
      ).readAsString();
      expect(dataLocation, contains("'local_backup_state'"));
    },
  );

  test(
    'data management exposes local backup entry and pages guard busy state',
    () async {
      final dataPage = await File(
        'lib/ui/settings/pages/data_management_page.dart',
      ).readAsString();
      expect(dataPage, contains('LocalBackupPage'));
      expect(dataPage, contains('dataMgmtLocalBackup'));
      expect(dataPage, contains('dataMgmtLocalBackupSubtitle'));

      for (final page in const <String>[
        'lib/ui/settings/pages/local_backup_page.dart',
        'lib/ui/settings/pages/local_backup_target_page.dart',
      ]) {
        final source = await File(page).readAsString();
        expect(source, contains('HomeHintVisibilityScope.showTrackedSnackBar'));
        expect(source, contains('FontAwesomeIcons.angleLeft, size: 18'));
        expect(source, contains('ActionLoadingOverlay'));
        expect(source, contains('canPop: !_busy'));
      }
    },
  );
}
