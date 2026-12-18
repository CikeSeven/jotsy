import 'package:flutter/material.dart';

import '../../../utils/pinyin/name_index.dart';
import 'settings_search_entry.dart';

/// 设置搜索的纯 Dart 检索引擎与高亮切分。
///
/// 匹配规则：
/// - 多个词用空白分隔，按 AND 语义全部命中才返回；
/// - 每个词经 [NameIndexKey] 匹配（全角转半角、变音折叠、大小写无关、中文
///   全拼与拼音首字母）；
/// - 按字段权重打分：标题精确 > 标题前缀 > 标题包含 > 标题拼音 > 面包屑 >
///   副标题 > 关键词别名，一级入口同分略优先，最后按目录声明序稳定兜底。
abstract final class SettingsSearchEngine {
  /// 拆出非空检索词（用于匹配与文本高亮）。
  static List<String> splitTerms(String rawQuery) {
    final trimmed = rawQuery.trim();
    if (trimmed.isEmpty) return const <String>[];
    return trimmed
        .split(RegExp(r'\s+'))
        .where((String term) => term.isNotEmpty)
        .toList(growable: false);
  }

  /// 对 [entries] 执行分类过滤与关键词搜索。
  ///
  /// 无关键词但指定了 [category] 时，按目录原顺序返回该分类下的全部条目；
  /// 有关键词时按相关性得分降序排列。
  static List<SettingsSearchMatch> search({
    required List<SettingsSearchEntry> entries,
    required String query,
    SettingsSearchCategory? category,
  }) {
    final filtered = category == null
        ? entries
        : entries
              .where((SettingsSearchEntry entry) => entry.category == category)
              .toList(growable: false);

    final terms = splitTerms(query);
    if (terms.isEmpty) {
      return <SettingsSearchMatch>[
        for (final entry in filtered)
          SettingsSearchMatch(entry: entry, score: 0, matchedSubtitle: false),
      ];
    }

    final queries = <NameQuery>[
      for (final term in terms) normalizeNameQuery(term),
    ].where((NameQuery q) => !q.isEmpty).toList(growable: false);
    if (queries.isEmpty) {
      return const <SettingsSearchMatch>[];
    }

    final scored = <(SettingsSearchMatch, int)>[];
    for (var i = 0; i < filtered.length; i++) {
      final entry = filtered[i];
      final result = _evaluateEntry(entry, queries);
      if (result != null) {
        scored.add((result, i));
      }
    }

    scored.sort(((SettingsSearchMatch, int) a, (SettingsSearchMatch, int) b) {
      final byScore = b.$1.score.compareTo(a.$1.score);
      if (byScore != 0) return byScore;
      return a.$2.compareTo(b.$2);
    });
    return <SettingsSearchMatch>[for (final pair in scored) pair.$1];
  }

  /// 单个条目对全部检索词（AND）的打分；任一词未命中返回 null。
  static SettingsSearchMatch? _evaluateEntry(
    SettingsSearchEntry entry,
    List<NameQuery> queries,
  ) {
    final titleKey = NameIndexKey.of(entry.title);
    final titleFolded = foldNameForIndex(entry.title);
    final breadcrumbText = entry.breadcrumbText;
    final breadcrumbKey = breadcrumbText.isEmpty
        ? null
        : NameIndexKey.of(breadcrumbText);
    final breadcrumbFolded = breadcrumbText.isEmpty
        ? ''
        : foldNameForIndex(breadcrumbText);
    final subtitleText = entry.subtitle ?? '';
    final subtitleKey = subtitleText.isEmpty
        ? null
        : NameIndexKey.of(subtitleText);
    final subtitleFolded = subtitleText.isEmpty
        ? ''
        : foldNameForIndex(subtitleText);
    final keywordsText = entry.keywords.join(' ');
    final keywordsKey = keywordsText.isEmpty
        ? null
        : NameIndexKey.of(keywordsText);
    final keywordsFolded = keywordsText.isEmpty
        ? ''
        : foldNameForIndex(keywordsText);

    var totalScore = 0;
    var matchedSubtitle = false;

    for (final q in queries) {
      var termScore = 0;
      if (titleFolded == q.text) {
        termScore = 1000;
      } else if (titleFolded.startsWith(q.text)) {
        termScore = 760;
      } else if (titleFolded.contains(q.text)) {
        termScore = 580;
      } else if (titleKey.matches(q)) {
        termScore = 440;
      }

      if (breadcrumbKey != null) {
        final crumbScore = breadcrumbFolded.contains(q.text)
            ? 320
            : breadcrumbKey.matches(q)
            ? 240
            : 0;
        if (crumbScore > termScore) termScore = crumbScore;
      }

      if (subtitleKey != null) {
        final directSub = subtitleFolded.contains(q.text);
        final subScore = directSub
            ? 220
            : subtitleKey.matches(q)
            ? 170
            : 0;
        if (subScore > 0) {
          matchedSubtitle = matchedSubtitle || directSub;
          if (subScore > termScore) termScore = subScore;
        }
      }

      if (keywordsKey != null) {
        final kwScore = keywordsFolded.contains(q.text)
            ? 180
            : keywordsKey.matches(q)
            ? 130
            : 0;
        if (kwScore > termScore) termScore = kwScore;
      }

      if (termScore == 0) {
        return null;
      }
      totalScore += termScore;
    }

    // 整句前缀/精确奖励，让输入完整词组时最贴合的项稳居第一。
    if (queries.length > 1) {
      final combined = queries.map((NameQuery q) => q.text).join(' ');
      if (titleFolded == combined) {
        totalScore += 300;
      } else if (titleFolded.contains(combined)) {
        totalScore += 120;
      }
    }

    if (entry.isTopLevel) {
      totalScore += 35;
    }

    return SettingsSearchMatch(
      entry: entry,
      score: totalScore,
      matchedSubtitle: matchedSubtitle,
    );
  }

  /// 命中词的高亮样式（与日记 / 待办搜索一致：primaryContainer 底 + onPrimaryContainer）。
  static TextStyle highlightStyle(ColorScheme scheme) => TextStyle(
    color: scheme.onPrimaryContainer,
    backgroundColor: scheme.primaryContainer,
    fontWeight: FontWeight.w600,
  );

  /// 将 [text] 按 [terms] 拆分成普通片段与高亮片段（不区分大小写与全半角）。
  static List<InlineSpan> highlightSpans(
    String text,
    List<String> terms,
    TextStyle highlight,
  ) {
    final ranges = matchRanges(text, terms);
    if (ranges.isEmpty) {
      return <InlineSpan>[TextSpan(text: text)];
    }
    final spans = <InlineSpan>[];
    var cursor = 0;
    for (final range in ranges) {
      if (range.start > cursor) {
        spans.add(TextSpan(text: text.substring(cursor, range.start)));
      }
      spans.add(
        TextSpan(
          text: text.substring(range.start, range.end),
          style: highlight,
        ),
      );
      cursor = range.end;
    }
    if (cursor < text.length) {
      spans.add(TextSpan(text: text.substring(cursor)));
    }
    return spans;
  }

  /// 计算 [text] 中全部 [terms] 的合并命中区间；若折叠后长度不对齐则放弃高亮，
  /// 避免在极少数字符（如 İ）上标错位置。
  static List<TextRange> matchRanges(String text, List<String> terms) {
    if (text.isEmpty || terms.isEmpty) return const <TextRange>[];
    final folded = foldNameForIndex(text);
    if (folded.length != text.length) return const <TextRange>[];

    final ranges = <TextRange>[];
    for (final rawTerm in terms) {
      final needle = foldNameForIndex(rawTerm.trim());
      if (needle.isEmpty) continue;
      var from = 0;
      while (true) {
        final at = folded.indexOf(needle, from);
        if (at < 0) break;
        ranges.add(TextRange(start: at, end: at + needle.length));
        from = at + needle.length;
      }
    }
    if (ranges.isEmpty) return const <TextRange>[];
    ranges.sort((TextRange a, TextRange b) => a.start.compareTo(b.start));
    final merged = <TextRange>[ranges.first];
    for (final range in ranges.skip(1)) {
      final last = merged.last;
      if (range.start <= last.end) {
        if (range.end > last.end) {
          merged[merged.length - 1] = TextRange(
            start: last.start,
            end: range.end,
          );
        }
      } else {
        merged.add(range);
      }
    }
    return merged;
  }
}
