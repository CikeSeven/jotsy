// 记忆写入裁决纯函数（Mem0 四动作 + Graphiti 双时间轴失效 + 权威约束）。
//
// 规则（§6.3）：
// - 永不自动 DELETE：删除只来自用户或来源级联；
// - 低权威永远不能覆盖高权威：冲突时新条目进 pending 等用户裁决；
// - 用户曾拒绝过的相似候选直接忽略（负样本去重）；
// - 推断类规律被反驳时置信度非对称下降（-2α，α = 0.1），低于 0.3 建议归档。

import 'package:meta/meta.dart';

import 'ai_memory_fusion.dart';
import 'ai_memory_types.dart';

/// 裁决动作（注意：刻意不设自动 delete）。
enum AiMemoryReconcileAction {
  /// 写入全新条目。
  add,

  /// 内容等价：不新建，只给旧条目补来源、刷新 observedAt、提升推断置信度。
  noop,

  /// 细化旧条目：更新旧条目 content 并记变更日志。
  update,

  /// 事实变化取代旧条目：旧条目写 validTo、置 superseded、指向新条目。
  supersede,

  /// 冲突但权威不足或时间不明，或拿不准：新条目进待确认并标明冲突目标。
  pending,

  /// 规律（pattern）被新证据反驳：降低置信度，过低时建议归档。
  disputePattern,

  /// 命中用户曾拒绝的负样本或无意义的重复，直接跳过。
  skipRejected,
}

/// 来自模型或本地比对的关系提示。
enum AiMemoryRelationHint {
  unknown,
  same,
  refine,
  contradicts,
  supersede,
  keepBoth,
  unsure,
}

/// 已存在的一条记忆摘要（供裁决函数比对）。
@immutable
class AiExistingMemoryRecord {
  const AiExistingMemoryRecord({
    required this.memoryId,
    required this.kind,
    required this.content,
    required this.origin,
    required this.authority,
    required this.observedAt,
    this.entityId,
    this.confidence,
    this.validFrom,
    this.validTo,
    this.status = AiMemoryStatus.active,
  });

  final String memoryId;
  final AiMemoryKind kind;
  final String content;
  final AiMemoryOrigin origin;
  final int authority;
  final DateTime observedAt;
  final String? entityId;
  final double? confidence;
  final DateTime? validFrom;
  final DateTime? validTo;
  final AiMemoryStatus status;
}

/// 待裁决的一条新候选记忆。
@immutable
class AiMemoryCandidateRecord {
  const AiMemoryCandidateRecord({
    required this.kind,
    required this.content,
    required this.origin,
    required this.observedAt,
    this.entityId,
    this.confidence,
    this.validFrom,
    this.relationHint = AiMemoryRelationHint.unknown,
    this.targetMemoryId,
  });

  final AiMemoryKind kind;
  final String content;
  final AiMemoryOrigin origin;
  final DateTime observedAt;
  final String? entityId;
  final double? confidence;
  final DateTime? validFrom;
  final AiMemoryRelationHint relationHint;
  final String? targetMemoryId;

  int get authority => origin.authority;
}

/// 裁决产出。
@immutable
class AiMemoryReconcileDecision {
  const AiMemoryReconcileDecision({
    required this.action,
    this.targetMemoryId,
    this.initialStatus,
    this.updatedConfidence,
    this.suggestArchive = false,
    this.reason,
  });

  final AiMemoryReconcileAction action;

  /// 命中的已有条目 id（noop / update / supersede / pending / disputePattern）。
  final String? targetMemoryId;

  /// 当动作会写入新条目（add / supersede / pending）时的初始状态。
  final AiMemoryStatus? initialStatus;

  /// noop（+α）或 disputePattern（-2α）后的新置信度。
  final double? updatedConfidence;

  /// pattern 置信度跌破 0.3 时建议归档。
  final bool suggestArchive;

  final String? reason;
}

/// 置信度单次更新步长（支持 +α，反驳 -2α）。
const double kAiMemoryConfidenceAlpha = 0.1;

/// 规律置信度低于此阈值时建议归档。
const double kAiMemoryPatternArchiveThreshold = 0.3;

/// 对单条候选与相近旧条目执行裁决（纯函数）。
AiMemoryReconcileDecision reconcileMemoryCandidate({
  required AiMemoryCandidateRecord candidate,
  required List<AiExistingMemoryRecord> existing,
  List<String> rejectedContents = const <String>[],
  bool autoConfirmInferred = false,
}) {
  // 1. 负样本去重：用户此前拒绝过的同类推断不再重复提出（用户主动手写/亲口说除外）。
  if (candidate.origin.isInferred && rejectedContents.isNotEmpty) {
    for (final rejected in rejectedContents) {
      if (memoryTextSimilarity(candidate.content, rejected) >= 0.82) {
        return const AiMemoryReconcileDecision(
          action: AiMemoryReconcileAction.skipRejected,
          reason: 'matches_rejected_sample',
        );
      }
    }
  }

  // 2. 找出指定目标或本地最相近的已有活跃条目。
  AiExistingMemoryRecord? target;
  if (candidate.targetMemoryId != null) {
    for (final item in existing) {
      if (item.memoryId == candidate.targetMemoryId) {
        target = item;
        break;
      }
    }
  }

  // 3. 本地等价判定（规范化后完全相同或极高相似度），能本地判定的不走冲突。
  AiExistingMemoryRecord? equivalent;
  var bestSim = 0.0;
  for (final item in existing) {
    if (item.status != AiMemoryStatus.active &&
        item.status != AiMemoryStatus.pending) {
      continue;
    }
    if (item.kind != candidate.kind &&
        !(item.entityId != null && item.entityId == candidate.entityId)) {
      continue;
    }
    final sim = memoryTextSimilarity(candidate.content, item.content);
    if (sim > bestSim) {
      bestSim = sim;
      if (sim >= 0.88) equivalent = item;
    }
  }

  if (equivalent != null &&
      (candidate.relationHint == AiMemoryRelationHint.unknown ||
          candidate.relationHint == AiMemoryRelationHint.same)) {
    return AiMemoryReconcileDecision(
      action: AiMemoryReconcileAction.noop,
      targetMemoryId: equivalent.memoryId,
      updatedConfidence: _boostConfidence(equivalent.confidence),
      reason: 'local_equivalent',
    );
  }

  // 4. 按关系提示处理。
  if (target != null) {
    switch (candidate.relationHint) {
      case AiMemoryRelationHint.same:
        return AiMemoryReconcileDecision(
          action: AiMemoryReconcileAction.noop,
          targetMemoryId: target.memoryId,
          updatedConfidence: _boostConfidence(target.confidence),
          reason: 'semantic_same',
        );

      case AiMemoryRelationHint.refine:
        if (candidate.authority >= target.authority) {
          final status = candidate.origin.initialStatus(
            autoConfirmInferred: autoConfirmInferred,
          );
          if (status == AiMemoryStatus.pending) {
            return AiMemoryReconcileDecision(
              action: AiMemoryReconcileAction.pending,
              targetMemoryId: target.memoryId,
              initialStatus: AiMemoryStatus.pending,
              reason: 'refine_requires_confirmation',
            );
          }
          return AiMemoryReconcileDecision(
            action: AiMemoryReconcileAction.update,
            targetMemoryId: target.memoryId,
            initialStatus: status,
            reason: 'refines_existing',
          );
        }
        return AiMemoryReconcileDecision(
          action: AiMemoryReconcileAction.pending,
          targetMemoryId: target.memoryId,
          initialStatus: AiMemoryStatus.pending,
          reason: 'refine_insufficient_authority',
        );

      case AiMemoryRelationHint.contradicts:
      case AiMemoryRelationHint.supersede:
        if (target.kind == AiMemoryKind.pattern) {
          final current = target.confidence ?? 0.6;
          final next = (current - 2 * kAiMemoryConfidenceAlpha).clamp(0.0, 1.0);
          return AiMemoryReconcileDecision(
            action: AiMemoryReconcileAction.disputePattern,
            targetMemoryId: target.memoryId,
            updatedConfidence: next,
            suggestArchive: next < kAiMemoryPatternArchiveThreshold,
            reason: 'pattern_disputed',
          );
        }
        final hasLaterEvidence = _isStrictlyLater(candidate, target);
        if (hasLaterEvidence && candidate.authority >= target.authority) {
          return AiMemoryReconcileDecision(
            action: AiMemoryReconcileAction.supersede,
            targetMemoryId: target.memoryId,
            initialStatus: candidate.origin.initialStatus(
              autoConfirmInferred: autoConfirmInferred,
            ),
            reason: 'superseded_by_newer_evidence',
          );
        }
        return AiMemoryReconcileDecision(
          action: AiMemoryReconcileAction.pending,
          targetMemoryId: target.memoryId,
          initialStatus: AiMemoryStatus.pending,
          reason: candidate.authority < target.authority
              ? 'conflict_insufficient_authority'
              : 'conflict_unclear_order',
        );

      case AiMemoryRelationHint.unsure:
        return AiMemoryReconcileDecision(
          action: AiMemoryReconcileAction.pending,
          targetMemoryId: target.memoryId,
          initialStatus: AiMemoryStatus.pending,
          reason: 'model_unsure',
        );

      case AiMemoryRelationHint.keepBoth:
      case AiMemoryRelationHint.unknown:
        break;
    }
  }

  // 5. 全新条目：按 origin 与决策 D2 确定初始状态。
  return AiMemoryReconcileDecision(
    action: AiMemoryReconcileAction.add,
    initialStatus: candidate.origin.initialStatus(
      autoConfirmInferred: autoConfirmInferred,
    ),
    reason: 'new_memory',
  );
}

double? _boostConfidence(double? current) {
  if (current == null) return null;
  return (current + kAiMemoryConfidenceAlpha).clamp(0.0, 1.0);
}

bool _isStrictlyLater(
  AiMemoryCandidateRecord candidate,
  AiExistingMemoryRecord target,
) {
  final cTime = candidate.validFrom ?? candidate.observedAt;
  final tTime = target.validFrom ?? target.observedAt;
  return cTime.isAfter(tTime);
}
