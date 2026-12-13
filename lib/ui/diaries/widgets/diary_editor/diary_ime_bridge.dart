import 'package:appflowy_editor/appflowy_editor.dart' as af;
// 上游的 TextInputService 只开放读取组字范围，实际使用的非增量服务才可写。
// ignore: implementation_imports
import 'package:appflowy_editor/src/editor/editor_component/service/ime/non_delta_input_service.dart';
import 'package:flutter/services.dart';

import '../../../../core/services/app_platform.dart';

/// 在 AppFlowy 把平台全文算成段内差异之后、执行快捷键和拦截器之前同步组字。
/// 复用原输入连接和回调，解绑时还原。升级上游时对照 appflowy-editor
/// #1230、#1250 和 NonDeltaTextInputService.updateEditingValue 的回滚逻辑。
VoidCallback? bindDiaryIme(af.EditorState state) {
  final keyboard = state.service.keyboardService;
  // ignore: invalid_use_of_visible_for_testing_member
  if (keyboard is! af.KeyboardServiceWidgetState) return null;
  final input = keyboard.textInputService;
  if (input is! NonDeltaTextInputService) return null;

  final insert = input.onInsert;
  final replace = input.onReplace;
  final delete = input.onDelete;
  final update = input.onNonTextUpdate;

  Future<bool> dispatch<T extends TextEditingDelta>(
    T delta,
    Future<bool> Function(T) next,
  ) async {
    if (AppPlatform.isMobile) {
      // 删除和替换依赖旧文字的偏移。输入法可能仍在编辑上一段，甚至
      // 两段等长也会删错字。丢弃失效的差异，按当前段落重新同步连接。
      final selection = state.selection;
      if (selection != null &&
          selection.isSingle &&
          (delta is TextEditingDeltaDeletion ||
              delta is TextEditingDeltaReplacement)) {
        final text = state
            .getNodeAtPath(selection.start.path)
            ?.delta
            ?.toPlainText();
        if (text != null && text != delta.oldText) {
          input.clearComposingTextRange();
          if (input.attached) keyboard.enableKeyBoard(selection);
          return true;
        }
      }

      // 上游会拼接前一次的起点和本次的终点。移动端组字起点也会变，
      // 回写旧起点会令 Android 重启输入法。只结束组字时光标可能没动，
      // 不会重新 attach，必须同时恢复按键处理（尤其是退格）。
      final range = delta.composing;
      final composing = range.isValid && !range.isCollapsed;
      input.composingTextRange = composing ? range : TextRange.empty;
      keyboard.enableIMEShortcuts = !composing;

      if (delta is TextEditingDeltaInsertion &&
          delta.insertionOffset != selection?.start.offset &&
          !delta.textInserted.contains('\n') &&
          await _insertAwayFromCaret(state, delta)) {
        return true;
      }
    }

    // 拦截器接管粘贴时，上游返回 false，会把平台状态退回粘贴之前。
    // 如果事务已通过选区更新发出了新的编辑值，必须保留它，否则下一次
    // 删除会用旧段落的偏移改新段落。未改变编辑值的拦截仍由上游回滚。
    final received = input.currentTextEditingValue;
    final applied = await next(delta);
    return applied || !identical(input.currentTextEditingValue, received);
  }

  input.onInsert = (delta) => dispatch(delta, insert);
  input.onReplace = (delta) => dispatch(delta, replace);
  input.onDelete = (delta) => dispatch(delta, delete);
  input.onNonTextUpdate = (delta) => dispatch(delta, update);
  return () {
    input
      ..onInsert = insert
      ..onReplace = replace
      ..onDelete = delete
      ..onNonTextUpdate = update;
  };
}

/// 语音回补标点或光标留在组字开头时，平台插入点不一定是文档光标。
/// 只接手可精确对应的段内插入，普通打字、跨块编辑仍走原快捷键和拦截器。
Future<bool> _insertAwayFromCaret(
  af.EditorState state,
  TextEditingDeltaInsertion delta,
) async {
  final selection = state.selection;
  final offset = delta.insertionOffset;
  if (selection == null ||
      !selection.isCollapsed ||
      offset < 0 ||
      offset > delta.oldText.length) {
    return false;
  }
  final path = selection.start.path;
  final node = state.getNodeAtPath(path);
  if (node == null || node.delta?.toPlainText() != delta.oldText) return false;
  final transaction = state.transaction
    ..insertText(
      node,
      offset,
      delta.textInserted,
      toggledAttributes: state.toggledStyle,
      sliceAttributes: state.sliceUpcomingAttributes,
    )
    ..afterSelection = af.Selection.single(
      path: path,
      startOffset: delta.selection.baseOffset,
      endOffset: delta.selection.extentOffset,
    );
  await state.apply(transaction);
  return true;
}
