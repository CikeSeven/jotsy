import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:meta/meta.dart';
import 'package:xml/xml.dart';

import 'heif_image_converter.dart';

/// 实况照片（Motion Photo / Live Photo）在单文件容器里的内嵌视频位置。
///
/// 职责边界：
/// - 只描述“视频流位于源文件的哪个字节区间与封装类型”，不持有文件句柄与像素；
/// - 由 [parseLivePhotoFileSync] / [parseLivePhotoBytes] 识别并校验有效 MP4 /
///   QuickTime 视频头后返回；无效、截断或普通静态图一律返回 null。
@immutable
class LivePhotoMetadata {
  const LivePhotoMetadata({
    required this.videoOffset,
    required this.videoLength,
    this.mimeType = 'video/mp4',
    this.presentationTimestampUs,
  });

  /// 内嵌视频在源文件中的字节起点。
  final int videoOffset;

  /// 内嵌视频的字节长度。
  final int videoLength;

  /// 视频 MIME 类型（常见为 `video/mp4`，iOS QuickTime 封装时为 `video/quicktime`）。
  final String mimeType;

  /// 封面静态帧对应在视频中的时间戳（微秒）；源文件未记录时为 null。
  final int? presentationTimestampUs;

  /// 提取到缓存时使用的文件扩展名。
  String get fileExtension => mimeType == 'video/quicktime' ? '.mov' : '.mp4';

  @override
  bool operator ==(Object other) =>
      other is LivePhotoMetadata &&
      other.videoOffset == videoOffset &&
      other.videoLength == videoLength &&
      other.mimeType == mimeType &&
      other.presentationTimestampUs == presentationTimestampUs;

  @override
  int get hashCode =>
      Object.hash(videoOffset, videoLength, mimeType, presentationTimestampUs);

  @override
  String toString() =>
      'LivePhotoMetadata(offset: $videoOffset, length: $videoLength, '
      'mime: $mimeType, ptsUs: $presentationTimestampUs)';
}

/// 实况照片 JPEG APP1 XMP 段固定前缀。
const String livePhotoXmpHeaderPrefix = 'http://ns.adobe.com/xap/1.0/\x00';

/// 单段 APP1 XMP 的安全上限，防止损坏文件触发大内存分配。
const int livePhotoMaxXmpSegmentBytes = 256 * 1024;

/// 常见视频容器 ISO BMFF 品牌（排除 HEIC / HEIF / AVIF 静态图品牌）。
const Set<String> _videoBrands = <String>{
  'mp41',
  'mp42',
  'isom',
  'iso2',
  'iso3',
  'iso4',
  'iso5',
  'iso6',
  'avc1',
  'hvc1',
  'hev1',
  'M4V ',
  'M4A ',
  'qt  ',
  '3gp4',
  '3gp5',
  '3gp6',
  '3g2a',
  'mp71',
  'dash',
  'MSNV',
  'f4v ',
};

/// 解析本地文件是否为实况照片（同步，适合后台 isolate 与轻量文件头探测）。
///
/// 支持主流单文件格式：
/// - Google Motion Photo v2（Android 11+ / Pixel / 小米 / OPPO / vivo / 荣耀 /
///   三星新机型：`Camera:MotionPhoto` + `Container:Directory` XMP）；
/// - Google MicroVideo v1（旧安卓机型：`GCamera:MicroVideoOffset` XMP）；
/// - 三星 Motion Photo（尾部 `SEFT` 索引或 `MotionPhoto_Data` 标记）；
/// - 华为 / 荣耀旧版动态照片（尾部 `LIVE_` 偏移标记）；
/// - HEIF / HEIC Motion Photo（顶层 `mpvd` 盒或文件尾追加的视频 `ftyp` 盒）。
///
/// 只按段 / 盒头跳转读取关键元数据与视频起点校验，不把整张照片读进内存；
/// 任何 I/O 或格式异常都安全返回 null，不抛出。
LivePhotoMetadata? parseLivePhotoFileSync(String path) {
  RandomAccessFile? file;
  try {
    final target = File(path);
    if (!target.existsSync()) return null;
    file = target.openSync();
    final length = file.lengthSync();
    if (length < 64) return null;
    return _parseReader(_FileSliceReader(file, length));
  } on FileSystemException {
    return null;
  } finally {
    try {
      file?.closeSync();
    } on FileSystemException {
      // 忽略关闭失败。
    }
  }
}

/// 解析内存字节是否为实况照片（供测试与内存字节流复用）。
LivePhotoMetadata? parseLivePhotoBytes(Uint8List bytes) {
  if (bytes.length < 64) return null;
  return _parseReader(_MemorySliceReader(bytes));
}

/// 经典无 `ftyp` QuickTime（`.mov`）容器允许出现在首位的顶层 atom 类型。
const Set<String> _quickTimeLeadingAtoms = <String>{
  'moov',
  'mdat',
  'wide',
  'free',
  'skip',
  'pnot',
  'PICT',
  'uuid',
};

const Set<String> _quickTimeTopLevelAtoms = <String>{
  ..._quickTimeLeadingAtoms,
  'ftyp',
  'meta',
  'udta',
  'junk',
  'pdin',
  'moof',
  'mfra',
  'styp',
  'sidx',
};

/// 校验一段视频文件头字节是否为合法的带 `ftyp` 的 MP4 / QuickTime 容器，并返回其 MIME。
String? validateLivePhotoVideoHeaderBytes(
  Uint8List head,
  int totalVideoLength,
) {
  if (head.length < 16 || totalVideoLength < 32) return null;
  final ftypSize = _u32be(head, 0);
  if (ftypSize < 16 || ftypSize > totalVideoLength || ftypSize > 512) {
    return null;
  }
  if (String.fromCharCodes(head, 4, 8) != 'ftyp') return null;
  if (HeifImageConverter.isHeifHeader(head)) return null;

  final major = String.fromCharCodes(head, 8, 12);
  var isVideo = _videoBrands.contains(major);
  if (!isVideo) {
    final end = math.min(ftypSize, head.length);
    for (var pos = 16; pos + 4 <= end; pos += 4) {
      if (_videoBrands.contains(String.fromCharCodes(head, pos, pos + 4))) {
        isVideo = true;
        break;
      }
    }
  }
  if (!isVideo) return null;
  return major == 'qt  ' ? 'video/quicktime' : 'video/mp4';
}

/// 校验整段内存字节是否为合法实况视频（支持带 `ftyp` 的 MP4 / MOV 及不以
/// `ftyp` 开头的经典 QuickTime MOV 顶层 atom 链）。
String? validateLivePhotoVideoBytes(Uint8List bytes) {
  if (bytes.length < 16) return null;
  return _validateVideoAt(_MemorySliceReader(bytes), 0, bytes.length);
}

/// 校验本地文件 [path] 的 `[offset, offset + length)` 区间是否为合法实况视频
/// （[offset] 为 0、[length] 为 null 时校验整份文件）。
String? validateLivePhotoVideoFileSync(
  String path, {
  int offset = 0,
  int? length,
}) {
  RandomAccessFile? file;
  try {
    final target = File(path);
    if (!target.existsSync()) return null;
    file = target.openSync();
    final fileLength = file.lengthSync();
    final span = length ?? (fileLength - offset);
    if (offset < 0 || span < 16 || offset + span > fileLength) return null;
    return _validateVideoAt(_FileSliceReader(file, fileLength), offset, span);
  } on FileSystemException {
    return null;
  } finally {
    try {
      file?.closeSync();
    } on FileSystemException {
      // 忽略关闭失败。
    }
  }
}

// ---------------------------------------------------------------------------
// 内部实现：字节读取抽象与各格式解析器
// ---------------------------------------------------------------------------

abstract interface class _SliceReader {
  int get length;
  Uint8List readAt(int offset, int count);
}

class _FileSliceReader implements _SliceReader {
  _FileSliceReader(this._file, this.length);

  final RandomAccessFile _file;
  @override
  final int length;

  @override
  Uint8List readAt(int offset, int count) {
    if (offset < 0 || offset >= length || count <= 0) return Uint8List(0);
    final actual = math.min(count, length - offset);
    _file.setPositionSync(offset);
    return _file.readSync(actual);
  }
}

class _MemorySliceReader implements _SliceReader {
  _MemorySliceReader(this._bytes);

  final Uint8List _bytes;
  @override
  int get length => _bytes.length;

  @override
  Uint8List readAt(int offset, int count) {
    if (offset < 0 || offset >= length || count <= 0) return Uint8List(0);
    final end = math.min(length, offset + count);
    return Uint8List.sublistView(_bytes, offset, end);
  }
}

LivePhotoMetadata? _parseReader(_SliceReader reader) {
  final head = reader.readAt(0, math.min(reader.length, 64));
  if (head.length < 12) return null;
  if (head[0] == 0xFF && head[1] == 0xD8) return _parseJpegMotionPhoto(reader);
  if (HeifImageConverter.isHeifHeader(head)) {
    return _parseHeifMotionPhoto(reader);
  }
  return null;
}

LivePhotoMetadata? _parseJpegMotionPhoto(_SliceReader reader) {
  final xmpBlocks = _readJpegXmpBlocks(reader);
  final seftStart = _findSamsungSeftStart(reader);

  for (final xmp in xmpBlocks) {
    final parsed = _parseXmpMetadata(xmp, reader, seftStart: seftStart);
    if (parsed != null) return parsed;
  }
  if (seftStart != null) {
    final samsung = _parseSamsungSeft(reader, seftStart);
    if (samsung != null) return samsung;
  }
  return _parseHuaweiLiveTrailer(reader);
}

/// 沿 JPEG 段头跳读，只读取 APP1 XMP 段，跳过 EXIF / ICC 等其他段。
List<String> _readJpegXmpBlocks(_SliceReader reader) {
  final results = <String>[];
  var offset = 2;
  var segmentsVisited = 0;
  while (offset + 2 <= reader.length && segmentsVisited < 128) {
    segmentsVisited++;
    final header = reader.readAt(offset, 4);
    if (header.length < 2 || header[0] != 0xFF) break;
    final marker = header[1];
    if (marker == 0xFF) {
      offset++;
      continue;
    }
    if (marker == 0xD9 || marker == 0xDA) break;
    if (marker == 0x01 || (marker >= 0xD0 && marker <= 0xD8)) {
      offset += 2;
      continue;
    }
    if (header.length < 4) break;
    final segmentLength = (header[2] << 8) | header[3];
    if (segmentLength < 2) break;
    final payloadOffset = offset + 4;
    final payloadLength = segmentLength - 2;
    if (marker == 0xE1 &&
        payloadLength > livePhotoXmpHeaderPrefix.length &&
        payloadLength <= livePhotoMaxXmpSegmentBytes) {
      final prefix = reader.readAt(
        payloadOffset,
        livePhotoXmpHeaderPrefix.length,
      );
      if (prefix.length == livePhotoXmpHeaderPrefix.length &&
          String.fromCharCodes(prefix) == livePhotoXmpHeaderPrefix) {
        final payload = reader.readAt(
          payloadOffset + livePhotoXmpHeaderPrefix.length,
          payloadLength - livePhotoXmpHeaderPrefix.length,
        );
        results.add(utf8.decode(payload, allowMalformed: true));
      }
    }
    offset += 2 + segmentLength;
  }
  return results;
}

LivePhotoMetadata? _parseXmpMetadata(
  String xmp,
  _SliceReader reader, {
  int? seftStart,
}) {
  if (!xmp.contains('MotionPhoto') && !xmp.contains('MicroVideo')) return null;
  final XmlDocument doc;
  try {
    doc = XmlDocument.parse(xmp);
  } on XmlException {
    return null;
  }

  if (_findXmpValue(doc, 'MotionPhoto') == '1') {
    final rawPts = int.tryParse(
      _findXmpValue(doc, 'MotionPhotoPresentationTimestampUs') ?? '',
    );
    final pts = rawPts != null && rawPts >= 0 ? rawPts : null;
    final items = _parseContainerDirectory(doc);
    if (items.isNotEmpty) {
      final resolved = _resolveDirectoryVideo(
        items,
        reader,
        presentationTimestampUs: pts,
        seftStart: seftStart,
      );
      if (resolved != null) return resolved;
    }
  }

  if (_findXmpValue(doc, 'MicroVideo') == '1') {
    final offsetFromEnd = int.tryParse(
      _findXmpValue(doc, 'MicroVideoOffset') ?? '',
    );
    if (offsetFromEnd != null &&
        offsetFromEnd >= 16 &&
        offsetFromEnd < reader.length) {
      final rawPts = int.tryParse(
        _findXmpValue(doc, 'MicroVideoPresentationTimestampUs') ?? '',
      );
      final pts = rawPts != null && rawPts >= 0 ? rawPts : null;
      final candidateOffset = reader.length - offsetFromEnd;
      final mime = _validateVideoAt(reader, candidateOffset, offsetFromEnd);
      if (mime != null) {
        return LivePhotoMetadata(
          videoOffset: candidateOffset,
          videoLength: offsetFromEnd,
          mimeType: mime,
          presentationTimestampUs: pts,
        );
      }
    }
  }
  return null;
}

class _ContainerItem {
  const _ContainerItem({
    required this.mime,
    required this.semantic,
    required this.length,
    required this.padding,
  });

  final String mime;
  final String semantic;
  final int length;
  final int padding;

  bool get isVideo =>
      semantic.toLowerCase() == 'motionphoto' ||
      semantic.toLowerCase() == 'microvideo' ||
      mime.toLowerCase().startsWith('video/');
}

List<_ContainerItem> _parseContainerDirectory(XmlDocument doc) {
  final items = <_ContainerItem>[];
  void collect(XmlElement element) {
    final mime = _attrOrChild(element, 'Mime') ?? '';
    final semantic = _attrOrChild(element, 'Semantic') ?? '';
    final length = int.tryParse(_attrOrChild(element, 'Length') ?? '') ?? 0;
    final padding = int.tryParse(_attrOrChild(element, 'Padding') ?? '') ?? 0;
    if (mime.isEmpty && semantic.isEmpty) return;
    items.add(
      _ContainerItem(
        mime: mime,
        semantic: semantic,
        length: length,
        padding: padding,
      ),
    );
  }

  for (final element in doc.descendants.whereType<XmlElement>()) {
    if (element.name.local == 'Item') {
      collect(element);
    } else if (element.name.local == 'li' &&
        !element.childElements.any((child) => child.name.local == 'Item')) {
      collect(element);
    }
  }
  return items;
}

LivePhotoMetadata? _resolveDirectoryVideo(
  List<_ContainerItem> items,
  _SliceReader reader, {
  int? presentationTimestampUs,
  int? seftStart,
}) {
  final videoIndex = items.indexWhere((item) => item.isVideo);
  if (videoIndex < 0) return null;
  final videoItem = items[videoIndex];
  if (videoItem.length < 16 || videoItem.length >= reader.length) return null;

  final candidates = <int>[];
  void addCandidate(int offset) {
    if (offset > 0 &&
        offset + videoItem.length <= reader.length &&
        !candidates.contains(offset)) {
      candidates.add(offset);
    }
  }

  var tailNoPadding = 0;
  var tailWithPadding = 0;
  for (var i = videoIndex; i < items.length; i++) {
    tailNoPadding += items[i].length;
    tailWithPadding += items[i].length + items[i].padding;
  }
  addCandidate(reader.length - tailNoPadding);
  addCandidate(reader.length - tailWithPadding);
  addCandidate(reader.length - videoItem.length);
  if (seftStart != null) {
    addCandidate(seftStart - tailNoPadding);
    addCandidate(seftStart - videoItem.length);
  }

  for (final offset in candidates) {
    final detectedMime = _validateVideoAt(reader, offset, videoItem.length);
    if (detectedMime != null) {
      final declared = videoItem.mime.toLowerCase();
      return LivePhotoMetadata(
        videoOffset: offset,
        videoLength: videoItem.length,
        mimeType: declared.startsWith('video/') ? declared : detectedMime,
        presentationTimestampUs: presentationTimestampUs,
      );
    }
  }
  return null;
}

int? _findSamsungSeftStart(_SliceReader reader) {
  if (reader.length < 16) return null;
  final tail = reader.readAt(reader.length - 8, 8);
  if (tail.length < 8 || String.fromCharCodes(tail, 4, 8) != 'SEFT') {
    return null;
  }
  final headerSize = _u32le(tail, 0);
  final sefhOffset = reader.length - 8 - headerSize;
  if (sefhOffset < 0 || sefhOffset + 12 > reader.length - 8) return null;
  final head = reader.readAt(sefhOffset, 4);
  if (head.length < 4 || String.fromCharCodes(head) != 'SEFH') return null;
  return sefhOffset;
}

LivePhotoMetadata? _parseSamsungSeft(_SliceReader reader, int sefhOffset) {
  final header = reader.readAt(sefhOffset, 12);
  if (header.length < 12) return null;
  final count = _u32le(header, 8);
  if (count <= 0 || count > 64) return null;
  final tableBytes = reader.readAt(sefhOffset + 12, count * 12);
  if (tableBytes.length < count * 12) return null;

  for (var i = 0; i < count; i++) {
    final base = i * 12;
    final entryType = _u16le(tableBytes, base + 2);
    final offsetBeforeSefh = _u32le(tableBytes, base + 4);
    final dataLength = _u32le(tableBytes, base + 8);
    final entryStart = sefhOffset - offsetBeforeSefh;
    if (entryStart < 0 ||
        dataLength < 48 ||
        entryStart + dataLength > sefhOffset) {
      continue;
    }
    final recordHeader = reader.readAt(entryStart, math.min(64, dataLength));
    if (recordHeader.length < 8) continue;
    final keyLength = _u32le(recordHeader, 4);
    if (keyLength <= 0 || keyLength > 48 || 8 + keyLength >= dataLength) {
      continue;
    }
    final key = String.fromCharCodes(recordHeader, 8, 8 + keyLength);
    if (key != 'MotionPhoto_Data' && entryType != 0x0A30) continue;
    final videoOffset = entryStart + 8 + keyLength;
    final videoLength = dataLength - 8 - keyLength;
    final mime = _validateVideoAt(reader, videoOffset, videoLength);
    if (mime != null) {
      return LivePhotoMetadata(
        videoOffset: videoOffset,
        videoLength: videoLength,
        mimeType: mime,
      );
    }
  }
  return null;
}

LivePhotoMetadata? _parseHuaweiLiveTrailer(_SliceReader reader) {
  final tailSize = math.min(reader.length, 64);
  final tail = reader.readAt(reader.length - tailSize, tailSize);
  final text = latin1.decode(tail, allowInvalid: true);
  final match = RegExp(r'LIVE_(\d+)').firstMatch(text);
  if (match == null) return null;
  final value = int.tryParse(match.group(1) ?? '');
  if (value == null || value < 16 || value >= reader.length) return null;

  final trailerStart = reader.length - tailSize + match.start;
  final candidates = <(int, int)>[
    (value, trailerStart - value),
    (trailerStart - value, value),
    (reader.length - value, value),
  ];
  for (final (offset, length) in candidates) {
    if (offset <= 0 || length < 16 || offset + length > reader.length) continue;
    final mime = _validateVideoAt(reader, offset, length);
    if (mime != null) {
      return LivePhotoMetadata(
        videoOffset: offset,
        videoLength: length,
        mimeType: mime,
      );
    }
  }
  return null;
}

LivePhotoMetadata? _parseHeifMotionPhoto(_SliceReader reader) {
  var offset = 0;
  var boxesVisited = 0;
  while (offset + 8 <= reader.length && boxesVisited < 128) {
    boxesVisited++;
    final header = reader.readAt(offset, 16);
    if (header.length < 8) break;
    var boxSize = _u32be(header, 0);
    final boxType = String.fromCharCodes(header, 4, 8);
    var headerLength = 8;
    if (boxSize == 1) {
      if (header.length < 16) break;
      boxSize = _u64be(header, 8);
      headerLength = 16;
    } else if (boxSize == 0) {
      boxSize = reader.length - offset;
    }
    if (boxSize < headerLength || boxSize > reader.length - offset) break;

    if (boxType == 'mpvd') {
      final payloadOffset = offset + headerLength;
      final payloadLength = boxSize - headerLength;
      final mime = _validateVideoAt(reader, payloadOffset, payloadLength);
      if (mime != null) {
        return LivePhotoMetadata(
          videoOffset: payloadOffset,
          videoLength: payloadLength,
          mimeType: mime,
        );
      }
    } else if (boxType == 'ftyp' && offset > 0) {
      final remaining = reader.length - offset;
      final mime = _validateVideoAt(reader, offset, remaining);
      if (mime != null) {
        return LivePhotoMetadata(
          videoOffset: offset,
          videoLength: remaining,
          mimeType: mime,
        );
      }
    }
    offset += boxSize;
  }
  return null;
}

String? _validateVideoAt(_SliceReader reader, int offset, int length) {
  if (offset < 0 || length < 16 || offset + length > reader.length) {
    return null;
  }
  final head = reader.readAt(offset, math.min(64, length));
  final ftypMime = validateLivePhotoVideoHeaderBytes(head, length);
  if (ftypMime != null) return ftypMime;
  return _validateHeaderlessQuickTime(reader, offset, length);
}

/// 校验不带 `ftyp` 头的经典 QuickTime `.mov` 容器：
/// 仅跳过顶层 atom 头，要求所有顶层 atom 严丝合缝铺满 `[offset, offset + length)`、
/// 类型均属于合法 QuickTime 顶层 atom，且至少包含影片头 `moov`（防随机字节误判）。
String? _validateHeaderlessQuickTime(
  _SliceReader reader,
  int offset,
  int length,
) {
  final first = reader.readAt(offset, 8);
  if (first.length < 8) return null;
  final firstType = String.fromCharCodes(first, 4, 8);
  if (!_quickTimeLeadingAtoms.contains(firstType)) return null;

  final end = offset + length;
  var cursor = offset;
  var atomsVisited = 0;
  var sawMoov = false;
  while (cursor < end && atomsVisited < 512) {
    atomsVisited++;
    if (cursor + 8 > end) return null;
    final header = reader.readAt(cursor, math.min(16, end - cursor));
    if (header.length < 8) return null;
    var boxSize = _u32be(header, 0);
    final boxType = String.fromCharCodes(header, 4, 8);
    if (!_quickTimeTopLevelAtoms.contains(boxType)) return null;
    var headerLength = 8;
    if (boxSize == 1) {
      if (header.length < 16) return null;
      boxSize = _u64be(header, 8);
      headerLength = 16;
    } else if (boxSize == 0) {
      boxSize = end - cursor;
    }
    if (boxSize < headerLength || boxSize > end - cursor) return null;
    // `moov` 必须携带至少一个子 atom（≥ 8 字节载荷），排除空壳伪造。
    if (boxType == 'moov') {
      if (boxSize - headerLength < 8) return null;
      sawMoov = true;
    }
    cursor += boxSize;
  }
  return sawMoov && cursor == end ? 'video/quicktime' : null;
}

String? _findXmpValue(XmlDocument doc, String localName) {
  for (final element in doc.descendants.whereType<XmlElement>()) {
    for (final attr in element.attributes) {
      if (attr.name.local == localName) {
        final value = attr.value.trim();
        if (value.isNotEmpty) return value;
      }
    }
    if (element.name.local == localName) {
      final value = element.innerText.trim();
      if (value.isNotEmpty) return value;
    }
  }
  return null;
}

String? _attrOrChild(XmlElement element, String localName) {
  for (final attr in element.attributes) {
    if (attr.name.local == localName) return attr.value.trim();
  }
  for (final child in element.childElements) {
    if (child.name.local == localName) return child.innerText.trim();
  }
  return null;
}

int _u16le(Uint8List b, int at) => b[at] | (b[at + 1] << 8);
int _u32be(Uint8List b, int at) =>
    (b[at] << 24) | (b[at + 1] << 16) | (b[at + 2] << 8) | b[at + 3];
int _u32le(Uint8List b, int at) =>
    b[at] | (b[at + 1] << 8) | (b[at + 2] << 16) | (b[at + 3] << 24);
int _u64be(Uint8List b, int at) =>
    (_u32be(b, at) << 32) | (_u32be(b, at + 4) & 0xFFFFFFFF);
