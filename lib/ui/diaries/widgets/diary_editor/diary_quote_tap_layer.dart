/// 正文引用评论的点按 / 桌面悬停交互层与落点微光动画宿主。
///
/// 职责边界：
/// - [DiaryQuoteGlowHost]：挂在预览页 / 编辑页正文外侧，按 [ExpressiveMotion]
///   节拍驱动定位到达后的呼吸微光（不重建正文块，仅通知对应节点重绘）；
/// - [DiaryQuoteTapLayer]：不参与手势竞争的 [Listener]（预览态单击引用文字或
///   角标即跳转，编辑态单击角标或桌面 Ctrl/⌘+点击才跳转，绝不打断打字、选字、
///   翻页与链接打开）；桌面端附加 [MouseRegion] 提供手型指针与悬停高亮。
library;

import 'dart:async';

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
  int _pointers = 0;
  int? _pointer;
  Offset? _downPosition;
  Duration? _downTime;
  bool _selectionRangedAtDown = false;
  bool _hoverPointer = false;

  bool get _active =>
      widget.quoteAnnotations != null && widget.onTapQuote != null;

  bool get _modifierHeld {
    if (!AppPlatform.isDesktop) return false;
    final kb = HardwareKeyboard.instance;
    return kb.isControlPressed || kb.isMetaPressed;
  }

  void _onPointerDown(PointerDownEvent event) {
    if (!_active) return;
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
    if (!_active || wasRanged) return;
    if (event.timeStamp - downTime > kLongPressTimeout) return;

    final quotes = widget.quoteAnnotations!;
    final editor = widget.editorController;
    if (editor.isDisposed || !quotes.hasResolvedQuotes) return;

    // 段落选择模式里不抢点按。
    if (editor.blockSelection.isActive) return;

    final badgeOnly = !editor.readOnly && !_modifierHeld;
    final hit = quotes.hitTestGlobal(event.position, badgeOnly: badgeOnly);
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
    widget.quoteAnnotations?.setHoveredCommentIds(const <String>{});
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Widget child = Listener(
      onPointerDown: _onPointerDown,
      onPointerMove: _onPointerMove,
      onPointerUp: _onPointerUp,
      onPointerCancel: _onPointerCancel,
      child: widget.child,
    );
    if (AppPlatform.isDesktop && _active) {
      child = MouseRegion(
        opaque: false,
        cursor: _hoverPointer ? SystemMouseCursors.click : MouseCursor.defer,
        onHover: _onHover,
        onExit: (_) => _clearHover(),
        child: child,
      );
    }
    return child;
  }
}
