import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/services/ai/memory/ai_memory_reconcile.dart';
import 'package:node_diary/core/services/ai/memory/ai_memory_types.dart';

void main() {
  final t1 = DateTime(2026, 3, 1);
  final t2 = DateTime(2026, 9, 1);

  AiExistingMemoryRecord existing({
    String id = 'm1',
    AiMemoryKind kind = AiMemoryKind.profile,
    String content = '在 A 公司工作',
    AiMemoryOrigin origin = AiMemoryOrigin.diaryInferred,
    double? confidence = 0.7,
    DateTime? observedAt,
  }) {
    return AiExistingMemoryRecord(
      memoryId: id,
      kind: kind,
      content: content,
      origin: origin,
      authority: origin.authority,
      observedAt: observedAt ?? t1,
      confidence: confidence,
      validFrom: observedAt ?? t1,
    );
  }

  group('reconcileMemoryCandidate', () {
    test('local equivalent triggers NOOP and boosts inferred confidence', () {
      final decision = reconcileMemoryCandidate(
        candidate: AiMemoryCandidateRecord(
          kind: AiMemoryKind.profile,
          content: '在A公司工作。',
          origin: AiMemoryOrigin.diaryInferred,
          observedAt: t2,
        ),
        existing: <AiExistingMemoryRecord>[existing()],
      );
      expect(decision.action, AiMemoryReconcileAction.noop);
      expect(decision.targetMemoryId, 'm1');
      expect(decision.updatedConfidence, closeTo(0.8, 0.001));
    });

    test('refine with sufficient authority triggers UPDATE', () {
      final decision = reconcileMemoryCandidate(
        candidate: AiMemoryCandidateRecord(
          kind: AiMemoryKind.profile,
          content: '在 A 公司担任高级产品经理',
          origin: AiMemoryOrigin.userSaid,
          observedAt: t2,
          relationHint: AiMemoryRelationHint.refine,
          targetMemoryId: 'm1',
        ),
        existing: <AiExistingMemoryRecord>[existing()],
      );
      expect(decision.action, AiMemoryReconcileAction.update);
      expect(decision.targetMemoryId, 'm1');
    });

    test(
      'P1 #4: diary_inferred refine stays PENDING when autoConfirmInferred is false',
      () {
        final decision = reconcileMemoryCandidate(
          candidate: AiMemoryCandidateRecord(
            kind: AiMemoryKind.profile,
            content: '在 A 公司负责客户端架构',
            origin: AiMemoryOrigin.diaryInferred,
            observedAt: t2,
            relationHint: AiMemoryRelationHint.refine,
            targetMemoryId: 'm1',
          ),
          existing: <AiExistingMemoryRecord>[existing()],
          autoConfirmInferred: false,
        );
        expect(decision.action, AiMemoryReconcileAction.pending);
        expect(decision.initialStatus, AiMemoryStatus.pending);
        expect(decision.targetMemoryId, 'm1');
        expect(decision.reason, 'refine_requires_confirmation');
      },
    );

    test(
      'later evidence with equal or higher authority triggers SUPERSEDE',
      () {
        final decision = reconcileMemoryCandidate(
          candidate: AiMemoryCandidateRecord(
            kind: AiMemoryKind.profile,
            content: '入职 B 公司工作',
            origin: AiMemoryOrigin.diaryInferred,
            observedAt: t2,
            validFrom: t2,
            relationHint: AiMemoryRelationHint.contradicts,
            targetMemoryId: 'm1',
          ),
          existing: <AiExistingMemoryRecord>[existing()],
          autoConfirmInferred: true,
        );
        expect(decision.action, AiMemoryReconcileAction.supersede);
        expect(decision.targetMemoryId, 'm1');
        expect(decision.initialStatus, AiMemoryStatus.active);
      },
    );

    test('lower authority cannot overwrite user_written memory -> PENDING', () {
      final decision = reconcileMemoryCandidate(
        candidate: AiMemoryCandidateRecord(
          kind: AiMemoryKind.profile,
          content: '搬到了上海',
          origin: AiMemoryOrigin.diaryInferred,
          observedAt: t2,
          validFrom: t2,
          relationHint: AiMemoryRelationHint.contradicts,
          targetMemoryId: 'm1',
        ),
        existing: <AiExistingMemoryRecord>[
          existing(
            content: '住在杭州',
            origin: AiMemoryOrigin.userWritten,
            confidence: null,
          ),
        ],
      );
      expect(decision.action, AiMemoryReconcileAction.pending);
      expect(decision.initialStatus, AiMemoryStatus.pending);
      expect(decision.targetMemoryId, 'm1');
    });

    test('contradiction with unclear order falls back to PENDING', () {
      final decision = reconcileMemoryCandidate(
        candidate: AiMemoryCandidateRecord(
          kind: AiMemoryKind.profile,
          content: '在 B 公司工作',
          origin: AiMemoryOrigin.diaryInferred,
          observedAt: t1,
          validFrom: t1,
          relationHint: AiMemoryRelationHint.contradicts,
          targetMemoryId: 'm1',
        ),
        existing: <AiExistingMemoryRecord>[existing()],
      );
      expect(decision.action, AiMemoryReconcileAction.pending);
    });

    test(
      'disputed pattern drops confidence by 2*alpha and suggests archive below 0.3',
      () {
        final decision = reconcileMemoryCandidate(
          candidate: AiMemoryCandidateRecord(
            kind: AiMemoryKind.pattern,
            content: '周日心情低落被反驳',
            origin: AiMemoryOrigin.patternInferred,
            observedAt: t2,
            relationHint: AiMemoryRelationHint.contradicts,
            targetMemoryId: 'p1',
          ),
          existing: <AiExistingMemoryRecord>[
            existing(
              id: 'p1',
              kind: AiMemoryKind.pattern,
              content: '周日晚上情绪常偏低',
              origin: AiMemoryOrigin.patternInferred,
              confidence: 0.4,
            ),
          ],
        );
        expect(decision.action, AiMemoryReconcileAction.disputePattern);
        expect(decision.updatedConfidence, closeTo(0.2, 0.001));
        expect(decision.suggestArchive, isTrue);
      },
    );

    test('inferred candidate matching rejected history is skipped', () {
      final decision = reconcileMemoryCandidate(
        candidate: AiMemoryCandidateRecord(
          kind: AiMemoryKind.note,
          content: '用户喜欢喝美式咖啡',
          origin: AiMemoryOrigin.diaryInferred,
          observedAt: t2,
        ),
        existing: const <AiExistingMemoryRecord>[],
        rejectedContents: const <String>['用户喜欢喝美式咖啡。'],
      );
      expect(decision.action, AiMemoryReconcileAction.skipRejected);
    });

    test('reconcile never produces an automatic delete action', () {
      expect(
        AiMemoryReconcileAction.values.any((a) => a.name == 'delete'),
        isFalse,
      );
    });
  });

  group('origin-bound authority rules', () {
    test('only user sources can write preference', () {
      expect(
        AiMemoryOrigin.userWritten.canWriteKind(AiMemoryKind.preference),
        isTrue,
      );
      expect(
        AiMemoryOrigin.userSaid.canWriteKind(AiMemoryKind.preference),
        isTrue,
      );
      expect(
        AiMemoryOrigin.imported.canWriteKind(AiMemoryKind.preference),
        isTrue,
      );
      expect(
        AiMemoryOrigin.chatInferred.canWriteKind(AiMemoryKind.preference),
        isFalse,
      );
      expect(
        AiMemoryOrigin.diaryInferred.canWriteKind(AiMemoryKind.preference),
        isFalse,
      );
      expect(
        AiMemoryOrigin.patternInferred.canWriteKind(AiMemoryKind.preference),
        isFalse,
      );
    });

    test('D2 initial status matches decisions', () {
      expect(AiMemoryOrigin.userWritten.initialStatus(), AiMemoryStatus.active);
      expect(AiMemoryOrigin.userSaid.initialStatus(), AiMemoryStatus.active);
      expect(
        AiMemoryOrigin.chatInferred.initialStatus(),
        AiMemoryStatus.active,
      );
      expect(
        AiMemoryOrigin.diaryInferred.initialStatus(),
        AiMemoryStatus.pending,
      );
      expect(
        AiMemoryOrigin.diaryInferred.initialStatus(autoConfirmInferred: true),
        AiMemoryStatus.active,
      );
      expect(
        AiMemoryOrigin.patternInferred.initialStatus(autoConfirmInferred: true),
        AiMemoryStatus.pending,
      );
    });
  });
}
