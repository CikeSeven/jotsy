import 'dart:async';

import 'package:appflowy_editor/appflowy_editor.dart' as af;
import 'package:flutter/widgets.dart';

import '../models/diary_thumbnail_rows.dart';
import 'diary_embed_editing.dart';

/// 嵌入块（含并排小图）的键盘光标导航：← / → / ↑ / ↓ / Home / End 及其
/// Shift 扩选（软键盘编辑面板、手机键盘移动光标与硬件键盘共用）。
///
/// 为什么需要接手：
/// - 上游 `EditorState.moveCursor` 对 `delta == null` 的块在非边缘偏移处直接
///   抛 `UnimplementedError`，导致插入点落到图片、视频、分隔线等嵌入块上后
///   按 ← / → / Home / End 完全无法移动；
/// - 上游 `Position.moveHorizontal` 在 `delta == null` 时原样返回原位置，导致
///   Shift 扩选（含手机软键盘“选择”模式）同样卡在嵌入块上；
/// - 上游 `Position.moveVertical` 会先在块的上下留白里探测并横向跳到块另一侧，
///   再按相邻兄弟路径横向跳到同一排的下一张小图，而不是切到上一行或下一行。
///
/// 规则：
/// - 一排 `k` 张并排小图（1–3 张）共有 `k + 1` 个水平槽位：槽位 0 为行首
///   （第一张左侧，偏移 0），槽位 `j`（1 ≤ j ≤ k）为第 `j` 张右侧（偏移 1，
///   其中槽位 `k` 为行尾）。折叠光标按 ← / → 每次跨越一整张图，不在两张小图
///   之间的同一道空隙里重复落点；移出行首 / 行尾时进入显示顺序的上一块末尾 /
///   下一块开头（复用 [diaryShownBefore] / [diaryShownAfter]，跳过收起的折叠块
///   并正确进出表格）。
/// - 独立嵌入块等价于 `k = 1` 的一排：偏移 0（左侧）↔ 偏移 1（右侧）↔ 相邻块。
/// - Home / End 跳到所在小图排的行首 / 行尾（独立嵌入块为左 / 右侧）。
/// - ↑ / ↓ 离开整排小图进入上一行 / 下一行：连续小图排之间保持槽位（列），
///   进出文字块时按当前光标横坐标就近落点；文字块首行按 ↑ / 末行按 ↓ 紧邻
///   嵌入块时同样按横坐标落进该排最接近的槽位。
///
/// 输入：[af.EditorState] 的当前选区与文档树（可选读取已排版节点的几何）；
/// 输出：是否由本模块处理；副作用：仅以 `uiEvent` 更新选区，不修改文档内容。

/// 水平移动光标或扩选（[forward] 为 true 表示 →，false 表示 ←）。
bool moveDiaryEmbedHorizontal(
  af.EditorState state, {
  required bool forward,
  bool extend = false,
}) {
  final selection = state.selection;
  if (selection == null || state.selectionType == af.SelectionType.block) {
    return false;
  }
  if (!extend && !selection.isCollapsed) return false;
  final endPos = selection.end;
  final node = state.getNodeAtPath(endPos.path);
  if (node == null) return false;

  if (isDiaryEmbedNode(node)) {
    final next = extend
        ? _extendHorizontalFromEmbed(state, selection, node, forward: forward)
        : _stepHorizontalFromEmbed(node, endPos.offset, forward: forward);
    if (next != null) {
      _updateSelection(state, next);
    }
    return true;
  }

  final delta = node.delta;
  if (delta == null) return false;
  // 文字块按自身排版方向把物理 ← / → 换算为逻辑前进 / 后退（与上游
  // arrow_left_command / arrow_right_command 的 isRTL 口径一致）。
  final rtl = node.selectable?.textDirection() == TextDirection.rtl;
  final logicalForward = rtl ? !forward : forward;
  if (logicalForward && endPos.offset >= delta.length) {
    final next = diaryShownAfter(node);
    if (!isDiaryEmbedNode(next)) return false;
    final af.Selection target;
    if (!extend) {
      target = af.Selection.collapsed(af.Position(path: next!.path));
    } else if (selection.isCollapsed) {
      target = af.Selection(
        start: af.Position(path: next!.path),
        end: af.Position(path: next.path, offset: 1),
      );
    } else if (_comparePosition(endPos, selection.start) < 0) {
      final left = af.Position(path: next!.path);
      target = selection.start == left
          ? af.Selection.collapsed(left)
          : _buildExtendSelection(state, selection.start, left);
    } else {
      target = _buildExtendSelection(
        state,
        selection.start,
        af.Position(path: next!.path, offset: 1),
      );
    }
    _updateSelection(state, target);
    return true;
  }
  if (!logicalForward && endPos.offset == 0) {
    final prev = diaryShownBefore(node);
    if (!isDiaryEmbedNode(prev)) return false;
    final af.Selection target;
    if (!extend) {
      target = af.Selection.collapsed(af.Position(path: prev!.path, offset: 1));
    } else if (selection.isCollapsed) {
      target = af.Selection(
        start: af.Position(path: prev!.path, offset: 1),
        end: af.Position(path: prev.path),
      );
    } else if (_comparePosition(endPos, selection.start) > 0) {
      final right = af.Position(path: prev!.path, offset: 1);
      target = selection.start == right
          ? af.Selection.collapsed(right)
          : _buildExtendSelection(state, selection.start, right);
    } else {
      target = _buildExtendSelection(
        state,
        selection.start,
        af.Position(path: prev!.path),
      );
    }
    _updateSelection(state, target);
    return true;
  }
  return false;
}

/// 跳到所在嵌入块 / 小图排的行首（[toEnd] 为 false）或行尾（[toEnd] 为 true）。
bool moveDiaryEmbedLineEdge(
  af.EditorState state, {
  required bool toEnd,
  bool extend = false,
}) {
  final selection = state.selection;
  if (selection == null || state.selectionType == af.SelectionType.block) {
    return false;
  }
  final node = state.getNodeAtPath(selection.end.path);
  if (!isDiaryEmbedNode(node)) return false;
  final row = _embedRowNodes(node!);
  final target = toEnd
      ? af.Position(path: row.last.path, offset: 1)
      : af.Position(path: row.first.path);
  _updateSelection(
    state,
    extend
        ? _buildExtendSelection(state, selection.start, target)
        : af.Selection.collapsed(target),
  );
  return true;
}

/// 垂直移动光标或扩选（[up] 为 true 表示 ↑，false 表示 ↓）。
bool moveDiaryEmbedVertical(
  af.EditorState state, {
  required bool up,
  bool extend = false,
}) {
  final selection = state.selection;
  if (selection == null || state.selectionType == af.SelectionType.block) {
    return false;
  }
  final endPos = selection.end;
  final node = state.getNodeAtPath(endPos.path);
  if (node == null) return false;

  if (isDiaryEmbedNode(node)) {
    final row = _embedRowNodes(node);
    final index = row.indexWhere((member) => identical(member, node));
    final slot = index + (endPos.offset > 0 ? 1 : 0);
    final neighbor = up
        ? diaryShownBefore(row.first)
        : diaryShownAfter(row.last);
    final af.Position? target;
    if (neighbor == null) {
      // 已在文档首行 / 末行：与上游文字块一致，退到本排开头 / 末尾。
      target = up
          ? af.Position(path: row.first.path)
          : af.Position(path: row.last.path, offset: 1);
    } else if (isDiaryEmbedNode(neighbor)) {
      final targetRow = _embedRowNodes(neighbor);
      if (isDiaryThumbnailMedia(node) && isDiaryThumbnailMedia(neighbor)) {
        target = _slotPosition(targetRow, slot.clamp(0, targetRow.length));
      } else {
        target = _positionInEmbedRowAtX(
          targetRow,
          _caretCenterX(node, endPos),
          fallbackEnd: up,
        );
      }
    } else if (neighbor.delta != null) {
      target = _positionInTextBlockAtX(
        neighbor,
        _caretCenterX(node, endPos),
        fromBottom: up,
      );
    } else {
      target = up
          ? diaryBlockEndCaret(neighbor)?.end
          : _startPositionOf(neighbor);
    }
    if (target != null) {
      _updateSelection(
        state,
        extend
            ? _buildExtendSelection(state, selection.start, target)
            : af.Selection.collapsed(target),
      );
    }
    return true;
  }

  // 文字块首行按 ↑ 或末行按 ↓，紧邻嵌入块 / 小图排时按横坐标就近落进槽位。
  if (node.delta == null || !_caretOnEdgeLine(state, node, endPos, top: up)) {
    return false;
  }
  final neighbor = up ? diaryShownBefore(node) : diaryShownAfter(node);
  if (!isDiaryEmbedNode(neighbor)) return false;
  final target = _positionInEmbedRowAtX(
    _embedRowNodes(neighbor!),
    _caretCenterX(node, endPos),
    fallbackEnd: up,
  );
  _updateSelection(
    state,
    extend
        ? _buildExtendSelection(state, selection.start, target)
        : af.Selection.collapsed(target),
  );
  return true;
}

/// 节点所在视觉排的成员：多张并排的顶层小图返回整排，其余返回只含自身的列表。
List<af.Node> _embedRowNodes(af.Node node) {
  if (isDiaryThumbnailMedia(node)) {
    final row = diaryThumbnailRowOf(node);
    final parent = node.parent;
    if (row != null && parent != null && row.end - row.start > 1) {
      return [for (var i = row.start; i < row.end; i++) parent.children[i]];
    }
  }
  return [node];
}

/// 槽位下标（`0..row.length`）对应的规范光标位置：0 为首张左侧，其余为
/// 前一张的右侧（在相邻两张的同一道空隙里统一落到前一张右侧，退格即可删左图）。
af.Position _slotPosition(List<af.Node> row, int slot) => slot <= 0
    ? af.Position(path: row.first.path)
    : af.Position(path: row[slot - 1].path, offset: 1);

/// 从固定端 [anchor] 扩选到活动端 [target]：若 [anchor] 停在嵌入块外侧间隙
/// （正向扩选时在块右侧 `offset > 0`，反向扩选时在块左侧 `offset == 0`），
/// 把固定端平移到间隙另一侧相邻块的边界，避免 `getNodesInSelection` 按路径
/// 闭区间把间隙外未覆盖的图片一起纳入选区与剪切范围。
af.Selection _buildExtendSelection(
  af.EditorState state,
  af.Position anchor,
  af.Position target,
) {
  var start = anchor;
  final cmp = _comparePosition(target, start);
  if (cmp > 0) {
    final node = state.getNodeAtPath(start.path);
    if (isDiaryEmbedNode(node) && start.offset > 0) {
      final next = diaryShownAfter(node!);
      final nextStart = next == null ? null : _startPositionOf(next);
      if (nextStart != null && _comparePosition(nextStart, target) <= 0) {
        start = nextStart;
      }
    }
  } else if (cmp < 0) {
    final node = state.getNodeAtPath(start.path);
    if (isDiaryEmbedNode(node) && start.offset == 0) {
      final prev = diaryShownBefore(node!);
      final prevEnd = prev == null ? null : diaryBlockEndCaret(prev)?.end;
      if (prevEnd != null && _comparePosition(prevEnd, target) >= 0) {
        start = prevEnd;
      }
    }
  }
  return af.Selection(start: start, end: target);
}

af.Selection? _stepHorizontalFromEmbed(
  af.Node node,
  int offset, {
  required bool forward,
}) {
  final row = _embedRowNodes(node);
  final index = row.indexWhere((member) => identical(member, node));
  final slot = index + (offset > 0 ? 1 : 0);
  if (forward) {
    if (slot < row.length) {
      return af.Selection.collapsed(_slotPosition(row, slot + 1));
    }
    final next = diaryShownAfter(row.last);
    final pos = next == null ? null : _startPositionOf(next);
    return pos == null ? null : af.Selection.collapsed(pos);
  }
  if (slot > 0) {
    return af.Selection.collapsed(_slotPosition(row, slot - 1));
  }
  final prev = diaryShownBefore(row.first);
  return prev == null ? null : diaryBlockEndCaret(prev);
}

/// 嵌入块上的 Shift 扩选（或回缩）：向某侧扩选时每次多囊括一张图，反向时
/// 每次退回一张图；从两图间隙起选时固定端落在被选一侧的块边界上，确保
/// `getNodesInSelection` 与复制 / 剪切只覆盖实际选中的块。
af.Selection? _extendHorizontalFromEmbed(
  af.EditorState state,
  af.Selection selection,
  af.Node node, {
  required bool forward,
}) {
  final row = _embedRowNodes(node);
  final index = row.indexWhere((member) => identical(member, node));
  final endPos = selection.end;
  final cmp = _comparePosition(endPos, selection.start);

  if (cmp == 0) {
    if (forward) {
      if (endPos.offset == 0) {
        return af.Selection(
          start: af.Position(path: node.path),
          end: af.Position(path: node.path, offset: 1),
        );
      }
      if (index + 1 < row.length) {
        final next = row[index + 1];
        return af.Selection(
          start: af.Position(path: next.path),
          end: af.Position(path: next.path, offset: 1),
        );
      }
      final next = diaryShownAfter(row.last);
      if (next == null) return null;
      if (isDiaryEmbedNode(next)) {
        return af.Selection(
          start: af.Position(path: next.path),
          end: af.Position(path: next.path, offset: 1),
        );
      }
      final nextDelta = next.delta;
      if (nextDelta != null) {
        if (nextDelta.isNotEmpty) {
          return af.Selection(
            start: af.Position(path: next.path),
            end: af.Position(
              path: next.path,
              offset: nextDelta.nextRunePosition(0),
            ),
          );
        }
        return af.Selection.collapsed(af.Position(path: next.path));
      }
      final pos = _startPositionOf(next);
      return pos == null ? null : af.Selection.collapsed(pos);
    }

    if (endPos.offset > 0) {
      return af.Selection(
        start: af.Position(path: node.path, offset: 1),
        end: af.Position(path: node.path),
      );
    }
    if (index > 0) {
      final prev = row[index - 1];
      return af.Selection(
        start: af.Position(path: prev.path, offset: 1),
        end: af.Position(path: prev.path),
      );
    }
    final prev = diaryShownBefore(row.first);
    if (prev == null) return null;
    if (isDiaryEmbedNode(prev)) {
      return af.Selection(
        start: af.Position(path: prev.path, offset: 1),
        end: af.Position(path: prev.path),
      );
    }
    final prevDelta = prev.delta;
    if (prevDelta != null) {
      final len = prevDelta.length;
      if (len > 0) {
        return af.Selection(
          start: af.Position(path: prev.path, offset: len),
          end: af.Position(
            path: prev.path,
            offset: prevDelta.prevRunePosition(len),
          ),
        );
      }
      return af.Selection.collapsed(af.Position(path: prev.path));
    }
    return diaryBlockEndCaret(prev);
  }

  if (forward) {
    if (cmp < 0) {
      if (selection.start.path.equals(node.path) &&
          selection.start.offset > 0 &&
          endPos.offset == 0) {
        return af.Selection.collapsed(selection.start);
      }
      if (endPos.offset == 0) {
        if (index + 1 < row.length) {
          final target = af.Position(path: row[index + 1].path);
          return selection.start == target
              ? af.Selection.collapsed(_slotPosition(row, index + 1))
              : _buildExtendSelection(state, selection.start, target);
        }
        final next = diaryShownAfter(row.last);
        final target = next == null
            ? af.Position(path: row.last.path, offset: 1)
            : _startPositionOf(next);
        if (target == null) return null;
        return selection.start == target
            ? af.Selection.collapsed(target)
            : _buildExtendSelection(state, selection.start, target);
      }
      if (index + 1 < row.length) {
        final target = af.Position(path: row[index + 1].path, offset: 1);
        return _buildExtendSelection(state, selection.start, target);
      }
      final next = diaryShownAfter(row.last);
      final target = next == null ? null : _startPositionOf(next);
      return target == null
          ? null
          : _buildExtendSelection(state, selection.start, target);
    }
    if (endPos.offset == 0) {
      return _buildExtendSelection(
        state,
        selection.start,
        af.Position(path: node.path, offset: 1),
      );
    }
    if (index + 1 < row.length) {
      return _buildExtendSelection(
        state,
        selection.start,
        af.Position(path: row[index + 1].path, offset: 1),
      );
    }
    final next = diaryShownAfter(row.last);
    if (next == null) return null;
    final target = isDiaryEmbedNode(next)
        ? af.Position(path: next.path, offset: 1)
        : _startPositionOf(next);
    return target == null
        ? null
        : _buildExtendSelection(state, selection.start, target);
  }

  if (cmp > 0) {
    if (selection.start.path.equals(node.path) &&
        selection.start.offset == 0 &&
        endPos.offset > 0) {
      return af.Selection.collapsed(
        index > 0 ? _slotPosition(row, index) : selection.start,
      );
    }
    if (endPos.offset > 0) {
      if (index > 0) {
        final target = af.Position(path: row[index - 1].path, offset: 1);
        return selection.start == target
            ? af.Selection.collapsed(target)
            : _buildExtendSelection(state, selection.start, target);
      }
      final prev = diaryShownBefore(row.first);
      final target = prev == null
          ? af.Position(path: row.first.path)
          : diaryBlockEndCaret(prev)?.end;
      if (target == null) return null;
      return selection.start == target
          ? af.Selection.collapsed(target)
          : _buildExtendSelection(state, selection.start, target);
    }
    if (index > 0) {
      final target = af.Position(path: row[index - 1].path);
      return _buildExtendSelection(state, selection.start, target);
    }
    final prev = diaryShownBefore(row.first);
    final target = prev == null ? null : diaryBlockEndCaret(prev)?.end;
    return target == null
        ? null
        : _buildExtendSelection(state, selection.start, target);
  }
  if (endPos.offset > 0) {
    return _buildExtendSelection(
      state,
      selection.start,
      af.Position(path: node.path),
    );
  }
  if (index > 0) {
    return _buildExtendSelection(
      state,
      selection.start,
      af.Position(path: row[index - 1].path),
    );
  }
  final prev = diaryShownBefore(row.first);
  if (prev == null) return null;
  final target = isDiaryEmbedNode(prev)
      ? af.Position(path: prev.path)
      : diaryBlockEndCaret(prev)?.end;
  return target == null
      ? null
      : _buildExtendSelection(state, selection.start, target);
}

int _comparePosition(af.Position a, af.Position b) {
  if (a.path < b.path) return -1;
  if (a.path > b.path) return 1;
  return a.offset.compareTo(b.offset);
}

af.Position? _startPositionOf(af.Node node) {
  final path = diaryBlockStartPath(node);
  return path == null ? null : af.Position(path: path);
}

Rect? _caretRectGlobal(af.Node node, af.Position position) {
  final selectable = node.selectable;
  final local = selectable?.getCursorRectInPosition(position);
  if (selectable == null || local == null) return null;
  return selectable.transformRectToGlobal(local);
}

double? _caretCenterX(af.Node node, af.Position position) =>
    _caretRectGlobal(node, position)?.center.dx;

/// 按横坐标 [caretX] 选出嵌入排 [row] 中最近的规范槽位；未排版时回退到行首/行尾。
af.Position _positionInEmbedRowAtX(
  List<af.Node> row,
  double? caretX, {
  required bool fallbackEnd,
}) {
  if (caretX == null) {
    return fallbackEnd
        ? af.Position(path: row.last.path, offset: 1)
        : af.Position(path: row.first.path);
  }
  af.Position? closest;
  var bestDistance = double.infinity;
  for (var slot = 0; slot <= row.length; slot++) {
    final pos = _slotPosition(row, slot);
    final owner = slot == 0 ? row.first : row[slot - 1];
    final rect = _caretRectGlobal(owner, pos);
    if (rect == null) continue;
    final distance = (rect.center.dx - caretX).abs();
    if (distance < bestDistance) {
      bestDistance = distance;
      closest = pos;
    }
  }
  return closest ??
      (fallbackEnd
          ? af.Position(path: row.last.path, offset: 1)
          : af.Position(path: row.first.path));
}

af.Position? _positionInTextBlockAtX(
  af.Node node,
  double? caretX, {
  required bool fromBottom,
}) {
  final selectable = node.selectable;
  final box = node.renderBox;
  if (caretX != null &&
      selectable != null &&
      box != null &&
      box.attached &&
      box.hasSize) {
    final rect = node.rect;
    final low = rect.top + 1;
    final high = rect.bottom - 1;
    final probeY = high < low
        ? rect.center.dy
        : (fromBottom ? rect.bottom - 4 : rect.top + 4).clamp(low, high);
    return selectable.getPositionInOffset(Offset(caretX, probeY.toDouble()));
  }
  return fromBottom ? diaryBlockEndCaret(node)?.end : _startPositionOf(node);
}

/// 光标是否在文字块 [node] 的首行（[top]）或末行：未排版时视为在边缘，
/// 保证纯逻辑测试与离屏块都能正常越界。
bool _caretOnEdgeLine(
  af.EditorState state,
  af.Node node,
  af.Position position, {
  required bool top,
}) {
  final caret = _caretRectGlobal(node, position);
  final block = node.rect;
  if (caret == null || block == Rect.zero) return true;
  final padding =
      state.service.rendererService
          .blockComponentBuilder(node.type)
          ?.configuration
          .padding(node) ??
      EdgeInsets.zero;
  return top
      ? caret.center.dy < block.top + padding.top + caret.height
      : caret.center.dy > block.bottom - padding.bottom - caret.height;
}

void _updateSelection(af.EditorState state, af.Selection selection) {
  unawaited(
    state.updateSelectionWithReason(
      selection,
      reason: af.SelectionUpdateReason.uiEvent,
      customSelectionType: af.SelectionType.inline,
    ),
  );
}
