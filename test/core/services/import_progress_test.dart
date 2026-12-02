import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/services/backup_archive_io.dart';
import 'package:node_diary/core/services/backup_import_models.dart';
import 'package:node_diary/core/services/data_archive_service.dart';
import 'package:node_diary/core/services/isolate_progress_runner.dart';
import 'package:node_diary/core/services/journal_import_models.dart';
import 'package:node_diary/core/services/journal_import_service.dart';
import 'package:path/path.dart' as p;

import '../../support/backup_test_fixture.dart';
import '../../support/tianyue_backup_fixture.dart';

int _sumWithProgress(int count, void Function(int progress) report) {
  var total = 0;
  for (var i = 1; i <= count; i++) {
    total += i;
    report(i);
  }
  return total;
}

int _throwFormatError(int _, void Function(int progress) report) {
  report(1);
  throw const JournalImportFormatException(
    JournalImportSource.tianyueDiary,
    encrypted: true,
  );
}

int? _returnNullWithProgress(int _, void Function(int progress) report) {
  report(1);
  report(2);
  return null;
}

List<String> _exitWithOpenPort(int count, void Function(int progress) report) {
  // 留一个未关闭的端口：只有真正经 Isolate.exit 结束时 worker 才会立刻终止，
  // 不会因端口未关而滞留后台 isolate。
  RawReceivePort();
  final items = <String>[];
  for (var i = 1; i <= count; i++) {
    items.add('entry-$i');
    report(i);
  }
  return items;
}

class _UnsendableError implements Exception {
  _UnsendableError(this.port);
  final RawReceivePort port;

  @override
  String toString() => 'unsendable error';
}

int _throwUnsendableError(int _, void Function(int progress) report) {
  report(1);
  throw _UnsendableError(RawReceivePort());
}

Object _returnUnsendableResult(int _, void Function(int progress) report) {
  report(1);
  return RawReceivePort();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('runIsolateWithProgress', () {
    test('streams progress updates and returns computed result', () async {
      final reported = <int>[];
      final result = await runIsolateWithProgress<int, int, int>(
        args: 5,
        compute: _sumWithProgress,
        onProgress: reported.add,
      );
      expect(result, 15);
      expect(reported, <int>[1, 2, 3, 4, 5]);
    });

    test('works when onProgress is omitted', () async {
      final result = await runIsolateWithProgress<int, int, int>(
        args: 4,
        compute: _sumWithProgress,
      );
      expect(result, 10);
    });

    test('propagates typed exceptions from worker isolate', () async {
      final reported = <int>[];
      await expectLater(
        runIsolateWithProgress<int, int, int>(
          args: 0,
          compute: _throwFormatError,
          onProgress: reported.add,
        ),
        throwsA(
          isA<JournalImportFormatException>()
              .having(
                (e) => e.source,
                'source',
                JournalImportSource.tianyueDiary,
              )
              .having((e) => e.encrypted, 'encrypted', isTrue),
        ),
      );
      expect(reported, <int>[1]);
    });

    test(
      'distinguishes null return value from unexpected isolate exit',
      () async {
        final reported = <int>[];
        final result = await runIsolateWithProgress<int, int, int?>(
          args: 0,
          compute: _returnNullWithProgress,
          onProgress: reported.add,
        );
        expect(result, isNull);
        expect(reported, <int>[1, 2]);
      },
    );

    test(
      'terminates worker via Isolate.exit and preserves progress order',
      () async {
        final reported = <int>[];
        final result = await runIsolateWithProgress<int, int, List<String>>(
          args: 4,
          compute: _exitWithOpenPort,
          onProgress: reported.add,
        );
        expect(result, <String>['entry-1', 'entry-2', 'entry-3', 'entry-4']);
        expect(reported, <int>[1, 2, 3, 4]);
      },
    );

    test(
      'falls back to StateError when thrown exception is unsendable',
      () async {
        final reported = <int>[];
        await expectLater(
          runIsolateWithProgress<int, int, int>(
            args: 0,
            compute: _throwUnsendableError,
            onProgress: reported.add,
          ),
          throwsA(
            isA<StateError>().having(
              (e) => e.message,
              'message',
              contains('unsendable error'),
            ),
          ),
        );
        expect(reported, <int>[1]);
      },
    );

    test(
      'reports RemoteError when final result cannot be transferred',
      () async {
        final reported = <int>[];
        await expectLater(
          runIsolateWithProgress<int, int, Object>(
            args: 0,
            compute: _returnUnsendableResult,
            onProgress: reported.add,
          ),
          throwsA(isA<RemoteError>()),
        );
        expect(reported, <int>[1]);
      },
    );
  });

  group('BackupArchiveIO.extract progress', () {
    late Directory temp;

    setUp(() async {
      temp = await Directory.systemTemp.createTemp('extract_progress_test_');
    });

    tearDown(() async {
      if (await temp.exists()) {
        await temp.delete(recursive: true);
      }
    });

    test('reports byte progress monotonically up to total bytes', () async {
      final payloadA = List<int>.filled(600 * 1024, 0x41);
      final payloadB = List<int>.filled(700 * 1024, 0x42);
      final archive = Archive()
        ..addFile(ArchiveFile('a.bin', payloadA.length, payloadA))
        ..addFile(ArchiveFile('sub/b.bin', payloadB.length, payloadB));
      final zipFile = File(p.join(temp.path, 'sample.zip'))
        ..writeAsBytesSync(ZipEncoder().encode(archive));

      final events = <(int, int)>[];
      final out = Directory(p.join(temp.path, 'out'));
      await BackupArchiveIO.extract(
        zipFile.path,
        out,
        onProgress: (done, total) => events.add((done, total)),
      );

      final expectedTotal = payloadA.length + payloadB.length;
      expect(events, isNotEmpty);
      expect(events.first, (0, expectedTotal));
      expect(events.last, (expectedTotal, expectedTotal));
      for (var i = 1; i < events.length; i++) {
        expect(events[i].$1, greaterThanOrEqualTo(events[i - 1].$1));
        expect(events[i].$2, expectedTotal);
      }
    });

    test('counts only selected entries when filter is provided', () async {
      final payloadA = List<int>.filled(1024, 0x31);
      final payloadB = List<int>.filled(4096, 0x32);
      final archive = Archive()
        ..addFile(ArchiveFile('keep.json', payloadA.length, payloadA))
        ..addFile(ArchiveFile('skip.bin', payloadB.length, payloadB));
      final zipFile = File(p.join(temp.path, 'filtered.zip'))
        ..writeAsBytesSync(ZipEncoder().encode(archive));

      final events = <(int, int)>[];
      await BackupArchiveIO.extract(
        zipFile.path,
        Directory(p.join(temp.path, 'out_filtered')),
        only: const <String>{'keep.json'},
        onProgress: (done, total) => events.add((done, total)),
      );

      expect(events, isNotEmpty);
      expect(events.first, (0, payloadA.length));
      expect(events.last, (payloadA.length, payloadA.length));
    });
  });

  group('End-to-end import progress reporting', () {
    late BackupTestFixture fixture;

    setUp(() async {
      fixture = await BackupTestFixture.create();
    });

    tearDown(() async {
      await fixture.dispose();
    });

    test(
      'Tianyue encrypted ZIP reports extract, decrypt, parse, audio probe, preview and import stages',
      () async {
        final work = Directory(p.join(fixture.temporary.path, 'tianyue_work'))
          ..createSync(recursive: true);
        final tianyue = TianyueBackupFixture(work);
        final ts = DateTime(2026, 4, 1, 9, 0).millisecondsSinceEpoch ~/ 1000;
        tianyue.asset('Assets/Audios/voice.m4a', <int>[1, 2, 3, 4, 5, 6]);
        tianyue.diary(
          1,
          title: 'Day 1',
          content: jsonEncode(<Object?>[
            <String, Object?>{'insert': 'Hello Tianyue\n'},
          ]),
          plainContent: 'Hello Tianyue',
          diaryAt: ts,
        );
        tianyue.media(
          1,
          diaryId: 1,
          type: 2,
          application: 1,
          path: 'Assets/Audios/voice.m4a',
          name: 'voice.m4a',
        );
        tianyue.diary(
          2,
          title: 'Day 2',
          content: jsonEncode(<Object?>[
            <String, Object?>{'insert': 'Second note\n'},
          ]),
          plainContent: 'Second note',
          diaryAt: ts + 3600,
        );
        final zip = tianyue.pack(encrypted: true);

        final prepareEvents = <BackupImportProgress>[];
        final session = await JournalImportService.prepare(
          database: fixture.database,
          source: JournalImportSource.tianyueDiary,
          filePath: zip.path,
          audioDurationProbe: (_) async => const Duration(seconds: 5),
          onProgress: prepareEvents.add,
        );
        try {
          final stages = prepareEvents.map((e) => e.stage).toList();
          expect(stages, contains(BackupImportStage.extracting));
          expect(stages, contains(BackupImportStage.decrypting));
          expect(stages, contains(BackupImportStage.parsing));
          expect(stages, contains(BackupImportStage.probingAudio));
          expect(stages, contains(BackupImportStage.buildingPreview));

          final extractFinal = prepareEvents
              .where(
                (e) => e.stage == BackupImportStage.extracting && e.isByteUnit,
              )
              .last;
          expect(extractFinal.fraction, 1.0);

          final decryptFinal = prepareEvents
              .where(
                (e) =>
                    e.stage == BackupImportStage.decrypting &&
                    e.fraction != null,
              )
              .last;
          expect(decryptFinal.fraction, 1.0);

          final parseFinal = prepareEvents
              .where(
                (e) =>
                    e.stage == BackupImportStage.parsing && e.fraction != null,
              )
              .last;
          expect(parseFinal.done, 2);
          expect(parseFinal.total, 2);

          final audioFinal = prepareEvents
              .where((e) => e.stage == BackupImportStage.probingAudio)
              .last;
          expect(audioFinal.done, 1);
          expect(audioFinal.total, 1);

          final applyEvents = <BackupImportProgress>[];
          final result = await session.apply(
            database: fixture.database,
            mode: BackupImportMode.merge,
            onProgress: applyEvents.add,
          );
          expect(result.addedDiaries, 2);
          final importFinal = applyEvents
              .where(
                (e) =>
                    e.stage == BackupImportStage.importing &&
                    e.fraction != null,
              )
              .last;
          expect(importFinal.done, 2);
          expect(importFinal.total, 2);
          expect(importFinal.fraction, 1.0);
        } finally {
          await session.dispose();
        }
      },
    );

    test(
      'DataArchiveService inspectZip and importFromZip report extracting and importing progress',
      () async {
        await fixture.database.createDiary(
          title: 'First',
          contentDocJson: jsonEncode(<Object?>[
            <String, Object?>{'insert': 'Body 1\n'},
          ]),
          contentText: 'Body 1',
          metadataJson: '{}',
        );
        await fixture.database.createDiary(
          title: 'Second',
          contentDocJson: jsonEncode(<Object?>[
            <String, Object?>{'insert': 'Body 2\n'},
          ]),
          contentText: 'Body 2',
          metadataJson: '{}',
        );
        final zip = await DataArchiveService.exportToZip(
          database: fixture.database,
          settingsService: fixture.settings,
        );
        final target = await BackupTestFixture.create();
        try {
          final inspectEvents = <BackupImportProgress>[];
          final preview = await DataArchiveService.inspectZip(
            database: target.database,
            zipPath: zip.path,
            onProgress: inspectEvents.add,
          );
          expect(preview.diaryCount, 2);
          expect(
            inspectEvents.map((e) => e.stage),
            containsAllInOrder(<BackupImportStage>[
              BackupImportStage.extracting,
              BackupImportStage.buildingPreview,
            ]),
          );

          final importEvents = <BackupImportProgress>[];
          final result = await DataArchiveService.importFromZip(
            database: target.database,
            settingsService: target.settings,
            zipPath: zip.path,
            mode: BackupImportMode.merge,
            onProgress: importEvents.add,
          );
          expect(result.addedDiaries, 2);
          final extractFinal = importEvents
              .where(
                (e) => e.stage == BackupImportStage.extracting && e.isByteUnit,
              )
              .last;
          expect(extractFinal.fraction, 1.0);
          final writeFinal = importEvents
              .where(
                (e) =>
                    e.stage == BackupImportStage.importing &&
                    e.fraction != null,
              )
              .last;
          expect(writeFinal.done, 2);
          expect(writeFinal.total, 2);
        } finally {
          await target.dispose();
        }
      },
    );
  });
}
