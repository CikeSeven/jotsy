import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:node_diary/ui/widgets/long_image/streaming_png_encoder.dart';

void main() {
  group('StreamingPngEncoder', () {
    test(
      'encodes multi-band premultiplied RGBA into exact lossless RGB PNG',
      () {
        const width = 41;
        const height = 100;
        const bgR = 0xFA;
        const bgG = 0xF5;
        const bgB = 0xEA;

        final expected = Uint8List(width * height * 3);
        final rawRgba = Uint8List(width * height * 4);
        for (var y = 0; y < height; y++) {
          for (var x = 0; x < width; x++) {
            final p = (y * width + x) * 4;
            final e = (y * width + x) * 3;
            if (y % 11 == 0) {
              // 全透明像素：应回退到不透明底色。
              rawRgba[p] = 0;
              rawRgba[p + 1] = 0;
              rawRgba[p + 2] = 0;
              rawRgba[p + 3] = 0;
              expected[e] = bgR;
              expected[e + 1] = bgG;
              expected[e + 2] = bgB;
            } else if (x % 7 == 0) {
              // 半透明预乘像素（a = 128）：SourceOver 合成到底色上。
              const a = 128;
              const r = 40;
              const g = 80;
              const b = 100;
              rawRgba[p] = r;
              rawRgba[p + 1] = g;
              rawRgba[p + 2] = b;
              rawRgba[p + 3] = a;
              const inv = 255 - a;
              expected[e] = (r + ((bgR * inv + 127) ~/ 255)).clamp(0, 255);
              expected[e + 1] = (g + ((bgG * inv + 127) ~/ 255)).clamp(0, 255);
              expected[e + 2] = (b + ((bgB * inv + 127) ~/ 255)).clamp(0, 255);
            } else {
              // 不透明高频图案，专门压测 Sub 滤波与跨带接缝。
              final r = (x * 7 + y * 3) & 0xFF;
              final g = (x * 5 ^ y * 11) & 0xFF;
              final b = (255 - ((x + y * 2) & 0xFF)) & 0xFF;
              rawRgba[p] = r;
              rawRgba[p + 1] = g;
              rawRgba[p + 2] = b;
              rawRgba[p + 3] = 255;
              expected[e] = r;
              expected[e + 1] = g;
              expected[e + 2] = b;
            }
          }
        }

        final encoder = StreamingPngEncoder(
          width: width,
          height: height,
          backgroundRed: bgR,
          backgroundGreen: bgG,
          backgroundBlue: bgB,
        );
        // 故意用不整除的三带（37 + 37 + 26 = 100）喂入。
        final bandHeights = <int>[37, 37, 26];
        var y = 0;
        for (final rows in bandHeights) {
          final slice = Uint8List.sublistView(
            rawRgba,
            y * width * 4,
            (y + rows) * width * 4,
          );
          encoder.addRgbaBand(slice, rowCount: rows);
          y += rows;
        }
        final pngBytes = encoder.finish();

        final decoded = img.decodePng(pngBytes);
        expect(decoded, isNotNull);
        expect(decoded!.width, width);
        expect(decoded.height, height);
        expect(decoded.numChannels, 3);
        for (var row = 0; row < height; row++) {
          for (var col = 0; col < width; col++) {
            final pixel = decoded.getPixel(col, row);
            final idx = (row * width + col) * 3;
            expect(pixel.r.toInt(), expected[idx], reason: 'R at ($col, $row)');
            expect(
              pixel.g.toInt(),
              expected[idx + 1],
              reason: 'G at ($col, $row)',
            );
            expect(
              pixel.b.toInt(),
              expected[idx + 2],
              reason: 'B at ($col, $row)',
            );
          }
        }
      },
    );

    test('supports padded row stride and tall multi-band streaming', () {
      const width = 300;
      const height = 4096;
      const stride = width * 4 + 16; // 每行末尾多 16 字节无效填充。
      final encoder = StreamingPngEncoder(
        width: width,
        height: height,
        backgroundRed: 255,
        backgroundGreen: 255,
        backgroundBlue: 255,
      );
      const bandRows = 512;
      final bandBuf = Uint8List(bandRows * stride);
      for (var start = 0; start < height; start += bandRows) {
        for (var r = 0; r < bandRows; r++) {
          final globalY = start + r;
          final colorR = (globalY * 255) ~/ height;
          final colorG = globalY.isEven ? 200 : 50;
          final colorB = (globalY ~/ bandRows) * 30;
          final base = r * stride;
          for (var x = 0; x < width; x++) {
            final p = base + x * 4;
            bandBuf[p] = colorR;
            bandBuf[p + 1] = colorG;
            bandBuf[p + 2] = colorB;
            bandBuf[p + 3] = 255;
          }
        }
        encoder.addRgbaBand(
          bandBuf,
          rowCount: bandRows,
          rowStrideBytes: stride,
        );
      }

      final pngBytes = encoder.finish();
      final decoded = img.decodePng(pngBytes);
      expect(decoded, isNotNull);
      expect((decoded!.width, decoded.height), (width, height));
      // 抽检首行、跨带交界上下两行与末行。
      for (final y in <int>[0, 511, 512, 1535, 1536, 4095]) {
        final px = decoded.getPixel(width ~/ 2, y);
        expect(px.r.toInt(), (y * 255) ~/ height, reason: 'row $y');
        expect(px.g.toInt(), y.isEven ? 200 : 50, reason: 'row $y');
        expect(px.b.toInt(), (y ~/ bandRows) * 30, reason: 'row $y');
      }
    });

    test('rejects invalid row counts, short buffers, and premature finish', () {
      final encoder = StreamingPngEncoder(
        width: 4,
        height: 4,
        backgroundRed: 0,
        backgroundGreen: 0,
        backgroundBlue: 0,
      );
      expect(() => encoder.finish(), throwsStateError);
      expect(
        () => encoder.addRgbaBand(Uint8List(8), rowCount: 1),
        throwsArgumentError,
      );
      expect(
        () => encoder.addRgbaBand(Uint8List(4 * 5 * 4), rowCount: 5),
        throwsArgumentError,
      );
      encoder.addRgbaBand(Uint8List(4 * 4 * 4), rowCount: 4);
      final bytes = encoder.finish();
      expect(bytes, isNotEmpty);
      expect(() => encoder.finish(), throwsStateError);
      expect(
        () => encoder.addRgbaBand(Uint8List(16), rowCount: 1),
        throwsStateError,
      );
    });

    test('rejects non-positive width or height with ArgumentError', () {
      expect(
        () => StreamingPngEncoder(
          width: 0,
          height: 4,
          backgroundRed: 0,
          backgroundGreen: 0,
          backgroundBlue: 0,
        ),
        throwsArgumentError,
      );
      expect(
        () => StreamingPngEncoder(
          width: 4,
          height: -2,
          backgroundRed: 0,
          backgroundGreen: 0,
          backgroundBlue: 0,
        ),
        throwsArgumentError,
      );
    });

    test('abort closes zlib sink idempotently and rejects further writes', () {
      final encoder = StreamingPngEncoder(
        width: 8,
        height: 8,
        backgroundRed: 255,
        backgroundGreen: 255,
        backgroundBlue: 255,
      );
      encoder.addRgbaBand(Uint8List(8 * 2 * 4), rowCount: 2);
      encoder.abort();
      // 重复调用安全空操作。
      encoder.abort();
      expect(() => encoder.finish(), throwsStateError);
      expect(
        () => encoder.addRgbaBand(Uint8List(8 * 4), rowCount: 1),
        throwsStateError,
      );
    });
  });
}
