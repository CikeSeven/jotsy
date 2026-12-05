// AI 记忆相关的底部面板：新建/编辑记忆、单条详情（点正文 `[Mn]` 打开）、
// 来源查看、外部 AI 记忆导入与回应引用列表。
//
// 所有弹层统一经 `showAppModalBottomSheet` / `showAppDialog`；编辑记忆期间向
// `EditingSessionRegistry` 登记编辑阻塞者，防止同步覆盖正在编辑的草稿。
// 按决策 D9，用户手动写入记忆不触发 AI 敏感信息硬拦截。

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/database/diary_blocks/diary_link_target.dart';
import '../../../../core/services/ai/memory/ai_memory_types.dart';
import '../../../../core/services/app_service.dart';
import '../../../../core/services/editing_session_registry.dart';
import '../../../../core/services/http_cancel_token.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../app_surface/widgets/app_glass_field.dart';
import '../../../diaries/controllers/diary_link_open_flow.dart';
import '../../../home/widgets/home_hint_visibility_scope.dart';
import '../../../widgets/app_modal/app_modal_bottom_sheet.dart';
import '../../../widgets/expressive_loading_indicator.dart';
import '../../../widgets/keyboard_visibility.dart';
import '../../../widgets/text_selection_menu/app_text_context_menu.dart';
import '../../controllers/ai_memory_consolidation_flow.dart';
import '../../models/ai_memory.dart';
import '../../pages/settings/ai_memory_entity_page.dart';
import '../../pages/settings/ai_memory_report_page.dart';
import '../../providers/ai_memory_providers.dart';
import '../../viewmodels/ai_memory_labels.dart';
import '../../widgets/ai_dialogs.dart';
import '../../widgets/ai_page_scaffold.dart';
import '../../widgets/ai_tap_outside_unfocus.dart';

const List<AiMemoryKind> _editableKinds = <AiMemoryKind>[
  AiMemoryKind.preference,
  AiMemoryKind.profile,
  AiMemoryKind.period,
  AiMemoryKind.event,
  AiMemoryKind.followup,
  AiMemoryKind.note,
];

/// 打开新建或编辑记忆面板；保存后返回 memoryId，取消返回 null。
Future<String?> showAiMemoryEditorSheet(
  BuildContext context,
  WidgetRef ref, {
  AiMemoryRow? existing,
  String? initialContent,
  AiMemoryKind? initialKind,
  String? initialEntityId,
}) {
  return showAppModalBottomSheet<String>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    showDragHandle: true,
    constraints: const BoxConstraints(maxWidth: 560),
    builder: (BuildContext sheetContext) => _AiMemoryEditorSheet(
      existing: existing,
      initialContent: initialContent,
      initialKind: initialKind,
      initialEntityId: initialEntityId,
    ),
  );
}

class _AiMemoryEditorSheet extends ConsumerStatefulWidget {
  const _AiMemoryEditorSheet({
    this.existing,
    this.initialContent,
    this.initialKind,
    this.initialEntityId,
  });

  final AiMemoryRow? existing;
  final String? initialContent;
  final AiMemoryKind? initialKind;
  final String? initialEntityId;

  @override
  ConsumerState<_AiMemoryEditorSheet> createState() =>
      _AiMemoryEditorSheetState();
}

class _AiMemoryEditorSheetState extends ConsumerState<_AiMemoryEditorSheet> {
  late final TextEditingController _content;
  late final TextEditingController _validFrom;
  late final TextEditingController _validTo;
  late final TextEditingController _due;
  late AiMemoryKind _kind;
  late bool _pinned;
  late bool _sensitive;
  EditingLease? _lease;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _lease = EditingSessionRegistry.instance.beginEditing('ai-memory-editor');
    final ex = widget.existing;
    final attrs = ex == null
        ? AiMemoryAttrs.empty
        : decodeAiMemoryRowAttrs(ex.attrs);
    _content = TextEditingController(
      text: ex?.content ?? widget.initialContent ?? '',
    );
    _validFrom = TextEditingController(
      text: ex?.validFrom == null ? '' : formatAiMemoryDate(ex!.validFrom!),
    );
    _validTo = TextEditingController(
      text: ex?.validTo == null ? '' : formatAiMemoryDate(ex!.validTo!),
    );
    _due = TextEditingController(text: attrs.due ?? '');
    _kind =
        (ex == null ? null : AiMemoryKind.fromWire(ex.kind)) ??
        widget.initialKind ??
        AiMemoryKind.profile;
    _pinned = ex?.pinned ?? false;
    _sensitive = ex?.sensitive ?? false;
  }

  @override
  void dispose() {
    _lease?.end();
    _content.dispose();
    _validFrom.dispose();
    _validTo.dispose();
    _due.dispose();
    super.dispose();
  }

  DateTime? _parseOptionalDate(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    if (RegExp(r'^\d{4}-\d{2}$').hasMatch(trimmed)) {
      return DateTime.tryParse('$trimmed-01');
    }
    return DateTime.tryParse(trimmed);
  }

  Future<void> _save() async {
    final text = _content.text.trim();
    if (text.isEmpty || _saving) return;
    setState(() => _saving = true);
    final db = ref.read(appDatabaseProvider);
    final now = DateTime.now();
    final validFrom = _parseOptionalDate(_validFrom.text);
    final validTo = _parseOptionalDate(_validTo.text);
    final dueText = _due.text.trim();
    final ex = widget.existing;
    final existingAttrs = ex == null
        ? AiMemoryAttrs.empty
        : decodeAiMemoryRowAttrs(ex.attrs);
    final nextAttrs = AiMemoryAttrs(
      due: _kind == AiMemoryKind.followup && dueText.isNotEmpty
          ? dueText
          : null,
      granularity: existingAttrs.granularity,
      category: existingAttrs.category,
      patternStats: existingAttrs.patternStats,
    );
    final attrsJson = nextAttrs.isEmpty ? '{}' : jsonEncode(nextAttrs.toJson());
    try {
      final String id;
      if (ex == null) {
        id = await db.createAiMemory(
          kind: _kind.wire,
          entityId: widget.initialEntityId,
          content: text,
          attrsJson: attrsJson,
          origin: AiMemoryOrigin.userWritten.wire,
          authority: AiMemoryOrigin.userWritten.authority,
          status: AiMemoryStatus.active.wire,
          pinned: _pinned,
          sensitive: _sensitive,
          validFrom: validFrom,
          validTo: validTo,
          observedAt: now,
          sources: <AiMemorySourceInput>[
            AiMemorySourceInput(
              sourceKind: AiMemorySourceKind.user.wire,
              sourceId: '',
              createdAt: now,
            ),
          ],
          actorKind: AiMemoryActorKind.user.wire,
          now: now,
        );
      } else {
        id = ex.memoryId;
        await db.updateAiMemory(
          id,
          kind: _kind.wire,
          content: text,
          attrsJson: attrsJson,
          origin: AiMemoryOrigin.userWritten.wire,
          authority: AiMemoryOrigin.userWritten.authority,
          pinned: _pinned,
          sensitive: _sensitive,
          validFrom: validFrom,
          validTo: validTo,
          actorKind: AiMemoryActorKind.user.wire,
          now: now,
        );
      }
      if (!mounted) return;
      Navigator.of(context).pop(id);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final editing = widget.existing != null;
    final kinds = _editableKinds.contains(_kind)
        ? _editableKinds
        : <AiMemoryKind>[..._editableKinds, _kind];

    // 键盘留白只交由 KeyboardInsetPadding 逐帧更新，避免整个编辑面板随键盘动画重建。
    return AiTapOutsideUnfocus(
      child: KeyboardInsetPadding(
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text(
                  editing ? l10n.aiMemoryEditTitle : l10n.aiMemoryAddTitle,
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _content,
                  autofocus: !editing,
                  minLines: 2,
                  maxLines: 6,
                  maxLength: 600,
                  decoration: InputDecoration(
                    labelText: l10n.aiMemoryContentLabel,
                    hintText: l10n.aiMemoryContentHint,
                    alignLabelWithHint: true,
                  ),
                  contextMenuBuilder: appTextContextMenuBuilder,
                ),
                const SizedBox(height: 8),
                Text(
                  l10n.aiMemoryKindLabel,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: <Widget>[
                    for (final k in kinds)
                      ChoiceChip(
                        label: Text(aiMemoryKindLabel(l10n, k.wire)),
                        selected: _kind == k,
                        onSelected: (_) => setState(() => _kind = k),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                if (_kind == AiMemoryKind.followup)
                  TextField(
                    controller: _due,
                    decoration: InputDecoration(
                      labelText: l10n.aiMemoryDueLabel,
                      hintText: 'YYYY-MM-DD',
                    ),
                    contextMenuBuilder: appTextContextMenuBuilder,
                  )
                else
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: TextField(
                          controller: _validFrom,
                          decoration: InputDecoration(
                            labelText: l10n.aiMemoryValidFromLabel,
                            hintText: 'YYYY-MM-DD',
                          ),
                          contextMenuBuilder: appTextContextMenuBuilder,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: _validTo,
                          decoration: InputDecoration(
                            labelText: l10n.aiMemoryValidToLabel,
                            hintText: 'YYYY-MM-DD',
                          ),
                          contextMenuBuilder: appTextContextMenuBuilder,
                        ),
                      ),
                    ],
                  ),
                const SizedBox(height: 8),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(l10n.aiMemoryPin),
                  value: _pinned,
                  onChanged: (bool v) => setState(() => _pinned = v),
                ),
                if (editing)
                  Wrap(
                    spacing: 8,
                    children: <Widget>[
                      TextButton.icon(
                        onPressed: () => unawaited(
                          showAiMemorySourcesSheet(
                            context,
                            ref,
                            targetId: widget.existing!.memoryId,
                            title: widget.existing!.content,
                          ),
                        ),
                        icon: const FaIcon(FontAwesomeIcons.link, size: 12),
                        label: Text(l10n.aiMemorySourcesTitle),
                      ),
                      TextButton.icon(
                        onPressed: () {
                          Navigator.of(context).push<void>(
                            MaterialPageRoute<void>(
                              builder: (_) => AiMemoryLogsPage(
                                targetId: widget.existing!.memoryId,
                              ),
                            ),
                          );
                        },
                        icon: const FaIcon(
                          FontAwesomeIcons.clockRotateLeft,
                          size: 12,
                        ),
                        label: Text(l10n.aiMemoryHistoryTitle),
                      ),
                    ],
                  ),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: <Widget>[
                    TextButton(
                      style: TextButton.styleFrom(
                        foregroundColor: colors.onSurfaceVariant,
                      ),
                      onPressed: _saving
                          ? null
                          : () => Navigator.of(context).pop(),
                      child: Text(l10n.commonCancel),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: _saving ? null : _save,
                      child: Text(l10n.commonSave),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 点击正文 `[Mn]` 或对象胶囊后打开单条记忆详情/编辑面板。
Future<void> showAiMemoryDetailSheet(
  BuildContext context,
  WidgetRef ref,
  String memoryId,
) async {
  final db = ref.read(appDatabaseProvider);
  final row = await db.getAiMemory(memoryId);
  if (!context.mounted) return;
  if (row == null || row.status == AiMemoryStatus.deleted.wire) {
    final entity = await db.getAiMemoryEntity(memoryId);
    if (!context.mounted) return;
    if (entity != null && entity.status != AiMemoryStatus.deleted.wire) {
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => AiMemoryEntityPage(entityId: entity.entityId),
        ),
      );
      return;
    }
    await HomeHintVisibilityScope.showTrackedSnackBar(
      context: context,
      snackBar: SnackBar(content: Text(context.l10n.aiMemoryDeletedRefLabel)),
    );
    return;
  }
  await showAppModalBottomSheet<void>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    showDragHandle: true,
    constraints: const BoxConstraints(maxWidth: 560),
    builder: (BuildContext sheetContext) => _AiMemoryDetailSheet(
      memoryId: memoryId,
      hostContext: context,
      hostRef: ref,
    ),
  );
}

class _AiMemoryDetailSheet extends ConsumerWidget {
  const _AiMemoryDetailSheet({
    required this.memoryId,
    required this.hostContext,
    required this.hostRef,
  });

  final String memoryId;
  final BuildContext hostContext;
  final WidgetRef hostRef;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final row = ref.watch(aiMemoryProvider(memoryId)).value;
    final sources =
        ref.watch(aiMemorySourcesProvider(memoryId)).value ??
        const <AiMemorySourceRow>[];
    if (row == null) {
      return SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(l10n.aiMemoryDeletedRefLabel),
        ),
      );
    }
    final timeLabel = aiMemoryTimeLabel(l10n, row);
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              row.content,
              style: theme.textTheme.bodyLarge?.copyWith(height: 1.5),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: <Widget>[
                AiBadge(aiMemoryKindLabel(l10n, row.kind)),
                AiBadge(aiMemoryOriginLabel(l10n, row.origin)),
                if (timeLabel != null) AiBadge(timeLabel),
              ],
            ),
            if (sources.isNotEmpty) ...<Widget>[
              const SizedBox(height: 14),
              Text(
                l10n.aiMemorySourcesTitle,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 6),
              for (final src in sources)
                _SourceTile(
                  source: src,
                  hostContext: hostContext,
                  hostRef: hostRef,
                ),
            ],
            const SizedBox(height: 14),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: <Widget>[
                TextButton(
                  style: TextButton.styleFrom(foregroundColor: colors.error),
                  onPressed: () async {
                    final ok = await confirmAiAction(
                      context,
                      title: l10n.aiMemoryDeleteConfirmTitle,
                      content: l10n.aiMemoryDeleteConfirmBody,
                      action: l10n.commonDelete,
                      destructive: true,
                    );
                    if (!ok || !context.mounted) return;
                    await ref
                        .read(appDatabaseProvider)
                        .updateAiMemory(
                          row.memoryId,
                          status: AiMemoryStatus.deleted.wire,
                          logOp: AiMemoryLogOp.delete.wire,
                          actorKind: AiMemoryActorKind.user.wire,
                        );
                    if (context.mounted) Navigator.of(context).pop();
                  },
                  child: Text(l10n.commonDelete),
                ),
                const SizedBox(width: 8),
                FilledButton.tonal(
                  style: AppGlassField.tonalButtonStyle(context),
                  onPressed: () async {
                    Navigator.of(context).pop();
                    if (!hostContext.mounted) return;
                    await showAiMemoryEditorSheet(
                      hostContext,
                      hostRef,
                      existing: row,
                    );
                  },
                  child: Text(l10n.commonEdit),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// 查看某条记忆或实体的来源列表。
Future<void> showAiMemorySourcesSheet(
  BuildContext context,
  WidgetRef ref, {
  required String targetId,
  required String title,
}) {
  return showAppModalBottomSheet<void>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    showDragHandle: true,
    constraints: const BoxConstraints(maxWidth: 560),
    builder: (BuildContext sheetContext) => _AiMemorySourcesSheet(
      targetId: targetId,
      title: title,
      hostContext: context,
      hostRef: ref,
    ),
  );
}

class _AiMemorySourcesSheet extends ConsumerWidget {
  const _AiMemorySourcesSheet({
    required this.targetId,
    required this.title,
    required this.hostContext,
    required this.hostRef,
  });

  final String targetId;
  final String title;
  final BuildContext hostContext;
  final WidgetRef hostRef;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final sources =
        ref.watch(aiMemorySourcesProvider(targetId)).value ??
        const <AiMemorySourceRow>[];
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              l10n.aiMemorySourcesTitle,
              style: theme.textTheme.titleLarge?.copyWith(
                fontSize: 20,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
            if (sources.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Text(
                  l10n.aiMemoryNoSources,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              )
            else
              for (final src in sources)
                _SourceTile(
                  source: src,
                  hostContext: hostContext,
                  hostRef: hostRef,
                ),
          ],
        ),
      ),
    );
  }
}

class _SourceTile extends ConsumerWidget {
  const _SourceTile({
    required this.source,
    required this.hostContext,
    required this.hostRef,
  });

  final AiMemorySourceRow source;
  final BuildContext hostContext;
  final WidgetRef hostRef;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final colors = Theme.of(context).colorScheme;
    final isDiary = source.sourceKind == AiMemorySourceKind.diary.wire;
    final isMessage = source.sourceKind == AiMemorySourceKind.message.wire;
    final icon = isDiary
        ? FontAwesomeIcons.bookOpen
        : isMessage
        ? FontAwesomeIcons.comments
        : FontAwesomeIcons.pen;
    final label = isDiary
        ? l10n.aiMemorySourceDiary
        : isMessage
        ? l10n.aiMemorySourceChatInferred
        : l10n.aiMemorySourceUserWritten;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: FaIcon(icon, size: 15, color: colors.primary),
      title: Text(
        source.quote?.trim().isNotEmpty ?? false ? source.quote! : label,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text('$label · ${formatAiMemoryDate(source.createdAt)}'),
      trailing: isDiary && source.sourceId.isNotEmpty
          ? FaIcon(
              FontAwesomeIcons.angleRight,
              size: 14,
              color: colors.onSurfaceVariant,
            )
          : null,
      onTap: isDiary && source.sourceId.isNotEmpty
          ? () {
              Navigator.of(context).pop();
              if (!hostContext.mounted) return;
              unawaited(
                openDiaryLinkTarget(
                  hostContext,
                  hostRef,
                  DiaryLinkTarget.diary(source.sourceId),
                ),
              );
            }
          : null,
    );
  }
}

/// 展示回应或消息参考过的记忆列表（点一项可继续编辑或删除）。
Future<void> showAiMemoryRefsListSheet(
  BuildContext context,
  WidgetRef ref,
  List<AiMemoryRef> refs,
) {
  return showAppModalBottomSheet<void>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    showDragHandle: true,
    constraints: const BoxConstraints(maxWidth: 560),
    builder: (BuildContext sheetContext) {
      final l10n = sheetContext.l10n;
      final theme = Theme.of(sheetContext);
      final colors = theme.colorScheme;
      return SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                l10n.aiChatMemoryRefBadge(refs.length),
                style: theme.textTheme.titleLarge?.copyWith(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 12),
              for (final item in refs)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: FaIcon(
                    FontAwesomeIcons.brain,
                    size: 15,
                    color: colors.primary,
                  ),
                  title: Text(item.content),
                  subtitle: Text(aiMemoryKindLabel(l10n, item.kind)),
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    unawaited(
                      showAiMemoryDetailSheet(context, ref, item.memoryId),
                    );
                  },
                ),
            ],
          ),
        ),
      );
    },
  );
}

/// P4：从其他 AI（ChatGPT / Claude）粘贴导出的记忆文本并导入至待确认。
Future<int?> showAiMemoryImportSheet(BuildContext context, WidgetRef ref) {
  final canDismiss = ValueNotifier<bool>(true);
  return showAppModalBottomSheet<int>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    showDragHandle: true,
    canDismiss: canDismiss,
    constraints: const BoxConstraints(maxWidth: 560),
    builder: (_) => _AiMemoryImportSheet(canDismiss: canDismiss),
  );
}

class _AiMemoryImportSheet extends ConsumerStatefulWidget {
  const _AiMemoryImportSheet({required this.canDismiss});

  final ValueNotifier<bool> canDismiss;

  @override
  ConsumerState<_AiMemoryImportSheet> createState() =>
      _AiMemoryImportSheetState();
}

class _AiMemoryImportSheetState extends ConsumerState<_AiMemoryImportSheet> {
  final TextEditingController _controller = TextEditingController();
  bool _running = false;
  bool _committing = false;
  HttpCancelToken? _token;

  @override
  void dispose() {
    if (!_committing) _token?.cancel();
    _controller.dispose();
    // 玻璃模式下祖先 ValueListenableBuilder 会在本节点之后 unmount 并退订；
    // 推迟到微任务释放，确保所有监听者均已退订。
    scheduleMicrotask(widget.canDismiss.dispose);
    super.dispose();
  }

  void _stop() {
    if (_committing) return;
    final token = _token;
    _token = null;
    token?.cancel();
    widget.canDismiss.value = true;
    if (mounted && _running) {
      setState(() {
        _running = false;
        _committing = false;
      });
    }
  }

  Future<void> _submit() async {
    final text = _controller.text.trim();
    if (text.isEmpty || _running) return;
    final route = ModalRoute.of(context);
    final token = _token = HttpCancelToken();
    setState(() {
      _running = true;
      _committing = false;
    });
    try {
      final count = await importExternalAiMemories(
        context,
        ref,
        pastedText: text,
        cancelToken: token,
        onCommitting: () {
          if (mounted && identical(_token, token)) {
            widget.canDismiss.value = false;
            setState(() => _committing = true);
          }
        },
      );
      if (!mounted || !identical(_token, token)) return;
      if (!_committing && token.isCancelled) return;
      // 只关闭属于当前导入面板的路由，避免退场动画期间误关下层页面。
      if (count != null && route != null && route.isActive && route.isCurrent) {
        Navigator.of(context).pop(count);
      }
    } finally {
      // 仅当令牌仍归属当前导入请求时重置状态：停止后立即重新提交时，旧请求
      // 晚退出不得隐藏新请求的停止按钮或提前恢复输入。
      if (identical(_token, token)) {
        _token = null;
        if (mounted) {
          widget.canDismiss.value = true;
          setState(() {
            _running = false;
            _committing = false;
          });
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    // 随软键盘弹起与多行输入框增高一起抬升面板，同时只在 KeyboardInsetPadding
    // 这一层消费 viewInsets，避免编辑区随键盘动画逐帧重建；写库提交阶段禁止退出，
    // 确保本批结果完整反馈给调用方。
    return PopScope(
      canPop: !_committing,
      onPopInvokedWithResult: (bool didPop, Object? _) {
        if (didPop && !_committing) {
          _token?.cancel();
        }
      },
      child: AiTapOutsideUnfocus(
        child: KeyboardInsetPadding(
          child: SafeArea(
            top: false,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Text(
                    l10n.aiMemoryImportTitle,
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    l10n.aiMemoryImportHint,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                      height: 1.5,
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _controller,
                    enabled: !_running,
                    minLines: 5,
                    maxLines: 12,
                    decoration: InputDecoration(
                      hintText: l10n.aiMemoryImportHint,
                      alignLabelWithHint: true,
                    ),
                    contextMenuBuilder: appTextContextMenuBuilder,
                  ),
                  const SizedBox(height: 14),
                  if (_running)
                    Row(
                      children: <Widget>[
                        ExpressiveLoadingIndicator(
                          size: 18,
                          semanticLabel: l10n.aiMemoryImporting,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            l10n.aiMemoryImporting,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ),
                        if (!_committing)
                          TextButton.icon(
                            style: TextButton.styleFrom(
                              foregroundColor: colors.onSurfaceVariant,
                            ),
                            onPressed: _stop,
                            icon: const FaIcon(FontAwesomeIcons.stop, size: 12),
                            label: Text(l10n.aiPanelStop),
                          ),
                      ],
                    )
                  else
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: <Widget>[
                        TextButton(
                          style: TextButton.styleFrom(
                            foregroundColor: colors.onSurfaceVariant,
                          ),
                          onPressed: () => Navigator.of(context).pop(),
                          child: Text(l10n.commonCancel),
                        ),
                        const SizedBox(width: 8),
                        FilledButton(
                          onPressed: _submit,
                          child: Text(l10n.aiMemoryImportStart),
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
