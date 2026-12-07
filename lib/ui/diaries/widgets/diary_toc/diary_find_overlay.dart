import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../../widgets/floating_top_bar/floating_top_bar.dart';
import '../../../widgets/floating_top_bar/floating_top_bar_host.dart';
import '../../controllers/diary_editor_controller.dart';
import '../../controllers/diary_find_replace.dart';
import '../../models/diary_find_rail_layout.dart';
import '../../models/diary_toc.dart';
import '../../models/diary_toc_find_highlights.dart';
import 'diary_find_rail.dart';

/// 供不挂载标题目录的页面（如表单式新建日记编辑页）使用的独立关键词定位条覆盖层（#504）。
///
/// 职责边界：
/// - 输入：[editorController]（订阅其 `find` 会话）、开关 [enabled] 与底部避让高度；
/// - 输出：查找关闭或无匹配时直接返回 `SizedBox.shrink()` 且不挂载 `LayoutBuilder`，
///   对常规输入与键盘动画零开销；有匹配时在右侧挂载 [DiaryFindOverviewRail]；
/// - 副作用：通过 `FloatingTopBarCover` 在帧尾量取顶栏遮挡，不参与整页重建。
class DiaryFindOverviewOverlay extends StatefulWidget {
  const DiaryFindOverviewOverlay({
    super.key,
    required this.editorController,
    required this.enabled,
    required this.contentMaxWidth,
    this.contentHorizontalPadding = 16,
    this.editing = true,
    this.bottomAvoid = 72,
  });

  final DiaryEditorController editorController;
  final bool enabled;
  final double? contentMaxWidth;
  final double contentHorizontalPadding;
  final bool editing;
  final double bottomAvoid;

  @override
  State<DiaryFindOverviewOverlay> createState() =>
      _DiaryFindOverviewOverlayState();
}

class _DiaryFindOverviewOverlayState extends State<DiaryFindOverviewOverlay> {
  final DiaryTocFindTracker _tracker = DiaryTocFindTracker();
  final ValueNotifier<DiaryTocFindSummary> _summary =
      ValueNotifier<DiaryTocFindSummary>(DiaryTocFindSummary.empty);

  DiaryFindReplace? _boundFind;
  double? _measuredTopCover;
  Size? _lastViewportSize;
  bool _topCoverSyncScheduled = false;
  bool _postFrameSyncScheduled = false;
  bool _lastActive = false;

  @override
  void initState() {
    super.initState();
    _bindFind(widget.editorController);
    _syncSummary(deferIfBuilding: false);
    _scheduleTopCoverSync();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _scheduleTopCoverSync();
  }

  @override
  void didUpdateWidget(DiaryFindOverviewOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.editorController != widget.editorController) {
      _bindFind(widget.editorController);
      _syncSummary(deferIfBuilding: true);
    }
  }

  @override
  void dispose() {
    _boundFind?.removeListener(_onFindChanged);
    _boundFind = null;
    _summary.dispose();
    super.dispose();
  }

  void _bindFind(DiaryEditorController controller) {
    _boundFind?.removeListener(_onFindChanged);
    _tracker.reset();
    _boundFind = controller.find..addListener(_onFindChanged);
  }

  void _onFindChanged() => _syncSummary(deferIfBuilding: true);

  void _syncSummary({required bool deferIfBuilding}) {
    if (!mounted) return;
    if (deferIfBuilding &&
        SchedulerBinding.instance.schedulerPhase ==
            SchedulerPhase.persistentCallbacks) {
      if (_postFrameSyncScheduled) return;
      _postFrameSyncScheduled = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _postFrameSyncScheduled = false;
        if (mounted) _syncSummary(deferIfBuilding: false);
      });
      return;
    }
    final next = _tracker.update(
      root: widget.editorController.document.root,
      headings: const <DiaryTocHeading>[],
      find: widget.editorController.find,
    );
    if (!identical(_summary.value, next)) {
      _summary.value = next;
    }
    if (next.active != _lastActive) {
      _lastActive = next.active;
      if (mounted) setState(() {});
    }
  }

  double _measureTopCover() {
    if (!mounted) return _measuredTopCover ?? 0;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) {
      return _measuredTopCover ?? 0;
    }
    final globalBottom = FloatingTopBarCover.coveredBottomOf(context);
    if (globalBottom == null) return 0;
    final topGlobal = box.localToGlobal(Offset.zero).dy;
    return (globalBottom - topGlobal).clamp(0.0, 240.0);
  }

  void _scheduleTopCoverSync() {
    if (_topCoverSyncScheduled) return;
    _topCoverSyncScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _topCoverSyncScheduled = false;
      if (!mounted) return;
      final measured = _measureTopCover();
      if (_measuredTopCover == null ||
          (measured - _measuredTopCover!).abs() > 0.5) {
        setState(() => _measuredTopCover = measured);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled || !_summary.value.active) {
      return const SizedBox.shrink();
    }
    final fallbackTopCover =
        MediaQuery.viewPaddingOf(context).top + FloatingTopBar.extent;
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final viewportSize = constraints.biggest;
        if (viewportSize.isEmpty) return const SizedBox.shrink();
        if (_lastViewportSize != viewportSize) {
          _lastViewportSize = viewportSize;
          _scheduleTopCoverSync();
        }
        final layout = DiaryFindRailLayout.compute(
          viewportSize: viewportSize,
          topCover: _measuredTopCover ?? fallbackTopCover,
          bottomAvoid: widget.bottomAvoid,
          contentMaxWidth: widget.contentMaxWidth,
          contentHorizontalPadding: widget.contentHorizontalPadding,
          editing: widget.editing,
        );
        if (!layout.visible) return const SizedBox.shrink();
        return DiaryFindOverviewRail(
          layout: layout,
          findSummary: _summary,
          onJumpToMatch: widget.editorController.find.jumpToMatch,
        );
      },
    );
  }
}
