// AI 记忆的本地化文案、图标与时间格式换算（纯函数，无副作用）。

import 'dart:convert';

import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../core/database/app_database.dart';
import '../../../core/services/ai/memory/ai_memory_types.dart';
import '../../../l10n/app_localizations.dart';

/// 记忆分类的显示名称。
String aiMemoryKindLabel(AppLocalizations l10n, String kind) => switch (kind) {
  'preference' => l10n.aiMemoryGroupPreference,
  'profile' => l10n.aiMemoryGroupProfile,
  'person' => l10n.aiMemoryEntityKindPerson,
  'place' => l10n.aiMemoryEntityKindPlace,
  'pet' => l10n.aiMemoryEntityKindPet,
  'org' => l10n.aiMemoryEntityKindOrg,
  'period' || 'event' => l10n.aiMemoryGroupTimeline,
  'followup' => l10n.aiMemoryGroupFollowup,
  'pattern' => l10n.aiMemoryGroupPattern,
  _ => l10n.aiMemoryGroupNote,
};

/// 实体分类的显示名称。
String aiMemoryEntityKindLabel(AppLocalizations l10n, String kind) =>
    switch (kind) {
      'person' => l10n.aiMemoryEntityKindPerson,
      'place' => l10n.aiMemoryEntityKindPlace,
      'pet' => l10n.aiMemoryEntityKindPet,
      'org' => l10n.aiMemoryEntityKindOrg,
      _ => l10n.aiMemoryEntityKindPerson,
    };

/// 实体分类的图标。
FaIconData aiMemoryEntityKindIcon(String kind) => switch (kind) {
  'person' => FontAwesomeIcons.user,
  'place' => FontAwesomeIcons.locationDot,
  'pet' => FontAwesomeIcons.paw,
  'org' => FontAwesomeIcons.building,
  _ => FontAwesomeIcons.user,
};

/// 记忆来源（`origin`）的简短标签。
String aiMemoryOriginLabel(AppLocalizations l10n, String origin) =>
    switch (origin) {
      'user_written' => l10n.aiMemorySourceUserWritten,
      'user_said' => l10n.aiMemorySourceUserSaid,
      'diary_inferred' => l10n.aiMemorySourceDiary,
      'chat_inferred' => l10n.aiMemorySourceChatInferred,
      'pattern_inferred' => l10n.aiMemorySourcePattern,
      'imported' => l10n.aiMemorySourceImported,
      _ => l10n.aiMemorySourceDiary,
    };

/// 定性把握度（不展示原始数字，§10.2）。
String? aiMemoryConfidenceLabel(AppLocalizations l10n, AiMemoryRow row) {
  final c = row.confidence;
  if (c == null) return null;
  return c >= 0.8 ? l10n.aiMemoryConfidenceHigh : l10n.aiMemoryConfidenceLow;
}

/// 记忆有效时间 / 待跟进日期的可读描述。
String? aiMemoryTimeLabel(AppLocalizations l10n, AiMemoryRow row) {
  final attrs = decodeAiMemoryRowAttrs(row.attrs);
  if (row.kind == AiMemoryKind.followup.wire && attrs.due != null) {
    return attrs.due;
  }
  String fmt(DateTime dt) =>
      '${dt.year.toString().padLeft(4, '0')}-'
      '${dt.month.toString().padLeft(2, '0')}-'
      '${dt.day.toString().padLeft(2, '0')}';

  if (row.validFrom != null && row.validTo != null) {
    return '${fmt(row.validFrom!)} ~ ${fmt(row.validTo!)}';
  }
  if (row.validFrom != null) {
    if (row.kind == AiMemoryKind.period.wire) {
      return '${fmt(row.validFrom!)} · ${l10n.aiMemoryOngoing}';
    }
    return '${fmt(row.validFrom!)} ~';
  }
  if (row.validTo != null) {
    return '~ ${fmt(row.validTo!)}';
  }
  return null;
}

/// 解码 `ai_memories.attrs` JSON 列（容错）。
AiMemoryAttrs decodeAiMemoryRowAttrs(String raw) {
  if (raw.isEmpty || raw == '{}') return AiMemoryAttrs.empty;
  try {
    return AiMemoryAttrs.fromJson(jsonDecode(raw));
  } on FormatException {
    return AiMemoryAttrs.empty;
  }
}

/// 修改日志操作类型的本地化名称。
String aiMemoryLogOpLabel(AppLocalizations l10n, String op) => switch (op) {
  'add' || 'create' => l10n.aiMemoryLogOpCreate,
  'update' || 'edit' => l10n.aiMemoryLogOpEdit,
  'confirm' => l10n.aiMemoryLogOpConfirm,
  'reject' => l10n.aiMemoryLogOpReject,
  'suspend' => l10n.aiMemoryLogOpSuspend,
  'resume' => l10n.aiMemoryLogOpResume,
  'supersede' => l10n.aiMemoryLogOpSupersede,
  'archive' => l10n.aiMemoryLogOpArchive,
  'delete' => l10n.aiMemoryLogOpDelete,
  'restore' => l10n.aiMemoryLogOpRestore,
  'merge' => l10n.aiMemoryLogOpMerge,
  'purge' => l10n.aiMemoryLogOpPurge,
  _ => op,
};

/// 格式化单日为 YYYY-MM-DD。
String formatAiMemoryDate(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-'
    '${date.month.toString().padLeft(2, '0')}-'
    '${date.day.toString().padLeft(2, '0')}';
