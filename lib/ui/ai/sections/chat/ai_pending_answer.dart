// 正在进行的这一轮（位于反向视口底部独立 sliver，与历史消息完全隔离）：
//
// - 头部：[AiAnswerHeader] 根据实时状态显示“正在思考 / 正在阅读日记 / 正在回答 /
//   等你确认”，正文尚未出现且未在等待确认时围绕 28dp 头像展示双层错峰呼吸环
//   （设计稿 09 #3）；
// - 分段：[AiAnswerSegmentsView] 开启实时过程卡自动展开与末尾流式圆角条光标。
// - 整块包在 `RepaintBoundary` 内，流式文字每帧重绘绝不污染上方历史消息层。

import 'package:flutter/material.dart';

import '../../../../l10n/app_localizations.dart';
import '../../controllers/ai_chat_controller.dart';
import '../../models/ai_built_ins.dart';
import '../../viewmodels/ai_answer_segments.dart';
import '../../viewmodels/ai_task_prompts.dart';
import '../../widgets/ai_stream_reveal.dart';
import '../ai_chat_message_view.dart';
import 'ai_answer_actions.dart';
import 'ai_answer_segments_view.dart';

/// 为这一轮生成用户可做的事（引用、确认卡）。
typedef AiPendingActionsBuilder =
    AiAnswerActions Function({
      required List<AiCitation> citations,
      void Function(String callId, bool approved)? onDecide,
    });

class AiPendingAnswer extends StatelessWidget {
  const AiPendingAnswer({
    super.key,
    required this.controller,
    required this.persona,
    required this.showReasoning,
    required this.actionsFor,
    this.handoff,
  });

  final AiChatController controller;
  final AiPersonaInfo persona;
  final bool showReasoning;
  final AiPendingActionsBuilder actionsFor;

  /// 正文“放到了哪里”：这一轮落库后由那条回答接着放完。
  final AiRevealHandoff? handoff;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final turn = controller.agentTurn;
    final List<AiAnswerSegment> segments;
    final AiAnswerActions actions;
    final String? status;
    final bool hasBodyText;
    final bool waitingConfirm;
    final bool hasToolActivity;

    if (controller.phase == AiChatPhase.working && turn != null) {
      segments = buildAiAnswerSegments(
        steps: turn.steps,
        reasoning: turn.reasoning,
        text: turn.text,
        showReasoning: showReasoning,
        thinkingMs: turn.thinking.elapsedMs,
        preparingTool: turn.preparingTool,
        live: true,
      );
      actions = actionsFor(
        citations: turn.toolContext.citations.all,
        onDecide: (callId, approved) => turn.decide(callId, approved: approved),
      );
      status = null;
      hasBodyText = turn.text.trim().isNotEmpty;
      waitingConfirm = segments.any((s) => s is AiConfirmSegment);
      hasToolActivity =
          turn.preparingTool != null ||
          turn.steps.any((step) => step.calls.isNotEmpty);
    } else {
      final run = controller.run;
      segments = buildAiAnswerSegments(
        steps: const [],
        reasoning: run.reasoning,
        text: run.text,
        showReasoning: showReasoning,
        thinkingMs: run.thinking.elapsedMs,
        live: true,
      );
      actions = actionsFor(citations: controller.pendingCitations);
      status = switch (controller.phase) {
        AiChatPhase.planning => l10n.aiChatPlanning,
        AiChatPhase.searching => l10n.aiChatSearching,
        _ => null,
      };
      hasBodyText = run.text.trim().isNotEmpty;
      waitingConfirm = false;
      hasToolActivity =
          controller.phase == AiChatPhase.planning ||
          controller.phase == AiChatPhase.searching;
    }

    final String headerStatus;
    if (waitingConfirm) {
      headerStatus = l10n.aiChatStatusWaitingConfirm;
    } else if (hasBodyText) {
      headerStatus = l10n.aiChatStatusResponding;
    } else if (hasToolActivity) {
      headerStatus = l10n.aiChatStatusReading;
    } else {
      headerStatus = l10n.aiChatStatusThinking;
    }

    return RepaintBoundary(
      child: Padding(
        padding: const EdgeInsets.only(top: 10, bottom: 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            AiAnswerHeader(
              persona: persona,
              statusText: headerStatus,
              statusIsAlert: waitingConfirm,
              breathing: !hasBodyText && !waitingConfirm,
            ),
            const SizedBox(height: 10),
            AiAnswerSegmentsView(
              keyPrefix: 'pending',
              segments: segments,
              actions: actions,
              live: true,
              clock: turn?.thinking ?? controller.run.thinking,
              status: status,
              handoff: handoff,
              showStreamingCaret: true,
              autoExpandLiveFold: true,
            ),
          ],
        ),
      ),
    );
  }
}
