import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:node_diary/core/services/clipboard_image_encoder.dart';
import 'package:node_diary/core/services/storage/image_header_info.dart';

/// 构造标准 40 字节 `BITMAPINFOHEADER` 的 32 位 XRGB8888 `BI_RGB` BMP（与
/// Windows `pasteboard` 经 `CreateHBitmapXRGB8888` + `CreateBMPFile` 写出的
/// 格式一致，第 4 字节为 0）。
Uint8List _makeWindows32BitBmp(int width, int height, {required bool photo}) {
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
  data.setUint32(30, 0, Endian.little); // BI_RGB
  data.setUint32(34, pixelBytes, Endian.little);

  var seed = 0x13579BDF;
  var pos = 54;
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      if (photo) {
        seed = (seed * 1664525 + 1013904223) & 0xFFFFFFFF;
        final noise = (seed >> 26) & 0x3F;
        out[pos++] = ((x * 255 ~/ width) + noise) & 0xFF;
        out[pos++] = (((x + y) * 255 ~/ (width + height)) + noise) & 0xFF;
        out[pos++] = ((y * 255 ~/ height) + noise) & 0xFF;
        out[pos++] = 0;
      } else {
        final isHeader = y < 32;
        final isStripe = !isHeader && y % 24 == 0 && x > 20 && x < width - 20;
        final value = isHeader ? 220 : (isStripe ? 30 : 248);
        out[pos++] = value;
        out[pos++] = value;
        out[pos++] = value;
        out[pos++] = 0;
      }
    }
  }
  return out;
}

/// 构造 `BITMAPV4HEADER`（108 字节）32 位 BMP，可指定 alpha 掩码与逐像素 alpha。
Uint8List _makeV4Bmp(
  int width,
  int height, {
  required int alphaMask,
  required int pixelAlpha,
  int r = 200,
  int g = 40,
  int b = 40,
}) {
  const dibSize = 108;
  const headerSize = 14 + dibSize;
  final pixelBytes = width * height * 4;
  final total = headerSize + pixelBytes;
  final data = ByteData(total);
  final out = data.buffer.asUint8List();
  out[0] = 0x42;
  out[1] = 0x4D;
  data.setUint32(2, total, Endian.little);
  data.setUint32(10, headerSize, Endian.little);
  data.setUint32(14, dibSize, Endian.little);
  data.setInt32(18, width, Endian.little);
  data.setInt32(22, height, Endian.little);
  data.setUint16(26, 1, Endian.little);
  data.setUint16(28, 32, Endian.little);
  data.setUint32(30, 3, Endian.little); // BI_BITFIELDS
  data.setUint32(34, pixelBytes, Endian.little);
  data.setUint32(54, 0x00FF0000, Endian.little); // R
  data.setUint32(58, 0x0000FF00, Endian.little); // G
  data.setUint32(62, 0x000000FF, Endian.little); // B
  data.setUint32(66, alphaMask, Endian.little); // A

  var pos = headerSize;
  for (var i = 0; i < width * height; i++) {
    out[pos++] = b;
    out[pos++] = g;
    out[pos++] = r;
    out[pos++] = pixelAlpha;
  }
  return out;
}

img.Image _makeNoisyPhotoImage(
  int width,
  int height, {
  required int channels,
  int alpha = 255,
}) {
  final image = img.Image(width: width, height: height, numChannels: channels);
  var seed = 0x2468ACE1;
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      seed = (seed * 1664525 + 1013904223) & 0xFFFFFFFF;
      final n = (seed >> 26) & 0x3F;
      final r = ((y * 255 ~/ height) + n) & 0xFF;
      final g = (((x + y) * 255 ~/ (width + height)) + n) & 0xFF;
      final b = ((x * 255 ~/ width) + n) & 0xFF;
      if (channels == 4) {
        image.setPixelRgba(x, y, r, g, b, alpha);
      } else {
        image.setPixelRgb(x, y, r, g, b);
      }
    }
  }
  return image;
}

void main() {
  group('prepareClipboardImage', () {
    test(
      'compresses opaque high-entropy Windows 32-bit BMP into JPEG',
      () async {
        final bmp = _makeWindows32BitBmp(512, 384, photo: true);
        final prepared = await prepareClipboardImage(bmp);

        expect(prepared.fileName, 'clipboard.jpg');
        expect(prepared.bytes.length, lessThan(bmp.length ~/ 4));
        final header = parseImageHeader(prepared.bytes);
        expect(header.format, StorageImageFormat.jpeg);
        expect(header.width, 512);
        expect(header.height, 384);
      },
    );

    test(
      'compresses opaque UI screenshot BMP into lossless RGB PNG without alpha',
      () async {
        final bmp = _makeWindows32BitBmp(640, 480, photo: false);
        final prepared = await prepareClipboardImage(bmp);

        expect(prepared.fileName, 'clipboard.png');
        expect(prepared.bytes.length, lessThan(bmp.length ~/ 20));
        final header = parseImageHeader(prepared.bytes);
        expect(header.format, StorageImageFormat.png);
        expect(header.hasAlpha, isFalse);
        expect(header.width, 640);
        expect(header.height, 480);

        final decoded = img.decodePng(prepared.bytes)!;
        final pixel = decoded.getPixel(10, 10);
        expect(pixel.r, 248);
        expect(pixel.g, 248);
        expect(pixel.b, 248);
      },
    );

    test(
      'preserves transparency as PNG for V4 BMP with real translucent pixels',
      () async {
        final bmp = _makeV4Bmp(
          64,
          64,
          alphaMask: 0xFF000000,
          pixelAlpha: 120,
          r: 20,
          g: 180,
          b: 90,
        );
        final prepared = await prepareClipboardImage(bmp);

        expect(prepared.fileName, 'clipboard.png');
        expect(prepared.bytes.length, lessThan(bmp.length));
        final header = parseImageHeader(prepared.bytes);
        expect(header.format, StorageImageFormat.png);
        expect(header.hasAlpha, isTrue);

        final decoded = img.decodePng(prepared.bytes)!;
        expect(decoded.getPixel(10, 10).a, 120);
      },
    );

    test('keeps true RGB colors for V4 BMP whose alphaMask is zero', () async {
      final bmp = _makeV4Bmp(
        64,
        64,
        alphaMask: 0,
        pixelAlpha: 0,
        r: 210,
        g: 30,
        b: 50,
      );
      final prepared = await prepareClipboardImage(bmp);

      final decoded = img.decodeImage(prepared.bytes)!;
      final pixel = decoded.getPixel(10, 10);
      expect(pixel.r, closeTo(210, 5));
      expect(pixel.g, closeTo(30, 5));
      expect(pixel.b, closeTo(50, 5));
      expect(parseImageHeader(prepared.bytes).hasAlpha, isFalse);
    });

    test(
      're-encodes oversized opaque photo PNG to JPEG but preserves transparent '
      'and small PNGs verbatim',
      () async {
        final opaquePhoto = _makeNoisyPhotoImage(320, 240, channels: 4);
        final opaquePng = img.encodePng(opaquePhoto, level: 3);
        final preparedOpaque = await prepareClipboardImage(
          opaquePng,
          pngToJpegMinBytes: 64 * 1024,
        );
        expect(preparedOpaque.fileName, 'clipboard.jpg');
        expect(preparedOpaque.bytes.length, lessThan(opaquePng.length * 0.6));
        expect(
          parseImageHeader(preparedOpaque.bytes).format,
          StorageImageFormat.jpeg,
        );

        // 低于默认 2 MiB 门槛时零开销原样直通。
        final belowThreshold = await prepareClipboardImage(opaquePng);
        expect(belowThreshold.fileName, 'clipboard.png');
        expect(identical(belowThreshold.bytes, opaquePng), isTrue);

        // 含真实半透明像素的大 PNG 原样保留，不丢透明通道。
        final translucentPhoto = _makeNoisyPhotoImage(
          320,
          240,
          channels: 4,
          alpha: 255,
        )..setPixelRgba(10, 10, 255, 0, 0, 128);
        final translucentPng = img.encodePng(translucentPhoto, level: 3);
        final preparedTranslucent = await prepareClipboardImage(
          translucentPng,
          pngToJpegMinBytes: 64 * 1024,
        );
        expect(preparedTranslucent.fileName, 'clipboard.png');
        expect(preparedTranslucent.bytes, translucentPng);
      },
    );

    test(
      'passes through already-compressed formats with matching extensions',
      () async {
        final jpeg = img.encodeJpg(_makeNoisyPhotoImage(64, 64, channels: 3));
        final gif = Uint8List.fromList([
          0x47, 0x49, 0x46, 0x38, 0x39, 0x61, 1, 0, 1, 0, // GIF89a
        ]);
        final webp = Uint8List.fromList([
          0x52, 0x49, 0x46, 0x46, 0x1A, 0, 0, 0, // RIFF
          0x57, 0x45, 0x42, 0x50, 0x56, 0x50, 0x38, 0x20, // WEBP VP8
          ...List<int>.filled(20, 0),
        ]);
        final heic = Uint8List.fromList([
          0, 0, 0, 0x18, 0x66, 0x74, 0x79, 0x70, // ftyp
          0x68, 0x65, 0x69, 0x63, // heic
          ...List<int>.filled(12, 0),
        ]);

        final rJpeg = await prepareClipboardImage(jpeg);
        final rGif = await prepareClipboardImage(gif);
        final rWebp = await prepareClipboardImage(webp);
        final rHeic = await prepareClipboardImage(heic);

        expect(rJpeg.fileName, 'clipboard.jpg');
        expect(rJpeg.bytes, same(jpeg));
        expect(rGif.fileName, 'clipboard.gif');
        expect(rGif.bytes, same(gif));
        expect(rWebp.fileName, 'clipboard.webp');
        expect(rWebp.bytes, same(webp));
        expect(rHeic.fileName, 'clipboard.heic');
        expect(rHeic.bytes, same(heic));
      },
    );

    test(
      'falls back safely on truncated BMP, unknown bytes and empty input',
      () async {
        final brokenBmp = Uint8List.fromList([
          0x42, 0x4D, // BM
          ...List<int>.filled(40, 0),
        ]);
        final rBmp = await prepareClipboardImage(brokenBmp);
        expect(rBmp.fileName, 'clipboard.bmp');
        expect(rBmp.bytes, brokenBmp);

        final unknown = Uint8List.fromList([1, 2, 3, 4, 5, 6]);
        final rUnknown = await prepareClipboardImage(unknown);
        expect(rUnknown.fileName, 'clipboard.png');
        expect(rUnknown.bytes, same(unknown));

        final empty = Uint8List(0);
        final rEmpty = await prepareClipboardImage(empty);
        expect(rEmpty.fileName, 'clipboard.png');
        expect(rEmpty.bytes, same(empty));
      },
    );
  });
}
