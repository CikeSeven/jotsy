import '../../database/diary_blocks/diary_link_target.dart';
import '../../database/mind_map/mind_map_document.dart';
import '../../database/mind_map/mind_map_rich_text.dart';

/// 导图 ↔ Markdown 大纲（纯函数）。
///
/// 导出：中心主题为一级标题，其余为逐级缩进两格的无序列表；待办写成
/// `- [ ]` / `- [x]`，网址链接写成 `[文字](网址)`（日记链接只留文字，应用外
/// 打不开），备注写成下一行缩进的引用。
/// 导入：标题定层级（只有一个一级标题时它是中心主题），列表按缩进挂在最近的
/// 标题下，普通段落成为最近标题的子主题；`- [ ]` / `- [x]` 还原为待办，
/// `[文字](网址)` 还原为链接。

String mindMapToMarkdown(MindMapDocument document, {String untitled = ''}) {
  final buffer = StringBuffer();
  final root = document.root;
  final title = _formatNodeBody(root);
  buffer
    ..write('# ')
    ..writeln(title.isEmpty ? untitled : title)
    ..writeln();
  void visit(MindMapNode node, int depth) {
    final indent = '  ' * depth;
    final body = _formatNodeBody(node);
    final task = node.isTask ? (node.taskDone ? '[x] ' : '[ ] ') : '';
    buffer.writeln('$indent- $task$body');
    final note = node.note?.trim() ?? '';
    if (note.isNotEmpty) {
      for (final line in note.split('\n')) {
        buffer.writeln('$indent  > ${line.trimRight()}');
      }
    }
    for (final child in node.children) {
      visit(child, depth + 1);
    }
  }

  for (final child in root.children) {
    visit(child, 0);
  }
  return buffer.toString().trimRight();
}

String _line(String text) => text.replaceAll(RegExp(r'\s*\n\s*'), ' ').trim();

/// 把节点的文字与外部链接写出为 Markdown：行内外部链接逐段写成 `[文字](目标)`
/// （内部 `jotsy://` 日记链接只留文字）；没有行内链接时沿用旧版节点级 `href`。
String _formatNodeBody(MindMapNode node) {
  final runs = oneLineMindMapRuns(mindMapRunsOf(node));
  final hasInlineLink = runs.any(
    (run) => (run.marks.href ?? '').trim().isNotEmpty,
  );
  if (hasInlineLink) {
    final out = StringBuffer();
    for (final run in runs) {
      final href = run.marks.href?.trim() ?? '';
      if (href.isNotEmpty && !DiaryLinkTarget.isLink(href)) {
        out.write(_formatMarkdownLink(run.text, href));
      } else {
        out.write(run.text);
      }
    }
    return out.toString();
  }
  final text = _line(node.text);
  final href = node.href?.trim() ?? '';
  if (href.isNotEmpty && !DiaryLinkTarget.isLink(href)) {
    return _formatMarkdownLink(text.isEmpty ? href : text, href);
  }
  return text;
}

/// 写出 Markdown 链接：标签中的方括号与反斜杠转义；目标地址含括号、空白或
/// 尖括号时包成 CommonMark `<目标>` 语法，确保回读与外部渲染器都不在括号处截断。
String _formatMarkdownLink(String label, String href) {
  final escapedLabel = label
      .replaceAll(r'\', r'\\')
      .replaceAll('[', r'\[')
      .replaceAll(']', r'\]');
  return '[$escapedLabel](${_formatLinkDestination(href)})';
}

String _formatLinkDestination(String href) {
  if (!RegExp(r'[\s()<>\\]').hasMatch(href)) return href;
  final safe = href
      .replaceAll(r'\', r'\\')
      .replaceAll('<', '%3C')
      .replaceAll('>', '%3E')
      .replaceAll(RegExp(r'[\r\n]'), '');
  return '<$safe>';
}

final RegExp _heading = RegExp(r'^(#{1,6})\s+(.*)$');
final RegExp _bullet = RegExp(r'^(\s*)(?:[-*+]|\d+[.)])\s+(.*)$');
final RegExp _task = RegExp(r'^\[( |x|X)\]\s+(.*)$');
final RegExp _inlineCodeOrBold = RegExp(r'\*\*|__|`');
final RegExp _escapedBracket = RegExp(r'\\([\[\]\\])');

/// 与链接对话框一致的外部链接协议白名单；跳过内部 `jotsy://` 与非链接文本。
const Set<String> _allowedLinkSchemes = <String>{
  'http',
  'https',
  'mailto',
  'tel',
};

/// 解析 Markdown 大纲；没有任何文字时为 null。[fallbackTitle] 为没有唯一
/// 一级标题时中心主题的文字（通常是文件名）。
MindMapNode? mindMapFromMarkdown(String markdown, {String fallbackTitle = ''}) {
  final lines = markdown
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n')
      .split('\n');
  final headings = <int>[
    for (final line in lines)
      if (_heading.firstMatch(line) case final match?) match.group(1)!.length,
  ];
  final topLevel = headings.isEmpty
      ? 0
      : headings.reduce((a, b) => a < b ? a : b);
  final singleTop = headings.where((level) => level == topLevel).length == 1;
  var counter = 0;
  _Draft draft(String text) => _Draft('m${counter++}', text);
  final root = draft(fallbackTitle);
  // 标题栈：(层级, 节点)；层级 0 为中心主题。
  final headingStack = <(int, _Draft)>[(0, root)];
  // 当前标题下的列表栈：(缩进, 节点)。
  final listStack = <(int, _Draft)>[];
  var rootFromHeading = false;
  var inFence = false;

  for (final raw in lines) {
    if (raw.trimLeft().startsWith('```')) {
      inFence = !inFence;
      continue;
    }
    if (inFence || raw.trim().isEmpty) continue;
    final heading = _heading.firstMatch(raw);
    if (heading != null) {
      final level = heading.group(1)!.length;
      final text = heading.group(2)!.trim();
      listStack.clear();
      if (singleTop && level == topLevel && !rootFromHeading) {
        _withInline(root, text, allowTask: false);
        rootFromHeading = true;
        continue;
      }
      final depth = level - topLevel + (singleTop ? 0 : 1);
      while (headingStack.length > 1 && headingStack.last.$1 >= depth) {
        headingStack.removeLast();
      }
      final node = _withInline(draft(''), text, allowTask: false);
      headingStack.last.$2.children.add(node);
      headingStack.add((depth, node));
      continue;
    }
    final quote = raw.trimLeft();
    if (quote.startsWith('>')) {
      // 引用跟在一个主题后面：作为它的备注。
      final target = listStack.isNotEmpty
          ? listStack.last.$2
          : headingStack.last.$2;
      final line = quote.substring(1).trim();
      target.note = target.note == null ? line : '${target.note}\n$line';
      continue;
    }
    final bullet = _bullet.firstMatch(raw);
    final parentHeading = headingStack.last.$2;
    if (bullet != null) {
      final indent = bullet.group(1)!.replaceAll('\t', '  ').length;
      final node = _withInline(draft(''), bullet.group(2)!.trim());
      while (listStack.isNotEmpty && listStack.last.$1 >= indent) {
        listStack.removeLast();
      }
      (listStack.isEmpty ? parentHeading : listStack.last.$2).children.add(
        node,
      );
      listStack.add((indent, node));
      continue;
    }
    listStack.clear();
    parentHeading.children.add(_withInline(draft(''), raw.trim()));
  }
  if (root.text.trim().isEmpty &&
      root.children.isEmpty &&
      (root.href ?? '').trim().isEmpty) {
    return null;
  }
  return root.build();
}

_Draft _withInline(_Draft node, String text, {bool allowTask = true}) {
  var body = text;
  if (allowTask) {
    final task = _task.firstMatch(body);
    if (task != null) {
      node.done = task.group(1)!.toLowerCase() == 'x';
      body = task.group(2)!;
    }
  }
  final matches = _scanMarkdownLinks(body);
  if (matches.length == 1 &&
      matches.single.start == 0 &&
      matches.single.end == body.length) {
    final only = matches.single;
    node.href = only.href;
    node.text = only.label.replaceAll(_inlineCodeOrBold, '');
    return node;
  }
  if (matches.isNotEmpty) {
    final runs = <InlineTextRun>[];
    var cursor = 0;
    for (final match in matches) {
      if (match.start > cursor) {
        final plain = body
            .substring(cursor, match.start)
            .replaceAll(_inlineCodeOrBold, '');
        if (plain.isNotEmpty) runs.add(InlineTextRun(plain));
      }
      final label = match.label.replaceAll(_inlineCodeOrBold, '');
      if (label.isNotEmpty) {
        runs.add(InlineTextRun(label, InlineTextMarks(href: match.href)));
      }
      cursor = match.end;
    }
    if (cursor < body.length) {
      final tail = body.substring(cursor).replaceAll(_inlineCodeOrBold, '');
      if (tail.isNotEmpty) runs.add(InlineTextRun(tail));
    }
    node.text = inlineRunsText(runs);
    node.delta = encodeInlineDelta(runs);
    return node;
  }
  node.text = body.replaceAll(_inlineCodeOrBold, '');
  return node;
}

typedef _MarkdownLinkMatch = ({int start, int end, String label, String href});

/// 扫描行内所有合法的 Markdown 外部链接：支持 `<目标>` 尖括号、成对括号与
/// `\( \)` 转义，以及链接对话框接受的全部协议（http / https / mailto / tel）。
List<_MarkdownLinkMatch> _scanMarkdownLinks(String body) {
  final out = <_MarkdownLinkMatch>[];
  var i = 0;
  while (i < body.length) {
    if (body[i] == r'\') {
      i += 2;
      continue;
    }
    if (body[i] != '[') {
      i++;
      continue;
    }
    final closeBracket = _findClosingBracket(body, i + 1);
    if (closeBracket < 0 ||
        closeBracket + 1 >= body.length ||
        body[closeBracket + 1] != '(') {
      i++;
      continue;
    }
    final dest = _parseLinkDestination(body, closeBracket + 1);
    if (dest == null || !_isAllowedLinkHref(dest.href)) {
      i++;
      continue;
    }
    final label = body
        .substring(i + 1, closeBracket)
        .replaceAllMapped(_escapedBracket, (m) => m.group(1)!);
    out.add((start: i, end: dest.end, label: label, href: dest.href));
    i = dest.end;
  }
  return out;
}

int _findClosingBracket(String body, int from) {
  var depth = 0;
  for (var i = from; i < body.length; i++) {
    final ch = body[i];
    if (ch == r'\') {
      i++;
      continue;
    }
    if (ch == '[') {
      depth++;
    } else if (ch == ']') {
      if (depth == 0) return i;
      depth--;
    }
  }
  return -1;
}

({String href, int end})? _parseLinkDestination(String body, int openParen) {
  var p = openParen + 1;
  while (p < body.length && (body[p] == ' ' || body[p] == '\t')) {
    p++;
  }
  if (p >= body.length) return null;

  if (body[p] == '<') {
    var gt = -1;
    for (var i = p + 1; i < body.length; i++) {
      final ch = body[i];
      if (ch == r'\') {
        i++;
        continue;
      }
      if (ch == '<' || ch == '\n' || ch == '\r') return null;
      if (ch == '>') {
        gt = i;
        break;
      }
    }
    if (gt < 0) return null;
    final closeParen = _findCloseParenAfterDest(body, gt + 1);
    if (closeParen < 0) return null;
    final href = body
        .substring(p + 1, gt)
        .replaceAllMapped(RegExp(r'\\([<>\\])'), (m) => m.group(1)!)
        .trim();
    return (href: href, end: closeParen + 1);
  }

  var destEnd = p;
  var depth = 0;
  var closeParen = -1;
  while (destEnd < body.length) {
    final ch = body[destEnd];
    if (ch == r'\' && destEnd + 1 < body.length) {
      destEnd += 2;
      continue;
    }
    if (ch == '(') {
      depth++;
      destEnd++;
      continue;
    }
    if (ch == ')') {
      if (depth == 0) {
        closeParen = destEnd;
        break;
      }
      depth--;
      destEnd++;
      continue;
    }
    if (ch == ' ' || ch == '\t') {
      if (depth != 0) return null;
      break;
    }
    if (ch == '\n' || ch == '\r') return null;
    destEnd++;
  }
  if (destEnd == p) return null;
  if (closeParen < 0) {
    closeParen = _findCloseParenAfterDest(body, destEnd);
    if (closeParen < 0) return null;
  }
  final href = body
      .substring(p, destEnd)
      .replaceAllMapped(RegExp(r'\\([()\\])'), (m) => m.group(1)!)
      .trim();
  return (href: href, end: closeParen + 1);
}

int _findCloseParenAfterDest(String body, int from) {
  var p = from;
  while (p < body.length && (body[p] == ' ' || body[p] == '\t')) {
    p++;
  }
  if (p >= body.length) return -1;
  if (body[p] == ')') return p;
  // 可选的 Markdown 链接标题："title" 或 'title'。
  final quote = body[p];
  if (quote != '"' && quote != "'") return -1;
  p++;
  while (p < body.length) {
    final ch = body[p];
    if (ch == r'\') {
      p += 2;
      continue;
    }
    if (ch == quote) {
      p++;
      break;
    }
    p++;
  }
  while (p < body.length && (body[p] == ' ' || body[p] == '\t')) {
    p++;
  }
  return p < body.length && body[p] == ')' ? p : -1;
}

bool _isAllowedLinkHref(String href) {
  if (href.isEmpty || DiaryLinkTarget.isLink(href)) return false;
  final uri = Uri.tryParse(href);
  if (uri == null || !uri.hasScheme) return false;
  return _allowedLinkSchemes.contains(uri.scheme.toLowerCase());
}

final class _Draft {
  _Draft(this.id, this.text);

  final String id;
  String text;
  List<Map<String, Object?>>? delta;
  String? note;
  String? href;
  bool? done;
  final List<_Draft> children = <_Draft>[];

  MindMapNode build() => MindMapNode(
    id: id,
    text: text,
    delta: delta,
    note: note,
    href: href,
    task: done == null ? null : <String, Object?>{'done': done},
    children: <MindMapNode>[for (final child in children) child.build()],
  );
}
