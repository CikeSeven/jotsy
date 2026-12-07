import 'dart:async';
import 'dart:math' as math;

import 'package:appflowy_editor/appflowy_editor.dart' as af;
import 'package:flutter/material.dart';

import '../../../../app/theme/expressive_motion.dart';
import '../../../widgets/floating_top_bar/floating_top_bar_host.dart';
import '../../controllers/diary_editor_controller.dart';
import 'diary_editor_resume_scroll.dart';
import 'diary_editor_selection_gestures.dart';

/// 精确避让叠在原生编辑器之上的面板。上游自动滚动使用固定边缘距离，无法
/// 得知工具栏的实际高度；这里按光标全局矩形与本帧视口校正，只在文字/选区
/// 变化、键盘升高或遮挡增长时工作，用户滚动和单纯调色不会被拉回光标；
/// 拖动段落期间（[DiaryEditorController.draggingBlock]）不工作。
///
/// 选中一段文字时平时不动它（拖选区把手有自己的边缘滚动，见
/// `DiaryEditorSelectionGestures`）；只在遮挡变高（键盘升起、悬浮工具栏
/// 出现、「更多」等面板展开）把它盖住时，把它顶到遮挡上方，选区菜单随之
/// 浮在它上方（#221，见 [_revealSelectionDelta]）。
///
/// 遮挡高度本身变高（[coveredHeight]：面板展开、录音面板打开这类一次性
/// 变化）时滚动带动画（`medium` / `effects`），与浮层的展开同步；键盘逐帧
/// 升高与平时的输入、选区变化仍直接跳到位。
///
/// 拉起键盘编辑时切到别的应用再回来：键盘回来时放回离开前的滚动位置，
/// 不按光标揭示（见 [DiaryEditorResumeScroll]）。
class DiaryEditorViewport extends StatefulWidget {
  const DiaryEditorViewport({
    super.key,
    required this.controller,
    required this.coveredHeight,
    required this.revealPath,
    required this.child,
    this.focusNode,
    this.floatingCursorRelay,
  });
  final DiaryEditorController controller;
  final double coveredHeight;
  final FocusNode? focusNode;
  final void Function(af.Path) revealPath;
  final DiaryFloatingCursorRelay? floatingCursorRelay;
  final Widget child;
  @override
  State<DiaryEditorViewport> createState() => _DiaryEditorViewportState();
}

class _DiaryEditorViewportState extends State<DiaryEditorViewport>
    with WidgetsBindingObserver {
  /// 单次揭示请求最多连续重试的帧数：避免目标块迟迟无法拿到选区矩形或
  /// 多媒体布局抖动时陷入每帧 `jumpTo` / `revealPath` 死循环。
  static const int _maxRevealAttempts = 6;

  StreamSubscription<af.EditorTransactionValue>? _transactions;
  af.Selection? _selection;
  bool _scheduled = false;
  int _attempts = 0;
  double _keyboard = 0;

  /// 遮挡变高后待核对一次：这一次连选中的文字也要让开（见类注释）。
  bool _coverGrew = false;

  /// 待核对的这一次由 [DiaryEditorViewport.coveredHeight] 变高触发，滚动
  /// 带动画。
  bool _animate = false;

  late final DiaryEditorResumeScroll _resume = DiaryEditorResumeScroll(
    position: () => widget.controller.state.scrollableState?.position,
    onSettled: _resumeSettled,
  );
  bool _metricsSynced = false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _bind();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_metricsSynced) return;
    _metricsSynced = true;
    // 页面可能在键盘已升起时才建出正文：以挂载时的键盘高度为起点，之后
    // 的度量变化才按升高 / 降低处理。
    final view = View.of(context);
    _keyboard = view.viewInsets.bottom / view.devicePixelRatio;
    _resume.syncKeyboard(_keyboard);
  }

  void _bind() {
    widget.controller.state.selectionNotifier.addListener(_selectionChanged);
    widget.focusNode?.addListener(_focusChanged);
    _selection = widget.controller.state.selection;
    _transactions = widget.controller.state.transactionStream.listen((event) {
      if (event.$1 != af.TransactionTime.after) return;
      if (event.$2.operations.any(
        (op) =>
            op is af.InsertOperation ||
            op is af.DeleteOperation ||
            (op is af.UpdateOperation &&
                !_sameDeltaText(
                  op.attributes['delta'],
                  op.oldAttributes['delta'],
                )),
      )) {
        _resume.cancel();
        _requestReveal();
      }
    });
  }

  /// 零拷贝比对两份 delta 列表的插入文本是否完全一致，避免超长单段每次按键
  /// 为新旧两份 delta 各自 `.join()` 分配整段大字符串。
  static bool _sameDeltaText(Object? a, Object? b) {
    if (identical(a, b)) return true;
    if (a is! List || b is! List) return a == b;
    var i = 0;
    var j = 0;
    var offA = 0;
    var offB = 0;
    String? curA;
    String? curB;

    String? nextText(List list, int index, void Function(int) setIndex) {
      var k = index;
      while (k < list.length) {
        final item = list[k++];
        if (item is Map) {
          final insert = item['insert'];
          if (insert is String && insert.isNotEmpty) {
            setIndex(k);
            return insert;
          }
        }
      }
      setIndex(k);
      return null;
    }

    while (true) {
      if (curA == null || offA >= curA.length) {
        curA = nextText(a, i, (k) => i = k);
        offA = 0;
      }
      if (curB == null || offB >= curB.length) {
        curB = nextText(b, j, (k) => j = k);
        offB = 0;
      }
      if (curA == null && curB == null) return true;
      if (curA == null || curB == null) return false;
      final remA = curA.length - offA;
      final remB = curB.length - offB;
      final step = remA < remB ? remA : remB;
      for (var k = 0; k < step; k++) {
        if (curA.codeUnitAt(offA + k) != curB.codeUnitAt(offB + k)) {
          return false;
        }
      }
      offA += step;
      offB += step;
    }
  }

  void _unbind(DiaryEditorViewport old) {
    old.controller.state.selectionNotifier.removeListener(_selectionChanged);
    old.focusNode?.removeListener(_focusChanged);
    _transactions?.cancel();
  }

  void _focusChanged() {
    if (widget.focusNode?.hasFocus == true) _requestReveal();
  }

  void _selectionChanged() {
    final next = widget.controller.state.selection;
    if (next == _selection) return;
    _selection = next;
    _resume.cancel();
    _requestReveal();
  }

  @override
  void didChangeMetrics() {
    if (!mounted) return;
    final view = View.of(context);
    final inset = view.viewInsets.bottom / view.devicePixelRatio;
    final grew = inset > _keyboard;
    _keyboard = inset;
    if (_resume.keyboardChanged(inset)) return;
    if (grew) {
      _coverGrew = true;
      _requestReveal();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!mounted) return;
    _resume.lifecycleChanged(state, focused: _focused);
  }

  /// 放回结束（或放弃等待键盘）：补一次核对。键盘回来时高度变了，光标
  /// 仍要露在遮挡上方；放回期间被压下的遮挡变高按无动画处理。
  void _resumeSettled() {
    if (!mounted) return;
    _coverGrew = true;
    _animate = false;
    _requestReveal();
  }

  @override
  void didUpdateWidget(DiaryEditorViewport old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller ||
        old.focusNode != widget.focusNode) {
      _unbind(old);
      _bind();
    }
    if (widget.coveredHeight > old.coveredHeight) {
      _coverGrew = true;
      _animate = true;
      _requestReveal();
    }
  }

  bool get _focused {
    if (widget.focusNode != null) return widget.focusNode!.hasFocus;
    return primaryFocus?.context
            ?.findAncestorWidgetOfExactType<af.AppFlowyEditor>()
            ?.editorState ==
        widget.controller.state;
  }

  void _requestReveal() {
    _attempts = 0;
    _schedule();
  }

  void _retryReveal() {
    if (_attempts >= _maxRevealAttempts) return;
    _attempts++;
    _schedule();
  }

  void _schedule() {
    if (_scheduled || !mounted) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (mounted) _reveal();
    });
  }

  void _reveal() {
    // 这两个标记只管这一次核对；滚动后的再次核对按需要重新带上。
    final coverGrew = _coverGrew;
    final animate = _animate;
    _coverGrew = false;
    _animate = false;
    final controller = widget.controller;
    if (_resume.pending ||
        !_focused ||
        controller.isDisposed ||
        controller.draggingBlock ||
        (!coverGrew && widget.floatingCursorRelay?.isActive == true)) {
      return;
    }
    final state = widget.controller.state;
    final selection = state.selection;
    if (selection == null || (!selection.isCollapsed && !coverGrew)) return;
    final rects = state.selectionRects();
    if (rects.isEmpty) {
      // 选中的文字不在已布局的范围里：用户把它滚远了，不拉回。
      if (!selection.isCollapsed) return;
      widget.revealPath(selection.end.path);
      // 虚拟列表要等目标块布局后才有光标几何；在重试上限内下一帧再核对。
      _retryReveal();
      return;
    }
    final box = state.renderBox;
    final position = state.scrollableState?.position;
    if (box == null || position == null || !position.hasContentDimensions) {
      return;
    }
    final view = View.of(context);
    final screen = view.physicalSize.height / view.devicePixelRatio;
    final keyboardTop = screen - view.viewInsets.bottom / view.devicePixelRatio;
    final origin = box.localToGlobal(Offset.zero);
    // 顶上叠着浮岛顶栏时（阅读式编辑页），岛那一行同样算遮挡。
    final top = math.max(
      origin.dy,
      FloatingTopBarCover.coveredBottomOf(context) ?? origin.dy,
    );
    final bottom =
        math.min(origin.dy + box.size.height, keyboardTop) -
        widget.coveredHeight;
    final delta = selection.isCollapsed
        ? _revealDelta(rects.first, top, bottom)
        : _revealSelectionDelta(rects, top, bottom, screen);
    if (delta.abs() < 0.5) {
      _attempts = 0;
      return;
    }
    final target = (position.pixels + delta).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    if ((target - position.pixels).abs() <= 0.5) {
      _attempts = 0;
      return;
    }
    final duration = animate
        ? ExpressiveMotion.duration(context, ExpressiveMotion.medium)
        : Duration.zero;
    if (duration == Duration.zero) {
      position.jumpTo(target);
      // 虚拟列表会在滚动后把锚定段落重新定位；再核对一次最终几何，避免
      // 第一帧的估计高度让光标仍压在工具栏边缘。
      _recheck(coverGrew);
      return;
    }
    unawaited(
      position
          .animateTo(
            target,
            duration: duration,
            curve: ExpressiveMotion.effects,
          )
          .then((_) {
            // 动画被用户拖动或别的滚动打断时停在半途：不再核对，免得把
            // 用户正在滚的内容拉回来。
            if (mounted && (position.pixels - target).abs() <= 0.5) {
              _recheck(coverGrew);
            }
          }),
    );
  }

  /// 滚动之后在下一帧再核对一次；由遮挡变高触发的核对仍按遮挡变高处理
  /// （选中的文字也让开）。
  void _recheck(bool coverGrew) {
    _coverGrew = _coverGrew || coverGrew;
    _retryReveal();
  }

  /// 让被遮挡盖住的选中文字（各行矩形 [rects]，全局坐标）露到可见区域
  /// [top]～[bottom] 里所需的滚动量；只往上顶（正数），不需要时为 0。
  ///
  /// 只处理“原本露在屏幕上、被键盘或底部浮层盖住”的选区：顶边要在可见
  /// 区域顶端与屏幕底边 [screen] 之间。整段在可见区域上方或屏幕下方的选区
  /// 是用户自己滚开的，遮挡变高时不拉回。放得下时底边贴着遮挡上沿，选区
  /// 菜单浮在它上方；比可见区域还高时顶边对齐可见区域顶端，尽量多露出来。
  static double _revealSelectionDelta(
    List<Rect> rects,
    double top,
    double bottom,
    double screen,
  ) {
    final selection = rects.reduce((a, b) => a.expandToInclude(b));
    if (selection.top < top || selection.top >= screen) return 0;
    return math.max(0, _revealDelta(selection, top, bottom));
  }

  /// 让光标矩形 [caret] 进入可见区域 [top]～[bottom]（全局纵坐标）所需的
  /// 滚动量，正数向下滚。
  ///
  /// 图片、视频、日记卡片等整块嵌入的“光标”是整个块（见
  /// `DiaryEmbedSelectable`）。折叠长图、竖图在键盘升起或窗口较矮时比可见
  /// 区域还高，上下两头不可能同时露出：若仍按“底边超出就露底、顶边超出就
  /// 露顶”校正，露底后顶边又超出，下一帧再露顶……每帧来回跳，整页一直闪。
  /// 这种块只要求铺满可见区域：顶边低于可见区域顶端（块偏下，如光标往下
  /// 移到它上面）就顶边对齐，底边高于可见区域底端（块偏上）就底边对齐，
  /// 已经铺满就不动。两种校正之后都落在“已铺满”，再次核对时滚动量为 0；
  /// 滚动到头被夹住时由 [_reveal] 的“目标与当前相同就不跳”收住。
  static double _revealDelta(Rect caret, double top, double bottom) {
    if (caret.height > bottom - top) {
      if (caret.top > top) return caret.top - top;
      if (caret.bottom < bottom) return caret.bottom - bottom;
      return 0;
    }
    if (caret.bottom > bottom) return caret.bottom - bottom;
    if (caret.top < top) return caret.top - top;
    return 0;
  }

  @override
  void dispose() {
    _unbind(widget);
    _resume.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// 用户拖动正文（拖动开始的滚动通知带 dragDetails；放回与揭示用的
  /// jumpTo / animateTo 不带）：不再放回离开前的位置。
  bool _onScrollStart(ScrollStartNotification notification) {
    if (notification.dragDetails != null) _resume.cancel();
    return false;
  }

  @override
  Widget build(BuildContext context) =>
      NotificationListener<ScrollStartNotification>(
        onNotification: _onScrollStart,
        child: widget.child,
      );
}
