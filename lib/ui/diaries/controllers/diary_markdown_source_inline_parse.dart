// Markdown 源码编辑模式的行内解析器：一行源码文字 → 行内 Delta。
//
// 输入：源码模式中单个文字块或表格单元格的行内文字（已剥离块前缀与行尾属性）；
// 输出：合并相邻同格式片段后的行内 Delta 列表。纯函数，无 IO、无 Flutter UI 依赖。
//
// 相比 AI 模板行内解析器（`ai_template_markdown_inline_parse.dart`），增加了
// 面向标准与扩展 Markdown 的兼容能力：
// 1. CommonMark 多反引号代码 span（按规范剥离首尾对称空格），表格单元格内
//    同时把 `\|` 还原为 `|`；
// 2. 旧 `<code>...</code>` 标签内部作为代码字面量只还原反斜杠转义，不再解析
//    高亮、下划线或其他行内格式；
// 3. `==高亮==`（转换为黄色背景高亮，避免误伤 `a == b && c == d` 与 `===`）；
// 4. `__粗体__` / `_斜体_` / `___粗斜体___`（保护 `snake_case` 词内下划线与
//    `____` 填空线，同时兼容中文与标点边界）；
// 5. 段落与表格单元格内的 `![alt](...)` 整体作为原文字面量保留，不解析其内部格式；
// 6. 完整向后兼容行内 HTML 标签（`<span>`、`<u>`、`<sup>`、`<sub>`、`<mark>`、
//    `<font>` 等）。

import 'dart:ui' show Color;

import '../../../core/database/diary_blocks/diary_blocks_schema.dart';
import '../../ai/tools/ai_template_markdown_inline.dart';
import '../models/diary_text_colors.dart';
import 'diary_markdown_source_format.dart';

sealed class _Token {
  const _Token(this.source);

  final String source;
}

class _Text extends _Token {
  const _Text(super.source);
}

class _Stars extends _Token {
  _Stars(super.source) : bold = source.length ~/ 2, italic = source.length % 2;

  int bold;
  int italic;
}

class _Tildes extends _Token {
  _Tildes(super.source) : strike = source.length ~/ 2;

  int strike;
}

enum _HighlightRole { none, open, close }

class _Highlight extends _Token {
  _Highlight(super.source, {required this.canOpen, required this.canClose});

  final bool canOpen;
  final bool canClose;
  _HighlightRole role = _HighlightRole.none;
}

enum _UnderscoreAction { openBold, closeBold, openItalic, closeItalic }

class _Underscores extends _Token {
  _Underscores(super.source, {required this.canOpen, required this.canClose})
    : remaining = source.length;

  final bool canOpen;
  final bool canClose;
  int remaining;

  /// 先执行闭合动作（由内向外），剩余未配对字符留作原文，再执行打开动作（由外向内）。
  final List<_UnderscoreAction> closeActions = <_UnderscoreAction>[];
  final List<_UnderscoreAction> openActions = <_UnderscoreAction>[];
}

class _Code extends _Token {
  const _Code(super.source, this.text);

  final String text;
}

class _LinkOpen extends _Token {
  _LinkOpen(super.source);

  _LinkClose? partner;
}

class _LinkClose extends _Token {
  _LinkClose(super.source, this.href);

  final String href;
  bool paired = false;
}

class _Tag extends _Token {
  const _Tag(super.source, this.name, {required this.closing});

  final String name;
  final bool closing;
}

const Set<String> _knownTags = <String>{
  'b', 'strong', 'i', 'em', 'u', 'ins', 's', 'del', 'strike', 'code', //
  'span', 'font', 'mark', 'sup', 'sub', 'br',
};

final RegExp _tagPattern = RegExp(
  r'''<(/?)([a-zA-Z][a-zA-Z0-9]*)((?:\s+[a-zA-Z-]+(?:\s*=\s*(?:"[^"]*"|'[^']*'|[^\s"'<>]+))?)*)\s*/?>''',
);
final RegExp _codeCloseTag = RegExp(r'</code\s*>', caseSensitive: false);

bool _isSpaceChar(String ch) => ch == ' ' || ch == '\t';

List<_Token> _tokenize(String line, {required bool cell}) {
  final tokens = <_Token>[];
  final text = StringBuffer();
  void flush() {
    if (text.isEmpty) return;
    tokens.add(_Text(text.toString()));
    text.clear();
  }

  var i = 0;
  while (i < line.length) {
    final char = line[i];
    if (char == r'\') {
      if (i + 1 < line.length) {
        final unit = line.codeUnitAt(i + 1);
        final width = unit >= 0xD800 && unit <= 0xDBFF && i + 2 < line.length
            ? 2
            : 1;
        text.write(line.substring(i + 1, i + 1 + width));
        i += 1 + width;
      } else {
        text.write(char);
        i++;
      }
      continue;
    }
    if (char == '`') {
      final run = _runLength(line, i, '`');
      final close = _findRun(line, i + run, '`', run);
      if (close < 0) {
        text.write(line.substring(i, i + run));
        i += run;
        continue;
      }
      flush();
      final raw = line.substring(i + run, close);
      final stripped = _stripCommonMarkCodePadding(raw);
      final codeText = cell ? stripped.replaceAll(r'\|', '|') : stripped;
      tokens.add(_Code(line.substring(i, close + run), codeText));
      i = close + run;
      continue;
    }
    if (char == '<') {
      final match = _tagPattern.matchAsPrefix(line, i);
      final name = match?.group(2)?.toLowerCase();
      if (match != null && name != null && _knownTags.contains(name)) {
        final closing = match.group(1) == '/';
        final selfClosing = match.group(0)!.endsWith('/>');
        if (name == 'code' && !closing && !selfClosing) {
          final close = _findCodeTagClose(line, match.end);
          if (close != null) {
            flush();
            final raw = line.substring(match.end, close.start);
            tokens.add(
              _Code(line.substring(i, close.end), _unescapeCodeTagContent(raw)),
            );
            i = close.end;
            continue;
          }
        }
        flush();
        tokens.add(_Tag(match.group(0)!, name, closing: closing));
        i = match.end;
        continue;
      }
      text.write(char);
      i++;
      continue;
    }
    if (char == '*' || char == '~') {
      final run = _runLength(line, i, char);
      flush();
      final source = line.substring(i, i + run);
      tokens.add(char == '*' ? _Stars(source) : _Tildes(source));
      i += run;
      continue;
    }
    if (char == '=') {
      final run = _runLength(line, i, '=');
      final end = i + run;
      if (run == 2) {
        final canOpen = end < line.length && !_isSpaceChar(line[end]);
        final canClose = i > 0 && !_isSpaceChar(line[i - 1]);
        if (canOpen || canClose) {
          flush();
          tokens.add(_Highlight('==', canOpen: canOpen, canClose: canClose));
          i = end;
          continue;
        }
      }
      text.write(line.substring(i, end));
      i = end;
      continue;
    }
    if (char == '_') {
      final run = _runLength(line, i, '_');
      final end = i + run;
      if (run <= 3) {
        final prevSpace = i == 0 || _isSpaceChar(line[i - 1]);
        final nextSpace = end == line.length || _isSpaceChar(line[end]);
        final prevAlnum = i > 0 && isAsciiAlnum(line.codeUnitAt(i - 1));
        final nextAlnum =
            end < line.length && isAsciiAlnum(line.codeUnitAt(end));
        final canOpen = !prevAlnum && !nextSpace;
        final canClose = !prevSpace && !nextAlnum;
        if (canOpen || canClose) {
          flush();
          tokens.add(
            _Underscores(
              line.substring(i, end),
              canOpen: canOpen,
              canClose: canClose,
            ),
          );
          i = end;
          continue;
        }
      }
      text.write(line.substring(i, end));
      i = end;
      continue;
    }
    if (char == '!' && i + 1 < line.length && line[i + 1] == '[') {
      // 段落与表格单元格内的非独占图片标记整体保留为字面原文，不解析其 alt 内部格式。
      final imageEnd = _scanInlineImageEnd(line, i);
      if (imageEnd > i) {
        text.write(line.substring(i, imageEnd));
        i = imageEnd;
        continue;
      }
      text.write('![');
      i += 2;
      continue;
    }
    if (char == '[') {
      flush();
      tokens.add(_LinkOpen('['));
      i++;
      continue;
    }
    if (char == ']' && i + 1 < line.length && line[i + 1] == '(') {
      final end = _linkEnd(line, i + 2);
      if (end >= 0) {
        flush();
        tokens.add(
          _LinkClose(
            line.substring(i, end + 1),
            _linkHref(line.substring(i + 2, end)),
          ),
        );
        i = end + 1;
        continue;
      }
    }
    text.write(char);
    i++;
  }
  flush();
  return tokens;
}

/// 扫描从 [start]（指向 `![`）起完整的行内图片语法 `![alt](dest)` 的结束偏移（不含）；
/// 构不成完整图片语法时返回 -1。
int _scanInlineImageEnd(String line, int start) {
  var bracketDepth = 1;
  var i = start + 2;
  while (i < line.length) {
    final ch = line[i];
    if (ch == r'\' && i + 1 < line.length) {
      i += 2;
      continue;
    }
    if (ch == '`') {
      final run = _runLength(line, i, '`');
      final close = _findRun(line, i + run, '`', run);
      i = close >= 0 ? close + run : i + run;
      continue;
    }
    if (ch == '[') {
      bracketDepth++;
    } else if (ch == ']') {
      bracketDepth--;
      if (bracketDepth == 0) {
        if (i + 1 < line.length && line[i + 1] == '(') {
          final closeParen = _linkEnd(line, i + 2);
          if (closeParen >= 0) return closeParen + 1;
        }
        return -1;
      }
    }
    i++;
  }
  return -1;
}

/// 查找 `<code>` 之后首个未转义的 `</code>` 闭合标签。
Match? _findCodeTagClose(String line, int from) {
  var i = from;
  while (i < line.length) {
    if (line[i] == r'\' && i + 1 < line.length) {
      i += 2;
      continue;
    }
    if (line[i] == '<') {
      final match = _codeCloseTag.matchAsPrefix(line, i);
      if (match != null) return match;
    }
    i++;
  }
  return null;
}

/// 还原旧 `<code>...</code>` 标签内部的反斜杠转义（与 `_escapeBasic` 严格对称）。
String _unescapeCodeTagContent(String raw) {
  if (!raw.contains(r'\')) return raw;
  final out = StringBuffer();
  var i = 0;
  while (i < raw.length) {
    if (raw[i] == r'\' && i + 1 < raw.length) {
      final unit = raw.codeUnitAt(i + 1);
      final width = unit >= 0xD800 && unit <= 0xDBFF && i + 2 < raw.length
          ? 2
          : 1;
      out.write(raw.substring(i + 1, i + 1 + width));
      i += 1 + width;
      continue;
    }
    out.write(raw[i]);
    i++;
  }
  return out.toString();
}

String _stripCommonMarkCodePadding(String raw) {
  if (raw.length >= 2 &&
      raw.startsWith(' ') &&
      raw.endsWith(' ') &&
      raw.trim().isNotEmpty) {
    return raw.substring(1, raw.length - 1);
  }
  return raw;
}

int _runLength(String line, int start, String char) {
  var end = start;
  while (end < line.length && line[end] == char) {
    end++;
  }
  return end - start;
}

int _findRun(String line, int from, String char, int length) {
  var i = from;
  while (i < line.length) {
    if (line[i] != char) {
      i++;
      continue;
    }
    final run = _runLength(line, i, char);
    if (run == length) return i;
    i += run;
  }
  return -1;
}

int _linkEnd(String line, int from) {
  var depth = 0;
  for (var i = from; i < line.length; i++) {
    final char = line[i];
    if (char == r'\') {
      i++;
    } else if (char == '(') {
      depth++;
    } else if (char == ')') {
      if (depth == 0) return i;
      depth--;
    }
  }
  return -1;
}

String _linkHref(String raw) {
  var href = raw.trim().replaceAll(r'\)', ')').replaceAll(r'\(', '(');
  if (href.startsWith('<') && href.endsWith('>')) {
    href = href.substring(1, href.length - 1);
  }
  final space = href.indexOf(RegExp(r'\s'));
  if (space > 0) href = href.substring(0, space);
  return href;
}

/// 将源码模式的一行文字解析为行内 Delta。
///
/// [cell] 为 true 时按表格单元格口径处理（将反引号代码中的 `\|` 还原为 `|`）。
List<Map<String, Object?>> parseDiarySourceInlineDelta(
  String line, {
  bool cell = false,
}) {
  final tokens = _tokenize(line, cell: cell);
  _pairToggles(tokens);
  _pairUnderscores(tokens);
  _pairHighlights(tokens);
  _pairLinks(tokens);

  final ops = <Map<String, Object?>>[];
  var bold = false;
  var italic = false;
  var strike = false;
  var underscoreBoldDepth = 0;
  var underscoreItalicDepth = 0;
  var highlightDepth = 0;
  final depth = <String, int>{};
  final styles = <({String tag, Map<String, Object?> style})>[];
  final links = <String>[];

  final yellowHighlight = encodeDiaryColor(
    DiaryColorPreset.yellow.colorFor(DiaryColorTarget.background),
  );

  Map<String, Object?> attributes() {
    final result = <String, Object?>{};
    if (highlightDepth > 0) {
      result[kDiaryInlineBackgroundColor] = yellowHighlight;
    }
    for (final entry in styles) {
      result.addAll(entry.style);
    }
    if (bold || underscoreBoldDepth > 0 || (depth['b'] ?? 0) > 0) {
      result[kDiaryInlineBold] = true;
    }
    if (italic || underscoreItalicDepth > 0 || (depth['i'] ?? 0) > 0) {
      result[kDiaryInlineItalic] = true;
    }
    if (strike || (depth['s'] ?? 0) > 0) {
      result[kDiaryInlineStrikethrough] = true;
    }
    if ((depth['u'] ?? 0) > 0) result[kDiaryInlineUnderline] = true;
    if ((depth['code'] ?? 0) > 0) result[kDiaryInlineCode] = true;
    if (links.isNotEmpty) result[kDiaryInlineHref] = links.last;
    return result;
  }

  void add(String text, [Map<String, Object?> extra = const {}]) {
    if (text.isEmpty) return;
    final attrs = <String, Object?>{...attributes(), ...extra};
    if (ops.isNotEmpty && aiTemplateSameAttributes(_attrs(ops.last), attrs)) {
      ops.last['insert'] = '${ops.last['insert']}$text';
      return;
    }
    ops.add(<String, Object?>{
      'insert': text,
      if (attrs.isNotEmpty) 'attributes': attrs,
    });
  }

  for (final token in tokens) {
    switch (token) {
      case _Text(:final source):
        add(source);
      case _Code(:final text):
        add(text, const <String, Object?>{kDiaryInlineCode: true});
      case final _Stars stars:
        if (stars.bold.isOdd) bold = !bold;
        if (stars.italic.isOdd) italic = !italic;
        final used = stars.bold * 2 + stars.italic;
        add(stars.source.substring(0, stars.source.length - used));
      case final _Tildes tildes:
        if (tildes.strike.isOdd) strike = !strike;
        final used = tildes.strike * 2;
        add(tildes.source.substring(0, tildes.source.length - used));
      case final _Underscores u:
        for (final action in u.closeActions) {
          switch (action) {
            case _UnderscoreAction.closeBold:
              if (underscoreBoldDepth > 0) underscoreBoldDepth--;
            case _UnderscoreAction.closeItalic:
              if (underscoreItalicDepth > 0) underscoreItalicDepth--;
            case _UnderscoreAction.openBold || _UnderscoreAction.openItalic:
              break;
          }
        }
        if (u.remaining > 0) {
          add('_' * u.remaining);
        }
        for (final action in u.openActions) {
          switch (action) {
            case _UnderscoreAction.openBold:
              underscoreBoldDepth++;
            case _UnderscoreAction.openItalic:
              underscoreItalicDepth++;
            case _UnderscoreAction.closeBold || _UnderscoreAction.closeItalic:
              break;
          }
        }
      case final _Highlight h:
        switch (h.role) {
          case _HighlightRole.open:
            highlightDepth++;
          case _HighlightRole.close:
            if (highlightDepth > 0) highlightDepth--;
          case _HighlightRole.none:
            add(h.source);
        }
      case final _LinkOpen open:
        final partner = open.partner;
        if (partner == null) {
          add(open.source);
        } else {
          links.add(partner.href);
        }
      case final _LinkClose close:
        if (!close.paired) {
          add(close.source);
        } else if (links.isNotEmpty) {
          links.removeLast();
        }
      case final _Tag tag:
        _applyTag(tag, depth, styles);
    }
  }
  return ops;
}

Map<String, Object?> _attrs(Map<String, Object?> op) {
  final attributes = op['attributes'];
  return attributes is Map<String, Object?>
      ? attributes
      : const <String, Object?>{};
}

void _pairToggles(List<_Token> tokens) {
  final stars = tokens.whereType<_Stars>().toList();
  final tildes = tokens.whereType<_Tildes>().toList();
  if (stars.fold(0, (sum, t) => sum + t.bold).isOdd) {
    stars.lastWhere((t) => t.bold > 0).bold--;
  }
  if (stars.fold(0, (sum, t) => sum + t.italic).isOdd) {
    stars.lastWhere((t) => t.italic > 0).italic--;
  }
  if (tildes.fold(0, (sum, t) => sum + t.strike).isOdd) {
    tildes.lastWhere((t) => t.strike > 0).strike--;
  }
}

/// 按开闭栈配对词边界下划线（`_斜体_`、`__粗体__`、`___粗斜体___`），支持嵌套。
void _pairUnderscores(List<_Token> tokens) {
  final openers = <({int index, _Underscores token})>[];
  for (var i = 0; i < tokens.length; i++) {
    final token = tokens[i];
    if (token is! _Underscores) continue;
    if (token.canClose) {
      while (token.remaining > 0 && openers.isNotEmpty) {
        final matchIndex = openers.lastIndexWhere(
          (entry) => entry.token.remaining > 0 && entry.index + 1 < i,
        );
        if (matchIndex < 0) break;
        final opener = openers[matchIndex].token;
        final use = (opener.remaining >= 2 && token.remaining >= 2) ? 2 : 1;
        opener.remaining -= use;
        token.remaining -= use;
        opener.openActions.add(
          use == 2 ? _UnderscoreAction.openBold : _UnderscoreAction.openItalic,
        );
        token.closeActions.add(
          use == 2
              ? _UnderscoreAction.closeBold
              : _UnderscoreAction.closeItalic,
        );
        // 清理夹在该对之间的未闭合开标记，保持严格嵌套。
        if (matchIndex + 1 < openers.length) {
          openers.removeRange(matchIndex + 1, openers.length);
        }
        if (opener.remaining == 0) {
          openers.removeAt(matchIndex);
        }
      }
    }
    if (token.remaining > 0 && token.canOpen) {
      openers.add((index: i, token: token));
    }
  }
}

/// 配对 `==高亮==`（不支持嵌套，要求起止之间有非空内容）。
void _pairHighlights(List<_Token> tokens) {
  int? openIndex;
  _Highlight? openToken;
  for (var i = 0; i < tokens.length; i++) {
    final token = tokens[i];
    if (token is! _Highlight) continue;
    if (openToken != null && token.canClose && openIndex! + 1 < i) {
      openToken.role = _HighlightRole.open;
      token.role = _HighlightRole.close;
      openToken = null;
      openIndex = null;
    } else if (token.canOpen) {
      openToken = token;
      openIndex = i;
    }
  }
}

void _pairLinks(List<_Token> tokens) {
  final stack = <_LinkOpen>[];
  for (final token in tokens) {
    if (token is _LinkOpen) {
      stack.add(token);
    } else if (token is _LinkClose && stack.isNotEmpty) {
      final open = stack.removeLast();
      open.partner = token;
      token.paired = true;
    }
  }
}

void _applyTag(
  _Tag tag,
  Map<String, int> depth,
  List<({String tag, Map<String, Object?> style})> styles,
) {
  final flag = switch (tag.name) {
    'b' || 'strong' => 'b',
    'i' || 'em' => 'i',
    's' || 'del' || 'strike' => 's',
    'u' || 'ins' => 'u',
    'code' => 'code',
    _ => null,
  };
  if (flag != null) {
    final next = (depth[flag] ?? 0) + (tag.closing ? -1 : 1);
    depth[flag] = next < 0 ? 0 : next;
    return;
  }
  if (tag.name == 'br') return;
  if (tag.closing) {
    final index = styles.lastIndexWhere((entry) => entry.tag == tag.name);
    if (index >= 0) styles.removeAt(index);
    return;
  }
  styles.add((tag: tag.name, style: _tagStyle(tag.name, tag.source)));
}

final RegExp _attributePattern = RegExp(
  r'''([a-zA-Z-]+)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'<>/]+))''',
);

Map<String, Object?> _tagStyle(String name, String source) {
  final attributes = <String, String>{
    for (final match in _attributePattern.allMatches(source))
      match.group(1)!.toLowerCase():
          match.group(2) ?? match.group(3) ?? match.group(4) ?? '',
  };
  final result = <String, Object?>{};
  switch (name) {
    case 'sup':
      result[kDiaryInlineScript] = kDiaryScriptSuper;
    case 'sub':
      result[kDiaryInlineScript] = kDiaryScriptSub;
    case 'mark':
      result[kDiaryInlineBackgroundColor] = encodeDiaryColor(
        DiaryColorPreset.yellow.colorFor(DiaryColorTarget.background),
      );
    case 'font':
      if (_parseColor(attributes['color'], DiaryColorTarget.text)
          case final color?) {
        result[kDiaryInlineTextColor] = encodeDiaryColor(color);
      }
  }
  final style = attributes['style'];
  if (style == null) return result;
  for (final declaration in style.split(';')) {
    final colon = declaration.indexOf(':');
    if (colon < 0) continue;
    final property = declaration.substring(0, colon).trim().toLowerCase();
    final value = declaration.substring(colon + 1).trim();
    switch (property) {
      case 'color':
        if (_parseColor(value, DiaryColorTarget.text) case final color?) {
          result[kDiaryInlineTextColor] = encodeDiaryColor(color);
        }
      case 'background-color' || 'background':
        if (_parseColor(value, DiaryColorTarget.background) case final color?) {
          result[kDiaryInlineBackgroundColor] = encodeDiaryColor(color);
        }
      case 'font-size':
        if (_parseSize(value) case final size?) result[kDiaryInlineSize] = size;
      case 'vertical-align':
        switch (value.toLowerCase()) {
          case 'super':
            result[kDiaryInlineScript] = kDiaryScriptSuper;
          case 'sub':
            result[kDiaryInlineScript] = kDiaryScriptSub;
        }
      case 'font-weight':
        if (value == 'bold' || RegExp(r'^[6-9]00$').hasMatch(value)) {
          result[kDiaryInlineBold] = true;
        }
      case 'font-style':
        if (value == 'italic') result[kDiaryInlineItalic] = true;
      case 'text-decoration' || 'text-decoration-line':
        if (value.contains('underline')) {
          result[kDiaryInlineUnderline] = true;
        }
        if (value.contains('line-through')) {
          result[kDiaryInlineStrikethrough] = true;
        }
    }
  }
  return result;
}

Object? _parseSize(String raw) {
  final value = raw.trim().toLowerCase();
  if (aiTemplateSizeTiers.contains(value)) return value;
  if (value == 'x-large' || value == 'xx-large') return 'huge';
  if (value == 'x-small' || value == 'smaller') return 'small';
  if (value == 'larger') return 'large';
  final number = num.tryParse(value);
  if (number == null || !number.isFinite || number <= 0) return null;
  return number == number.truncate() ? number.toInt() : number;
}

final RegExp _hexColor = RegExp(r'^#([0-9a-f]{3}|[0-9a-f]{6}|[0-9a-f]{8})$');
final RegExp _rgbColor = RegExp(
  r'^rgba?\(\s*(\d{1,3})\s*,\s*(\d{1,3})\s*,\s*(\d{1,3})\s*(?:,\s*([\d.]+%?)\s*)?\)$',
);

Color? _parseColor(String? raw, DiaryColorTarget target) {
  if (raw == null) return null;
  final value = raw.trim().toLowerCase();
  for (final preset in DiaryColorPreset.values) {
    if (preset.name == value) return preset.colorFor(target);
  }
  if (value == 'grey') return DiaryColorPreset.gray.colorFor(target);
  final hex = _hexColor.firstMatch(value);
  if (hex != null) {
    var digits = hex.group(1)!;
    if (digits.length == 3) {
      digits = digits.split('').map((d) => '$d$d').join();
    }
    final rgb = int.parse(digits.substring(0, 6), radix: 16);
    final alpha = digits.length == 8
        ? int.parse(digits.substring(6), radix: 16)
        : 0xFF;
    return Color((alpha << 24) | rgb);
  }
  final rgb = _rgbColor.firstMatch(value);
  if (rgb != null) {
    int channel(int group) => int.parse(rgb.group(group)!).clamp(0, 255);
    var alpha = 0xFF;
    final rawAlpha = rgb.group(4);
    if (rawAlpha != null) {
      final number = rawAlpha.endsWith('%')
          ? (double.tryParse(rawAlpha.substring(0, rawAlpha.length - 1)) ??
                    100) /
                100
          : double.tryParse(rawAlpha) ?? 1;
      alpha = (number.clamp(0, 1) * 255).round();
    }
    return Color.fromARGB(alpha, channel(1), channel(2), channel(3));
  }
  return null;
}
