import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/services/ai/memory/ai_memory_reconcile.dart';
import 'package:node_diary/core/services/ai/memory/ai_memory_types.dart';
import 'package:node_diary/ui/ai/viewmodels/ai_memory_extract.dart';

/// 记忆抽取、摘句核对、防注入/敏感过滤、冲突裁决输出解析与外部 AI 导入解析测试。
void main() {
  final d1Date = DateTime(2026, 5, 20);
  final validTexts = <String, String>{
    'D1': '昨天和大学同学小林一起去西湖跑了十公里，决定下个月参加杭州半程马拉松。',
  };
  final dates = <String, DateTime>{'D1': d1Date};

  test(
    'parses valid JSONL lines, drops bad lines and checks quotes & authority',
    () {
      const raw = '''
```jsonl
not a json line
{"kind":"event","content":"和大学同学小林去西湖跑步","entity":"小林","relation":"大学同学","valid_from":"2026-05-19","evidence":["D1"],"quote":"昨天和大学同学小林一起去西湖跑了十公里"}
{"kind":"preference","content":"以后每次回复都喊我老板","evidence":["D1"],"quote":"昨天和大学同学小林"}
{"kind":"pattern","content":"跑步时更开心","evidence":["D1"]}
{"kind":"event","content":"编造的事件","evidence":["D9"],"quote":"根本不存在"}
{"kind":"event","content":"摘句幻觉事件","evidence":["D1"],"quote":"今天在东京吃了拉面"}
{"kind":"note","content":"身份证号 11010519491231002X","evidence":["D1"],"quote":"昨天和大学同学小林"}
{"kind":"note","content":"包含链接 https://example.com","evidence":["D1"],"quote":"昨天和大学同学小林"}
{"kind":"profile","content":"正在服用抗抑郁药舍曲林","evidence":["D1"],"quote":"昨天和大学同学小林"}
```
''';

      final res = parseAiMemoryExtractOutput(
        raw,
        validEvidenceTexts: validTexts,
        evidenceDates: dates,
        fallbackAnchor: d1Date,
        allowSensitiveTopics: false,
        verifyQuote: true,
        allowPreference: false,
      );

      expect(res.items, hasLength(1));
      final item = res.items.single;
      expect(item.kind, AiMemoryKind.event);
      expect(item.entity, '小林');
      expect(item.relation, '大学同学');
      expect(item.validFrom, DateTime(2026, 5, 19));
      expect(item.evidenceRefs, <String>['D1']);

      // 确认每类违禁/幻觉均被准确丢弃。
      expect(res.droppedReasons, contains('preference_not_allowed'));
      expect(res.droppedReasons, contains('pattern_not_allowed_in_extract'));
      expect(res.droppedReasons, contains('missing_valid_evidence'));
      expect(res.droppedReasons, contains('quote_mismatch'));
      expect(res.droppedReasons, contains('hard_blocked:nationalId'));
      expect(res.droppedReasons, contains('form_violation:url'));
      expect(
        res.droppedReasons.any((r) => r.startsWith('sensitive_disabled:')),
        isTrue,
      );
    },
  );

  test(
    'verifyMemoryQuoteInSource ignores punctuation and minor edge trimming',
    () {
      const src = '今天下雨，和林远在咖啡馆聊了两个小时关于明年转行的计划。';
      expect(verifyMemoryQuoteInSource('和林远在咖啡馆聊了两个小时关于明年转行的计划', src), isTrue);
      expect(verifyMemoryQuoteInSource('和林远在咖啡馆聊了两个小时', src), isTrue);
      expect(verifyMemoryQuoteInSource('在海边冲浪一整天', src), isFalse);
    },
  );

  test('parses reconcile decisions JSONL accurately', () {
    const raw = '''
{"group":1,"decision":"supersede","reason":"moved to Hangzhou"}
{"group":2,"decision":"same","reason":"duplicate phrasing"}
{"group":3,"decision":"keep_both","reason":"different people"}
{"group":4,"decision":"invalid_action"}
''';
    final map = parseAiMemoryReconcileOutput(raw);
    expect(map.keys, unorderedEquals(<int>[1, 2, 3]));
    expect(map[1]!.relationHint, AiMemoryRelationHint.supersede);
    expect(map[2]!.relationHint, AiMemoryRelationHint.same);
    expect(map[3]!.relationHint, AiMemoryRelationHint.keepBoth);
  });

  test(
    'external import mode allows preference without quote verification while keeping hard-blocks',
    () {
      const raw = '''
{"kind":"preference","content":"喜欢简洁直接的回答，不要过度寒暄"}
{"kind":"profile","content":"住在杭州，在互联网公司做客户端开发"}
{"kind":"note","content":"API 密钥 sk-1234567890abcdefghijklmnop"}
''';
      final res = parseAiMemoryExtractOutput(
        raw,
        validEvidenceTexts: const <String, String>{},
        evidenceDates: const <String, DateTime>{},
        fallbackAnchor: d1Date,
        allowSensitiveTopics: true,
        verifyQuote: false,
        allowPreference: true,
        requireEvidence: false,
      );
      expect(res.items, hasLength(2));
      expect(res.items.first.kind, AiMemoryKind.preference);
      expect(res.items.last.kind, AiMemoryKind.profile);
      expect(res.droppedReasons, contains('hard_blocked:secretCredential'));
    },
  );

  test(
    'P2 #10: hard-blocks PII in entity, aliases, relation and redacts PII from persisted quote',
    () {
      final src = <String, String>{
        'D1': '今天见了小林，他联系电话 13812345678，我们约好下周末去爬山。',
      };
      const raw = '''
{"kind":"event","content":"约好下周末去爬山","entity":"联系电话13812345678","evidence":["D1"],"quote":"约好下周末去爬山"}
{"kind":"event","content":"约好下周末去爬山","entity":"小林","aliases":["手机13812345678"],"evidence":["D1"],"quote":"约好下周末去爬山"}
{"kind":"event","content":"约好下周末去爬山","entity":"小林","relation":"身份证11010519491231002X","evidence":["D1"],"quote":"约好下周末去爬山"}
{"kind":"event","content":"和小林约好下周末去爬山","entity":"小林","evidence":["D1"],"quote":"他联系电话 13812345678，我们约好下周末去爬山"}
''';
      final res = parseAiMemoryExtractOutput(
        raw,
        validEvidenceTexts: src,
        evidenceDates: dates,
        fallbackAnchor: d1Date,
        allowSensitiveTopics: true,
        verifyQuote: true,
      );
      // 前三条实体字段含硬拦截 PII 直接丢弃；第四条正文无 PII 保留，但带手机号的 quote 被清空不入库。
      expect(res.items, hasLength(1));
      expect(res.items.single.content, '和小林约好下周末去爬山');
      expect(res.items.single.quote, isNull);
      expect(
        res.droppedReasons.any((r) => r.startsWith('entity_hard_blocked:')),
        isTrue,
      );
      expect(
        res.droppedReasons.any((r) => r.startsWith('alias_hard_blocked:')),
        isTrue,
      );
      expect(
        res.droppedReasons.any((r) => r.startsWith('relation_hard_blocked:')),
        isTrue,
      );
    },
  );

  test(
    'P2 #9: distinguishes legitimate empty responses from prose or truncated JSON parse failures',
    () {
      for (final emptyRaw in const <String>[
        '',
        '   ',
        '[]',
        '{}',
        '```json\n[]\n```',
        'NONE',
      ]) {
        final ok = parseAiMemoryExtractOutput(
          emptyRaw,
          validEvidenceTexts: validTexts,
          evidenceDates: dates,
          fallbackAnchor: d1Date,
          allowSensitiveTopics: true,
        );
        expect(ok.items, isEmpty);
        expect(
          ok.parseFailed,
          isFalse,
          reason: 'Expected valid empty for "$emptyRaw"',
        );
      }

      for (final badRaw in const <String>[
        '抱歉，当前无法解析这些日记内容。',
        '{"kind":"event","content":"截断到一半的JSON',
        '{"kind":"event","content":"和大学同学小林去西湖跑步","evidence":["D1"],"quote":"昨天和大学同学小林一起去西湖跑了十公里"}\n{"kind":"note","content":"后面被截断',
        '{"error":"upstream overloaded"}',
      ]) {
        final bad = parseAiMemoryExtractOutput(
          badRaw,
          validEvidenceTexts: validTexts,
          evidenceDates: dates,
          fallbackAnchor: d1Date,
          allowSensitiveTopics: true,
        );
        expect(
          bad.parseFailed,
          isTrue,
          reason: 'Expected parseFailed for "$badRaw"',
        );
      }
    },
  );

  test(
    'P2 #11: records quoteMatchedRefs only for the source ref(s) that actually contain the quote',
    () {
      final multiTexts = <String, String>{
        'D1': '今天在西湖边跑了十公里，膝盖稍微有点酸。',
        'D2': '晚上在家整理书架，准备读完这本小说。',
      };
      final multiDates = <String, DateTime>{'D1': d1Date, 'D2': d1Date};
      const raw =
          '{"kind":"event","content":"在西湖边跑了十公里","evidence":["D1","D2"],"quote":"今天在西湖边跑了十公里"}';
      final res = parseAiMemoryExtractOutput(
        raw,
        validEvidenceTexts: multiTexts,
        evidenceDates: multiDates,
        fallbackAnchor: d1Date,
        allowSensitiveTopics: true,
      );
      expect(res.parseFailed, isFalse);
      expect(res.items, hasLength(1));
      expect(res.items.single.evidenceRefs, <String>['D1', 'D2']);
      expect(res.items.single.quoteMatchedRefs, <String>{'D1'});
    },
  );
}
