// 流式回答的“匀速释放”：网络一阵一阵地送来文字，直接显示会一顿一顿地成块
// 蹦出来；这里把已经收到的文字按稳定的速度逐字放出，观感连贯。
//
// 输入：已经收到的全文（不断变长）与它是否还在生成。
// 输出：只画出“放到这里”的那一段 Markdown（流式增量解析、新段淡入、末尾
//       可选流式圆角条光标）。
// 副作用：无。这只是显示层的节奏——停止、复制、落库用的始终是控制器里的
//         完整文字，与这里放到哪里无关。
//
// 性能优化：
// - 逐帧由 `Ticker` 推进，没有积压就停表，只有放出的字数变了才重建。
// - 引用规范化按前缀增量缓存，避免 120Hz 每一帧都对全文跑正则（O(Δ) 而非 O(N)）。
// - 非流式且已放完的历史回答可直接复用调用方传入的 [preParsedBlocks]，零解析开销。
// - 系统开着“减少动画”时不做节奏，收到多少显示多少，光标也不闪烁。

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../../app/theme/expressive_motion.dart';
import '../../settings/models/release_notes_document.dart';
import '../viewmodels/ai_citations.dart';
import 'ai_markdown_view.dart';

/// 释放速度的计算（纯函数，便于测试）。
abstract final class AiRevealPace {
  /// 积压在这么久之内放完（秒）。
  static const double catchUpSeconds = 0.35;

  /// 最低速度（字 / 秒）：积压很少时也不拖沓。
  static const double minRate = 40;

  /// 已经放出 [shown]（可带小数）、共收到 [total] 字，过了 [seconds] 秒之后
  /// 应该放到哪里。不会超过 [total]。
  static double advance(double shown, int total, double seconds) {
    final backlog = total - shown;
    if (backlog <= 0 || seconds <= 0) {
      return shown > total ? total + 0.0 : shown;
    }
    final rate = backlog / catchUpSeconds > minRate
        ? backlog / catchUpSeconds
        : minRate;
    final next = shown + rate * seconds;
    return next > total ? total + 0.0 : next;
  }

  /// 把切开的位置挪到不拆开代理对的地方（落在低位代理上就往后挪一位）。
  static int safeCut(String text, int index) {
    if (index <= 0) return 0;
    if (index >= text.length) return text.length;
    final unit = text.codeUnitAt(index);
    return unit >= 0xDC00 && unit <= 0xDFFF ? index + 1 : index;
  }
}

/// 进行中的那一项与落库后的回答之间交接“放到了哪里”。对话页持有一个，
/// 传给进行中的回答与最后一条回答。
class AiRevealHandoff {
  String _text = '';
  int _shown = 0;
  final Stopwatch _sinceUpdate = Stopwatch();

  /// 交接的有效期：超过这么久没有更新就算“隔了一阵”。
  static const Duration freshness = Duration(seconds: 1);

  /// 记下这一刻放到了哪里。
  void update(String text, int shown) {
    _text = text;
    _shown = shown;
    _sinceUpdate
      ..reset()
      ..start();
  }

  /// [text] 是不是刚才那段文字（或它的延长）。还什么都没放出过时不算——
  /// 空前缀与任何文字都“对得上”，新的一轮会被当成放完了的旧回答。
  bool matches(String text) =>
      _shown > 0 &&
      _shown <= _text.length &&
      text.startsWith(_text.substring(0, _shown));

  /// 刚刚还在放（可以接着放）。
  bool get fresh => _sinceUpdate.isRunning && _sinceUpdate.elapsed < freshness;

  int get shown => _shown;
}

/// 按节奏放出的回答正文。
class AiRevealedMarkdown extends StatefulWidget {
  const AiRevealedMarkdown({
    super.key,
    required this.text,
    required this.live,
    this.handoff,
    this.onCitation,
    this.activeCitationRef,
    this.bodyStyle,
    this.preParsedBlocks,
    this.showCaret = false,
  });

  /// 已经收到的全文。
  final String text;

  /// 还在生成（文字会继续变长）。
  final bool live;

  final AiRevealHandoff? handoff;
  final ValueChanged<String>? onCitation;
  final String? activeCitationRef;
  final TextStyle? bodyStyle;

  /// 历史消息预解析好的块列表；仅在非流式且已全部放出时直接复用。
  final List<ReleaseNoteBlock>? preParsedBlocks;

  /// 流式生成中是否在末尾附带呼吸/闪烁的圆角条光标。
  final bool showCaret;

  @override
  State<AiRevealedMarkdown> createState() => _AiRevealedMarkdownState();
}

class _AiRevealedMarkdownState extends State<AiRevealedMarkdown>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_onTick);

  /// 放到了哪里（带小数，逐帧累加）。
  double _shown = 0;
  Duration _lastTick = Duration.zero;

  /// 增量引用规范化状态：避免流式时每帧对整段长文本重新跑正则。
  static const int _maxOpenBracketLookahead = 64;
  String _normSource = '';
  int _normCommittedRawEnd = 0;
  final StringBuffer _normCommitted = StringBuffer();
  int _lastNormalizedCut = -1;
  String _lastNormalizedOutput = '';

  /// 流式卡顿感知：超过 [ExpressiveMotion.aiStallPause] 未收到新字时，
  /// 光标从 1s 闪烁切换为更平缓的慢呼吸。
  Timer? _stallTimer;
  bool _stalled = false;

  @override
  void initState() {
    super.initState();
    _shown = _initialShown().toDouble();
    _armStallTimer();
  }

  /// 建立时从哪里开始：接着刚才那一项放；隔了一阵或对不上时，进行中的从头
  /// 放（新的一轮），已经落库的直接显示全部。
  int _initialShown() {
    final text = widget.text;
    final handoff = widget.handoff;
    if (handoff != null && handoff.matches(text)) {
      return handoff.fresh ? handoff.shown : text.length;
    }
    return widget.live ? 0 : text.length;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(AiRevealedMarkdown oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 换了一段文字（不是原来的延长）：从头来过。
    if (widget.text != oldWidget.text &&
        !widget.text.startsWith(oldWidget.text)) {
      _shown = widget.live ? 0 : widget.text.length.toDouble();
      _resetNormalization();
    }
    if (widget.text.length != oldWidget.text.length ||
        widget.live != oldWidget.live ||
        widget.showCaret != oldWidget.showCaret) {
      _armStallTimer();
    }
    _sync();
  }

  @override
  void dispose() {
    _stallTimer?.cancel();
    _ticker.dispose();
    super.dispose();
  }

  void _armStallTimer() {
    _stallTimer?.cancel();
    _stallTimer = null;
    if (!widget.live || !widget.showCaret) {
      _stalled = false;
      return;
    }
    if (_stalled) _stalled = false;
    _stallTimer = Timer(ExpressiveMotion.aiStallPause, () {
      if (mounted && widget.live && widget.showCaret && !_stalled) {
        setState(() => _stalled = true);
      }
    });
  }

  void _resetNormalization() {
    _normSource = '';
    _normCommittedRawEnd = 0;
    _normCommitted.clear();
    _lastNormalizedCut = -1;
    _lastNormalizedOutput = '';
  }

  /// 增量计算前 [cut] 个字符规范化引用后的文本。
  String _normalizedSlice(int cut) {
    if (cut <= 0) return '';
    final full = widget.text;
    if (_lastNormalizedCut == cut && identical(_normSource, full)) {
      return _lastNormalizedOutput;
    }
    if (!identical(_normSource, full)) {
      if (!full.startsWith(_normSource) || cut < _normCommittedRawEnd) {
        _resetNormalization();
      }
      _normSource = full;
    } else if (cut < _normCommittedRawEnd) {
      _resetNormalization();
      _normSource = full;
    }

    // 只扫描已提交位置之后的新增片段（严格 O(Δ)）：若末尾有尚未闭合的 `[`，
    // 且尚未换行且长度在引用上限内，把它留到下一次再提交，避免拆断跨帧出现的
    // `[D1, D2]`；普通未闭合 `[` 超过上限或遇到换行立即提交，防止退化回 O(N)。
    final slice = cut >= full.length ? full : full.substring(0, cut);
    final pending = slice.substring(_normCommittedRawEnd);
    final openInPending = pending.lastIndexOf('[');
    final closeInPending = openInPending >= 0
        ? pending.indexOf(']', openInPending)
        : -1;
    final holdOpen =
        openInPending >= 0 &&
        closeInPending < 0 &&
        pending.length - openInPending <= _maxOpenBracketLookahead &&
        !pending.substring(openInPending).contains('\n');
    final commitLen = holdOpen ? openInPending : pending.length;
    if (commitLen > 0) {
      _normCommitted.write(
        aiNormalizeCitations(pending.substring(0, commitLen)),
      );
      _normCommittedRawEnd += commitLen;
    }
    final committed = _normCommitted.toString();
    final tail = commitLen < pending.length
        ? aiNormalizeCitations(pending.substring(commitLen))
        : '';
    _lastNormalizedCut = cut;
    _lastNormalizedOutput = tail.isEmpty ? committed : '$committed$tail';
    return _lastNormalizedOutput;
  }

  /// 有积压就开表，没有就停；减少动画时直接放完。
  void _sync() {
    final total = widget.text.length;
    if (_shown > total) _shown = total.toDouble();
    if (ExpressiveMotion.reduceMotion(context)) {
      _shown = total.toDouble();
    }
    if (_shown < total) {
      if (!_ticker.isActive) {
        _lastTick = Duration.zero;
        _ticker.start();
      }
    } else if (_ticker.isActive) {
      _ticker.stop();
    }
    // 只有还在生成或还在放的才记进交接：早已放完的旧回答重建时不去覆盖
    // 正在进行的那一项记下的位置。
    if (widget.live || _shown < total) {
      widget.handoff?.update(widget.text, _cut);
    }
  }

  void _onTick(Duration elapsed) {
    final seconds = (elapsed - _lastTick).inMicroseconds / 1e6;
    _lastTick = elapsed;
    final total = widget.text.length;
    final before = _cut;
    _shown = AiRevealPace.advance(_shown, total, seconds);
    if (_shown >= total) _ticker.stop();
    final after = _cut;
    if (after != before) {
      widget.handoff?.update(widget.text, after);
      setState(() {});
    }
  }

  /// 这一帧显示到哪个位置。
  int get _cut => AiRevealPace.safeCut(widget.text, _shown.floor());

  @override
  Widget build(BuildContext context) {
    final cut = _cut;
    final done = cut >= widget.text.length;
    final streaming = widget.live || !done;
    final usePreParsed = !streaming && widget.preParsedBlocks != null;
    final showCaret = widget.showCaret && streaming;
    return AiMarkdownView(
      markdown: usePreParsed ? '' : _normalizedSlice(cut),
      preParsedBlocks: usePreParsed ? widget.preParsedBlocks : null,
      onCitation: widget.onCitation,
      activeCitationRef: widget.activeCitationRef,
      bodyStyle: widget.bodyStyle,
      streaming: streaming,
      trailingSpan: showCaret
          ? WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: _AiStreamingCaret(slow: _stalled),
            )
          : null,
    );
  }
}

/// 流式正文末尾的圆角条光标（8×17，圆角 3，主色 70%）。
///
/// 正常出字时按 [ExpressiveMotion.aiCaretLoop]（1s）闪烁；流停顿超过
/// [ExpressiveMotion.aiStallPause] 后切为 [ExpressiveMotion.aiCaretSlowLoop]
/// 慢呼吸，减少动画时静止显示。
class _AiStreamingCaret extends StatefulWidget {
  const _AiStreamingCaret({required this.slow});

  final bool slow;

  @override
  State<_AiStreamingCaret> createState() => _AiStreamingCaretState();
}

class _AiStreamingCaretState extends State<_AiStreamingCaret>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: widget.slow
        ? ExpressiveMotion.aiCaretSlowLoop
        : ExpressiveMotion.aiCaretLoop,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncAnimation();
  }

  @override
  void didUpdateWidget(_AiStreamingCaret oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.slow != widget.slow) {
      _controller.duration = widget.slow
          ? ExpressiveMotion.aiCaretSlowLoop
          : ExpressiveMotion.aiCaretLoop;
      _syncAnimation(restart: true);
    }
  }

  void _syncAnimation({bool restart = false}) {
    if (ExpressiveMotion.reduceMotion(context)) {
      _controller.stop();
      _controller.value = 1;
      return;
    }
    if (restart) {
      // AnimationController.repeat() 在启动时会把当时的 duration 固化进
      // _RepeatingSimulation；切换慢呼吸必须重新调用 repeat()，并保留当前
      // value 继续往返，避免亮度突跳。
      final current = _controller.value;
      _controller
        ..stop()
        ..value = current
        ..repeat(reverse: true);
    } else if (!_controller.isAnimating) {
      _controller.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary.withValues(alpha: 0.72);
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: 3),
      child: FadeTransition(
        opacity: Tween<double>(begin: 0.2, end: 1.0).animate(
          CurvedAnimation(parent: _controller, curve: Curves.easeInOut),
        ),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(3),
          ),
          child: const SizedBox(width: 8, height: 17),
        ),
      ),
    );
  }
}
