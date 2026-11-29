part of 'ai_action_cards.dart';

// ---------------------------------------------------------------- 改动回执

class AiChangeGroupCard extends StatelessWidget {
  const AiChangeGroupCard({
    super.key,
    required this.calls,
    required this.live,
    required this.actions,
    this.storagePrefix,
  });

  final List<AiAgentCallRecord> calls;
  final bool live;
  final AiAnswerActions actions;

  /// 行展开状态在对话存储桶里的前缀（这条回答的 id）；进行中为 null。
  final String? storagePrefix;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final undo = actions.onUndo;
    final undoable = {
      for (final call in calls)
        if (call.canUndo) call.id,
    };
    return _CardShell(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (calls.length > 1) ...<Widget>[
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 46),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
                child: Row(
                  children: <Widget>[
                    FaIcon(
                      FontAwesomeIcons.circleCheck,
                      size: 14,
                      color: colors.primary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        l10n.aiChangeGroupTitle(calls.length),
                        style: theme.textTheme.labelLarge?.copyWith(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: colors.onSurface,
                        ),
                      ),
                    ),
                    if (undo != null && undoable.length > 1)
                      TextButton.icon(
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          foregroundColor: colors.primary,
                          textStyle: theme.textTheme.labelMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        onPressed: () {
                          unawaited(HapticFeedback.lightImpact());
                          undo(undoable);
                        },
                        icon: const FaIcon(
                          FontAwesomeIcons.rotateLeft,
                          size: 11,
                        ),
                        label: Text(l10n.aiChangeUndoAll),
                      ),
                  ],
                ),
              ),
            ),
            Divider(
              height: 1,
              color: colors.outlineVariant.withValues(alpha: 0.45),
            ),
          ],
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                for (final (index, call) in calls.indexed) ...<Widget>[
                  if (index > 0)
                    Divider(
                      height: 1,
                      indent: 62,
                      endIndent: 16,
                      color: colors.outlineVariant.withValues(alpha: 0.45),
                    ),
                  _ChangeRow(
                    key: ValueKey<String>(call.id),
                    call: call,
                    live: live,
                    actions: actions,
                    storageId: storagePrefix == null
                        ? null
                        : '$storagePrefix:change:${call.id}',
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ChangeRow extends StatefulWidget {
  const _ChangeRow({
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
  State<_ChangeRow> createState() => _ChangeRowState();
}

class _ChangeRowState extends State<_ChangeRow> {
  late bool _details = aiReadExpanded(context, widget.storageId);

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final call = widget.call;
    final tool = aiToolByName(call.tool);
    final running = widget.live && !call.status.finished;
    final declined =
        call.status == AiToolCallStatus.rejected ||
        call.status == AiToolCallStatus.cancelled ||
        (!running && call.status == AiToolCallStatus.executing);
    final muted = call.undone || declined;
    final note = call.undone
        ? l10n.aiAgentStepUndone
        : switch (call.status) {
            AiToolCallStatus.rejected ||
            AiToolCallStatus.cancelled => l10n.aiAgentStepCancelled,
            AiToolCallStatus.executing when !running =>
              l10n.aiAgentStepInterrupted,
            _ => call.summary,
          };
    final chips = [
      for (final subject in call.subjects)
        if (!subject.input) subject,
    ];
    final undo = widget.actions.onUndo;
    final expandable = AiToolDetailsView.hasDetails(l10n, call);
    final motion = ExpressiveMotion.duration(context, ExpressiveMotion.medium);

    return InkWell(
      onTap: expandable
          ? () {
              setState(() => _details = !_details);
              aiWriteExpanded(context, widget.storageId, _details);
            }
          : null,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 11, 10, 11),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            // 撤销时徽标逆时针旋转 -180° 并切换为撤销箭头（设计稿 09 #7）。
            AnimatedRotation(
              turns: call.undone ? -0.5 : 0,
              duration: motion,
              curve: ExpressiveMotion.spatial,
              child: Transform.rotate(
                angle: call.undone ? math.pi : 0,
                child: AiTintBadge(
                  icon: call.undone
                      ? FontAwesomeIcons.rotateLeft
                      : aiGroupIcon(tool?.group),
                  tint: aiGroupTint(tool?.group),
                  size: 36,
                  muted: muted,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: AnimatedOpacity(
                opacity: call.undone ? 0.55 : 1.0,
                duration: motion,
                curve: ExpressiveMotion.effects,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    _AnimatedStrikeText(
                      text:
                          tool?.labelWith(l10n, call.args, call.subjects) ??
                          call.tool,
                      struck: call.undone,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                        color: muted ? colors.onSurfaceVariant : null,
                      ),
                    ),
                    if (note != null && note.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          note,
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontSize: 12.5,
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ),
                    if (!_details && chips.isNotEmpty && !muted) ...<Widget>[
                      const SizedBox(height: 8),
                      AiSubjectChips(
                        subjects: chips,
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
                              padding: const EdgeInsets.only(top: 10),
                              child: AiToolDetailsView(
                                call: call,
                                onOpenSubject: widget.actions.onOpenSubject,
                              ),
                            ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 8),
            if (running)
              const Padding(
                padding: EdgeInsets.all(8),
                child: ExpressiveLoadingIndicator(size: 16),
              )
            else if (call.canUndo && undo != null)
              FilledButton.tonal(
                style:
                    (AppGlassField.tonalButtonStyle(context) ??
                            FilledButton.styleFrom())
                        .copyWith(
                          visualDensity: VisualDensity.compact,
                          shape: const WidgetStatePropertyAll<OutlinedBorder>(
                            StadiumBorder(),
                          ),
                          padding: const WidgetStatePropertyAll<EdgeInsets>(
                            EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                          ),
                          textStyle: WidgetStatePropertyAll<TextStyle?>(
                            theme.textTheme.labelMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                onPressed: () {
                  unawaited(HapticFeedback.lightImpact());
                  undo({call.id});
                },
                child: Text(l10n.aiAgentUndo),
              ),
          ],
        ),
      ),
    );
  }
}

/// 标题撤销时的自左向右逐行删除线动画（设计稿 09 #7）。
///
/// 使用 `TextPainter.computeLineMetrics()` 按每行真实文字宽度与基线绘制，避免短
/// 标题划过右侧空白、或多行标题错落在行间距之间。
class _AnimatedStrikeText extends StatelessWidget {
  const _AnimatedStrikeText({
    required this.text,
    required this.struck,
    required this.style,
  });

  final String text;
  final bool struck;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final resolvedStyle = DefaultTextStyle.of(context).style.merge(style);
    final color =
        resolvedStyle.color ?? Theme.of(context).colorScheme.onSurfaceVariant;
    final textDirection = Directionality.of(context);
    final textScaler = MediaQuery.textScalerOf(context);
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: struck ? 1.0 : 0.0),
      duration: ExpressiveMotion.duration(context, ExpressiveMotion.medium),
      curve: ExpressiveMotion.effects,
      builder: (context, progress, child) {
        return CustomPaint(
          foregroundPainter: progress <= 0.001
              ? null
              : _StrikePainter(
                  text: text,
                  style: resolvedStyle,
                  textDirection: textDirection,
                  textScaler: textScaler,
                  progress: progress,
                  color: color,
                ),
          child: child,
        );
      },
      child: Text(text, style: style),
    );
  }
}

class _StrikePainter extends CustomPainter {
  const _StrikePainter({
    required this.text,
    required this.style,
    required this.textDirection,
    required this.textScaler,
    required this.progress,
    required this.color,
  });

  final String text;
  final TextStyle style;
  final TextDirection textDirection;
  final TextScaler textScaler;
  final double progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: textDirection,
      textScaler: textScaler,
    )..layout(maxWidth: size.width);
    final lines = painter.computeLineMetrics();
    painter.dispose();
    if (lines.isEmpty) return;

    var totalWidth = 0.0;
    for (final line in lines) {
      totalWidth += line.width;
    }
    if (totalWidth <= 0) return;

    final paint = Paint()
      ..color = color.withValues(alpha: 0.72)
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round;
    var remaining = totalWidth * progress;
    for (final line in lines) {
      if (remaining <= 0) break;
      final drawWidth = remaining.clamp(0.0, line.width);
      if (drawWidth > 0) {
        final y = line.baseline - line.ascent * 0.34;
        canvas.drawLine(
          Offset(line.left, y),
          Offset(line.left + drawWidth, y),
          paint,
        );
      }
      remaining -= line.width;
    }
  }

  @override
  bool shouldRepaint(_StrikePainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.color != color ||
      oldDelegate.text != text ||
      oldDelegate.style != style ||
      oldDelegate.textDirection != textDirection ||
      oldDelegate.textScaler != textScaler;
}
