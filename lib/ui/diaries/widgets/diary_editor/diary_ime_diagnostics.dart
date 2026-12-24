// 录制期间旁听 AppFlowyEditor 的选区与文档事务，补齐非 IME 路径（方向键、
// 退格键、撤销/重做、快捷键、点击改选区）的状态轨迹。
//
// 职责边界：
// - 输入：EditorState 的 selectionNotifier 与 transactionStream。
// - 输出：仅含块路径、白名单块类型、长度与偏移变化的诊断行，写入 LogRecorder。
// - 副作用：未录制时仅更新上一个选区引用（零字符串分配）；绝不写入正文与节点 ID。
import 'dart:async';

import 'package:appflowy_editor/appflowy_editor.dart' as af;
import 'package:flutter/foundation.dart';

import '../../../../core/database/diary_blocks/diary_blocks_schema.dart';
import '../../../../core/services/log_recorder.dart';

const Set<String> _knownBlockTypes = <String>{
  kDiaryBlockPage,
  kDiaryBlockParagraph,
  kDiaryBlockHeading,
  kDiaryBlockBulletedList,
  kDiaryBlockNumberedList,
  kDiaryBlockTodoList,
  kDiaryBlockQuote,
  kDiaryBlockCode,
  kDiaryBlockDivider,
  kDiaryBlockImage,
  kDiaryBlockVideo,
  kDiaryBlockAudio,
  kDiaryBlockAttachment,
  kDiaryBlockCallout,
  kDiaryBlockToggleList,
  kDiaryBlockLinkCard,
  kDiaryBlockMindMap,
  kDiaryBlockTable,
  kDiaryBlockTableCell,
};

/// 挂接编辑器选区与事务诊断旁听；返回解绑回调。
VoidCallback bindDiaryEditorDiagnostics(
  af.EditorState state, {
  required bool Function() readImeShortcuts,
}) {
  var lastSelection = state.selection;
  var lastNoAttach =
      state.selectionExtraInfo?[af.selectionExtraInfoDoNotAttachTextService] ==
      true;

  void onSelection() {
    final current = state.selection;
    final noAttach =
        state.selectionExtraInfo?[af
            .selectionExtraInfoDoNotAttachTextService] ==
        true;
    final previous = lastSelection;
    final previousNoAttach = lastNoAttach;
    lastSelection = current;
    lastNoAttach = noAttach;

    final recorder = LogRecorder.instance;
    if (!recorder.recording) return;
    if (current == previous && noAttach == previousNoAttach) return;

    final docLen = current != null && current.isSingle
        ? state.getNodeAtPath(current.start.path)?.delta?.length
        : null;
    recorder.editorSelection(
      from: formatDiarySelectionForLog(previous),
      to: formatDiarySelectionForLog(current),
      reason: state.selectionUpdateReason.name,
      docLen: docLen,
      noAttach: noAttach,
      imeShortcuts: readImeShortcuts(),
    );
  }

  final txSub = state.transactionStream.listen((event) {
    final recorder = LogRecorder.instance;
    if (!recorder.recording ||
        event.$1 != af.TransactionTime.after ||
        event.$2.operations.isEmpty) {
      return;
    }
    final summary = summarizeDiaryTransactionForLog(state, event.$2);
    if (summary == null) return;
    recorder.editorTransaction(
      summary: summary.text,
      source: event.$3.resolvedSource.name,
      docLen: summary.docLen,
    );
  });

  state.selectionNotifier.addListener(onSelection);
  return () {
    state.selectionNotifier.removeListener(onSelection);
    unawaited(txSub.cancel());
  };
}

/// 将 [af.Selection] 压缩为不含任何节点 ID 与正文的位置标签。
String formatDiarySelectionForLog(af.Selection? selection) {
  if (selection == null) return 'none';
  final startPath = '[${selection.start.path.join(",")}]';
  if (selection.isSingle) {
    final s = selection.start.offset;
    final e = selection.end.offset;
    return s == e ? '$startPath@$s' : '$startPath@$s:$e';
  }
  final endPath = '[${selection.end.path.join(",")}]';
  return '$startPath@${selection.start.offset}..$endPath@${selection.end.offset}';
}

/// 汇总一次文档事务的纯结构变化，绝不输出任何文字内容或属性字符串。
({String text, int? docLen})? summarizeDiaryTransactionForLog(
  af.EditorState state,
  af.Transaction transaction,
) {
  final ops = transaction.operations;
  if (ops.isEmpty) return null;

  if (ops.length == 1) {
    final single = _summarizeSingleOp(state, ops.first);
    if (single != null) return single;
  }

  var ins = 0;
  var del = 0;
  var fmt = false;
  var addNodes = 0;
  var delNodes = 0;
  var updNodes = 0;
  for (final op in ops) {
    switch (op) {
      case af.UpdateTextOperation():
        final stats = _deltaStats(op.delta);
        ins += stats.inserted;
        del += stats.deleted;
        fmt = fmt || stats.formatted;
      case af.InsertOperation():
        addNodes += op.nodes.length;
      case af.DeleteOperation():
        delNodes += op.nodes.length;
      case af.UpdateOperation():
        final stats = _updateOpTextStats(op);
        if (stats != null) {
          ins += stats.inserted;
          del += stats.deleted;
          fmt = fmt || stats.formatted;
        } else {
          updNodes++;
        }
      case af.UpdateNodeTypeOperation():
        updNodes++;
    }
  }
  final parts = <String>[
    'ops=${ops.length}',
    if (del > 0) '-$del',
    if (ins > 0) '+$ins',
    if (fmt) 'fmt',
    if (addNodes > 0) 'add=$addNodes',
    if (delNodes > 0) 'del=$delNodes',
    if (updNodes > 0) 'upd=$updNodes',
  ];
  return (text: parts.join(' '), docLen: null);
}

({String text, int? docLen})? _summarizeSingleOp(
  af.EditorState state,
  af.Operation op,
) {
  final ({int? at, int inserted, int deleted, bool formatted})? stats;
  if (op is af.UpdateTextOperation) {
    stats = _deltaStats(op.delta);
  } else if (op is af.UpdateOperation) {
    stats = _updateOpTextStats(op);
  } else {
    return null;
  }
  final node = state.getNodeAtPath(op.path);
  final rawType = node?.type;
  final type = rawType != null && _knownBlockTypes.contains(rawType)
      ? rawType
      : 'other';
  final change = stats == null ? 'attr' : _formatTextChange(stats);
  return (
    text: '[${op.path.join(",")}] type=$type $change',
    docLen: node?.delta?.length,
  );
}

({int? at, int inserted, int deleted, bool formatted})? _updateOpTextStats(
  af.UpdateOperation op,
) {
  if (!op.attributes.containsKey(kDiaryBlockDeltaKey) &&
      !op.oldAttributes.containsKey(kDiaryBlockDeltaKey)) {
    return null;
  }
  final before = _plainTextFromDeltaAttr(op.oldAttributes[kDiaryBlockDeltaKey]);
  final after = _plainTextFromDeltaAttr(op.attributes[kDiaryBlockDeltaKey]);
  if (before == null || after == null) return null;
  if (before == after) {
    return (at: null, inserted: 0, deleted: 0, formatted: true);
  }
  var prefix = 0;
  final minLen = before.length < after.length ? before.length : after.length;
  while (prefix < minLen &&
      before.codeUnitAt(prefix) == after.codeUnitAt(prefix)) {
    prefix++;
  }
  var beforeEnd = before.length;
  var afterEnd = after.length;
  while (beforeEnd > prefix &&
      afterEnd > prefix &&
      before.codeUnitAt(beforeEnd - 1) == after.codeUnitAt(afterEnd - 1)) {
    beforeEnd--;
    afterEnd--;
  }
  return (
    at: prefix,
    inserted: afterEnd - prefix,
    deleted: beforeEnd - prefix,
    formatted: false,
  );
}

String? _plainTextFromDeltaAttr(Object? raw) {
  if (raw == null) return '';
  if (raw is af.Delta) return raw.toPlainText();
  if (raw is! List) return null;
  final buf = StringBuffer();
  for (final item in raw) {
    if (item is Map && item['insert'] is String) {
      buf.write(item['insert']! as String);
    }
  }
  return buf.toString();
}

({int? at, int inserted, int deleted, bool formatted}) _deltaStats(
  af.Delta delta,
) {
  var cursor = 0;
  int? at;
  var inserted = 0;
  var deleted = 0;
  var formatted = false;
  for (final op in delta) {
    switch (op) {
      case af.TextRetain():
        if (op.attributes != null && op.attributes!.isNotEmpty) {
          at ??= cursor;
          formatted = true;
        }
        cursor += op.length;
      case af.TextInsert():
        at ??= cursor;
        inserted += op.length;
      case af.TextDelete():
        at ??= cursor;
        deleted += op.length;
        cursor += op.length;
    }
  }
  return (at: at, inserted: inserted, deleted: deleted, formatted: formatted);
}

String _formatTextChange(
  ({int? at, int inserted, int deleted, bool formatted}) stats,
) {
  final buf = StringBuffer();
  if (stats.deleted > 0) buf.write('-${stats.deleted}');
  if (stats.inserted > 0) buf.write('+${stats.inserted}');
  if (buf.isEmpty) buf.write(stats.formatted ? 'fmt' : 'noop');
  if (stats.at != null) buf.write('@${stats.at}');
  return buf.toString();
}
