// 思考过程与工具实时折叠块（重设计版，见设计稿 02 / 03 / 04 / 09#4 / 09#8）：
//
// - 实时阶段（[autoExpandLive] 且 [live] 且有步骤）：自动展开为 20 圆角过程卡，
//   顶部三颗错峰呼吸圆点（`aiDotLoop` 1200ms + `aiDotStagger` 150ms）+ 当前动作/
//   累计摘要 + “收起 ▴”；下方时间线 1.5dp 竖线串起 24dp 节点，正在执行的步骤带
//   主色脉动光晕（`flowLoop` 1800ms），新到达步骤依次滑入。
// - 正文开始流式输出时（[live] 从 true 变为 false）：若用户未手动切换过展开态，
//   先停一拍（`ExpressiveMotion.beat` 150ms），再以 `ExpressiveMotion.standard` +
//   `spatial` 平滑收起为 36dp 紧凑摘要胶囊（“思考了 N 秒 · 调用了 M 个工具 ▾”）。
//   用户一旦手动展开或收起，全程尊重用户选择，不再自动抢控制权。
// - 已完成历史消息：默认收起为 36dp 胶囊，点按展开完整时间线与工具详情；展开态
//   记入对话 `PageStorage` 存储桶，滚出视口再回来不丢。

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../../app/theme/expressive_motion.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../app_surface/widgets/app_glass_field.dart';
import '../../../widgets/expressive_entrance.dart';
import '../../../widgets/expressive_loading_indicator.dart';
import '../../../widgets/text_selection_menu/app_text_context_menu.dart';
import '../../controllers/ai_thinking_clock.dart';
import '../../models/ai_agent_steps.dart';
import '../../tools/ai_destinations.dart';
import '../../tools/ai_tool_registry.dart';
import '../../viewmodels/ai_answer_segments.dart';
import '../../widgets/ai_markdown_view.dart';
import '../../widgets/ai_tint_badge.dart';
import '../../widgets/ai_view_state.dart';
import 'ai_answer_actions.dart';
import 'ai_subject_chips.dart';
import 'ai_tool_details_view.dart';

class AiProcessFold extends StatefulWidget {
  const AiProcessFold({
    super.key,
    required this.segment,
    required this.actions,
    this.live = false,
    this.autoExpandLive = false,
    this.clock,
    this.status,
    this.storageId,
  });

  final AiProcessSegment segment;
  final AiAnswerActions actions;

  /// 这一块正在进行（进行中一轮的最后一个折叠块）。
  final bool live;

  /// 进行中且出现步骤时是否自动展开为实时过程卡，正文开流后自动收起为胶囊。
  final bool autoExpandLive;

  /// 进行中这一步的思考计时（“正在思考 · N 秒”）。
  final AiThinkingClock? clock;

  /// 进行中的固定状态（检索问答的“正在查找相关的日记…”），优先显示。
  final String? status;

  /// 展开状态在对话存储桶里的标识（`aiReadExpanded`），也是里面工具行的
  /// 前缀；进行中的一轮为 null（不记）。
  final String? storageId;

  @override
  State<AiProcessFold> createState() => _AiProcessFoldState();
}

class _AiProcessFoldState extends State<AiProcessFold> {
  late bool _expanded = _initialExpanded();
  bool _userToggled = false;
  Timer? _ticker;
  Timer? _collapseTimer;

  bool _initialExpanded() {
    if (widget.storageId != null) {
      return aiReadExpanded(context, widget.storageId);
    }
    return widget.autoExpandLive &&
        widget.live &&
        widget.segment.items.isNotEmpty;
  }

  @override
  void initState() {
    super.initState();
    _syncTicker();
  }

  @override
  void didUpdateWidget(AiProcessFold oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncTicker();
    if (!_userToggled && widget.autoExpandLive) {
      if (widget.live && widget.segment.items.isNotEmpty && !_expanded) {
        _collapseTimer?.cancel();
        _collapseTimer = null;
        _expanded = true;
      } else if (oldWidget.live && !widget.live && _expanded) {
        // 正文开始流出：停一拍后平滑收起为紧凑摘要胶囊（设计稿 09 #8）。
        _collapseTimer?.cancel();
        final delay = ExpressiveMotion.duration(context, ExpressiveMotion.beat);
        if (delay <= Duration.zero) {
          _expanded = false;
        } else {
          _collapseTimer = Timer(delay, () {
            if (mounted && !_userToggled && !widget.live && _expanded) {
              setState(() => _expanded = false);
            }
          });
        }
      }
    }
  }

  /// 正在思考时每秒刷新一次摘要里的秒数；不思考了就停。
  void _syncTicker() {
    final running = widget.live && (widget.clock?.running ?? false);
    if (running && _ticker == null) {
      _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        setState(() {});
        if (!(widget.live && (widget.clock?.running ?? false))) {
          _ticker?.cancel();
          _ticker = null;
        }
      });
    } else if (!running) {
      _ticker?.cancel();
      _ticker = null;
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _collapseTimer?.cancel();
    super.dispose();
  }

  void _toggle() {
    _collapseTimer?.cancel();
    _collapseTimer = null;
    setState(() {
      _userToggled = true;
      _expanded = !_expanded;
    });
    aiWriteExpanded(context, widget.storageId, _expanded);
  }

  /// 这个折叠块到此刻为止的思考总时长（毫秒）。
  int _thinkingMs() {
    final segment = widget.segment;
    final clock = widget.clock;
    if (!widget.live || clock == null) return segment.thinkingMs;
    final current =
        segment.thinkingMs - segment.liveThinkingMs + clock.elapsedMs;
    return current > segment.thinkingMs ? current : segment.thinkingMs;
  }

  /// 进行中的摘要。
  (String, String?) _liveSummary(AppLocalizations l10n) {
    if (widget.status case final status?) return (status, null);
    final segment = widget.segment;
    final last = segment.items.lastOrNull;
    if (last is AiPreparingItem) {
      final tool = aiToolByName(last.tool);
      return (
        tool == null
            ? l10n.aiAgentPreparing
            : tool.label(l10n, const <String, Object?>{}),
        null,
      );
    }
    if (last is AiToolItem && !last.call.status.finished) {
      final tool = aiToolByName(last.call.tool);
      return (
        tool?.labelWith(l10n, last.call.args, last.call.subjects) ??
            last.call.tool,
        null,
      );
    }
    final seconds = _thinkingMs() ~/ 1000;
    if (segment.toolCount == 0) {
      return (
        seconds >= 1
            ? l10n.aiProcessThinkingFor(seconds)
            : l10n.aiPanelThinking,
        null,
      );
    }
    final failed = segment.failedCount;
    return (
      <String>[
        if (seconds >= 1)
          l10n.aiProcessThoughtFor(seconds)
        else if (segment.thought)
          l10n.aiProcessThought,
        l10n.aiProcessTools(segment.toolCount),
      ].join(' · '),
      failed > 0 ? l10n.aiProcessFailed(failed) : null,
    );
  }

  /// 结束后的摘要：思考时长、调用个数，失败另起一段（error 色）。
  (String, String?) _summary(AppLocalizations l10n) {
    final segment = widget.segment;
    final parts = <String>[
      if (segment.thinkingMs >= 1000)
        l10n.aiProcessThoughtFor((segment.thinkingMs / 1000).round())
      else if (segment.thought)
        l10n.aiProcessThought,
      if (segment.toolCount > 0) l10n.aiProcessTools(segment.toolCount),
    ];
    final failed = segment.failedCount;
    return (
      parts.isEmpty ? l10n.aiProcessSteps : parts.join(' · '),
      failed > 0 ? l10n.aiProcessFailed(failed) : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final glass = AppGlassField.of(context);
    final fill = glass?.fill ?? colors.surfaceContainerLow;
    final pillFill = glass?.fill ?? colors.surfaceContainer;
    final border =
        glass?.border ??
        BorderSide(
          color: colors.outlineVariant.withValues(alpha: 0.5),
          width: 0.8,
        );
    final live = widget.live;
    final (summary, failed) = live ? _liveSummary(l10n) : _summary(l10n);
    final canExpand = widget.segment.items.isNotEmpty;
    final showExpandedCard = _expanded && canExpand;

    return AnimatedSize(
      duration: ExpressiveMotion.durationNonZero(
        context,
        ExpressiveMotion.standard,
      ),
      curve: ExpressiveMotion.spatial,
      alignment: Alignment.topLeft,
      child: showExpandedCard
          ? Material(
              color: fill,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
                side: border,
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  InkWell(
                    onTap: _toggle,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(14, 11, 12, 11),
                      child: Row(
                        children: <Widget>[
                          if (live)
                            const _BreathingDots()
                          else
                            FaIcon(
                              FontAwesomeIcons.lightbulb,
                              size: 13,
                              color: colors.primary,
                            ),
                          const SizedBox(width: 9),
                          Expanded(
                            child: _SummaryText(
                              summary: summary,
                              failed: failed,
                              style: theme.textTheme.labelLarge?.copyWith(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                                color: live
                                    ? colors.onSurface
                                    : colors.onSurfaceVariant,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            l10n.aiReplyCollapse,
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: colors.onSurfaceVariant,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          const SizedBox(width: 4),
                          FaIcon(
                            FontAwesomeIcons.angleUp,
                            size: 11,
                            color: colors.onSurfaceVariant,
                          ),
                        ],
                      ),
                    ),
                  ),
                  Divider(
                    height: 1,
                    color: colors.outlineVariant.withValues(alpha: 0.4),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
                    child: _Timeline(
                      items: widget.segment.items,
                      live: live,
                      actions: widget.actions,
                      storageId: widget.storageId,
                    ),
                  ),
                ],
              ),
            )
          : Material(
              color: pillFill,
              shape: StadiumBorder(side: glass?.border ?? BorderSide.none),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: canExpand ? _toggle : null,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 36),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 7, 12, 7),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        if (live)
                          const _BreathingDots()
                        else
                          FaIcon(
                            FontAwesomeIcons.lightbulb,
                            size: 13,
                            color: colors.primary,
                          ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: _SummaryText(
                            summary: summary,
                            failed: failed,
                            style: theme.textTheme.labelLarge?.copyWith(
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ),
                        if (canExpand) ...<Widget>[
                          const SizedBox(width: 6),
                          FaIcon(
                            FontAwesomeIcons.angleDown,
                            size: 11,
                            color: colors.onSurfaceVariant,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
    );
  }
}

class _SummaryText extends StatelessWidget {
  const _SummaryText({
    required this.summary,
    required this.failed,
    required this.style,
  });

  final String summary;
  final String? failed;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return AnimatedSwitcher(
      duration: ExpressiveMotion.duration(context, ExpressiveMotion.fast),
      layoutBuilder: (current, previous) => Stack(
        alignment: AlignmentDirectional.centerStart,
        children: <Widget>[...previous, ?current],
      ),
      child: Text.rich(
        TextSpan(
          children: <InlineSpan>[
            TextSpan(text: summary),
            if (failed != null)
              TextSpan(
                text: ' · $failed',
                style: TextStyle(color: colors.error),
              ),
          ],
        ),
        key: ValueKey<String>('$summary$failed'),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: style,
      ),
    );
  }
}

/// 过程卡顶部三颗错峰呼吸圆点（设计稿 02 / 09 #4）。
class _BreathingDots extends StatefulWidget {
  const _BreathingDots();

  @override
  State<_BreathingDots> createState() => _BreathingDotsState();
}

class _BreathingDotsState extends State<_BreathingDots>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: ExpressiveMotion.aiDotLoop,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (ExpressiveMotion.reduceMotion(context)) {
      _controller.stop();
      _controller.value = 0.5;
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    final staggerFraction =
        ExpressiveMotion.aiDotStagger.inMilliseconds /
        ExpressiveMotion.aiDotLoop.inMilliseconds;
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            for (var i = 0; i < 3; i++) ...<Widget>[
              if (i > 0) const SizedBox(width: 3),
              _buildDot(primary, (_controller.value - i * staggerFraction) % 1),
            ],
          ],
        );
      },
    );
  }

  Widget _buildDot(Color color, double phase) {
    final wave = 0.5 - 0.5 * math.cos(phase * 2 * math.pi);
    final opacity = 0.35 + 0.65 * wave;
    final scale = 0.8 + 0.28 * wave;
    return Transform.scale(
      scale: scale,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: color.withValues(alpha: opacity),
          shape: BoxShape.circle,
        ),
        child: const SizedBox.square(dimension: 5),
      ),
    );
  }
}

/// 正在执行的工具步骤节点：实心主色圆点 + 脉动光晕环（设计稿 09 #4）。
class _ActiveNodeBadge extends StatefulWidget {
  const _ActiveNodeBadge({required this.icon});

  final FaIconData icon;

  @override
  State<_ActiveNodeBadge> createState() => _ActiveNodeBadgeState();
}

class _ActiveNodeBadgeState extends State<_ActiveNodeBadge>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: ExpressiveMotion.flowLoop,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (ExpressiveMotion.reduceMotion(context)) {
      _controller.stop();
      _controller.value = 0;
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return SizedBox.square(
      dimension: 24,
      child: Stack(
        alignment: Alignment.center,
        clipBehavior: Clip.none,
        children: <Widget>[
          AnimatedBuilder(
            animation: _controller,
            builder: (context, _) {
              final t = Curves.easeOut.transform(_controller.value);
              return Transform.scale(
                scale: 1.0 + 0.45 * t,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: colors.primary.withValues(alpha: (1 - t) * 0.55),
                      width: 1.6,
                    ),
                  ),
                  child: const SizedBox.square(dimension: 22),
                ),
              );
            },
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              color: colors.primary,
              shape: BoxShape.circle,
            ),
            child: SizedBox.square(
              dimension: 22,
              child: Center(
                child: FaIcon(widget.icon, size: 10, color: colors.onPrimary),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 展开后的时间线：竖线画在徽标后面，徽标的实底盖住它。
class _Timeline extends StatefulWidget {
  const _Timeline({
    required this.items,
    required this.live,
    required this.actions,
    this.storageId,
  });

  final List<AiProcessItem> items;
  final bool live;
  final AiAnswerActions actions;
  final String? storageId;

  @override
  State<_Timeline> createState() => _TimelineState();
}

class _TimelineState extends State<_Timeline> {
  late final int _initialCount = widget.live ? widget.items.length : 0;

  Widget _maybeSlideIn(int index, Widget child) {
    if (!widget.live || index < _initialCount) return child;
    return ExpressiveEntrance(duration: ExpressiveMotion.fast, child: child);
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final items = widget.items;
    return Stack(
      children: <Widget>[
        if (items.length > 1)
          PositionedDirectional(
            start: 11.25,
            top: 14,
            bottom: 22,
            child: ColoredBox(
              color: colors.outlineVariant.withValues(alpha: 0.7),
              child: const SizedBox(width: 1.5),
            ),
          ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            for (final (index, item) in items.indexed)
              _maybeSlideIn(index, switch (item) {
                AiThoughtItem(:final text) => _TextItem(
                  key: ValueKey<String>('thought-$index'),
                  icon: FontAwesomeIcons.lightbulb,
                  child: _ThoughtText(text: text),
                ),
                AiNarrationItem(:final text) => _TextItem(
                  key: ValueKey<String>('narration-$index'),
                  icon: FontAwesomeIcons.quoteLeft,
                  child: AiMarkdownView(
                    markdown: text,
                    onCitation: widget.actions.onCitation,
                    bodyStyle: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                      height: 1.5,
                    ),
                  ),
                ),
                AiToolItem(:final call) => _ToolItem(
                  key: ValueKey<String>('tool-${call.id}'),
                  call: call,
                  live: widget.live,
                  actions: widget.actions,
                  storageId: widget.storageId == null
                      ? null
                      : '${widget.storageId}:tool:${call.id}',
                ),
                AiPreparingItem(:final tool) => _PreparingItem(
                  key: ValueKey<String>('preparing-$index'),
                  tool: tool,
                ),
              }),
          ],
        ),
      ],
    );
  }
}

/// 时间线的一行：左侧 24dp 徽标，右侧内容。
class _Row extends StatelessWidget {
  const _Row({required this.badge, required this.child});

  final Widget badge;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          badge,
          const SizedBox(width: 10),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 2),
              child: child,
            ),
          ),
        ],
      ),
    );
  }
}

class _TextItem extends StatelessWidget {
  const _TextItem({super.key, required this.icon, required this.child});

  final FaIconData icon;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return _Row(
      badge: AiTintBadge(
        icon: icon,
        tint: AiTint.neutral,
        size: 24,
        circle: true,
      ),
      child: AppSelectionArea(child: child),
    );
  }
}

/// 思考文字：灰色小字，超过 6 行先收起，点按展开。
class _ThoughtText extends StatefulWidget {
  const _ThoughtText({required this.text});

  final String text;

  @override
  State<_ThoughtText> createState() => _ThoughtTextState();
}

class _ThoughtTextState extends State<_ThoughtText> {
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => setState(() => _all = !_all),
      child: AnimatedSize(
        duration: ExpressiveMotion.durationNonZero(
          context,
          ExpressiveMotion.medium,
        ),
        curve: ExpressiveMotion.effects,
        alignment: Alignment.topLeft,
        child: Text(
          widget.text,
          maxLines: _all ? null : 6,
          overflow: _all ? null : TextOverflow.ellipsis,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
            height: 1.55,
          ),
        ),
      ),
    );
  }
}

class _ToolItem extends StatefulWidget {
  const _ToolItem({
    super.key,
    required this.call,
    required this.live,
    required this.actions,
    this.storageId,
  });

  final AiAgentCallRecord call;
  final bool live;
  final AiAnswerActions actions;
  final String? storageId;

  @override
  State<_ToolItem> createState() => _ToolItemState();
}

class _ToolItemState extends State<_ToolItem> {
  late bool _details = aiReadExpanded(context, widget.storageId);

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final call = widget.call;
    final tool = aiToolByName(call.tool);
    final running = widget.live && !call.status.finished;
    final failed = call.status == AiToolCallStatus.failed;
    final stopped =
        !running &&
        (call.status == AiToolCallStatus.cancelled ||
            call.status == AiToolCallStatus.executing);
    final note = failed
        ? (call.summary ?? l10n.aiAgentStepFailed)
        : stopped
        ? (call.status == AiToolCallStatus.cancelled
              ? l10n.aiAgentStepCancelled
              : l10n.aiAgentStepInterrupted)
        : call.summary;
    final results = [
      for (final subject in call.subjects)
        if (!subject.input) subject,
    ];
    final expandable = AiToolDetailsView.hasDetails(l10n, call);
    return _Row(
      badge: running
          ? _ActiveNodeBadge(icon: aiGroupIcon(tool?.group))
          : AiTintBadge(
              icon: failed
                  ? FontAwesomeIcons.circleExclamation
                  : aiGroupIcon(tool?.group),
              tint: aiGroupTint(tool?.group),
              size: 24,
              circle: true,
              danger: failed,
              muted: stopped,
            ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: expandable
                ? () {
                    setState(() => _details = !_details);
                    aiWriteExpanded(context, widget.storageId, _details);
                  }
                : null,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        tool?.labelWith(l10n, call.args, call.subjects) ??
                            call.tool,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: running
                              ? FontWeight.w600
                              : FontWeight.w500,
                          color: running ? colors.primary : null,
                        ),
                      ),
                      if (note != null && note.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(
                            note,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: failed
                                  ? colors.error
                                  : colors.onSurfaceVariant,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                if (running)
                  const Padding(
                    padding: EdgeInsets.only(top: 2),
                    child: ExpressiveLoadingIndicator(size: 14),
                  )
                else if (expandable)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: AnimatedRotation(
                      turns: _details ? 0.25 : 0,
                      duration: ExpressiveMotion.duration(
                        context,
                        ExpressiveMotion.fast,
                      ),
                      child: FaIcon(
                        FontAwesomeIcons.angleRight,
                        size: 11,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (!_details && results.isNotEmpty) ...<Widget>[
            const SizedBox(height: 6),
            AiSubjectChips(
              subjects: results,
              more: call.moreSubjects,
              max: 3,
              onOpen: widget.actions.onOpenSubject,
            ),
          ],
          AnimatedSize(
            duration: ExpressiveMotion.durationNonZero(
              context,
              ExpressiveMotion.medium,
            ),
            curve: ExpressiveMotion.effects,
            alignment: Alignment.topLeft,
            child: !_details
                ? const SizedBox(width: double.infinity)
                : Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: AiToolDetailsView(
                      call: call,
                      onOpenSubject: widget.actions.onOpenSubject,
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _PreparingItem extends StatelessWidget {
  const _PreparingItem({super.key, required this.tool});

  final String tool;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final known = aiToolByName(tool);
    return _Row(
      badge: _ActiveNodeBadge(icon: aiGroupIcon(known?.group)),
      child: Text(
        known == null
            ? l10n.aiAgentPreparing
            : known.label(l10n, const <String, Object?>{}),
        style: theme.textTheme.bodyMedium?.copyWith(
          color: theme.colorScheme.primary,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }
}
