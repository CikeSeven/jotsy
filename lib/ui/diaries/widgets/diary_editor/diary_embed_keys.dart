import 'dart:async';

import 'package:appflowy_editor/appflowy_editor.dart' as af;
// 上游浮动光标入口依赖未导出的句柄键与拖动枚举；这里仅在找不到上游折叠
// 把手（如 Android 端未挂载该 key）时接手，复用上游固定版本的拖动方式。
// ignore: implementation_imports
import 'package:appflowy_editor/src/editor/editor_component/service/selection/mobile_selection_service.dart'
    show
        MobileSelectionDragMode,
        MobileSelectionServiceWidget,
        disableMagnifier;
// ignore: implementation_imports
import 'package:appflowy_editor/src/render/selection/mobile_basic_handle.dart'
    show HandleType;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../../../core/services/app_platform.dart';
import '../../controllers/diary_embed_editing.dart';
import '../../controllers/diary_embed_navigation.dart';
import '../../controllers/diary_embed_selection.dart';
import '../../controllers/diary_table_selection.dart';
import 'diary_editor_selection_gestures.dart';
import 'diary_embed_caret_input.dart';

/// 嵌入块（图片、视频、分隔线、卡片等）旁边与块上的退格、Delete、回车、
/// 打字与方向键 / 浮动光标导航，规则见 diary_embed_editing.dart 与
/// diary_embed_navigation.dart。

af.CommandShortcutEvent _embedNavCommand(
  String key,
  String description,
  String command,
  bool Function(af.EditorState) run, {
  String? macOSCommand,
}) => af.CommandShortcutEvent(
  key: key,
  getDescription: () => description,
  command: command,
  macOSCommand: macOSCommand,
  handler: (state) =>
      run(state) ? KeyEventResult.handled : KeyEventResult.ignored,
);

/// 嵌入块（含并排小图）的方向键与 Home / End 导航：排在表格快捷键之后、
/// 上游 `standardCommandShortcutEvents` 之前（上游在非文字块上会抛
/// `UnimplementedError` 或沿同排小图横跳）。
List<af.CommandShortcutEvent> diaryEmbedNavigationCommands() => [
  _embedNavCommand(
    'diary_embed_arrow_left',
    'move cursor left across embeds',
    'arrow left',
    (s) => moveDiaryEmbedHorizontal(s, forward: false),
  ),
  _embedNavCommand(
    'diary_embed_arrow_right',
    'move cursor right across embeds',
    'arrow right',
    (s) => moveDiaryEmbedHorizontal(s, forward: true),
  ),
  _embedNavCommand(
    'diary_embed_arrow_up',
    'move cursor up across embeds',
    'arrow up',
    (s) => moveDiaryEmbedVertical(s, up: true),
  ),
  _embedNavCommand(
    'diary_embed_arrow_down',
    'move cursor down across embeds',
    'arrow down',
    (s) => moveDiaryEmbedVertical(s, up: false),
  ),
  _embedNavCommand(
    'diary_embed_home',
    'move cursor to start of embed row',
    'home',
    (s) => moveDiaryEmbedLineEdge(s, toEnd: false),
    macOSCommand: 'cmd+arrow left',
  ),
  _embedNavCommand(
    'diary_embed_end',
    'move cursor to end of embed row',
    'end',
    (s) => moveDiaryEmbedLineEdge(s, toEnd: true),
    macOSCommand: 'cmd+arrow right',
  ),
  _embedNavCommand(
    'diary_embed_shift_arrow_left',
    'extend selection left across embeds',
    'shift+arrow left',
    (s) => moveDiaryEmbedHorizontal(s, forward: false, extend: true),
  ),
  _embedNavCommand(
    'diary_embed_shift_arrow_right',
    'extend selection right across embeds',
    'shift+arrow right',
    (s) => moveDiaryEmbedHorizontal(s, forward: true, extend: true),
  ),
  _embedNavCommand(
    'diary_embed_shift_arrow_up',
    'extend selection up across embeds',
    'shift+arrow up',
    (s) => moveDiaryEmbedVertical(s, up: true, extend: true),
  ),
  _embedNavCommand(
    'diary_embed_shift_arrow_down',
    'extend selection down across embeds',
    'shift+arrow down',
    (s) => moveDiaryEmbedVertical(s, up: false, extend: true),
  ),
  _embedNavCommand(
    'diary_embed_shift_home',
    'extend selection to start of embed row',
    'shift+home',
    (s) => moveDiaryEmbedLineEdge(s, toEnd: false, extend: true),
    macOSCommand: 'cmd+shift+arrow left',
  ),
  _embedNavCommand(
    'diary_embed_shift_end',
    'extend selection to end of embed row',
    'shift+end',
    (s) => moveDiaryEmbedLineEdge(s, toEnd: true, extend: true),
    macOSCommand: 'cmd+shift+arrow right',
  ),
];

/// 软键盘“选择”模式（`SoftKeyboardSelectionKeys`）的扩选按键：先交给嵌入块
/// 规则，不适用时返回 false 交回上游。
bool handleDiaryEmbedExtendSelectionKey(
  af.EditorState state,
  LogicalKeyboardKey key,
) {
  if (key == LogicalKeyboardKey.arrowLeft) {
    return moveDiaryEmbedHorizontal(state, forward: false, extend: true);
  }
  if (key == LogicalKeyboardKey.arrowRight) {
    return moveDiaryEmbedHorizontal(state, forward: true, extend: true);
  }
  if (key == LogicalKeyboardKey.arrowUp) {
    return moveDiaryEmbedVertical(state, up: true, extend: true);
  }
  if (key == LogicalKeyboardKey.arrowDown) {
    return moveDiaryEmbedVertical(state, up: false, extend: true);
  }
  if (key == LogicalKeyboardKey.home) {
    return moveDiaryEmbedLineEdge(state, toEnd: false, extend: true);
  }
  if (key == LogicalKeyboardKey.end) {
    return moveDiaryEmbedLineEdge(state, toEnd: true, extend: true);
  }
  return false;
}

bool _deleteNonCollapsedEmbedSelection(af.EditorState state) {
  final selection = state.selection;
  if (selection == null ||
      selection.isCollapsed ||
      diarySelectionTouchesTable(state, selection) ||
      !diarySelectionTouchesEmbed(state, selection)) {
    return false;
  }
  unawaited(deleteDiaryEmbedSelection(state, selection));
  return true;
}

/// 硬键盘退格（手机上输入法在段首也按退格键发出）：在 DiaryEditor 的
/// 快捷键列表里紧排在上游 `backspaceCommand` 之前，即上游“段首转正文”与
/// 表格规则之后。
final af.CommandShortcutEvent diaryEmbedBackspaceCommand =
    af.CommandShortcutEvent(
      key: 'diary_embed_backspace',
      getDescription: () => 'backspace next to an embed',
      command: 'backspace, shift+backspace',
      handler: (state) =>
          (_deleteNonCollapsedEmbedSelection(state) ||
              backspaceDiaryEmbed(state))
          ? KeyEventResult.handled
          : KeyEventResult.ignored,
    );

/// 桌面的 Delete：紧排在上游 `deleteCommand` 之前。
final af.CommandShortcutEvent diaryEmbedDeleteCommand = af.CommandShortcutEvent(
  key: 'diary_embed_delete',
  getDescription: () => 'delete next to an embed',
  command: 'delete, shift+delete',
  handler: (state) =>
      (_deleteNonCollapsedEmbedSelection(state) ||
          deleteForwardDiaryEmbed(state))
      ? KeyEventResult.handled
      : KeyEventResult.ignored,
);

/// 软键盘（与桌面的文字输入）经输入法发来的编辑：上游把它们直接交给自己的
/// 插入 / 删除 / 替换，不经快捷键列表，只能从这里接手（排在
/// DiaryTableKeyboardInterceptor 与 DiaryMultilineInputInterceptor 之后，
/// 已确认的多行 / Markdown 粘贴先走多行粘贴链路）。
///
/// - 删除：手机上段首退格与块上的退格走的就是这里——上游在输入法的编辑值
///   前垫了一个空格占位，退格删掉的是这个占位，不会发出退格键。触及嵌入块
///   的非折叠选区也经 [deleteDiaryEmbedSelection] 删除。段内的字符删除
///   （含组字中）与其余非折叠选区照旧交给上游；标题、列表等可转为正文的块
///   也先交给上游转换，下一次退格才轮到这里。
/// - 插入 / 替换（打字、组字、粘贴的文字）：触及嵌入块的非折叠选区先按
///   [deleteDiaryEmbedSelection] 删掉再插入；插入点停在嵌入块上时先在那一侧
///   补一行、插入点挪进去，再放行，由上游照常写进这一行
///   （`openDiaryLineAtEmbedCaret`）；换行则只补行（同回车规则）。
/// - 选区变化（输入法里拖动光标等）：插入点停在嵌入块上时不交给上游——上游
///   会按输入法的偏移把插入点挪到块的另一侧。
///
/// 拦截后上游会把输入法退回这次编辑之前的值（它以为这次没生效）；插入点
/// 换了地方（删掉空行、删掉块、挪到块上），所以每次都等那次退回之后再按
/// 当前选区重新同步一次输入法（DiaryEmbedCaretInput.sync），免得下一次输入
/// 按旧行的文字计算。编辑值相同时不会再发给输入法。
class DiaryEmbedKeyboardInterceptor
    extends af.AppFlowyKeyboardServiceInterceptor {
  DiaryEmbedKeyboardInterceptor({this.floatingCursorRelay});

  /// 浮动光标兜底与 `DiaryEditorSelectionGestures` 的边缘自动滚动桥接。
  final DiaryFloatingCursorRelay? floatingCursorRelay;

  @override
  Future<bool> interceptDelete(
    TextEditingDeltaDeletion deletion,
    af.EditorState editorState,
  ) async {
    final selection = editorState.selection;
    if (selection == null) return false;
    if (!selection.isCollapsed) {
      if (diarySelectionTouchesTable(editorState, selection) ||
          !diarySelectionTouchesEmbed(editorState, selection)) {
        return false;
      }
      final handled = await deleteDiaryEmbedSelection(editorState, selection);
      if (handled) _resync(editorState);
      return handled;
    }
    if (deletion.composing.isValid || !deletion.deletedRange.isCollapsed) {
      return false;
    }
    final node = editorState.getNodeAtPath(selection.end.path);
    if (node == null || af.convertibleBlockTypes.contains(node.type)) {
      return false;
    }
    if (!backspaceDiaryEmbed(editorState)) return false;
    _resync(editorState);
    return true;
  }

  @override
  Future<bool> interceptInsert(
    TextEditingDeltaInsertion insertion,
    af.EditorState editorState,
    List<af.CharacterShortcutEvent> characterShortcutEvents,
  ) async {
    final replaced = await _replaceEmbedSelection(
      editorState,
      insertion.textInserted,
    );
    if (replaced != null) return replaced;
    if (diaryEmbedAtCaret(editorState) == null) return false;
    if (insertion.textInserted == '\n') {
      insertDiaryLineAtEmbed(editorState);
      _resync(editorState);
      return true;
    }
    // 补好行后放行：上游把这次输入写进新的一行。
    openDiaryLineAtEmbedCaret(editorState);
    return false;
  }

  @override
  Future<bool> interceptReplace(
    TextEditingDeltaReplacement replacement,
    af.EditorState editorState,
    List<af.CharacterShortcutEvent> characterShortcutEvents,
  ) async {
    final replaced = await _replaceEmbedSelection(
      editorState,
      replacement.replacementText,
    );
    if (replaced != null) return replaced;
    openDiaryLineAtEmbedCaret(editorState);
    return false;
  }

  Future<bool?> _replaceEmbedSelection(
    af.EditorState editorState,
    String text,
  ) async {
    final selection = editorState.selection;
    if (selection == null ||
        selection.isCollapsed ||
        diarySelectionTouchesTable(editorState, selection) ||
        !diarySelectionTouchesEmbed(editorState, selection)) {
      return null;
    }
    if (!await deleteDiaryEmbedSelection(editorState, selection)) return null;
    if (editorState.isDisposed) return true;
    if (text == '\n') {
      if (insertDiaryLineAtEmbed(editorState)) {
        _resync(editorState);
        return true;
      }
      return false;
    }
    if (text.isNotEmpty) {
      openDiaryLineAtEmbedCaret(editorState);
      await editorState.insertTextAtCurrentSelection(text);
    }
    _resync(editorState);
    return true;
  }

  @override
  Future<bool> interceptNonTextUpdate(
    TextEditingDeltaNonTextUpdate nonTextUpdate,
    af.EditorState editorState,
    List<af.CharacterShortcutEvent> characterShortcutEvents,
  ) async => diaryEmbedAtCaret(editorState) != null;

  @override
  Future<bool> interceptPerformAction(
    TextInputAction action,
    af.EditorState editorState,
  ) async {
    if (action != TextInputAction.newline ||
        !insertDiaryLineAtEmbed(editorState)) {
      return false;
    }
    _resync(editorState);
    return true;
  }

  /// 浮动光标（iOS 长按空格拖动，以及部分 Android 输入法发来的
  /// `updateFloatingCursor`）的起点。上游依赖 `HandleType.collapsed.key` 的
  /// `currentContext`，但上游 Android 折叠把手未挂该 key，导致事件被直接
  /// 丢弃；这里在找不到上游把手时按当前光标全局几何兜底接手，并经
  /// [floatingCursorRelay] 接入 `DiaryEditorSelectionGestures` 的可见范围
  /// 夹取与边缘自动滚动。
  Offset? _floatingOrigin;
  bool _floatingViaPan = false;
  bool _floatingMoved = false;

  /// 编辑器卸载或换绑控制器时收尾残留的浮动光标状态。
  void resetFloatingCursor() {
    if (_floatingViaPan) disableMagnifier = false;
    _floatingOrigin = null;
    _floatingViaPan = false;
    _floatingMoved = false;
    floatingCursorRelay?.end?.call();
  }

  @override
  Future<bool> interceptFloatingCursor(
    RawFloatingCursorPoint point,
    af.EditorState editorState,
  ) async {
    if (!AppPlatform.isMobile) return false;
    switch (point.state) {
      case FloatingCursorDragState.Start:
        if (HandleType.collapsed.key.currentContext != null) {
          resetFloatingCursor();
          return false;
        }
        final origin = _caretCenter(editorState);
        if (origin == null) return false;
        _floatingOrigin = origin;
        _floatingMoved = false;
        _floatingViaPan = _hasMobileSelectionService(editorState);
        if (_floatingViaPan) {
          disableMagnifier = true;
          editorState.service.selectionService.onPanStart(
            DragStartDetails(
              globalPosition: origin,
              localPosition: Offset.zero,
            ),
            MobileSelectionDragMode.cursor,
          );
        }
        floatingCursorRelay?.start?.call(
          origin,
          (clamped) => _applyFloatingCursor(editorState, clamped),
        );
        return true;

      case FloatingCursorDragState.Update:
        final origin = _floatingOrigin;
        if (origin == null) return false;
        final delta = point.offset;
        if (delta == null) return true;
        // 首次尚未实际拖动时的 0 位移事件不触发边缘自动滚动（避免光标原本停在
        // 可见区边缘时一长按空格就自己滚动）。
        if (!_floatingMoved && delta == Offset.zero) return true;
        _floatingMoved = true;
        final target = origin + delta;
        final relayUpdate = floatingCursorRelay?.update;
        if (relayUpdate != null) {
          relayUpdate(target);
        } else {
          _applyFloatingCursor(editorState, target);
        }
        return true;

      case FloatingCursorDragState.End:
        if (_floatingOrigin == null) return false;
        final viaPan = _floatingViaPan;
        _floatingOrigin = null;
        _floatingViaPan = false;
        _floatingMoved = false;
        floatingCursorRelay?.end?.call();
        if (viaPan) {
          disableMagnifier = false;
          if (!editorState.isDisposed) {
            editorState.service.selectionService.onPanEnd(
              DragEndDetails(),
              MobileSelectionDragMode.cursor,
            );
          }
        }
        return true;
    }
  }

  void _applyFloatingCursor(af.EditorState editorState, Offset target) {
    if (editorState.isDisposed) return;
    final selectionService = editorState.service.selectionService;
    if (_floatingViaPan) {
      disableMagnifier = true;
      selectionService.onPanUpdate(
        DragUpdateDetails(globalPosition: target),
        MobileSelectionDragMode.cursor,
      );
    } else {
      final position = selectionService.getPositionInOffset(target);
      if (position != null) {
        selectionService.updateSelection(af.Selection.collapsed(position));
      }
    }
  }

  static Offset? _caretCenter(af.EditorState editorState) {
    final selection = editorState.selection;
    if (selection == null) return null;
    final node = editorState.getNodeAtPath(selection.end.path);
    final selectable = node?.selectable;
    final local = selectable?.getCursorRectInPosition(selection.end);
    if (selectable == null || local == null) return null;
    return selectable.transformRectToGlobal(local).center;
  }

  static bool _hasMobileSelectionService(af.EditorState editorState) {
    var mobile = false;
    editorState.service.selectionServiceKey.currentContext?.visitChildElements((
      element,
    ) {
      mobile = element.widget is MobileSelectionServiceWidget;
    });
    return mobile;
  }

  /// 上游的退回发生在本次拦截返回后的微任务里，计时器排在它之后。
  static void _resync(af.EditorState editorState) {
    Timer.run(() => DiaryEmbedCaretInput.sync(editorState));
  }
}
