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
import '../../widgets/width_layout_builder.dart';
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

part 'chat/ai_answer_chrome.dart';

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
    this.onRemember,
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
  final VoidCallback? onRemember;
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
        onRemember: onRemember,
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
    } else if (widget.parsed.memoryRefByRef[ref] case final mem?) {
      widget.actions.onOpenSubject(
        AiToolSubject(
          kind: mem.entityId != null && mem.memoryId == mem.entityId
              ? AiSubjectKind.memoryEntity
              : AiSubjectKind.memory,
          id: mem.memoryId,
          title: mem.content,
        ),
      );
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
    this.onRemember,
  });

  final String imageGroupId;
  final String text;
  final List<String> images;
  final int removedImages;
  final VoidCallback? onEdit;
  final VoidCallback? onRemember;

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
      child: WidthLayoutBuilder(
        builder: (context, maxWidth) {
          final maxBubble = (maxWidth * 0.78).clamp(200.0, 520.0);
          return Row(
            mainAxisAlignment: MainAxisAlignment.end,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              if (onRemember != null)
                IconButton(
                  tooltip: l10n.aiChatRememberMessage,
                  visualDensity: VisualDensity.compact,
                  onPressed: onRemember,
                  icon: FaIcon(
                    FontAwesomeIcons.brain,
                    size: 12,
                    color: colors.onSurfaceVariant,
                  ),
                ),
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
