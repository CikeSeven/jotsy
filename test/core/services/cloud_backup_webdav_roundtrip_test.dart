import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/diary_blocks/diary_blocks_media.dart';
import 'package:node_diary/core/database/audio_embed_codec.dart';
import 'package:node_diary/core/services/diary_audio_storage_service.dart';
import 'package:node_diary/core/services/diary_media_storage_service.dart';
import 'package:node_diary/core/services/backup_import_models.dart';
import 'package:node_diary/core/services/cloud_backup_incremental.dart';
import 'package:node_diary/core/services/cloud_backup_models.dart';
import 'package:node_diary/core/services/cloud_backup_service.dart';
import 'package:node_diary/core/services/cloud_backup_settings_service.dart';
import 'package:node_diary/core/services/cloud_backup_target.dart';
import 'package:node_diary/core/services/webdav_client.dart';
import 'package:path/path.dart' as p;

import '../../support/backup_test_fixture.dart';
import '../../support/webdav_test_server.dart';
import '../../support/diary_content_test_helpers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late BackupTestFixture fixture;
  setUp(() async => fixture = await BackupTestFixture.create());
  tearDown(() => fixture.dispose());

  for (final password in [null, 'audit-password']) {
    test(
      'WebDAV backup location preserves mixed media, drafts and recycle bin (${password == null ? 'plain' : 'encrypted'})',
      () async {
        final remoteRoot = await Directory(
          p.join(fixture.root.path, 'remote'),
        ).create();
        final server = await startWebDavFixture(remoteRoot);
        final targets = await CloudBackupSettingsService.create();
        addTearDown(() async {
          targets.dispose();
          await server.close(force: true);
        });
        final target = CloudBackupTarget.create(
          kind: CloudBackupKind.webDav,
          config: {
            'serverUrl': 'http://${server.address.host}:${server.port}/',
            'username': 'audit',
            'password': 'local-fixture-only',
            'remoteDirectory': '/backups/',
          },
        );
        await targets.saveTarget(target);
        final sync = CloudBackupService(
          database: fixture.database,
          settingsService: fixture.settings,
          targets: targets,
          webDavClientFactory: (config) => WebDavClient(
            config: config,
            clientFactory: realFixtureHttpClient,
          ),
        );

        const audioBytes = [0, 255, 1, 254, 128];
        const videoBytes = [3, 0, 255, 129, 2];
        const attachmentBytes = [10, 255, 0, 200];
        const duplicateBytes = [99, 98, 97];
        const storage = DiaryAudioStorageService();
        final pending = await storage.createPendingPath();
        await File(pending).writeAsBytes(audioBytes);
        final audioPath = await storage.persistRecording(pending);
        final audio = DiaryAudioAttachment(
          path: audioPath,
          duration: const Duration(seconds: 7),
          name: '会议录音',
          waveform: const [0.1, 0.8],
        );
        final video = await DiaryMediaStorageService.importFile(
          kind: DiaryMediaKind.video,
          fileName: '旅行.mp4',
          bytes: videoBytes,
        );
        final attachment = await DiaryMediaStorageService.importFile(
          kind: DiaryMediaKind.attachment,
          fileName: '会议 报告.pdf',
          bytes: attachmentBytes,
        );
        final duplicate = await DiaryMediaStorageService.importFile(
          kind: DiaryMediaKind.attachment,
          fileName: '会议 报告.pdf',
          bytes: duplicateBytes,
        );
        final pathsAndBytes = {
          p.relative(audioPath, from: fixture.documents.path): audioBytes,
          p.relative(video.path, from: fixture.documents.path): videoBytes,
          p.relative(attachment.path, from: fixture.documents.path):
              attachmentBytes,
          p.relative(duplicate.path, from: fixture.documents.path):
              duplicateBytes,
        };
        final content = jsonEncode([
          {
            'insert': {'audio': audio.encode()},
          },
          {'insert': '\n'},
          {
            'insert': {'video': video.path},
          },
          {'insert': '\n'},
          {
            'insert': {'attachment': attachment.encode()},
          },
          {'insert': '\n'},
          {
            'insert': {'attachment': duplicate.encode()},
          },
          {'insert': '\n'},
        ]);
        final diaryId = await fixture.database.createDiary(
          title: 'mixed media',
          contentDocJson: content,
          contentText: '',
          metadataJson: '{}',
        );
        await fixture.database.softDeleteDiary(diaryId);
        await fixture.database.saveDiaryDraft(
          title: '',
          contentText: '',
          payload: jsonEncode({
            'title': '',
            'contentDocJson': content,
            'contentText': '',
          }),
        );

        final entry = await sync.uploadCurrentBackup(
          target,
          zipPassword: password,
        );
        final listed = (await sync.listBackups(target)).zips;
        expect(listed.map((backup) => backup.fileName), [entry.fileName]);
        // manifest 记录的创建时间与文件名推断一致，manifest 本身不算备份。
        expect(
          listed.single.createdAt!.isAtSameMomentAs(entry.createdAt!),
          isTrue,
        );
        final localZip = await sync.downloadBackup(target, entry);
        expect(
          await sync.isLocalBackupPasswordProtected(localZip),
          password != null,
        );
        await fixture.documents.delete(recursive: true);
        fixture.documents = await Directory(
          p.join(fixture.root.path, 'restored_documents'),
        ).create();
        await sync.restoreFromLocalBackup(
          zipFile: localZip,
          zipPassword: password,
          mode: BackupImportMode.replaceAll,
        );

        final restored = await fixture.database
            .select(fixture.database.diaries)
            .getSingle();
        expect(restored.diaryId, diaryId);
        expect(restored.isDeleted, isTrue);
        final expectedPaths = pathsAndBytes.keys
            .map((relative) => p.join(fixture.documents.path, relative))
            .toSet();
        expect({
          ...extractDiaryAudioPaths(restored.content),
          ...extractDiaryFilePaths(restored.content),
        }, expectedPaths);
        final draft =
            jsonDecode(
                  (await fixture.database
                          .select(fixture.database.diaryDrafts)
                          .getSingle())
                      .payload,
                )
                as Map;
        expect(draft['contentDocJson'], restored.content);
        for (final item in pathsAndBytes.entries) {
          expect(
            await File(p.join(fixture.documents.path, item.key)).readAsBytes(),
            item.value,
          );
        }
        final first = (diaryContentQuillOps(restored.content)).first as Map;
        final restoredAudio = DiaryAudioAttachment.tryDecode(
          (first['insert'] as Map)['audio'],
        )!;
        expect(restoredAudio.name, audio.name);
        expect(restoredAudio.duration, audio.duration);
        expect(restoredAudio.waveform, audio.waveform);
      },
    );
  }

  test(
    'WebDAV incremental backup restores on a fresh install without a manifest',
    () async {
      final remoteRoot = await Directory(
        p.join(fixture.root.path, 'remote'),
      ).create();
      final server = await startWebDavFixture(remoteRoot);
      final targets = await CloudBackupSettingsService.create();
      addTearDown(() async {
        targets.dispose();
        await server.close(force: true);
      });
      final target = CloudBackupTarget.create(
        kind: CloudBackupKind.webDav,
        config: {
          'serverUrl': 'http://${server.address.host}:${server.port}/',
          'username': 'audit',
          'password': 'local-fixture-only',
          'remoteDirectory': '/backups/',
        },
      );
      await targets.saveTarget(target);
      CloudBackupService service() => CloudBackupService(
        database: fixture.database,
        settingsService: fixture.settings,
        targets: targets,
        webDavClientFactory: (config) =>
            WebDavClient(config: config, clientFactory: realFixtureHttpClient),
      );
      await fixture.seedCurrentData();
      final media = {
        for (final entry in fixture.originalMedia.entries)
          p.relative(entry.key, from: fixture.documents.path): entry.value,
      };

      final first = service();
      final result = await first.backupIncremental(
        target,
        resolveChain: (context) async => CloudIncrementalChainChoice(
          chain: context.newChainId(),
          password: 'audit-password',
        ),
      );
      expect(result.outcome, CloudIncrementalBackupOutcome.uploaded);
      final remoteNames = Directory(
        p.join(remoteRoot.path, 'backups'),
      ).listSync().map((entity) => p.basename(entity.path)).toSet();
      expect(remoteNames.where((name) => name.endsWith('.pack')), hasLength(1));
      // manifest 只为完整备份 ZIP 而写，增量文件不多耗请求。
      expect(remoteNames, isNot(contains('manifest.json')));
      expect(
        (await first.backupIncremental(target)).outcome,
        CloudIncrementalBackupOutcome.unchanged,
      );

      await targets.updateOptions(target.id, (o) => o.withoutChain());
      fixture.documents = await Directory(
        p.join(fixture.root.path, 'fresh_install'),
      ).create();
      final second = service();
      final listing = await second.listBackups(target);
      expect(listing.zips, isEmpty);
      final snapshot = listing.incremental.snapshots.single;
      final opened = await second.openIncrementalSnapshot(
        target,
        snapshot,
        password: 'audit-password',
      );
      addTearDown(opened.dispose);
      await second.restoreIncremental(
        target,
        opened,
        mode: BackupImportMode.replaceAll,
      );
      for (final MapEntry(key: relative, value: bytes) in media.entries) {
        expect(
          await File(p.join(fixture.documents.path, relative)).readAsBytes(),
          bytes,
          reason: relative,
        );
      }

      await second.deleteIncrementalSnapshot(target, snapshot);
      final left = Directory(
        p.join(remoteRoot.path, 'backups'),
      ).listSync().map((entity) => p.basename(entity.path));
      expect(
        left.where((name) => name.endsWith('.idx') || name.endsWith('.snap')),
        isEmpty,
      );
    },
  );

  test(
    'WebDAV incremental backup works with Chinese serverUrl mount path and root remoteDirectory /',
    () async {
      final remoteRoot = await Directory(
        p.join(fixture.root.path, 'remote_cn'),
      ).create();
      await Directory(
        p.join(remoteRoot.path, 'dav', '阿里云盘', '日记备份'),
      ).create(recursive: true);
      final server = await startWebDavFixture(remoteRoot);
      final targets = await CloudBackupSettingsService.create();
      addTearDown(() async {
        targets.dispose();
        await server.close(force: true);
      });
      final target = CloudBackupTarget.create(
        kind: CloudBackupKind.webDav,
        config: {
          'serverUrl':
              'http://${server.address.host}:${server.port}/dav/阿里云盘/日记备份/',
          'username': 'audit',
          'password': 'local-fixture-only',
          'remoteDirectory': '/',
        },
      );
      await targets.saveTarget(target);
      CloudBackupService service() => CloudBackupService(
        database: fixture.database,
        settingsService: fixture.settings,
        targets: targets,
        webDavClientFactory: (config) =>
            WebDavClient(config: config, clientFactory: realFixtureHttpClient),
      );
      await fixture.seedCurrentData();

      final uploader = service();
      final uploaded = await uploader.backupIncremental(
        target,
        resolveChain: (context) async => CloudIncrementalChainChoice(
          chain: context.newChainId(),
          password: '',
        ),
      );
      expect(uploaded.outcome, CloudIncrementalBackupOutcome.uploaded);
      // 第二次增量备份需要从 PROPFIND 列表下载已有 .idx，验证无双前缀 404。
      expect(
        (await uploader.backupIncremental(target)).outcome,
        CloudIncrementalBackupOutcome.unchanged,
      );

      final listing = await service().listBackups(target);
      expect(listing.incremental.snapshots, hasLength(1));
      final opened = await service().openIncrementalSnapshot(
        target,
        listing.incremental.snapshots.single,
        password: null,
      );
      addTearDown(opened.dispose);
      await service().restoreIncremental(
        target,
        opened,
        mode: BackupImportMode.replaceAll,
      );
    },
  );
}
