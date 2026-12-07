/// 日记引用评论的双向跳转与选区新建编排（预览页与阅读式编辑页共用）。
///
/// 职责边界：
/// - 输入：当前日记、正文控制器、引用标注控制器、留言定位控制器与滚动句柄；
/// - 输出：
///   - [writeDiaryQuoteCommentFromSelection]：从选区提取引用并打开写留言面板，
///     写库后在正文对应位置轻闪微光确认；
///   - [handleTapDiaryBodyQuote]：单条引用直达留言区并高亮，多条重叠时先弹
///     [showDiaryQuotePickerSheet] 预览选择或追加评论；
///   - [jumpToDiaryQuoteInBody]：从留言引用卡片平滑滚回正文精准行并播放呼吸
///     微光，自动展开包裹它的折叠块，不弹键盘、不动光标；原文已变动时给出提示。
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:appflowy_editor/appflowy_editor.dart' as af;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/expressive_motion.dart';
import '../../../core/database/app_database.dart';
import '../../../l10n/app_localizations.dart';
import '../../home/widgets/home_hint_visibility_scope.dart';
import '../../widgets/floating_top_bar/floating_top_bar_host.dart';
import '../widgets/diary_comments/diary_comment_focus_controller.dart';
import '../widgets/diary_comments/diary_quote_picker_sheet.dart';
import '../widgets/diary_editor/diary_editor.dart';
import '../widgets/diary_editor/diary_editor_visible_range.dart';
import '../widgets/diary_editor/diary_node_path_cache.dart';
import '../widgets/diary_editor/diary_sliver_page.dart';
import 'diary_comment_flows.dart';
import 'diary_comment_quote_anchor.dart';
import 'diary_editor_controller.dart';
import 'diary_quote_annotation_controller.dart';
import 'diary_toggle_state.dart';

/// 从当前正文选区发起引用评论：提取锚点、打开写留言面板并在保存后触发正文确认微光。
Future<void> writeDiaryQuoteCommentFromSelection(
  BuildContext context,
  WidgetRef ref, {
  required Diary diary,
  required DiaryEditorController editorController,
  required DiaryQuoteAnnotationController quoteAnnotations,
}) async {
  final quote = buildDiaryCommentQuoteFromSelection(editorController);
  if (quote == null) {
    if (context.mounted) {
      await _showQuoteHint(context, context.l10n.diaryCommentQuoteEmpty);
    }
    return;
  }
  // 收起只读选区，避免写完返回时蓝色选区盖住刚落下的引用下划线。
  if (editorController.readOnly && !editorController.isDisposed) {
    editorController.state.selection = null;
  }
  String? savedId;
  final saved = await writeDiaryComment(
    context,
    ref,
    diary: diary,
    quote: quote,
    onSaved: (String id) => savedId = id,
  );
  if (!saved || savedId == null || !context.mounted) return;
  final reduced = ExpressiveMotion.reduceMotion(context);
  // 等待数据库流推送并重新锚定后再亮起一次轻盈微光。
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (context.mounted) {
      quoteAnnotations.flashQuote(savedId!, reduced: reduced);
    }
  });
}

/// 响应正文引用标记或句尾角标的点按：单条直达留言区，多条弹出选择面板。
Future<void> handleTapDiaryBodyQuote(
  BuildContext context,
  WidgetRef ref, {
  required Diary diary,
  required List<DiaryCommentRow> allComments,
  required List<String> hitCommentIds,
  required DiaryCommentsFocusController commentsFocus,
  required DiaryQuoteAnnotationController quoteAnnotations,
  DiaryEditorScrollHandle? scrollHandle,
  ScrollController? pageScrollController,
}) async {
  if (hitCommentIds.isEmpty) return;
  final hitSet = hitCommentIds.toSet();
  final matched = <DiaryCommentRow>[
    for (final comment in allComments)
      if (hitSet.contains(comment.commentId)) comment,
  ];
  if (matched.isEmpty) return;

  if (matched.length == 1) {
    await jumpToDiaryComment(
      context,
      commentId: matched.first.commentId,
      commentsFocus: commentsFocus,
      scrollHandle: scrollHandle,
      pageScrollController: pageScrollController,
    );
    return;
  }

  final picked = await showDiaryQuotePickerSheet(
    context,
    diaryCreatedAt: diary.createdAt,
    comments: matched,
    allowAdd: !diary.isDeleted,
  );
  if (!context.mounted || picked == null) return;
  switch (picked) {
    case DiaryQuotePickerJump(:final commentId):
      await jumpToDiaryComment(
        context,
        commentId: commentId,
        commentsFocus: commentsFocus,
        scrollHandle: scrollHandle,
        pageScrollController: pageScrollController,
      );
    case DiaryQuotePickerAdd(:final quote):
      String? savedId;
      final saved = await writeDiaryComment(
        context,
        ref,
        diary: diary,
        quote: quote,
        onSaved: (String id) => savedId = id,
      );
      if (saved && savedId != null && context.mounted) {
        final reduced = ExpressiveMotion.reduceMotion(context);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (context.mounted) {
            quoteAnnotations.flashQuote(savedId!, reduced: reduced);
          }
        });
      }
  }
}

/// 滚到指定留言条目并触发落点微光（编辑页与虚拟化预览页先挂载页尾再精确对齐）。
Future<void> jumpToDiaryComment(
  BuildContext context, {
  required String commentId,
  required DiaryCommentsFocusController commentsFocus,
  DiaryEditorScrollHandle? scrollHandle,
  ScrollController? pageScrollController,
}) async {
  // 虚拟列表页尾尚未挂载时只走单列表 jumpToFooter，禁止走 ItemScrollController.scrollTo
  // （目标不在主列表已排布范围时会挂载第二份列表，长段落跨屏时与 AppFlowy node.key 冲突）。
  if (!commentsFocus.isSectionAttached) {
    if (scrollHandle != null) {
      scrollHandle.jumpToFooter(alignment: 0);
      await WidgetsBinding.instance.endOfFrame;
      if (!context.mounted) return;
    } else if (pageScrollController != null &&
        pageScrollController.hasClients &&
        pageScrollController.positions.length == 1 &&
        pageScrollController.position.hasContentDimensions) {
      final bridge = diarySliverPageBridgeOf(pageScrollController);
      if (bridge != null && bridge.isAttached) {
        await bridge.revealFooter(isCancelled: () => !context.mounted);
      } else {
        pageScrollController.jumpTo(
          pageScrollController.position.maxScrollExtent,
        );
        await WidgetsBinding.instance.endOfFrame;
      }
      if (!context.mounted) return;
    }
  }
  await commentsFocus.focusComment(context, commentId);
}

/// 从留言卡片点按回跳正文对应引用位置并播放呼吸微光；不改动正文光标或弹起键盘。
Future<bool> jumpToDiaryQuoteInBody(
  BuildContext context, {
  required DiaryCommentRow comment,
  required DiaryEditorController? editorController,
  required DiaryQuoteAnnotationController quoteAnnotations,
  ScrollController? pageScrollController,
  DiaryEditorScrollHandle? scrollHandle,
  double coveredHeight = 0,
}) async {
  final resolved = quoteAnnotations.resolveComment(comment.commentId);
  if (editorController == null ||
      editorController.isDisposed ||
      resolved == null) {
    if (context.mounted) {
      await _showQuoteHint(context, context.l10n.diaryCommentQuoteMissing);
    }
    return false;
  }

  final firstSpan = resolved.firstSpan;
  final node = firstSpan.node;
  if (node.parent == null) {
    if (context.mounted) {
      await _showQuoteHint(context, context.l10n.diaryCommentQuoteMissing);
    }
    return false;
  }

  // 若引用落在已收起的折叠块内，先展开折叠块再定位几何。
  final expanded = editorController.readOnly
      ? expandDiaryToggleViewsAbove(node)
      : expandDiaryTogglesAbove(editorController.state, node);
  if (expanded) {
    await WidgetsBinding.instance.endOfFrame;
    if (!context.mounted || editorController.isDisposed) return false;
  }

  final reduced = ExpressiveMotion.reduceMotion(context);
  final duration = ExpressiveMotion.duration(context);

  if (scrollHandle != null) {
    // 阅读式编辑页：正文在虚拟列表里，未挂载时先按块下标就位，再微调到精确行。
    final itemIndex = scrollHandle.itemIndexOfNode(node);
    if (itemIndex < 0) {
      if (context.mounted) {
        await _showQuoteHint(context, context.l10n.diaryCommentQuoteMissing);
      }
      return false;
    }
    if (_quoteSpanGlobalRect(firstSpan) == null) {
      scrollHandle.jumpToItem(itemIndex, alignment: 0.28);
      await WidgetsBinding.instance.endOfFrame;
      if (!context.mounted || editorController.isDisposed) return false;
    }
    await _scrollSpanIntoView(
      context,
      editorController: editorController,
      span: firstSpan,
      pageScroll: false,
      coveredHeight: coveredHeight,
      duration: duration,
    );
  } else if (pageScrollController != null && pageScrollController.hasClients) {
    final bridge = diarySliverPageBridgeOf(pageScrollController);
    if (_quoteSpanGlobalRect(firstSpan) == null &&
        bridge != null &&
        bridge.isAttached) {
      final topIndex = fastTopLevelIndex(node);
      if (topIndex >= 0) {
        await bridge.revealBlockIndex(topIndex, alignment: 0.28);
        if (!context.mounted || editorController.isDisposed) return false;
      }
    }
    await _scrollSpanIntoView(
      context,
      editorController: editorController,
      span: firstSpan,
      pageScroll: true,
      coveredHeight: coveredHeight,
      duration: duration,
      fallbackPosition: pageScrollController.position,
    );
  }

  if (!context.mounted) return false;
  quoteAnnotations.flashQuote(comment.commentId, reduced: reduced);
  return true;
}

Future<void> _scrollSpanIntoView(
  BuildContext context, {
  required DiaryEditorController editorController,
  required DiaryQuoteNodeSpan span,
  required bool pageScroll,
  required double coveredHeight,
  required Duration duration,
  ScrollPosition? fallbackPosition,
}) async {
  final rect = _quoteSpanGlobalRect(span);
  if (rect == null) return;
  // 页面级滚动（预览页 CustomScrollView）中，DiaryEditor(shrinkWrap: true)
  // 内部自带 _InlineScrollProxy 不可滚动壳；若经正文节点 context 查最近
  // Scrollable 会误命中内部壳，故优先直接认准外层 pageScrollController 的
  // ScrollPosition，并在 context 位于滚动区外时直接从该 position 读取视口几何。
  final ScrollPosition? position;
  final DiaryEditorVisibleRange? range;
  if (pageScroll && fallbackPosition != null) {
    position = fallbackPosition;
    final contextMatchesPage =
        context.mounted &&
        Scrollable.maybeOf(context, axis: Axis.vertical)?.position ==
            fallbackPosition;
    final coverContext = (span.node.context?.mounted == true)
        ? span.node.context!
        : context;
    range = contextMatchesPage
        ? diaryEditorVisibleRange(
            context,
            editorController,
            pageScroll: true,
            coveredHeight: coveredHeight,
          )
        : _fallbackVisibleRange(
            coverContext,
            position: fallbackPosition,
            pageScroll: true,
            coveredHeight: coveredHeight,
          );
  } else {
    position =
        diaryEditorScrollable(
          context,
          editorController,
          pageScroll: pageScroll,
        )?.position ??
        fallbackPosition;
    range =
        diaryEditorVisibleRange(
          context,
          editorController,
          pageScroll: pageScroll,
          coveredHeight: coveredHeight,
        ) ??
        _fallbackVisibleRange(
          context,
          position: position,
          pageScroll: pageScroll,
          coveredHeight: coveredHeight,
        );
  }
  if (range == null || position == null || !position.hasContentDimensions) {
    return;
  }
  final visibleHeight = range.bottom - range.top;
  final targetTop = range.top + math.max(24.0, visibleHeight * 0.28);
  final target = (position.pixels + rect.top - targetTop).clamp(
    position.minScrollExtent,
    position.maxScrollExtent,
  );
  if ((target - position.pixels).abs() <= 1.0) return;
  if (duration == Duration.zero) {
    position.jumpTo(target);
  } else {
    await position.animateTo(
      target,
      duration: duration,
      curve: ExpressiveMotion.spatial,
    );
  }
}

DiaryEditorVisibleRange? _fallbackVisibleRange(
  BuildContext context, {
  required ScrollPosition? position,
  required bool pageScroll,
  required double coveredHeight,
}) {
  if (position == null) return null;
  final render = position.context.storageContext.findRenderObject();
  if (render is! RenderBox || !render.hasSize || !render.attached) return null;
  final viewportTop = render.localToGlobal(Offset.zero).dy;
  final viewportBottom = viewportTop + render.size.height;
  final view = View.maybeOf(context);
  var top = viewportTop;
  var bottom = viewportBottom - coveredHeight;
  if (view != null) {
    final ratio = view.devicePixelRatio;
    final screen = view.physicalSize.height / ratio;
    bottom =
        math.min(viewportBottom, screen - view.viewInsets.bottom / ratio) -
        coveredHeight;
    if (pageScroll) {
      top = math.max(viewportTop, view.viewPadding.top / ratio);
      bottom = math.min(bottom, screen - view.viewPadding.bottom / ratio);
    }
  }
  final islands = FloatingTopBarCover.coveredBottomOf(context);
  if (islands != null) top = math.max(top, islands);
  if (bottom <= top) return null;
  return (
    top: top,
    bottom: bottom,
    viewportTop: viewportTop,
    viewportBottom: viewportBottom,
  );
}

Rect? _quoteSpanGlobalRect(DiaryQuoteNodeSpan span) {
  final node = span.node;
  final length = node.delta?.length;
  final selectable = node.selectable;
  if (node.parent == null || length == null || selectable == null) return null;
  final start = span.start.clamp(0, length);
  final end = span.end.clamp(start, length);
  if (end <= start) return null;
  final local = selectable.getRectsInSelection(
    af.Selection(
      start: af.Position(path: node.path, offset: start),
      end: af.Position(path: node.path, offset: end),
    ),
    shiftWithBaseOffset: true,
  );
  if (local.isEmpty) return null;
  Rect? merged;
  for (final rect in local) {
    if (rect.width <= 0 && rect.height <= 0) continue;
    final global = selectable.transformRectToGlobal(
      rect,
      shiftWithBaseOffset: true,
    );
    merged = merged == null ? global : merged.expandToInclude(global);
  }
  return merged;
}

Future<void> _showQuoteHint(BuildContext context, String message) =>
    HomeHintVisibilityScope.showTrackedSnackBar(
      context: context,
      snackBar: SnackBar(
        content: Text(message),
        duration: const Duration(seconds: 2),
      ),
    );
