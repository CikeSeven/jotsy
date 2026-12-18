import 'dart:async';

import 'package:appflowy_editor/appflowy_editor.dart' as af;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/services/app_platform.dart';
import '../../controllers/diary_editor_clipboard.dart';
import '../../controllers/diary_editor_controller.dart';

/// 桌面只读正文的复制与全选。选中文字时接管该正文的焦点，不连接输入法，
/// 也不开放上游的编辑命令；翻页、Esc 等按键继续交给页面。
///
/// 仅在只读正文自身持有主焦点（`hasPrimaryFocus`）时拦截 `Ctrl / ⌘ + C/A`：
/// 虚拟化预览页把页头（标题 [AppSelectionArea]）与页尾（留言、AI 回应等）
/// 作为 sliver 放在编辑器滚动视图内，子孙焦点控件触发快捷键时必须直接放行，
/// 让事件继续冒泡给顶层 `DefaultTextEditingShortcuts` 触发各自的复制与全选。
class DiaryReadOnlyShortcuts extends StatefulWidget {
  const DiaryReadOnlyShortcuts({
    super.key,
    required this.controller,
    required this.enabled,
    required this.child,
    this.focusNode,
  });

  final DiaryEditorController controller;
  final bool enabled;
  final Widget child;
  final FocusNode? focusNode;

  @override
  State<DiaryReadOnlyShortcuts> createState() => _DiaryReadOnlyShortcutsState();
}

class _DiaryReadOnlyShortcutsState extends State<DiaryReadOnlyShortcuts> {
  static const SingleActivator _copyDesktop = SingleActivator(
    LogicalKeyboardKey.keyC,
    control: true,
  );
  static const SingleActivator _copyMac = SingleActivator(
    LogicalKeyboardKey.keyC,
    meta: true,
  );
  static const SingleActivator _selectAllDesktop = SingleActivator(
    LogicalKeyboardKey.keyA,
    control: true,
  );
  static const SingleActivator _selectAllMac = SingleActivator(
    LogicalKeyboardKey.keyA,
    meta: true,
  );

  final FocusNode _ownFocus = FocusNode(debugLabel: 'readonly_diary');
  FocusNode get _focus => widget.focusNode ?? _ownFocus;

  @override
  void initState() {
    super.initState();
    widget.controller.state.selectionNotifier.addListener(_onSelection);
  }

  @override
  void didUpdateWidget(DiaryReadOnlyShortcuts oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.state.selectionNotifier.removeListener(_onSelection);
      widget.controller.state.selectionNotifier.addListener(_onSelection);
    }
  }

  void _onSelection() {
    if (!AppPlatform.isDesktop || !widget.enabled) return;
    final state = widget.controller.state;
    final selection = state.selection;
    if (selection == null) return;
    // 选中文字或由用户点击正文触发选区时接管焦点：既支持 Ctrl / ⌘ + C/A，
    // 也能让标题等 AppSelectionArea 失焦收起旧高亮，避免同时残留两处选区。
    if (!selection.isCollapsed ||
        state.selectionUpdateReason == af.SelectionUpdateReason.uiEvent) {
      _focus.requestFocus();
    }
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    // 只有只读正文自身持有主焦点时才处理快捷键；页头标题或页尾留言 / AI 回应
    // 里的 AppSelectionArea / 输入框持有焦点时 `hasPrimaryFocus` 为 false，
    // 直接放行交给它们的 Action 与顶层文本快捷键表。
    if (!node.hasPrimaryFocus || widget.controller.state.isDisposed) {
      return KeyEventResult.ignored;
    }
    final apple = AppPlatform.isMacOS;
    final copyActivator = apple ? _copyMac : _copyDesktop;
    if (copyActivator.accepts(event, HardwareKeyboard.instance)) {
      final selection = widget.controller.selection;
      if (selection == null || selection.isCollapsed) {
        return KeyEventResult.ignored;
      }
      unawaited(DiaryEditorClipboard.copy(widget.controller));
      return KeyEventResult.handled;
    }
    final selectAllActivator = apple ? _selectAllMac : _selectAllDesktop;
    if (selectAllActivator.accepts(event, HardwareKeyboard.instance)) {
      return af.selectAllCommand.handler(widget.controller.state);
    }
    return KeyEventResult.ignored;
  }

  @override
  void dispose() {
    widget.controller.state.selectionNotifier.removeListener(_onSelection);
    _ownFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!AppPlatform.isDesktop || !widget.enabled) return widget.child;
    return Focus(
      focusNode: _focus,
      onKeyEvent: _handleKeyEvent,
      child: widget.child,
    );
  }
}
