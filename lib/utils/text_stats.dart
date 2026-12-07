import 'dart:collection';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show StringCharacters;

/// 日记纯文本的字数统计，全应用唯一的“字数”口径（卡片角标、日历、探索页、
/// 预览页都经这里计算，禁止各处自行 `.length`）。
///
/// 规则与 Word / WPS 的“字数”一致：
/// - 中文字符：每个汉字、假名、谚文与全角标点算 1 字；`“” ‘’ …… —— ·` 这类
///   中英共用的标点只在紧挨中文时按中文标点计（英文里的弯引号不算字）；
/// - 非中文单词：以空白与中文字符分隔的一段文字算 1 个词，其中至少要有一个
///   字母或数字（“don’t”“e-mail”“3.14”“hello,”各算 1 个，单独的符号与
///   emoji 不算）；
/// - 空格、换行与嵌入占位符（U+FFFC）不计。
///
/// 输入是纯文本（日记的 `contentText`）；无状态、无副作用。
@immutable
class TextStats {
  const TextStats({
    this.cjk = 0,
    this.latinWords = 0,
    this.characters = 0,
    this.charactersWithSpaces = 0,
    this.paragraphs = 0,
  });

  static const TextStats empty = TextStats();

  /// 阅读速度：中文每分钟约 400 字，英文每分钟约 200 词。
  static const int cjkPerMinute = 400;
  static const int wordsPerMinute = 200;

  factory TextStats.of(String text) {
    if (text.isEmpty) {
      return empty;
    }
    final (cjk, latinWords, characters, withSpaces, paragraphs) = _analyzeAll(
      text,
    );
    return TextStats(
      cjk: cjk,
      latinWords: latinWords,
      characters: characters,
      charactersWithSpaces: withSpaces,
      paragraphs: paragraphs,
    );
  }

  /// 只算字数（不统计字符与段落），供列表与日历的高频路径使用。
  static int countWords(String text) {
    if (text.isEmpty) {
      return 0;
    }
    final (cjk, latinWords) = _countWords(text);
    return cjk + latinWords;
  }

  /// 中文字符数（含全角标点）。
  final int cjk;

  /// 非中文单词数。
  final int latinWords;

  /// 字符数（不计空白），按字素计：组合 emoji 算 1 个。
  final int characters;

  /// 字符数（计空格，不计换行）。
  final int charactersWithSpaces;

  /// 有文字的段落数（只含图片等嵌入的段落不算）。
  final int paragraphs;

  /// 字数 = 中文字符 + 非中文单词。
  int get words => cjk + latinWords;

  /// 预计阅读分钟数：向上取整，有字时至少 1 分钟。
  int get readingMinutes {
    if (words == 0) {
      return 0;
    }
    final minutes = cjk / cjkPerMinute + latinWords / wordsPerMinute;
    return math.max(1, minutes.ceil());
  }

  static const int _lineFeed = 0x0A;
  static const int _carriageReturn = 0x0D;
  static const int _embed = 0xFFFC;
  static final RegExp _letterOrDigit = RegExp(r'[\p{L}\p{N}]', unicode: true);

  /// 单遍零拷贝统计全部指标：仅当文本中全部码元都落在确定与 UAX #29 逐码元
  /// 等价的安全白名单内（绝大多数中日英俄日记正文）时直接按 UTF-16 码元累计，
  /// 跳过 `text.characters`（避免几万个单字符 String 分配）与 `text.split('\n')`；
  /// 一旦遇到白名单之外的任意码元（代理对、任意组合标记含 U+302A 等、ZWJ、
  /// 变体选择符、谚文字母、印度文等）立即交回 `text.characters` 按完整 Unicode
  /// 字素计数，确保与 UAX #29 结果逐字一致。
  static (int, int, int, int, int) _analyzeAll(String text) {
    var cjk = 0;
    var latin = 0;
    var inWord = false;
    var wordHasAlnum = false;
    var previousCjk = false;
    var pendingPunctuation = 0;

    var characters = 0;
    var withSpaces = 0;
    var paragraphs = 0;
    var lineHasContent = false;
    var needsGraphemePass = false;

    void endWord() {
      if (inWord && wordHasAlnum) {
        latin += 1;
      }
      inWord = false;
      wordHasAlnum = false;
    }

    final length = text.length;
    for (var i = 0; i < length; i++) {
      var rune = text.codeUnitAt(i);
      if (rune >= 0xD800 && rune <= 0xDBFF && i + 1 < length) {
        final next = text.codeUnitAt(i + 1);
        if (next >= 0xDC00 && next <= 0xDFFF) {
          rune = 0x10000 + ((rune - 0xD800) << 10) + (next - 0xDC00);
          i += 1;
        }
        needsGraphemePass = true;
      } else if (!needsGraphemePass && !_isGuaranteedSingleGraphemeUnit(rune)) {
        needsGraphemePass = true;
      }

      // 段落统计与字符统计（单遍内顺带完成，零 split 分配）。
      if (rune == _lineFeed) {
        if (lineHasContent) {
          paragraphs += 1;
          lineHasContent = false;
        }
      } else if (rune != _carriageReturn && rune != _embed) {
        withSpaces += 1;
        if (!_isSpace(rune)) {
          characters += 1;
          lineHasContent = true;
        }
      }

      if (_isSharedPunctuation(rune)) {
        if (previousCjk) {
          cjk += 1;
        } else {
          pendingPunctuation += 1;
        }
        continue;
      }
      final cjkHere = _isCjk(rune);
      if (pendingPunctuation > 0) {
        if (cjkHere) {
          endWord();
          cjk += pendingPunctuation;
        } else {
          inWord = true;
        }
        pendingPunctuation = 0;
      }
      if (_isSpace(rune) || rune == _embed) {
        endWord();
        previousCjk = false;
        continue;
      }
      if (cjkHere) {
        endWord();
        cjk += 1;
        previousCjk = true;
        continue;
      }
      previousCjk = false;
      inWord = true;
      if (!wordHasAlnum && _isLetterOrDigit(rune)) {
        wordHasAlnum = true;
      }
    }
    endWord();
    if (lineHasContent) {
      paragraphs += 1;
    }

    if (needsGraphemePass) {
      characters = 0;
      withSpaces = 0;
      for (final grapheme in text.characters) {
        final rune = grapheme.runes.first;
        if (rune == _lineFeed || rune == _carriageReturn || rune == _embed) {
          continue;
        }
        withSpaces += 1;
        if (!_isSpace(rune)) {
          characters += 1;
        }
      }
    }

    return (cjk, latin, characters, withSpaces, paragraphs);
  }

  /// 白名单：仅放行在 UAX #29 中严格属于 `Other`（非 `Extend` / `SpacingMark` /
  /// `ZWJ` / `Prepend` / `Extended_Pictographic` / `InCB` / 谚文字母 / 代理对）或
  /// 已被显式处理的 `\t` / `\n` / `\r` 的 BMP 码元。任意两项之间（除 `\r\n` 都被
  /// 跳过外）必为独立单码元字素，其余所有码元一律交回 `text.characters` 处理。
  static bool _isGuaranteedSingleGraphemeUnit(int unit) {
    // 热路径优先：基本汉字、可打印 ASCII 与常见空白换行。
    if (unit >= 0x4E00 && unit <= 0x9FFF) return true;
    if (unit >= 0x20 && unit <= 0x7E) return true;
    if (unit == _lineFeed || unit == _carriageReturn || unit == 0x09) {
      return true;
    }
    // 全角标点与字母数字、嵌入占位符。
    if (unit >= 0xFF01 && unit <= 0xFF60) return true;
    if (unit == _embed) return true;
    // 中日韩标点（排除 U+302A..U+302F 组合记号及 U+3030/U+303D 表情符号）。
    if (unit >= 0x3000 && unit <= 0x3029) return true;
    if (unit >= 0x3031 && unit <= 0x303C) return true;
    if (unit == 0x303E || unit == 0x303F) return true;
    // 平假名与片假名（排除 U+3099 / U+309A 组合浊音记号）。
    if (unit >= 0x3040 && unit <= 0x3096) return true;
    if (unit >= 0x309B && unit <= 0x30FF) return true;
    // 汉字扩展 A 与兼容汉字。
    if (unit >= 0x3400 && unit <= 0x4DBF) return true;
    if (unit >= 0xF900 && unit <= 0xFAFF) return true;
    // 西里尔字母（俄语，排除 U+0483..U+0489 组合记号）。
    if (unit >= 0x0400 && unit <= 0x0482) return true;
    if (unit >= 0x048A && unit <= 0x04FF) return true;
    // 拉丁扩展预组字母与常用标点（引号、破折号、省略号、中点、不换行空格）。
    if (unit >= 0x00C0 && unit <= 0x024F) return true;
    if (unit >= 0x2010 && unit <= 0x2027) return true;
    return unit == 0x00A0 || unit == 0x00B7;
  }

  static (int, int) _countWords(String text) {
    var cjk = 0;
    var latin = 0;
    var inWord = false;
    var wordHasAlnum = false;
    var previousCjk = false;
    var pendingPunctuation = 0;

    void endWord() {
      if (inWord && wordHasAlnum) {
        latin += 1;
      }
      inWord = false;
      wordHasAlnum = false;
    }

    // 共用标点是否算中文只取决于相邻的中文：左侧已经确定时直接计数，
    // 否则只记连续标点的长度，遇到下一实体字符才结算。逐标点向后找中文
    // 会让一长串破折号/省略号退化成 O(n²)，也不必为全文复制 rune 列表。
    for (final rune in text.runes) {
      if (_isSharedPunctuation(rune)) {
        if (previousCjk) {
          cjk += 1;
        } else {
          pendingPunctuation += 1;
        }
        continue;
      }
      final cjkHere = _isCjk(rune);
      if (pendingPunctuation > 0) {
        if (cjkHere) {
          endWord();
          cjk += pendingPunctuation;
        } else {
          // 非中文标点本身没有字母/数字，只影响尚未结束的非中文词边界。
          inWord = true;
        }
        pendingPunctuation = 0;
      }
      if (_isSpace(rune) || rune == _embed) {
        endWord();
        previousCjk = false;
        continue;
      }
      if (cjkHere) {
        endWord();
        cjk += 1;
        previousCjk = true;
        continue;
      }
      previousCjk = false;
      inWord = true;
      if (!wordHasAlnum && _isLetterOrDigit(rune)) {
        wordHasAlnum = true;
      }
    }
    endWord();
    return (cjk, latin);
  }

  static bool _isLetterOrDigit(int rune) {
    if (rune < 0x80) {
      return (rune >= 0x30 && rune <= 0x39) ||
          (rune >= 0x41 && rune <= 0x5A) ||
          (rune >= 0x61 && rune <= 0x7A);
    }
    return _letterOrDigit.hasMatch(String.fromCharCode(rune));
  }

  static bool _isSpace(int rune) {
    return rune == 0x20 ||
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
  }

  /// 中日韩字符与全角标点；全角字母、数字不在内（并入单词）。
  static bool _isCjk(int rune) {
    if (rune < 0x1100) {
      return false;
    }
    return (rune >= 0x1100 && rune <= 0x11FF) || // 谚文字母
        (rune >= 0x2E80 && rune <= 0x2FDF) || // 部首
        (rune >= 0x3001 && rune <= 0x303F) || // 中日韩标点（不含全角空格）
        (rune >= 0x3040 && rune <= 0x30FF) || // 假名
        (rune >= 0x3100 && rune <= 0x31FF) || // 注音、谚文兼容字母等
        (rune >= 0x3200 && rune <= 0x4DBF) || // 带圈字符、扩展 A
        (rune >= 0x4E00 && rune <= 0x9FFF) || // 基本汉字
        (rune >= 0xA960 && rune <= 0xA97F) ||
        (rune >= 0xAC00 && rune <= 0xD7FF) || // 谚文音节
        (rune >= 0xF900 && rune <= 0xFAFF) || // 兼容汉字
        (rune >= 0xFE10 && rune <= 0xFE1F) || // 竖排标点
        (rune >= 0xFE30 && rune <= 0xFE6F) || // 兼容与小写标点
        (rune >= 0xFF01 && rune <= 0xFF0F) || // 全角标点
        (rune >= 0xFF1A && rune <= 0xFF20) ||
        (rune >= 0xFF3B && rune <= 0xFF40) ||
        (rune >= 0xFF5B && rune <= 0xFFEF) || // 全角标点、半角假名与谚文
        (rune >= 0x20000 && rune <= 0x3134F); // 扩展 B–H
  }

  /// 中英文共用的标点：紧挨中文时按中文标点计。
  static bool _isSharedPunctuation(int rune) {
    return rune == 0x00B7 ||
        rune == 0x2014 ||
        rune == 0x2015 ||
        rune == 0x2018 ||
        rune == 0x2019 ||
        rune == 0x201C ||
        rune == 0x201D ||
        rune == 0x2026;
  }

  @override
  bool operator ==(Object other) {
    return other is TextStats &&
        other.cjk == cjk &&
        other.latinWords == latinWords &&
        other.characters == characters &&
        other.charactersWithSpaces == charactersWithSpaces &&
        other.paragraphs == paragraphs;
  }

  @override
  int get hashCode => Object.hash(
    cjk,
    latinWords,
    characters,
    charactersWithSpaces,
    paragraphs,
  );
}

/// 按 `(diaryId, updatedAt)` 缓存的日记字数。
///
/// 日历与探索页每次数据库流推送都会重新汇总一整月（年视图一整年）的字数；
/// 日记内容只随 updatedAt 变化，命中缓存时不再逐字扫描。固定容量 LRU。
abstract final class DiaryWordCounts {
  static const int _maxEntries = 2000;
  static final LinkedHashMap<String, int> _cache = LinkedHashMap<String, int>();

  static int of({
    required String diaryId,
    required DateTime updatedAt,
    required String text,
  }) {
    final key = '${diaryId}_${updatedAt.microsecondsSinceEpoch}';
    final cached = _cache.remove(key);
    if (cached != null) {
      _cache[key] = cached;
      return cached;
    }
    final count = TextStats.countWords(text);
    _cache[key] = count;
    if (_cache.length > _maxEntries) {
      _cache.remove(_cache.keys.first);
    }
    return count;
  }

  /// 清空字数缓存（内存压力或数据目录迁移时调用）。
  static void clearCache() => _cache.clear();
}
