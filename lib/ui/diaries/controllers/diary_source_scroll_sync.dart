// 富文本（AppFlowy 虚拟列表）与 Markdown 源码（SingleChildScrollView + TextField）
// 切换时的双向滚动与光标锚点同步。
//
// 输入：切换前活着的滚动容器、文档与源码会话；
// 输出：跨视图迁移锚点（[RichToSourceScrollAnchor] / [SourceToRichScrollAnchor]）
// 以及目标滚动像素与初始项下标。
// 无持久状态与副作用（实际 `jumpTo` 与焦点恢复由 `edit_diary_source_flow.dart` 执行）。

import 'dart:math' as math;

import 'package:appflowy_editor/appflowy_editor.dart' as af;
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../../../utils/sequence_lcs.dart';
import '../models/diary_scroll_position.dart';
import '../widgets/diary_editor/diary_editor.dart';
import 'diary_editor_controller.dart';
import 'diary_markdown_source.dart';
import 'diary_scroll_position_capture.dart';

/// 行级 LCS 对齐的矩阵规模上限（超过时回退为按行号比例映射，确保超长文档不卡顿）。
const int _maxLcsLineMatrix = 250000;

/// 富文本 ↔ 源码切换后对齐滚动位置的最大帧末重试次数（与滚动记忆一致）。
const int _maxSourceScrollSyncAttempts = 6;

/// 富文本 → Markdown 源码切换时携带的滚动与光标锚点。
class RichToSourceScrollAnchor {
  const RichToSourceScrollAnchor({
    required this.topAnchor,
    required this.sourceCaretOffset,
    required this.caretDyInViewport,
    required this.restoreFocus,
  });

  /// 富文本视口顶缘对应的语义锚点；停在最顶端或无法测量时为 null。
  final DiaryScrollPosition? topAnchor;

  /// 进入源码后应设置的初始光标偏移（UTF-16）。
  final int sourceCaretOffset;

  /// 仅当富文本原本有焦点且光标位于视口内时非空：光标顶边距视口顶缘的逻辑像素。
  final double? caretDyInViewport;

  /// 是否应在滚动对齐后把焦点交还源码输入框（光标已被滚出视口时不抢回视口）。
  final bool restoreFocus;
}

/// Markdown 源码 → 富文本切换时携带的滚动与光标锚点。
class SourceToRichScrollAnchor {
  const SourceToRichScrollAnchor({
    required this.topAnchor,
    required this.targetSelection,
    required this.caretBlockIndex,
    required this.caretDyInViewport,
    required this.restoreFocus,
  });

  /// 源码视口顶缘对应的新文档语义锚点；停在最顶端或无法测量时为 null。
  final DiaryScrollPosition? topAnchor;

  /// 源码光标映射回新文档后的合法选区（若光标所在块无文本节点则为 null）。
  final af.Selection? targetSelection;

  /// 光标所属顶层块下标（仅在光标位于视口内时用于帧末对齐）。
  final int? caretBlockIndex;

  /// 仅当源码原本有焦点且光标位于视口内时非空：光标顶边距视口顶缘的逻辑像素。
  final double? caretDyInViewport;

  /// 是否应在对齐后恢复富文本焦点。
  final bool restoreFocus;
}

/// 从源码字段外层容器的 [BuildContext] 查找已布局的 [RenderEditable]。
RenderEditable? findSourceRenderEditable(BuildContext? context) {
  if (context == null) return null;
  EditableTextState? found;
  void visit(Element element) {
    if (found != null) return;
    if (element is StatefulElement && element.state is EditableTextState) {
      found = element.state as EditableTextState;
      return;
    }
    element.visitChildren(visit);
  }

  context.visitChildElements(visit);
  final editable = found?.renderEditable;
  if (editable == null || !editable.attached || !editable.hasSize) {
    return null;
  }
  return editable;
}

/// 在卸载富文本编辑器前，捕获当前滚动锚点与可见光标位置，映射到新源码会话。
RichToSourceScrollAnchor captureRichToSourceAnchor({
  required DiaryEditorScrollHandle scrollHandle,
  required DiaryEditorController controller,
  required DiaryMarkdownSourceSession session,
  required bool hadBodyFocus,
}) {
  final captured = captureEditorScrollPosition(
    scrollHandle,
    controller.document,
  );
  final topAnchor = captured.measurable ? captured.position : null;

  int fallbackTopOffset() {
    if (topAnchor == null || topAnchor.isAtTop) return 0;
    if (topAnchor.kind == DiaryScrollAnchorKind.footer) {
      return session.initialText.length;
    }
    if (topAnchor.kind == DiaryScrollAnchorKind.block) {
      return session.topBlockRange(topAnchor.blockIndex)?.startOffset ?? 0;
    }
    return 0;
  }

  final selection = controller.selection;
  final mappedCaret = selection == null
      ? null
      : session.sourceOffsetForPosition(
          selection.end.path,
          selection.end.offset,
        );

  double? caretDyInViewport;
  var restoreFocus = false;
  if (hadBodyFocus && selection != null && mappedCaret != null) {
    final viewportBox = scrollHandle.viewportBox;
    final rects = controller.state.selectionRects();
    if (viewportBox != null && rects.isNotEmpty) {
      final dy = viewportBox.globalToLocal(rects.first.topLeft).dy;
      final vh = viewportBox.size.height;
      // 仅当光标在视口可见范围内才以光标行为锚点并恢复焦点；若用户手动把
      // 光标滚出视口外，按视口顶缘对齐且不拉回远处（与 editor.md #221 一致）。
      if (dy >= -4.0 && dy <= vh + 4.0) {
        caretDyInViewport = dy.clamp(0.0, vh);
        restoreFocus = true;
      }
    } else if (topAnchor == null || topAnchor.isAtTop) {
      // 视口尚未量出选区矩形但页面仍在顶端：沿用焦点与光标映射。
      restoreFocus = true;
    }
  }

  final sourceCaretOffset =
      (restoreFocus || !hadBodyFocus ? mappedCaret : null) ??
      fallbackTopOffset();
  return RichToSourceScrollAnchor(
    topAnchor: topAnchor,
    sourceCaretOffset: sourceCaretOffset.clamp(0, session.initialText.length),
    caretDyInViewport: caretDyInViewport,
    restoreFocus: restoreFocus,
  );
}

/// 在源码编辑器首帧布局完成后，按 [anchor] 计算 `SingleChildScrollView` 的目标像素。
double? resolveSourceScrollTarget({
  required ScrollController scrollController,
  required RenderEditable editable,
  required DiaryMarkdownSourceSession session,
  required RichToSourceScrollAnchor anchor,
}) {
  if (!scrollController.hasClients || scrollController.positions.length != 1) {
    return null;
  }
  final pos = scrollController.position;
  if (!pos.hasPixels || !pos.hasContentDimensions) return null;
  final viewportBox = _viewportRenderBox(pos);
  if (viewportBox == null) return null;

  final editableTopInViewport = editable
      .localToGlobal(Offset.zero, ancestor: viewportBox)
      .dy;
  final editableDocTop = editableTopInViewport + pos.pixels;
  final editableDocBottom = editableDocTop + editable.size.height;
  final textLen = session.initialText.length;

  if (anchor.caretDyInViewport != null) {
    final clampedOffset = anchor.sourceCaretOffset.clamp(0, textLen);
    final caretRect = editable.getLocalRectForCaret(
      TextPosition(offset: clampedOffset),
    );
    final raw = editableDocTop + caretRect.top - anchor.caretDyInViewport!;
    return raw.clamp(pos.minScrollExtent, pos.maxScrollExtent);
  }

  final top = anchor.topAnchor;
  if (top == null || top.isAtTop) {
    return pos.minScrollExtent;
  }
  final double raw;
  switch (top.kind) {
    case DiaryScrollAnchorKind.header:
      raw = top.offset;
    case DiaryScrollAnchorKind.footer:
      raw = editableDocBottom + top.offset;
    case DiaryScrollAnchorKind.block:
      final range = session.topBlockRange(top.blockIndex);
      if (range == null) {
        raw = editableDocTop;
      } else {
        final startRect = editable.getLocalRectForCaret(
          TextPosition(offset: range.startOffset.clamp(0, textLen)),
        );
        final endRect = editable.getLocalRectForCaret(
          TextPosition(offset: range.endOffset.clamp(0, textLen)),
        );
        final blockHeight = math.max(0.0, endRect.bottom - startRect.top);
        final double inBlock;
        if (top.offset < 0) {
          inBlock = top.offset;
        } else if (top.blockFraction != null) {
          inBlock = top.blockFraction! * blockHeight;
        } else {
          inBlock = math.min(top.offset, blockHeight);
        }
        raw = editableDocTop + startRect.top + inBlock;
      }
  }
  return raw.clamp(pos.minScrollExtent, pos.maxScrollExtent);
}

/// 计算源码文本框中指定字符偏移 [charOffset] 对应的滚动像素目标，
/// 留出 [topPadding] 让目标行落在顶栏与活动胶囊下方可见位置。
double? resolveSourceOffsetScrollTarget({
  required ScrollController scrollController,
  required RenderEditable? editable,
  required int charOffset,
  required int textLength,
  double topPadding = 0,
}) {
  if (editable == null ||
      !scrollController.hasClients ||
      scrollController.positions.length != 1) {
    return null;
  }
  final pos = scrollController.position;
  if (!pos.hasPixels || !pos.hasContentDimensions) return null;
  final viewportBox = _viewportRenderBox(pos);
  if (viewportBox == null) return null;
  final editableTopInViewport = editable
      .localToGlobal(Offset.zero, ancestor: viewportBox)
      .dy;
  final editableDocTop = editableTopInViewport + pos.pixels;
  final clamped = charOffset.clamp(0, textLength);
  final caretRect = editable.getLocalRectForCaret(
    TextPosition(offset: clamped),
  );
  final raw = editableDocTop + caretRect.top - topPadding;
  return raw.clamp(pos.minScrollExtent, pos.maxScrollExtent);
}

/// 仅从活着的源码滚动容器捕获当前视口顶缘对应的 [DiaryScrollPosition]（供源码态
/// 直接退出编辑页时写入滚动记忆，以及切回富文本时共用）。
DiaryScrollCaptureResult captureSourceScrollPosition({
  required ScrollController scrollController,
  required RenderEditable? editable,
  required String editedMarkdown,
  required DiaryMarkdownSourceSession canonicalSession,
}) {
  if (!scrollController.hasClients || scrollController.positions.length != 1) {
    return (measurable: false, position: null);
  }
  final pos = scrollController.position;
  if (!pos.hasPixels || !pos.hasContentDimensions) {
    return (measurable: false, position: null);
  }
  if (pos.pixels <= 1.0) {
    return (measurable: true, position: null);
  }
  final viewportBox = _viewportRenderBox(pos);
  if (viewportBox == null || editable == null) {
    return (measurable: false, position: null);
  }
  final editableTopInViewport = editable
      .localToGlobal(Offset.zero, ancestor: viewportBox)
      .dy;
  final editableBottomInViewport = editableTopInViewport + editable.size.height;

  if (editableTopInViewport > 0.5) {
    return (
      measurable: true,
      position: DiaryScrollPosition.header(offset: pos.pixels),
    );
  }
  if (editableBottomInViewport <= 0.5) {
    return (
      measurable: true,
      position: DiaryScrollPosition.footer(
        offset: math.max(0.0, -editableBottomInViewport),
      ),
    );
  }

  final localY = -editableTopInViewport;
  final hit = editable.getPositionForPoint(
    editable.localToGlobal(Offset(0, localY)),
  );
  final canonicalOffset = mapEditedSourceOffsetToCanonical(
    editedMarkdown: editedMarkdown,
    editedOffset: hit.offset,
    canonicalMarkdown: canonicalSession.initialText,
  );
  final location = canonicalSession.locateSourceOffset(canonicalOffset);
  if (location == null) {
    return (
      measurable: true,
      position: DiaryScrollPosition.header(offset: pos.pixels),
    );
  }

  // 把该顶层块的起止字符偏移反查回当前编辑器文本，用活着的 RenderEditable 量出
  // 真实折行高度，算出精确的块内滚动比例。
  final editedRange = mapCanonicalRangeToEdited(
    editedMarkdown: editedMarkdown,
    canonicalMarkdown: canonicalSession.initialText,
    startOffset: location.blockStartOffset,
    endOffset: location.blockEndOffset,
  );
  final startRect = editable.getLocalRectForCaret(
    TextPosition(offset: editedRange.startOffset),
  );
  final endRect = editable.getLocalRectForCaret(
    TextPosition(offset: editedRange.endOffset),
  );
  final blockHeight = math.max(0.0, endRect.bottom - startRect.top);
  final offsetInBlock = localY - startRect.top;
  final double? fraction = blockHeight > 1.0 && offsetInBlock > 0
      ? (offsetInBlock / blockHeight).clamp(0.0, 1.0)
      : (offsetInBlock > 0 ? location.blockFraction : null);

  return (
    measurable: true,
    position: DiaryScrollPosition.block(
      blockIndex: location.blockIndex,
      offset: offsetInBlock,
      blockFraction: fraction,
    ),
  );
}

/// 在卸载源码编辑器前，捕获视口顶缘锚点与可见光标在屏幕中的纵坐标，映射到即将
/// 呈现的新富文本文档。
SourceToRichScrollAnchor captureSourceToRichAnchor({
  required ScrollController scrollController,
  required RenderEditable? editable,
  required String editedMarkdown,
  required TextSelection sourceSelection,
  required bool hadSourceFocus,
  required DiaryMarkdownSourceSession canonicalSession,
  required af.Document targetDocument,
}) {
  final captured = captureSourceScrollPosition(
    scrollController: scrollController,
    editable: editable,
    editedMarkdown: editedMarkdown,
    canonicalSession: canonicalSession,
  );
  final topAnchor = captured.measurable ? captured.position : null;

  af.Selection? targetSelection;
  int? caretBlockIndex;
  double? caretDyInViewport;
  var restoreFocus = false;

  if (sourceSelection.isValid) {
    final caretOffset = sourceSelection.extentOffset.clamp(
      0,
      editedMarkdown.length,
    );
    final canonicalCaret = mapEditedSourceOffsetToCanonical(
      editedMarkdown: editedMarkdown,
      editedOffset: caretOffset,
      canonicalMarkdown: canonicalSession.initialText,
    );
    final location = canonicalSession.locateSourceOffset(canonicalCaret);
    if (location != null) {
      targetSelection = buildRichSelectionForLocation(targetDocument, location);
      caretBlockIndex = location.blockIndex;
    }

    if (hadSourceFocus &&
        editable != null &&
        scrollController.hasClients &&
        scrollController.positions.length == 1) {
      final pos = scrollController.position;
      final viewportBox = _viewportRenderBox(pos);
      if (viewportBox != null) {
        final vh = viewportBox.size.height;
        final editableTopInViewport = editable
            .localToGlobal(Offset.zero, ancestor: viewportBox)
            .dy;
        final caretRect = editable.getLocalRectForCaret(
          TextPosition(offset: caretOffset),
        );
        final dy = editableTopInViewport + caretRect.top;
        if (dy >= -4.0 && dy <= vh + 4.0) {
          caretDyInViewport = dy.clamp(0.0, vh);
          restoreFocus = true;
        }
      }
    }
  }

  return SourceToRichScrollAnchor(
    topAnchor: topAnchor,
    targetSelection: targetSelection,
    caretBlockIndex: caretBlockIndex,
    caretDyInViewport: caretDyInViewport,
    restoreFocus: restoreFocus,
  );
}

/// 根据源码映射出的 [location] 在 [document] 里构造一个合法的折叠选区。
af.Selection? buildRichSelectionForLocation(
  af.Document document,
  DiarySourceOffsetLocation location,
) {
  final direct = document.nodeAtPath(location.path);
  if (direct != null && direct.delta != null) {
    final clamped = location.inlineOffset.clamp(0, direct.delta!.length);
    return af.Selection.collapsed(
      af.Position(path: direct.path, offset: clamped),
    );
  }
  final roots = document.root.children.toList(growable: false);
  if (roots.isEmpty) return null;
  final block = roots[location.blockIndex.clamp(0, roots.length - 1)];
  final firstText = _firstTextDescendant(block);
  if (firstText == null) return null;
  final clamped = location.inlineOffset.clamp(0, firstText.delta!.length);
  return af.Selection.collapsed(
    af.Position(path: firstText.path, offset: clamped),
  );
}

/// 切回富文本后，按已挂载光标行（或目标块顶边）的实测屏幕纵坐标，算出对齐到
/// [desiredDyInViewport] 所需的目标滚动像素。
double? resolveRichCaretScrollPixels({
  required DiaryEditorScrollHandle scrollHandle,
  required DiaryEditorController controller,
  required int blockIndex,
  required double desiredDyInViewport,
}) {
  final pos = scrollHandle.scrollPosition;
  final viewportBox = scrollHandle.viewportBox;
  if (pos == null ||
      viewportBox == null ||
      !pos.hasPixels ||
      !pos.hasContentDimensions) {
    return null;
  }

  double? actualDy;
  final rects = controller.state.selectionRects();
  if (rects.isNotEmpty) {
    actualDy = viewportBox.globalToLocal(rects.first.topLeft).dy;
  } else {
    final roots = controller.document.root.children.toList(growable: false);
    if (roots.isNotEmpty) {
      final node = roots[blockIndex.clamp(0, roots.length - 1)];
      final render = node.key.currentContext?.findRenderObject();
      if (render is RenderBox && render.attached && render.hasSize) {
        actualDy = render.localToGlobal(Offset.zero, ancestor: viewportBox).dy;
      }
    }
  }
  if (actualDy == null) return null;
  final target = pos.pixels + (actualDy - desiredDyInViewport);
  return target.clamp(pos.minScrollExtent, pos.maxScrollExtent);
}

/// 切入源码模式后的帧末滚动对齐：先等 `RenderEditable` 排布并瞬移到目标位置，
/// 再按需恢复焦点（避免 `EditableText` 抢先将旧/零偏移滚回顶部）。
void scheduleSourceScrollRestore({
  required RichToSourceScrollAnchor anchor,
  required DiaryMarkdownSourceSession session,
  required ScrollController scrollController,
  required GlobalKey fieldKey,
  required bool Function() isActive,
  required VoidCallback requestFocus,
  int attempt = 0,
}) {
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!isActive()) return;
    final editable = findSourceRenderEditable(fieldKey.currentContext);
    final target = editable == null
        ? null
        : resolveSourceScrollTarget(
            scrollController: scrollController,
            editable: editable,
            session: session,
            anchor: anchor,
          );
    if (target == null) {
      if (attempt + 1 < _maxSourceScrollSyncAttempts) {
        scheduleSourceScrollRestore(
          anchor: anchor,
          session: session,
          scrollController: scrollController,
          fieldKey: fieldKey,
          isActive: isActive,
          requestFocus: requestFocus,
          attempt: attempt + 1,
        );
        return;
      }
      if (anchor.restoreFocus) requestFocus();
      return;
    }
    if ((scrollController.offset - target).abs() > 0.5) {
      scrollController.jumpTo(target);
    }
    if (anchor.restoreFocus) requestFocus();
  });
  WidgetsBinding.instance.ensureVisualUpdate();
}

/// 切回富文本后的帧末滚动细调：对齐光标行屏幕纵坐标或视口顶缘块内偏移，
/// 就位后再恢复富文本焦点；用户一旦主动拖动立刻经 [isActive] 中止。
///
/// 始终保持 `ScrollablePositionedList` 的 `alignment` 为 `0.0`（即底层
/// `UnboundedViewport.anchor == 0`），只经 `pos.jumpTo(pixels)` 精细对齐：
/// 若设置非零 `alignment`，该比例会持久留在 `Viewport.anchor` 上，随后收起
/// 软键盘使视口变高时，内容会按 `mainAxisExtent * anchor` 整体下移（短日记
/// 顶部甚至露出无法回滚的空白，#434）。
void scheduleRichScrollRestore({
  required SourceToRichScrollAnchor anchor,
  required DiaryEditorScrollHandle scrollHandle,
  required DiaryEditorController controller,
  required int fallbackScrollIndex,
  required bool restoreFocus,
  required bool Function() isActive,
  required VoidCallback requestFocus,
  int attempt = 0,
}) {
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!isActive()) return;
    if (!scrollHandle.isAttached) {
      if (attempt + 1 < _maxSourceScrollSyncAttempts) {
        scheduleRichScrollRestore(
          anchor: anchor,
          scrollHandle: scrollHandle,
          controller: controller,
          fallbackScrollIndex: fallbackScrollIndex,
          restoreFocus: restoreFocus,
          isActive: isActive,
          requestFocus: requestFocus,
          attempt: attempt + 1,
        );
      } else if (restoreFocus) {
        requestFocus();
      }
      return;
    }

    if (anchor.caretDyInViewport != null && anchor.caretBlockIndex != null) {
      final pixels = resolveRichCaretScrollPixels(
        scrollHandle: scrollHandle,
        controller: controller,
        blockIndex: anchor.caretBlockIndex!,
        desiredDyInViewport: anchor.caretDyInViewport!,
      );
      final pos = scrollHandle.scrollPosition;
      if (pixels == null || pos == null) {
        if (attempt + 1 < _maxSourceScrollSyncAttempts) {
          scrollHandle.jumpToItem(fallbackScrollIndex, alignment: 0.0);
          scheduleRichScrollRestore(
            anchor: anchor,
            scrollHandle: scrollHandle,
            controller: controller,
            fallbackScrollIndex: fallbackScrollIndex,
            restoreFocus: restoreFocus,
            isActive: isActive,
            requestFocus: requestFocus,
            attempt: attempt + 1,
          );
          return;
        }
      } else if ((pixels - pos.pixels).abs() > 1.0 &&
          attempt + 1 < _maxSourceScrollSyncAttempts) {
        pos.jumpTo(pixels);
        scheduleRichScrollRestore(
          anchor: anchor,
          scrollHandle: scrollHandle,
          controller: controller,
          fallbackScrollIndex: fallbackScrollIndex,
          restoreFocus: restoreFocus,
          isActive: isActive,
          requestFocus: requestFocus,
          attempt: attempt + 1,
        );
        return;
      }
    } else if (anchor.topAnchor != null) {
      final step = resolveEditorScrollStep(
        scrollHandle,
        controller.document,
        anchor.topAnchor!,
      );
      if (!step.itemMounted) {
        if (attempt + 1 < _maxSourceScrollSyncAttempts) {
          scrollHandle.jumpToItem(step.targetItemIndex, alignment: 0.0);
          scheduleRichScrollRestore(
            anchor: anchor,
            scrollHandle: scrollHandle,
            controller: controller,
            fallbackScrollIndex: fallbackScrollIndex,
            restoreFocus: restoreFocus,
            isActive: isActive,
            requestFocus: requestFocus,
            attempt: attempt + 1,
          );
          return;
        }
      } else {
        final pixels = step.targetPixels;
        final pos = scrollHandle.scrollPosition;
        if (pixels != null &&
            pos != null &&
            (pixels - pos.pixels).abs() > 1.0 &&
            attempt + 1 < _maxSourceScrollSyncAttempts) {
          pos.jumpTo(pixels);
          scheduleRichScrollRestore(
            anchor: anchor,
            scrollHandle: scrollHandle,
            controller: controller,
            fallbackScrollIndex: fallbackScrollIndex,
            restoreFocus: restoreFocus,
            isActive: isActive,
            requestFocus: requestFocus,
            attempt: attempt + 1,
          );
          return;
        }
      }
    }

    if (restoreFocus) requestFocus();
  });
  WidgetsBinding.instance.ensureVisualUpdate();
}

/// 将用户正在编辑的 [editedMarkdown] 中的 UTF-16 字符偏移 [editedOffset] 映射到
/// 写回后重新编码出的 [canonicalMarkdown] 中对应的字符偏移。
int mapEditedSourceOffsetToCanonical({
  required String editedMarkdown,
  required int editedOffset,
  required String canonicalMarkdown,
}) {
  final normalized = _normalizeToLfWithOffset(editedMarkdown, editedOffset);
  if (normalized.text == canonicalMarkdown) {
    return normalized.offset.clamp(0, canonicalMarkdown.length);
  }
  return _mapOffsetBetweenLfTexts(
    from: normalized.text,
    fromOffset: normalized.offset,
    to: canonicalMarkdown,
  );
}

/// 将规范文档 [canonicalMarkdown] 中的字符区间 `[startOffset, endOffset]` 反查回
/// 当前编辑文本 [editedMarkdown] 中的字符区间。
DiarySourceCharRange mapCanonicalRangeToEdited({
  required String editedMarkdown,
  required String canonicalMarkdown,
  required int startOffset,
  required int endOffset,
}) {
  final editedLf = _normalizeToLf(editedMarkdown);
  final int lfStart;
  final int lfEnd;
  if (editedLf == canonicalMarkdown) {
    lfStart = startOffset.clamp(0, editedLf.length);
    lfEnd = endOffset.clamp(lfStart, editedLf.length);
  } else {
    lfStart = _mapOffsetBetweenLfTexts(
      from: canonicalMarkdown,
      fromOffset: startOffset,
      to: editedLf,
    );
    lfEnd = math.max(
      lfStart,
      _mapOffsetBetweenLfTexts(
        from: canonicalMarkdown,
        fromOffset: endOffset,
        to: editedLf,
      ),
    );
  }
  final rawStart = _mapLfOffsetToRaw(editedMarkdown, lfStart);
  final rawEnd = math.max(rawStart, _mapLfOffsetToRaw(editedMarkdown, lfEnd));
  return (startOffset: rawStart, endOffset: rawEnd);
}

af.Node? _firstTextDescendant(af.Node node) {
  if (node.delta != null) return node;
  for (final child in node.children) {
    final found = _firstTextDescendant(child);
    if (found != null) return found;
  }
  return null;
}

RenderBox? _viewportRenderBox(ScrollPosition pos) {
  final render = pos.context.storageContext.findRenderObject();
  if (render is RenderBox && render.attached && render.hasSize) {
    return render;
  }
  return null;
}

String _normalizeToLf(String raw) =>
    raw.replaceAll('\r\n', '\n').replaceAll('\r', '\n');

({String text, int offset}) _normalizeToLfWithOffset(String raw, int offset) {
  final clamped = offset.clamp(0, raw.length);
  if (!raw.contains('\r')) {
    return (text: raw, offset: clamped);
  }
  final buffer = StringBuffer();
  var mappedOffset = 0;
  var i = 0;
  while (i < raw.length) {
    if (i == clamped) mappedOffset = buffer.length;
    final unit = raw.codeUnitAt(i);
    if (unit == 0x0D) {
      buffer.writeCharCode(0x0A);
      if (i + 1 < raw.length && raw.codeUnitAt(i + 1) == 0x0A) {
        if (i + 1 == clamped) mappedOffset = buffer.length;
        i += 2;
        continue;
      }
      i += 1;
      continue;
    }
    buffer.writeCharCode(unit);
    i += 1;
  }
  if (clamped >= raw.length) mappedOffset = buffer.length;
  return (text: buffer.toString(), offset: mappedOffset);
}

int _mapLfOffsetToRaw(String raw, int lfOffset) {
  if (!raw.contains('\r')) {
    return lfOffset.clamp(0, raw.length);
  }
  var lfPos = 0;
  var i = 0;
  while (i < raw.length && lfPos < lfOffset) {
    final unit = raw.codeUnitAt(i);
    if (unit == 0x0D && i + 1 < raw.length && raw.codeUnitAt(i + 1) == 0x0A) {
      i += 2;
    } else {
      i += 1;
    }
    lfPos += 1;
  }
  return i.clamp(0, raw.length);
}

int _mapOffsetBetweenLfTexts({
  required String from,
  required int fromOffset,
  required String to,
}) {
  if (to.isEmpty) return 0;
  final clamped = fromOffset.clamp(0, from.length);
  if (from.isEmpty) return 0;
  final fromLines = from.split('\n');
  final toLines = to.split('\n');
  final (:lineIndex, :column) = _lineAndColumnOf(fromLines, clamped);
  final mappedLine = _mapLineIndex(fromLines, toLines, lineIndex);
  final toStarts = _lineStartOffsets(toLines);
  final clampedCol = column.clamp(0, toLines[mappedLine].length);
  return (toStarts[mappedLine] + clampedCol).clamp(0, to.length);
}

({int lineIndex, int column}) _lineAndColumnOf(List<String> lines, int offset) {
  var cursor = 0;
  for (var i = 0; i < lines.length; i++) {
    final end = cursor + lines[i].length;
    if (offset <= end || i == lines.length - 1) {
      return (
        lineIndex: i,
        column: (offset - cursor).clamp(0, lines[i].length),
      );
    }
    cursor = end + 1;
  }
  return (lineIndex: 0, column: 0);
}

List<int> _lineStartOffsets(List<String> lines) {
  final starts = List<int>.filled(lines.length, 0);
  var cursor = 0;
  for (var i = 0; i < lines.length; i++) {
    starts[i] = cursor;
    cursor += lines[i].length + 1;
  }
  return starts;
}

int _mapLineIndex(List<String> fromLines, List<String> toLines, int lineIndex) {
  if (toLines.length <= 1) return 0;
  if (fromLines.length <= 1) return 0;
  final safeIndex = lineIndex.clamp(0, fromLines.length - 1);
  if (fromLines.length * toLines.length > _maxLcsLineMatrix) {
    return ((safeIndex / (fromLines.length - 1)) * (toLines.length - 1))
        .round()
        .clamp(0, toLines.length - 1);
  }
  final ids = <String, int>{};
  int idOf(String line) => ids.putIfAbsent(line, () => ids.length);
  final pairs = longestCommonSubsequence(
    <int>[for (final line in fromLines) idOf(line)],
    <int>[for (final line in toLines) idOf(line)],
  );
  var prevFrom = -1;
  var prevTo = -1;
  for (final (a, b) in pairs) {
    if (a == safeIndex) return b;
    if (a > safeIndex) {
      return _interpolateLine(
        index: safeIndex,
        fromStart: prevFrom,
        fromEnd: a,
        toStart: prevTo,
        toEnd: b,
        maxTo: toLines.length - 1,
      );
    }
    prevFrom = a;
    prevTo = b;
  }
  return _interpolateLine(
    index: safeIndex,
    fromStart: prevFrom,
    fromEnd: fromLines.length,
    toStart: prevTo,
    toEnd: toLines.length,
    maxTo: toLines.length - 1,
  );
}

int _interpolateLine({
  required int index,
  required int fromStart,
  required int fromEnd,
  required int toStart,
  required int toEnd,
  required int maxTo,
}) {
  final fromSpan = fromEnd - fromStart;
  final toSpan = toEnd - toStart;
  if (fromSpan <= 0 || toSpan <= 0) {
    return math.max(0, toStart).clamp(0, maxTo);
  }
  final rel = (index - fromStart) / fromSpan;
  return (toStart + rel * toSpan).round().clamp(0, maxTo);
}
