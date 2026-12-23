// Dart 源码扫描辅助，供 `text_selection_menu_source_test.dart` 检查输入框与
// 选区工具栏约束：
// - 输入：单份 Dart 源码文本与标准化路径；
// - 输出：屏蔽注释/字符串后的源码、构造调用计数以及漏传 `contextMenuBuilder`
//   的条目列表；
// - 副作用：无（纯字符串扫描，不修改文件）。

// 前面不能是标识符字符或 `.`：排除 `TextFieldTapRegion`、
// `MyTextField(`、`foo.TextField(` 这类其他用法。
final _textInputConstructor = RegExp(
  r'(?<![A-Za-z0-9_$.])'
  r'(TextField|TextFormField|SelectableText\.rich|SelectableText|SearchBar)'
  r'\s*\(',
);

final _caseKeyword = RegExp(r'(?<![A-Za-z0-9_$.])case(?![A-Za-z0-9_$])');
final _switchKeyword = RegExp(r'(?<![A-Za-z0-9_$.])switch(?![A-Za-z0-9_$])');
final _declKeyword = RegExp(
  r'(?<![A-Za-z0-9_$.])(?:final|var)(?![A-Za-z0-9_$])',
);
final _labelStart = RegExp(r'[A-Za-z_$][A-Za-z0-9_$]*\s*:');

const _nonTypeKeywords = <String>{
  'case',
  'const',
  'else',
  'final',
  'for',
  'if',
  'return',
  'switch',
  'var',
  'when',
  'while',
};

typedef _Range = ({int start, int end});

/// 扫描 [source] 中真正的文本输入组件构造调用，跳过 Dart 3 模式位置里的
/// 对象模式（如 `switch` 表达式里的 `TextField()`），返回调用数与漏传
/// `contextMenuBuilder` 的位置。
({int calls, List<String> offenders}) findMissingContextMenuBuilders(
  String source,
  String path,
) {
  final code = maskDartCommentsAndStrings(source);
  final patternRanges = _patternRanges(code);
  final offenders = <String>[];
  var calls = 0;
  for (final match in _textInputConstructor.allMatches(code)) {
    if (patternRanges.any(
      (r) => match.start >= r.start && match.start < r.end,
    )) {
      continue;
    }
    calls++;
    final open = match.end - 1;
    final close = _matchingClose(code, open);
    final args = code.substring(open + 1, close);
    if (!RegExp(r'\bcontextMenuBuilder\s*:').hasMatch(args)) {
      final line = lineOfOffset(source, match.start);
      offenders.add('$path:$line ${match.group(1)} without contextMenuBuilder');
    }
  }
  return (calls: calls, offenders: offenders);
}

int lineOfOffset(String source, int offset) =>
    '\n'.allMatches(source.substring(0, offset)).length + 1;

/// 把注释与字符串内容换成空格（保留换行与长度，偏移和行号不变）。
///
/// 字符串里的插值 `${...}` 一并抹掉：插值里的括号本就成对，不影响配对；
/// 只是插值里若再写字符串引号会提前结束，项目里的输入框参数没有这种写法。
String maskDartCommentsAndStrings(String source) {
  final out = source.split('');
  void blank(int from, int to) {
    for (var k = from; k < to && k < out.length; k++) {
      if (out[k] != '\n') out[k] = ' ';
    }
  }

  var i = 0;
  final n = source.length;
  while (i < n) {
    if (source.startsWith('//', i)) {
      final end = source.indexOf('\n', i);
      final to = end < 0 ? n : end;
      blank(i, to);
      i = to;
      continue;
    }
    if (source.startsWith('/*', i)) {
      final end = source.indexOf('*/', i + 2);
      final to = end < 0 ? n : end + 2;
      blank(i, to);
      i = to;
      continue;
    }
    final char = source[i];
    if (char == "'" || char == '"') {
      final raw = i > 0 && source[i - 1] == 'r';
      final quote = source.startsWith(char * 3, i) ? char * 3 : char;
      var j = i + quote.length;
      while (j < n && !source.startsWith(quote, j)) {
        j += (!raw && source[j] == r'\') ? 2 : 1;
      }
      blank(i + quote.length, j);
      i = j + quote.length;
      continue;
    }
    i++;
  }
  return out.join();
}

/// 收集源码中 Dart 3 模式所占的区间，覆盖：
/// 1. `switch` 语句的 `case` 与 `if-case`；
/// 2. `switch` 表达式各分支 `=>` / `when` 之前的模式部分；
/// 3. `(final|var) <pattern> (= | in)` 模式变量声明与 `for-in` 模式。
List<_Range> _patternRanges(String code) {
  final ranges = <_Range>[];
  _collectCasePatterns(code, ranges);
  _collectSwitchExpressionPatterns(code, ranges);
  _collectDeclarationPatterns(code, ranges);
  return ranges;
}

void _collectCasePatterns(String code, List<_Range> ranges) {
  for (final match in _caseKeyword.allMatches(code)) {
    var depth = 0;
    var i = match.end;
    while (i < code.length) {
      final delta = _bracketDelta(code[i]);
      if (delta != 0) {
        depth += delta;
        if (depth < 0) break;
      } else if (depth == 0 &&
          (code[i] == ':' ||
              code[i] == ';' ||
              _startsWithKeyword(code, i, 'when'))) {
        break;
      }
      i++;
    }
    ranges.add((start: match.end, end: i));
  }
}

void _collectSwitchExpressionPatterns(String code, List<_Range> ranges) {
  for (final match in _switchKeyword.allMatches(code)) {
    final openParen = _skipWhitespace(code, match.end);
    if (openParen >= code.length || code[openParen] != '(') continue;
    final openBrace = _skipWhitespace(
      code,
      _matchingClose(code, openParen) + 1,
    );
    if (openBrace >= code.length || code[openBrace] != '{') continue;
    final closeBrace = _matchingClose(code, openBrace);
    final bodyStart = _skipWhitespace(code, openBrace + 1, closeBrace);
    if (bodyStart >= closeBrace) continue;
    // switch 语句必以 `case`、`default` 或标签 `label:` 开头，其 `case` 模式
    // 已由 `_collectCasePatterns` 收集，这里只扫 switch 表达式。
    if (_startsWithKeyword(code, bodyStart, 'case') ||
        _startsWithKeyword(code, bodyStart, 'default') ||
        _labelStart.matchAsPrefix(code, bodyStart) != null) {
      continue;
    }

    var depth = 0;
    var inPattern = true;
    var armStart = bodyStart;
    for (var i = bodyStart; i < closeBrace; i++) {
      final delta = _bracketDelta(code[i]);
      if (delta != 0) {
        depth += delta;
        continue;
      }
      if (depth != 0) continue;
      if (code[i] == '<') {
        final angleEnd = _typeArgumentListEnd(code, i, closeBrace);
        if (angleEnd != null) {
          i = angleEnd;
          continue;
        }
      }
      if (inPattern) {
        if (_startsWithKeyword(code, i, 'when')) {
          ranges.add((start: armStart, end: i));
          inPattern = false;
          i += 3;
        } else if (code.startsWith('=>', i)) {
          ranges.add((start: armStart, end: i));
          inPattern = false;
          i += 1;
        }
      } else if (code[i] == ',') {
        inPattern = true;
        armStart = i + 1;
      }
    }
  }
}

void _collectDeclarationPatterns(String code, List<_Range> ranges) {
  for (final match in _declKeyword.allMatches(code)) {
    final start = _skipWhitespace(code, match.end);
    // 跳过 `final class` / `final mixin class` 类修饰符，避免把整个类体扫进来。
    if (_startsWithKeyword(code, start, 'class') ||
        _startsWithKeyword(code, start, 'mixin')) {
      continue;
    }
    var depth = 0;
    for (var i = start; i < code.length; i++) {
      final delta = _bracketDelta(code[i]);
      if (delta != 0) {
        depth += delta;
        if (depth < 0) break;
        continue;
      }
      if (depth != 0) continue;
      if (code[i] == '<') {
        final angleEnd = _typeArgumentListEnd(code, i, code.length);
        if (angleEnd != null) {
          i = angleEnd;
          continue;
        }
      }
      if (code[i] == ';' ||
          code[i] == ',' ||
          code[i] == ':' ||
          code.startsWith('=>', i) ||
          _startsWithKeyword(code, i, 'when')) {
        break;
      }
      if ((code[i] == '=' && !code.startsWith('==', i)) ||
          _startsWithKeyword(code, i, 'in')) {
        ranges.add((start: start, end: i));
        break;
      }
    }
  }
}

/// 若 [openAngle] 处的 `<` 打开的是一段泛型实参列表（如 `<String, int>`），
/// 返回对应 `>` 的下标；否则返回 null（例如比较运算 `a < b`）。
int? _typeArgumentListEnd(String code, int openAngle, int limit) {
  if (openAngle + 1 >= limit) return null;
  if (code[openAngle + 1] == '<' || code[openAngle + 1] == '=') return null;

  var angleDepth = 1;
  var expectType = true;
  var identCount = 0;
  for (var i = openAngle + 1; i < limit; i++) {
    final char = code[i];
    if (_isWhitespace(char)) continue;
    if (char == '<') {
      if (expectType) return null;
      angleDepth++;
      expectType = true;
      identCount = 0;
    } else if (char == '>') {
      // 禁止空尖括号与尾逗号 `<A, >`，同时排除 `a < b,\n > 0` 跨分支误配对。
      if (expectType) return null;
      if (--angleDepth == 0) return i;
      expectType = false;
      identCount = 1;
    } else if (char == ',') {
      if (expectType) return null;
      expectType = true;
      identCount = 0;
    } else if (char == '(') {
      final close = _matchingClose(code, i);
      if (close >= limit) return null;
      expectType = false;
      identCount = 1;
      i = close;
    } else if (char == '.' || char == '?') {
      if (expectType) return null;
      if (char == '.') {
        expectType = true;
        identCount = 0;
      }
    } else if (_isIdentChar(char)) {
      final wordStart = i;
      while (i + 1 < limit && _isIdentChar(code[i + 1])) {
        i++;
      }
      final word = code.substring(wordStart, i + 1);
      if ((identCount > 0 && word != 'Function') ||
          _nonTypeKeywords.contains(word)) {
        return null;
      }
      expectType = false;
      identCount++;
    } else {
      return null;
    }
  }
  return null;
}

int _bracketDelta(String char) => switch (char) {
  '(' || '[' || '{' => 1,
  ')' || ']' || '}' => -1,
  _ => 0,
};

/// 从 [open]（一个左括号）开始找配对的右括号；三种括号一起计数。
int _matchingClose(String code, int open) {
  var depth = 0;
  for (var i = open; i < code.length; i++) {
    depth += _bracketDelta(code[i]);
    if (depth == 0) return i;
  }
  return code.length;
}

bool _isIdentChar(String char) {
  final u = char.codeUnitAt(0);
  return (u >= 65 && u <= 90) ||
      (u >= 97 && u <= 122) ||
      (u >= 48 && u <= 57) ||
      u == 95 ||
      u == 36;
}

bool _isWhitespace(String char) =>
    char == ' ' || char == '\t' || char == '\n' || char == '\r';

int _skipWhitespace(String code, int index, [int? limit]) {
  final end = limit ?? code.length;
  var i = index;
  while (i < end && _isWhitespace(code[i])) {
    i++;
  }
  return i;
}

bool _startsWithKeyword(String code, int index, String keyword) {
  if (!code.startsWith(keyword, index)) return false;
  if (index > 0) {
    final prev = code[index - 1];
    if (_isIdentChar(prev) || prev == '.') return false;
  }
  final after = index + keyword.length;
  return after >= code.length || !_isIdentChar(code[after]);
}
