import 'package:appflowy_editor/appflowy_editor.dart' as af;

import '../../../core/database/diary_blocks/diary_blocks_schema.dart';
import '../../../core/database/diary_blocks/diary_link_target.dart';
import 'diary_editor_controller.dart';
import 'diary_editor_insert.dart';
import 'diary_table_editing.dart';

/// 日记链接在正文里的写入：行内链接（`href` 为内部地址）与卡片块
/// （[kDiaryBlockLinkCard]）。每个函数一次事务、一步撤销；只读正文不改。

/// 在 [at] 处写入带日记链接的 [label]，光标停在它后面。
///
/// 链接后接着打字不会延长链接：上游只把 `supportSliced` 里的行内属性带给
/// 新字，`href` 不在其中。
void insertDiaryInlineLink(
  DiaryEditorController controller,
  af.Position at,
  DiaryLinkTarget target,
  String label,
) {
  if (controller.readOnly || controller.isDisposed) return;
  final node = controller.document.nodeAtPath(at.path);
  final delta = node?.delta;
  final text = diaryLinkSingleLine(label);
  if (node == null || delta == null || text.isEmpty) return;
  final offset = at.offset.clamp(0, delta.length);
  final transaction = controller.state.transaction
    ..insertText(
      node,
      offset,
      text,
      attributes: {kDiaryInlineHref: target.toHref()},
    )
    ..afterSelection = af.Selection.collapsed(
      af.Position(path: node.path, offset: offset + text.length),
    );
  controller.apply(transaction);
}

/// 在光标处插入日记链接卡片（[insertDiaryEditorNodes] 的口径：光标所在的
/// 空段落被卡片取代，否则插在后面；格子里插到表格后面），光标落到卡片后
/// 的段落。[title] 为标题快照。
void insertDiaryLinkCard(
  DiaryEditorController controller,
  DiaryLinkTarget target,
  String title,
) {
  insertDiaryEditorNodes(
    controller: controller,
    nodes: [
      af.Node(
        type: kDiaryBlockLinkCard,
        attributes: diaryLinkCardData(target, title),
      ),
    ],
  );
}

/// 链接对话框选定日记链接后写入：恢复打开对话框前的 [selection]；选中了
/// 文字时给它加链接，折叠时在光标处写入 [label]。
void applyDiaryLinkToSelection(
  DiaryEditorController controller,
  af.Selection selection,
  DiaryLinkTarget target,
  String label,
) {
  if (controller.readOnly || controller.isDisposed) return;
  controller.select(selection);
  if (selection.isCollapsed) {
    insertDiaryInlineLink(controller, selection.end, target, label);
  } else {
    controller.format(kDiaryInlineHref, target.toHref());
  }
}

/// 选区或光标命中的整段行内日记链接。
typedef DiaryInlineLinkMatch = ({
  af.Node node,
  af.Selection range,
  DiaryLinkTarget target,
  String text,
});

/// 把卡片换成一段只有链接文字的段落（文字取标题快照，没有时用 [fallback]）。
void convertDiaryLinkCardToInline(
  DiaryEditorController controller,
  af.Node card, {
  required String fallback,
}) {
  if (controller.readOnly || controller.isDisposed) return;
  final target = diaryLinkCardTarget(card.attributes);
  if (target == null || card.parent == null) return;
  final text =
      diaryLinkCardTitle(card.attributes) ?? diaryLinkSingleLine(fallback);
  if (text.isEmpty) return;
  final paragraph = af.paragraphNode(
    delta: af.Delta()
      ..insert(text, attributes: {kDiaryInlineHref: target.toHref()}),
  );
  final path = card.path;
  // 先插后删（同 insertDiaryEditorNodes）：原卡片的删除路径随插入后移。
  final transaction = controller.state.transaction
    ..insertNode(path, paragraph)
    ..deleteNode(card)
    ..afterSelection = af.Selection.collapsed(
      af.Position(path: path, offset: text.length),
    );
  controller.apply(transaction);
}

/// 选区或光标命中的行内日记链接（不含普通网址）；跨块选区或选区里混有
/// 普通文字 / 不同链接时为 null。非折叠选区也会扩成整段连续链接，避免
/// 长按只选中链接里一个词时转换后留下残缺片段。
DiaryInlineLinkMatch? diaryInlineLinkAtSelection(
  DiaryEditorController controller,
) {
  final selection = controller.selection?.normalized;
  if (selection == null || !selection.isSingle) return null;
  final node = controller.document.nodeAtPath(selection.end.path);
  final delta = node?.delta;
  if (node == null || delta == null) return null;
  final ({af.Selection range, String href})? hit;
  if (selection.isCollapsed) {
    hit = diaryLinkRangeAt(node, selection.end.offset);
  } else {
    final href = controller.selectionAttributes[kDiaryInlineHref];
    if (href is! String || href.isEmpty) return null;
    final candidate = diaryLinkRangeAt(node, selection.end.offset);
    hit = candidate != null && candidate.href == href ? candidate : null;
  }
  if (hit == null) return null;
  final target = DiaryLinkTarget.tryParse(hit.href);
  if (target == null) return null;
  final start = hit.range.start.offset.clamp(0, delta.length);
  final end = hit.range.end.offset.clamp(start, delta.length);
  if (start >= end) return null;
  return (
    node: node,
    range: af.Selection.single(
      path: node.path,
      startOffset: start,
      endOffset: end,
    ),
    target: target,
    text: delta.toPlainText().substring(start, end),
  );
}

/// 当前选区或光标处是否有一段可转为卡片的行内日记链接（须为写日记编辑态、
/// 不在表格格子里；日记本功能关闭时跳过日记本链接）。
DiaryInlineLinkMatch? convertibleDiaryInlineLinkAtSelection(
  DiaryEditorController controller, {
  required bool notebooksEnabled,
}) {
  if (controller.readOnly ||
      controller.isDisposed ||
      controller.linkSource == null) {
    return null;
  }
  final match = diaryInlineLinkAtSelection(controller);
  if (match == null || diaryTableOf(match.node) != null) return null;
  if (match.target.kind == DiaryLinkKind.notebook && !notebooksEnabled) {
    return null;
  }
  return match;
}

/// 把行内日记链接整段换成日记链接卡片（一次事务、一步撤销）：
/// - 链接独占整块时用卡片取代该块，原有子块提到卡片后面；只在同级没有
///   后续块时补一个空段落，避免在链接与卡片间来回转换时越转越多空行；
/// - 链接在块开头时原块保留后半段，卡片插在它前面；
/// - 链接在块末尾或中间时原块保留前半段，卡片插在后面，有后半段则续接
///   同类型块（同 [insertDiaryEditorNodes]）。
/// 表格格子里不转换，返回 false。
bool convertDiaryInlineLinkToCard(
  DiaryEditorController controller, {
  DiaryInlineLinkMatch? match,
  required String fallback,
}) {
  if (controller.readOnly || controller.isDisposed) return false;
  final resolved = match ?? diaryInlineLinkAtSelection(controller);
  if (resolved == null) return false;
  final node = resolved.node;
  final delta = node.delta;
  if (node.parent == null || delta == null || diaryTableOf(node) != null) {
    return false;
  }
  final start = resolved.range.start.offset.clamp(0, delta.length);
  final end = resolved.range.end.offset.clamp(start, delta.length);
  if (start >= end) return false;
  final text = diaryLinkSingleLine(resolved.text);
  final title = text.isNotEmpty ? text : diaryLinkSingleLine(fallback);
  final card = af.Node(
    type: kDiaryBlockLinkCard,
    attributes: diaryLinkCardData(resolved.target, title),
  );
  final before = delta.slice(0, start);
  final after = delta.slice(end);
  final path = node.path;
  final transaction = controller.state.transaction;
  if (before.isEmpty && after.isEmpty) {
    // 卡片是不挂子块的嵌入块：原块若有子块，依次提到卡片后面。
    final children = [for (final child in node.children) child.deepCopy()];
    final needsTrailing = node.next == null && children.isEmpty;
    transaction
      ..insertNodes(path, [
        card,
        ...children,
        if (needsTrailing) af.paragraphNode(),
      ], deepCopy: false)
      ..deleteNode(node)
      ..afterSelection = af.Selection.collapsed(
        needsTrailing
            ? af.Position(path: path.next)
            : af.Position(path: path, offset: 1),
      );
  } else if (before.isEmpty) {
    transaction
      ..updateNode(node, {kDiaryBlockDeltaKey: after.toJson()})
      ..insertNode(path, card)
      ..afterSelection = af.Selection.collapsed(af.Position(path: path.next));
  } else if (after.isEmpty) {
    final needsTrailing = node.next == null;
    transaction
      ..updateNode(node, {kDiaryBlockDeltaKey: before.toJson()})
      ..insertNodes(path.next, [card, if (needsTrailing) af.paragraphNode()])
      ..afterSelection = af.Selection.collapsed(
        needsTrailing
            ? af.Position(path: path.next.next)
            : af.Position(path: path.next, offset: 1),
      );
  } else {
    final afterNode = node.copyWith(
      attributes: {...node.attributes, kDiaryBlockDeltaKey: after.toJson()},
      children: const [],
    );
    transaction
      ..updateNode(node, {kDiaryBlockDeltaKey: before.toJson()})
      ..insertNodes(path.next, [card, afterNode])
      ..afterSelection = af.Selection.collapsed(
        af.Position(path: path.next.next),
      );
  }
  controller.apply(transaction);
  return true;
}

/// 删除卡片，光标落到前一个文字块末尾或后一个文字块开头（都不是文字块时
/// 不设选区）。
void deleteDiaryLinkCard(DiaryEditorController controller, af.Node card) {
  if (controller.readOnly || controller.isDisposed || card.parent == null) {
    return;
  }
  final previous = card.previous;
  final next = card.next;
  final transaction = controller.state.transaction..deleteNode(card);
  if (previous?.delta case final delta?) {
    transaction.afterSelection = af.Selection.collapsed(
      af.Position(path: previous!.path, offset: delta.length),
    );
  } else if (next?.delta != null) {
    // 删掉卡片后，后一块挪到卡片原来的路径。
    transaction.afterSelection = af.Selection.collapsed(
      af.Position(path: card.path),
    );
  }
  controller.apply(transaction);
}

/// 选区或光标所在的链接地址（网址与日记链接都算）：选中文字全在同一个
/// 链接里，或折叠光标在一段链接里或紧挨着它（见 [diaryLinkRangeAtCaret]）。
/// 不是链接时为 null。
String? diaryLinkHrefAtSelection(DiaryEditorController controller) {
  final selection = controller.selection?.normalized;
  if (selection == null) return null;
  if (!selection.isCollapsed) {
    final href = controller.selectionAttributes[kDiaryInlineHref];
    return href is String && href.isNotEmpty ? href : null;
  }
  return diaryLinkRangeAtCaret(controller)?.href;
}

/// 选区所在的日记链接：选中文字全在同一个日记链接里，或折叠光标在一段
/// 日记链接里或紧挨着它（见 [diaryLinkRangeAtCaret]）。不是日记链接时为 null。
DiaryLinkTarget? diaryLinkTargetAtSelection(DiaryEditorController controller) =>
    DiaryLinkTarget.tryParse(diaryLinkHrefAtSelection(controller));

/// 折叠光标所在或紧挨着的那段链接（同一个 `href` 的连续文字，网址与日记
/// 链接都算）：返回整段的选区与地址；光标不挨着链接时为 null。前后各有
/// 一段时取光标前面那段（刚打完的链接）。
///
/// 为什么不看 `selectionAttributes`：折叠光标前一个字带 `supportSliced` 以外
/// 的属性（`href` 就是）时，上游整组不返回。
({af.Selection range, String href})? diaryLinkRangeAtCaret(
  DiaryEditorController controller,
) {
  final selection = controller.selection?.normalized;
  if (selection == null || !selection.isCollapsed) return null;
  final node = controller.document.nodeAtPath(selection.end.path);
  return node == null ? null : diaryLinkRangeAt(node, selection.end.offset);
}

/// 文字块 [node] 里 [offset] 处或紧挨着的那段链接，口径同
/// [diaryLinkRangeAtCaret]（点按链接时也用它选中整段：一段链接里有加粗等
/// 格式不同的片段时，上游只给被点的那一片）。
({af.Selection range, String href})? diaryLinkRangeAt(
  af.Node node,
  int offset,
) {
  final delta = node.delta;
  if (delta == null) return null;
  // 相邻且 href 相同的片段（加粗等其他属性不同）并成一段。
  final runs = <(int, int, String)>[];
  var position = 0;
  for (final op in delta) {
    final length = op.length;
    final href = op.attributes?[kDiaryInlineHref];
    if (href is String && href.isNotEmpty) {
      final last = runs.isEmpty ? null : runs.last;
      if (last != null && last.$2 == position && last.$3 == href) {
        runs[runs.length - 1] = (last.$1, position + length, href);
      } else {
        runs.add((position, position + length, href));
      }
    }
    position += length;
  }
  (int, int, String)? hit;
  for (final run in runs) {
    if (run.$1 < offset && offset <= run.$2) {
      hit = run;
      break;
    }
    if (run.$1 == offset) hit ??= run;
  }
  if (hit == null) return null;
  return (
    range: af.Selection.single(
      path: node.path,
      startOffset: hit.$1,
      endOffset: hit.$2,
    ),
    href: hit.$3,
  );
}

/// 链接文字压成一行：换行连同两侧空白压成一个空格，去掉首尾空白（正文
/// 与留言写入日记链接时共用）。
String diaryLinkSingleLine(String value) =>
    value.replaceAll(RegExp(r'\s*[\r\n]+\s*'), ' ').trim();
