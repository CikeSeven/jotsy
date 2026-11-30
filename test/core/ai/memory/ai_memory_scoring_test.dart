import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/services/ai/memory/ai_memory_fusion.dart';
import 'package:node_diary/core/services/ai/memory/ai_memory_scoring.dart';
import 'package:node_diary/core/services/ai/memory/ai_memory_types.dart';

void main() {
  group('memoryRecencyScore', () {
    final now = DateTime(2026, 11, 30, 12);

    test('non-decaying kinds stay at 1.0', () {
      final old = DateTime(2024, 1, 1);
      expect(
        memoryRecencyScore(
          kind: AiMemoryKind.preference,
          now: now,
          observedAt: old,
        ),
        1.0,
      );
      expect(
        memoryRecencyScore(
          kind: AiMemoryKind.profile,
          now: now,
          observedAt: old,
        ),
        1.0,
      );
      expect(
        memoryRecencyScore(
          kind: AiMemoryKind.period,
          now: now,
          observedAt: old,
        ),
        1.0,
      );
    });

    test('ended period decays with 180-day half life', () {
      final halfLifeAgo = now.subtract(const Duration(days: 180));
      final rec = memoryRecencyScore(
        kind: AiMemoryKind.period,
        now: now,
        observedAt: halfLifeAgo,
        validTo: halfLifeAgo,
      );
      expect(rec, closeTo(0.5, 0.01));
    });

    test('pattern decays faster than event', () {
      final ago = now.subtract(const Duration(days: 90));
      final patternRec = memoryRecencyScore(
        kind: AiMemoryKind.pattern,
        now: now,
        observedAt: ago,
      );
      final eventRec = memoryRecencyScore(
        kind: AiMemoryKind.event,
        now: now,
        observedAt: ago,
      );
      expect(patternRec, closeTo(0.5, 0.01));
      expect(eventRec, greaterThan(0.8));
    });

    test('followup peaks within 14 days of due date', () {
      final near = memoryRecencyScore(
        kind: AiMemoryKind.followup,
        now: now,
        observedAt: now.subtract(const Duration(days: 30)),
        dueDate: now.add(const Duration(days: 2)),
      );
      final far = memoryRecencyScore(
        kind: AiMemoryKind.followup,
        now: now,
        observedAt: now,
        dueDate: now.subtract(const Duration(days: 60)),
      );
      expect(near, greaterThan(0.9));
      expect(far, lessThan(0.2));
    });

    test('recent use refreshes recency', () {
      final old = now.subtract(const Duration(days: 365));
      final unused = memoryRecencyScore(
        kind: AiMemoryKind.event,
        now: now,
        observedAt: old,
      );
      final used = memoryRecencyScore(
        kind: AiMemoryKind.event,
        now: now,
        observedAt: old,
        lastUsedAt: now.subtract(const Duration(days: 1)),
      );
      expect(used, greaterThan(unused));
    });
  });

  group('RRF fusion and ranking', () {
    test('fuseRrfRankings boosts items appearing across multiple channels', () {
      final fused = fuseRrfRankings(<List<String>>[
        <String>['m1', 'm2', 'm3'],
        <String>['m2', 'm4', 'm1'],
        <String>['m2', 'm3', 'm5'],
      ]);
      expect(fused['m2'], 1.0);
      expect(fused['m1']!, greaterThan(fused['m4']!));
      expect(fused['m4']!, greaterThan(fused['m5']!));
    });

    test('rankAndTruncateMemories truncates strictly by word budget', () {
      final now = DateTime(2026, 11, 30);
      final candidates = <AiMemoryScoreCandidate>[
        AiMemoryScoreCandidate(
          id: 'a',
          kind: AiMemoryKind.preference,
          content: '回应时不要说教', // 7 words
          importance: 5,
          authority: 5,
          observedAt: now,
          relevance: 1.0,
        ),
        AiMemoryScoreCandidate(
          id: 'b',
          kind: AiMemoryKind.profile,
          content: '在杭州做产品经理', // 8 words
          importance: 4,
          authority: 4,
          observedAt: now,
          relevance: 0.9,
        ),
        AiMemoryScoreCandidate(
          id: 'c',
          kind: AiMemoryKind.note,
          content: '想在三十岁前学会潜水看珊瑚', // 13 words
          importance: 2,
          authority: 2,
          observedAt: now.subtract(const Duration(days: 100)),
          relevance: 0.4,
        ),
      ];
      final picked = rankAndTruncateMemories(
        candidates,
        now: now,
        wordBudget: 16,
      );
      expect(picked.map((e) => e.candidate.id), <String>['a', 'b']);
    });

    test('useCount reinforcement saturates at 20 uses', () {
      expect(memoryUseScore(0), 0.0);
      expect(memoryUseScore(5), greaterThan(0.5));
      expect(memoryUseScore(20), closeTo(1.0, 0.001));
      expect(memoryUseScore(100), 1.0);
    });
  });
}
