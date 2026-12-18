import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show SelectedContent;

import 'app_text_context_menu.dart';

/// 只读文字的选区：长按（桌面拖选 / 右键）选字，菜单用应用统一的选区菜单
/// （手机为贴着选区的玻璃胶囊、桌面为指针处的竖排菜单，见
/// [AppTextSelectionMenu.adaptive]），与输入框的 [appTextContextMenuBuilder]
/// 同一套菜单项：复制、全选等取自 Flutter 给的 `contextMenuButtonItems`，
/// 手机上另补「分享」（选中的文字经 `onSelectionChanged` 记下）。
///
/// 用在不经输入框、也不是日记正文的只读文字上（AI 对话的回答、问题气泡
/// 等）。里面的按钮、链接照常可点；同一块里的几段文字可以连着选。
class AppSelectionArea extends StatefulWidget {
  const AppSelectionArea({super.key, required this.child});

  final Widget child;

  @override
  State<AppSelectionArea> createState() => _AppSelectionAreaState();
}

class _AppSelectionAreaState extends State<AppSelectionArea> {
  final FocusNode _focusNode = FocusNode(debugLabel: 'app_selection_area');

  /// 当前选中的文字（分享与跳过空选区复制共用）；不在 build 里读，免得选区一变就重建子树。
  String _selected = '';

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Actions(
      actions: <Type, Action<Intent>>{
        // Flutter 的 SelectableRegion._copy() 对空/折叠选区也会把空字符串写入
        // 剪贴板，单击只读文字后误按 Ctrl / ⌘ + C 会清空原有剪贴板（#570）。
        // 利用 SelectableRegion 对 CopySelectionTextIntent 开放的 Action.overridable，
        // 选区为空时禁用复制动作，保留原剪贴板内容。
        CopySelectionTextIntent: _NonEmptyCopySelectionAction(
          isOwnFocus: () => _focusNode.hasPrimaryFocus,
          hasSelection: () => _selected.isNotEmpty,
        ),
      },
      child: SelectionArea(
        focusNode: _focusNode,
        onSelectionChanged: (SelectedContent? content) =>
            _selected = content?.plainText ?? '',
        contextMenuBuilder:
            (BuildContext context, SelectableRegionState state) {
              final items = state.contextMenuButtonItems;
              final actions = appTextMenuActionsFromButtonItems(context, items);
              final hasShare = items.any(
                (ContextMenuButtonItem item) =>
                    item.type == ContextMenuButtonType.share,
              );
              if (!hasShare) {
                final share = appTextShareAction(
                  context,
                  _selected,
                  beforeShare: state.hideToolbar,
                );
                if (share != null) actions.add(share);
              }
              return AppTextSelectionMenu.adaptive(
                anchors: state.contextMenuAnchors,
                actions: actions,
                onDismiss: state.hideToolbar,
              );
            },
        child: widget.child,
      ),
    );
  }
}

/// 跳过空选区的 `CopySelectionTextIntent` 覆写动作。
///
/// 仅在本 [AppSelectionArea] 自身持有主焦点（`isOwnFocus()`）且无非空选区时
/// 返回禁用，避免覆盖内部其他可编辑控件自身的复制行为。
class _NonEmptyCopySelectionAction
    extends ContextAction<CopySelectionTextIntent> {
  _NonEmptyCopySelectionAction({
    required this.isOwnFocus,
    required this.hasSelection,
  });

  final bool Function() isOwnFocus;
  final bool Function() hasSelection;

  @override
  bool get isActionEnabled =>
      isOwnFocus() ? hasSelection() : (callingAction?.isActionEnabled ?? false);

  @override
  bool isEnabled(CopySelectionTextIntent intent, [BuildContext? context]) {
    if (isOwnFocus()) {
      return hasSelection();
    }
    final fallback = callingAction;
    if (fallback is ContextAction<CopySelectionTextIntent>) {
      return fallback.isEnabled(intent, context);
    }
    return fallback?.isEnabled(intent) ?? false;
  }

  @override
  Object? invoke(CopySelectionTextIntent intent, [BuildContext? context]) {
    if (isOwnFocus() && !hasSelection()) {
      return null;
    }
    final fallback = callingAction;
    if (fallback is ContextAction<CopySelectionTextIntent>) {
      return fallback.invoke(intent, context);
    }
    return fallback?.invoke(intent);
  }
}
