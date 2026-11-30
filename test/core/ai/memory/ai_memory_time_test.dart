import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/services/ai/memory/ai_memory_time.dart';

void main() {
  final anchor = DateTime(2025, 3, 2); // Sunday

  group('parseAiMemoryDate', () {
    test('parses day, month, and year granularities', () {
      final day = parseAiMemoryDate('2025-03-01', anchor: anchor);
      expect(day?.format(), '2025-03-01');
      expect(day?.granularity, AiMemoryDateGranularity.day);

      final month = parseAiMemoryDate('2025-03', anchor: anchor);
      expect(month?.format(), '2025-03');
      expect(month?.granularity, AiMemoryDateGranularity.month);

      final year = parseAiMemoryDate('2024', anchor: anchor);
      expect(year?.format(), '2024');
      expect(year?.granularity, AiMemoryDateGranularity.year);
    });

    test('rejects invalid calendar dates and out-of-range dates', () {
      expect(parseAiMemoryDate('2025-02-30', anchor: anchor), isNull);
      expect(parseAiMemoryDate('1899-12-31', anchor: anchor), isNull);
      expect(parseAiMemoryDate('2028-01-01', anchor: anchor), isNull);
      expect(
        parseAiMemoryDate(
          '2028-01-01',
          anchor: anchor,
          allowFuture: true,
        )?.format(),
        '2028-01-01',
      );
    });
  });

  group('resolveRelativeTimeFromText', () {
    test('resolves Chinese relative words against diary date anchor', () {
      expect(
        resolveRelativeTimeFromText('昨天和小林吵架了', anchor)?.format(),
        '2025-03-01',
      );
      expect(
        resolveRelativeTimeFromText('明天考试加油', anchor)?.format(),
        '2025-03-03',
      );
      expect(
        resolveRelativeTimeFromText('上个月换了工作', anchor)?.format(),
        '2025-02',
      );
      expect(resolveRelativeTimeFromText('去年去了日本', anchor)?.format(), '2024');
      expect(
        resolveRelativeTimeFromText('上周三去体检', anchor)?.format(),
        '2025-02-19',
      );
    });

    test(
      'downgrades confidence when model disagrees with clear relative time',
      () {
        final res = reconcileMemoryDate(
          modelDate: '2025-03-02',
          sourceText: '昨天和小林吵架',
          anchor: anchor,
        );
        expect(res.resolved?.format(), '2025-03-01');
        expect(res.downgradedConfidence, isTrue);
      },
    );
  });
}
