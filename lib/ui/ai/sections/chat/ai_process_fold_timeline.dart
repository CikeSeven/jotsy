part of 'ai_process_fold.dart';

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
