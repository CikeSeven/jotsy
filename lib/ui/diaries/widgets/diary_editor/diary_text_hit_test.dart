import 'package:appflowy_editor/appflowy_editor.dart' as af;
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../../../../core/database/diary_blocks/diary_blocks_schema.dart';
import 'diary_rich_text.dart';

/// 文字前面有可点的行首控件（列表标记、待办勾选框、折叠三角、提示块图标）
/// 的块：横向只认文字本身的左缘之右。
const Set<String> _kLeadingControlBlockTypes = <String>{
  kDiaryBlockBulletedList,
  kDiaryBlockNumberedList,
  kDiaryBlockTodoList,
  kDiaryBlockToggleList,
  kDiaryBlockCallout,
};

/// 正文里全局坐标 [global] 处的文字位置（预览页双击进入编辑时用作编辑页的
/// 初始光标）。
///
/// 只认文字块（带 delta 的块：段落、标题、列表、待办、引用、代码、提示块、
/// 折叠块标题行、表格格内段落）。纵向取块里富文本组件（上游
/// `DefaultSelectableMixin.forwardKey`）的上下缘；横向为整块宽度，短行、
/// 居中或靠右的行两侧的空白也算这一行。行首有可点控件的块
/// （[_kLeadingControlBlockTypes]）只从文字左缘算起，免得双击列表标记、待办
/// 勾选框、折叠三角也进入编辑。嵌入块（图片、视频、分隔线、日记卡片）与收起
/// 的折叠内容（没有渲染）一律不算。
///
/// 块与块之间的空隙（段间距）离最近一行不超过 [tolerance] 时归到那一行，
/// 否则为 null；容差取得小，代码块标题栏的复制按钮这类贴着文字的控件不会被
/// 算进来。偏移按块的文字长度夹取：块组件自己负责首行缩进等占位的偏移换算
/// （经 `getPositionInOffset`）。
///
/// 只读布局，不改选区、不触发重建；须在布局完成后调用（指针事件里）。
af.Position? diaryTextPositionAt(
  af.EditorState state,
  Offset global, {
  double tolerance = 6,
}) {
  af.Node? best;
  af.SelectableMixin? bestSelectable;
  var bestDistance = double.infinity;

  void visit(af.Node node) {
    final delta = node.delta;
    final selectable = node.selectable;
    if (delta != null && selectable is af.DefaultSelectableMixin) {
      final textRect = _globalRect(
        (selectable as af.DefaultSelectableMixin).forwardKey.currentContext,
      );
      final blockRect = _globalRect(node.key.currentContext);
      if (textRect != null && blockRect != null) {
        final left = _kLeadingControlBlockTypes.contains(node.type)
            ? textRect.left
            : blockRect.left;
        final inColumn = global.dx >= left && global.dx <= blockRect.right;
        if (inColumn) {
          final distance = global.dy < textRect.top
              ? textRect.top - global.dy
              : global.dy > textRect.bottom
              ? global.dy - textRect.bottom
              : 0.0;
          if (distance < bestDistance) {
            bestDistance = distance;
            best = node;
            bestSelectable = selectable;
          }
        }
      }
    }
    for (final child in node.children) {
      visit(child);
    }
  }

  for (final node in state.document.root.children) {
    visit(node);
  }
  final node = best;
  final selectable = bestSelectable;
  if (node == null || selectable == null || bestDistance > tolerance) {
    return null;
  }
  // 点在行的上下方（段间距里）时按这一行的纵向范围夹回去再取字，免得落到
  // 富文本之外取出 -1。
  final textRect = _globalRect(
    (selectable as af.DefaultSelectableMixin).forwardKey.currentContext,
  )!;
  final probe = Offset(
    global.dx,
    global.dy.clamp(textRect.top + 0.5, textRect.bottom - 0.5),
  );
  final length = node.delta?.length ?? 0;
  final offset = selectable.getPositionInOffset(probe).offset;
  return af.Position(path: node.path, offset: offset.clamp(0, length));
}

/// 判断全局坐标 [global] 是否落在已挂载的非空文字块命中范围内（桌面只读态的
/// 双击 / 三击选字防误触）。
///
/// - 只检查 [roots]（传入虚拟列表当前已挂载块可避免百万字日记全树扫描；缺省时
///   遍历文档顶层块并跳过未挂载块）及其已挂载子节点；
/// - 嵌入块（图片、视频、分割线等）、空段落与收起的折叠子块一律不算命中；
/// - [requireLineHorizontal] 为 false 时（三击选整段），落点在文字块纵向容差
///   与列宽范围内即命中；为 true 时（双击选词），进一步按该行实际渲染文字的
///   左右边界校验，避免在短行右侧大片空白或宽屏外侧留白双击时误选行尾词。
bool diaryHasTextHitAt(
  af.EditorState state,
  Offset global, {
  Iterable<af.Node>? roots,
  bool requireLineHorizontal = false,
  double verticalTolerance = 6,
  double horizontalTolerance = 24,
}) {
  bool visit(af.Node node) {
    final blockContext = node.key.currentContext;
    if (blockContext == null) return false;
    final delta = node.delta;
    final selectable = node.selectable;
    if (delta != null &&
        delta.isNotEmpty &&
        selectable is af.DefaultSelectableMixin) {
      final forwardKey = (selectable as af.DefaultSelectableMixin).forwardKey;
      final textRect = _globalRect(forwardKey.currentContext);
      final blockRect = _globalRect(blockContext);
      if (textRect != null &&
          blockRect != null &&
          global.dy >= textRect.top - verticalTolerance &&
          global.dy <= textRect.bottom + verticalTolerance) {
        final columnLeft = _kLeadingControlBlockTypes.contains(node.type)
            ? textRect.left
            : blockRect.left;
        final inColumn =
            global.dx >= columnLeft - horizontalTolerance &&
            global.dx <= blockRect.right + horizontalTolerance;
        if (inColumn) {
          if (!requireLineHorizontal) return true;
          final paragraph = _renderParagraphFor(forwardKey);
          if (paragraph == null) {
            if (global.dx >= textRect.left - horizontalTolerance &&
                global.dx <= textRect.right + horizontalTolerance) {
              return true;
            }
          } else if (_hitsRenderedLine(
            paragraph,
            textRect,
            global,
            horizontalTolerance: horizontalTolerance,
            verticalTolerance: verticalTolerance,
          )) {
            return true;
          }
        }
      }
    }
    for (final child in node.children) {
      if (visit(child)) return true;
    }
    return false;
  }

  for (final node in roots ?? state.document.root.children) {
    if (visit(node)) return true;
  }
  return false;
}

RenderParagraph? _renderParagraphFor(GlobalKey forwardKey) {
  final state = forwardKey.currentState;
  if (state is DiaryRichTextState) {
    return state.mainRenderParagraph;
  }
  final render = forwardKey.currentContext?.findRenderObject();
  if (render is RenderParagraph) return render;
  return null;
}

bool _hitsRenderedLine(
  RenderParagraph paragraph,
  Rect textRect,
  Offset global, {
  required double horizontalTolerance,
  required double verticalTolerance,
}) {
  if (!paragraph.attached || !paragraph.hasSize) return false;
  final clamped = Offset(
    global.dx,
    global.dy.clamp(textRect.top + 0.5, textRect.bottom - 0.5),
  );
  final local = paragraph.globalToLocal(clamped);
  final position = paragraph.getPositionForOffset(local);
  var wordRange = paragraph.getWordBoundary(position);
  if ((!wordRange.isValid || wordRange.isCollapsed) && position.offset > 0) {
    wordRange = paragraph.getWordBoundary(
      TextPosition(offset: position.offset - 1),
    );
  }
  if (!wordRange.isValid || wordRange.isCollapsed) return false;
  final boxes = paragraph.getBoxesForSelection(
    TextSelection(baseOffset: wordRange.start, extentOffset: wordRange.end),
  );
  if (boxes.isEmpty) return false;
  for (final box in boxes) {
    final rect = box.toRect();
    if (local.dy >= rect.top - verticalTolerance &&
        local.dy <= rect.bottom + verticalTolerance &&
        local.dx >= rect.left - horizontalTolerance &&
        local.dx <= rect.right + horizontalTolerance) {
      return true;
    }
  }
  return false;
}

Rect? _globalRect(BuildContext? context) {
  final box = context?.findRenderObject();
  if (box is! RenderBox || !box.attached || !box.hasSize) return null;
  return box.localToGlobal(Offset.zero) & box.size;
}
