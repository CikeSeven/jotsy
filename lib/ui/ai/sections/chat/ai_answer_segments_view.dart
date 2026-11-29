// 把 `buildAiAnswerSegments` 的分段画出来：过程折叠块、前往卡片、改动回执卡、
// 确认卡片与正文，段间距 12。落库的回答与正在进行的一轮共用。
//
// - 非流式历史消息接收 [preParsedBlocks]，跳过 Markdown 解析器直接复用缓存块；
// - 流式阶段开启 [showStreamingCaret] 与 [autoExpandLiveFold]：过程卡实时展开、
//   正文开流后自动收起为摘要胶囊，正文末尾附带闪烁/慢呼吸圆角条光标；
// - 新出现的动作卡片以平滑展开入场（设计稿 09 #6），历史消息直接静态呈现。

import 'package:flutter/material.dart';

import '../../../../app/theme/expressive_motion.dart';
import '../../../settings/models/release_notes_document.dart';
import '../../../widgets/expressive_entrance.dart';
import '../../../widgets/text_selection_menu/app_text_context_menu.dart';
import '../../controllers/ai_thinking_clock.dart';
import '../../viewmodels/ai_answer_segments.dart';
import '../../widgets/ai_stream_reveal.dart';
import 'ai_action_cards.dart';
import 'ai_answer_actions.dart';
import 'ai_process_fold.dart';

class AiAnswerSegmentsView extends StatefulWidget {
  const AiAnswerSegmentsView({
    super.key,
    required this.keyPrefix,
    required this.segments,
    required this.actions,
    this.live = false,
    this.clock,
    this.status,
    this.handoff,
    this.preParsedBlocks,
    this.activeCitationRef,
    this.showStreamingCaret = false,
    this.autoExpandLiveFold = false,
  });

  /// 折叠块与卡片的 key 前缀（这条回答的 id）：列表复用时展开状态不串。
  final String keyPrefix;
  final List<AiAnswerSegment> segments;
  final AiAnswerActions actions;
  final bool live;
  final AiThinkingClock? clock;
  final String? status;

  /// 最后一段正文“放到了哪里”的交接（见 [AiRevealHandoff]）；只给进行中的
  /// 一轮与最后一条回答。
  final AiRevealHandoff? handoff;

  /// 历史消息每段预解析好的 Markdown 块列表（与 [segments] 等长）。
  final List<List<ReleaseNoteBlock>?>? preParsedBlocks;

  /// 当前正在内联预览的引用编号（如 `D1`）。
  final String? activeCitationRef;

  /// 流式最后一段正文是否显示末尾圆角条光标。
  final bool showStreamingCaret;

  /// 进行中时过程块是否自动展开并在正文流出后自动收起。
  final bool autoExpandLiveFold;

  @override
  State<AiAnswerSegmentsView> createState() => _AiAnswerSegmentsViewState();
}

class _AiAnswerSegmentsViewState extends State<AiAnswerSegmentsView> {
  /// 组件建立时已经有的段数：它们不播入场动画。
  late final int _initialCount = widget.live ? widget.segments.length : 0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final segments = widget.segments;
    final live = widget.live;
    final actions = widget.actions;
    final keyPrefix = widget.keyPrefix;
    final blocksList = widget.preParsedBlocks;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        for (final (index, segment) in segments.indexed)
          _entrance(
            index,
            Padding(
              padding: EdgeInsets.only(top: index == 0 ? 0 : 12),
              child: switch (segment) {
                AiProcessSegment() => AiProcessFold(
                  key: ValueKey<String>('$keyPrefix-fold-$index'),
                  segment: segment,
                  actions: actions,
                  live: live && index == segments.length - 1,
                  autoExpandLive: widget.autoExpandLiveFold,
                  clock: widget.clock,
                  status: widget.status,
                  storageId: live ? null : '$keyPrefix:fold:$index',
                ),
                AiNavigationSegment(:final call) => AiDestinationCard(
                  key: ValueKey<String>('$keyPrefix-${call.id}'),
                  call: call,
                  actions: actions,
                ),
                AiChangeSegment(:final calls) => AiChangeGroupCard(
                  key: ValueKey<String>('$keyPrefix-change-${calls.first.id}'),
                  calls: calls,
                  live: live,
                  actions: actions,
                  storagePrefix: live ? null : keyPrefix,
                ),
                AiConfirmSegment(:final call) => AiConfirmCard(
                  key: ValueKey<String>('$keyPrefix-${call.id}'),
                  call: call,
                  actions: actions,
                ),
                AiTextSegment(:final text) => AppSelectionArea(
                  child: AiRevealedMarkdown(
                    text: text,
                    live: live && index == segments.length - 1,
                    handoff: index == segments.length - 1
                        ? widget.handoff
                        : null,
                    preParsedBlocks:
                        blocksList != null && index < blocksList.length
                        ? blocksList[index]
                        : null,
                    onCitation: actions.onCitation,
                    activeCitationRef: widget.activeCitationRef,
                    showCaret:
                        widget.showStreamingCaret &&
                        live &&
                        index == segments.length - 1,
                    bodyStyle: theme.textTheme.bodyLarge?.copyWith(
                      fontSize: 15.5,
                      height: 1.72,
                    ),
                  ),
                ),
              },
            ),
          ),
      ],
    );
  }

  /// 进行中新出现的段套一层入场动画（设计稿 09 #6）；历史消息不播。
  Widget _entrance(int index, Widget child) {
    if (!widget.live || index < _initialCount) return child;
    return ExpressiveEntrance(duration: ExpressiveMotion.medium, child: child);
  }
}
