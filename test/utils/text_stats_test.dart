import 'package:flutter/widgets.dart' show StringCharacters;
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/utils/text_stats.dart';

/// 字数口径：汉字与全角标点各算 1，非中文按词，空白不计。
void main() {
  test('Chinese characters and full-width punctuation count one each', () {
    final stats = TextStats.of('今天天气很好，我们去公园玩。');
    expect(stats.cjk, 14);
    expect(stats.latinWords, 0);
    expect(stats.words, 14);
  });

  test('non-Chinese text counts whitespace-separated words', () {
    expect(TextStats.countWords('hello world'), 2);
    expect(TextStats.countWords("Don't stop, e-mail me at 3.14!"), 6);
    // 单独的符号与 emoji 不算词。
    expect(TextStats.countWords('— 😀 !!'), 0);
    // 全角字母数字并入单词。
    expect(TextStats.countWords('ＡＢＣ １２３'), 2);
  });

  test('mixed text splits words at Chinese characters', () {
    final stats = TextStats.of('我用iPhone拍的，走了12000步');
    expect(stats.latinWords, 2);
    expect(stats.cjk, 8);
    expect(stats.words, 10);
  });

  test('shared quotes and ellipses count only next to Chinese', () {
    expect(TextStats.countWords('他说：“你好……”'), 9);
    expect(TextStats.countWords('……开始'), 4);
    expect(TextStats.countWords('“Hello” she said'), 3);
    expect(TextStats.countWords('it’s'), 1);
  });

  test('long punctuation runs preserve Chinese and word boundaries', () {
    for (final run in <String>['·—―‘’“”…', '·—―‘’“”…' * 15000]) {
      final length = run.runes.length;
      expect(TextStats.countWords(run), 0);
      expect(TextStats.countWords('${run}English'), 1);
      expect(TextStats.countWords('English$run'), 1);
      expect(TextStats.countWords('English${run}word'), 1);
      expect(TextStats.countWords('$run中'), length + 1);
      expect(TextStats.countWords('中$run'), length + 1);
      expect(TextStats.countWords('中$run中'), length + 2);
      expect(TextStats.countWords('English$run中'), length + 2);
      expect(TextStats.countWords('中${run}English'), length + 2);
      expect(TextStats.countWords('中 $run English'), 2);
      // 扩展区汉字由两个 UTF-16 码元组成，仍按一个汉字计算。
      expect(TextStats.countWords('$run𠀀'), length + 1);
      expect(TextStats.countWords('ＡＢＣ$run中'), length + 2);
      expect(TextStats.countWords('中$run\uFFFC English'), length + 2);
    }
  });

  test('whitespace, line breaks and embed placeholders are not counted', () {
    final stats = TextStats.of('第一段\n\n￼\n  second line　！');
    expect(stats.words, 6);
    expect(stats.paragraphs, 2);
    expect(stats.characters, 14);
    // 计空格：两个半角空格 + 一个全角空格 + 词间空格。
    expect(stats.charactersWithSpaces, 18);
  });

  test('characters count grapheme clusters', () {
    final stats = TextStats.of('👨‍👩‍👧 家');
    expect(stats.characters, 2);
    expect(stats.charactersWithSpaces, 3);
    expect(stats.words, 1);

    // 汉字后接 U+302A 等表意文字声调组合标记，按完整 Unicode 字素计为 1 个字符。
    final toneStats = TextStats.of('漢\u302A');
    expect(toneStats.characters, 1);
    expect(toneStats.charactersWithSpaces, 1);
    final toneWithSpace = TextStats.of('漢\u302A 字');
    expect(toneWithSpace.characters, 2);
    expect(toneWithSpace.charactersWithSpaces, 3);
  });

  test('character counts match text.characters across all BMP code points', () {
    bool isSpace(int rune) =>
        rune == 0x20 ||
        (rune >= 0x09 && rune <= 0x0D) ||
        rune == 0xA0 ||
        rune == 0x1680 ||
        (rune >= 0x2000 && rune <= 0x200B) ||
        rune == 0x2028 ||
        rune == 0x2029 ||
        rune == 0x202F ||
        rune == 0x205F ||
        rune == 0x3000 ||
        rune == 0xFEFF;

    (int, int) referenceCounts(String text) {
      var chars = 0;
      var withSpaces = 0;
      for (final grapheme in text.characters) {
        final rune = grapheme.runes.first;
        if (rune == 0x0A || rune == 0x0D || rune == 0xFFFC) continue;
        withSpaces += 1;
        if (!isSpace(rune)) chars += 1;
      }
      return (chars, withSpaces);
    }

    for (var cp = 0; cp <= 0xFFFF; cp++) {
      if (cp >= 0xD800 && cp <= 0xDFFF) continue;
      final ch = String.fromCharCode(cp);
      for (final sample in <String>['漢$ch', '$ch漢', '\uFFFC$ch']) {
        final actual = TextStats.of(sample);
        final (expectedChars, expectedWithSpaces) = referenceCounts(sample);
        expect(
          actual.characters,
          expectedChars,
          reason:
              'characters mismatch for U+${cp.toRadixString(16).toUpperCase()}',
        );
        expect(
          actual.charactersWithSpaces,
          expectedWithSpaces,
          reason:
              'charactersWithSpaces mismatch for U+${cp.toRadixString(16).toUpperCase()}',
        );
      }
    }
  });

  test('empty and blank text have no words and no reading time', () {
    expect(TextStats.of(''), TextStats.empty);
    expect(TextStats.of(' \n\t').words, 0);
    expect(TextStats.of(' \n\t').readingMinutes, 0);
  });

  test('reading time rounds up and is at least one minute', () {
    expect(TextStats.of('短').readingMinutes, 1);
    expect(TextStats.of('字' * 401).readingMinutes, 2);
    expect(TextStats.of(List.filled(200, 'word').join(' ')).readingMinutes, 1);
    expect(TextStats.of(List.filled(201, 'word').join(' ')).readingMinutes, 2);
  });

  test('cached counts refresh when the diary changes', () {
    final at = DateTime(2026, 10, 16);
    expect(
      DiaryWordCounts.of(diaryId: 'cache-1', updatedAt: at, text: '一二三'),
      3,
    );
    // 同一版本命中缓存（文字不再参与计算）。
    expect(DiaryWordCounts.of(diaryId: 'cache-1', updatedAt: at, text: ''), 3);
    expect(
      DiaryWordCounts.of(
        diaryId: 'cache-1',
        updatedAt: at.add(const Duration(minutes: 1)),
        text: '一二',
      ),
      2,
    );
  });
}
