// 对话中记忆编号簿 `[Mn]`（与 `AiCitationBook` 同一口径，§7.6）。
//
// 职责：
// - 整段对话里同一条记忆不论来自常驻快照还是 `recall_memories` 工具，始终分配
//   同一个编号（`M1`、`M2`…）；
// - 以历史各轮 `meta.memoryRefs` 起头续编，确保回放历史里的 `[Mn]` 永不串号；
// - 工具参数里接受 `M3` / `[M3]` / `m3` 并映射回真实 `memoryId`，禁止让模型编造
//   UUID，也满足“禁止向用户显示 UUID”。

import 'dart:convert';

import '../../../core/database/app_database.dart';
import '../models/ai_memory.dart';

class AiMemoryRefBook {
  AiMemoryRefBook([Iterable<AiMemoryRef> earlier = const <AiMemoryRef>[]]) {
    var maxNum = 0;
    for (final item in earlier) {
      _byMemory[item.memoryId] = item;
      _byRef[item.ref.toUpperCase()] = item.memoryId;
      final num = _parseRefNumber(item.ref);
      if (num > maxNum) maxNum = num;
    }
    _next = maxNum + 1;
    _earlier = _byMemory.length;
  }

  final Map<String, AiMemoryRef> _byMemory = <String, AiMemoryRef>{};
  final Map<String, String> _byRef = <String, String>{};
  final Set<String> _touched = <String>{};
  late int _next;
  late final int _earlier;

  /// 为一条记忆获取或分配连续编号（如 `M1`）。
  String refFor({
    required String memoryId,
    required String kind,
    required String content,
    required String origin,
    String? entityId,
  }) {
    _touched.add(memoryId);
    final existing = _byMemory[memoryId];
    if (existing != null) return existing.ref;
    final ref = 'M${_next++}';
    final entry = AiMemoryRef(
      ref: ref,
      memoryId: memoryId,
      kind: kind,
      content: content,
      origin: origin,
      entityId: entityId,
    );
    _byMemory[memoryId] = entry;
    _byRef[ref] = memoryId;
    return ref;
  }

  String refForRow(AiMemoryRow row) => refFor(
    memoryId: row.memoryId,
    kind: row.kind,
    content: row.content,
    origin: row.origin,
    entityId: row.entityId,
  );

  /// 将模型传入的 `M3`、`[M3]`、`m3` 或实体/记忆 id 解析为真实 `memoryId`。
  String? memoryIdOf(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    final stripped = trimmed.startsWith('[') && trimmed.endsWith(']')
        ? trimmed.substring(1, trimmed.length - 1).trim()
        : trimmed;
    final byRef = _byRef[stripped.toUpperCase()];
    if (byRef != null) return byRef;
    if (_byMemory.containsKey(stripped)) return stripped;
    return null;
  }

  AiMemoryRef? entryByRef(String ref) {
    final id = memoryIdOf(ref);
    return id == null ? null : _byMemory[id];
  }

  AiMemoryRef? entryById(String memoryId) => _byMemory[memoryId];

  /// 整段对话全部已分配编号。
  List<AiMemoryRef> get all => _byMemory.values.toList(growable: false);

  /// 仅本轮新分配的编号（写入 `meta.memoryRefs` 供下一轮续编）。
  List<AiMemoryRef> get fresh =>
      _byMemory.values.skip(_earlier).toList(growable: false);

  /// 本轮触及到的记忆条数。
  int get touchedCount => _touched.length;

  static int _parseRefNumber(String ref) {
    final match = RegExp(r'^[Mm](\d+)$').firstMatch(ref.trim());
    return match == null ? 0 : (int.tryParse(match.group(1)!) ?? 0);
  }
}

/// 从历史对话消息列表收集所有此前分配过的 `[Mn]` 编号（跨轮续编）。
List<AiMemoryRef> aiAgentMemoryRefsOf(List<AiMessageRow> messages) {
  final refs = <AiMemoryRef>[];
  final seen = <String>{};
  for (final msg in messages) {
    if (msg.meta.isEmpty || msg.meta == '{}') continue;
    try {
      final decoded = jsonDecode(msg.meta);
      if (decoded is! Map) continue;
      for (final item in AiMemoryRef.decodeList(decoded['memoryRefs'])) {
        if (seen.add(item.memoryId)) refs.add(item);
      }
    } on FormatException {
      continue;
    }
  }
  return refs;
}
