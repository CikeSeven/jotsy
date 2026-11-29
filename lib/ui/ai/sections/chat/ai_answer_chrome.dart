part of '../ai_chat_message_view.dart';

/// 回答的头部：28dp `primaryContainer` 人设头像（可选双层错峰呼吸环）+ 名称 +
/// 状态 / 时间 / 已停止胶囊。
class AiAnswerHeader extends StatelessWidget {
  const AiAnswerHeader({
    super.key,
    required this.persona,
    this.statusText,
    this.statusIsAlert = false,
    this.timestamp,
    this.stoppedPill,
    this.breathing = false,
  });

  final AiPersonaInfo persona;
  final String? statusText;
  final bool statusIsAlert;
  final String? timestamp;
  final String? stoppedPill;
  final bool breathing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final avatar = DecoratedBox(
      decoration: BoxDecoration(
        color: colors.primaryContainer,
        shape: BoxShape.circle,
      ),
      child: SizedBox.square(
        dimension: 28,
        child: Center(
          child: Text(
            persona.emoji,
            style: const TextStyle(fontSize: 14, height: 1),
          ),
        ),
      ),
    );

    return Row(
      children: <Widget>[
        breathing ? _BreathingAvatar(child: avatar) : avatar,
        const SizedBox(width: 9),
        Flexible(
          child: Text(
            persona.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleSmall?.copyWith(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: colors.onSurface,
            ),
          ),
        ),
        if (statusText != null) ...<Widget>[
          const SizedBox(width: 8),
          Text(
            statusText!,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelMedium?.copyWith(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: statusIsAlert ? colors.error : colors.primary,
            ),
          ),
        ] else if (stoppedPill != null) ...<Widget>[
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: colors.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              stoppedPill!,
              style: theme.textTheme.labelSmall?.copyWith(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: colors.onSurfaceVariant,
              ),
            ),
          ),
        ] else if (timestamp != null) ...<Widget>[
          const SizedBox(width: 8),
          Text(
            timestamp!,
            style: theme.textTheme.labelSmall?.copyWith(
              fontSize: 12,
              color: colors.onSurfaceVariant.withValues(alpha: 0.78),
              fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
            ),
          ),
        ],
      ],
    );
  }
}

/// 头像外围双层错峰呼吸环（设计稿 09 #3，`scanLoop` 2400ms，减少动画时静止）。
class _BreathingAvatar extends StatefulWidget {
  const _BreathingAvatar({required this.child});

  final Widget child;

  @override
  State<_BreathingAvatar> createState() => _BreathingAvatarState();
}

class _BreathingAvatarState extends State<_BreathingAvatar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: ExpressiveMotion.scanLoop,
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

  Widget _ring(Color color, double phase) {
    final t = Curves.easeOut.transform(phase);
    return Transform.scale(
      scale: 1.0 + 0.52 * t,
      child: DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(
            color: color.withValues(alpha: (1 - t) * 0.42),
            width: 1.4,
          ),
        ),
        child: const SizedBox.square(dimension: 28),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return SizedBox.square(
      dimension: 28,
      child: Stack(
        alignment: Alignment.center,
        clipBehavior: Clip.none,
        children: <Widget>[
          AnimatedBuilder(
            animation: _controller,
            builder: (context, _) => Stack(
              alignment: Alignment.center,
              clipBehavior: Clip.none,
              children: <Widget>[
                _ring(primary, _controller.value),
                _ring(primary, (_controller.value + 0.5) % 1.0),
              ],
            ),
          ),
          widget.child,
        ],
      ),
    );
  }
}

class _AnswerFooter extends StatelessWidget {
  const _AnswerFooter({
    required this.parsed,
    required this.meta,
    required this.showTokens,
    required this.actions,
    required this.onSelectCitation,
    required this.onCopy,
    required this.onSaveAsDiary,
    this.activeCitationRef,
    this.onRegenerate,
    this.onDelete,
    this.onContinue,
    this.alternateModel,
    this.onRetryWithModel,
  });

  final AiParsedMessage parsed;
  final AiAnswerMeta meta;
  final bool showTokens;
  final AiAnswerActions actions;
  final String? activeCitationRef;
  final ValueChanged<AiCitation> onSelectCitation;
  final ValueChanged<String> onCopy;
  final ValueChanged<String> onSaveAsDiary;
  final VoidCallback? onRegenerate;
  final VoidCallback? onDelete;
  final VoidCallback? onContinue;
  final AiResolvedModel? alternateModel;
  final ValueChanged<AiResolvedModel>? onRetryWithModel;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final message = parsed.row;
    final citations = parsed.citations;
    final error = parsed.error;
    final hasText = parsed.hasText;
    final stepsExhausted = meta.agentEnd == 'stepsExhausted';
    final incomplete = meta.agentEnd == 'incomplete';

    final footer = <String>[
      ?meta.model,
      if (meta.thinking case final level?)
        l10n.aiChatMetaThinking(aiThinkingLevelLabel(l10n, level)),
      if (showTokens && meta.input != null && meta.output != null)
        (meta.cached ?? 0) > 0
            ? l10n.aiChatTokensCached(
                aiCompactCount(meta.input!),
                aiCompactCount(meta.cached!),
                aiCompactCount(meta.output!),
              )
            : l10n.aiChatTokens(
                aiCompactCount(meta.input!),
                aiCompactCount(meta.output!),
              ),
    ];
    final canRegenerate = onRegenerate != null && error == null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (stepsExhausted)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: AiStepsExhaustedCard(
              message: l10n.aiAgentStepsExhausted,
              onContinue: onContinue,
            ),
          )
        else if (incomplete)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(
              l10n.aiAgentIncomplete,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ),
        if (error != null) ...<Widget>[
          const SizedBox(height: 12),
          AiChatErrorCard(
            error: error,
            onRetry: onRegenerate,
            alternateModel: alternateModel,
            onRetryWithModel: onRetryWithModel,
          ),
        ],
        if (message.status != AiMessageStatus.error || hasText) ...<Widget>[
          if (meta.contextEntries != null || citations.isNotEmpty)
            AiCitationCardsStrip(
              citations: citations,
              contextEntries: meta.contextEntries ?? citations.length,
              activeCitationRef: activeCitationRef,
              onSelectCitation: onSelectCitation,
              onOpenSubject: actions.onOpenSubject,
            ),
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: _AnswerActionFooterRow(
              actionIcons: <Widget>[
                if (hasText)
                  _ActionIcon(
                    icon: FontAwesomeIcons.copy,
                    tooltip: l10n.aiPanelCopy,
                    onPressed: () => onCopy(message.content),
                  ),
                if (canRegenerate)
                  _ActionIcon(
                    icon: FontAwesomeIcons.rotateRight,
                    tooltip: l10n.aiReplyRegenerate,
                    onPressed: onRegenerate!,
                  ),
                if (hasText || onDelete != null)
                  ExpressiveMenuAnchor(
                    placement: ExpressiveMenuPlacement.start,
                    menuChildren: <Widget>[
                      if (hasText)
                        ExpressiveMenuItem(
                          leadingIcon: const FaIcon(FontAwesomeIcons.filePen),
                          onPressed: () => onSaveAsDiary(message.content),
                          child: Text(l10n.aiRecapSaveAsDiary),
                        ),
                      if (onDelete != null)
                        ExpressiveMenuItem(
                          leadingIcon: const FaIcon(FontAwesomeIcons.trashCan),
                          destructive: true,
                          onPressed: onDelete,
                          child: Text(l10n.aiChatDeleteMessage),
                        ),
                    ],
                    builder: (context, menu, _) => _ActionIcon(
                      icon: FontAwesomeIcons.ellipsisVertical,
                      tooltip: l10n.aiChatMore,
                      onPressed: menu.toggle,
                    ),
                  ),
              ],
              metaText: footer.isEmpty ? null : footer.join(' · '),
            ),
          ),
        ] else if (onDelete != null)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Padding(
              padding: const EdgeInsets.only(top: 4),
              child: _ActionIcon(
                icon: FontAwesomeIcons.trashCan,
                tooltip: l10n.aiChatDeleteMessage,
                onPressed: onDelete!,
              ),
            ),
          ),
      ],
    );
  }
}

/// 回答底部的操作按钮与元信息（模型 · 思考强度 · token）。
///
/// 宽屏或元信息较短时，按钮靠左、元信息靠右排在同一行；窄屏或开启 token
/// 显示后一行放不下时，元信息自动折到按钮下方占满整行并自然换行，不截断。
class _AnswerActionFooterRow extends StatelessWidget {
  const _AnswerActionFooterRow({
    required this.actionIcons,
    required this.metaText,
  });

  final List<Widget> actionIcons;
  final String? metaText;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 12,
      runSpacing: 0,
      children: <Widget>[
        if (actionIcons.isNotEmpty)
          Row(mainAxisSize: MainAxisSize.min, children: actionIcons),
        if (metaText != null)
          Text(
            metaText!,
            style: theme.textTheme.labelSmall?.copyWith(
              fontSize: 12,
              color: colors.onSurfaceVariant.withValues(alpha: 0.8),
              fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
            ),
          ),
      ],
    );
  }
}

class _FollowUpPill extends StatelessWidget {
  const _FollowUpPill({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final glass = AppGlassField.of(context);
    return Material(
      color: glass?.fill ?? colors.surfaceContainerLow,
      shape: StadiumBorder(
        side:
            glass?.border ??
            BorderSide(
              color: colors.outlineVariant.withValues(alpha: 0.55),
              width: 0.8,
            ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
          child: Text(
            label,
            style: theme.textTheme.labelMedium?.copyWith(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: colors.onSurface,
            ),
          ),
        ),
      ),
    );
  }
}

class _ActionIcon extends StatelessWidget {
  const _ActionIcon({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final FaIconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      visualDensity: VisualDensity.compact,
      constraints: const BoxConstraints.tightFor(width: 38, height: 38),
      onPressed: onPressed,
      icon: FaIcon(
        icon,
        size: 14,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    );
  }
}
