import '../audio_embed_codec.dart';
import '../file_embed_codec.dart';
import '../mind_map/mind_map_blocks.dart';
import '../mind_map/mind_map_image.dart';
import '../mind_map/mind_map_schema.dart';
import 'diary_blocks_codec.dart';
import 'diary_blocks_schema.dart';
import 'diary_blocks_walk.dart';

/// 正文媒体引用的统一入口：兼容解码后按块顺序扫描，或原地改写媒体路径。
/// 不读取文件；备份层传入路径映射并负责检查文件是否存在。只访问明确的媒体
/// 字段，不把正文文字、链接或 metadata 中恰好同名的键当作媒体。

enum DiaryBlockMediaKind { image, video, audio, attachment }

class DiaryBlockMedia {
  const DiaryBlockMedia(this.kind, this.path);

  final DiaryBlockMediaKind kind;

  /// 损坏的录音/附件仍计入媒体数量，但没有可提取或重绑的路径。
  final String? path;
}

Iterable<DiaryBlockMedia> diaryContentMedia(String content) =>
    diaryBlocksMedia(decodeStoredDiaryBlocks(content));

Iterable<DiaryBlockMedia> diaryBlocksMedia(
  Map<String, Object?> document,
) sync* {
  for (final (node, _) in walkDiaryBlocks(document)) {
    yield* diaryNodeMedia(node);
  }
}

/// 一个块里的媒体：媒体块本身、思维导图块内节点图片，或旧版多键嵌入里能认出的几项。
///
/// 与 [diaryBlocksMedia] 同一口径（它就是逐块调用这里），供存储引用、备份
/// 校验与图片编号（[extractDiaryImageSources]）共用。块级 Markdown 标记
/// （如 AI 读写与源码模式）须先按块类型保留 `mind_map` 的独立身份，避免把
/// 带节点图片的导图块误当成独立图片块。
Iterable<DiaryBlockMedia> diaryNodeMedia(Map<String, Object?> node) sync* {
  final data = diaryBlockData(node);
  final type = node[kDiaryBlockTypeKey];
  if (type == kDiaryBlockUnknownEmbed) {
    // 无法完整解析的历史嵌入仍保留在 value 中；统计与路径提取不能因此
    // 漏掉其中可识别的媒体，尤其是旧版多键嵌入。
    final value = data[kDiaryBlockValueKey];
    if (value is Map) {
      for (final entry in value.entries) {
        final media = diaryBlockMediaOf(entry.key, entry.value);
        if (media != null) yield media;
      }
    }
  } else if (type == kDiaryBlockMindMap) {
    for (final path in mindMapImagePaths(mindMapOfBlockData(data))) {
      yield DiaryBlockMedia(DiaryBlockMediaKind.image, path);
    }
  } else {
    final media = diaryBlockMediaOf(type, data);
    if (media != null) yield media;
  }
}

/// 一个块（或旧版多键嵌入里的一项）的媒体；不是媒体块时为 null。
///
/// [type] 为块类型（或旧嵌入的键），[data] 为它的 data；图片没有路径时
/// 不算媒体，录音 / 附件损坏时仍算（路径为 null）。
DiaryBlockMedia? diaryBlockMediaOf(Object? type, Object? data) {
  final kind = switch (type) {
    kDiaryBlockImage => DiaryBlockMediaKind.image,
    kDiaryBlockVideo => DiaryBlockMediaKind.video,
    kDiaryBlockAudio => DiaryBlockMediaKind.audio,
    kDiaryBlockAttachment || 'file' => DiaryBlockMediaKind.attachment,
    _ => null,
  };
  if (kind == null) return null;
  final path = kind == DiaryBlockMediaKind.audio
      ? DiaryAudioAttachment.tryDecode(data)?.path
      : DiaryFileAttachment.tryDecode(data)?.path;
  if (kind == DiaryBlockMediaKind.image && path == null) return null;
  return DiaryBlockMedia(kind, path);
}

/// 按正文顺序返回图片来源，保留重复项，由调用方决定是否去重。
Iterable<String> extractDiaryImageSources(String content) sync* {
  // 纯文字或不含图片 / 旧版未知嵌入块的正文直接跳过 jsonDecode；
  // 含 `\u` 转义（如 `"\u0069mage"`）时回退走完整解码，避免漏图。
  if (!content.contains('"image"') &&
      !content.contains('"unknown_embed"') &&
      !content.contains(r'\u')) {
    return;
  }
  for (final media in diaryContentMedia(content)) {
    if (media.kind == DiaryBlockMediaKind.image && media.path != null) {
      yield media.path!;
    }
  }
}

Set<String> extractDiaryAudioPaths(String content) => <String>{
  for (final media in diaryContentMedia(content))
    if (media.kind == DiaryBlockMediaKind.audio && media.path != null)
      media.path!,
};

/// 视频和附件都属于托管文件；图片、录音由各自的存储服务管理。
Set<String> extractDiaryFilePaths(String content) => <String>{
  for (final media in diaryContentMedia(content))
    if ((media.kind == DiaryBlockMediaKind.video ||
            media.kind == DiaryBlockMediaKind.attachment) &&
        media.path != null)
      media.path!,
};

/// 原地重绑文档中的路径，完整保留媒体的显示属性及未知 metadata。
/// 调用方应传入本次解码得到的独立文档；异步映射依次执行，备份层据此记录
/// 实际引用的暂存文件，避免遗漏嵌套块或重复搬运共享文件。
Future<void> rewriteDiaryBlocksMediaPaths(
  Map<String, Object?> document,
  Future<String> Function(DiaryBlockMediaKind kind, String path) rewrite,
) async {
  for (final (node, _) in walkDiaryBlocks(document)) {
    final data = diaryBlockData(node);
    if (node[kDiaryBlockTypeKey] == kDiaryBlockUnknownEmbed) {
      final value = data[kDiaryBlockValueKey];
      if (value is! Map) continue;
      final updated = Map<String, Object?>.from(value);
      for (final entry in updated.entries.toList()) {
        final media = diaryBlockMediaOf(entry.key, entry.value);
        if (media?.path case final path?) {
          final target = await rewrite(media!.kind, path);
          if (target != path) {
            updated[entry.key] = replaceDiaryFilePath(entry.value, target);
          }
        }
      }
      node[kDiaryBlockDataKey] = Map<String, Object?>.of(data)
        ..[kDiaryBlockValueKey] = updated;
      continue;
    }
    if (node[kDiaryBlockTypeKey] == kDiaryBlockMindMap) {
      final updated = await rewriteMindMapImagePathsAsync(
        mindMapOfBlockData(data),
        (path) => rewrite(DiaryBlockMediaKind.image, path),
      );
      if (updated != null) {
        node[kDiaryBlockDataKey] = Map<String, Object?>.of(data)
          ..[kMindMapBlockMapKey] = updated.toJson();
      }
      continue;
    }
    final media = diaryBlockMediaOf(node[kDiaryBlockTypeKey], data);
    if (media?.path case final path?) {
      final target = await rewrite(media!.kind, path);
      if (target != path) {
        node[kDiaryBlockDataKey] = replaceDiaryFilePath(data, target);
      }
    }
  }
}
