import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'live_photo_parser.dart';

/// 实况照片的单文件封装与流式视频提取。
///
/// 职责边界：
/// - 封装（[packMotionPhotoJpegFiles] / [packMotionPhotoJpegBytes]）：把一份
///   静态 JPEG 与一份 MP4 / QuickTime 视频组装成标准 Google Motion Photo v2
///   单文件 JPEG，供 HEIF 实况转 JPEG 保留、iOS Live Photo 导入及测试使用；
/// - 提取（[extractLivePhotoVideoToFile]）：按 [LivePhotoMetadata] 从单文件
///   实况照片中流式提取视频字节到临时缓存路径；
/// - 写文件一律先写临时文件再原子改名，确保崩溃或取消不留残缺产物。

/// 将 [stillJpegPath] 与 [videoPath] 流式封装为标准 Motion Photo v2 JPEG。
Future<bool> packMotionPhotoJpegFiles({
  required String stillJpegPath,
  required String videoPath,
  required String targetPath,
  String? videoMimeType,
  int? presentationTimestampUs,
}) async {
  final stillFile = File(stillJpegPath);
  final videoFile = File(videoPath);
  if (!await stillFile.exists() || !await videoFile.exists()) return false;
  final videoLength = await videoFile.length();
  final stillLength = await stillFile.length();
  if (videoLength < 16 || stillLength < 4) return false;

  final stillHead = await _readFileSlice(
    stillFile,
    0,
    math.min(stillLength, 16),
  );
  if (stillHead.length < 2 || stillHead[0] != 0xFF || stillHead[1] != 0xD8) {
    return false;
  }
  final detectedMime = await Isolate.run(
    () => validateLivePhotoVideoFileSync(videoPath),
  );
  if (detectedMime == null) return false;
  final effectiveMime =
      videoMimeType != null && videoMimeType.startsWith('video/')
      ? videoMimeType
      : detectedMime;

  final xmpSegment = _buildMotionPhotoXmpApp1Segment(
    videoLength: videoLength,
    videoMimeType: effectiveMime,
    presentationTimestampUs: presentationTimestampUs,
  );
  return _writePackedJpeg(
    stillFile: stillFile,
    xmpSegment: xmpSegment,
    targetPath: targetPath,
    appendVideo: (sink) => sink.addStream(videoFile.openRead()),
  );
}

/// 将 [stillJpegPath] 与位于 [videoContainerPath] 中 [metadata] 区间的实况视频
/// 直接流式封装成 [targetPath]（无需先把视频落地一遍，供 HEIF 转 JPEG 保留实况）。
Future<bool> packMotionPhotoJpegFromSlice({
  required String stillJpegPath,
  required String videoContainerPath,
  required LivePhotoMetadata metadata,
  required String targetPath,
}) async {
  final stillFile = File(stillJpegPath);
  final container = File(videoContainerPath);
  if (!await stillFile.exists() || !await container.exists()) return false;
  final stillLength = await stillFile.length();
  final containerLength = await container.length();
  if (stillLength < 4 ||
      metadata.videoOffset <= 0 ||
      metadata.videoLength < 16 ||
      metadata.videoOffset + metadata.videoLength > containerLength) {
    return false;
  }

  final stillHead = await _readFileSlice(
    stillFile,
    0,
    math.min(stillLength, 16),
  );
  if (stillHead.length < 2 || stillHead[0] != 0xFF || stillHead[1] != 0xD8) {
    return false;
  }
  final detectedMime = await Isolate.run(
    () => validateLivePhotoVideoFileSync(
      videoContainerPath,
      offset: metadata.videoOffset,
      length: metadata.videoLength,
    ),
  );
  if (detectedMime == null) return false;
  final effectiveMime = metadata.mimeType.startsWith('video/')
      ? metadata.mimeType
      : detectedMime;

  final xmpSegment = _buildMotionPhotoXmpApp1Segment(
    videoLength: metadata.videoLength,
    videoMimeType: effectiveMime,
    presentationTimestampUs: metadata.presentationTimestampUs,
  );
  return _writePackedJpeg(
    stillFile: stillFile,
    xmpSegment: xmpSegment,
    targetPath: targetPath,
    appendVideo: (sink) async {
      final reader = await container.open();
      try {
        await reader.setPosition(metadata.videoOffset);
        await _pipeExactSlice(reader, metadata.videoLength, sink);
      } finally {
        await reader.close();
      }
    },
  );
}

/// 将 [stillJpegBytes] 与 [videoBytes] 在内存中封装为标准 Motion Photo v2 JPEG。
Uint8List? packMotionPhotoJpegBytes({
  required Uint8List stillJpegBytes,
  required Uint8List videoBytes,
  String? videoMimeType,
  int? presentationTimestampUs,
}) {
  if (stillJpegBytes.length < 4 ||
      stillJpegBytes[0] != 0xFF ||
      stillJpegBytes[1] != 0xD8) {
    return null;
  }
  final detectedMime = validateLivePhotoVideoBytes(videoBytes);
  if (detectedMime == null) return null;
  final effectiveMime =
      videoMimeType != null && videoMimeType.startsWith('video/')
      ? videoMimeType
      : detectedMime;
  final xmpSegment = _buildMotionPhotoXmpApp1Segment(
    videoLength: videoBytes.length,
    videoMimeType: effectiveMime,
    presentationTimestampUs: presentationTimestampUs,
  );
  final builder = BytesBuilder(copy: false)
    ..add(const <int>[0xFF, 0xD8])
    ..add(xmpSegment)
    ..add(stillJpegBytes.sublist(2))
    ..add(videoBytes);
  return builder.takeBytes();
}

/// 从实况照片 [sourcePath] 中按 [metadata] 流式提取内嵌视频到 [targetPath]。
Future<bool> extractLivePhotoVideoToFile({
  required String sourcePath,
  required LivePhotoMetadata metadata,
  required String targetPath,
}) async {
  final source = File(sourcePath);
  if (!await source.exists()) return false;
  final fileLength = await source.length();
  if (metadata.videoOffset <= 0 ||
      metadata.videoLength < 16 ||
      metadata.videoOffset + metadata.videoLength > fileLength) {
    return false;
  }

  final target = File(targetPath);
  final staging = File(
    '${target.path}.tmp_${DateTime.now().microsecondsSinceEpoch}',
  );
  RandomAccessFile? reader;
  IOSink? sink;
  try {
    await target.parent.create(recursive: true);
    reader = await source.open();
    await reader.setPosition(metadata.videoOffset);
    sink = staging.openWrite();
    await _pipeExactSlice(reader, metadata.videoLength, sink);
    await sink.flush();
    await sink.close();
    sink = null;
    await reader.close();
    reader = null;
    if (await target.exists()) await target.delete();
    await staging.rename(target.path);
    return true;
  } catch (_) {
    try {
      await reader?.close();
    } catch (_) {}
    try {
      await sink?.close();
    } catch (_) {}
    try {
      if (await staging.exists()) await staging.delete();
    } catch (_) {}
    return false;
  }
}

Future<bool> _writePackedJpeg({
  required File stillFile,
  required Uint8List xmpSegment,
  required String targetPath,
  required Future<void> Function(IOSink sink) appendVideo,
}) async {
  final target = File(targetPath);
  final staging = File(
    '${target.path}.live_tmp_${DateTime.now().microsecondsSinceEpoch}',
  );
  IOSink? sink;
  try {
    await target.parent.create(recursive: true);
    sink = staging.openWrite();
    await _copyJpegWithInsertedXmp(stillFile, xmpSegment, sink);
    await appendVideo(sink);
    await sink.flush();
    await sink.close();
    sink = null;
    if (await target.exists()) await target.delete();
    await staging.rename(target.path);
    return true;
  } catch (_) {
    try {
      await sink?.close();
    } catch (_) {}
    try {
      if (await staging.exists()) await staging.delete();
    } catch (_) {}
    return false;
  }
}

Uint8List _buildMotionPhotoXmpApp1Segment({
  required int videoLength,
  required String videoMimeType,
  int? presentationTimestampUs,
}) {
  // 按 Android Motion Photo 规范：未知静态帧时间戳必须写为 -1（0 表示视频首帧）。
  final pts = presentationTimestampUs != null && presentationTimestampUs >= 0
      ? presentationTimestampUs
      : -1;
  final xmp =
      '<x:xmpmeta xmlns:x="adobe:ns:meta/" x:xmptk="Jotsy">'
      '<rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#">'
      '<rdf:Description rdf:about="" '
      'xmlns:Camera="http://ns.google.com/photos/1.0/camera/" '
      'xmlns:Container="http://ns.google.com/photos/1.0/container/" '
      'xmlns:Item="http://ns.google.com/photos/1.0/container/item/" '
      'Camera:MotionPhoto="1" '
      'Camera:MotionPhotoVersion="1" '
      'Camera:MotionPhotoPresentationTimestampUs="$pts">'
      '<Container:Directory><rdf:Seq>'
      '<rdf:li rdf:parseType="Resource">'
      '<Container:Item Item:Mime="image/jpeg" Item:Semantic="Primary" '
      'Item:Length="0" Item:Padding="0"/>'
      '</rdf:li>'
      '<rdf:li rdf:parseType="Resource">'
      '<Container:Item Item:Mime="$videoMimeType" Item:Semantic="MotionPhoto" '
      'Item:Length="$videoLength" Item:Padding="0"/>'
      '</rdf:li>'
      '</rdf:Seq></Container:Directory>'
      '</rdf:Description></rdf:RDF></x:xmpmeta>';
  final payload = utf8.encode('$livePhotoXmpHeaderPrefix$xmp');
  final length = payload.length + 2;
  final out = Uint8List(2 + length);
  out[0] = 0xFF;
  out[1] = 0xE1;
  out[2] = (length >> 8) & 0xFF;
  out[3] = length & 0xFF;
  out.setRange(4, out.length, payload);
  return out;
}

Future<void> _copyJpegWithInsertedXmp(
  File stillFile,
  Uint8List xmpSegment,
  IOSink sink,
) async {
  final reader = await stillFile.open();
  try {
    final totalLength = await reader.length();
    sink.add(const <int>[0xFF, 0xD8]);
    sink.add(xmpSegment);

    var offset = 2;
    while (offset + 2 <= totalLength) {
      await reader.setPosition(offset);
      final header = await reader.read(4);
      if (header.length < 2 || header[0] != 0xFF) break;
      final marker = header[1];
      if (marker == 0xFF) {
        sink.add(const <int>[0xFF]);
        offset++;
        continue;
      }
      if (marker == 0xDA || marker == 0xD9) break;
      if (marker == 0x01 || (marker >= 0xD0 && marker <= 0xD8)) {
        sink.add(header.sublist(0, 2));
        offset += 2;
        continue;
      }
      if (header.length < 4) break;
      final segmentLength = (header[2] << 8) | header[3];
      if (segmentLength < 2 || offset + 2 + segmentLength > totalLength) break;

      var skip = false;
      if (marker == 0xE1 &&
          segmentLength - 2 > livePhotoXmpHeaderPrefix.length &&
          segmentLength <= livePhotoMaxXmpSegmentBytes) {
        await reader.setPosition(offset + 4);
        final payload = await reader.read(segmentLength - 2);
        if (payload.length >= livePhotoXmpHeaderPrefix.length &&
            String.fromCharCodes(payload, 0, livePhotoXmpHeaderPrefix.length) ==
                livePhotoXmpHeaderPrefix) {
          final text = utf8.decode(
            payload.sublist(livePhotoXmpHeaderPrefix.length),
            allowMalformed: true,
          );
          if (text.contains('MotionPhoto') || text.contains('MicroVideo')) {
            skip = true;
          }
        }
      }
      if (!skip) {
        await reader.setPosition(offset);
        await _pipeExactSlice(reader, 2 + segmentLength, sink);
      }
      offset += 2 + segmentLength;
    }

    if (offset < totalLength) {
      await reader.setPosition(offset);
      await _pipeExactSlice(reader, totalLength - offset, sink);
    }
  } finally {
    await reader.close();
  }
}

Future<void> _pipeExactSlice(
  RandomAccessFile reader,
  int count,
  IOSink sink,
) async {
  const chunkSize = 64 * 1024;
  var remaining = count;
  while (remaining > 0) {
    final chunk = await reader.read(
      remaining < chunkSize ? remaining : chunkSize,
    );
    if (chunk.isEmpty) {
      throw const FileSystemException('Unexpected EOF while copying slice');
    }
    sink.add(chunk);
    remaining -= chunk.length;
  }
}

Future<Uint8List> _readFileSlice(File file, int offset, int count) async {
  final raf = await file.open();
  try {
    await raf.setPosition(offset);
    return await raf.read(count);
  } finally {
    await raf.close();
  }
}
