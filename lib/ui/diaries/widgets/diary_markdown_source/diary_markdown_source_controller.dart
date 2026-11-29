import 'package:flutter/material.dart';

/// 超过该字数时跳过源码语法着色（与代码块高亮上限一致，避免长文输入掉帧）。
const int kDiarySourceHighlightMaxLength = 20000;

/// Markdown 源码编辑器的输入控制器：在严格保持 1:1 字符偏移的前提下，
/// 仅用主题 `colorScheme` 语义色为 Markdown 标记、格式标签与媒体占位着色。
///
/// 输入：源码文本与原文档的媒体占位标记集合 [embedMarks]；
/// 输出：供 [TextField] 绘制的 [TextSpan] 树（所有子段文本拼接与原文逐字相等）；
/// 副作用：无。
class DiaryMarkdownSourceController extends TextEditingController {
  DiaryMarkdownSourceController({
    super.text,
    Set<String> embedMarks = const <String>{},
  }) : _embedMarks = Set<String>.unmodifiable(embedMarks);

  Set<String> _embedMarks;

  Set<String> get embedMarks => _embedMarks;

  /// 更新媒体占位标记集合（切换进入源码或文档重载后同步）。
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
  });

  factory _SourcePalette.of(ColorScheme scheme, TextStyle base) {
    final muted = scheme.onSurfaceVariant;
    final codeBg = scheme.surfaceContainerHighest.withValues(alpha: 0.48);
    final embedBg = scheme.primaryContainer.withValues(alpha: 0.55);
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
}

final RegExp _fenceOpenPattern = RegExp(r'^([ \t]*)(`{3,}|~{3,})');
final RegExp _headingPattern = RegExp(r'^([ \t]*)(#{1,6})([ \t]+|$)(.*)$');
final RegExp _todoPattern = RegExp(
  r'^([ \t]*)([-*+][ \t]+\[[ xX]\])([ \t]+|$)(.*)$',
);
final RegExp _bulletPattern = RegExp(r'^([ \t]*)([-*+])([ \t]+)(.*)$');
final RegExp _numberedPattern = RegExp(r'^([ \t]*)(\d{1,9}[.)])([ \t]+)(.*)$');
final RegExp _quotePattern = RegExp(r'^([ \t]*)(>)([ \t]*)(.*)$');
final RegExp _dividerPattern = RegExp(r'^[ \t]*(?:-{3,}|\*{3,}|_{3,})[ \t]*$');
final RegExp _commentPattern = RegExp(r'^[ \t]*<!--.*-->[ \t]*$');
final RegExp _tableRowPattern = RegExp(r'^[ \t]*\|.*$');
final RegExp _blockSuffixPattern = RegExp(
  r'(?:^|[ \t])\{(?:(?:align|indent|list)=[A-Za-z-]+(?:[ \t]+(?:align|indent|list)=[A-Za-z-]+)*)\}[ \t]*$',
);

/// 行内可见标记：行内代码、HTML/自定义块标签、链接、粗体、删除线、斜体。
final RegExp _inlinePattern = RegExp(
  r'(`[^`\n]+`)'
  r'|(<\/?(?:callout|toggle|span|u|sup|sub|b|strong|i|em|s|del|strike|code|mark|font|br)\b[^>\n]*>)'
  r'|(\[[^\]\n]+\])(\([^)\n]+\))'
  r'|(\*\*)([^*\n]+)(\*\*)'
  r'|(~~)([^~\n]+)(~~)'
  r'|(\*)([^*\n]+)(\*)',
);

List<TextSpan> _highlightLines(
  String source,
  _SourcePalette palette,
  Set<String> embedMarks,
) {
  final spans = <TextSpan>[];
  String? activeFenceChar;
  var activeFenceLength = 0;

  var offset = 0;
  final total = source.length;
  while (offset <= total) {
    final lineEnd = source.indexOf('\n', offset);
    final end = lineEnd < 0 ? total : lineEnd;
    final line = source.substring(offset, end);

    if (activeFenceChar != null) {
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
    } else if (_fenceOpenPattern.firstMatch(line) case final fenceMatch?) {
      final marker = fenceMatch.group(2)!;
      activeFenceChar = marker[0];
      activeFenceLength = marker.length;
      spans.add(TextSpan(text: line, style: palette.fence));
    } else {
      _highlightLine(line, palette, embedMarks, spans);
    }

    if (lineEnd < 0) break;
    spans.add(const TextSpan(text: '\n'));
    offset = lineEnd + 1;
  }
  return spans;
}

void _highlightLine(
  String line,
  _SourcePalette palette,
  Set<String> embedMarks,
  List<TextSpan> out,
) {
  if (line.isEmpty) return;

  final trimmed = line.trim();
  if (embedMarks.contains(trimmed)) {
    final leadEnd = line.indexOf(trimmed);
    final trailStart = leadEnd + trimmed.length;
    if (leadEnd > 0) out.add(TextSpan(text: line.substring(0, leadEnd)));
    out.add(TextSpan(text: trimmed, style: palette.embedMark));
    if (trailStart < line.length) {
      out.add(TextSpan(text: line.substring(trailStart)));
    }
    return;
  }

  if (_dividerPattern.hasMatch(line)) {
    out.add(TextSpan(text: line, style: palette.marker));
    return;
  }
  if (_commentPattern.hasMatch(line)) {
    out.add(TextSpan(text: line, style: palette.tag));
    return;
  }

  // 行尾块属性 `{align=... indent=... list=...}` 单独柔和着色。
  var mainPart = line;
  String? suffixPart;
  if (_blockSuffixPattern.firstMatch(line) case final suffix?) {
    final brace = line.indexOf('{', suffix.start);
    if (brace >= 0) {
      mainPart = line.substring(0, brace);
      suffixPart = line.substring(brace);
    }
  }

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
  } else if (_quotePattern.firstMatch(mainPart) case final match?) {
    if (match.group(1)!.isNotEmpty) out.add(TextSpan(text: match.group(1)));
    out.add(TextSpan(text: match.group(2), style: palette.accentMarker));
    if (match.group(3)!.isNotEmpty) out.add(TextSpan(text: match.group(3)));
    _highlightInline(match.group(4)!, palette, palette.quote, out);
  } else if (_tableRowPattern.hasMatch(mainPart)) {
    _highlightTableLine(mainPart, palette, out);
  } else {
    _highlightInline(mainPart, palette, palette.base, out);
  }

  if (suffixPart != null) {
    out.add(TextSpan(text: suffixPart, style: palette.tag));
  }
}

void _highlightTableLine(
  String line,
  _SourcePalette palette,
  List<TextSpan> out,
) {
  var cursor = 0;
  for (var i = 0; i < line.length; i++) {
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

void _highlightInline(
  String text,
  _SourcePalette palette,
  TextStyle base,
  List<TextSpan> out,
) {
  if (text.isEmpty) return;
  var cursor = 0;
  for (final match in _inlinePattern.allMatches(text)) {
    if (match.start > cursor) {
      out.add(TextSpan(text: text.substring(cursor, match.start), style: base));
    }
    if (match.group(1) case final code?) {
      out.add(TextSpan(text: code, style: palette.code));
    } else if (match.group(2) case final tag?) {
      out.add(TextSpan(text: tag, style: palette.tag));
    } else if (match.group(3) case final label?) {
      final href = match.group(4)!;
      out
        ..add(TextSpan(text: '[', style: palette.marker))
        ..add(
          TextSpan(
            text: label.substring(1, label.length - 1),
            style: palette.linkText,
          ),
        )
        ..add(TextSpan(text: ']', style: palette.marker))
        ..add(TextSpan(text: href, style: palette.linkHref));
    } else if (match.group(5) case final open?) {
      out
        ..add(TextSpan(text: open, style: palette.marker))
        ..add(
          TextSpan(
            text: match.group(6),
            style: base.copyWith(fontWeight: FontWeight.w700),
          ),
        )
        ..add(TextSpan(text: match.group(7), style: palette.marker));
    } else if (match.group(8) case final open?) {
      out
        ..add(TextSpan(text: open, style: palette.marker))
        ..add(
          TextSpan(
            text: match.group(9),
            style: base.copyWith(decoration: TextDecoration.lineThrough),
          ),
        )
        ..add(TextSpan(text: match.group(10), style: palette.marker));
    } else if (match.group(11) case final open?) {
      out
        ..add(TextSpan(text: open, style: palette.marker))
        ..add(
          TextSpan(
            text: match.group(12),
            style: base.copyWith(fontStyle: FontStyle.italic),
          ),
        )
        ..add(TextSpan(text: match.group(13), style: palette.marker));
    }
    cursor = match.end;
  }
  if (cursor < text.length) {
    out.add(TextSpan(text: text.substring(cursor), style: base));
  }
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
