import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/services/diary_camera_capture_service.dart';
import 'package:node_diary/core/services/diary_media_storage_service.dart';
import 'package:path/path.dart' as p;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const camera = MethodChannel('com.jotsy.diary/camera_capture');
  const paths = MethodChannel('plugins.flutter.io/path_provider');
  late Directory root;
  late Directory cache;
  late Directory documents;

  setUp(() async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    root = await Directory.systemTemp.createTemp('jotsy_camera_');
    cache = Directory(p.join(root.path, 'Library', 'Caches'));
    documents = Directory(p.join(root.path, 'Documents'));
    messenger.setMockMethodCallHandler(
      paths,
      (call) async => switch (call.method) {
        'getTemporaryDirectory' => cache.path,
        'getApplicationDocumentsDirectory' => documents.path,
        _ => throw MissingPluginException(call.method),
      },
    );
  });

  tearDown(() async {
    messenger.setMockMethodCallHandler(camera, null);
    messenger.setMockMethodCallHandler(paths, null);
    debugDefaultTargetPlatformOverride = null;
    await root.delete(recursive: true);
  });

  Future<File> stage(String batch, String name) async {
    final file = File(p.join(cache.path, 'diary_camera', batch, name));
    await file.parent.create(recursive: true);
    return file.writeAsBytes([1, 2, 3]);
  }

  Future<void> expectFailure(Object? result) async {
    messenger.setMockMethodCallHandler(camera, (_) async => result);
    await expectLater(
      DiaryCameraCaptureService.capture(DiaryMediaKind.image),
      throwsA(
        isA<PlatformException>().having(
          (error) => error.code,
          'code',
          'capture_failed',
        ),
      ),
    );
  }

  for (final (kind, wireKind, name, directory) in [
    (DiaryMediaKind.image, 'image', 'IMG_1.jpg', 'diary_images'),
    (DiaryMediaKind.video, 'video', 'VID_1.mov', 'diary_videos'),
  ]) {
    test(
      'iOS $wireKind imports from Caches and discards only its batch',
      () async {
        final captured = await stage('current', name);
        final previous = await stage('previous', name);
        MethodCall? request;
        messenger.setMockMethodCallHandler(camera, (call) async {
          request = call;
          return [
            {'name': name, 'path': captured.path, 'size': 3},
          ];
        });

        final file = (await DiaryCameraCaptureService.capture(kind))!.single;
        expect(request?.method, 'capture');
        expect(request?.arguments, {'kind': wireKind});
        expect((file.name, file.path, file.size), (name, captured.path, 3));
        final stored = await DiaryMediaStorageService.importFile(
          kind: kind,
          fileName: file.name,
          sourcePath: file.path,
        );
        await DiaryMediaStorageService.discardPickerCopy(file.path);
        expect(
          p.isWithin(p.join(documents.path, directory), stored.path),
          isTrue,
        );
        expect(await File(stored.path).readAsBytes(), [1, 2, 3]);
        expect(await captured.parent.exists(), isFalse);
        expect(await previous.exists(), isTrue);
      },
    );
  }

  for (final (code, permission) in [
    ('camera_permission_denied', 'camera'),
    ('camera_permission_denied', 'microphone'),
    ('camera_unavailable', null),
    ('already_active', null),
    ('capture_failed', null),
  ]) {
    test(
      '$code (${permission ?? 'general'}) preserves details and permits retry',
      () async {
        final details = permission == null ? null : {'permission': permission};
        var attempts = 0;
        messenger.setMockMethodCallHandler(camera, (_) async {
          if (attempts++ == 0) {
            throw PlatformException(code: code, details: details);
          }
          return null;
        });
        await expectLater(
          DiaryCameraCaptureService.capture(DiaryMediaKind.video),
          throwsA(
            isA<PlatformException>()
                .having((e) => e.code, 'code', code)
                .having((e) => e.details, 'details', details),
          ),
        );
        expect(
          await DiaryCameraCaptureService.capture(DiaryMediaKind.image),
          isNull,
        );
        expect(attempts, 2);
      },
    );
  }

  test(
    'invalid results clean staged copies without deleting a private original',
    () async {
      final staged = await stage('bad', 'bad.mov');
      final original = File(p.join(documents.path, 'original.mov'));
      await original.parent.create(recursive: true);
      await original.writeAsBytes([4, 5]);
      messenger.setMockMethodCallHandler(
        camera,
        (_) async => [
          {'name': 'bad.mov', 'path': staged.path, 'size': 0},
          {'path': original.path},
        ],
      );
      await expectLater(
        DiaryCameraCaptureService.capture(DiaryMediaKind.video),
        throwsA(
          isA<PlatformException>().having(
            (e) => e.code,
            'code',
            'capture_failed',
          ),
        ),
      );
      expect(await staged.parent.exists(), isFalse);
      expect(await original.exists(), isTrue);
    },
  );

  test('a missing camera plugin is unavailable, not a cancellation', () async {
    await expectLater(
      DiaryCameraCaptureService.capture(DiaryMediaKind.video),
      throwsA(
        isA<PlatformException>().having(
          (error) => error.code,
          'code',
          'camera_unavailable',
        ),
      ),
    );
  });

  test('a stale, empty or inconsistent capture cannot enter storage', () async {
    for (final issue in ['missing', 'empty', 'short', 'name', 'not a list']) {
      final captured = await stage('batch', 'IMG.jpg');
      if (issue == 'missing') await captured.delete();
      if (issue == 'empty') await captured.writeAsBytes([]);
      final item = {
        'path': captured.path,
        'name': issue == 'name' ? '../IMG.jpg' : 'IMG.jpg',
        'size': issue == 'short' ? 4 : 3,
      };
      await expectFailure(issue == 'not a list' ? item : [item]);
      expect(await captured.parent.exists(), isFalse, reason: issue);
    }
  });

  test(
    'a valid-looking result cannot claim another picker or a private file',
    () async {
      for (final directory in [
        documents,
        Directory(p.join(cache.path, 'file_picker', 'batch')),
      ]) {
        await directory.create(recursive: true);
        final original = await File(
          p.join(directory.path, 'IMG.jpg'),
        ).writeAsBytes([4, 5]);
        await expectFailure([
          {'name': 'IMG.jpg', 'path': original.path, 'size': 2},
        ]);
        expect(await original.readAsBytes(), [4, 5]);
      }
    },
  );

  test('camera cleanup never follows a linked batch or file', () async {
    await documents.create(recursive: true);
    final original = await File(
      p.join(documents.path, 'IMG.jpg'),
    ).writeAsBytes([4, 5]);
    final batch = Directory(p.join(cache.path, 'diary_camera', 'batch'));
    await batch.create(recursive: true);
    await Link(p.join(batch.parent.path, 'alias')).create(documents.path);
    await Link(p.join(batch.path, 'IMG.jpg')).create(original.path);
    for (final name in ['alias', 'batch']) {
      await expectFailure([
        {
          'name': 'IMG.jpg',
          'path': p.join(batch.parent.path, name, 'IMG.jpg'),
          'size': 2,
        },
      ]);
      expect(await original.readAsBytes(), [4, 5]);
    }
  }, skip: Platform.isWindows);

  test('attachments and audio never invoke the camera', () async {
    var calls = 0;
    messenger.setMockMethodCallHandler(camera, (_) async => calls++);
    for (final kind in [DiaryMediaKind.attachment, DiaryMediaKind.audio]) {
      await expectLater(
        DiaryCameraCaptureService.capture(kind),
        throwsA(
          isA<PlatformException>().having(
            (e) => e.code,
            'code',
            'invalid_kind',
          ),
        ),
      );
    }
    expect(calls, 0);
  });
}
