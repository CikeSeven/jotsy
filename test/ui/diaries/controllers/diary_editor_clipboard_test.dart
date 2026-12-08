import 'dart:convert';
import 'dart:io';

import 'package:appflowy_editor/appflowy_editor.dart' as af;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:node_diary/core/services/app_data_directory.dart';
import 'package:node_diary/core/services/diary_media_storage_service.dart';
import 'package:node_diary/core/services/managed_media_write_gate.dart';
import 'package:node_diary/core/services/storage/image_header_info.dart';
import 'package:node_diary/core/services/storage/managed_media_content_index.dart';
import 'package:node_diary/core/services/storage/managed_media_dedup.dart';
import 'package:node_diary/ui/diaries/controllers/diary_editor_clipboard.dart';
import 'package:node_diary/ui/diaries/controllers/diary_editor_controller.dart';
import 'package:path/path.dart' as p;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  String? clipboardText;
  setUp(() {
    clipboardText = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') {
            clipboardText = (call.arguments as Map)['text'] as String?;
          }
          if (call.method == 'Clipboard.getData') {
            return {'text': clipboardText};
          }
          return null;
        });
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('pasteboard'),
          (_) async => null,
        );
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('pasteboard'), null);
  });

  test(
    'copy and paste preserve the native subtree and inline styles',
    () async {
      final source = DiaryEditorController.fromContent(
        jsonEncode({
          'document': {
            'type': 'page',
            'children': [
              {
                'type': 'bulleted_list',
                'data': {
                  'delta': [
                    {
                      'insert': 'quote',
                      'attributes': {'bold': true, 'font_color': '#FF123456'},
                    },
                  ],
                },
                'children': [
                  {
                    'type': 'todo_list',
                    'data': {
                      'checked': true,
                      'delta': [
                        {'insert': 'child'},
                      ],
                    },
                  },
                ],
              },
            ],
          },
        }),
      );
      final target = DiaryEditorController();
      source.select(
        af.Selection.single(path: [0], startOffset: 0, endOffset: 5),
      );
      final original = source.contentJson;
      await DiaryEditorClipboard.copy(source);
      await DiaryEditorClipboard.paste(target);
      expect(target.contentJson, original);
      expect(source.contentJson, original);
      target.undo();
      expect(target.plainText, isEmpty);
      source.dispose();
      target.dispose();
    },
  );

  test('new system clipboard text replaces the previous in-app copy', () async {
    final source = DiaryEditorController.fromContent('old');
    source.select(af.Selection.single(path: [0], startOffset: 0, endOffset: 3));
    await DiaryEditorClipboard.copy(source);
    await Clipboard.setData(const ClipboardData(text: 'new\nplain text'));
    final target = DiaryEditorController();
    await DiaryEditorClipboard.paste(target);
    expect(target.plainText, 'new\nplain text');
    expect(target.document.root.children, hasLength(2));
    source.dispose();
    target.dispose();
  });

  for (final reverse in [false, true]) {
    test('copying a ${reverse ? 'reverse' : 'forward'} cross-paragraph range '
        'keeps text order and inline styles', () async {
      final source = DiaryEditorController(
        document: af.Document(
          root: af.Node(
            type: 'page',
            children: [
              af.paragraphNode(
                delta: af.Delta()..insert('alpha', attributes: {'bold': true}),
              ),
              af.paragraphNode(
                delta: af.Delta()..insert('beta', attributes: {'italic': true}),
              ),
            ],
          ),
        ),
      );
      final target = DiaryEditorController();
      addTearDown(source.dispose);
      addTearDown(target.dispose);
      final selection = af.Selection(
        start: af.Position(path: [0], offset: 3),
        end: af.Position(path: [1], offset: 2),
      );
      source.select(reverse ? selection.reversed : selection);

      await DiaryEditorClipboard.copy(source);
      expect(clipboardText, 'ha\nbe');
      await DiaryEditorClipboard.paste(target);
      expect(target.plainText, 'ha\nbe');
      expect(target.document.root.children[0].delta!.toJson(), [
        {
          'insert': 'ha',
          'attributes': {'bold': true},
        },
      ]);
      expect(target.document.root.children[1].delta!.toJson(), [
        {
          'insert': 'be',
          'attributes': {'italic': true},
        },
      ]);
      expect(source.plainText, 'alpha\nbeta');
    });
  }

  test('a reverse cross-paragraph cut copies exactly what it removes and '
      'can be undone', () async {
    final source = DiaryEditorController.fromContent('alpha\nbeta');
    final target = DiaryEditorController();
    addTearDown(source.dispose);
    addTearDown(target.dispose);
    final original = source.contentJson;
    source.select(
      af.Selection(
        start: af.Position(path: [1], offset: 2),
        end: af.Position(path: [0], offset: 3),
      ),
    );
    await DiaryEditorClipboard.cut(source);
    expect(clipboardText, 'ha\nbe');
    expect(source.plainText, 'alpta');
    await DiaryEditorClipboard.paste(target);
    expect(target.plainText, 'ha\nbe');
    source.undo();
    expect(source.contentJson, original);
  });

  group('clipboard image paste', () {
    const pathProviderChannel = MethodChannel(
      'plugins.flutter.io/path_provider',
    );
    late Directory dataRoot;
    late Directory externalDir;
    List<String>? pasteboardFiles;
    Uint8List? pasteboardImage;
    int filesCallCount = 0;

    Uint8List make32BitPhotoBmp(int width, int height) {
      final pixelBytes = width * height * 4;
      final total = 54 + pixelBytes;
      final data = ByteData(total);
      final out = data.buffer.asUint8List();
      out[0] = 0x42;
      out[1] = 0x4D;
      data.setUint32(2, total, Endian.little);
      data.setUint32(10, 54, Endian.little);
      data.setUint32(14, 40, Endian.little);
      data.setInt32(18, width, Endian.little);
      data.setInt32(22, height, Endian.little);
      data.setUint16(26, 1, Endian.little);
      data.setUint16(28, 32, Endian.little);
      data.setUint32(34, pixelBytes, Endian.little);
      var seed = 42;
      var pos = 54;
      for (var y = 0; y < height; y++) {
        for (var x = 0; x < width; x++) {
          seed = (seed * 1664525 + 1013904223) & 0xFFFFFFFF;
          final n = (seed >> 26) & 0x3F;
          out[pos++] = ((x * 255 ~/ width) + n) & 0xFF;
          out[pos++] = (((x + y) * 255 ~/ (width + height)) + n) & 0xFF;
          out[pos++] = ((y * 255 ~/ height) + n) & 0xFF;
          out[pos++] = 0;
        }
      }
      return out;
    }

    setUp(() async {
      dataRoot = await Directory.systemTemp.createTemp(
        'jotsy_clipboard_img_root_',
      );
      externalDir = await Directory.systemTemp.createTemp(
        'jotsy_clipboard_img_ext_',
      );
      pasteboardFiles = null;
      pasteboardImage = null;
      filesCallCount = 0;
      invalidateAppDataRootCache();
      ManagedMediaDedup.debugReset();
      ManagedMediaContentIndex.debugReset();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            pathProviderChannel,
            (_) async => dataRoot.path,
          );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(const MethodChannel('pasteboard'), (
            call,
          ) async {
            switch (call.method) {
              case 'files':
                filesCallCount++;
                return pasteboardFiles;
              case 'image':
                return pasteboardImage;
              case 'writeImage':
                return null;
              default:
                return null;
            }
          });
    });

    tearDown(() async {
      debugDefaultTargetPlatformOverride = null;
      invalidateAppDataRootCache();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(pathProviderChannel, null);
      if (await dataRoot.exists()) await dataRoot.delete(recursive: true);
      if (await externalDir.exists()) await externalDir.delete(recursive: true);
    });

    test(
      'desktop paste prefers clipboard image files over bitmap bytes',
      () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.linux;
        final jpegBytes = img.encodeJpg(
          img.Image(width: 32, height: 24, numChannels: 3),
          quality: 85,
        );
        final sourceFile = File(p.join(externalDir.path, 'trip_photo.jpg'));
        await sourceFile.writeAsBytes(jpegBytes);
        pasteboardFiles = [sourceFile.path];
        // 同时提供大 BMP，验证走原文件拷贝而不走位图路径。
        pasteboardImage = make32BitPhotoBmp(320, 240);

        final controller = DiaryEditorController();
        addTearDown(controller.dispose);
        await DiaryEditorClipboard.paste(controller);

        expect(filesCallCount, 1);
        final imageNodes = controller.document.root.children
            .where((node) => node.type == 'image')
            .toList();
        expect(imageNodes, hasLength(1));
        final savedPath = imageNodes.single.attributes['url'] as String;
        expect(p.isWithin(dataRoot.path, savedPath), isTrue);
        expect(p.basename(savedPath), 'trip_photo.jpg');
        expect(await File(savedPath).readAsBytes(), jpegBytes);
      },
    );

    test(
      'desktop paste imports multiple clipboard image files including file URI',
      () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.linux;
        final jpegA = img.encodeJpg(
          img.Image(width: 16, height: 16, numChannels: 3),
        );
        final pngB = img.encodePng(
          img.Image(width: 16, height: 16, numChannels: 3),
        );
        final fileA = File(p.join(externalDir.path, 'one.jpg'))
          ..writeAsBytesSync(jpegA);
        final fileB = File(p.join(externalDir.path, 'two.png'))
          ..writeAsBytesSync(pngB);
        pasteboardFiles = [fileA.path, fileB.uri.toString()];

        final controller = DiaryEditorController();
        addTearDown(controller.dispose);
        await DiaryEditorClipboard.paste(controller);

        final imageNodes = controller.document.root.children
            .where((node) => node.type == 'image')
            .toList();
        expect(imageNodes, hasLength(2));
        final pathA = imageNodes[0].attributes['url'] as String;
        final pathB = imageNodes[1].attributes['url'] as String;
        expect(p.isWithin(dataRoot.path, pathA), isTrue);
        expect(p.isWithin(dataRoot.path, pathB), isTrue);
        expect(p.basename(pathA), 'one.jpg');
        expect(p.basename(pathB), 'two.png');
        expect(await File(pathA).readAsBytes(), jpegA);
        expect(await File(pathB).readAsBytes(), pngB);
      },
    );

    test('desktop paste ignores non-image clipboard files and falls back to '
        'compressed bitmap image bytes', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      final noteFile = File(p.join(externalDir.path, 'readme.txt'));
      await noteFile.writeAsString('hello');
      pasteboardFiles = [noteFile.path];
      final bmp = make32BitPhotoBmp(320, 240);
      pasteboardImage = bmp;

      final controller = DiaryEditorController();
      addTearDown(controller.dispose);
      await DiaryEditorClipboard.paste(controller);

      final imageNodes = controller.document.root.children
          .where((node) => node.type == 'image')
          .toList();
      expect(imageNodes, hasLength(1));
      final savedPath = imageNodes.single.attributes['url'] as String;
      expect(p.basename(savedPath), 'clipboard.jpg');
      final savedBytes = await File(savedPath).readAsBytes();
      expect(savedBytes.length, lessThan(bmp.length ~/ 4));
      expect(parseImageHeader(savedBytes).format, StorageImageFormat.jpeg);
    });

    test('desktop paste falls back to image bytes when clipboard file path no '
        'longer exists', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      pasteboardFiles = [p.join(externalDir.path, 'missing.jpg')];
      final jpeg = img.encodeJpg(
        img.Image(width: 24, height: 24, numChannels: 3),
      );
      pasteboardImage = jpeg;

      final controller = DiaryEditorController();
      addTearDown(controller.dispose);
      await DiaryEditorClipboard.paste(controller);

      final imageNodes = controller.document.root.children
          .where((node) => node.type == 'image')
          .toList();
      expect(imageNodes, hasLength(1));
      final savedPath = imageNodes.single.attributes['url'] as String;
      expect(p.basename(savedPath), 'clipboard.jpg');
      expect(await File(savedPath).readAsBytes(), jpeg);
    });

    test('mobile paste does not query Pasteboard.files', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final jpeg = img.encodeJpg(
        img.Image(width: 16, height: 16, numChannels: 3),
      );
      pasteboardImage = jpeg;

      final controller = DiaryEditorController();
      addTearDown(controller.dispose);
      await DiaryEditorClipboard.paste(controller);

      expect(filesCallCount, 0);
      final imageNodes = controller.document.root.children
          .where((node) => node.type == 'image')
          .toList();
      expect(imageNodes, hasLength(1));
      final savedPath = imageNodes.single.attributes['url'] as String;
      expect(p.basename(savedPath), 'clipboard.jpg');
    });

    test(
      'pasting an image copied within the app reuses the existing managed file '
      'without writing a duplicate',
      () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        final originalJpeg = img.encodeJpg(
          img.Image(width: 32, height: 32, numChannels: 3),
        );
        final managed = await DiaryMediaStorageService.importFile(
          kind: DiaryMediaKind.image,
          fileName: 'original.jpg',
          bytes: originalJpeg,
        );
        final copiedPng = img.encodePng(
          img.Image(width: 32, height: 32, numChannels: 4),
        );
        await DiaryEditorClipboard.writeImage(copiedPng, {
          'url': managed.path,
          'thumbnail': true,
        });

        final target = DiaryEditorController();
        addTearDown(target.dispose);
        await DiaryEditorClipboard.insertImageBytes(target, copiedPng);

        final imageNode = target.document.root.children.firstWhere(
          (node) => node.type == 'image',
        );
        expect(imageNode.attributes['url'], managed.path);
        expect(imageNode.attributes['thumbnail'], isTrue);

        // 托管图片目录中仍只有原始那一份文件，未新增 clipboard.png。
        final imagesDir = Directory(
          p.join(dataRoot.path, DiaryMediaStorageService.imagesDirectoryName),
        );
        final files = imagesDir
            .listSync(recursive: true)
            .whereType<File>()
            .toList();
        expect(files, hasLength(1));
        expect(files.single.path, managed.path);

        // 复用后解除 FreshManagedFiles 独占标记：回滚删除不会误删被复用的文件。
        await DiaryMediaStorageService.deleteManagedDiaryFile(managed.path);
        expect(await File(managed.path).exists(), isTrue);
      },
    );

    test(
      'in-app image copy falls back to normal import when a write gate writer '
      'is active',
      () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        final originalJpeg = img.encodeJpg(
          img.Image(width: 24, height: 24, numChannels: 3),
        );
        final managed = await DiaryMediaStorageService.importFile(
          kind: DiaryMediaKind.image,
          fileName: 'guarded.jpg',
          bytes: originalJpeg,
        );
        await DiaryEditorClipboard.writeImage(originalJpeg, {
          'url': managed.path,
        });

        final target = DiaryEditorController();
        addTearDown(target.dispose);
        await ManagedMediaWriteGate.write(() async {
          await DiaryEditorClipboard.insertImageBytes(target, originalJpeg);
        });

        final imageNode = target.document.root.children.firstWhere(
          (node) => node.type == 'image',
        );
        final insertedPath = imageNode.attributes['url'] as String;
        expect(insertedPath, isNot(managed.path));
        expect(p.basename(insertedPath), 'clipboard.jpg');
      },
    );
  });
}
