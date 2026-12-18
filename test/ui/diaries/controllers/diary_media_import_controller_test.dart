import '../../../support/diary_content_test_helpers.dart';
import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/audio_embed_codec.dart';
import 'package:node_diary/core/database/diary_blocks/diary_blocks_media.dart';
import 'package:node_diary/core/database/file_embed_codec.dart';
import 'package:node_diary/core/services/diary_media_storage_service.dart';
import 'package:node_diary/ui/diaries/controllers/diary_media_import_controller.dart';
import 'package:path/path.dart' as p;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('plugins.flutter.io/path_provider');
  const galleryChannel = MethodChannel('com.jotsy.diary/video_gallery');
  const cameraChannel = MethodChannel('com.jotsy.diary/camera_capture');
  late Directory root;
  late File pickedFile;
  late DiaryEditorController documentController;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('jotsy_media_import_test_');
    pickedFile = File(p.join(root.path, 'picked.bin'));
    await pickedFile.writeAsBytes([1, 2, 3]);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (_) async => root.path);
    documentController = DiaryEditorController();
  });

  tearDown(() async {
    documentController.dispose();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(galleryChannel, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(cameraChannel, null);
    debugDefaultTargetPlatformOverride = null;
    await root.delete(recursive: true);
  });

  test(
    'Android video action imports from the gallery without invoking the file picker',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      var opened = false;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(galleryChannel, (call) async {
            opened = true;
            expect(call.method, 'pickVideos');
            return [
              {'name': 'gallery.mp4', 'path': pickedFile.path, 'size': 3},
            ];
          });
      final importer = DiaryMediaImportController();
      addTearDown(importer.dispose);
      expect(
        await importer.pickAndInsert(
          controller: documentController,
          kind: DiaryMediaKind.video,
          isCurrent: () => true,
        ),
        DiaryMediaImportOutcome.inserted,
      );
      expect(opened, isTrue);
      final paths = extractDiaryFilePaths(
        encodeDiaryDocumentToJson(documentController.document),
      );
      expect(paths, hasLength(1));
      expect(await File(paths.single).readAsBytes(), [1, 2, 3]);
    },
  );

  test(
    'cancelling Android gallery preserves the document and ends the import',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(galleryChannel, (_) async => null);
      final importer = DiaryMediaImportController();
      addTearDown(importer.dispose);
      expect(
        await importer.pickAndInsert(
          controller: documentController,
          kind: DiaryMediaKind.video,
          isCurrent: () => true,
        ),
        DiaryMediaImportOutcome.cancelled,
      );
      expect(documentController.document.toPlainText(), '\n');
      expect(importer.isBusy, isFalse);
    },
  );

  for (final (code, expected) in [
    ('permission_denied', DiaryMediaImportOutcome.permissionDenied),
    ('gallery_unavailable', DiaryMediaImportOutcome.pickerUnavailable),
    ('video_copy_failed', DiaryMediaImportOutcome.failed),
  ]) {
    test(
      'Android picker $code is recoverable and leaves content intact',
      () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        var attempts = 0;
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(galleryChannel, (_) async {
              if (attempts++ == 0) throw PlatformException(code: code);
              return [
                {'name': 'retry.mp4', 'path': pickedFile.path, 'size': 3},
              ];
            });
        final importer = DiaryMediaImportController();
        addTearDown(importer.dispose);
        final original = documentController.contentJson;
        expect(
          await importer.pickAndInsert(
            controller: documentController,
            kind: DiaryMediaKind.video,
            isCurrent: () => true,
          ),
          expected,
        );
        expect(documentController.contentJson, original);
        expect(importer.isBusy, isFalse);
        expect(importer.isCopying, isFalse);
        expect(
          await importer.pickAndInsert(
            controller: documentController,
            kind: DiaryMediaKind.video,
            isCurrent: () => true,
          ),
          DiaryMediaImportOutcome.inserted,
        );
      },
    );
  }

  test('denied source reads roll back an already copied attachment', () async {
    var imports = 0;
    String? copiedPath;
    final importer = DiaryMediaImportController(
      picker: (_) async => [
        PlatformFile(name: 'first.pdf', size: 3, path: pickedFile.path),
        PlatformFile(name: 'denied.pdf', size: 3, path: pickedFile.path),
      ],
      importer: (file, kind) async {
        if (imports++ == 1) {
          throw const FileSystemException(
            'Permission denied',
            '/selected/denied.pdf',
            OSError('Permission denied', 13),
          );
        }
        final imported = await DiaryMediaStorageService.importFile(
          kind: kind,
          fileName: file.name,
          sourcePath: file.path,
        );
        copiedPath = imported.path;
        return imported;
      },
    );
    addTearDown(importer.dispose);
    final original = documentController.contentJson;
    expect(
      await importer.pickAndInsert(
        controller: documentController,
        kind: DiaryMediaKind.attachment,
        isCurrent: () => true,
      ),
      DiaryMediaImportOutcome.permissionDenied,
    );
    expect(documentController.contentJson, original);
    expect(copiedPath, isNotNull);
    expect(await File(copiedPath!).exists(), isFalse);
    expect(await pickedFile.exists(), isTrue);
    expect(importer.isBusy, isFalse);
  });

  for (final kind in [DiaryMediaKind.video, DiaryMediaKind.attachment]) {
    test(
      '$kind import copies every selected file before inserting blocks',
      () async {
        // 内容不同的两份：内容相同的会共用一份（见下一个测试）。
        final secondFile = File(p.join(root.path, 'second.bin'));
        await secondFile.writeAsBytes([1, 2, 4]);
        final importer = DiaryMediaImportController(
          picker: (_) async => [
            PlatformFile(name: 'first.mp4', size: 3, path: pickedFile.path),
            PlatformFile(name: 'second.pdf', size: 3, path: secondFile.path),
          ],
        );
        addTearDown(importer.dispose);
        final result = await importer.pickAndInsert(
          controller: documentController,
          kind: kind,
          isCurrent: () => true,
        );
        expect(result, DiaryMediaImportOutcome.inserted);
        final content = encodeDiaryDocumentToJson(documentController.document);
        final paths = extractDiaryFilePaths(content);
        expect(paths, hasLength(2));
        expect(
          [for (final path in paths) await File(path).readAsBytes()],
          unorderedEquals(<List<int>>[
            [1, 2, 3],
            [1, 2, 4],
          ]),
        );
        for (final path in paths) {
          expect(
            p.isWithin(
              p.join(
                root.path,
                DiaryMediaStorageService.directoryNameFor(kind),
              ),
              path,
            ),
            isTrue,
          );
        }
        expect(documentController.flatSelection.baseOffset, 4);
        expect(importer.isBusy, isFalse);
        expect(importer.isCopying, isFalse);
      },
    );
  }

  test(
    'the same file picked twice inserts two blocks that share one copy',
    () async {
      final importer = DiaryMediaImportController(
        picker: (_) async => [
          PlatformFile(name: 'first.pdf', size: 3, path: pickedFile.path),
          PlatformFile(name: 'again.pdf', size: 3, path: pickedFile.path),
        ],
      );
      addTearDown(importer.dispose);
      expect(
        await importer.pickAndInsert(
          controller: documentController,
          kind: DiaryMediaKind.attachment,
          isCurrent: () => true,
        ),
        DiaryMediaImportOutcome.inserted,
      );
      final content = encodeDiaryDocumentToJson(documentController.document);
      final media = diaryContentMedia(content).toList();
      expect(media, hasLength(2));
      final shared = media.first.path!;
      expect(media.last.path, shared);
      expect(await File(shared).readAsBytes(), [1, 2, 3]);
      // 第二份新副本连同它的导入批次目录一起删掉了。
      final attachments = Directory(p.join(root.path, 'diary_attachments'));
      final files = await attachments
          .list(recursive: true)
          .where((entity) => entity is File)
          .toList();
      expect(files, hasLength(1));
      expect(await attachments.list().length, 1);
    },
  );

  test('picker cache copies are discarded once the import finishes', () async {
    // path_provider 的 mock 让临时目录与 documents 同为 root。
    final cached = File(p.join(root.path, 'file_picker', '1700', 'IMG_1.jpg'));
    await cached.parent.create(recursive: true);
    await cached.writeAsBytes([9, 9]);
    final importer = DiaryMediaImportController(
      picker: (_) async => [
        PlatformFile(name: 'IMG_1.jpg', size: 2, path: cached.path),
        PlatformFile(name: 'picked.bin', size: 3, path: pickedFile.path),
      ],
    );
    addTearDown(importer.dispose);

    expect(
      await importer.pickAndInsert(
        controller: documentController,
        kind: DiaryMediaKind.image,
        isCurrent: () => true,
      ),
      DiaryMediaImportOutcome.inserted,
    );

    expect(await cached.exists(), isFalse);
    expect(await cached.parent.exists(), isFalse);
    expect(await Directory(p.join(root.path, 'file_picker')).exists(), isTrue);
    // 选择器缓存之外的路径（桌面端原文件）不受影响。
    expect(await pickedFile.exists(), isTrue);
  });

  test('cancelling the picker leaves the document unchanged', () async {
    final importer = DiaryMediaImportController(picker: (_) async => null);
    addTearDown(importer.dispose);
    final original = documentController.document.toDelta().toJson();
    expect(
      await importer.pickAndInsert(
        controller: documentController,
        kind: DiaryMediaKind.attachment,
        isCurrent: () => true,
      ),
      DiaryMediaImportOutcome.cancelled,
    );
    expect(documentController.document.toDelta().toJson(), original);
    expect(importer.isBusy, isFalse);
  });

  test(
    'a failed batch removes copied files and inserts no incomplete content',
    () async {
      final importer = DiaryMediaImportController(
        picker: (_) async => [
          PlatformFile(name: 'good.pdf', size: 3, path: pickedFile.path),
          PlatformFile(
            name: 'missing.pdf',
            size: 3,
            path: p.join(root.path, 'missing.pdf'),
          ),
        ],
      );
      addTearDown(importer.dispose);
      expect(
        await importer.pickAndInsert(
          controller: documentController,
          kind: DiaryMediaKind.attachment,
          isCurrent: () => true,
        ),
        DiaryMediaImportOutcome.failed,
      );
      expect(documentController.document.toPlainText(), '\n');
      final directory = Directory(p.join(root.path, 'diary_attachments'));
      expect(await directory.list(recursive: true).toList(), isEmpty);
      expect(await pickedFile.exists(), isTrue);
    },
  );

  test(
    'leaving the editor during file copying discards the uncommitted copy',
    () async {
      final copied = await DiaryMediaStorageService.importFile(
        kind: DiaryMediaKind.attachment,
        fileName: 'pending.pdf',
        sourcePath: pickedFile.path,
      );
      final copyCompletion = Completer<DiaryFileAttachment>();
      final importer = DiaryMediaImportController(
        picker: (_) async => [PlatformFile(name: 'pending.pdf', size: 3)],
        importer: (_, _) => copyCompletion.future,
      );
      final importing = importer.pickAndInsert(
        controller: documentController,
        kind: DiaryMediaKind.attachment,
        isCurrent: () => true,
      );
      await Future<void>.delayed(Duration.zero);
      expect(importer.isCopying, isTrue);
      importer.dispose();
      copyCompletion.complete(copied);
      expect(await importing, DiaryMediaImportOutcome.cancelled);
      expect(await File(copied.path).exists(), isFalse);
      expect(documentController.document.toPlainText(), '\n');
    },
  );

  test(
    'edits while the picker is open move the captured insertion anchor',
    () async {
      documentController.restoreContent(plainTextToContentJson('hello world'));
      documentController.updateSelection(
        const TextSelection.collapsed(offset: 5),
        'local',
      );
      final pickerCompletion = Completer<List<PlatformFile>?>();
      final importer = DiaryMediaImportController(
        picker: (_) => pickerCompletion.future,
      );
      addTearDown(importer.dispose);
      final importing = importer.pickAndInsert(
        controller: documentController,
        kind: DiaryMediaKind.attachment,
        isCurrent: () => true,
      );
      documentController.replaceText(0, 0, 'prefix ', null);
      await Future<void>.delayed(Duration.zero);
      pickerCompletion.complete([
        PlatformFile(name: 'report.pdf', size: 3, path: pickedFile.path),
      ]);
      expect(await importing, DiaryMediaImportOutcome.inserted);
      expect(
        documentController.document.toPlainText(),
        'prefix hello\n\uFFFC\n world\n',
      );
    },
  );

  test(
    'repeated taps share one active picker and a replaced document cancels import',
    () async {
      var pickCount = 0;
      final pickerCompletion = Completer<List<PlatformFile>?>();
      final importer = DiaryMediaImportController(
        picker: (_) {
          pickCount++;
          return pickerCompletion.future;
        },
      );
      addTearDown(importer.dispose);
      final importing = importer.pickAndInsert(
        controller: documentController,
        kind: DiaryMediaKind.video,
        isCurrent: () => true,
      );
      expect(
        await importer.pickAndInsert(
          controller: documentController,
          kind: DiaryMediaKind.attachment,
          isCurrent: () => true,
        ),
        DiaryMediaImportOutcome.busy,
      );
      importer.cancel();
      documentController.restoreContent(plainTextToContentJson('new document'));
      pickerCompletion.complete([
        PlatformFile(name: 'video.mp4', size: 3, path: pickedFile.path),
      ]);
      expect(await importing, DiaryMediaImportOutcome.cancelled);
      expect(pickCount, 1);
      expect(documentController.document.toPlainText(), 'new document\n');
    },
  );

  group('insertFiles (desktop drag and drop)', () {
    test('picks the block kind from the file extension', () {
      expect(
        DiaryMediaImportController.kindForPath('/a/Photo.JPG'),
        DiaryMediaKind.image,
      );
      expect(
        DiaryMediaImportController.kindForPath('/a/clip.mov'),
        DiaryMediaKind.video,
      );
      for (final path in ['/a/song.mp3', '/a/Call.AMR', '/a/memo.m4a']) {
        expect(
          DiaryMediaImportController.kindForPath(path),
          DiaryMediaKind.audio,
        );
      }
      for (final path in ['/a/notes.pdf', '/a/noext']) {
        expect(
          DiaryMediaImportController.kindForPath(path),
          DiaryMediaKind.attachment,
        );
      }
    });

    test('dropped files are copied and inserted in their order', () async {
      final image = File(p.join(root.path, 'dropped.png'));
      await image.writeAsBytes([4, 5, 6]);
      final audio = File(p.join(root.path, 'voice.mp3'));
      await audio.writeAsBytes([7, 8]);
      final folder = Directory(p.join(root.path, 'folder'));
      await folder.create();
      // 本机播放器读不出这段音频的时长：照旧当附件。
      final importer = DiaryMediaImportController(
        audioDurationProbe: (_) async => null,
      );
      addTearDown(importer.dispose);

      expect(
        await importer.insertFiles(
          controller: documentController,
          paths: [image.path, folder.path, audio.path],
          isCurrent: () => true,
        ),
        DiaryMediaImportOutcome.inserted,
      );
      final types = [
        for (final node in walkDiaryEditorNodes(documentController.document))
          node.type,
      ];
      expect(types.indexOf('image'), greaterThanOrEqualTo(0));
      expect(
        types.indexOf(diaryAttachmentEmbedType),
        greaterThan(types.indexOf('image')),
      );
      final nodes = walkDiaryEditorNodes(documentController.document);
      final paths = <String>[
        for (final node in nodes)
          if (node.type == 'image')
            node.attributes['url'] as String
          else if (node.type == diaryAttachmentEmbedType)
            node.attributes['path'] as String,
      ];
      expect(paths, hasLength(2));
      // 复制进私有目录，原文件原样保留。
      for (final path in paths) {
        expect(p.isWithin(root.path, path), isTrue);
        expect(path, isNot(anyOf(image.path, audio.path)));
        expect(await File(path).exists(), isTrue);
      }
      expect(await image.exists(), isTrue);
      expect(await audio.exists(), isTrue);
    });

    test('a dropped file inside the picker cache is never deleted', () async {
      final cached = File(p.join(root.path, 'file_picker', 'mine.png'));
      await cached.parent.create(recursive: true);
      await cached.writeAsBytes([1]);
      final importer = DiaryMediaImportController();
      addTearDown(importer.dispose);
      await importer.insertFiles(
        controller: documentController,
        paths: [cached.path],
        isCurrent: () => true,
      );
      expect(await cached.exists(), isTrue);
    });

    test('nothing usable leaves the document unchanged', () async {
      final importer = DiaryMediaImportController();
      addTearDown(importer.dispose);
      expect(
        await importer.insertFiles(
          controller: documentController,
          paths: [p.join(root.path, 'gone.png'), root.path],
          isCurrent: () => true,
        ),
        DiaryMediaImportOutcome.cancelled,
      );
      expect(documentController.document.toPlainText(), '\n');
    });
  });

  group('audio files become playable recordings (#251)', () {
    Map<String, Object?> audioData(DiaryEditorController controller) {
      final nodes = walkDiaryEditorNodes(
        controller.document,
      ).where((node) => node.type == diaryAudioEmbedType).toList();
      expect(nodes, hasLength(1));
      return nodes.single.attributes;
    }

    test('the file button turns a readable audio file into a recording '
        'and keeps other files as attachments', () async {
      final voice = File(p.join(root.path, 'Recorder 2026-11-13.m4a'));
      await voice.writeAsBytes([1, 2, 3, 4]);
      final probed = <String>[];
      final importer = DiaryMediaImportController(
        picker: (_) async => [
          PlatformFile(name: p.basename(voice.path), size: 4, path: voice.path),
          PlatformFile(name: 'notes.pdf', size: 3, path: pickedFile.path),
        ],
        audioDurationProbe: (path) async {
          probed.add(path);
          return const Duration(minutes: 2, seconds: 5);
        },
      );
      addTearDown(importer.dispose);

      expect(
        await importer.pickAndInsert(
          controller: documentController,
          kind: DiaryMediaKind.attachment,
          isCurrent: () => true,
        ),
        DiaryMediaImportOutcome.inserted,
      );
      // 只探测音频，时长在复制前对来源文件读取。
      expect(probed, [voice.path]);

      final data = audioData(documentController);
      final recording = DiaryAudioAttachment.tryDecode(data)!;
      expect(recording.duration, const Duration(minutes: 2, seconds: 5));
      expect(recording.name, 'Recorder 2026-11-13');
      expect(recording.waveform, isEmpty);
      // 与应用内录音同放 diary_recordings/，随备份、同步与存储管理。
      expect(
        p.isWithin(p.join(root.path, 'diary_recordings'), recording.path),
        isTrue,
      );
      expect(await File(recording.path).readAsBytes(), [1, 2, 3, 4]);
      expect(await voice.exists(), isTrue);

      final content = encodeDiaryDocumentToJson(documentController.document);
      expect(extractDiaryAudioPaths(content), {recording.path});
      final attachments = extractDiaryFilePaths(content);
      expect(attachments, hasLength(1));
      expect(
        p.isWithin(p.join(root.path, 'diary_attachments'), attachments.single),
        isTrue,
      );
    });

    test('dropping an audio file on the desktop inserts a recording', () async {
      final song = File(p.join(root.path, 'song.mp3'));
      await song.writeAsBytes([9, 9]);
      final importer = DiaryMediaImportController(
        audioDurationProbe: (_) async => const Duration(seconds: 42),
      );
      addTearDown(importer.dispose);

      expect(
        await importer.insertFiles(
          controller: documentController,
          paths: [song.path],
          isCurrent: () => true,
        ),
        DiaryMediaImportOutcome.inserted,
      );
      final recording = DiaryAudioAttachment.tryDecode(
        audioData(documentController),
      )!;
      expect(recording.duration, const Duration(seconds: 42));
      expect(recording.name, 'song');
      // 拖进来的是用户自己的文件：复制一份，原文件不动。
      expect(await song.exists(), isTrue);
      expect(recording.path, isNot(song.path));
    });

    test('an audio file the player cannot read stays an attachment', () async {
      final amr = File(p.join(root.path, 'call.amr'));
      await amr.writeAsBytes([5]);
      final importer = DiaryMediaImportController(
        picker: (_) async => [
          PlatformFile(name: 'call.amr', size: 1, path: amr.path),
        ],
        audioDurationProbe: (_) async => null,
      );
      addTearDown(importer.dispose);

      await importer.pickAndInsert(
        controller: documentController,
        kind: DiaryMediaKind.attachment,
        isCurrent: () => true,
      );
      final content = encodeDiaryDocumentToJson(documentController.document);
      expect(extractDiaryAudioPaths(content), isEmpty);
      final attachments = extractDiaryFilePaths(content);
      expect(attachments, hasLength(1));
      expect(p.basename(attachments.single), 'call.amr');
      expect(
        p.isWithin(p.join(root.path, 'diary_attachments'), attachments.single),
        isTrue,
      );
    });

    test(
      'a stream-only pick is never probed and stays an attachment',
      () async {
        var probes = 0;
        final importer = DiaryMediaImportController(
          picker: (_) async => [
            PlatformFile(
              name: 'stream.mp3',
              size: 2,
              readStream: Stream<List<int>>.value([1, 2]),
            ),
          ],
          audioDurationProbe: (_) async {
            probes++;
            return const Duration(seconds: 1);
          },
        );
        addTearDown(importer.dispose);

        expect(
          await importer.pickAndInsert(
            controller: documentController,
            kind: DiaryMediaKind.attachment,
            isCurrent: () => true,
          ),
          DiaryMediaImportOutcome.inserted,
        );
        expect(probes, 0);
        final content = encodeDiaryDocumentToJson(documentController.document);
        expect(extractDiaryAudioPaths(content), isEmpty);
        expect(extractDiaryFilePaths(content), hasLength(1));
      },
    );

    test('cancelling while the duration is read copies nothing', () async {
      final voice = File(p.join(root.path, 'slow.m4a'));
      await voice.writeAsBytes([1]);
      final probe = Completer<Duration?>();
      final importer = DiaryMediaImportController(
        picker: (_) async => [
          PlatformFile(name: 'slow.m4a', size: 1, path: voice.path),
        ],
        audioDurationProbe: (_) => probe.future,
      );
      addTearDown(importer.dispose);

      final importing = importer.pickAndInsert(
        controller: documentController,
        kind: DiaryMediaKind.attachment,
        isCurrent: () => true,
      );
      await Future<void>.delayed(Duration.zero);
      importer.cancel();
      probe.complete(const Duration(seconds: 1));

      expect(await importing, DiaryMediaImportOutcome.cancelled);
      expect(documentController.document.toPlainText(), '\n');
      expect(
        await Directory(p.join(root.path, 'diary_recordings')).exists(),
        isFalse,
      );
    });
  });

  group('captureAndInsert (camera)', () {
    /// 模拟系统相机：把拍到的文件写进 `cache/diary_camera/<批次>/`（与原生
    /// 一致；path_provider 的 mock 让临时目录为 root），返回它。
    Future<File> stageCapture(String name) async {
      final file = File(p.join(root.path, 'diary_camera', 'batch', name));
      await file.parent.create(recursive: true);
      await file.writeAsBytes([7, 7, 7]);
      return file;
    }

    test('video microphone denial does not report a missing camera', () {
      expect(
        DiaryMediaImportController.classifyError(
          PlatformException(
            code: 'camera_permission_denied',
            details: {'permission': 'microphone'},
          ),
        ),
        DiaryMediaImportOutcome.microphonePermissionDenied,
      );
    });

    for (final (platform, kind, type, name) in [
      (
        TargetPlatform.android,
        DiaryMediaKind.image,
        'image',
        'IMG_20261103_101500.jpg',
      ),
      (
        TargetPlatform.android,
        DiaryMediaKind.video,
        'video',
        'VID_20261103_101500.mp4',
      ),
      (TargetPlatform.iOS, DiaryMediaKind.image, 'image', 'IMG_0001.jpg'),
      (TargetPlatform.iOS, DiaryMediaKind.video, 'video', 'IMG_0002.mov'),
    ]) {
      test(
        '$platform: a captured ${kind.name} is copied into the diary, inserted and its '
        'camera copy discarded',
        () async {
          debugDefaultTargetPlatformOverride = platform;
          final captured = await stageCapture(name);
          MethodCall? request;
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(cameraChannel, (call) async {
                request = call;
                return [
                  {'name': name, 'path': captured.path, 'size': 3},
                ];
              });
          var pickerOpened = false;
          final importer = DiaryMediaImportController(
            picker: (_) async {
              pickerOpened = true;
              return null;
            },
          );
          addTearDown(importer.dispose);

          expect(
            await importer.captureAndInsert(
              controller: documentController,
              kind: kind,
              isCurrent: () => true,
            ),
            DiaryMediaImportOutcome.inserted,
          );
          expect(pickerOpened, isFalse);
          expect(request?.method, 'capture');
          expect(request?.arguments, {'kind': type});
          final nodes = walkDiaryEditorNodes(
            documentController.document,
          ).where((node) => node.type == type).toList();
          expect(nodes, hasLength(1));
          final stored = nodes.single.attributes['url'] as String;
          expect(p.basename(stored), name);
          expect(await File(stored).readAsBytes(), [7, 7, 7]);
          // 暂存在相机目录里的那一份用完即删，目录本身保留。
          expect(await captured.exists(), isFalse);
          expect(await captured.parent.exists(), isFalse);
          expect(
            await Directory(p.join(root.path, 'diary_camera')).exists(),
            isTrue,
          );
        },
      );
    }

    test(
      'closing the camera without a shot leaves the document as is',
      () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(cameraChannel, (_) async => null);
        final importer = DiaryMediaImportController();
        addTearDown(importer.dispose);
        final original = documentController.contentJson;
        expect(
          await importer.captureAndInsert(
            controller: documentController,
            kind: DiaryMediaKind.image,
            isCurrent: () => true,
          ),
          DiaryMediaImportOutcome.cancelled,
        );
        expect(documentController.contentJson, original);
        expect(importer.isBusy, isFalse);
      },
    );

    for (final (code, expected) in [
      (
        'camera_permission_denied',
        DiaryMediaImportOutcome.cameraPermissionDenied,
      ),
      ('camera_unavailable', DiaryMediaImportOutcome.cameraUnavailable),
      ('capture_failed', DiaryMediaImportOutcome.failed),
    ]) {
      test(
        'camera $code is reported and the next capture still works',
        () async {
          debugDefaultTargetPlatformOverride = TargetPlatform.android;
          final captured = await stageCapture('IMG_retry.jpg');
          var attempts = 0;
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(cameraChannel, (_) async {
                if (attempts++ == 0) throw PlatformException(code: code);
                return [
                  {'name': 'IMG_retry.jpg', 'path': captured.path, 'size': 3},
                ];
              });
          final importer = DiaryMediaImportController();
          addTearDown(importer.dispose);
          final original = documentController.contentJson;
          expect(
            await importer.captureAndInsert(
              controller: documentController,
              kind: DiaryMediaKind.image,
              isCurrent: () => true,
            ),
            expected,
          );
          expect(documentController.contentJson, original);
          expect(importer.isBusy, isFalse);
          expect(
            await importer.captureAndInsert(
              controller: documentController,
              kind: DiaryMediaKind.image,
              isCurrent: () => true,
            ),
            DiaryMediaImportOutcome.inserted,
          );
        },
      );
    }

    test('platforms without camera capture never reach the camera', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      var calls = 0;
      final importer = DiaryMediaImportController(
        capturer: (_) async {
          calls++;
          return null;
        },
      );
      addTearDown(importer.dispose);
      for (final kind in DiaryMediaKind.values) {
        expect(
          await importer.captureAndInsert(
            controller: documentController,
            kind: kind,
            isCurrent: () => true,
          ),
          DiaryMediaImportOutcome.unsupported,
        );
      }
      expect(calls, 0);
      expect(importer.isBusy, isFalse);
    });
  });
}
