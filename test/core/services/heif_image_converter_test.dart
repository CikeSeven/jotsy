import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:node_diary/core/services/app_background_storage_service.dart';
import 'package:node_diary/core/services/diary_cover_storage_service.dart';
import 'package:node_diary/core/services/diary_media_storage_service.dart';
import 'package:node_diary/core/services/heif_image_converter.dart';
import 'package:node_diary/core/services/live_photo_parser.dart';
import 'package:path/path.dart' as p;

/// ISO BMFF `ftyp` 盒：主品牌 + 兼容品牌。
List<int> ftyp(String major, [List<String> compatible = const []]) {
  final size = 16 + 4 * compatible.length;
  return [
    0,
    0,
    (size >> 8) & 0xFF,
    size & 0xFF,
    ...'ftyp'.codeUnits,
    ...major.codeUnits,
    0,
    0,
    0,
    0,
    for (final brand in compatible) ...brand.codeUnits,
    // 盒之后的内容（meta 盒等），判定不应读到这里。
    ...List<int>.filled(24, 7),
  ];
}

final jpegBytes = img.encodeJpg(img.Image(width: 4, height: 2));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('isHeifHeader', () {
    test('recognises HEIC, generic HEIF and AVIF photos', () {
      expect(HeifImageConverter.isHeifHeader(ftyp('heic', ['mif1'])), isTrue);
      expect(HeifImageConverter.isHeifHeader(ftyp('mif1', ['heic'])), isTrue);
      expect(HeifImageConverter.isHeifHeader(ftyp('avif', ['mif1'])), isTrue);
      // 主品牌是通用值时看兼容品牌。
      expect(HeifImageConverter.isHeifHeader(ftyp('iso8', ['mif1'])), isTrue);
    });

    test('rejects videos, other images and truncated headers', () {
      expect(
        HeifImageConverter.isHeifHeader(ftyp('isom', ['iso2', 'mp41'])),
        isFalse,
      );
      expect(HeifImageConverter.isHeifHeader(ftyp('qt  ')), isFalse);
      expect(HeifImageConverter.isHeifHeader(jpegBytes), isFalse);
      expect(HeifImageConverter.isHeifHeader(const [0, 0, 0]), isFalse);
      // 只有 12–15 字节（盒声明更长）也不越界。
      expect(
        HeifImageConverter.isHeifHeader(ftyp('isom', ['mif1']).sublist(0, 14)),
        isFalse,
      );
    });

    test('ignores brands past the end of the ftyp box', () {
      final bytes = ftyp('isom', ['mp41']);
      // 盒之后恰好出现 "mif1" 字样不算兼容品牌。
      bytes.replaceRange(20, 24, 'mif1'.codeUnits);
      expect(HeifImageConverter.isHeifHeader(bytes), isFalse);
    });
  });

  group('importing', () {
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    late Directory root;
    late List<String> transcoded;
    var succeed = true;

    setUp(() async {
      root = await Directory.systemTemp.createTemp('jotsy_heif_import_test_');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (_) async => root.path);
      transcoded = <String>[];
      succeed = true;
      HeifImageConverter.debugTranscoder = (source, target) async {
        transcoded.add(source);
        if (!succeed) return false;
        await File(target).writeAsBytes(jpegBytes);
        return true;
      };
    });

    tearDown(() async {
      HeifImageConverter.debugTranscoder = null;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
      await root.delete(recursive: true);
    });

    test(
      'a HEIC body image is stored as a JPEG and the copy removed',
      () async {
        final file = await DiaryMediaStorageService.importFile(
          kind: DiaryMediaKind.image,
          fileName: 'IMG_0001.HEIC',
          bytes: ftyp('heic', ['mif1']),
        );
        expect(p.basename(file.path), 'IMG_0001.jpg');
        expect(file.displayName, 'IMG_0001.jpg');
        expect(file.sizeBytes, jpegBytes.length);
        expect(await File(file.path).readAsBytes(), jpegBytes);
        expect(
          await File(p.join(p.dirname(file.path), 'IMG_0001.HEIC')).exists(),
          isFalse,
        );
      },
    );

    test('JPEGs and HEIC attachments are copied untouched', () async {
      final jpeg = await DiaryMediaStorageService.importFile(
        kind: DiaryMediaKind.image,
        fileName: 'a.jpg',
        bytes: jpegBytes,
      );
      final attachment = await DiaryMediaStorageService.importFile(
        kind: DiaryMediaKind.attachment,
        fileName: 'raw.heic',
        bytes: ftyp('heic'),
      );
      expect(p.basename(jpeg.path), 'a.jpg');
      expect(p.basename(attachment.path), 'raw.heic');
      expect(transcoded, isEmpty);
    });

    test('a failed conversion keeps the original HEIC', () async {
      succeed = false;
      final file = await DiaryMediaStorageService.importFile(
        kind: DiaryMediaKind.image,
        fileName: 'IMG_0002.heic',
        bytes: ftyp('heic'),
      );
      expect(p.basename(file.path), 'IMG_0002.heic');
      expect(await File(file.path).exists(), isTrue);
      expect(transcoded, hasLength(1));
    });

    test('a HEIC named .jpg is decoded into a fresh JPEG path', () async {
      final source = File(p.join(root.path, '相机 01.jpg'));
      await source.writeAsBytes(ftyp('heic'));
      final target = await HeifImageConverter.convertImported(source.path);

      expect(transcoded, [source.path]);
      expect(target, p.join(root.path, '相机 01_1.jpg'));
      expect(await File(target).readAsBytes(), jpegBytes);
      expect(await source.exists(), isFalse);
    });

    test('missing or invalid JPEG output never replaces the HEIF', () async {
      final source = File(p.join(root.path, 'original.heif'));
      final bytes = ftyp('mif1', ['heic']);
      await source.writeAsBytes(bytes);
      final target = File(HeifImageConverter.jpegSiblingPath(source.path));

      for (final output in <List<int>?>[
        null,
        [],
        [1, 2, 3, 4],
        [0xff, 0xd8, 0xff, 0xe0, 0, 16, 0xff, 0xd9],
        jpegBytes.sublist(0, jpegBytes.length - 2),
      ]) {
        HeifImageConverter.debugTranscoder = (_, path) async {
          if (output != null) await File(path).writeAsBytes(output);
          return true;
        };
        expect(
          await HeifImageConverter.convertImported(source.path),
          source.path,
        );
        expect(await source.readAsBytes(), bytes);
        expect(await target.exists(), isFalse);
      }
    });

    test(
      'a partial write or channel error keeps the source and removes only staging',
      () async {
        final source = await File(
          p.join(root.path, 'original.heif'),
        ).writeAsBytes(ftyp('heic'));
        for (final error in [
          null,
          PlatformException(code: 'transcode_failed'),
          PlatformException(code: 'cancelled'),
          MissingPluginException(),
          const FileSystemException('out of space'),
        ]) {
          HeifImageConverter.debugTranscoder = (_, path) async {
            await File(path).writeAsBytes(jpegBytes);
            if (error != null) throw error;
            return false;
          };
          expect(
            await HeifImageConverter.convertImported(source.path),
            source.path,
          );
          expect(await source.readAsBytes(), ftyp('heic'));
          expect(root.listSync().map((entry) => entry.path), [source.path]);
        }
      },
    );

    test(
      'an occupied destination during encoding is never removed or overwritten',
      () async {
        final source = await File(
          p.join(root.path, 'img.heic'),
        ).writeAsBytes(ftyp('heic'));
        final target = File(p.join(root.path, 'img.jpg'));
        HeifImageConverter.debugTranscoder = (_, path) async {
          await target.writeAsBytes([42]);
          await File(path).writeAsBytes(jpegBytes);
          return true;
        };
        expect(
          await HeifImageConverter.convertImported(source.path),
          source.path,
        );
        expect(await source.readAsBytes(), ftyp('heic'));
        expect(await target.readAsBytes(), [42]);
        expect(root.listSync(), hasLength(2));
      },
    );

    test(
      'a trailing QuickTime pair survives conversion without rotating or rewriting the movie',
      () async {
        final movie = [
          ...ftyp('qt  ').take(16),
          0,
          0,
          0,
          40,
          ...'mdat'.codeUnits,
          ...List<int>.generate(32, (index) => index),
        ];
        final source = await File(
          p.join(root.path, 'paired.heic'),
        ).writeAsBytes([...ftyp('heic').take(16), ...movie]);
        final output = await HeifImageConverter.convertImported(source.path);
        final pair = parseLivePhotoFileSync(output)!;
        expect(pair.mimeType, 'video/quicktime');
        expect(pair.videoLength, movie.length);
        expect(
          (await File(output).readAsBytes()).skip(pair.videoOffset),
          movie,
        );
        expect(root.listSync().single.path, output);
      },
    );

    test('toJpeg refuses the original or an occupied target', () async {
      final source = File(p.join(root.path, 'original.heic'));
      final sibling = File(p.join(root.path, 'original.jpg'));
      await source.writeAsBytes(ftyp('heic'));
      await sibling.writeAsBytes([42]);

      expect(
        await HeifImageConverter.toJpeg(source.path, source.path),
        isFalse,
      );
      expect(
        await HeifImageConverter.toJpeg(source.path, sibling.path),
        isFalse,
      );
      expect(await source.readAsBytes(), ftyp('heic'));
      expect(await sibling.readAsBytes(), [42]);
      expect(transcoded, isEmpty);
    });

    test('covers and backgrounds picked as HEIC become JPEGs', () async {
      final picked = File(p.join(root.path, 'picked.heic'));
      await picked.writeAsBytes(ftyp('heic'));

      final cover = await DiaryCoverStorageService.importCover(picked.path);
      expect(p.extension(cover), '.jpg');
      expect(await File(cover).readAsBytes(), jpegBytes);

      final background = await AppBackgroundStorageService.importImage(
        picked.path,
      );
      expect(p.extension(background), '.jpg');
      expect(await AppBackgroundStorageService.resolve(background), isNotNull);
      // 用户选的原图只读。
      expect(await picked.exists(), isTrue);
    });

    test('the JPEG never overwrites an existing sibling', () async {
      final directory = await Directory(p.join(root.path, 'd')).create();
      await File(p.join(directory.path, 'a.jpg')).writeAsBytes([1]);
      await File(p.join(directory.path, 'a_1.jpg')).writeAsBytes([2]);
      expect(
        HeifImageConverter.jpegSiblingPath(p.join(directory.path, 'a.heic')),
        p.join(directory.path, 'a_2.jpg'),
      );
    });
  });
}
