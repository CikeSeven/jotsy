import 'package:appflowy_editor/appflowy_editor.dart' as af;

import 'diary_embed_editing.dart';
import 'diary_table_selection.dart';

/// 嵌入块（含并排小图）的选区规整与范围删除。
///
/// 为什么需要：
/// - AppFlowy 按路径闭区间取选区节点（`getNodesInSelection`），不会排除落在
///   嵌入块外侧间隙的端点（如起点在 A 右侧 `A:1`、或终点在 B 左侧 `B:0`），
///   导致复制、剪切与删除把未覆盖的相邻图片一起带走；
/// - 上游 `EditorState.deleteSelection` 在多块选区首块或末块没有 `delta` 时
///   会调用 `deleteText` 触发断言或漏删块，也会把 `selection.length`（跨块时
///   为 `endIndex - startIndex`，可能为负）传给首段文字删除。
///
/// 输入：[af.EditorState] 与原始选区；输出：规整后的有效选区或是否已完成删除；
/// 副作用：[deleteDiaryEmbedSelection] 通过单个事务修改文档与选区（一步撤销）。

/// 去掉选区两端落在嵌入块外侧间隙、并未实际覆盖该嵌入块的端点：
/// - 起点在嵌入块右侧（`offset > 0`）且选区跨到后续块 → 起点前移到下一块开头；
/// - 终点在嵌入块左侧（`offset == 0`）且选区从前面块跨来 → 终点退回上一块末尾。
///
/// 返回规整后的非折叠选区；若原始选区折叠或仅跨越空隙（未覆盖任何内容），
/// 返回 null。
af.Selection? diaryTrimEmbedGapSelection(
  af.EditorState state,
  af.Selection selection,
) {
  if (selection.isCollapsed) return null;
  final normalized = selection.normalized;
  var start = normalized.start;
  var end = normalized.end;

  while (start.path < end.path) {
    final node = state.getNodeAtPath(start.path);
    if (!isDiaryEmbedNode(node) || start.offset <= 0) break;
    final next = diaryShownAfter(node!);
    final nextPath = next == null ? null : diaryBlockStartPath(next);
    if (nextPath == null || nextPath <= start.path) return null;
    start = af.Position(path: nextPath);
  }

  while (start.path < end.path) {
    final node = state.getNodeAtPath(end.path);
    if (!isDiaryEmbedNode(node) || end.offset > 0) break;
    final prev = diaryShownBefore(node!);
    final prevCaret = prev == null ? null : diaryBlockEndCaret(prev);
    if (prevCaret == null || prevCaret.end.path >= end.path) return null;
    end = prevCaret.end;
  }

  if (start.path > end.path ||
      (start.path.equals(end.path) && start.offset >= end.offset)) {
    return null;
  }
  return af.Selection(start: start, end: end);
}

/// 非折叠选区 [selection]（或其去掉外侧间隙端点后的有效选区）是否有一端落在
/// 嵌入块上：这类选区由 [deleteDiaryEmbedSelection] 接管，避免落回上游
/// `deleteSelection` 在非文字端点上断言或漏删。
bool diarySelectionTouchesEmbed(af.EditorState state, af.Selection selection) {
  if (selection.isCollapsed) return false;
  final normalized = selection.normalized;
  if (isDiaryEmbedNode(state.getNodeAtPath(normalized.start.path)) ||
      isDiaryEmbedNode(state.getNodeAtPath(normalized.end.path))) {
    return true;
  }
  final effective = diaryTrimEmbedGapSelection(state, normalized);
  if (effective == null) return true;
  return isDiaryEmbedNode(state.getNodeAtPath(effective.start.path)) ||
      isDiaryEmbedNode(state.getNodeAtPath(effective.end.path));
}

/// 删除触及嵌入块（或带嵌入块间隙端点）的非折叠选区，返回 true 表示已接手；
/// 纯文字到文字选区返回 false 交回上游。
Future<bool> deleteDiaryEmbedSelection(
  af.EditorState state,
  af.Selection selection,
) async {
  if (selection.isCollapsed) return false;
  final normalized = selection.normalized;
  final effective = diaryTrimEmbedGapSelection(state, normalized);
  if (effective == null) {
    await state.updateSelectionWithReason(
      af.Selection.collapsed(normalized.start),
      reason: af.SelectionUpdateReason.uiEvent,
    );
    return true;
  }

  final startNode = state.getNodeAtPath(effective.start.path);
  final endNode = state.getNodeAtPath(effective.end.path);
  if (startNode == null || endNode == null) return false;

  if (diarySelectionTouchesTable(state, effective)) {
    return deleteDiaryTableSelection(state, effective);
  }

  if (!isDiaryEmbedNode(startNode) && !isDiaryEmbedNode(endNode)) {
    if (effective == normalized) return false;
    await state.deleteSelection(effective);
    return true;
  }

  final nodes = state.getNodesInSelection(effective);
  if (nodes.isEmpty) return false;

  final transaction = state.transaction;
  final deleted = <af.Node>{};
  final deletedPaths = <af.Path>[];
  bool underDeleted(af.Node node) {
    for (var parent = node.parent; parent != null; parent = parent.parent) {
      if (deleted.contains(parent)) return true;
    }
    return false;
  }

  if (startNode.delta != null) {
    // 起点在文字块、终点在嵌入块：保留首段前半截，删掉其余块。
    final tail = startNode.delta!.length - effective.startIndex;
    if (tail > 0) {
      transaction.deleteText(startNode, effective.startIndex, tail);
    }
    for (final node in nodes) {
      if (identical(node, startNode) || underDeleted(node)) continue;
      transaction.deleteNode(node);
      deleted.add(node);
      deletedPaths.add(node.path);
    }
    transaction.afterSelection = af.Selection.collapsed(
      af.Position(path: startNode.path, offset: effective.startIndex),
    );
  } else if (endNode.delta != null) {
    // 起点在嵌入块、终点在文字块：先删末段前半截文字，再删前面的块。
    if (effective.endIndex > 0) {
      transaction.deleteText(endNode, 0, effective.endIndex);
    }
    for (final node in nodes) {
      if (identical(node, endNode) || underDeleted(node)) continue;
      if (node.isParentOf(endNode)) {
        final delta = node.delta;
        if (delta != null && delta.isNotEmpty) {
          transaction.deleteText(node, 0, delta.length);
        }
        continue;
      }
      transaction.deleteNode(node);
      deleted.add(node);
      deletedPaths.add(node.path);
    }
    transaction.afterSelection = af.Selection.collapsed(
      af.Position(path: _transformPathAfterDeletes(endNode.path, deletedPaths)),
    );
  } else {
    // 首尾均为嵌入块：选中的顶层块全部删掉；全文删空时先在 [0] 补空段落，
    // 避免上游把“先删 [0] 再插 [0]”的路径变换成 -1。
    final toDelete = <af.Node>[];
    for (final node in nodes) {
      if (underDeleted(node)) continue;
      toDelete.add(node);
      deleted.add(node);
      deletedPaths.add(node.path);
    }
    final before = diaryShownBefore(toDelete.first);
    final after = diaryShownAfter(toDelete.last);
    final previousEnd = before == null ? null : diaryBlockEndCaret(before);
    final nextStartPath = after == null ? null : diaryBlockStartPath(after);
    final nextStart = nextStartPath == null
        ? null
        : af.Selection.collapsed(
            af.Position(
              path: _transformPathAfterDeletes(nextStartPath, deletedPaths),
            ),
          );
    final caret = previousEnd ?? nextStart;
    if (caret == null) {
      transaction.insertNode(const [0], af.paragraphNode());
    }
    for (final node in toDelete) {
      transaction.deleteNode(node);
    }
    transaction.afterSelection =
        caret ?? af.Selection.collapsed(af.Position(path: const [0]));
  }

  await state.apply(transaction);
  return true;
}

/// 按文档正序记录的 [deletedPaths] 逐个逆序折算，求删完后 [target] 的新路径。
af.Path _transformPathAfterDeletes(af.Path target, List<af.Path> deletedPaths) {
  var result = target;
  for (var i = deletedPaths.length - 1; i >= 0; i--) {
    result = af.transformPath(deletedPaths[i], result, -1);
  }
  return result;
}
