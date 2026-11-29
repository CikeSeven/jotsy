// 对话页消息流与欢迎区（极致超长列表性能核心）：
//
// 输入：[controller]、[scroll]、[side]、[docked] 与各项操作回调。
// 输出：空白态渲染 [AiChatWelcome]；会话态渲染基于 [AiChatScrollView]（反向顶对齐
//       视口）的分页懒加载消息流 + 独立隔离的进行中回答 sliver + 回到底部浮钮。
// 副作用：按需扩大 SQLite 尾部分页窗口（60 起步、每次 +80），并维护有界 LRU
//         [AiParsedMessageCache] 缓存消息解析结果与预解析 Markdown 块。
//
// 性能优化清单：
// 1. SQLite 尾部分页（`aiMessagesWindowProvider`）：走 `(conversation_id, created_at)`
//    索引倒扫，数千条超长对话打开只读最近 60 条；扩大窗口期间沿用上次窗口数据，
//    列表绝不卸载闪烁。
// 2. 反向顶对齐视口（[AiChatScrollView]）：`pixels = 0` 即最新消息，打开 5,000 条
//    消息是 O(1) 只排版底屏，流式期间零二次排版，向上加载更早消息零跳动，键盘升降
//    自然锚定底边；短对话仍从顶部自然排起。
// 3. O(1) `findChildIndexCallback`：预建 `Map<String, int>`，替代 O(N) `indexWhere`。
// 4. `addAutomaticKeepAlives: false` + `addRepaintBoundaries: true` + `scrollCacheExtent: 640`：
//    展开态存于 `PageStorage`，离屏节点彻底回收，内存恒为 O(viewport)。
// 5. [AiParsedMessageCache]：缓存 JSON/引用/步骤/图片存在性/Markdown AST，重入视口零解析。
// 6. 重建隔离：进行中回答在独立 `SliverToBoxAdapter` 内经 `ListenableBuilder` 局部刷新；
//    工具落库期间过滤后的历史列表逐项比对，历史无变化时直接复用旧引用。

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/services/ai/ai_provider_config.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../widgets/expressive_loading_indicator.dart';
import '../../controllers/ai_agent_undo_flow.dart';
import '../../controllers/ai_chat_controller.dart';
import '../../controllers/ai_chat_flows.dart';
import '../../controllers/ai_save_as_diary_flow.dart';
import '../../models/ai_built_ins.dart';
import '../../models/ai_preference_parts.dart';
import '../../models/ai_recap_range.dart';
import '../../providers/ai_chat_view_memory_provider.dart';
import '../../providers/ai_providers.dart';
import '../../providers/ai_records_providers.dart';
import '../../viewmodels/ai_parsed_message.dart';
import '../../viewmodels/ai_task_prompts.dart';
import '../../widgets/ai_chat_scroll_controller.dart';
import '../../widgets/ai_chat_viewport.dart';
import '../../widgets/ai_stream_reveal.dart';
import '../ai_chat_message_view.dart';
import 'ai_answer_actions.dart';
import 'ai_chat_welcome.dart';
import 'ai_pending_answer.dart';
import 'ai_scroll_to_bottom_button.dart';

class AiChatMessageList extends ConsumerStatefulWidget {
  const AiChatMessageList({
    super.key,
    required this.controller,
    required this.scroll,
    required this.reveal,
    required this.side,
    required this.docked,
    required this.onAsk,
    required this.onOpenConversation,
    required this.onShowAllChats,
    required this.onRecap,
    required this.onEditLast,
    required this.onRetryWithModel,
    required this.actionsFor,
    this.parseCache,
  });

  final AiChatController controller;
  final AiChatScrollController scroll;
  final AiRevealHandoff reveal;
  final double side;
  final bool docked;
  final ValueChanged<String> onAsk;
  final ValueChanged<String> onOpenConversation;
  final VoidCallback? onShowAllChats;
  final ValueChanged<AiRecapPreset?> onRecap;
  final ValueChanged<String> onEditLast;
  final ValueChanged<AiResolvedModel> onRetryWithModel;
  final AiAnswerActions Function({
    required List<AiCitation> citations,
    void Function(String callId, bool approved)? onDecide,
    void Function(Set<String>? callIds)? onUndo,
  })
  actionsFor;

  /// 可选外部注入（便于性能测试直接观测命中率与解析次数）。
  final AiParsedMessageCache? parseCache;

  /// 初始窗口与每次向上分页增量。
  static const int initialWindowSize = 60;
  static const int pageStepSize = 80;

  @override
  ConsumerState<AiChatMessageList> createState() => _AiChatMessageListState();
}

class _AiChatMessageListState extends ConsumerState<AiChatMessageList> {
  static const String _windowLimitStorageId = 'ai-chat-window-limit';
  static const double _loadMoreThreshold = 420;

  late final AiParsedMessageCache _cache =
      widget.parseCache ?? AiParsedMessageCache();

  String? _activeConversationId;
  int _windowLimit = AiChatMessageList.initialWindowSize;
  bool _loadingOlder = false;
  AiMessageWindow? _lastWindow;

  /// 历史列表去重引用：智能体运行期间仅 pending 行写库时避免触发无意义差异。
  List<AiMessageRow> _stableMessages = const <AiMessageRow>[];
  Map<String, int> _indexById = const <String, int>{};

  /// 打开这段对话时已经在的消息 id（不播发送上浮动画）。
  Set<String>? _presentAtOpen;

  /// 当前流式轮次序号，用于向反向视口传递稳定的锚点冻结 token。
  int _liveTurnSeq = 0;
  bool _wasBusy = false;

  @override
  void initState() {
    super.initState();
    _syncConversationState(widget.controller.conversationId, initial: true);
    _wasBusy = widget.controller.busy;
  }

  @override
  void didUpdateWidget(AiChatMessageList oldWidget) {
    super.didUpdateWidget(oldWidget);
    final currentId = widget.controller.conversationId;
    if (currentId != _activeConversationId) {
      _syncConversationState(currentId);
    }
    final nowBusy = widget.controller.busy;
    if (nowBusy && !_wasBusy) {
      _liveTurnSeq++;
    }
    _wasBusy = nowBusy;
  }

  void _syncConversationState(String? id, {bool initial = false}) {
    final switchedFromExisting =
        _activeConversationId != null && _activeConversationId != id;
    _activeConversationId = id;
    _loadingOlder = false;
    if (id == null) {
      _windowLimit = AiChatMessageList.initialWindowSize;
      _lastWindow = null;
      _stableMessages = const <AiMessageRow>[];
      _indexById = const <String, int>{};
      _presentAtOpen = <String>{};
      _cache.clear();
      return;
    }
    if (switchedFromExisting || initial) {
      _lastWindow = null;
      _stableMessages = const <AiMessageRow>[];
      _indexById = const <String, int>{};
      _presentAtOpen = switchedFromExisting || widget.controller.busy
          ? (switchedFromExisting ? null : <String>{})
          : null;
      _cache.clear();
      final bucket = ref.read(aiChatViewMemoryProvider).bucketFor(id);
      final savedLimit = widget.scroll.restoreSaved
          ? bucket.readState(context, identifier: _windowLimitStorageId)
          : null;
      _windowLimit =
          savedLimit is int && savedLimit > AiChatMessageList.initialWindowSize
          ? savedLimit
          : AiChatMessageList.initialWindowSize;
    }
  }

  void _maybeLoadOlder(ScrollMetrics metrics, bool hasMore) {
    if (!hasMore || _loadingOlder) return;
    if (!metrics.hasContentDimensions || metrics.maxScrollExtent <= 0) return;
    if (metrics.maxScrollExtent - metrics.pixels > _loadMoreThreshold) return;
    final id = _activeConversationId;
    if (id == null) return;
    setState(() {
      _loadingOlder = true;
      _windowLimit += AiChatMessageList.pageStepSize;
    });
    final bucket = ref.read(aiChatViewMemoryProvider).bucketFor(id);
    bucket.writeState(context, _windowLimit, identifier: _windowLimitStorageId);
  }

  List<AiMessageRow> _stabilizeFiltered(List<AiMessageRow> next) {
    if (_sameMessageList(_stableMessages, next)) return _stableMessages;
    _stableMessages = next;
    _indexById = <String, int>{
      for (var i = 0; i < next.length; i++) next[i].messageId: i,
    };
    return _stableMessages;
  }

  static bool _sameMessageList(List<AiMessageRow> a, List<AiMessageRow> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  AiResolvedModel? _alternateModel(
    AiLocalConfig config,
    AiResolvedModel? current,
  ) {
    for (final candidate in config.usableModels) {
      if (current == null || candidate.ref != current.ref) return candidate;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final id = controller.conversationId;
    if (id != _activeConversationId) {
      _syncConversationState(id);
    }
    final busy = controller.busy;
    if (busy && !_wasBusy) {
      _liveTurnSeq++;
    }
    _wasBusy = busy;

    final l10n = context.l10n;
    final prefs = ref.watch(aiPreferencesProvider);
    final persona = aiPersonaById(
      l10n,
      prefs,
      controller.personaId,
      use: AiPersonaUse.chat,
    );

    // 空白新对话显示欢迎页（不挂载反向消息滚动控制器）。
    if (id == null && !busy) {
      return SingleChildScrollView(
        key: const ValueKey<String>('chat-welcome'),
        padding: EdgeInsets.fromLTRB(widget.side, 8, widget.side, 24),
        child: AiChatWelcome(
          persona: persona,
          agent: prefs.agent.enabled,
          recapOn: ref.watch(aiModuleAvailableProvider(AiModule.recap)),
          onAsk: widget.onAsk,
          onOpenConversation: widget.onOpenConversation,
          onShowAll: widget.onShowAllChats,
          onRecap: widget.onRecap,
        ),
      );
    }

    final asyncWindow = id == null
        ? null
        : ref.watch(
            aiMessagesWindowProvider((conversationId: id, limit: _windowLimit)),
          );
    final liveWindow = asyncWindow?.value;
    if (liveWindow != null) {
      _lastWindow = liveWindow;
      _loadingOlder = false;
    }
    final window = liveWindow ?? _lastWindow;

    // 打开已有对话且首屏窗口还没读出来时先留白，防止闪出空状态或破坏滚动恢复。
    if (id != null && window == null && !busy) {
      return const SizedBox.shrink();
    }

    final rows = window?.messages ?? const <AiMessageRow>[];
    final hasMore = window?.hasMore ?? false;

    // 智能体这一轮的消息行边做边落库，进行中由独立 pending sliver 承载。
    final pendingRow = controller.agentTurn?.messageId;
    final filtered = pendingRow == null
        ? rows
        : <AiMessageRow>[
            for (final row in rows)
              if (row.messageId != pendingRow) row,
          ];
    final messages = _stabilizeFiltered(filtered);

    if (window != null) {
      _presentAtOpen ??= <String>{for (final row in rows) row.messageId};
    }
    final presentAtOpen = _presentAtOpen;

    // messages 为时间新 → 旧排列，因此索引越小越新。
    final lastUser = messages.indexWhere((m) => m.role == AiMessageRole.user);
    final lastAssistant = messages.indexWhere(
      (m) => m.role == AiMessageRole.assistant,
    );
    final config = ref.watch(aiLocalConfigProvider);
    final currentModel =
        config.resolveRef(controller.options.model) ??
        config.resolveTask(AiTaskKind.chat);
    final alternateModel = _alternateModel(config, currentModel);

    final freezeToken = busy
        ? (controller.agentTurn?.messageId ?? 'live-$_liveTurnSeq')
        : null;

    final pendingSliver = SliverPadding(
      padding: EdgeInsets.symmetric(horizontal: widget.side),
      sliver: SliverToBoxAdapter(
        child: busy
            ? ListenableBuilder(
                key: const ValueKey<String>('ai-pending'),
                listenable: Listenable.merge(<Listenable?>[
                  controller.run,
                  controller.agentTurn,
                ]),
                builder: (context, _) => AiPendingAnswer(
                  controller: controller,
                  persona: persona,
                  showReasoning: prefs.showReasoning,
                  actionsFor: widget.actionsFor,
                  handoff: widget.reveal,
                ),
              )
            : const SizedBox.shrink(),
      ),
    );

    final historySliver = SliverPadding(
      padding: EdgeInsets.symmetric(horizontal: widget.side),
      sliver: SliverList(
        delegate: SliverChildBuilderDelegate(
          (context, index) {
            final message = messages[index];
            final parsed = _cache.resolve(
              message,
              showReasoning: prefs.showReasoning,
            );
            final isLatestAssistant = !busy && index == lastAssistant;
            final canRegen =
                isLatestAssistant && (lastUser < 0 || lastAssistant < lastUser);
            return AiChatMessageView(
              key: ValueKey<String>(message.messageId),
              message: message,
              parsed: parsed,
              persona: persona,
              showReasoning: prefs.showReasoning,
              showTokens: prefs.showTokens,
              actions: widget.actionsFor(
                citations: parsed.citations,
                onUndo: busy
                    ? null
                    : (ids) => unawaited(
                        undoAiAgentCalls(context, ref, message, callIds: ids),
                      ),
              ),
              onCopy: (text) => unawaited(copyAiText(context, text)),
              onSaveAsDiary: (text) => unawaited(
                saveAiTextAsDiary(
                  context,
                  ref,
                  title: id == null
                      ? ''
                      : (ref.read(aiConversationProvider(id)).value?.title ??
                            ''),
                  markdown: text,
                ),
              ),
              onEdit: !busy && index == lastUser
                  ? () => widget.onEditLast(message.content)
                  : null,
              onRegenerate: canRegen
                  ? () => unawaited(controller.regenerate(context, ref))
                  : null,
              onDelete: busy
                  ? null
                  : () => unawaited(deleteAiChatMessage(context, ref, message)),
              onContinue: isLatestAssistant
                  ? () => widget.onAsk(l10n.commonContinue)
                  : null,
              alternateModel: canRegen ? alternateModel : null,
              onRetryWithModel: canRegen ? widget.onRetryWithModel : null,
              onFollowUp: isLatestAssistant ? widget.onAsk : null,
              isLastAssistant: isLatestAssistant,
              handoff: isLatestAssistant ? widget.reveal : null,
              animateIn:
                  message.role == AiMessageRole.user &&
                  presentAtOpen != null &&
                  !presentAtOpen.contains(message.messageId),
            );
          },
          childCount: messages.length,
          findChildIndexCallback: (key) {
            if (key is! ValueKey<String>) return null;
            return _indexById[key.value];
          },
          addAutomaticKeepAlives: false,
          addRepaintBoundaries: true,
        ),
      ),
    );

    final scrollView = ValueListenableBuilder<bool>(
      valueListenable: widget.scroll.followingListenable,
      builder: (context, following, _) =>
          NotificationListener<ScrollNotification>(
            onNotification: (notification) {
              if (hasMore &&
                  (notification is ScrollUpdateNotification ||
                      notification is ScrollEndNotification)) {
                _maybeLoadOlder(notification.metrics, hasMore);
              }
              return false;
            },
            child: AiChatScrollView(
              key: PageStorageKey<String>('chat-${id ?? 'new'}'),
              controller: widget.scroll,
              scrollCacheExtent: const ScrollCacheExtent.pixels(640),
              freezeAnchorSliverIndex: 1,
              freezeAnchorToken: freezeToken,
              freezeAnchor: busy && !following,
              slivers: <Widget>[
                // Sliver 0：底部呼吸留白（反向视口中索引 0 位于最底边）。
                const SliverToBoxAdapter(child: SizedBox(height: 18)),
                // Sliver 1：进行中回答（独立 sliver，不触发历史消息重排与重绘）。
                pendingSliver,
                // Sliver 2：历史消息（按新 → 旧索引，O(1) key 定位，LRU 解析缓存）。
                historySliver,
                // Sliver 3：还有更早历史时在顶部显示加载提示。
                if (hasMore)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: <Widget>[
                          const ExpressiveLoadingIndicator(size: 16),
                          const SizedBox(width: 8),
                          Text(
                            l10n.aiChatLoadOlder,
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(
                                  color: Theme.of(
                                    context,
                                  ).colorScheme.onSurfaceVariant,
                                ),
                          ),
                        ],
                      ),
                    ),
                  ),
                // Sliver 4：顶部留白。
                const SliverToBoxAdapter(child: SizedBox(height: 10)),
              ],
            ),
          ),
    );

    return PageStorage(
      bucket: ref.read(aiChatViewMemoryProvider).bucketFor(id),
      child: Stack(
        children: <Widget>[
          Positioned.fill(child: scrollView),
          Positioned(
            left: 0,
            right: 0,
            bottom: 8,
            child: Center(
              child: AiScrollToBottomButton(controller: widget.scroll),
            ),
          ),
        ],
      ),
    );
  }
}
