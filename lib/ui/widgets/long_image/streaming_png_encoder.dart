import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// 流式分带 PNG 编码器（8-bit Truecolor RGB，无 alpha 通道）。
///
/// 用于把超长图按整数物理像素带逐带光栅化得到的预乘 RGBA 缓冲（Flutter
/// `ui.ImageByteFormat.rawRgba`）直接压缩为标准 PNG 文件，而无需在 GPU 或 CPU
/// 上一次性分配整张超长位图。
///
/// - 输入：输出图像宽、高与不透明底色 `(r, g, b)`，以及按自上而下顺序分批
///   喂入的预乘 RGBA 像素带；
/// - 输出：完整的 PNG 字节（`IHDR` + 若干 `IDAT` + `IEND`）；
/// - 副作用：无；仅在实例内部维护压缩流与输出缓冲。
///
/// 为什么用 RGB + Sub 滤波 + `dart:io` 原生 `ZLibEncoder`：
/// 1. 长图底层总有不透明纸色 / 背景色，不带透明通道可省 25% 原始字节，也能
///    避免社交应用把半透明边缘叠成黑底；
/// 2. Sub 滤波对纯色底与文字排版极其友好，同一行相邻同色像素差值为 0，大幅
///    减小产物并加快压缩；
/// 3. 直接使用 Dart VM 内置的原生 C zlib（而非纯 Dart 压缩），超长图编码耗时
///    与峰值内存显著更低。
class StreamingPngEncoder {
  StreamingPngEncoder({
    required this.width,
    required this.height,
    required int backgroundRed,
    required int backgroundGreen,
    required int backgroundBlue,
    int compressionLevel = 4,
  }) : _bgR = backgroundRed.clamp(0, 255),
       _bgG = backgroundGreen.clamp(0, 255),
       _bgB = backgroundBlue.clamp(0, 255),
       _scanlineBytes = 1 + width * 3 {
    if (width <= 0) {
      throw ArgumentError.value(width, 'width', 'PNG width must be positive');
    }
    if (height <= 0) {
      throw ArgumentError.value(
        height,
        'height',
        'PNG height must be positive',
      );
    }
    _output.add(_pngSignature);
    _writeIhdr();
    _idatSink = _IdatChunkSink(_output);
    _zlibSink = ZLibEncoder(
      level: compressionLevel.clamp(0, 9),
    ).startChunkedConversion(_idatSink);
  }

  /// PNG 8 字节文件头。
  static const List<int> _pngSignature = <int>[
    0x89,
    0x50,
    0x4E,
    0x47,
    0x0D,
    0x0A,
    0x1A,
    0x0A,
  ];

  /// 每次批量喂给原生 zlib 的最大扫描行缓冲字节数：减少逐行跨原生边界的
  /// 调用次数，同时把临时缓冲控制在约 256 KiB 内。
  static const int _batchBufferBytes = 256 * 1024;

  /// PNG Filter Type 1（Sub）：每通道记录相对左侧像素的差值（mod 256）。
  static const int _filterSub = 1;

  static final Uint32List _crcTable = _buildCrcTable();

  final int width;
  final int height;
  final int _bgR;
  final int _bgG;
  final int _bgB;
  final int _scanlineBytes;

  final BytesBuilder _output = BytesBuilder(copy: false);
  late final _IdatChunkSink _idatSink;
  late final ByteConversionSink _zlibSink;
  Uint8List? _batchBuffer;
  int _rowsWritten = 0;
  bool _finished = false;

  /// 已写入编码器的物理像素行数。
  int get rowsWritten => _rowsWritten;

  /// 追加一个自上而下的预乘 RGBA 像素带。
  ///
  /// [premultipliedRgba] 为 `ui.ImageByteFormat.rawRgba` 输出的字节视图；
  /// [rowCount] 为本带实际有效行数；[rowStrideBytes] 默认为 `width * 4`。
  void addRgbaBand(
    Uint8List premultipliedRgba, {
    required int rowCount,
    int? rowStrideBytes,
  }) {
    if (_finished) {
      throw StateError('Cannot add rows after finish()');
    }
    if (rowCount <= 0) {
      return;
    }
    if (_rowsWritten + rowCount > height) {
      throw ArgumentError(
        'Row overflow: writing $rowCount rows at $_rowsWritten exceeds $height',
      );
    }
    final stride = rowStrideBytes ?? width * 4;
    if (stride < width * 4) {
      throw ArgumentError('Row stride $stride is smaller than ${width * 4}');
    }
    final requiredBytes = rowCount * stride;
    if (premultipliedRgba.length < requiredBytes) {
      throw ArgumentError(
        'RGBA buffer too short: ${premultipliedRgba.length} < $requiredBytes',
      );
    }

    final rowsPerBatch = (_batchBufferBytes ~/ _scanlineBytes).clamp(
      1,
      rowCount,
    );
    final batchCapacity = rowsPerBatch * _scanlineBytes;
    final batch = _batchBuffer != null && _batchBuffer!.length >= batchCapacity
        ? _batchBuffer!
        : (_batchBuffer = Uint8List(batchCapacity));

    var batchOffset = 0;
    final bgR = _bgR;
    final bgG = _bgG;
    final bgB = _bgB;

    for (var row = 0; row < rowCount; row++) {
      var src = row * stride;
      batch[batchOffset++] = _filterSub;
      var prevR = 0;
      var prevG = 0;
      var prevB = 0;

      for (var x = 0; x < width; x++) {
        final a = premultipliedRgba[src + 3];
        int r;
        int g;
        int b;
        if (a == 255) {
          r = premultipliedRgba[src];
          g = premultipliedRgba[src + 1];
          b = premultipliedRgba[src + 2];
        } else if (a == 0) {
          r = bgR;
          g = bgG;
          b = bgB;
        } else {
          // rawRgba 是预乘 alpha：SourceOver 不透明底色即 src + bg * (1 - a)。
          final inv = 255 - a;
          r = premultipliedRgba[src] + ((bgR * inv + 127) ~/ 255);
          g = premultipliedRgba[src + 1] + ((bgG * inv + 127) ~/ 255);
          b = premultipliedRgba[src + 2] + ((bgB * inv + 127) ~/ 255);
          if (r > 255) r = 255;
          if (g > 255) g = 255;
          if (b > 255) b = 255;
        }
        src += 4;

        batch[batchOffset] = (r - prevR) & 0xFF;
        batch[batchOffset + 1] = (g - prevG) & 0xFF;
        batch[batchOffset + 2] = (b - prevB) & 0xFF;
        batchOffset += 3;
        prevR = r;
        prevG = g;
        prevB = b;
      }

      if (batchOffset + _scanlineBytes > batch.length) {
        _zlibSink.addSlice(batch, 0, batchOffset, false);
        batchOffset = 0;
      }
    }

    if (batchOffset > 0) {
      _zlibSink.addSlice(batch, 0, batchOffset, false);
    }
    _rowsWritten += rowCount;
  }

  /// 结束流式压缩、写出 `IEND` 并返回完整 PNG 字节。
  Uint8List finish() {
    if (_finished) {
      throw StateError('StreamingPngEncoder.finish() already called');
    }
    if (_rowsWritten != height) {
      throw StateError(
        'Incomplete PNG: expected $height rows, got $_rowsWritten',
      );
    }
    _finished = true;
    _zlibSink.close();
    _writeChunk(_output, _typeIend, const <int>[]);
    _batchBuffer = null;
    return _output.takeBytes();
  }

  /// 异常中断编码时显式关闭底层原生 zlib 压缩流并释放临时缓冲，避免等待 GC。
  /// 已正常 [finish] 或重复调用时安全空操作。
  void abort() {
    if (_finished) {
      return;
    }
    _finished = true;
    _batchBuffer = null;
    try {
      _zlibSink.close();
    } catch (_) {}
    _output.clear();
  }

  void _writeIhdr() {
    final data = Uint8List(13);
    final view = ByteData.sublistView(data);
    view.setUint32(0, width, Endian.big);
    view.setUint32(4, height, Endian.big);
    data[8] = 8; // bit depth: 8
    data[9] = 2; // color type: Truecolor RGB
    data[10] = 0; // compression: deflate
    data[11] = 0; // filter: adaptive
    data[12] = 0; // interlace: none
    _writeChunk(_output, _typeIhdr, data);
  }

  static const List<int> _typeIhdr = <int>[0x49, 0x48, 0x44, 0x52];
  static const List<int> _typeIdat = <int>[0x49, 0x44, 0x41, 0x54];
  static const List<int> _typeIend = <int>[0x49, 0x45, 0x4E, 0x44];

  static void _writeChunk(
    BytesBuilder out,
    List<int> type,
    List<int> data, [
    int start = 0,
    int? end,
  ]) {
    final actualEnd = end ?? data.length;
    final length = actualEnd - start;
    final header = Uint8List(8);
    ByteData.sublistView(header).setUint32(0, length, Endian.big);
    header[4] = type[0];
    header[5] = type[1];
    header[6] = type[2];
    header[7] = type[3];
    out.add(header);
    if (length > 0) {
      if (data is Uint8List && start == 0 && actualEnd == data.length) {
        out.add(data);
      } else {
        out.add(Uint8List.fromList(data.sublist(start, actualEnd)));
      }
    }
    final crc = _crc32(type, data, start, actualEnd);
    final trailer = Uint8List(4);
    ByteData.sublistView(trailer).setUint32(0, crc, Endian.big);
    out.add(trailer);
  }

  static Uint32List _buildCrcTable() {
    final table = Uint32List(256);
    for (var n = 0; n < 256; n++) {
      var c = n;
      for (var k = 0; k < 8; k++) {
        c = (c & 1) != 0 ? (0xEDB88320 ^ (c >>> 1)) : (c >>> 1);
      }
      table[n] = c;
    }
    return table;
  }

  static int _crc32(List<int> type, List<int> data, int start, int end) {
    var crc = 0xFFFFFFFF;
    for (var i = 0; i < 4; i++) {
      crc = _crcTable[(crc ^ type[i]) & 0xFF] ^ (crc >>> 8);
    }
    for (var i = start; i < end; i++) {
      crc = _crcTable[(crc ^ data[i]) & 0xFF] ^ (crc >>> 8);
    }
    return (crc ^ 0xFFFFFFFF) & 0xFFFFFFFF;
  }
}

/// 将 zlib 分片输出合并成适中大小的 PNG `IDAT` 块，避免产生大量碎片 chunk。
class _IdatChunkSink extends ByteConversionSinkBase {
  _IdatChunkSink(this._out);

  static const int _targetChunkBytes = 64 * 1024;

  final BytesBuilder _out;
  // copy: true 确保存入缓冲区的分片独立拥有字节副本，不与上游可复用 slice 缓冲产生别名风险。
  final BytesBuilder _pending = BytesBuilder(copy: true);

  @override
  void add(List<int> chunk) {
    if (chunk.isEmpty) {
      return;
    }
    _pending.add(chunk);
    if (_pending.length >= _targetChunkBytes) {
      _flush();
    }
  }

  @override
  void addSlice(List<int> chunk, int start, int end, bool isLast) {
    if (end > start) {
      _pending.add(
        chunk is Uint8List
            ? Uint8List.sublistView(chunk, start, end)
            : chunk.sublist(start, end),
      );
      if (_pending.length >= _targetChunkBytes) {
        _flush();
      }
    }
    if (isLast) {
      close();
    }
  }

  @override
  void close() {
    _flush();
  }

  void _flush() {
    if (_pending.isEmpty) {
      return;
    }
    final bytes = _pending.takeBytes();
    StreamingPngEncoder._writeChunk(_out, StreamingPngEncoder._typeIdat, bytes);
  }
}
