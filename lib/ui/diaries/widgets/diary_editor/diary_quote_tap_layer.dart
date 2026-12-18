/// 正文引用评论的点按 / 桌面悬停交互层与落点微光动画宿主。
///
/// 职责边界：
/// - [DiaryQuoteGlowHost]：挂在预览页 / 编辑页正文外侧，按 [ExpressiveMotion]
///   节拍驱动定位到达后的呼吸微光（不重建正文块，仅通知对应节点重绘）；
/// - [DiaryQuoteTapLayer]：只读预览态用不竞争的 [Listener] 响应正文与角标轻点；
///   编辑态仅在命中角标（或桌面 Ctrl/⌘+点击）时由 [_QuoteEditTapRecognizer] 参与
///   竞技场并在确认轻点时独占胜出，防止同时移动光标或弹起键盘，同时保留长按选字与
///   拖动滚动；桌面端附加 [MouseRegion] 提供手型指针与悬停高亮。
library;

import 'dart:async';

import 'package:appflowy_editor/appflowy_editor.dart' as af;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../app/theme/expressive_motion.dart';
import '../../../../core/database/diary_blocks/diary_blocks_schema.dart';
import '../../../../core/services/app_platform.dart';
import '../../controllers/diary_editor_controller.dart';
import '../../controllers/diary_quote_annotation_controller.dart';
import 'diary_text_hit_test.dart';

/// 驱动正文引用落点微光动画的宿主，节拍与标题目录落点微光一致：
/// 正常动效 `160ms effects` 亮起 → `420ms` 停留 → `900ms fastOutSlowIn` 淡出；
/// 减弱动画时直接亮起停留 `420ms` 后消失。
class DiaryQuoteGlowHost extends StatefulWidget {
  const DiaryQuoteGlowHost({
    super.key,
    required this.controller,
    required this.child,
  });

  final DiaryQuoteAnnotationController controller;
  final Widget child;

  @override
  State<DiaryQuoteGlowHost> createState() => _DiaryQuoteGlowHostState();
}

class _DiaryQuoteGlowHostState extends State<DiaryQuoteGlowHost>
    with SingleTickerProviderStateMixin {
  static final Duration _totalDuration =
      ExpressiveMotion.tocGlowIn +
      ExpressiveMotion.tocGlowHold +
      ExpressiveMotion.tocGlowOut;

  static final double _inEnd =
      ExpressiveMotion.tocGlowIn.inMilliseconds / _totalDuration.inMilliseconds;
  static final double _holdEnd =
      (ExpressiveMotion.tocGlowIn.inMilliseconds +
          ExpressiveMotion.tocGlowHold.inMilliseconds) /
      _totalDuration.inMilliseconds;

  late final AnimationController _anim =
      AnimationController(vsync: this, duration: _totalDuration)
        ..addListener(_syncOpacity)
        ..addStatusListener(_onStatus);

  String? _activeCommentId;
  Timer? _reducedHoldTimer;

  @override
  void initState() {
    super.initState();
    widget.controller.attachGlowHost(onFlash: _flash, onClear: _clear);
  }

  @override
  void didUpdateWidget(DiaryQuoteGlowHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.detachGlowHost();
      widget.controller.attachGlowHost(onFlash: _flash, onClear: _clear);
    }
  }

  @override
  void dispose() {
    widget.controller.detachGlowHost();
    _reducedHoldTimer?.cancel();
    _anim.dispose();
    super.dispose();
  }

  void _flash(String commentId, {required bool reduced}) {
    _reducedHoldTimer?.cancel();
    _reducedHoldTimer = null;
    _anim.stop();
    _activeCommentId = commentId;

    if (reduced) {
      widget.controller.setGlowState(commentId: commentId, opacity: 1.0);
      _reducedHoldTimer = Timer(ExpressiveMotion.tocGlowHold, () {
        _reducedHoldTimer = null;
        _clear();
      });
      return;
    }

    widget.controller.setGlowState(commentId: commentId, opacity: 0.0);
    _anim.forward(from: 0);
  }

  void _clear() {
    _reducedHoldTimer?.cancel();
    _reducedHoldTimer = null;
    _anim.stop();
    _activeCommentId = null;
    widget.controller.setGlowState(commentId: null, opacity: 0.0);
  }

  void _syncOpacity() {
    final commentId = _activeCommentId;
    if (commentId == null) return;
    final t = _anim.value;
    final double opacity;
    if (t <= _inEnd) {
      final p = (t / _inEnd).clamp(0.0, 1.0);
      opacity = ExpressiveMotion.effects.transform(p);
    } else if (t <= _holdEnd) {
      opacity = 1.0;
    } else {
      final p = ((t - _holdEnd) / (1.0 - _holdEnd)).clamp(0.0, 1.0);
      opacity = 1.0 - Curves.fastOutSlowIn.transform(p);
    }
    widget.controller.setGlowState(commentId: commentId, opacity: opacity);
  }

  void _onStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed) {
      _clear();
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// 观察正文点按与桌面悬停，将命中引用标记的轻点交给 [onTapQuote]。
class DiaryQuoteTapLayer extends StatefulWidget {
  const DiaryQuoteTapLayer({
    super.key,
    required this.editorController,
    required this.quoteAnnotations,
    required this.onTapQuote,
    required this.child,
  });

  final DiaryEditorController editorController;
  final DiaryQuoteAnnotationController? quoteAnnotations;
  final ValueChanged<List<String>>? onTapQuote;
  final Widget child;

  @override
  State<DiaryQuoteTapLayer> createState() => _DiaryQuoteTapLayerState();
}

class _DiaryQuoteTapLayerState extends State<DiaryQuoteTapLayer> {
  static const String _panInterceptorKey = 'diary_quote_edit_tap_pan_guard';

  int _pointers = 0;
  int? _pointer;
  Offset? _downPosition;
  Duration? _downTime;
  bool _selectionRangedAtDown = false;
  bool _hoverPointer = false;
  DiaryEditorController? _registeredController;
  af.AppFlowySelectionService? _registeredSelectionService;
  late final af.SelectionGestureInterceptor _panInterceptor =
      af.SelectionGestureInterceptor(
        key: _panInterceptorKey,
        canPanStart: _canEditorPanStart,
      );

  bool get _active =>
      widget.quoteAnnotations != null && widget.onTapQuote != null;

  bool get _modifierHeld {
    if (!AppPlatform.isDesktop) return false;
    final kb = HardwareKeyboard.instance;
    return kb.isControlPressed || kb.isMetaPressed;
  }

  @override
  void initState() {
    super.initState();
    _scheduleSyncPanInterceptor();
  }

  @override
  void didUpdateWidget(DiaryQuoteTapLayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.editorController, widget.editorController) ||
        !identical(oldWidget.quoteAnnotations, widget.quoteAnnotations) ||
        (oldWidget.onTapQuote == null) != (widget.onTapQuote == null)) {
      _unregisterPanInterceptor();
      _scheduleSyncPanInterceptor();
    }
  }

  void _scheduleSyncPanInterceptor() {
    if (!AppPlatform.isDesktop ||
        !_active ||
        widget.editorController.readOnly) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _syncPanInterceptor();
    });
  }

  void _syncPanInterceptor() {
    if (!AppPlatform.isDesktop ||
        !_active ||
        widget.editorController.readOnly ||
        widget.editorController.isDisposed) {
      _unregisterPanInterceptor();
      return;
    }
    final state =
        widget.editorController.state.service.selectionServiceKey.currentState;
    if (state is! af.AppFlowySelectionService) return;
    final service = state as af.AppFlowySelectionService;
    if (identical(_registeredSelectionService, service) &&
        identical(_registeredController, widget.editorController)) {
      return;
    }
    _unregisterPanInterceptor();
    try {
      service.registerGestureInterceptor(_panInterceptor);
    } on TypeError {
      // 上游 SelectionServiceWidget 的内部 forwardKey 尚未挂好时安全跳过。
      return;
    }
    _registeredController = widget.editorController;
    _registeredSelectionService = service;
  }

  void _unregisterPanInterceptor() {
    final service = _registeredSelectionService;
    final controller = _registeredController;
    _registeredSelectionService = null;
    _registeredController = null;
    if (service == null || controller == null || controller.isDisposed) return;
    if (!identical(
      controller.state.service.selectionServiceKey.currentState,
      service,
    )) {
      return;
    }
    if (service is State && !(service as State).mounted) return;
    try {
      service.unregisterGestureInterceptor(_panInterceptorKey);
    } on TypeError {
      // 整棵编辑器卸载时 SelectionServiceWidget.forwardKey 可能已先置空，
      // 对应 DesktopSelectionServiceWidget 随之销毁，无需反注册。
    }
  }

  /// 桌面端编辑态点击引用角标或 Ctrl/⌘+点击引用文字时，阻止
  /// `DesktopSelectionService` 的 `ImmediateMultiDragGestureRecognizer` 在轻微
  /// 鼠标抖动时开始框选并改动选区。
  bool _canEditorPanStart(DragStartDetails details) {
    if (!AppPlatform.isDesktop || !_active) return true;
    final quotes = widget.quoteAnnotations!;
    final editor = widget.editorController;
    if (editor.readOnly || editor.isDisposed || !quotes.hasResolvedQuotes) {
      return true;
    }
    if (editor.blockSelection.isActive) return true;
    final sel = editor.state.selection;
    if (sel != null && !sel.isCollapsed) return true;
    final hit = quotes.hitTestGlobal(
      details.globalPosition,
      badgeOnly: !_modifierHeld,
    );
    return hit == null || hit.commentIds.isEmpty;
  }

  void _onPointerDown(PointerDownEvent event) {
    // 编辑态由 [_QuoteEditTapRecognizer] 经手势竞技场独占轻点，只读态才走观察者路径。
    if (!_active || !widget.editorController.readOnly) return;
    // 仅响应主键轻点，右键留给上下文菜单。
    if (event.kind == PointerDeviceKind.mouse &&
        event.buttons != kPrimaryMouseButton) {
      return;
    }
    _pointers++;
    if (_pointers > 1) {
      _resetTap();
      return;
    }
    _pointer = event.pointer;
    _downPosition = event.position;
    _downTime = event.timeStamp;
    final sel = widget.editorController.state.isDisposed
        ? null
        : widget.editorController.state.selection;
    _selectionRangedAtDown = sel != null && !sel.isCollapsed;
  }

  void _onPointerMove(PointerMoveEvent event) {
    final down = _downPosition;
    if (event.pointer != _pointer || down == null) return;
    if ((event.position - down).distance > kTouchSlop) {
      _resetTap();
    }
  }

  void _onPointerUp(PointerUpEvent event) {
    _pointers = _pointers > 0 ? _pointers - 1 : 0;
    final down = _downPosition;
    final downTime = _downTime;
    final wasRanged = _selectionRangedAtDown;
    if (event.pointer != _pointer || down == null || downTime == null) {
      return;
    }
    _resetTap();
    if (!_active || !widget.editorController.readOnly || wasRanged) return;
    if (event.timeStamp - downTime > kLongPressTimeout) return;

    final quotes = widget.quoteAnnotations!;
    final editor = widget.editorController;
    if (editor.isDisposed || !quotes.hasResolvedQuotes) return;

    // 段落选择模式里不抢点按。
    if (editor.blockSelection.isActive) return;

    final hit = quotes.hitTestGlobal(event.position, badgeOnly: false);
    if (hit == null || hit.commentIds.isEmpty) return;

    // 只读态点在文字本身而非角标时，若该处是链接，优先让链接自己打开。
    if (!hit.hitBadge && _isLinkAt(editor, event.position)) {
      return;
    }

    final ids = hit.commentIds;
    scheduleMicrotask(() {
      if (!mounted || editor.isDisposed) return;
      if (ModalRoute.of(context)?.isCurrent == false) return;
      // 若本次轻点恰好产生了非折叠选区，不误触发跳转。
      final liveSel = editor.state.selection;
      if (liveSel != null && !liveSel.isCollapsed) return;
      widget.onTapQuote?.call(ids);
    });
  }

  List<String>? _hitEditTapDown(PointerDownEvent event) {
    if (!_active) return null;
    final quotes = widget.quoteAnnotations!;
    final editor = widget.editorController;
    if (editor.readOnly || editor.isDisposed || !quotes.hasResolvedQuotes) {
      return null;
    }
    if (editor.blockSelection.isActive) return null;
    final sel = editor.state.selection;
    if (sel != null && !sel.isCollapsed) return null;
    final badgeOnly = !_modifierHeld;
    final hit = quotes.hitTestGlobal(event.position, badgeOnly: badgeOnly);
    if (hit == null || hit.commentIds.isEmpty) return null;
    return hit.commentIds;
  }

  List<String>? _hitEditTapUp(PointerUpEvent event) {
    if (!_active) return null;
    final quotes = widget.quoteAnnotations!;
    final editor = widget.editorController;
    if (editor.readOnly || editor.isDisposed || !quotes.hasResolvedQuotes) {
      return null;
    }
    if (editor.blockSelection.isActive) return null;
    final badgeOnly = !_modifierHeld;
    final hit = quotes.hitTestGlobal(event.position, badgeOnly: badgeOnly);
    if (hit == null || hit.commentIds.isEmpty) return null;
    return hit.commentIds;
  }

  bool _shouldClaimEagerlyOnDown(PointerDownEvent event) =>
      AppPlatform.isDesktop &&
      (event.kind != PointerDeviceKind.touch || _modifierHeld);

  void _claimEditTapPointer(int pointer) {
    widget.quoteAnnotations?.claimTapPointer(pointer);
  }

  void _dispatchConfirmedEditTap(List<String> ids) {
    if (!mounted || widget.editorController.isDisposed) return;
    if (ModalRoute.of(context)?.isCurrent == false) return;
    widget.onTapQuote?.call(ids);
  }

  void _onPointerCancel(PointerCancelEvent event) {
    _pointers = _pointers > 0 ? _pointers - 1 : 0;
    if (event.pointer == _pointer) {
      _resetTap();
    }
  }

  void _resetTap() {
    _pointer = null;
    _downPosition = null;
    _downTime = null;
    _selectionRangedAtDown = false;
  }

  bool _isLinkAt(DiaryEditorController editor, Offset global) {
    final pos = diaryTextPositionAt(editor.state, global, tolerance: 2);
    if (pos == null) return false;
    final delta = editor.document.nodeAtPath(pos.path)?.delta;
    if (delta == null || delta.isEmpty) return false;
    final probeOffset = pos.offset >= delta.length
        ? delta.length - 1
        : pos.offset;
    final attrs = delta.sliceAttributes(probeOffset + 1);
    final href = attrs?[kDiaryInlineHref];
    return href is String && href.isNotEmpty;
  }

  void _onHover(PointerHoverEvent event) {
    final quotes = widget.quoteAnnotations;
    if (!_active || quotes == null || !quotes.hasResolvedQuotes) {
      _clearHover();
      return;
    }
    final badgeOnly = !widget.editorController.readOnly && !_modifierHeld;
    final hit = quotes.hitTestGlobal(event.position, badgeOnly: badgeOnly);
    final ids = hit == null ? const <String>{} : hit.commentIds.toSet();
    quotes.setHoveredCommentIds(ids);
    final nextPointer = ids.isNotEmpty;
    if (nextPointer != _hoverPointer) {
      setState(() => _hoverPointer = nextPointer);
    }
  }

  void _clearHover() {
    widget.quoteAnnotations?.setHoveredCommentIds(const <String>{});
    if (_hoverPointer) {
      setState(() => _hoverPointer = false);
    }
  }

  @override
  void dispose() {
    _unregisterPanInterceptor();
    widget.quoteAnnotations?.setHoveredCommentIds(const <String>{});
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Widget child = RawGestureDetector(
      behavior: HitTestBehavior.translucent,
      gestures: <Type, GestureRecognizerFactory>{
        _QuoteEditTapRecognizer:
            GestureRecognizerFactoryWithHandlers<_QuoteEditTapRecognizer>(
              () => _QuoteEditTapRecognizer(
                hitTestDown: _hitEditTapDown,
                hitTestUp: _hitEditTapUp,
                shouldClaimEagerly: _shouldClaimEagerlyOnDown,
                onClaimPointer: _claimEditTapPointer,
                onConfirmedTap: _dispatchConfirmedEditTap,
              ),
              (_QuoteEditTapRecognizer instance) {
                instance
                  ..hitTestDown = _hitEditTapDown
                  ..hitTestUp = _hitEditTapUp
                  ..shouldClaimEagerly = _shouldClaimEagerlyOnDown
                  ..onClaimPointer = _claimEditTapPointer
                  ..onConfirmedTap = _dispatchConfirmedEditTap;
              },
            ),
      },
      child: Listener(
        onPointerDown: _onPointerDown,
        onPointerMove: _onPointerMove,
        onPointerUp: _onPointerUp,
        onPointerCancel: _onPointerCancel,
        child: widget.child,
      ),
    );
    // 桌面端始终保留同深度 MouseRegion，避免评论流异步到达使 `_active`
    // 从 false 翻为 true 时把内层 AppFlowyEditor 及其 Overlay 整棵卸载重建。
    if (AppPlatform.isDesktop) {
      child = MouseRegion(
        opaque: false,
        cursor: _active && _hoverPointer
            ? SystemMouseCursors.click
            : MouseCursor.defer,
        onHover: _active ? _onHover : null,
        onExit: _active ? (_) => _clearHover() : null,
        child: child,
      );
    }
    return child;
  }
}

/// 编辑态引用角标 / 桌面修饰键点按识别器：
/// - 按下时未命中角标不入场竞争，普通点按与光标放置零开销；
/// - 移动超过触摸容差时自动退出，保持外层列表拖动滚动；
/// - 达到长按时长时主动退场，让位给 AppFlowy 长按选字；
/// - 确认为轻点抬起时在竞技场清场前主动宣告胜出，淘汰内层 AppFlowy 的
///   `TapGestureRecognizer`，阻止移动光标、弹起软键盘及视口回滚正文。
class _QuoteEditTapRecognizer extends PrimaryPointerGestureRecognizer {
  _QuoteEditTapRecognizer({
    required this.hitTestDown,
    required this.hitTestUp,
    required this.shouldClaimEagerly,
    required this.onClaimPointer,
    required this.onConfirmedTap,
  }) : super(deadline: kLongPressTimeout);

  List<String>? Function(PointerDownEvent event) hitTestDown;
  List<String>? Function(PointerUpEvent event) hitTestUp;
  bool Function(PointerDownEvent event) shouldClaimEagerly;
  ValueChanged<int> onClaimPointer;
  ValueChanged<List<String>> onConfirmedTap;

  Duration? _downTime;
  List<String>? _pendingIds;
  bool _wonArena = false;

  @override
  bool isPointerAllowed(PointerDownEvent event) {
    if (event.kind == PointerDeviceKind.mouse &&
        event.buttons != kPrimaryMouseButton) {
      return false;
    }
    if (state != GestureRecognizerState.ready) {
      return false;
    }
    final ids = hitTestDown(event);
    if (ids == null || ids.isEmpty) {
      return false;
    }
    return super.isPointerAllowed(event);
  }

  @override
  void addPointer(PointerDownEvent event) {
    // 第二根手指按下时放弃当前轻点，避免双指缩放/滚动误触跳转。
    if (state != GestureRecognizerState.ready && primaryPointer != null) {
      resolve(GestureDisposition.rejected);
      _resetState();
      return;
    }
    super.addPointer(event);
  }

  @override
  void addAllowedPointer(PointerDownEvent event) {
    _wonArena = false;
    _downTime = event.timeStamp;
    _pendingIds = null;
    super.addAllowedPointer(event);
    // 桌面鼠标（或按住 Ctrl/⌘）在按下瞬间宣告 eagerWinner，在 AppFlowy
    // DesktopSelectionService 的 100ms kPressTimeout 触发 _onTapDown 移光标
    // 前就淘汰其 TapGestureRecognizer；触摸长按/滚动仍推迟至抬起时再判定。
    if (shouldClaimEagerly(event)) {
      resolve(GestureDisposition.accepted);
    }
  }

  @override
  void handlePrimaryPointer(PointerEvent event) {
    if (event is PointerUpEvent) {
      final downTime = _downTime;
      if (downTime == null || event.timeStamp - downTime > kLongPressTimeout) {
        resolve(GestureDisposition.rejected);
        _resetState();
        return;
      }
      final ids = hitTestUp(event);
      if (ids == null || ids.isEmpty) {
        resolve(GestureDisposition.rejected);
        _resetState();
        return;
      }
      onClaimPointer(event.pointer);
      if (_wonArena) {
        _resetState();
        onConfirmedTap(ids);
      } else {
        _pendingIds = ids;
        resolve(GestureDisposition.accepted);
      }
    } else if (event is PointerCancelEvent) {
      resolve(GestureDisposition.rejected);
      _resetState();
    } else if (event is PointerMoveEvent &&
        event.kind == PointerDeviceKind.mouse &&
        event.buttons != kPrimaryMouseButton) {
      resolve(GestureDisposition.rejected);
      _resetState();
    }
  }

  @override
  void resolve(GestureDisposition disposition) {
    if (_wonArena && disposition == GestureDisposition.rejected) {
      _resetState();
    }
    super.resolve(disposition);
  }

  @override
  void didExceedDeadline() {
    resolve(GestureDisposition.rejected);
    _resetState();
  }

  @override
  void acceptGesture(int pointer) {
    super.acceptGesture(pointer);
    if (pointer == primaryPointer) {
      _wonArena = true;
      final ids = _pendingIds;
      if (ids != null && ids.isNotEmpty) {
        _resetState();
        onConfirmedTap(ids);
      }
    }
  }

  @override
  void rejectGesture(int pointer) {
    super.rejectGesture(pointer);
    if (pointer == primaryPointer) {
      _resetState();
    }
  }

  void _resetState() {
    _wonArena = false;
    _downTime = null;
    _pendingIds = null;
  }

  @override
  String get debugDescription => 'quote edit tap';
}
