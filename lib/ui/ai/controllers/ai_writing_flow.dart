// 写作助手与智能填写的流程编排（编辑页调用）。
//
// 顺序：解析模型（没有可用模型时给出错误）→ 取目标文字（为空时提示）→
// 按隐私设置确认 → 构建提示词 → 交给会话流式生成。确认或解析失败时不发
// 任何请求。每次 await 之后检查 context.mounted（页面可能已离开）。

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../../core/services/ai/ai_failure.dart';
import '../../../core/services/ai/ai_models.dart';
import '../../../core/services/ai/ai_provider_config.dart';
import '../../../core/services/ai/ai_service.dart';
import '../../../core/services/ai/ai_vision.dart';
import '../../../core/services/app_service.dart';
import '../../../core/services/http_cancel_token.dart';
import '../../../l10n/app_localizations.dart';
import '../../../utils/text_stats.dart';
import '../../home/widgets/home_hint_visibility_scope.dart';
import '../models/ai_built_ins.dart';
import '../providers/ai_providers.dart';
import '../viewmodels/ai_json_output.dart';
import '../viewmodels/ai_labels.dart';
import '../viewmodels/ai_prompt_builder.dart';
import '../viewmodels/ai_task_prompts.dart';
import 'ai_memory_context_loader.dart';
import 'ai_privacy_gate.dart';
import 'ai_writing_session.dart';

/// 用 [action]（或自由指令 [instruction]）处理会话的目标文字。
/// [diary] 提供标题、日期、心情与全文（变量与提示词上下文）。
Future<void> runAiWriting(
  BuildContext context,
  WidgetRef ref,
  AiWritingSession session, {
  AiActionInfo? action,
  String? instruction,
  required AiContextDiary diary,
  bool isPrivate = false,
}) async {
  final l10n = context.l10n;
  final target = session.targetFor(action);
  if (target == null || target.isEmpty) {
    _hint(context, l10n.aiPanelEmptyTarget);
    return;
  }
  final service = await ref.read(aiServiceProvider.future);
  if (!context.mounted) return;
  final model = service.resolve(AiTaskKind.writing);
  if (model == null) {
    _hint(context, l10n.aiErrorNotConfigured);
    return;
  }
  final prefs = ref.read(aiPreferencesProvider);
  final kit = AiPromptKit.resolve(
    prefs: prefs,
    appLocale: Localizations.localeOf(context),
    sample: target.text,
  );
  final memory = await loadWritingMemorySnapshot(
    database: ref.read(appDatabaseProvider),
    prefs: prefs,
    diaryId: diary.diaryId.isEmpty ? null : diary.diaryId,
    chinese: kit.l10n.localeName == 'zh',
    isPrivate: isPrivate,
  );
  if (!context.mounted) return;
  final ok = await confirmAiSend(
    context,
    ref,
    model: model,
    summary: AiSendSummary(
      words: TextStats.countWords(target.text) + memory.wordCount,
      memoriesCount: memory.includedCount,
      memoryWords: memory.wordCount,
    ),
  );
  if (!ok || !context.mounted) return;
  final request = aiWritingRequest(
    kit,
    action: action,
    instruction: instruction,
    targetText: target.text,
    diary: diary,
    memoryContext: memory.isEmpty ? null : memory.text,
  );
  await session.start(
    service: service,
    model: model,
    request: request,
    target: target,
    action: action,
    instruction: instruction,
  );
}

/// 复制结果到剪贴板并提示。
Future<void> copyAiResult(BuildContext context, String text) async {
  await Clipboard.setData(ClipboardData(text: text));
  if (context.mounted) _hint(context, context.l10n.aiPanelCopied);
}

/// 已通过模型解析、记忆实体读取与隐私确认的智能填写请求包，可直接执行或
/// 交给 [showAiSuggestionSheet] 在面板内加载并支持失败就地重试。
class AiSuggestionPrepared {
  const AiSuggestionPrepared({
    required this.service,
    required this.model,
    required this.request,
    required this.existingTags,
    required this.moods,
  });

  final AiService service;
  final AiResolvedModel model;
  final AiRequest request;
  final List<String> existingTags;
  final List<String> moods;
}

/// 准备智能填写请求：检查正文 → 解析模型 → 读取记忆实体 → 按隐私设置确认。
/// 未通过校验或用户取消确认时返回 null。
Future<AiSuggestionPrepared?> prepareAiSuggestion(
  BuildContext context,
  WidgetRef ref, {
  required AiContextDiary diary,
  required List<String> tags,
  required List<String> moods,
  bool isPrivate = false,
  bool showHints = true,
}) async {
  final l10n = context.l10n;
  if (diary.contentText.trim().isEmpty && diary.title.trim().isEmpty) {
    if (showHints) _hint(context, l10n.aiSuggestNeedContent);
    return null;
  }
  final service = await ref.read(aiServiceProvider.future);
  final model = service.resolve(AiTaskKind.suggest);
  if (model == null) {
    if (showHints && context.mounted) _hint(context, l10n.aiErrorNotConfigured);
    return null;
  }
  if (!context.mounted) return null;
  final prefs = ref.read(aiPreferencesProvider);
  final entityNames = await loadSuggestEntityNames(
    database: ref.read(appDatabaseProvider),
    prefs: prefs,
    diaryId: diary.diaryId.isEmpty ? null : diary.diaryId,
    isPrivate: isPrivate,
  );
  if (!context.mounted) return null;
  final entityWords = entityNames.isEmpty
      ? 0
      : TextStats.countWords(entityNames.join(', '));
  final ok = await confirmAiSend(
    context,
    ref,
    model: model,
    summary: AiSendSummary(
      words:
          TextStats.countWords(diary.contentText) +
          TextStats.countWords(diary.title) +
          entityWords,
      memoriesCount: entityNames.length,
      memoryWords: entityWords,
    ),
  );
  if (!ok || !context.mounted) return null;
  final kit = AiPromptKit.resolve(
    prefs: prefs,
    appLocale: Localizations.localeOf(context),
    sample: diary.contentText,
  );
  return AiSuggestionPrepared(
    service: service,
    model: model,
    request: aiSuggestRequest(
      kit,
      diary: diary,
      tags: tags,
      moods: moods,
      entityNames: entityNames,
    ),
    existingTags: tags,
    moods: moods,
  );
}

/// 执行一份已准备好的智能填写请求；取消时抛出 [AiFailureKind.cancelled]。
Future<AiSuggestion> executeAiSuggestion(
  AiSuggestionPrepared prepared, {
  HttpCancelToken? cancelToken,
}) async {
  final completion = await prepared.service.complete(
    prepared.model,
    prepared.request,
    cancelToken: cancelToken,
  );
  return AiSuggestion.parse(
    completion.text,
    existingTags: prepared.existingTags,
    moods: prepared.moods,
  );
}

/// 智能填写：一次请求同时拿到标题、标签与心情的建议。没有正文时提示；
/// 取消或失败时返回 null（非取消失败在 [showHints] 为 true 时提示原因）。
Future<AiSuggestion?> requestAiSuggestion(
  BuildContext context,
  WidgetRef ref, {
  required AiContextDiary diary,
  required List<String> tags,
  required List<String> moods,
  bool isPrivate = false,
  HttpCancelToken? cancelToken,
  VoidCallback? onRequestStarted,
  bool showHints = true,
  bool showEmptyHint = true,
}) async {
  final l10n = context.l10n;
  final prepared = await prepareAiSuggestion(
    context,
    ref,
    diary: diary,
    tags: tags,
    moods: moods,
    isPrivate: isPrivate,
    showHints: showHints,
  );
  if (prepared == null ||
      !context.mounted ||
      (cancelToken?.isCancelled ?? false)) {
    return null;
  }
  onRequestStarted?.call();
  try {
    final suggestion = await executeAiSuggestion(
      prepared,
      cancelToken: cancelToken,
    );
    if (cancelToken?.isCancelled ?? false) return null;
    if (suggestion.isEmpty && showHints && showEmptyHint && context.mounted) {
      _hint(context, l10n.aiSuggestNothing);
    }
    return suggestion;
  } on AiException catch (error) {
    if (error.kind == AiFailureKind.cancelled) return null;
    if (showHints && context.mounted) {
      _hint(context, aiErrorMessage(l10n, error));
    }
    return null;
  } catch (error) {
    if (showHints && context.mounted) {
      _hint(context, aiErrorMessage(l10n, error));
    }
    return null;
  }
}

/// 用视觉模型描述一张图片，返回描述文字（取消或失败返回 null；进度状态由
/// 调用方结合图片块徽章与顶部活动胶囊展示，不再只弹短暂 Toast）。
Future<String?> describeAiImage(
  BuildContext context,
  WidgetRef ref,
  String source, {
  HttpCancelToken? cancelToken,
  VoidCallback? onRequestStarted,
}) async {
  final l10n = context.l10n;
  final prefs = ref.read(aiPreferencesProvider);
  final service = await ref.read(aiServiceProvider.future);
  final model = service.resolve(AiTaskKind.vision);
  if (model == null) {
    if (context.mounted) _hint(context, l10n.aiErrorNotConfigured);
    return null;
  }
  if (!service.acceptsImages(model)) {
    if (context.mounted) _hint(context, l10n.aiImageNoVision);
    return null;
  }
  final image = await AiVisionImages.load(source, maxSide: prefs.visionMaxSide);
  if (image == null ||
      !context.mounted ||
      (cancelToken?.isCancelled ?? false)) {
    return null;
  }
  final ok = await confirmAiSend(
    context,
    ref,
    model: model,
    summary: const AiSendSummary(words: 0, images: 1),
  );
  if (!ok || !context.mounted || (cancelToken?.isCancelled ?? false)) {
    return null;
  }
  final kit = AiPromptKit.resolve(
    prefs: prefs,
    appLocale: Localizations.localeOf(context),
  );
  onRequestStarted?.call();
  try {
    final completion = await service.complete(
      model,
      aiDescribeImageRequest(kit, image),
      cancelToken: cancelToken,
    );
    if (cancelToken?.isCancelled ?? false) return null;
    final text = completion.text.trim();
    return text.isEmpty ? null : text;
  } on AiException catch (error) {
    if (error.kind == AiFailureKind.cancelled) return null;
    if (context.mounted) _hint(context, aiErrorMessage(l10n, error));
    return null;
  } catch (error) {
    if (context.mounted) _hint(context, aiErrorMessage(l10n, error));
    return null;
  }
}

void _hint(BuildContext context, String message) {
  unawaited(
    HomeHintVisibilityScope.showTrackedSnackBar(
      context: context,
      snackBar: SnackBar(content: Text(message)),
    ),
  );
}
