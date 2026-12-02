import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../database/diary_blocks/diary_blocks_schema.dart';
import 'audio_duration_probe.dart';
import 'diary_audio_storage_service.dart';
import 'journal_import_models.dart';

/// 在主 isolate 中对缺少已知时长的音频附件补跑 [probeAudioDuration]：
///
/// - 读得出正时长（`> Duration.zero`）：把暂存文件从 `diary_attachments/` 移入
///   暂存区的 `diary_recordings/`，并将正文块文档里的 `attachment` 块升级为带
///   真实 `durationMs` 的 `audio` 录音块；
/// - 读不出（`null`、0 时长、损坏或不支持的格式）：保持在 `diary_attachments/`
///   中作为普通附件，绝不生成时长为 0 的假录音块或指向错误目录的录音块。
Future<List<JournalImportEntry>> resolvePendingJournalAudioEmbeds(
  List<JournalImportEntry> entries, {
  required Set<String> pendingPaths,
  required String stagingPath,
  AudioDurationProbe probe = probeAudioDuration,
  void Function(int done, int total)? onProgress,
}) async {
  if (pendingPaths.isEmpty || entries.isEmpty) return entries;

  final total = pendingPaths.length;
  onProgress?.call(0, total);
  final promoted = <String, ({String path, Duration duration})>{};
  var seq = 0;
  var completed = 0;
  for (final rawPath in pendingPaths) {
    final source = File(rawPath);
    if (!source.existsSync()) {
      completed++;
      onProgress?.call(completed, total);
      continue;
    }
    final Duration? duration;
    try {
      duration = await probe(source.path);
    } catch (_) {
      completed++;
      onProgress?.call(completed, total);
      continue;
    }
    if (duration == null || duration <= Duration.zero) {
      completed++;
      onProgress?.call(completed, total);
      continue;
    }

    final target = _nextRecordingTarget(
      stagingPath,
      p.basename(source.path),
      seq++,
    );
    target.parent.createSync(recursive: true);
    source.renameSync(target.path);
    promoted[p.normalize(rawPath)] = (path: target.path, duration: duration);
    completed++;
    onProgress?.call(completed, total);
  }
  if (promoted.isEmpty) return entries;

  return <JournalImportEntry>[
    for (final entry in entries) _rewriteEntryAudioBlocks(entry, promoted),
  ];
}

File _nextRecordingTarget(String stagingPath, String fileName, int seq) {
  var index = seq;
  while (true) {
    final candidate = File(
      p.join(
        stagingPath,
        DiaryAudioStorageService.directoryName,
        'probed_$index',
        fileName,
      ),
    );
    if (!candidate.existsSync()) return candidate;
    index++;
  }
}

JournalImportEntry _rewriteEntryAudioBlocks(
  JournalImportEntry entry,
  Map<String, ({String path, Duration duration})> promoted,
) {
  final Object? decoded;
  try {
    decoded = jsonDecode(entry.contentJson);
  } on FormatException {
    return entry;
  }
  if (decoded is! Map<String, Object?>) return entry;
  final doc = decoded[kDiaryBlocksDocumentKey];
  if (doc is! Map<String, Object?>) return entry;
  if (!_rewriteNode(doc, promoted)) return entry;
  return entry.copyWithContentJson(jsonEncode(decoded));
}

bool _rewriteNode(
  Map<String, Object?> node,
  Map<String, ({String path, Duration duration})> promoted,
) {
  var changed = false;
  if (node[kDiaryBlockTypeKey] == kDiaryBlockAttachment) {
    final data = node[kDiaryBlockDataKey];
    if (data is Map<String, Object?>) {
      final path = data[kDiaryBlockPathKey];
      if (path is String) {
        final target = promoted[p.normalize(path)];
        if (target != null) {
          final name = data['name'];
          node[kDiaryBlockTypeKey] = kDiaryBlockAudio;
          node[kDiaryBlockDataKey] = <String, Object?>{
            kDiaryBlockPathKey: target.path,
            'durationMs': target.duration.inMilliseconds,
            if (name is String && name.trim().isNotEmpty) 'name': name.trim(),
          };
          changed = true;
        }
      }
    }
  }
  final children = node[kDiaryBlockChildrenKey];
  if (children is List) {
    for (final child in children) {
      if (child is Map<String, Object?> && _rewriteNode(child, promoted)) {
        changed = true;
      }
    }
  }
  return changed;
}
