import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/diary_blocks/diary_blocks_codec.dart';
import 'package:node_diary/core/services/ai/ai_http.dart';
import 'package:node_diary/core/services/app_diagnostics.dart';
import 'package:node_diary/core/services/backup_diagnostics.dart';
import 'package:node_diary/core/services/cloud_backup_incremental_state.dart';
import 'package:node_diary/core/services/cloud_backup_models.dart';
import 'package:node_diary/core/services/data_archive_service.dart';
import 'package:node_diary/core/services/diary_media_storage_service.dart';
import 'package:node_diary/core/services/log_recorder.dart';
import 'package:node_diary/core/services/log_recording_hooks.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../support/backup_test_fixture.dart';
import '../../support/webdav_test_server.dart';
import 'ai/ai_test_server.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late BackupTestFixture fixture;
  late LogRecorder recorder;

  setUp(() async {
    PackageInfo.setMockInitialValues(
      appName: 'Jotsy',
      packageName: 'test',
      version: '1',
      buildNumber: '1',
      buildSignature: '',
    );
    fixture = await BackupTestFixture.create();
    recorder = LogRecorder(root: () async => fixture.documents);
  });

  tearDown(() async {
    await recorder.stop();
    await fixture.dispose();
  });

  Future<String> readLog() async {
    await recorder.stop();
    return (await recorder.history()).single.file.readAsString();
  }

  test(
    'open database records operation, known table, count, rollback and failures without SQL',
    () async {
      final db = fixture.database;
      await db.customSelect('SELECT 1').get();
      await recorder.start();
      await db
          .customSelect("SELECT * FROM diaries WHERE title = 'private-title'")
          .get();
      await expectLater(
        db.transaction(() async {
          await db.customUpdate("UPDATE diaries SET title = 'private-content'");
          throw StateError('private-error');
        }),
        throwsStateError,
      );
      await expectLater(
        db.customSelect('SELECT * FROM private_table').get(),
        throwsA(anything),
      );
      final log = await readLog();
      expect(log, contains('db select table=diaries'));
      expect(log, contains('rows=0'));
      expect(log, contains('db update table=diaries'));
      expect(log, contains('db rollback'));
      expect(log, contains('db select failed'));
      expect(log, isNot(contains('private')));
      expect(log, isNot(contains('SELECT')));
    },
  );

  test(
    'draft, publish and failed edits keep business context without diary data',
    () async {
      final db = fixture.database;
      await db.customSelect('SELECT 1').get();
      final body = jsonEncode(diaryBlocksFromPlainText('private-body'));
      await recorder.start();
      final draft = await db.saveDiaryDraft(
        title: 'private-title',
        contentText: 'private-body',
        payload: body,
      );
      final id = await db.createDiary(
        title: 'private-title',
        contentDocJson: body,
        contentText: 'private-body',
        metadataJson: '{}',
      );
      await db.updateDiaryContent(
        diaryId: id,
        contentDocJson: body,
        contentText: 'private-body',
      );
      await expectLater(
        db.updateDiary(
          diaryId: 'private-missing',
          title: 'private-title',
          contentDocJson: body,
          contentText: 'private-body',
          metadataJson: '{}',
        ),
        throwsStateError,
      );
      final log = await readLog();
      expect(log, contains('saveDiaryDraft done'));
      expect(log, contains('createDiary done'));
      expect(log, contains('updateDiaryContent done'));
      expect(log, contains('updateDiary failed'));
      expect(log, isNot(contains('private')));
      expect(log, isNot(contains(draft)));
      expect(log, isNot(contains(id)));
    },
  );

  test(
    'real archive round trip and media import record stages without file paths or text',
    () async {
      await recorder.start();
      await DiaryMediaStorageService.importFile(
        kind: DiaryMediaKind.attachment,
        fileName: 'private-attachment.txt',
        bytes: [1, 2, 3],
      );
      final archive = await DataArchiveService.exportToZip(
        database: fixture.database,
        settingsService: fixture.settings,
      );
      await DataArchiveService.inspectZip(
        database: fixture.database,
        zipPath: archive.path,
      );
      await DataArchiveService.importFromZip(
        database: fixture.database,
        settingsService: fixture.settings,
        zipPath: archive.path,
      );
      final log = await readLog();
      expect(log, contains('mediaImport kind=attachment done'));
      expect(log, contains('archiveExport done'));
      expect(log, contains('archiveInspect done'));
      expect(log, contains('archiveRestore kind=replaceAll done'));
      expect(log, isNot(contains('private-attachment')));
      expect(log, isNot(contains(fixture.root.path)));
      expect(log, isNot(contains(archive.path)));
    },
  );

  test(
    'HTTP records status and elapsed time without exposing headers, URL or bodies',
    () async {
      final server = await AiTestServer.start();
      addTearDown(server.close);
      server.handler = (_, response) async {
        response.statusCode = 401;
        response.write('secret-response');
      };
      await recorder.start();
      final response = await AiHttp(clientFactory: realFixtureHttpClient).send(
        'POST',
        Uri.parse('${server.baseUrl}/secret-path?key=secret-token'),
        headers: const {
          'Authorization': 'Bearer secret-key',
          'Cookie': 'secret-cookie',
        },
        jsonBody: const {'prompt': 'secret-prompt'},
        firstByteTimeout: const Duration(seconds: 5),
      );
      expect(await response.readText(), 'secret-response');
      await expectLater(
        AppDiagnostics.request(
          HttpService.weather,
          'secret-method',
          () async => throw const SocketException('secret-host'),
        ),
        throwsA(isA<SocketException>()),
      );
      final log = await readLog();
      expect(log, contains(RegExp(r'http ai POST failed \d+ms status=401')));
      expect(log, contains('http weather OTHER failed'));
      expect(log, contains('SocketException'));
      expect(log, isNot(contains('secret')));
      expect(log, isNot(contains(server.baseUrl)));
    },
  );

  test(
    'auto backup status and errors survive database bursts and do not leak between sessions',
    () async {
      await recorder.start();
      final first = AppDiagnostics.active!;
      final old = first.begin(DiagnosticOperation.localRestore);
      for (var i = 0; i < 80; i++) {
        await first.database(DbOperation.select, () async => []);
      }
      await traceBackup<CloudAutoBackupStatus?>(
        DiagnosticOperation.cloudAutoBackup,
        () async => null,
      );
      await traceBackup(
        DiagnosticOperation.localAutoBackup,
        () async => CloudAutoBackupStatus(
          at: DateTime.now(),
          outcome: CloudAutoBackupOutcome.failed,
          failure: CloudBackupFailure.storageFull,
        ),
      );
      final log = await readLog();
      expect(log, contains('database limit reached'));
      expect(log, contains('cloudAutoBackup skipped'));
      expect(log, contains('localAutoBackup failed'));
      expect(log, contains('reason=storageFull'));
      expect(AppDiagnostics.active, isNull);
      await recorder.start();
      old.finish(error: StateError('secret'));
      await recorder.stop();
      final latest = await (await recorder.history()).first.file.readAsString();
      expect(latest, isNot(contains('localRestore')));
    },
  );

  test('native diagnostics only retain known events and integer values', () {
    expect(
      androidDiagnosticLabel({
        'event': 'trimMemory',
        'value': 80,
        'uri': 'secret',
      }),
      'android trimMemory=80',
    );
    expect(
      androidDiagnosticLabel({'event': 'activityLaunch', 'value': 'secret'}),
      'android activityLaunch',
    );
    expect(androidDiagnosticLabel({'event': 'secret', 'value': 1}), isNull);
    expect(androidDiagnosticLabel('secret'), isNull);
  });

  test('debug message classification only keeps approved words', () {
    expect(
      diagnosticPrintLabel(
        'LAN sync write secret failed: SocketException: https://secret',
      ),
      'lanSync failed SocketException',
    );
    expect(diagnosticPrintLabel('private diary'), 'message');
  });
}
