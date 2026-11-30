import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/services/ai/memory/ai_memory_patterns.dart';

void main() {
  test('detectMemoryPatternSignals requires at least 20 mood samples', () {
    final samples = <AiMemoryDiaryStatSample>[
      for (var i = 0; i < 19; i++)
        AiMemoryDiaryStatSample(
          diaryId: 'd$i',
          createdAt: DateTime(2026, 1, 4 + i * 7, 21), // Sundays
          wordCount: 100,
          mood: '😔',
        ),
    ];
    expect(detectMemoryPatternSignals(samples), isEmpty);
  });

  test(
    'detectMemoryPatternSignals discovers significant weekday pattern with neutral wording',
    () {
      final samples = <AiMemoryDiaryStatSample>[];
      // 24 non-Sunday happy entries + 8 Sunday sad entries -> strong Sunday signal.
      for (var i = 0; i < 24; i++) {
        samples.add(
          AiMemoryDiaryStatSample(
            diaryId: 'w$i',
            createdAt: DateTime(2026, 1, 5 + i, 14), // Mon..Sat mix
            wordCount: 120,
            mood: i % 6 == 0 ? '😔' : '😊',
            tags: i < 8 ? const <String>['运动'] : const <String>[],
          ),
        );
      }
      for (var i = 0; i < 8; i++) {
        samples.add(
          AiMemoryDiaryStatSample(
            diaryId: 's$i',
            createdAt: DateTime(2026, 1, 4 + i * 7, 21), // Sundays
            wordCount: 90,
            mood: '😔',
          ),
        );
      }

      final signals = detectMemoryPatternSignals(samples);
      expect(signals, isNotEmpty);
      final sundaySignal = signals.firstWhere(
        (s) => s.dimension == 'weekday' && s.bucket == '周日',
      );
      expect(sundaySignal.mood, '😔');
      expect(sundaySignal.bucketTotal, greaterThanOrEqualTo(8));
      final text = sundaySignal.describeNeutral();
      expect(containsDiagnosticWording(text), isFalse);
    },
  );

  test('containsDiagnosticWording catches clinical labels', () {
    expect(containsDiagnosticWording('你有周日焦虑症'), isTrue);
    expect(containsDiagnosticWording('周日晚上写的日记心情偏低比例更高'), isFalse);
  });
}
