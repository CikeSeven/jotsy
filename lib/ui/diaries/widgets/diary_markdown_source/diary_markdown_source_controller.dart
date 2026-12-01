import 'package:flutter/material.dart';

import '../../../ai/tools/ai_template_markdown.dart'
    show aiTemplateSuffixPattern;
import '../../controllers/diary_markdown_source_format.dart'
    show
        diarySourceCalloutSuffixPattern,
        isAsciiAlnum,
        parseDiarySourceFenceOpen;

/// 超过该字数时跳过源码语法着色（与代码块高亮上限一致，避免长文输入掉帧）。
const int kDiarySourceHighlightMaxLength = 20000;

/// Markdown 源码编辑器的输入控制器：在严格保持 1:1 字符偏移的前提下，
/// 仅用主题 `colorScheme` 语义色为 Markdown 标记、格式标签与媒体标记着色。
///
/// 输入：源码文本与原文档的媒体标记集合 [embedMarks]；
/// 输出：供 [TextField] 绘制的 [TextSpan] 树（所有子段文本拼接与原文逐字相等）；
/// 副作用：无。
class DiaryMarkdownSourceController extends TextEditingController {
  DiaryMarkdownSourceController({
    super.text,
    Set<String> embedMarks = const <String>{},
  }) : _embedMarks = Set<String>.unmodifiable(embedMarks);

  Set<String> _embedMarks;

  Set<String> get embedMarks => _embedMarks;

  /// 更新媒体标记集合（切换进入源码或文档重载后同步）。
  void setEmbedMarks(Set<String> marks) {
    _embedMarks = Set<String>.unmodifiable(marks);
  }

  /// 用新的源码文本与媒体标记重置会话，并将选区放到 [selectionOffset]（自动裁切
  /// 到有效区间，避免旧选区越界或强制跳回文首）。
  void resetSource(
    String sourceText, {
    required Set<String> embedMarks,
    int selectionOffset = 0,
  }) {
    _embedMarks = Set<String>.unmodifiable(embedMarks);
    final clamped = selectionOffset.clamp(0, sourceText.length);
    value = TextEditingValue(
      text: sourceText,
      selection: TextSelection.collapsed(offset: clamped),
    );
  }

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final source = text;
    if (source.isEmpty || source.length > kDiarySourceHighlightMaxLength) {
      return super.buildTextSpan(
        context: context,
        style: style,
        withComposing: withComposing,
      );
    }

    final scheme = Theme.of(context).colorScheme;
    final base = style ?? const TextStyle();
    final palette = _SourcePalette.of(scheme, base);
    final rawSpans = _highlightLines(source, palette, _embedMarks);

    final composing = value.composing;
    final hasComposing =
        withComposing &&
        composing.isValid &&
        !composing.isCollapsed &&
        composing.start >= 0 &&
        composing.end <= source.length;
    if (!hasComposing) {
      return TextSpan(style: style, children: rawSpans);
    }
    return TextSpan(
      style: style,
      children: _applyComposingUnderline(rawSpans, composing),
    );
  }
}

class _SourcePalette {
  const _SourcePalette({
    required this.base,
    required this.marker,
    required this.accentMarker,
    required this.heading,
    required this.quote,
    required this.code,
    required this.fence,
    required this.tag,
    required this.linkText,
    required this.linkHref,
    required this.embedMark,
    required this.highlightBg,
  });

  factory _SourcePalette.of(ColorScheme scheme, TextStyle base) {
    final muted = scheme.onSurfaceVariant;
    final codeBg = scheme.surfaceContainerHighest.withValues(alpha: 0.48);
    final embedBg = scheme.primaryContainer.withValues(alpha: 0.55);
    final markBg = scheme.tertiaryContainer.withValues(alpha: 0.55);
    return _SourcePalette(
      base: base,
      marker: base.copyWith(color: muted),
      accentMarker: base.copyWith(
        color: scheme.primary,
        fontWeight: FontWeight.w600,
      ),
      heading: base.copyWith(fontWeight: FontWeight.w700),
      quote: base.copyWith(color: muted),
      code: base.copyWith(color: scheme.tertiary, backgroundColor: codeBg),
      fence: base.copyWith(
        color: scheme.primary.withValues(alpha: 0.85),
        fontWeight: FontWeight.w600,
      ),
      tag: base.copyWith(color: scheme.secondary),
      linkText: base.copyWith(
        color: scheme.primary,
        decoration: TextDecoration.underline,
        decorationColor: scheme.primary.withValues(alpha: 0.6),
      ),
      linkHref: base.copyWith(color: muted),
      embedMark: base.copyWith(
        color: scheme.primary,
        fontWeight: FontWeight.w600,
        backgroundColor: embedBg,
      ),
      highlightBg: markBg,
    );
  }

  final TextStyle base;
  final TextStyle marker;
  final TextStyle accentMarker;
  final TextStyle heading;
  final TextStyle quote;
  final TextStyle code;
  final TextStyle fence;
  final TextStyle tag;
  final TextStyle linkText;
  final TextStyle linkHref;
  final TextStyle embedMark;
  final Color highlightBg;
}

final RegExp _headingPattern = RegExp(r'^([ \t]*)(#{1,6})([ \t]+|$)(.*)$');
final RegExp _todoPattern = RegExp(
  r'^([ \t]*)([-*+][ \t]+\[[ xX]\])([ \t]+|$)(.*)$',
);
final RegExp _bulletPattern = RegExp(r'^([ \t]*)([-*+])([ \t]+)(.*)$');
final RegExp _numberedPattern = RegExp(r'^([ \t]*)(\d{1,9}[.)])([ \t]+)(.*)$');
final RegExp _togglePattern = RegExp(r'^([ \t]*)([▸▾▶▼])([ \t]+|$)(.*)$');
final RegExp _alertQuotePattern = RegExp(
  r'^([ \t]*)(>)([ \t]*)(\[![A-Za-z][A-Za-z0-9_-]*\][+-]?)([ \t]*)(.*)$',
);
final RegExp _quotePattern = RegExp(r'^([ \t]*)(>)([ \t]*)(.*)$');
final RegExp _dividerPattern = RegExp(r'^[ \t]*(?:-{3,}|\*{3,}|_{3,})[ \t]*$');
final RegExp _commentPattern = RegExp(r'^[ \t]*<!--.*-->[ \t]*$');
final RegExp _tableRowPattern = RegExp(r'^[ \t]*\|.*$');
final RegExp _blockSuffixPattern = aiTemplateSuffixPattern;
final RegExp _calloutSuffixPattern = diarySourceCalloutSuffixPattern;

/// 认可的行内与块级 HTML 标签（含 `<details>` / `<summary>` 与旧 `<callout>` / `<toggle>`）。
final RegExp _htmlTagPattern = RegExp(
  r'<\/?(?:callout|toggle|details|summary|span|u|sup|sub|b|strong|i|em|s|del|strike|code|mark|font|br)\b[^>\n]*>',
  caseSensitive: false,
);
final RegExp _codeOpenTagPattern = RegExp(
  r'<code\b[^>]*>',
  caseSensitive: false,
);
final RegExp _codeCloseTagPattern = RegExp(r'</code\s*>', caseSensitive: false);

List<TextSpan> _highlightLines(
  String source,
  _SourcePalette palette,
  Set<String> embedMarks,
) {
  final spans = <TextSpan>[];
  String? activeFenceChar;
  var activeFenceLength = 0;
  var inMultiLineAlert = false;

  var offset = 0;
  final total = source.length;
  while (offset <= total) {
    final lineEnd = source.indexOf('\n', offset);
    final end = lineEnd < 0 ? total : lineEnd;
    final line = source.substring(offset, end);

    if (activeFenceChar != null) {
      inMultiLineAlert = false;
      final trimmed = line.trim();
      final isClosing =
          trimmed.length >= activeFenceLength &&
          trimmed.split('').every((ch) => ch == activeFenceChar);
      if (isClosing) {
        spans.add(TextSpan(text: line, style: palette.fence));
        activeFenceChar = null;
        activeFenceLength = 0;
      } else {
        spans.add(TextSpan(text: line, style: palette.code));
      }
    } else if (parseDiarySourceFenceOpen(line) case final fence?) {
      inMultiLineAlert = false;
      activeFenceChar = fence.marker[0];
      activeFenceLength = fence.marker.length;
      spans.add(TextSpan(text: line, style: palette.fence));
    } else {
      inMultiLineAlert = _highlightLine(
        line,
        palette,
        embedMarks,
        spans,
        inMultiLineAlert: inMultiLineAlert,
      );
    }

    if (lineEnd < 0) break;
    spans.add(const TextSpan(text: '\n'));
    offset = lineEnd + 1;
  }
  return spans;
}

bool _highlightLine(
  String line,
  _SourcePalette palette,
  Set<String> embedMarks,
  List<TextSpan> out, {
  required bool inMultiLineAlert,
}) {
  if (line.isEmpty) return false;

  final trimmed = line.trim();
  if (embedMarks.contains(trimmed)) {
    final leadEnd = line.indexOf(trimmed);
    final trailStart = leadEnd + trimmed.length;
    if (leadEnd > 0) out.add(TextSpan(text: line.substring(0, leadEnd)));
    out.add(TextSpan(text: trimmed, style: palette.embedMark));
    if (trailStart < line.length) {
      out.add(TextSpan(text: line.substring(trailStart)));
    }
    return false;
  }

  if (_dividerPattern.hasMatch(line)) {
    out.add(TextSpan(text: line, style: palette.marker));
    return false;
  }
  if (_commentPattern.hasMatch(line)) {
    out.add(TextSpan(text: line, style: palette.tag));
    return false;
  }

  // 仅提示块行识别 `{icon=...}`；普通行仅着色通用属性 `{align=... indent=... list=...}`。
  final isCalloutLine =
      _alertQuotePattern.hasMatch(line) ||
      (inMultiLineAlert && _quotePattern.hasMatch(line)) ||
      trimmed.startsWith('<callout');
  final suffixPattern = isCalloutLine
      ? _calloutSuffixPattern
      : _blockSuffixPattern;
  var mainPart = line;
  String? suffixPart;
  if (suffixPattern.firstMatch(line) case final suffix?) {
    final brace = line.indexOf('{', suffix.start);
    if (brace >= 0) {
      mainPart = line.substring(0, brace);
      suffixPart = line.substring(brace);
    }
  }

  var nextInAlert = false;
  if (_headingPattern.firstMatch(mainPart) case final match?) {
    if (match.group(1)!.isNotEmpty) out.add(TextSpan(text: match.group(1)));
    out.add(TextSpan(text: match.group(2), style: palette.accentMarker));
    if (match.group(3)!.isNotEmpty) out.add(TextSpan(text: match.group(3)));
    _highlightInline(match.group(4)!, palette, palette.heading, out);
  } else if (_todoPattern.firstMatch(mainPart) case final match?) {
    if (match.group(1)!.isNotEmpty) out.add(TextSpan(text: match.group(1)));
    out.add(TextSpan(text: match.group(2), style: palette.accentMarker));
    if (match.group(3)!.isNotEmpty) out.add(TextSpan(text: match.group(3)));
    _highlightInline(match.group(4)!, palette, palette.base, out);
  } else if (_bulletPattern.firstMatch(mainPart) case final match?) {
    if (match.group(1)!.isNotEmpty) out.add(TextSpan(text: match.group(1)));
    out.add(TextSpan(text: match.group(2), style: palette.accentMarker));
    out.add(TextSpan(text: match.group(3)));
    _highlightInline(match.group(4)!, palette, palette.base, out);
  } else if (_numberedPattern.firstMatch(mainPart) case final match?) {
    if (match.group(1)!.isNotEmpty) out.add(TextSpan(text: match.group(1)));
    out.add(TextSpan(text: match.group(2), style: palette.accentMarker));
    out.add(TextSpan(text: match.group(3)));
    _highlightInline(match.group(4)!, palette, palette.base, out);
  } else if (_togglePattern.firstMatch(mainPart) case final match?) {
    if (match.group(1)!.isNotEmpty) out.add(TextSpan(text: match.group(1)));
    out.add(TextSpan(text: match.group(2), style: palette.accentMarker));
    if (match.group(3)!.isNotEmpty) out.add(TextSpan(text: match.group(3)));
    _highlightInline(match.group(4)!, palette, palette.base, out);
  } else if (_alertQuotePattern.firstMatch(mainPart) case final match?) {
    if (match.group(1)!.isNotEmpty) out.add(TextSpan(text: match.group(1)));
    out.add(TextSpan(text: match.group(2), style: palette.accentMarker));
    if (match.group(3)!.isNotEmpty) out.add(TextSpan(text: match.group(3)));
    out.add(TextSpan(text: match.group(4), style: palette.accentMarker));
    if (match.group(5)!.isNotEmpty) out.add(TextSpan(text: match.group(5)));
    final body = match.group(6)!;
    _highlightInline(body, palette, palette.base, out);
    nextInAlert = body.trim().isEmpty;
  } else if (_quotePattern.firstMatch(mainPart) case final match?) {
    if (match.group(1)!.isNotEmpty) out.add(TextSpan(text: match.group(1)));
    out.add(TextSpan(text: match.group(2), style: palette.accentMarker));
    if (match.group(3)!.isNotEmpty) out.add(TextSpan(text: match.group(3)));
    _highlightInline(
      match.group(4)!,
      palette,
      inMultiLineAlert ? palette.base : palette.quote,
      out,
    );
    nextInAlert = inMultiLineAlert;
  } else if (_tableRowPattern.hasMatch(mainPart)) {
    _highlightTableLine(mainPart, palette, out);
  } else {
    _highlightInline(mainPart, palette, palette.base, out);
  }

  if (suffixPart != null) {
    out.add(TextSpan(text: suffixPart, style: palette.tag));
  }
  return nextInAlert;
}

void _highlightTableLine(
  String line,
  _SourcePalette palette,
  List<TextSpan> out,
) {
  var cursor = 0;
  for (var i = 0; i < line.length; i++) {
    if (line[i] == r'\' && i + 1 < line.length) {
      i++;
      continue;
    }
    if (line[i] != '|') continue;
    if (i > cursor) {
      _highlightInline(line.substring(cursor, i), palette, palette.base, out);
    }
    out.add(TextSpan(text: '|', style: palette.marker));
    cursor = i + 1;
  }
  if (cursor < line.length) {
    _highlightInline(line.substring(cursor), palette, palette.base, out);
  }
}

/// 线性扫描行内 Markdown / HTML 标记并着色，严格保持 1:1 字符偏移、无正则回溯。
void _highlightInline(
  String text,
  _SourcePalette palette,
  TextStyle base,
  List<TextSpan> out,
) {
  if (text.isEmpty) return;
  var plainStart = 0;
  var i = 0;

  void flushPlain(int end) {
    if (end > plainStart) {
      out.add(TextSpan(text: text.substring(plainStart, end), style: base));
    }
  }

  while (i < text.length) {
    final ch = text[i];

    // 反斜杠转义：跳过转义字符，避免误高亮 `\*` / `\_` / `\==`。
    if (ch == r'\' && i + 1 < text.length) {
      i += 2;
      continue;
    }

    // 多反引号行内代码：`` `...` `` / `` ``a`b`` ``
    if (ch == '`') {
      final run = _runLength(text, i, '`');
      final close = _findExactRun(text, i + run, '`', run);
      if (close >= 0) {
        flushPlain(i);
        final end = close + run;
        out.add(TextSpan(text: text.substring(i, end), style: palette.code));
        i = end;
        plainStart = end;
        continue;
      }
      i += run;
      continue;
    }

    // HTML / 自定义标签（`<span ...>`、`<u>`、`<details>`、`<code>` 等）
    if (ch == '<') {
      final codeOpen = _codeOpenTagPattern.matchAsPrefix(text, i);
      if (codeOpen != null && !codeOpen.group(0)!.endsWith('/>')) {
        final codeClose = _findCodeCloseTag(text, codeOpen.end);
        if (codeClose != null) {
          flushPlain(i);
          out
            ..add(TextSpan(text: codeOpen.group(0), style: palette.tag))
            ..add(
              TextSpan(
                text: text.substring(codeOpen.end, codeClose.start),
                style: palette.code,
              ),
            )
            ..add(TextSpan(text: codeClose.group(0), style: palette.tag));
          i = codeClose.end;
          plainStart = i;
          continue;
        }
      }
      final tagMatch = _htmlTagPattern.matchAsPrefix(text, i);
      if (tagMatch != null) {
        flushPlain(i);
        out.add(TextSpan(text: tagMatch.group(0), style: palette.tag));
        i = tagMatch.end;
        plainStart = i;
        continue;
      }
      i++;
      continue;
    }

    // 图片或链接：`![alt](url)` / `[label](href)`
    if ((ch == '!' && i + 1 < text.length && text[i + 1] == '[') || ch == '[') {
      final isImage = ch == '!';
      final openBracket = isImage ? i + 1 : i;
      final closeBracket = _findClosingBracket(text, openBracket + 1);
      final validLabel = isImage
          ? closeBracket >= openBracket + 1
          : closeBracket > openBracket + 1;
      if (validLabel &&
          closeBracket + 1 < text.length &&
          text[closeBracket + 1] == '(') {
        final closeParen = _findClosingParen(text, closeBracket + 2);
        if (closeParen > closeBracket + 2) {
          flushPlain(i);
          if (isImage) {
            out.add(TextSpan(text: '![', style: palette.accentMarker));
          } else {
            out.add(TextSpan(text: '[', style: palette.marker));
          }
          if (closeBracket > openBracket + 1) {
            out.add(
              TextSpan(
                text: text.substring(openBracket + 1, closeBracket),
                style: isImage ? palette.base : palette.linkText,
              ),
            );
          }
          out
            ..add(TextSpan(text: ']', style: palette.marker))
            ..add(
              TextSpan(
                text: text.substring(closeBracket + 1, closeParen + 1),
                style: palette.linkHref,
              ),
            );
          i = closeParen + 1;
          plainStart = i;
          continue;
        }
      }
      i += isImage ? 2 : 1;
      continue;
    }

    // `==高亮==`（仅 2 个 `=` 且内侧非空白；非 2 长度时一次性跳过整段避免 O(N^2)）
    if (ch == '=') {
      final run = _runLength(text, i, '=');
      if (run == 2) {
        final afterOpen = i + 2;
        if (afterOpen < text.length && !_isSpace(text[afterOpen])) {
          final close = _findHighlightClose(text, afterOpen);
          if (close > afterOpen) {
            flushPlain(i);
            out
              ..add(TextSpan(text: '==', style: palette.marker))
              ..add(
                TextSpan(
                  text: text.substring(afterOpen, close),
                  style: base.copyWith(backgroundColor: palette.highlightBg),
                ),
              )
              ..add(TextSpan(text: '==', style: palette.marker));
            i = close + 2;
            plainStart = i;
            continue;
          }
        }
      }
      i += run;
      continue;
    }

    // `~~删除线~~`（一次性跳过非 2 长度的连续波浪线，避免 O(N^2)）
    if (ch == '~') {
      final run = _runLength(text, i, '~');
      if (run == 2) {
        final close = _findExactRun(text, i + 2, '~', 2);
        if (close > i + 2) {
          flushPlain(i);
          out
            ..add(TextSpan(text: '~~', style: palette.marker))
            ..add(
              TextSpan(
                text: text.substring(i + 2, close),
                style: base.copyWith(decoration: TextDecoration.lineThrough),
              ),
            )
            ..add(TextSpan(text: '~~', style: palette.marker));
          i = close + 2;
          plainStart = i;
          continue;
        }
      }
      i += run;
      continue;
    }

    // `**粗体**` / `*斜体*`
    if (ch == '*') {
      final run = _runLength(text, i, '*');
      if (run == 2) {
        final close = _findExactRun(text, i + 2, '*', 2);
        if (close > i + 2) {
          flushPlain(i);
          out
            ..add(TextSpan(text: '**', style: palette.marker))
            ..add(
              TextSpan(
                text: text.substring(i + 2, close),
                style: base.copyWith(fontWeight: FontWeight.w700),
              ),
            )
            ..add(TextSpan(text: '**', style: palette.marker));
          i = close + 2;
          plainStart = i;
          continue;
        }
      } else if (run == 1) {
        final close = _findExactRun(text, i + 1, '*', 1);
        if (close > i + 1) {
          flushPlain(i);
          out
            ..add(TextSpan(text: '*', style: palette.marker))
            ..add(
              TextSpan(
                text: text.substring(i + 1, close),
                style: base.copyWith(fontStyle: FontStyle.italic),
              ),
            )
            ..add(TextSpan(text: '*', style: palette.marker));
          i = close + 1;
          plainStart = i;
          continue;
        }
      }
      i += run;
      continue;
    }

    // `__粗体__` / `_斜体_`（保护词内下划线 `foo_bar` 与 `____` 填空线）
    if (ch == '_') {
      final run = _runLength(text, i, '_');
      if (run == 1 || run == 2) {
        final afterOpen = i + run;
        final prevAlnum = i > 0 && isAsciiAlnum(text.codeUnitAt(i - 1));
        final nextSpace = afterOpen >= text.length || _isSpace(text[afterOpen]);
        if (!prevAlnum && !nextSpace) {
          final close = _findUnderscoreClose(text, afterOpen, run);
          if (close > afterOpen) {
            flushPlain(i);
            final delim = '_' * run;
            out
              ..add(TextSpan(text: delim, style: palette.marker))
              ..add(
                TextSpan(
                  text: text.substring(afterOpen, close),
                  style: run == 2
                      ? base.copyWith(fontWeight: FontWeight.w700)
                      : base.copyWith(fontStyle: FontStyle.italic),
                ),
              )
              ..add(TextSpan(text: delim, style: palette.marker));
            i = close + run;
            plainStart = i;
            continue;
          }
        }
      }
      i += run;
      continue;
    }

    i++;
  }

  flushPlain(text.length);
}

bool _isSpace(String ch) => ch == ' ' || ch == '\t';

int _runLength(String text, int start, String char) {
  var end = start;
  while (end < text.length && text[end] == char) {
    end++;
  }
  return end - start;
}

int _findExactRun(String text, int from, String char, int length) {
  var i = from;
  while (i < text.length) {
    if (text[i] == r'\' && char != '`' && i + 1 < text.length) {
      i += 2;
      continue;
    }
    if (text[i] != char) {
      i++;
      continue;
    }
    final run = _runLength(text, i, char);
    if (run == length) return i;
    i += run;
  }
  return -1;
}

int _findHighlightClose(String text, int from) {
  var i = from;
  while (i < text.length) {
    if (text[i] == r'\' && i + 1 < text.length) {
      i += 2;
      continue;
    }
    if (text[i] == '`') {
      final run = _runLength(text, i, '`');
      final close = _findExactRun(text, i + run, '`', run);
      i = close >= 0 ? close + run : i + run;
      continue;
    }
    if (text[i] == '=') {
      final run = _runLength(text, i, '=');
      if (run == 2 && i > from && !_isSpace(text[i - 1])) return i;
      i += run;
      continue;
    }
    i++;
  }
  return -1;
}

int _findUnderscoreClose(String text, int from, int length) {
  var i = from;
  while (i < text.length) {
    if (text[i] == r'\' && i + 1 < text.length) {
      i += 2;
      continue;
    }
    if (text[i] == '`') {
      final run = _runLength(text, i, '`');
      final close = _findExactRun(text, i + run, '`', run);
      i = close >= 0 ? close + run : i + run;
      continue;
    }
    if (text[i] == '_') {
      final run = _runLength(text, i, '_');
      final end = i + run;
      final prevSpace = i == 0 || _isSpace(text[i - 1]);
      final nextAlnum = end < text.length && isAsciiAlnum(text.codeUnitAt(end));
      if (run == length && !prevSpace && !nextAlnum) return i;
      i = end;
      continue;
    }
    i++;
  }
  return -1;
}

Match? _findCodeCloseTag(String text, int from) {
  var i = from;
  while (i < text.length) {
    if (text[i] == r'\' && i + 1 < text.length) {
      i += 2;
      continue;
    }
    if (text[i] == '<') {
      final match = _codeCloseTagPattern.matchAsPrefix(text, i);
      if (match != null) return match;
    }
    i++;
  }
  return null;
}

int _findClosingBracket(String text, int from) {
  for (var i = from; i < text.length; i++) {
    if (text[i] == r'\' && i + 1 < text.length) {
      i++;
      continue;
    }
    if (text[i] == ']') return i;
    if (text[i] == '[') return -1;
  }
  return -1;
}

int _findClosingParen(String text, int from) {
  var depth = 0;
  for (var i = from; i < text.length; i++) {
    if (text[i] == r'\' && i + 1 < text.length) {
      i++;
      continue;
    }
    if (text[i] == '(') {
      depth++;
    } else if (text[i] == ')') {
      if (depth == 0) return i;
      depth--;
    }
  }
  return -1;
}

/// 在已着色的 span 列表上叠加输入法组字区间的下划线，不改变字符偏移。
List<TextSpan> _applyComposingUnderline(
  List<TextSpan> spans,
  TextRange composing,
) {
  final out = <TextSpan>[];
  var offset = 0;
  for (final span in spans) {
    final chunk = span.text ?? '';
    final end = offset + chunk.length;
    if (end <= composing.start || offset >= composing.end || chunk.isEmpty) {
      out.add(span);
      offset = end;
      continue;
    }
    final overlapStart = (composing.start - offset).clamp(0, chunk.length);
    final overlapEnd = (composing.end - offset).clamp(0, chunk.length);
    if (overlapStart > 0) {
      out.add(
        TextSpan(text: chunk.substring(0, overlapStart), style: span.style),
      );
    }
    if (overlapEnd > overlapStart) {
      out.add(
        TextSpan(
          text: chunk.substring(overlapStart, overlapEnd),
          style: (span.style ?? const TextStyle()).copyWith(
            decoration: TextDecoration.underline,
          ),
        ),
      );
    }
    if (overlapEnd < chunk.length) {
      out.add(TextSpan(text: chunk.substring(overlapEnd), style: span.style));
    }
    offset = end;
  }
  return out;
}
