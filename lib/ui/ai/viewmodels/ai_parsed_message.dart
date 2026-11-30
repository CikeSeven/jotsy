// AI 消息的解析结果缓存（用于超长对话列表零卡顿滚动）。
//
// 输入：落库的 [AiMessageRow] 与 [showReasoning] 开关。
// 输出：一次性解码好的 [AiParsedMessage]，包含 meta、引用列表与按编号映射、
//       工具步骤、图片列表、错误、分段列表以及每段正文预解析好的 Markdown 块。
// 副作用：按 LRU 淘汰最久未用的条目（上限 [AiParsedMessageCache.maxEntries]），
//         防止数千条超长对话无限占内存。
//
// 为什么在列表项之外缓存：Sliver 滚动回收再进入视口时，`build` 会重新执行；
// 若在 `build` 里反复做 JSON 解码、正则拆引用、Markdown 解析与 `File.existsSync`，
// 长回复进出视口就会掉帧。按消息内容指纹缓存后，重入视口是 O(1) 哈希命中。

import 'dart:collection';
import 'dart:convert';

import 'package:meta/meta.dart';

import '../../../core/database/app_database.dart';
import '../../settings/models/release_notes_document.dart';
import '../controllers/ai_chat_controller.dart';
import '../models/ai_agent_steps.dart';
import '../models/ai_memory.dart';
import '../viewmodels/ai_answer_segments.dart';
import '../viewmodels/ai_citations.dart';
import '../viewmodels/ai_task_prompts.dart';

/// 回答 meta 里界面展示所需的字段。
@immutable
class AiAnswerMeta {
  const AiAnswerMeta({
    this.input,
    this.output,
    this.cached,
    this.contextEntries,
    this.usedMemoryCount,
    this.memoryRefs = const <AiMemoryRef>[],
    this.agentEnd,
    this.thinkingMs,
  });

  factory AiAnswerMeta.decode(String raw) {
    if (raw.isEmpty || raw == '{}') return const AiAnswerMeta();
    try {
      final json = jsonDecode(raw);
      if (json is Map) {
        int? number(String key) => json[key] is int ? json[key] as int : null;
        final cited = AiMemoryRef.decodeList(json['citedMemoryRefs']);
        final fallback = cited.isNotEmpty
            ? cited
            : AiMemoryRef.decodeList(json['memoryRefs']);
        return AiAnswerMeta(
          input: number('inputTokens'),
          output: number('outputTokens'),
          cached: number('cachedTokens'),
          contextEntries: number('contextEntries'),
          usedMemoryCount: number('usedMemoryCount'),
          memoryRefs: fallback,
          agentEnd: json['agentEnd'] is String
              ? json['agentEnd'] as String
              : null,
          thinkingMs: number('thinkingMs'),
        );
      }
    } on FormatException {
      // 损坏的 meta 忽略，不影响正文展示。
    }
    return const AiAnswerMeta();
  }

  final int? input;
  final int? output;

  /// 输入里命中提示缓存的部分（服务商不报或没命中时为 null）。
  final int? cached;

  /// 这一轮放进上下文的篇数；“继续聊聊”带进来的回应等没有检索过的为 null。
  final int? contextEntries;

  /// 这一轮触及或引用的记忆条数。
  final int? usedMemoryCount;

  /// 回答里引用到的记忆编号快照（`[Mn]`，点击胶囊打开详情）。
  final List<AiMemoryRef> memoryRefs;

  /// 智能体没有正常作答的原因（步数用完 / 响应被截断）。
  final String? agentEnd;

  /// 最后一段的思考时长（毫秒）。
  final int? thinkingMs;
}

/// 一条消息预解析后的全部视图数据。
@immutable
class AiParsedMessage {
  const AiParsedMessage({
    required this.row,
    required this.showReasoning,
    required this.meta,
    required this.citations,
    required this.citationByRef,
    this.memoryRefs = const <AiMemoryRef>[],
    this.memoryRefByRef = const <String, AiMemoryRef>{},
    required this.steps,
    required this.segments,
    required this.markdownBlocksBySegment,
    required this.liveImages,
    required this.removedImages,
    required this.error,
  });

  final AiMessageRow row;
  final bool showReasoning;
  final AiAnswerMeta meta;
  final List<AiCitation> citations;
  final Map<String, AiCitation> citationByRef;
  final List<AiMemoryRef> memoryRefs;
  final Map<String, AiMemoryRef> memoryRefByRef;
  final List<AiAgentStepRecord> steps;
  final List<AiAnswerSegment> segments;

  /// 与 [segments] 等长；只有 [AiTextSegment] 对应位置非空，存预解析好的
  /// Markdown 块列表，避免滚动重入视口时重复运行解析器。
  final List<List<ReleaseNoteBlock>?> markdownBlocksBySegment;

  final List<String> liveImages;
  final int removedImages;
  final Object? error;

  bool get hasText => row.content.trim().isNotEmpty;

  bool matches(AiMessageRow other, bool showReasoning) =>
      this.showReasoning == showReasoning &&
      row.messageId == other.messageId &&
      row.role == other.role &&
      row.content == other.content &&
      row.reasoning == other.reasoning &&
      row.citations == other.citations &&
      row.meta == other.meta &&
      row.status == other.status &&
      row.steps == other.steps &&
      row.images == other.images;
}

/// 有界 LRU 解析缓存（按消息 id 索引，内容未变时 O(1) 命中）。
class AiParsedMessageCache {
  AiParsedMessageCache({this.maxEntries = 400});

  final int maxEntries;
  final LinkedHashMap<String, AiParsedMessage> _entries =
      LinkedHashMap<String, AiParsedMessage>();

  /// 测试与性能度量用：累计解析次数与命中次数。
  int parseCount = 0;
  int hitCount = 0;

  int get length => _entries.length;

  /// 取得 [row] 在 [showReasoning] 下的预解析数据；未命中时解析并入缓存。
  AiParsedMessage resolve(AiMessageRow row, {required bool showReasoning}) {
    final existing = _entries.remove(row.messageId);
    if (existing != null && existing.matches(row, showReasoning)) {
      _entries[row.messageId] = existing;
      hitCount++;
      return existing;
    }
    parseCount++;
    final parsed = _parse(row, showReasoning: showReasoning);
    _entries[row.messageId] = parsed;
    if (_entries.length > maxEntries) {
      _entries.remove(_entries.keys.first);
    }
    return parsed;
  }

  /// 切对话或重置时释放旧对话的解析缓存。
  void clear() {
    _entries.clear();
  }

  static AiParsedMessage _parse(
    AiMessageRow row, {
    required bool showReasoning,
  }) {
    if (row.role == AiMessageRole.user) {
      final allImages = decodeAiMessageImages(row.images);
      final live = allImages.isEmpty
          ? const <String>[]
          : liveAiMessageImages(allImages);
      return AiParsedMessage(
        row: row,
        showReasoning: showReasoning,
        meta: const AiAnswerMeta(),
        citations: const <AiCitation>[],
        citationByRef: const <String, AiCitation>{},
        steps: const <AiAgentStepRecord>[],
        segments: const <AiAnswerSegment>[],
        markdownBlocksBySegment: const <List<ReleaseNoteBlock>?>[],
        liveImages: live,
        removedImages: allImages.length - live.length,
        error: null,
      );
    }

    final meta = AiAnswerMeta.decode(row.meta);
    final citations = AiCitation.decodeList(row.citations);
    final citationByRef = citations.isEmpty
        ? const <String, AiCitation>{}
        : <String, AiCitation>{for (final c in citations) c.ref: c};
    final steps = AiAgentStepRecord.decodeList(row.steps);
    final segments = buildAiAnswerSegments(
      steps: steps,
      reasoning: row.reasoning,
      text: row.content,
      showReasoning: showReasoning,
      thinkingMs: meta.thinkingMs ?? 0,
    );
    final blocksBySegment = List<List<ReleaseNoteBlock>?>.generate(
      segments.length,
      (int i) {
        final segment = segments[i];
        if (segment is! AiTextSegment) return null;
        final normalized = aiNormalizeCitations(segment.text);
        return parseReleaseNotes(normalized);
      },
      growable: false,
    );
    final error = aiMessageError(row);
    final memoryRefs = meta.memoryRefs;
    final memoryRefByRef = memoryRefs.isEmpty
        ? const <String, AiMemoryRef>{}
        : <String, AiMemoryRef>{for (final m in memoryRefs) m.ref: m};
    return AiParsedMessage(
      row: row,
      showReasoning: showReasoning,
      meta: meta,
      citations: citations,
      citationByRef: citationByRef,
      memoryRefs: memoryRefs,
      memoryRefByRef: memoryRefByRef,
      steps: steps,
      segments: segments,
      markdownBlocksBySegment: blocksBySegment,
      liveImages: const <String>[],
      removedImages: 0,
      error: error,
    );
  }
}
