import 'package:appflowy_editor/appflowy_editor.dart' as af;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import 'diary_block_selection_container.dart';
import 'diary_node_path_cache.dart';

/// 嵌入块里自己处理点按的内容（图片、播放器、附件条、日记卡片）。块里这层
/// 以外的地方——图片右侧的空白、上下留白、整条分隔线——算块旁的空白：
/// 点在那里，插入点停到块的左侧或右侧、键盘弹出（DiaryEditorKeyboardReopen
/// → DiaryEmbedCaretInput）；点在内容上仍交给内容自己（看图、播放、打开
/// 卡片），不弹键盘。块上的插入点也画在这层的边上。
///
/// 只是一个标记：不参与命中测试、不改布局，按几何判断（[contains] /
/// [rectIn]）。
class DiaryEmbedContent extends SingleChildRenderObjectWidget {
  const DiaryEmbedContent({super.key, required super.child});

  static _RenderDiaryEmbedContent? _find(RenderObject block) {
    _RenderDiaryEmbedContent? found;
    void visit(RenderObject object) {
      if (found != null) return;
      if (object is _RenderDiaryEmbedContent) {
        found = object;
        return;
      }
      object.visitChildren(visit);
    }

    visit(block);
    return found;
  }

  /// [block] 的渲染子树里，内容标记是否盖住全局坐标 [position]。
  static bool contains(RenderObject block, Offset position) {
    final content = _find(block);
    if (content == null || !content.hasSize) return false;
    final local = content.globalToLocal(position);
    return (Offset.zero & content.size).contains(local);
  }

  /// 内容在 [block] 里的矩形；没有内容标记（分隔线等）时为整块。
  static Rect rectIn(RenderBox block) {
    final content = _find(block);
    if (content == null || !content.hasSize || !content.attached) {
      return Offset.zero & block.size;
    }
    return content.localToGlobal(Offset.zero, ancestor: block) & content.size;
  }

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderDiaryEmbedContent();
}

class _RenderDiaryEmbedContent extends RenderProxyBox {}

/// 独占一行、没有文字的块（媒体、分隔线、日记链接卡片）共用的块级选区：
/// 整块只有两个插入点位置，偏移 0 在内容左侧、1 在右侧（[DiaryEmbedContent]
/// 的边上，图片比列宽窄时就紧贴着画面），画成闪烁的竖线、与内容等高；范围
/// 选区跨过它时画整块的底色。规则见 diary_embed_editing.dart。
mixin DiaryEmbedSelectable<T extends af.BlockComponentStatefulWidget>
    on State<T>, af.SelectableMixin<T> {
  af.Node get node => widget.node;
  RenderBox? get box => context.findRenderObject() as RenderBox?;

  /// 插入点竖线的宽度，同正文。
  static const double _caretWidth = 2;

  /// 竖线与内容之间的空隙。
  static const double _caretGap = 2;

  /// 包住块内容：事件驱动的块选区容器据此绘制选区与光标。
  Widget buildEmbedSelection(af.EditorState state, Widget child) {
    return DiaryBlockSelectionContainer(
      node: node,
      editorState: state,
      delegate: this,
      listenable: state.selectionNotifier,
      blockColor: Theme.of(context).colorScheme.primary.withValues(alpha: 0.2),
      cursorColor: state.editorStyle.cursorColor,
      supportTypes: state.editable
          ? const <af.BlockSelectionType>[
              af.BlockSelectionType.block,
              af.BlockSelectionType.selection,
              af.BlockSelectionType.cursor,
            ]
          : const <af.BlockSelectionType>[
              af.BlockSelectionType.block,
              af.BlockSelectionType.selection,
            ],
      child: child,
    );
  }

  Rect get _content {
    final block = box;
    if (block == null || !block.hasSize) return Rect.zero;
    return DiaryEmbedContent.rectIn(block);
  }

  @override
  af.Position start() => af.Position(path: fastNodePath(node));
  @override
  af.Position end() => af.Position(path: fastNodePath(node), offset: 1);

  /// 点在块上方为左侧，下方为右侧（点在最后一块下面的空白处，插入点停在
  /// 它右侧）；落在块自身高度内（含上下留白）时按内容中线分左右半边，
  /// 避免拖动光标把手沿小图底边滑动落进底部留白而到不了行首，或沿顶边滑动
  /// 落进顶部留白而到不了行尾。
  @override
  af.Position getPositionInOffset(Offset start) {
    final block = box;
    if (block == null || !block.hasSize) return end();
    final local = block.globalToLocal(start);
    if (local.dy > block.size.height) return end();
    if (local.dy < 0) return this.start();
    final content = _content;
    return local.dx < content.center.dx ? this.start() : end();
  }

  /// iOS 单击落点经 `getWordEdgeInOffset`（Android 走 `getPositionInOffset`），
  /// 与点按落点保持一致。
  @override
  af.Selection? getWordEdgeInOffset(Offset start) =>
      af.Selection.collapsed(getPositionInOffset(start));

  @override
  bool get shouldCursorBlink => true;
  @override
  af.CursorStyle get cursorStyle => af.CursorStyle.verticalLine;
  @override
  Rect getBlockRect({bool shiftWithBaseOffset = false}) =>
      Offset.zero & (box?.size ?? Size.zero);
  @override
  Rect? getCursorRectInPosition(
    af.Position position, {
    bool shiftWithBaseOffset = false,
  }) {
    final content = _content;
    // 画在块外也行：选区容器不裁剪（上游 `Clip.none`）。并排的小图每块只有
    // 方格宽，右侧的竖线落在格间的空隙里；靠行首的图片，左侧的竖线落在
    // 页面左边距里。
    final x = position.offset > 0
        ? content.right + _caretGap
        : content.left - _caretGap - _caretWidth;
    return Rect.fromLTWH(x, content.top, _caretWidth, content.height);
  }

  /// 选区若起点落在块右侧（`offset > 0`）或终点落在块左侧（`offset == 0`），
  /// 该块并未被选区覆盖：返回贴在该侧边缘的 0 宽矩形——上游 `BlockSelectionArea`
  /// 遇到单条 0 宽矩形不画高亮底色，`_isClickOnSelectionArea` 也不会误判点击
  /// 高亮，而 `MobileSelectionServiceWidget` 仍据此在端点精确绘制手机选区把手
  /// （与 `DiaryEditorSelectionGestures` 触控区对齐）。
  @override
  List<Rect> getRectsInSelection(
    af.Selection selection, {
    bool shiftWithBaseOffset = false,
  }) {
    final normalized = selection.normalized;
    final path = fastNodePath(node);
    if (normalized.start.path.equals(path) && normalized.start.offset > 0) {
      final content = _content;
      return [
        Rect.fromLTWH(
          content.right + _caretGap,
          content.top,
          0,
          content.height,
        ),
      ];
    }
    if (normalized.end.path.equals(path) && normalized.end.offset == 0) {
      final content = _content;
      return [
        Rect.fromLTWH(content.left - _caretGap, content.top, 0, content.height),
      ];
    }
    return [getBlockRect()];
  }

  /// 起止各自按坐标取落点：手机拖动光标把手、选区把手与浮动光标（上游
  /// `MobileSelectionService.onPanUpdate`）取本方法返回值的 `end` 作为新
  /// 位置，写死 `0..1` 会导致拖动光标永远落不到块左侧（含一行小图的行首）。
  @override
  af.Selection getSelectionInRange(Offset start, Offset end) => af.Selection(
    start: getPositionInOffset(start),
    end: getPositionInOffset(end),
  );
  @override
  Offset localToGlobal(Offset offset, {bool shiftWithBaseOffset = false}) =>
      box?.localToGlobal(offset) ?? offset;
  @override
  TextDirection textDirection() => TextDirection.ltr;
}
