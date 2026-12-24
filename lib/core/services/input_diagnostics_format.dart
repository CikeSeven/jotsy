// 输入法、按键与编辑器诊断日志的纯格式化函数。
//
// 职责边界：
// - 输入：Flutter 的 KeyEvent / TextEditingDelta 与纯数值偏移 / 长度参数。
// - 输出：只含操作类型、白名单键名、长度与偏移的单行日志文本。
// - 副作用：无。绝不输出正文、候选字、字符内容、节点 ID 或剪贴板。
import 'dart:ui' show KeyEventDeviceType;

import 'package:flutter/services.dart';

/// 格式化单次 `TextEditingDelta` 请求行。
String formatEditorDeltaEvent(
  TextEditingDelta delta,
  int? caret, {
  int? caretEnd,
  int? docLen,
}) {
  final change = switch (delta) {
    TextEditingDeltaInsertion d =>
      'insert +${d.textInserted.length} at=${d.insertionOffset}',
    TextEditingDeltaReplacement d =>
      'replace -${d.replacedRange.end - d.replacedRange.start}'
          '+${d.replacementText.length} '
          'at=${d.replacedRange.start}:${d.replacedRange.end}',
    TextEditingDeltaDeletion d =>
      'delete -${d.deletedRange.end - d.deletedRange.start} '
          'at=${d.deletedRange.start}:${d.deletedRange.end}',
    _ => 'selection',
  };
  final range = delta.composing;
  final comp = range.isValid ? '${range.start}:${range.end}' : '-';
  return 'ime $change caret=${formatDiagnosticCaret(caret, caretEnd)} '
      'next=${delta.selection.baseOffset}:${delta.selection.extentOffset} '
      'oldLen=${delta.oldText.length}'
      '${docLen != null ? " docLen=$docLen" : ""} comp=$comp';
}

/// 格式化单次 `TextEditingDelta` 处理结果行。
String formatEditorResultEvent({
  required bool accepted,
  required int? caret,
  int? caretEnd,
  int? docLen,
  String? via,
}) =>
    'ime accepted=$accepted caret=${formatDiagnosticCaret(caret, caretEnd)}'
    '${docLen != null ? " docLen=$docLen" : ""}'
    '${via != null ? " via=$via" : ""}';

/// 格式化输入法连接重同步行。
String formatEditorResyncEvent({
  String? reason,
  int? oldLen,
  int? docLen,
  int? caret,
}) =>
    'ime resync'
    '${reason != null ? " reason=$reason" : ""}'
    '${oldLen != null ? " oldLen=$oldLen" : ""}'
    '${docLen != null ? " docLen=$docLen" : ""}'
    '${caret != null ? " caret=$caret" : ""}';

/// 格式化编辑器选区变化行。
String formatEditorSelectionEvent({
  required String from,
  required String to,
  required String reason,
  int? docLen,
  bool noAttach = false,
  bool? imeShortcuts,
}) =>
    'editor sel $from->$to reason=$reason'
    '${docLen != null ? " docLen=$docLen" : ""}'
    '${noAttach ? " noAttach=true" : ""}'
    '${imeShortcuts == false ? " shortcuts=false" : ""}';

/// 格式化编辑器文档事务摘要行。
String formatEditorTransactionEvent({
  required String summary,
  required String source,
  int? docLen,
}) =>
    'editor tx $summary src=$source'
    '${docLen != null ? " docLen=$docLen" : ""}';

/// 格式化段内光标/选区偏移。
String formatDiagnosticCaret(int? start, int? end) {
  if (start == null) return 'null';
  if (end == null || end == start) return '$start';
  return '$start:$end';
}

/// 将 [KeyEvent] 归类为不含任何输入字符的诊断标签；仅记录按下与连发。
String? diagnosticKeyEventLabel(
  KeyEvent event, {
  bool shift = false,
  bool control = false,
  bool alt = false,
  bool meta = false,
}) {
  final String phase;
  if (event is KeyDownEvent) {
    phase = 'down';
  } else if (event is KeyRepeatEvent) {
    phase = 'repeat';
  } else {
    return null;
  }
  final name = _diagnosticKeyName(event);
  final isModifierKey =
      name == 'shift' || name == 'ctrl' || name == 'alt' || name == 'meta';
  final mods = isModifierKey
      ? ''
      : '${shift ? "S" : ""}${control ? "C" : ""}'
            '${alt ? "A" : ""}${meta ? "M" : ""}';
  final device = event.deviceType == KeyEventDeviceType.keyboard
      ? ''
      : ' dev=${event.deviceType.name}';
  return 'key $phase $name'
      '${mods.isNotEmpty ? " mod=$mods" : ""}'
      '${event.synthesized ? " synth=true" : ""}'
      '$device';
}

String _diagnosticKeyName(KeyEvent event) {
  final key = event.logicalKey;
  if (key == LogicalKeyboardKey.arrowLeft) return 'arrowLeft';
  if (key == LogicalKeyboardKey.arrowRight) return 'arrowRight';
  if (key == LogicalKeyboardKey.arrowUp) return 'arrowUp';
  if (key == LogicalKeyboardKey.arrowDown) return 'arrowDown';
  if (key == LogicalKeyboardKey.backspace) return 'backspace';
  if (key == LogicalKeyboardKey.delete) return 'delete';
  if (key == LogicalKeyboardKey.enter ||
      key == LogicalKeyboardKey.numpadEnter) {
    return 'enter';
  }
  if (key == LogicalKeyboardKey.tab) return 'tab';
  if (key == LogicalKeyboardKey.escape) return 'escape';
  if (key == LogicalKeyboardKey.home) return 'home';
  if (key == LogicalKeyboardKey.end) return 'end';
  if (key == LogicalKeyboardKey.pageUp) return 'pageUp';
  if (key == LogicalKeyboardKey.pageDown) return 'pageDown';
  if (key == LogicalKeyboardKey.goBack ||
      key == LogicalKeyboardKey.browserBack) {
    return 'back';
  }
  if (key == LogicalKeyboardKey.shift ||
      key == LogicalKeyboardKey.shiftLeft ||
      key == LogicalKeyboardKey.shiftRight) {
    return 'shift';
  }
  if (key == LogicalKeyboardKey.control ||
      key == LogicalKeyboardKey.controlLeft ||
      key == LogicalKeyboardKey.controlRight) {
    return 'ctrl';
  }
  if (key == LogicalKeyboardKey.alt ||
      key == LogicalKeyboardKey.altLeft ||
      key == LogicalKeyboardKey.altRight) {
    return 'alt';
  }
  if (key == LogicalKeyboardKey.meta ||
      key == LogicalKeyboardKey.metaLeft ||
      key == LogicalKeyboardKey.metaRight) {
    return 'meta';
  }
  return event.character != null && event.character!.isNotEmpty
      ? 'char'
      : 'other';
}
