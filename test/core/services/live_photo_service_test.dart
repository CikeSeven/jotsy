import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/services/day_photo_library_photo_manager.dart';
import 'package:node_diary/core/services/heif_image_converter.dart';
import 'package:node_diary/core/services/live_photo_packer.dart';
import 'package:node_diary/core/services/live_photo_parser.dart';
import 'package:node_diary/core/services/live_photo_service.dart';
import 'package:node_diary/core/services/storage/storage_compress_plan.dart';
import 'package:node_diary/core/services/storage/storage_usage_models.dart';
import 'package:path/path.dart' as p;

/// 构造带 SOF0 尺寸（100×80）与 EOI 的最小合法 JPEG 字节。
Uint8List _minimalJpeg({List<int> extraSegments = const <int>[]}) {
  return Uint8List.fromList(<int>[
    0xFF, 0xD8, // SOI
    ...extraSegments,
    // SOF0: length=11, precision=8, height=80, width=100, 1 component
    0xFF, 0xC0, 0x00, 0x0B, 0x08, 0x00, 0x50, 0x00, 0x64, 0x01, 0x01, 0x11,
    0x00,
    // SOS + 极简载荷 + EOI
    0xFF, 0xDA, 0x00, 0x08, 0x01, 0x01, 0x00, 0x00, 0x3F, 0x00, 0x7F,
    0xFF, 0xD9,
  ]);
}

/// 构造以合法 ISO BMFF `ftyp` 盒开头的最小 MP4 / QuickTime 样本。
Uint8List _fakeMp4({String major = 'isom', int payloadBytes = 64}) {
  final ftyp = <int>[
    0x00, 0x00, 0x00, 0x18, // box size = 24
    ...'ftyp'.codeUnits,
    ...major.codeUnits,
    0x00, 0x00, 0x02, 0x00, // minor version
    ...'mp41'.codeUnits,
    ...'isom'.codeUnits,
  ];
  final mdatSize = 8 + payloadBytes;
  final mdat = <int>[
    (mdatSize >> 24) & 0xFF,
    (mdatSize >> 16) & 0xFF,
    (mdatSize >> 8) & 0xFF,
    mdatSize & 0xFF,
    ...'mdat'.codeUnits,
    for (var i = 0; i < payloadBytes; i++) (i * 13 + 7) & 0xFF,
  ];
  return Uint8List.fromList(<int>[...ftyp, ...mdat]);
}

/// 构造单个 JPEG APP1 XMP 段。
List<int> _xmpSegment(String xml) {
  final payload = utf8.encode('$livePhotoXmpHeaderPrefix$xml');
  final length = payload.length + 2;
  return <int>[0xFF, 0xE1, (length >> 8) & 0xFF, length & 0xFF, ...payload];
}

/// 构造单个 ISO BMFF 盒（32 位大端长度 + 4 字节类型 + 载荷）。
List<int> _isoBox(String type, List<int> payload) {
  final size = 8 + payload.length;
  return <int>[
    (size >> 24) & 0xFF,
    (size >> 16) & 0xFF,
    (size >> 8) & 0xFF,
    size & 0xFF,
    ...type.codeUnits,
    ...payload,
  ];
}

/// 构造不带 `ftyp` 头的经典 QuickTime `.mov` 样本。
Uint8List _fakeHeaderlessMov({
  bool withWide = false,
  bool moovFirst = false,
  bool extended64Mdat = false,
  int mdatPayloadBytes = 48,
}) {
  final mvhd = _isoBox('mvhd', List<int>.filled(16, 0x01));
  final moov = _isoBox('moov', mvhd);
  final payload = <int>[
    for (var i = 0; i < mdatPayloadBytes; i++) (i * 17 + 3) & 0xFF,
  ];
  final List<int> mdat;
  if (extended64Mdat) {
    final extSize = 16 + payload.length;
    mdat = <int>[
      0x00, 0x00, 0x00, 0x01, // size == 1 表示 64 位扩展长度
      ...'mdat'.codeUnits,
      0x00, 0x00, 0x00, 0x00,
      (extSize >> 24) & 0xFF,
      (extSize >> 16) & 0xFF,
      (extSize >> 8) & 0xFF,
      extSize & 0xFF,
      ...payload,
    ];
  } else {
    mdat = _isoBox('mdat', payload);
  }
  final wide = withWide ? _isoBox('wide', const <int>[]) : const <int>[];
  return Uint8List.fromList(
    moovFirst
        ? <int>[...moov, ...wide, ...mdat]
        : <int>[...wide, ...mdat, ...moov],
  );
}

List<int> _u16le(int v) => <int>[v & 0xFF, (v >> 8) & 0xFF];
List<int> _u32le(int v) => <int>[
  v & 0xFF,
  (v >> 8) & 0xFF,
  (v >> 16) & 0xFF,
  (v >> 24) & 0xFF,
];

void main() {
  group('live photo parsing and packing', () {
    test('packs and parses standard Google Motion Photo v2 JPEG', () {
      final still = _minimalJpeg();
      final video = _fakeMp4(payloadBytes: 120);
      final packed = packMotionPhotoJpegBytes(
        stillJpegBytes: still,
        videoBytes: video,
        presentationTimestampUs: 450000,
      );
      expect(packed, isNotNull);

      final meta = parseLivePhotoBytes(packed!);
      expect(meta, isNotNull);
      expect(meta!.videoLength, video.length);
      expect(meta.videoOffset, packed.length - video.length);
      expect(meta.mimeType, 'video/mp4');
      expect(meta.presentationTimestampUs, 450000);
      expect(
        packed.sublist(meta.videoOffset, meta.videoOffset + meta.videoLength),
        orderedEquals(video),
      );
    });

    test(
      'writes -1 for unknown presentationTimestampUs and preserves 0 and positive timestamps',
      () {
        final still = _minimalJpeg();
        final video = _fakeMp4(payloadBytes: 64);

        final unknownPacked = packMotionPhotoJpegBytes(
          stillJpegBytes: still,
          videoBytes: video,
        )!;
        final unknownXmp = latin1.decode(unknownPacked, allowInvalid: true);
        expect(
          unknownXmp,
          contains('Camera:MotionPhotoPresentationTimestampUs="-1"'),
        );
        final unknownMeta = parseLivePhotoBytes(unknownPacked);
        expect(unknownMeta, isNotNull);
        expect(unknownMeta!.presentationTimestampUs, isNull);

        final zeroPacked = packMotionPhotoJpegBytes(
          stillJpegBytes: still,
          videoBytes: video,
          presentationTimestampUs: 0,
        )!;
        final zeroXmp = latin1.decode(zeroPacked, allowInvalid: true);
        expect(
          zeroXmp,
          contains('Camera:MotionPhotoPresentationTimestampUs="0"'),
        );
        final zeroMeta = parseLivePhotoBytes(zeroPacked);
        expect(zeroMeta, isNotNull);
        expect(zeroMeta!.presentationTimestampUs, 0);
      },
    );

    test('parses Motion Photo v2 with rdf:li attributes and extra GainMap item', () {
      final video = _fakeMp4(payloadBytes: 80);
      final gainMap = Uint8List.fromList(List<int>.filled(48, 0xAA));
      final xmp =
          '<x:xmpmeta xmlns:x="adobe:ns:meta/">'
          '<rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#">'
          '<rdf:Description '
          'xmlns:Camera="http://ns.google.com/photos/1.0/camera/" '
          'xmlns:Container="http://ns.google.com/photos/1.0/container/" '
          'xmlns:Item="http://ns.google.com/photos/1.0/container/item/" '
          'Camera:MotionPhoto="1" Camera:MotionPhotoVersion="1">'
          '<Container:Directory><rdf:Seq>'
          '<rdf:li Item:Mime="image/jpeg" Item:Semantic="Primary" Item:Length="0"/>'
          '<rdf:li Item:Mime="video/mp4" Item:Semantic="MotionPhoto" Item:Length="${video.length}"/>'
          '<rdf:li Item:Mime="image/jpeg" Item:Semantic="GainMap" Item:Length="${gainMap.length}"/>'
          '</rdf:Seq></Container:Directory>'
          '</rdf:Description></rdf:RDF></x:xmpmeta>';
      final still = _minimalJpeg(extraSegments: _xmpSegment(xmp));
      final bytes = Uint8List.fromList(<int>[...still, ...video, ...gainMap]);

      final meta = parseLivePhotoBytes(bytes);
      expect(meta, isNotNull);
      expect(meta!.videoOffset, still.length);
      expect(meta.videoLength, video.length);
    });

    test('parses legacy Google MicroVideo v1 JPEG', () {
      final video = _fakeMp4(payloadBytes: 96);
      final xmp =
          '<x:xmpmeta xmlns:x="adobe:ns:meta/">'
          '<rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#">'
          '<rdf:Description xmlns:GCamera="http://ns.google.com/photos/1.0/camera/" '
          'GCamera:MicroVideo="1" '
          'GCamera:MicroVideoOffset="${video.length}" '
          'GCamera:MicroVideoPresentationTimestampUs="123456"/>'
          '</rdf:RDF></x:xmpmeta>';
      final still = _minimalJpeg(extraSegments: _xmpSegment(xmp));
      final bytes = Uint8List.fromList(<int>[...still, ...video]);

      final meta = parseLivePhotoBytes(bytes);
      expect(meta, isNotNull);
      expect(meta!.videoOffset, still.length);
      expect(meta.videoLength, video.length);
      expect(meta.presentationTimestampUs, 123456);
    });

    test('parses Samsung SEFT MotionPhoto_Data without XMP', () {
      final still = _minimalJpeg();
      final video = _fakeMp4(payloadBytes: 72);
      const key = 'MotionPhoto_Data';
      final dataRecord = <int>[
        0x00, 0x00, // padding
        ..._u16le(0x0A30), // type
        ..._u32le(key.length),
        ...key.codeUnits,
        ...video,
      ];
      final sefh = <int>[
        ...'SEFH'.codeUnits,
        ..._u32le(106), // version
        ..._u32le(1), // count
        // 12-byte directory entry: padding(2) + type(2) + offsetBeforeSefh(4) + dataLen(4)
        0x00, 0x00,
        ..._u16le(0x0A30),
        ..._u32le(dataRecord.length),
        ..._u32le(dataRecord.length),
      ];
      final trailer = <int>[..._u32le(sefh.length), ...'SEFT'.codeUnits];
      final bytes = Uint8List.fromList(<int>[
        ...still,
        ...dataRecord,
        ...sefh,
        ...trailer,
      ]);

      final meta = parseLivePhotoBytes(bytes);
      expect(meta, isNotNull);
      expect(meta!.videoOffset, still.length + 8 + key.length);
      expect(meta.videoLength, video.length);
    });

    test('parses Huawei legacy LIVE_ trailer', () {
      final still = _minimalJpeg();
      final video = _fakeMp4(payloadBytes: 64);
      final trailer = latin1.encode('LIVE_${video.length}'.padRight(20, ' '));
      final bytes = Uint8List.fromList(<int>[...still, ...video, ...trailer]);

      final meta = parseLivePhotoBytes(bytes);
      expect(meta, isNotNull);
      expect(meta!.videoOffset, still.length);
      expect(meta.videoLength, video.length);
    });

    test('parses HEIF Motion Photo with mpvd box and appended ftyp video', () {
      final heifFtyp = _isoBox('ftyp', <int>[
        ...'heic'.codeUnits,
        0,
        0,
        0,
        0,
        ...'mif1'.codeUnits,
      ]);
      final heifMeta = _isoBox('meta', List<int>.filled(24, 1));
      final video = _fakeMp4(payloadBytes: 88);

      // 1) 标准 mpvd 盒
      final mpvdBox = _isoBox('mpvd', video);
      final heifMpvd = Uint8List.fromList(<int>[
        ...heifFtyp,
        ...heifMeta,
        ...mpvdBox,
      ]);
      final meta1 = parseLivePhotoBytes(heifMpvd);
      expect(meta1, isNotNull);
      expect(meta1!.videoOffset, heifFtyp.length + heifMeta.length + 8);
      expect(meta1.videoLength, video.length);

      // 2) 尾部直接拼接 MP4 ftyp 盒
      final heifAppended = Uint8List.fromList(<int>[
        ...heifFtyp,
        ...heifMeta,
        ...video,
      ]);
      final meta2 = parseLivePhotoBytes(heifAppended);
      expect(meta2, isNotNull);
      expect(meta2!.videoOffset, heifFtyp.length + heifMeta.length);
      expect(meta2.videoLength, video.length);
    });

    test(
      'rejects ordinary photos, fake XMP without valid MP4, and truncated files',
      () {
        expect(parseLivePhotoBytes(_minimalJpeg()), isNull);
        expect(
          parseLivePhotoBytes(Uint8List.fromList(const <int>[1, 2, 3])),
          isNull,
        );

        // XMP 声称是实况，但末尾只是垃圾字节而非合法 MP4 ftyp。
        final xmp =
            '<x:xmpmeta xmlns:x="adobe:ns:meta/">'
            '<rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#">'
            '<rdf:Description xmlns:GCamera="http://ns.google.com/photos/1.0/camera/" '
            'GCamera:MicroVideo="1" GCamera:MicroVideoOffset="64"/>'
            '</rdf:RDF></x:xmpmeta>';
        final fake = Uint8List.fromList(<int>[
          ..._minimalJpeg(extraSegments: _xmpSegment(xmp)),
          ...List<int>.filled(64, 0x42),
        ]);
        expect(parseLivePhotoBytes(fake), isNull);
      },
    );

    test(
      'accepts valid QuickTime MOV without ftyp header when packing and parsing',
      () {
        final still = _minimalJpeg();
        final samples = <Uint8List>[
          _fakeHeaderlessMov(moovFirst: true),
          _fakeHeaderlessMov(withWide: true),
          _fakeHeaderlessMov(extended64Mdat: true),
        ];

        for (final mov in samples) {
          expect(validateLivePhotoVideoBytes(mov), 'video/quicktime');
          final packed = packMotionPhotoJpegBytes(
            stillJpegBytes: still,
            videoBytes: mov,
          );
          expect(packed, isNotNull);

          final meta = parseLivePhotoBytes(packed!);
          expect(meta, isNotNull);
          expect(meta!.mimeType, 'video/quicktime');
          expect(meta.fileExtension, '.mov');
          expect(meta.videoLength, mov.length);
          expect(
            packed.sublist(
              meta.videoOffset,
              meta.videoOffset + meta.videoLength,
            ),
            orderedEquals(mov),
          );
        }
      },
    );

    test('rejects malformed headerless QuickTime atom sequences', () {
      // 缺少 moov 仅含 mdat。
      expect(
        validateLivePhotoVideoBytes(
          Uint8List.fromList(_isoBox('mdat', List<int>.filled(32, 0x11))),
        ),
        isNull,
      );
      // 空壳 moov（载荷不足 8 字节）。
      expect(
        validateLivePhotoVideoBytes(
          Uint8List.fromList(<int>[
            ..._isoBox('moov', const <int>[]),
            ..._isoBox('mdat', List<int>.filled(24, 0x22)),
          ]),
        ),
        isNull,
      );
      // 合法 moov 后追加无效尾部字节。
      expect(
        validateLivePhotoVideoBytes(
          Uint8List.fromList(<int>[
            ..._fakeHeaderlessMov(moovFirst: true),
            0x01,
            0x02,
            0x03,
            0x04,
          ]),
        ),
        isNull,
      );
      // 64 位长度溢出的伪造 mdat 盒。
      expect(
        validateLivePhotoVideoBytes(
          Uint8List.fromList(<int>[
            0x00,
            0x00,
            0x00,
            0x01,
            ...'mdat'.codeUnits,
            0x7F,
            0xFF,
            0xFF,
            0xFF,
            0xFF,
            0xFF,
            0xFF,
            0xFF,
            ..._isoBox('moov', List<int>.filled(16, 0x01)),
          ]),
        ),
        isNull,
      );
    });
  });

  group(
    'LivePhotoService, HEIF preservation, and storage compression protection',
    () {
      late Directory tempRoot;

      setUp(() async {
        tempRoot = await Directory.systemTemp.createTemp(
          'jotsy_live_photo_test_',
        );
        LivePhotoService.debugReset();
        LivePhotoService.debugTemporaryDirectory = () async => tempRoot;
      });

      tearDown(() async {
        HeifImageConverter.debugTranscoder = null;
        LivePhotoService.debugReset();
        if (await tempRoot.exists()) {
          await tempRoot.delete(recursive: true);
        }
      });

      test(
        'resolves, caches, and extracts embedded video to temp cache',
        () async {
          final still = _minimalJpeg();
          final video = _fakeMp4(major: 'qt  ', payloadBytes: 200);
          final photoFile = File(p.join(tempRoot.path, 'sample.jpg'));
          final packed = packMotionPhotoJpegBytes(
            stillJpegBytes: still,
            videoBytes: video,
            videoMimeType: 'video/quicktime',
          )!;
          await photoFile.writeAsBytes(packed);

          expect(LivePhotoService.isResolved(photoFile.path), isFalse);
          final pending1 = LivePhotoService.resolve(photoFile.path);
          final pending2 = LivePhotoService.resolve(photoFile.path);
          expect(identical(pending1, pending2), isTrue);
          // 探测在后台 isolate 执行，调用当帧不会同步阻塞并写回缓存。
          expect(LivePhotoService.isResolved(photoFile.path), isFalse);
          final meta = await pending1;
          expect(meta, isNotNull);
          expect(meta!.mimeType, 'video/quicktime');
          expect(meta.fileExtension, '.mov');
          expect(LivePhotoService.isResolved(photoFile.path), isTrue);
          expect(LivePhotoService.peek(photoFile.path), meta);

          final extracted = await LivePhotoService.extractVideo(photoFile.path);
          expect(extracted, isNotNull);
          expect(p.extension(extracted!), '.mov');
          expect(
            p.dirname(extracted),
            p.join(tempRoot.path, LivePhotoService.cacheDirectoryName),
          );
          expect(await File(extracted).readAsBytes(), orderedEquals(video));

          // 二次提取直接复用已有缓存文件。
          final second = await LivePhotoService.extractVideo(photoFile.path);
          expect(second, extracted);

          // 非本地路径直接同步返回 null。
          expect(
            LivePhotoService.isResolved('https://example.com/a.jpg'),
            isTrue,
          );
          expect(
            await LivePhotoService.resolve('https://example.com/a.jpg'),
            isNull,
          );
          expect(
            await LivePhotoService.extractVideo('/nonexistent/live.jpg'),
            isNull,
          );
        },
      );

      test(
        'HeifImageConverter.convertImported preserves embedded HEIF live video',
        () async {
          final heifFtyp = _isoBox('ftyp', <int>[
            ...'heic'.codeUnits,
            0,
            0,
            0,
            0,
            ...'mif1'.codeUnits,
          ]);
          final video = _fakeMp4(payloadBytes: 150);
          final heifLive = Uint8List.fromList(<int>[
            ...heifFtyp,
            ..._isoBox('mpvd', video),
          ]);
          final source = File(p.join(tempRoot.path, 'IMG_LIVE.HEIC'));
          await source.writeAsBytes(heifLive);

          HeifImageConverter.debugTranscoder = (src, target) async {
            await File(target).writeAsBytes(_minimalJpeg());
            return true;
          };

          final converted = await HeifImageConverter.convertImported(
            source.path,
          );
          expect(p.extension(converted), '.jpg');
          expect(await source.exists(), isFalse);

          final meta = parseLivePhotoFileSync(converted);
          expect(meta, isNotNull);
          expect(meta!.videoLength, video.length);

          final extracted = await LivePhotoService.extractVideo(converted);
          expect(extracted, isNotNull);
          expect(await File(extracted!).readAsBytes(), orderedEquals(video));
        },
      );

      test(
        'packMotionPhotoJpegFiles accepts headerless QuickTime MOV paired file',
        () async {
          final stillFile = File(p.join(tempRoot.path, 'still.jpg'));
          final movFile = File(p.join(tempRoot.path, 'paired.mov'));
          final targetPath = p.join(tempRoot.path, 'packed.jpg');
          final movBytes = _fakeHeaderlessMov(withWide: true);
          await stillFile.writeAsBytes(_minimalJpeg());
          await movFile.writeAsBytes(movBytes);

          final ok = await packMotionPhotoJpegFiles(
            stillJpegPath: stillFile.path,
            videoPath: movFile.path,
            targetPath: targetPath,
          );
          expect(ok, isTrue);

          final meta = parseLivePhotoFileSync(targetPath);
          expect(meta, isNotNull);
          expect(meta!.mimeType, 'video/quicktime');
          expect(meta.fileExtension, '.mov');
          final extracted = await LivePhotoService.extractVideo(targetPath);
          expect(extracted, isNotNull);
          expect(p.extension(extracted!), '.mov');
          expect(await File(extracted).readAsBytes(), orderedEquals(movBytes));
        },
      );

      test(
        'HeifImageConverter keeps original HEIF and deletes partial output when live repack fails',
        () async {
          final heifFtyp = _isoBox('ftyp', <int>[
            ...'heic'.codeUnits,
            0,
            0,
            0,
            0,
            ...'mif1'.codeUnits,
          ]);
          final video = _fakeMp4(payloadBytes: 150);
          final heifLive = Uint8List.fromList(<int>[
            ...heifFtyp,
            ..._isoBox('mpvd', video),
          ]);
          final source = File(p.join(tempRoot.path, 'IMG_FAIL_REPACK.HEIC'));
          await source.writeAsBytes(heifLive);

          // 模拟转码写出非法 JPEG（或重封装阶段 I/O 失败），导致重封装返回 false。
          HeifImageConverter.debugTranscoder = (src, target) async {
            await File(
              target,
            ).writeAsBytes(const <int>[0x00, 0x01, 0x02, 0x03]);
            return true;
          };

          final target = HeifImageConverter.jpegSiblingPath(source.path);
          expect(await HeifImageConverter.toJpeg(source.path, target), isFalse);
          expect(await File(target).exists(), isFalse);
          expect(await source.exists(), isTrue);
          expect(await source.readAsBytes(), orderedEquals(heifLive));

          final imported = await HeifImageConverter.convertImported(
            source.path,
          );
          expect(imported, source.path);
          expect(await source.exists(), isTrue);
          expect(await File(target).exists(), isFalse);
        },
      );

      test(
        'PhotoManagerDayPhotoLibrary.buildImportPlatformFile does not fall back to static JPEG when iOS live photo packing fails',
        () async {
          final stillFile = File(p.join(tempRoot.path, 'IMG_IOS.JPG'));
          await stillFile.writeAsBytes(_minimalJpeg());

          // 1) 配对视频暂时不可用（例如 iCloud 未下载）：返回 null，走失败提示。
          final missingVideo =
              await PhotoManagerDayPhotoLibrary.buildImportPlatformFile(
                stillFile: stillFile,
                isLivePhoto: true,
                loadLiveVideoFile: () async => null,
                temporaryDirectory: () async => tempRoot,
              );
          expect(missingVideo, isNull);

          // 2) 配对视频损坏导致封装失败：返回 null 且不留下半成品目录。
          final badVideo = File(p.join(tempRoot.path, 'bad.mov'));
          await badVideo.writeAsBytes(const <int>[1, 2, 3, 4, 5, 6, 7, 8]);
          final packFailed =
              await PhotoManagerDayPhotoLibrary.buildImportPlatformFile(
                stillFile: stillFile,
                isLivePhoto: true,
                loadLiveVideoFile: () async => badVideo,
                temporaryDirectory: () async => tempRoot,
              );
          expect(packFailed, isNull);
          final importDir = Directory(
            p.join(tempRoot.path, LivePhotoService.importCacheDirectoryName),
          );
          if (await importDir.exists()) {
            expect(importDir.listSync(), isEmpty);
          }

          // 3) 配对视频合法（含无 ftyp QuickTime MOV）：正常返回单文件 Motion Photo。
          final goodMov = File(p.join(tempRoot.path, 'paired.mov'));
          final movBytes = _fakeHeaderlessMov(withWide: true);
          await goodMov.writeAsBytes(movBytes);
          final packed =
              await PhotoManagerDayPhotoLibrary.buildImportPlatformFile(
                stillFile: stillFile,
                isLivePhoto: true,
                loadLiveVideoFile: () async => goodMov,
                temporaryDirectory: () async => tempRoot,
              );
          expect(packed, isNotNull);
          final parsed = parseLivePhotoFileSync(packed!.path!);
          expect(parsed, isNotNull);
          expect(parsed!.mimeType, 'video/quicktime');
          expect(parsed.presentationTimestampUs, isNull);

          // 4) 普通静态图原样返回静态文件。
          final staticResult =
              await PhotoManagerDayPhotoLibrary.buildImportPlatformFile(
                stillFile: stillFile,
                isLivePhoto: false,
                loadLiveVideoFile: () async => null,
                temporaryDirectory: () async => tempRoot,
              );
          expect(staticResult, isNotNull);
          expect(staticResult!.path, stillFile.path);
        },
      );

      test(
        'storage scanner flags live photo and compression planner skips it',
        () async {
          final still = _minimalJpeg();
          final video = _fakeMp4(payloadBytes: 400 * 1024);
          final packed = packMotionPhotoJpegBytes(
            stillJpegBytes: still,
            videoBytes: video,
          )!;
          final file = File(p.join(tempRoot.path, 'big_live.jpg'));
          await file.writeAsBytes(packed);

          final header = readImageHeaderInfoSync(file.path);
          expect(header.format, StorageImageFormat.jpeg);
          expect(header.width, 100);
          expect(header.height, 80);
          expect(header.isLivePhoto, isTrue);

          final entry = StorageMediaEntry(
            key: 'diary_images/media_1/big_live.jpg',
            path: file.path,
            kind: DiaryBlockMediaKind.image,
            category: StorageCategory.images,
            bytes: packed.length,
            modifiedAt: DateTime(2026),
            refs: const <StorageMediaRef>[],
            image: header,
          );
          expect(
            estimateImageCompression(entry, StorageImagePreset.compact),
            isNull,
          );
        },
      );
    },
  );
}
