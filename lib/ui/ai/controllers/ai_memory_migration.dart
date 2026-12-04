// 「关于我」迁移至 AI 记忆（决策 D6，幂等）。
//
// 当老版本或旧备份恢复带来非空 `AiPreferences.aboutMe` 时，将其按段落切分
// 为 ≤ 200 字的 `profile` / `user_written` / `pinned: true` 记忆条目写入
// `ai_memories`，并清空偏好里的 `aboutMe` 字段，避免双源分叉与重复注入。

import '../../../core/database/app_database.dart';
import '../../../core/services/ai/memory/ai_memory_fusion.dart';
import '../../../core/services/ai/memory/ai_memory_types.dart';
import '../../../core/services/settings_service.dart';
import '../../../utils/text_stats.dart';
import '../../../utils/text_truncate.dart';
import '../models/ai_preferences.dart';

/// 将旧版 `AiPreferences.aboutMe` 迁移进 `ai_memories`（幂等，返回新增条数）。
Future<int> migrateLegacyAboutMeToMemories({
  required AppDatabase database,
  required SettingsService settings,
  DateTime? now,
}) async {
  final prefs = AiPreferences.decode(settings.aiPrefsRaw);
  final raw = prefs.aboutMe.trim();
  if (raw.isEmpty) return 0;

  final chunks = splitLegacyAboutMe(raw);
  if (chunks.isEmpty) {
    await settings.setAiPrefsRaw(prefs.copyWith(aboutMe: '').encode());
    return 0;
  }

  final existing = await database.getAllAiMemories(includeDeleted: false);
  final existingNorms = <String>{
    for (final m in existing) normalizeMemoryText(m.content),
  };

  final time = now ?? DateTime.now();
  var added = 0;
  for (final chunk in chunks) {
    final norm = normalizeMemoryText(chunk);
    if (norm.isEmpty || existingNorms.contains(norm)) continue;
    await database.createAiMemory(
      kind: AiMemoryKind.profile.wire,
      content: chunk,
      origin: AiMemoryOrigin.userWritten.wire,
      importance: 5,
      status: AiMemoryStatus.active.wire,
      pinned: true,
      sources: <AiMemorySourceInput>[
        AiMemorySourceInput(
          sourceKind: AiMemorySourceKind.user.wire,
          sourceId: '',
          createdAt: time,
        ),
      ],
      actorKind: AiMemoryActorKind.system.wire,
      actorId: 'migrate_about_me',
      now: time,
    );
    existingNorms.add(norm);
    added += 1;
  }

  // 写库成功后清空 `aboutMe`，保留文风与其他设置不变。
  await settings.setAiPrefsRaw(prefs.copyWith(aboutMe: '').encode());
  return added;
}

/// 将多段“关于我”拆分为每条不超过 [kAiMemoryMaxContentLength] 字的句子块。
List<String> splitLegacyAboutMe(String raw) {
  final result = <String>[];
  for (final line in raw.split(RegExp(r'[\r\n]+'))) {
    final trimmed = line.trim();
    if (trimmed.isEmpty) continue;
    if (TextStats.countWords(trimmed) <= kAiMemoryMaxContentLength) {
      result.add(trimmed);
      continue;
    }
    // 超长段落按句末标点切分，仍超长时硬截断至上限。
    final sentences = trimmed
        .split(RegExp(r'(?<=[。！？.!?;；])\s*'))
        .where((s) => s.trim().isNotEmpty);
    final buffer = StringBuffer();
    for (final sentence in sentences) {
      final candidate = buffer.isEmpty
          ? sentence
          : '${buffer.toString()} $sentence';
      if (TextStats.countWords(candidate) <= kAiMemoryMaxContentLength) {
        if (buffer.isNotEmpty) buffer.write(' ');
        buffer.write(sentence);
      } else {
        if (buffer.isNotEmpty) {
          result.add(buffer.toString().trim());
          buffer.clear();
        }
        if (TextStats.countWords(sentence) <= kAiMemoryMaxContentLength) {
          buffer.write(sentence);
        } else {
          result.addAll(
            _splitOverlongSentence(sentence, kAiMemoryMaxContentLength),
          );
        }
      }
    }
    if (buffer.isNotEmpty) {
      result.add(buffer.toString().trim());
    }
  }
  return result;
}

/// 将不含句末标点的超长句子循环切分为若干不超过 [maxWords] 字的连续片段，
/// 完整保留尾部内容不丢字。
List<String> _splitOverlongSentence(String text, int maxWords) {
  final pieces = <String>[];
  var remaining = text.trim();
  while (remaining.isNotEmpty) {
    if (TextStats.countWords(remaining) <= maxWords) {
      pieces.add(remaining);
      break;
    }
    var low = 1;
    var high = remaining.length;
    while (low < high) {
      final mid = (low + high + 1) >> 1;
      final sub = truncateCodeUnits(remaining, mid);
      if (TextStats.countWords(sub) <= maxWords) {
        low = mid;
      } else {
        high = mid - 1;
      }
    }
    // 避免切在 UTF-16 代理对或复合 Emoji 中间；若首字素已超过上限，跳过首个完整码点防止死循环。
    var cut = safeCodeUnitEnd(remaining, low);
    if (cut <= 0) {
      final first = remaining.codeUnitAt(0);
      cut =
          first >= 0xD800 &&
              first <= 0xDBFF &&
              remaining.length >= 2 &&
              remaining.codeUnitAt(1) >= 0xDC00 &&
              remaining.codeUnitAt(1) <= 0xDFFF
          ? 2
          : 1;
    }
    final head = remaining.substring(0, cut).trim();
    if (head.isNotEmpty) pieces.add(head);
    remaining = remaining.substring(cut).trim();
  }
  return pieces;
}
