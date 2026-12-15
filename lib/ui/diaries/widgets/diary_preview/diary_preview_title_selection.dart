/// 桌面预览页标题的整行留白选区包装与留白起手坐标映射。
///
/// 职责边界：
/// - 输入：桌面可选中的标题列布局（含上下留白、左右内边距与限宽居中外留白）及内层标题文字盒；
/// - 输出：包裹 [AppSelectionArea] 与自定义 [SelectionContainer] 的子树；
/// - 副作用：拦截落在标题上下留白区内的 [SelectionEdgeUpdateEvent] /
///   [SelectWordSelectionEvent] / [SelectParagraphSelectionEvent]，保持原横坐标不变、
///   将纵坐标夹进标题文字盒范围，使从左下方往右拖或从右上方往左拖按横向位置落到相邻
///   文字行，避免 `RenderParagraph` 把下方落点统一夹成文尾、上方落点统一夹成文首（#570）。
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../../widgets/text_selection_menu/app_selection_area.dart';
import '../../viewmodels/diary_preview_resolved_style.dart';
import 'diary_preview_header.dart';

/// 桌面端预览标题的整行可选区：外层 [AppSelectionArea] 覆盖整行 [DiaryPreviewColumn]
/// 留白，内层 [SelectionContainer] 负责把上下留白内的拖选/点选纵坐标映射到相邻文字行。
class DiaryDesktopTitleSelectionArea extends StatefulWidget {
  const DiaryDesktopTitleSelectionArea({
    super.key,
    required this.resolved,
    required this.topPadding,
    required this.bottomPadding,
    required this.titleBox,
  });

  final DiaryPreviewResolvedStyle resolved;
  final double topPadding;
  final double bottomPadding;
  final Widget titleBox;

  @override
  State<DiaryDesktopTitleSelectionArea> createState() =>
      _DiaryDesktopTitleSelectionAreaState();
}

class _DiaryDesktopTitleSelectionAreaState
    extends State<DiaryDesktopTitleSelectionArea> {
  final GlobalKey _textKey = GlobalKey(debugLabel: 'diary_preview_title_text');
  late final _ClampedTitleSelectionDelegate _delegate =
      _ClampedTitleSelectionDelegate(textKey: _textKey);

  @override
  void dispose() {
    _delegate.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AppSelectionArea(
      child: SelectionContainer(
        delegate: _delegate,
        child: DiaryPreviewColumn(
          resolved: widget.resolved,
          top: widget.topPadding,
          bottom: widget.bottomPadding,
          child: KeyedSubtree(key: _textKey, child: widget.titleBox),
        ),
      ),
    );
  }
}

class _ClampedTitleSelectionDelegate extends StaticSelectionContainerDelegate {
  _ClampedTitleSelectionDelegate({required this.textKey});

  final GlobalKey textKey;

  /// 把落在标题自身上下留白区内的全局纵坐标夹进文字盒垂直范围，保留原 `dx`。
  ///
  /// - [clampOutsideContainer] 为 true 时（拖选起点 `startEdgeUpdate`：命中测试
  ///   已保证落点在标题热区内）无条件夹入文字盒垂直范围，防止临界像素浮点误差漏夹；
  /// - 为 false 时（拖选终点 `endEdgeUpdate` 与双/三击）只在落点仍位于整块标题
  ///   热区（含上下留白）内才夹入，指针刻意拖出标题热区上方/下方之外时保持原坐标，
  ///   仍可一键扫选到标题开头或末尾。
  Offset _mapPosition(
    Offset globalPosition, {
    required bool clampOutsideContainer,
  }) {
    final textRender = textKey.currentContext?.findRenderObject();
    if (textRender is! RenderBox ||
        !textRender.attached ||
        !textRender.hasSize ||
        textRender.size.height <= 0) {
      return globalPosition;
    }
    if (!clampOutsideContainer) {
      if (!hasSize) return globalPosition;
      final areaRect = MatrixUtils.transformRect(
        getTransformTo(null),
        Offset.zero & containerSize,
      );
      if (globalPosition.dy < areaRect.top - 0.5 ||
          globalPosition.dy > areaRect.bottom + 0.5) {
        return globalPosition;
      }
    }
    final textTop = textRender.localToGlobal(Offset.zero).dy;
    final textBottom = textTop + textRender.size.height;
    final inset = math.min(1.0, textRender.size.height / 2);
    final clampedY = globalPosition.dy.clamp(
      textTop + inset,
      textBottom - inset,
    );
    if (clampedY == globalPosition.dy) return globalPosition;
    return Offset(globalPosition.dx, clampedY);
  }

  @override
  SelectionResult dispatchSelectionEvent(SelectionEvent event) {
    final SelectionEvent effective;
    if (event is SelectionEdgeUpdateEvent) {
      final isStart = event.type == SelectionEventType.startEdgeUpdate;
      final mapped = _mapPosition(
        event.globalPosition,
        clampOutsideContainer: isStart,
      );
      effective = mapped == event.globalPosition
          ? event
          : isStart
          ? SelectionEdgeUpdateEvent.forStart(
              globalPosition: mapped,
              granularity: event.granularity,
            )
          : SelectionEdgeUpdateEvent.forEnd(
              globalPosition: mapped,
              granularity: event.granularity,
            );
    } else if (event is SelectWordSelectionEvent) {
      final mapped = _mapPosition(
        event.globalPosition,
        clampOutsideContainer: false,
      );
      effective = mapped == event.globalPosition
          ? event
          : SelectWordSelectionEvent(globalPosition: mapped);
    } else if (event is SelectParagraphSelectionEvent) {
      final mapped = _mapPosition(
        event.globalPosition,
        clampOutsideContainer: false,
      );
      effective = mapped == event.globalPosition
          ? event
          : SelectParagraphSelectionEvent(
              globalPosition: mapped,
              absorb: event.absorb,
            );
    } else {
      effective = event;
    }
    return super.dispatchSelectionEvent(effective);
  }
}
