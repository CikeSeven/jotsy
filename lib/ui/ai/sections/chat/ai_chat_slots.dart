// AI 对话页的独立更新槽位（[AiChatTitleIslandSlot]、[AiChatComposerSlot]）：
//
// 输入：控制器、输入框/附图控制器与页面操作回调。
// 输出：中间浮岛标题槽位与底部悬浮输入栏子树。
// 为什么独立成槽位：中间标题岛监听单段对话标题/置顶变更、输入栏监听附图与确认等待态，
// 拆为独立 ConsumerWidget 后，这些高频或局部变化绝不触发中间消息列表重建。

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/services/ai/ai_provider_config.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../diaries/controllers/diary_comment_images_controller.dart';
import '../../controllers/ai_chat_controller.dart';
import '../../controllers/ai_chat_flows.dart';
import '../../models/ai_agent_steps.dart';
import '../../models/ai_built_ins.dart';
import '../../models/ai_chat_scope.dart';
import '../../models/ai_conversation_options.dart';
import '../../models/ai_preference_parts.dart';
import '../../providers/ai_providers.dart';
import '../../providers/ai_records_providers.dart';
import '../../viewmodels/ai_labels.dart';
import 'ai_chat_composer.dart';
import 'ai_chat_composer_images.dart';
import 'ai_chat_top_bar.dart';

/// 独立中间标题浮岛槽位：单独订阅 `aiConversationProvider(id)`，标题/置顶变更不重建消息流。
class AiChatTitleIslandSlot extends ConsumerWidget {
  const AiChatTitleIslandSlot({
    super.key,
    required this.conversationId,
    required this.persona,
    required this.scopeLabel,
    required this.blank,
    required this.onDelete,
    required this.onExport,
    required this.onSettings,
    this.onSwitchPersona,
    this.memoryOff = false,
    this.onToggleMemoryOff,
  });

  final String? conversationId;
  final AiPersonaInfo persona;
  final String scopeLabel;
  final bool blank;
  final ValueChanged<AiConversationRow?> onDelete;
  final ValueChanged<String> onExport;
  final VoidCallback onSettings;
  final VoidCallback? onSwitchPersona;
  final bool memoryOff;
  final VoidCallback? onToggleMemoryOff;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final id = conversationId;
    final conversation = id == null
        ? null
        : ref.watch(aiConversationProvider(id)).value;
    final title = conversation?.title.trim().isNotEmpty ?? false
        ? conversation!.title
        : l10n.aiChatUntitled;
    return AiChatTitleIsland(
      title: title,
      persona: persona,
      scopeLabel: scopeLabel,
      conversation: conversation,
      blank: blank,
      onDelete: () => onDelete(conversation),
      onExport: () {
        if (conversation != null) onExport(conversation.conversationId);
      },
      onSettings: onSettings,
      onSwitchPersona: onSwitchPersona,
      memoryOff: memoryOff,
      onToggleMemoryOff: onToggleMemoryOff,
    );
  }
}

/// 独立输入栏槽位：单独监听附图、选图结果与确认等待态，打字/选图/计时器跳秒
/// 绝不触发上方历史消息列表重建。
class AiChatComposerSlot extends ConsumerWidget {
  const AiChatComposerSlot({
    super.key,
    required this.controller,
    required this.input,
    required this.inputFocus,
    required this.images,
    required this.pickResult,
    required this.side,
    required this.busy,
    required this.blank,
    required this.ready,
    required this.busyStartedAt,
    required this.defaultPersonaId,
    required this.onSend,
    required this.onStop,
    required this.onPickImages,
    required this.onTakePhoto,
    required this.onSelectScope,
    required this.onPickScopeSheet,
    required this.onPickDateRange,
    required this.onPickDiary,
    required this.onPickPersona,
    required this.onResetPersona,
    required this.onPickModel,
    this.onToggleMemoryOff,
  });

  final AiChatController controller;
  final TextEditingController input;
  final FocusNode inputFocus;
  final DiaryCommentImagesController images;
  final ValueNotifier<DiaryCommentImagePickResult?> pickResult;
  final double side;
  final bool busy;
  final bool blank;
  final bool ready;
  final DateTime busyStartedAt;
  final String? defaultPersonaId;
  final VoidCallback onSend;
  final VoidCallback onStop;
  final VoidCallback onPickImages;
  final VoidCallback? onTakePhoto;
  final ValueChanged<AiChatScope> onSelectScope;
  final VoidCallback onPickScopeSheet;
  final VoidCallback onPickDateRange;
  final VoidCallback onPickDiary;
  final VoidCallback onPickPersona;
  final VoidCallback onResetPersona;
  final VoidCallback onPickModel;
  final VoidCallback? onToggleMemoryOff;

  Widget? _buildNote(BuildContext context, {required bool canSeeImages}) {
    final l10n = context.l10n;
    final result = pickResult.value;
    if (result != null) {
      final (String text, bool error) = switch (result) {
        DiaryCommentImagePickResult.truncated => (
          l10n.aiChatImagesTruncated(kAiMessageMaxImages),
          false,
        ),
        DiaryCommentImagePickResult.permissionDenied => (
          l10n.diaryCommentImagePermissionDenied,
          true,
        ),
        DiaryCommentImagePickResult.cameraPermissionDenied => (
          l10n.diaryMediaCameraPermissionDenied,
          true,
        ),
        DiaryCommentImagePickResult.cameraUnavailable => (
          l10n.diaryMediaCameraUnavailable,
          true,
        ),
        _ => (l10n.diaryCommentImageAddFailed, true),
      };
      return AiComposerNote(text: text, error: error);
    }
    if (!canSeeImages && images.images.isNotEmpty) {
      return AiComposerNote(text: l10n.aiChatImagesNoVision);
    }
    return null;
  }

  bool _isWaitingConfirm() {
    final turn = controller.agentTurn;
    if (turn == null) return false;
    for (final step in turn.steps) {
      for (final call in step.calls) {
        if (call.status == AiToolCallStatus.awaitingConfirmation) return true;
      }
    }
    return false;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final prefs = ref.watch(aiPreferencesProvider);
    final config = ref.watch(aiLocalConfigProvider);
    final persona = aiPersonaById(
      l10n,
      prefs,
      controller.personaId,
      use: AiPersonaUse.chat,
    );
    final options = controller.options;
    final model =
        config.resolveRef(options.model) ?? config.resolveTask(AiTaskKind.chat);
    final thinking = aiThinkingLevelLabel(l10n, options.thinking);
    final scopeLabel = aiChatScopeLabel(l10n, controller.scope);
    final scopeCustom = controller.scope.kind != AiChatScopeKind.auto;
    final personaCustom = controller.personaId != defaultPersonaId;
    final service = ref.watch(aiServiceProvider).value;
    final canSeeImages =
        prefs.isModuleEnabled(AiModule.vision) &&
        model != null &&
        (service?.acceptsImages(model) ?? model.model.supportsVision);

    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable?>[
        images,
        pickResult,
        controller.agentTurn,
      ]),
      builder: (context, _) {
        final waitingConfirm = busy && _isWaitingConfirm();
        final String hintText;
        if (waitingConfirm) {
          hintText = l10n.aiChatInputHintConfirm;
        } else if (busy) {
          hintText = l10n.aiChatInputHintStreaming;
        } else if (blank) {
          hintText = l10n.aiChatInputHint;
        } else {
          hintText = l10n.aiChatInputHintFollowUp;
        }

        return AiChatComposer(
          controller: input,
          focusNode: inputFocus,
          side: side,
          busy: busy,
          enabled: ready && !waitingConfirm,
          hintText: hintText,
          onSend: onSend,
          onStop: onStop,
          images: images,
          onPickImages: onPickImages,
          onTakePhoto: onTakePhoto,
          note: _buildNote(context, canSeeImages: canSeeImages),
          contextChips: <Widget>[
            if (scopeCustom)
              AiComposerChip(
                icon: FontAwesomeIcons.filter,
                label: l10n.aiChatScopeChipLabel(scopeLabel),
                tooltip: l10n.aiChatScope,
                clearTooltip: l10n.aiChatScopeClear,
                onPressed: busy ? null : onPickScopeSheet,
                onClear: busy
                    ? null
                    : () => onSelectScope(const AiChatScope.auto()),
              ),
            if (personaCustom)
              AiComposerChip(
                emoji: persona.emoji,
                label: persona.name,
                tooltip: l10n.aiChatPersona,
                onPressed: busy ? null : onPickPersona,
                onClear: busy ? null : onResetPersona,
              ),
            if (options.memoryOff && onToggleMemoryOff != null)
              AiComposerChip(
                icon: FontAwesomeIcons.brain,
                label: l10n.aiChatMemoryOffBadge,
                tooltip: l10n.aiChatMemoryOn,
                onPressed: busy ? null : onToggleMemoryOff,
                onClear: busy ? null : onToggleMemoryOff,
              ),
          ],
          scopeSubmenu: AiComposerScopeSubmenu(
            scope: controller.scope,
            enabled: !busy,
            onSelectScope: onSelectScope,
            onPickDateRange: onPickDateRange,
            onPickDiary: onPickDiary,
          ),
          options: <AiComposerOption>[
            AiComposerOption(
              icon: FontAwesomeIcons.faceSmile,
              label: l10n.aiChatPersona,
              value: persona.name,
              onPressed: busy ? null : onPickPersona,
            ),
            if (onToggleMemoryOff != null)
              AiComposerOption(
                icon: FontAwesomeIcons.brain,
                label: options.memoryOff
                    ? l10n.aiChatMemoryOn
                    : l10n.aiChatMemoryOff,
                value: options.memoryOff ? l10n.aiChatMemoryOffBadge : '',
                onPressed: busy ? null : onToggleMemoryOff,
              ),
          ],
          statusIndicator: busy
              ? AiComposerLiveStatus(
                  waitingConfirmation: waitingConfirm,
                  startedAt: busyStartedAt,
                )
              : null,
          model: AiComposerModelButton(
            providerName: model?.provider.name,
            label: model == null
                ? l10n.aiChatModel
                : options.thinking == null
                ? model.model.label
                : '${model.model.label} · $thinking',
            custom: options != AiConversationOptions.defaults,
            tooltip: l10n.aiChatModelSheetTitle,
            onPressed: busy ? null : onPickModel,
          ),
        );
      },
    );
  }
}

/// 上报悬浮输入栏实测总高度，供滚动视口底部留白与回到底部浮钮避让。
///
/// 布局阶段只推迟到帧末回传 [onChanged]，且忽略小于 0.5px 的抖动，避免
/// 引发多余重建或打断布局流程。
class AiComposerExtentReporter extends SingleChildRenderObjectWidget {
  const AiComposerExtentReporter({
    super.key,
    required this.onChanged,
    required super.child,
  });

  final ValueChanged<double> onChanged;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderAiComposerExtentReporter(onChanged);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) {
    if (renderObject is _RenderAiComposerExtentReporter) {
      renderObject.onChanged = onChanged;
    }
  }
}

class _RenderAiComposerExtentReporter extends RenderProxyBox {
  _RenderAiComposerExtentReporter(this.onChanged);

  ValueChanged<double> onChanged;
  double? _reported;

  @override
  void performLayout() {
    super.performLayout();
    final height = size.height;
    if (_reported != null && (height - _reported!).abs() < 0.5) return;
    _reported = height;
    WidgetsBinding.instance.addPostFrameCallback((_) => onChanged(height));
  }
}
