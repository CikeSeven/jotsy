import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/utils/text_truncate.dart';

bool _hasUnpairedSurrogate(String text) {
  for (var i = 0; i < text.length; i++) {
    final unit = text.codeUnitAt(i);
    if (unit >= 0xD800 && unit <= 0xDBFF) {
      if (i + 1 >= text.length) return true;
      final next = text.codeUnitAt(i + 1);
      if (next < 0xDC00 || next > 0xDFFF) return true;
      i += 1;
    } else if (unit >= 0xDC00 && unit <= 0xDFFF) {
      return true;
    }
  }
  return false;
}

void main() {
  group('safeCodeUnitEnd 与 truncateCodeUnits', () {
    test('未超长或边界参数返回预期结果', () {
      expect(truncateCodeUnits('你好', 10), '你好');
      expect(truncateCodeUnits('你好', 2), '你好');
      expect(truncateCodeUnits('你好', 0), '');
      expect(truncateCodeUnits('你好', -5), '');
      expect(truncateCodeUnitsWithEllipsis('', 0), '');
      expect(truncateCodeUnitsWithEllipsis('abc', 0), '…');
      expect(safeCodeUnitEnd('abc', 10, minEnd: 5), 3);
      expect(safeCodeUnitEnd('abc', 1, minEnd: 2), 2);
    });

    test('在单个 Emoji 代理对中间截断时退回到代理对之前', () {
      const sample = 'abc📈def'; // a(0) b(1) c(2) 📈(3..4) d(5) e(6) f(7)
      expect(truncateCodeUnits(sample, 3), 'abc');
      expect(truncateCodeUnits(sample, 4), 'abc');
      expect(truncateCodeUnits(sample, 5), 'abc📈');
      expect(truncateCodeUnitsWithEllipsis(sample, 4), 'abc…');
      expect(_hasUnpairedSurrogate(truncateCodeUnits(sample, 4)), isFalse);
    });

    test('支持带起始偏移 minEnd 的切片且不拆开代理对', () {
      const sample = '0123📈789'; // 📈 占 4..5
      expect(safeCodeUnitEnd(sample, 5, minEnd: 2), 4);
      expect(sample.substring(2, safeCodeUnitEnd(sample, 5, minEnd: 2)), '23');
      expect(safeCodeUnitEnd(sample, 6, minEnd: 2), 6);
    });

    test('不拆开 ZWJ 复合 Emoji（含肤色与变体选择符）', () {
      const family = 'ab👨‍👩‍👧cd';
      for (var limit = 0; limit <= family.length; limit++) {
        final cut = truncateCodeUnits(family, limit);
        expect(_hasUnpairedSurrogate(cut), isFalse);
        expect(cut.length, lessThanOrEqualTo(limit));
        if (limit < 2) {
          expect(cut, family.substring(0, limit));
        } else if (limit < 10) {
          expect(cut, 'ab');
        } else {
          expect(cut.startsWith('ab👨‍👩‍👧'), isTrue);
        }
      }

      const fireHeart = 'a❤️‍🔥b';
      for (var limit = 1; limit < 6; limit++) {
        expect(truncateCodeUnits(fireHeart, limit), 'a');
      }
      expect(truncateCodeUnits(fireHeart, 6), 'a❤️‍🔥');

      const coder = 'a👩🏽‍💻b';
      for (var limit = 1; limit < 8; limit++) {
        expect(truncateCodeUnits(coder, limit), 'a');
      }
      expect(truncateCodeUnits(coder, 8), 'a👩🏽‍💻');
    });

    test('不拆开国旗区域指示符对、键帽、变体选择符与组合音标', () {
      const flags = '🇨🇳🇯🇵';
      expect(truncateCodeUnits(flags, 1), '');
      expect(truncateCodeUnits(flags, 2), '');
      expect(truncateCodeUnits(flags, 3), '');
      expect(truncateCodeUnits(flags, 4), '🇨🇳');
      expect(truncateCodeUnits(flags, 5), '🇨🇳');
      expect(truncateCodeUnits(flags, 6), '🇨🇳');
      expect(truncateCodeUnits(flags, 7), '🇨🇳');
      expect(truncateCodeUnits(flags, 8), '🇨🇳🇯🇵');

      const keycap = 'a1️⃣b';
      expect(truncateCodeUnits(keycap, 2), 'a');
      expect(truncateCodeUnits(keycap, 3), 'a');
      expect(truncateCodeUnits(keycap, 4), 'a1️⃣');

      const accented = 'cafe\u0301!';
      expect(truncateCodeUnits(accented, 4), 'caf');
      expect(truncateCodeUnits(accented, 5), 'cafe\u0301');
    });

    test('trimRight 去掉 Emoji 退回后露出的尾部空格', () {
      const text = '以下为你整理的本周回顾： 📈 心情走势';
      // 到空格共 13 码元，📈 占 13..14；截 14 退回 13 后 trimRight 去掉末尾空格。
      expect(
        truncateCodeUnitsWithEllipsis(text, 14, trimRight: true),
        '以下为你整理的本周回顾：…',
      );
    });

    test('safeCodeUnitEnd 对任意截断长度单调不减', () {
      const sample = 'hi 🇨🇳 👨‍👩‍👧 ❤️‍🔥 👍🏽 1️⃣ e\u0301 📈 end';
      var prev = 0;
      for (var i = 0; i <= sample.length; i++) {
        final cur = safeCodeUnitEnd(sample, i);
        expect(cur, greaterThanOrEqualTo(prev));
        expect(cur, lessThanOrEqualTo(i));
        expect(_hasUnpairedSurrogate(sample.substring(0, cur)), isFalse);
        prev = cur;
      }
    });
  });
}
