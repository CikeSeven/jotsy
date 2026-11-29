// 对话里的一条历史消息（重设计版，见设计稿 02 / 03 / 07 / 08 / 09#1 / 09#3）：
//
// - 优先消费来自 [AiParsedMessageCache] 的预解析结果 [parsed]，避免滚动重入视口时
//   重复执行 JSON 解码、引用解析、Markdown 解析与磁盘文件存在检查；
// - 用户气泡：靠右 `primaryContainer`（圆角 22/22/22/8，最宽 min(78%, 520)），
//   刚发出时以 [ExpressiveMotion.aiSendRise]（220ms `spatial`）上浮落位；
// - AI 回答：
//   - 头部：28dp `primaryContainer` 人设头像（实时等待时双层错峰呼吸环）+ 人设名 +
//     时间 `HH:mm`（已停止时显示“已停止”胶囊）；
//   - 分段：[AiAnswerSegmentsView]（过程折叠块 / 回执卡 / 前往卡 / 正文）；
//   - 内联引用预览卡：点击正文 `[1]`/`[2]` 或底部引用卡原位展开 [AiCitationPreviewCard]；
//   - 步数用完卡（[AiStepsExhaustedCard]）与错误卡（[AiChatErrorCard] + 换模型一键重试）；
//   - 横向引用日记条（[AiCitationCardsStrip]，“参考了 N 篇日记” + 全部）；
//   - 动作行：复制、重新生成、另存为日记图标按钮、更多菜单（另存为日记 / 删除）+
//     右侧模型 / 思考 / token 灰字；
//   - 末尾上下文追问胶囊（本地规则生成，不触发隐藏 AI 请求）。

import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:intl/intl.dart';

import '../../../app/theme/expressive_motion.dart';
import '../../../core/database/app_database.dart';
import '../../../core/services/ai/ai_provider_config.dart';
import '../../../l10n/app_localizations.dart';
import '../../app_surface/widgets/app_glass_field.dart';
import '../../diaries/widgets/diary_comments/diary_comment_images.dart';
import '../../widgets/desktop_horizontal_scroll.dart';
import '../../widgets/expressive_entrance.dart';
import '../../widgets/expressive_menu/expressive_menu.dart';
import '../../widgets/text_selection_menu/app_text_context_menu.dart';
import '../models/ai_built_ins.dart';
import '../models/ai_tool_subject.dart';
import '../viewmodels/ai_answer_segments.dart';
import '../viewmodels/ai_labels.dart';
import '../viewmodels/ai_parsed_message.dart';
import '../viewmodels/ai_task_prompts.dart';
import '../widgets/ai_stream_reveal.dart';
import 'chat/ai_answer_actions.dart';
import 'chat/ai_answer_segments_view.dart';
import 'chat/ai_chat_error_card.dart';
import 'chat/ai_citation_cards_strip.dart';
import 'chat/ai_citation_preview_card.dart';

class AiChatMessageView extends StatelessWidget {
  const AiChatMessageView({
    super.key,
    required this.message,
    required this.persona,
    required this.showReasoning,
    required this.showTokens,
    required this.actions,
    required this.onCopy,
    required this.onSaveAsDiary,
    this.parsed,
    this.onEdit,
    this.onRegenerate,
    this.onDelete,
    this.onContinue,
    this.alternateModel,
    this.onRetryWithModel,
    this.onFollowUp,
    this.isLastAssistant = false,
    this.handoff,
    this.animateIn = false,
  });

  /// 来自 [AiParsedMessageCache] 的预解析数据；直接实例化时可省略（回退即时解析）。
  final AiParsedMessage? parsed;

  /// 刚落库的最后一条回答：接着进行中那一项把正文放完（见 [AiRevealHandoff]）。
  final AiRevealHandoff? handoff;

  /// 刚发出的问题：气泡上浮入场（设计稿 09 #1）。
  final bool animateIn;

  final AiMessageRow message;
  final AiPersonaInfo persona;
  final bool showReasoning;
  final bool showTokens;
  final AiAnswerActions actions;
  final ValueChanged<String> onCopy;
  final ValueChanged<String> onSaveAsDiary;
  final VoidCallback? onEdit;
  final VoidCallback? onRegenerate;
  final VoidCallback? onDelete;
  final VoidCallback? onContinue;
  final AiResolvedModel? alternateModel;
  final ValueChanged<AiResolvedModel>? onRetryWithModel;
  final ValueChanged<String>? onFollowUp;
  final bool isLastAssistant;

  @override
  Widget build(BuildContext context) {
    final resolved =
        parsed ??
        AiParsedMessageCache(
          maxEntries: 1,
        ).resolve(message, showReasoning: showReasoning);

    if (message.role == AiMessageRole.user) {
      final bubble = AiQuestionBubble(
        text: message.content,
        imageGroupId: message.messageId,
        images: resolved.liveImages,
        removedImages: resolved.removedImages,
        onEdit: onEdit,
      );
      if (!animateIn) return bubble;
      return ExpressiveEntrance(
        duration: ExpressiveMotion.aiSendRise,
        offset: const Offset(0, 0.25),
        child: bubble,
      );
    }

    return _AiAssistantMessageView(
      parsed: resolved,
      persona: persona,
      showTokens: showTokens,
      actions: actions,
      onCopy: onCopy,
      onSaveAsDiary: onSaveAsDiary,
      onRegenerate: onRegenerate,
      onDelete: onDelete,
      onContinue: onContinue,
      alternateModel: alternateModel,
      onRetryWithModel: onRetryWithModel,
      onFollowUp: onFollowUp,
      isLastAssistant: isLastAssistant,
      handoff: handoff,
    );
  }
}

class _AiAssistantMessageView extends StatefulWidget {
  const _AiAssistantMessageView({
    required this.parsed,
    required this.persona,
    required this.showTokens,
    required this.actions,
    required this.onCopy,
    required this.onSaveAsDiary,
    required this.isLastAssistant,
    this.onRegenerate,
    this.onDelete,
    this.onContinue,
    this.alternateModel,
    this.onRetryWithModel,
    this.onFollowUp,
    this.handoff,
  });

  final AiParsedMessage parsed;
  final AiPersonaInfo persona;
  final bool showTokens;
  final AiAnswerActions actions;
  final ValueChanged<String> onCopy;
  final ValueChanged<String> onSaveAsDiary;
  final VoidCallback? onRegenerate;
  final VoidCallback? onDelete;
  final VoidCallback? onContinue;
  final AiResolvedModel? alternateModel;
  final ValueChanged<AiResolvedModel>? onRetryWithModel;
  final ValueChanged<String>? onFollowUp;
  final bool isLastAssistant;
  final AiRevealHandoff? handoff;

  @override
  State<_AiAssistantMessageView> createState() =>
      _AiAssistantMessageViewState();
}

class _AiAssistantMessageViewState extends State<_AiAssistantMessageView> {
  String? _activeCitationRef;

  @override
  void didUpdateWidget(_AiAssistantMessageView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.parsed.row.messageId != widget.parsed.row.messageId) {
      _activeCitationRef = null;
    }
  }

  void _handleCitationTap(String ref) {
    if (widget.parsed.citationByRef.containsKey(ref)) {
      setState(() {
        _activeCitationRef = _activeCitationRef == ref ? null : ref;
      });
    } else {
      widget.actions.onCitation(ref);
    }
  }

  void _openCitation(AiCitation citation) {
    widget.actions.onOpenSubject(
      AiToolSubject(
        kind: AiSubjectKind.diary,
        id: citation.diaryId,
        title: citation.title,
        date: citation.date,
      ),
    );
  }

  List<String> _followUps(AppLocalizations l10n) {
    final parsed = widget.parsed;
    if (!widget.isLastAssistant ||
        widget.onFollowUp == null ||
        parsed.error != null ||
        parsed.row.status != AiMessageStatus.done ||
        !parsed.hasText) {
      return const <String>[];
    }
    final hasChanges = parsed.segments.any((s) => s is AiChangeSegment);
    final hasCitations = parsed.citations.isNotEmpty;
    return <String>[
      l10n.aiChatFollowUpMoreDetail,
      if (hasCitations) l10n.aiChatFollowUpCompareEarlier,
      if (!hasChanges) l10n.aiChatFollowUpMakeTodos,
      l10n.aiChatFollowUpSummarize,
    ].take(3).toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final parsed = widget.parsed;
    final message = parsed.row;
    final meta = parsed.meta;
    final stopped = message.status == AiMessageStatus.stopped;
    final timeText = DateFormat.Hm(l10n.localeName).format(message.createdAt);
    final activeCitation = _activeCitationRef == null
        ? null
        : parsed.citationByRef[_activeCitationRef!];

    final effectiveActions = AiAnswerActions(
      onCitation: _handleCitationTap,
      onOpenPage: widget.actions.onOpenPage,
      onOpenSubject: widget.actions.onOpenSubject,
      onUndo: widget.actions.onUndo,
      onDecide: widget.actions.onDecide,
    );

    final followUps = _followUps(l10n);

    return Padding(
      padding: const EdgeInsets.only(top: 10, bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          AiAnswerHeader(
            persona: widget.persona,
            timestamp: stopped ? null : timeText,
            stoppedPill: stopped ? l10n.aiChatStoppedLabel : null,
          ),
          const SizedBox(height: 10),
          if (parsed.segments.isNotEmpty)
            AiAnswerSegmentsView(
              keyPrefix: message.messageId,
              segments: parsed.segments,
              preParsedBlocks: parsed.markdownBlocksBySegment,
              actions: effectiveActions,
              activeCitationRef: _activeCitationRef,
              handoff: widget.handoff,
            ),
          AnimatedSize(
            duration: ExpressiveMotion.durationNonZero(
              context,
              ExpressiveMotion.medium,
            ),
            curve: ExpressiveMotion.spatial,
            alignment: Alignment.topCenter,
            child: activeCitation == null
                ? const SizedBox(width: double.infinity)
                : Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: AiCitationPreviewCard(
                      key: ValueKey<String>(
                        '${message.messageId}:${activeCitation.ref}',
                      ),
                      citation: activeCitation,
                      onOpenDiary: () => _openCitation(activeCitation),
                      onClose: () => setState(() => _activeCitationRef = null),
                    ),
                  ),
          ),
          _AnswerFooter(
            parsed: parsed,
            meta: meta,
            showTokens: widget.showTokens,
            actions: effectiveActions,
            activeCitationRef: _activeCitationRef,
            onSelectCitation: (citation) => _handleCitationTap(citation.ref),
            onCopy: widget.onCopy,
            onSaveAsDiary: widget.onSaveAsDiary,
            onRegenerate: widget.onRegenerate,
            onDelete: widget.onDelete,
            onContinue: widget.onContinue,
            alternateModel: widget.alternateModel,
            onRetryWithModel: widget.onRetryWithModel,
          ),
          if (followUps.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: DesktopHorizontalScroll(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: <Widget>[
                      for (final (i, label) in followUps.indexed) ...<Widget>[
                        if (i > 0) const SizedBox(width: 8),
                        _FollowUpPill(
                          label: label,
                          onTap: () => widget.onFollowUp!(label),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// 问题气泡（设计稿 02 / 03 / 07）：靠右 `primaryContainer`，圆角 22/22/22/8。
class AiQuestionBubble extends StatelessWidget {
  const AiQuestionBubble({
    super.key,
    required this.text,
    this.imageGroupId = '',
    this.images = const <String>[],
    this.removedImages = 0,
    this.onEdit,
  });

  final String imageGroupId;
  final String text;
  final List<String> images;
  final int removedImages;
  final VoidCallback? onEdit;

  static const double imagesMaxWidth = 280;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    const radius = BorderRadius.only(
      topLeft: Radius.circular(22),
      topRight: Radius.circular(22),
      bottomLeft: Radius.circular(22),
      bottomRight: Radius.circular(8),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final maxBubble = (constraints.maxWidth * 0.78).clamp(200.0, 520.0);
          return Row(
            mainAxisAlignment: MainAxisAlignment.end,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              if (onEdit != null)
                IconButton(
                  tooltip: l10n.aiChatEditResend,
                  visualDensity: VisualDensity.compact,
                  onPressed: onEdit,
                  icon: FaIcon(
                    FontAwesomeIcons.pen,
                    size: 12,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              Flexible(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: <Widget>[
                    if (images.isNotEmpty)
                      ConstrainedBox(
                        constraints: const BoxConstraints(
                          maxWidth: imagesMaxWidth,
                        ),
                        child: DiaryCommentImages(
                          commentId: 'ai-$imageGroupId',
                          images: images,
                        ),
                      ),
                    if (images.isNotEmpty && text.trim().isNotEmpty)
                      const SizedBox(height: 6),
                    if (text.trim().isNotEmpty)
                      ConstrainedBox(
                        constraints: BoxConstraints(maxWidth: maxBubble),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: colors.primaryContainer,
                            borderRadius: radius,
                          ),
                          child: AppSelectionArea(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 11,
                              ),
                              child: Text(
                                text,
                                style: theme.textTheme.bodyLarge?.copyWith(
                                  fontSize: 15.5,
                                  color: colors.onPrimaryContainer,
                                  height: 1.55,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    if (removedImages > 0)
                      Padding(
                        padding: const EdgeInsets.only(top: 4, right: 4),
                        child: Text(
                          l10n.aiChatImagesRemoved(removedImages),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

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
                if (hasText)
                  _ActionIcon(
                    icon: FontAwesomeIcons.filePen,
                    tooltip: l10n.aiRecapSaveAsDiary,
                    onPressed: () => onSaveAsDiary(message.content),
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
