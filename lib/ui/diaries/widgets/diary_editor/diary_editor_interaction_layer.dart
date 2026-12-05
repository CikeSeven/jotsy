import 'package:appflowy_editor/appflowy_editor.dart' as af;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import '../../../widgets/soft_keyboard_selection_keys.dart';
import '../../controllers/diary_editor_controller.dart';
import '../../controllers/diary_quote_annotation_controller.dart';
import 'diary_block_handle_layer.dart';
import 'diary_block_select_target.dart';
import 'diary_editor_keyboard_reopen.dart';
import 'diary_editor_selection_gestures.dart';
import 'diary_editor_selection_toolbar.dart';
import 'diary_editor_viewport.dart';
import 'diary_embed_keys.dart';
import 'diary_find_revealer.dart';
import 'diary_quote_tap_layer.dart';
import 'diary_read_only_shortcuts.dart';
import 'diary_thumbnail_reorder_layer.dart';

/// 原生正文外围的交互层：手机选区菜单、软键盘扩选兼容、点回插入点重新弹出
/// 键盘与点文末空白处补可写的行（[DiaryEditorKeyboardReopen]）、编辑态段落
/// 把手、长按拖动小图排序（[DiaryThumbnailReorderLayer]）与光标避让，以及
/// 查找时把当前匹配滚进视野（[DiaryFindRevealer]，编辑与只读正文都有）。
/// 与块注册/主题解析分开，键盘约束变化时只更新这一层。
class DiaryEditorInteractionLayer extends StatelessWidget {
  const DiaryEditorInteractionLayer({
    super.key,
    required this.controller,
    required this.editor,
    required this.shrinkWrap,
    required this.textSelection,
    required this.inlineHeight,
    required this.coveredHeight,
    required this.revealPath,
    required this.blockDragRelay,
    this.floatingCursorRelay,
    this.pinPath,
    this.contentLeft = 0,
    this.childIndent = 28,
    this.focusNode,
    this.quoteAnnotations,
    this.onTapQuote,
  });
  final DiaryEditorController controller;
  final af.AppFlowyEditor editor;
  final bool shrinkWrap;
  final bool textSelection;
  final double inlineHeight;
  final double coveredHeight;
  final FocusNode? focusNode;
  final void Function(af.Path) revealPath;

  /// 段落选择模式里块上的长按交给把手层拖动整组（见 [DiaryBlockDragRelay]）。
  final DiaryBlockDragRelay blockDragRelay;

  /// 软键盘浮动光标兜底与边缘自动滚动之间的桥接（见 [DiaryFloatingCursorRelay]）。
  final DiaryFloatingCursorRelay? floatingCursorRelay;

  /// 让顶层块停在列表视口的给定比例处，见 [DiaryBlockHandleLayer.pinPath]。
  final void Function(af.Path path, double alignment)? pinPath;

  /// 编辑器左内边距，段落把手画在这块边距里。
  final double contentLeft;

  /// 子块相对父块的缩进（行首标记列宽），子块的把手画在这段缩进里。
  final double childIndent;

  /// 正文引用评论标注控制器与点按回调；为空时不接管引用点按与悬停。
  final DiaryQuoteAnnotationController? quoteAnnotations;
  final ValueChanged<List<String>>? onTapQuote;
  @override
  Widget build(BuildContext context) {
    // 手机选区把手手势只在移动端可选字时启用；收缩嵌入阅读页时，末行向下
    // 伸出的把手触控区由 [DiaryEditorSelectionGestures] 经 OverlayPortal
    // 接管，不再给正文下方追加占位高度，避免手机端预览页与阅读式编辑页
    // 正文到“最后编辑于”等页尾的间距不一致（#460）。
    final mobileSelection =
        textSelection &&
        (Theme.of(context).platform == TargetPlatform.android ||
            Theme.of(context).platform == TargetPlatform.iOS);
    // 始终挂着（只读时自行跳过），只读切换时不改变外层结构、不重建编辑器。
    final reopen = DiaryEditorKeyboardReopen(
      controller: controller,
      consumeClaimedPointer: quoteAnnotations?.consumeClaimedTapPointer,
      child: editor,
    );
    // 编辑与只读正文共用放大的把手触控区（#190）；同样始终挂着，不在手机或
    // 不可选字时不接管触点。
    final native = DiaryQuoteTapLayer(
      editorController: controller,
      quoteAnnotations: quoteAnnotations,
      onTapQuote: onTapQuote,
      child: DiaryEditorSelectionGestures(
        controller: controller,
        enabled: mobileSelection,
        pageScroll: shrinkWrap,
        coveredHeight: shrinkWrap ? 0 : coveredHeight,
        floatingCursorRelay: floatingCursorRelay,
        child: reopen,
      ),
    );
    final content = SoftKeyboardSelectionKeys(
      onExtendSelection: (key) {
        final focusContext = primaryFocus?.context;
        final focusedEditor = focusContext
            ?.findAncestorWidgetOfExactType<af.AppFlowyEditor>();
        if (focusedEditor?.editorState != controller.state ||
            controller.state.selection == null) {
          return false;
        }
        if (handleDiaryEmbedExtendSelectionKey(controller.state, key)) {
          return true;
        }
        final command = key == LogicalKeyboardKey.arrowLeft
            ? af.moveCursorLeftSelectCommand
            : key == LogicalKeyboardKey.arrowRight
            ? af.moveCursorRightSelectCommand
            : key == LogicalKeyboardKey.arrowUp
            ? af.moveCursorUpSelectCommand
            : key == LogicalKeyboardKey.arrowDown
            ? af.moveCursorDownSelectCommand
            : key == LogicalKeyboardKey.home
            ? af.moveCursorBeginSelectCommand
            : key == LogicalKeyboardKey.end
            ? af.moveCursorEndSelectCommand
            : null;
        return command?.handler(controller.state) == KeyEventResult.handled;
      },
      child: DiaryEditorSelectionToolbar(
        controller: controller,
        enabled: textSelection,
        pageScroll: shrinkWrap,
        coveredHeight: shrinkWrap ? 0 : coveredHeight,
        child: shrinkWrap
            ? SizedBox(height: inlineHeight, child: native)
            : native,
      ),
    );
    if (controller.readOnly) {
      return DiaryReadOnlyShortcuts(
        controller: controller,
        enabled: textSelection,
        focusNode: focusNode,
        // 预览页的查找：当前匹配滚进视野（收缩嵌入时滚外层页面）。
        child: DiaryFindRevealer(
          controller: controller,
          coveredHeight: coveredHeight,
          pageScroll: shrinkWrap,
          revealPath: shrinkWrap ? null : revealPath,
          child: content,
        ),
      );
    }
    final handles = DiaryBlockHandleLayer(
      controller: controller,
      relay: blockDragRelay,
      focusNode: focusNode,
      contentLeft: contentLeft,
      childIndent: childIndent,
      coveredHeight: shrinkWrap ? 0 : coveredHeight,
      pinPath: pinPath,
      revealPath: revealPath,
      // 长按小图拖动排序（只在编辑态）：拖动宿主在正文之上，格子在并排的
      // 小图里登记。
      child: DiaryThumbnailReorderLayer(
        controller: controller,
        coveredHeight: shrinkWrap ? 0 : coveredHeight,
        child: content,
      ),
    );
    return shrinkWrap
        ? DiaryFindRevealer(
            controller: controller,
            coveredHeight: 0,
            pageScroll: true,
            child: handles,
          )
        : DiaryEditorViewport(
            controller: controller,
            focusNode: focusNode,
            coveredHeight: coveredHeight,
            revealPath: revealPath,
            floatingCursorRelay: floatingCursorRelay,
            // 查找的当前匹配滚进视野（查找框有焦点时正文的视口不揭示光标）。
            child: DiaryFindRevealer(
              controller: controller,
              coveredHeight: coveredHeight,
              revealPath: revealPath,
              child: handles,
            ),
          );
  }
}
