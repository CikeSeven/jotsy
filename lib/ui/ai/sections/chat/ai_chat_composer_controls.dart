part of 'ai_chat_composer.dart';

/// 生成中 / 等待确认时的输入栏实时状态（独立每秒刷新，不牵连消息列表）。
class AiComposerLiveStatus extends StatefulWidget {
  const AiComposerLiveStatus({
    super.key,
    required this.waitingConfirmation,
    required this.startedAt,
  });

  final bool waitingConfirmation;
  final DateTime startedAt;

  @override
  State<AiComposerLiveStatus> createState() => _AiComposerLiveStatusState();
}

class _AiComposerLiveStatusState extends State<AiComposerLiveStatus> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _syncTimer();
  }

  @override
  void didUpdateWidget(AiComposerLiveStatus oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.waitingConfirmation != widget.waitingConfirmation ||
        oldWidget.startedAt != widget.startedAt) {
      _syncTimer();
    }
  }

  void _syncTimer() {
    _timer?.cancel();
    _timer = null;
    if (!widget.waitingConfirmation) {
      _timer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  String _formatElapsed() {
    final seconds = DateTime.now()
        .difference(widget.startedAt)
        .inSeconds
        .clamp(0, 35999);
    final m = seconds ~/ 60;
    final s = (seconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    if (widget.waitingConfirmation) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(
                color: colors.error,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 7),
            Flexible(
              child: Text(
                l10n.aiChatStatusWaitingConfirm,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: colors.error,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(
              color: colors.primary,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 7),
          Flexible(
            child: Text(
              l10n.aiChatReplyingElapsed(_formatElapsed()),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelMedium?.copyWith(
                color: colors.onSurfaceVariant,
                fontWeight: FontWeight.w500,
                fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 输入框上方的一枚胶囊：已定制的范围或人设（`primaryContainer` 底，高 32dp）。
/// 点按再改；[onClear] 给出时行尾有一枚 ×，点了复原为默认。
class AiComposerChip extends StatelessWidget {
  const AiComposerChip({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.emoji,
    this.tooltip,
    this.clearTooltip,
    this.onClear,
  });

  final String label;
  final VoidCallback? onPressed;
  final FaIconData? icon;
  final String? emoji;
  final String? tooltip;
  final String? clearTooltip;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final foreground = onPressed == null
        ? colors.onPrimaryContainer.withValues(alpha: 0.5)
        : colors.onPrimaryContainer;
    final body = InkWell(
      onTap: onPressed,
      child: Padding(
        padding: EdgeInsetsDirectional.only(
          start: 11,
          end: onClear == null ? 11 : 4,
          top: 6,
          bottom: 6,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (emoji != null)
              Text(
                emoji!,
                style: theme.textTheme.labelMedium?.copyWith(fontSize: 13),
              )
            else if (icon != null)
              FaIcon(icon, size: 12, color: foreground),
            const SizedBox(width: 6),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 190),
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: foreground,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
    return Material(
      color: colors.primaryContainer,
      shape: const StadiumBorder(),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 32),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            tooltip == null ? body : Tooltip(message: tooltip!, child: body),
            if (onClear != null)
              Tooltip(
                message: clearTooltip ?? l10n.commonReset,
                child: InkWell(
                  onTap: onClear,
                  child: Padding(
                    padding: const EdgeInsetsDirectional.only(
                      start: 6,
                      end: 10,
                      top: 7,
                      bottom: 7,
                    ),
                    child: FaIcon(
                      FontAwesomeIcons.xmark,
                      size: 11,
                      color: foreground,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// 底排的“模型 · 思考”胶囊按钮：带服务商首字母微章、文字省略与向下箭头。
class AiComposerModelButton extends StatelessWidget {
  const AiComposerModelButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.providerName,
    this.custom = false,
    this.tooltip,
  });

  final String label;
  final VoidCallback? onPressed;
  final String? providerName;
  final bool custom;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final base = custom ? colors.onSecondaryContainer : colors.onSurfaceVariant;
    final foreground = onPressed == null ? base.withValues(alpha: 0.5) : base;
    final button = Material(
      color: custom ? colors.secondaryContainer : Colors.transparent,
      shape: const StadiumBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onPressed,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (providerName != null && providerName!.trim().isNotEmpty)
                AiProviderMonogram(name: providerName!, size: 20)
              else
                FaIcon(FontAwesomeIcons.microchip, size: 12, color: foreground),
              const SizedBox(width: 7),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: foreground,
                  ),
                ),
              ),
              const SizedBox(width: 5),
              FaIcon(FontAwesomeIcons.angleDown, size: 10, color: foreground),
            ],
          ),
        ),
      ),
    );
    return tooltip == null ? button : Tooltip(message: tooltip!, child: button);
  }
}
