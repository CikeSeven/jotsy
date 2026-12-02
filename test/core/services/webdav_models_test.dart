import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/services/cloud_backup_presets.dart';
import 'package:node_diary/core/services/webdav_models.dart';

void main() {
  group('WebDavConfig', () {
    test('normalizes base url and remote directory for NAS style paths', () {
      final config = WebDavConfig(
        serverUrl: ' https://nas.example.com:5006/webdav/// ',
        username: ' alice ',
        password: ' secret ',
        remoteDirectory: ' //Jotsy Backups//手机// ',
      );

      expect(config.baseUri, Uri.parse('https://nas.example.com:5006/webdav/'));
      expect(config.normalizedRemoteDirectory, '/Jotsy Backups/手机/');
      expect(
        config.remoteDirectoryUri.toString(),
        'https://nas.example.com:5006/webdav/Jotsy%20Backups/%E6%89%8B%E6%9C%BA/',
      );
      expect(config.isConfigured, isTrue);
    });

    test(
      'decodes percent-encoded remoteDirectory config input without double-decoding file paths',
      () {
        final config = WebDavConfig(
          serverUrl: 'https://dav.example.com/dav/',
          username: 'u',
          password: 'p',
          remoteDirectory: '/My%20Backups/%E6%89%8B%E6%9C%BA/',
        ).validate();

        expect(config.normalizedRemoteDirectory, '/My Backups/手机/');
        expect(
          config.remoteDirectoryUri.toString(),
          'https://dav.example.com/dav/My%20Backups/%E6%89%8B%E6%9C%BA/',
        );
        // 来自 PROPFIND 的已解码文件名包含字面 %20 时不再二次解码。
        expect(
          config.resolveRemoteUri('/My Backups/a%20b.zip').toString(),
          'https://dav.example.com/dav/My%20Backups/a%2520b.zip',
        );
      },
    );

    test(
      'preserves literal %20, # and Chinese paths without double-decoding',
      () {
        final config = WebDavConfig(
          serverUrl: 'http://192.168.1.2:5244/dav/阿里云盘/100%25/',
          username: 'u',
          password: 'p',
          remoteDirectory: '/Jotsy #1/',
        ).validate();

        expect(config.basePathSegments, ['dav', '阿里云盘', '100%']);
        expect(
          config.baseUri.toString(),
          'http://192.168.1.2:5244/dav/%E9%98%BF%E9%87%8C%E4%BA%91%E7%9B%98/100%25/',
        );
        expect(
          config.resolveRemoteUri('/Jotsy #1/backup%20#1.zip').toString(),
          'http://192.168.1.2:5244/dav/%E9%98%BF%E9%87%8C%E4%BA%91%E7%9B%98/'
          '100%25/Jotsy%20%231/backup%2520%231.zip',
        );
      },
    );

    test('allows root remote directory / and strips userInfo from baseUri', () {
      final subPathConfig = WebDavConfig(
        serverUrl: 'https://u:p@dav.jianguoyun.com/dav/Jotsy/',
        username: 'me@example.com',
        password: 'app-password',
        remoteDirectory: '/',
      ).validate();

      expect(
        subPathConfig.baseUri.toString(),
        'https://dav.jianguoyun.com/dav/Jotsy/',
      );
      expect(subPathConfig.normalizedRemoteDirectory, '/');
      expect(
        subPathConfig.resolveRemoteUri('/backup.zip').toString(),
        'https://dav.jianguoyun.com/dav/Jotsy/backup.zip',
      );
      expect(joinWebDavRemotePath('/', 'backup.zip'), '/backup.zip');

      final rootHostConfig = WebDavConfig(
        serverUrl: 'https://u123-sub1.your-storagebox.de',
        username: 'u123-sub1',
        password: 'secret',
        remoteDirectory: '/',
      ).validate();
      expect(
        rootHostConfig.remoteDirectoryUri.toString(),
        'https://u123-sub1.your-storagebox.de/',
      );
      expect(
        rootHostConfig.resolveRemoteUri('/', directory: false).toString(),
        'https://u123-sub1.your-storagebox.de/',
      );
    });

    test('rejects empty remote directory and parent traversal file names', () {
      expect(
        () => WebDavConfig(
          serverUrl: 'https://dav.example.com/dav/',
          username: 'u',
          password: 'p',
          remoteDirectory: '   ',
        ).validate(),
        throwsA(isA<WebDavConfigException>()),
      );
      expect(
        () => joinWebDavRemotePath('/jotsy/', '..'),
        throwsA(isA<WebDavConfigException>()),
      );
    });

    test('all WebDAV presets provide valid URLs and templates', () {
      for (final preset in <CloudBackupPreset>[
        customWebDavPreset,
        ...webDavPresets,
      ]) {
        final sampleUrl = preset.url ?? preset.urlTemplate!;
        final config = WebDavConfig(
          serverUrl: sampleUrl,
          username: 'user',
          password: 'password',
          remoteDirectory: preset.initialConfig()['remoteDirectory']! as String,
        ).validate();
        expect(config.baseUri.path, endsWith('/'), reason: preset.id);
        expect(config.remoteDirectoryUri.path, endsWith('/jotsy/'));
      }
      final pan123 = webDavPresets.firstWhere((p) => p.id == '123pan');
      expect(pan123.url, 'https://webdav.123pan.cn/webdav/');
      final cd2 = webDavPresets.firstWhere((p) => p.id == 'clouddrive2');
      expect(cd2.urlTemplate, endsWith('/dav/'));
    });

    test('rejects unsupported server urls and missing host', () {
      expect(
        () => WebDavConfig(
          serverUrl: 'ftp://nas.example.com/dav',
          username: 'u',
          password: 'p',
          remoteDirectory: '/jotsy',
        ).validate(),
        throwsA(isA<WebDavConfigException>()),
      );

      expect(
        () => WebDavConfig(
          serverUrl: 'https:///dav',
          username: 'u',
          password: 'p',
          remoteDirectory: '/jotsy',
        ).validate(),
        throwsA(isA<WebDavConfigException>()),
      );
    });
  });

  group('WebDavManifest', () {
    test('round-trips backup entries and ignores malformed items', () {
      final manifest = WebDavManifest.fromJson(<String, Object?>{
        'formatVersion': 1,
        'updatedAt': '2026-06-15T10:00:00.000Z',
        'backups': <Object?>[
          <String, Object?>{
            'fileName': 'jotsy_backup_20260615_100000.zip',
            'path': '/jotsy/jotsy_backup_20260615_100000.zip',
            'size': 12,
            'createdAt': '2026-06-15T10:00:00.000Z',
          },
          <String, Object?>{'fileName': ''},
          'invalid',
        ],
      });

      expect(manifest.backups, hasLength(1));
      expect(
        manifest.backups.single.fileName,
        'jotsy_backup_20260615_100000.zip',
      );
      expect(manifest.toJson()['formatVersion'], 1);
      expect((manifest.toJson()['backups'] as List<Object?>), hasLength(1));
    });

    test('sorts newest backups first by created time and name fallback', () {
      final older = WebDavBackupEntry(
        fileName: 'jotsy_backup_20260614_090000.zip',
        remotePath: '/jotsy/jotsy_backup_20260614_090000.zip',
        size: 10,
        createdAt: DateTime.utc(2026, 6, 14, 9),
      );
      final newer = WebDavBackupEntry(
        fileName: 'jotsy_backup_20260615_090000.zip',
        remotePath: '/jotsy/jotsy_backup_20260615_090000.zip',
        size: 20,
        createdAt: DateTime.utc(2026, 6, 15, 9),
      );
      final unknown = WebDavBackupEntry(
        fileName: 'jotsy_backup_unknown.zip',
        remotePath: '/jotsy/jotsy_backup_unknown.zip',
        size: null,
        createdAt: null,
      );

      final sorted = WebDavManifest.sortedBackups(<WebDavBackupEntry>[
        older,
        unknown,
        newer,
      ]);

      expect(sorted.map((entry) => entry.fileName), <String>[
        'jotsy_backup_20260615_090000.zip',
        'jotsy_backup_20260614_090000.zip',
        'jotsy_backup_unknown.zip',
      ]);
    });
  });
}
