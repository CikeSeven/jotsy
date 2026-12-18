// 设置 → AI 助手 → 隐私：随正文发送哪些元数据、对话与回顾的范围（排除
// 的日记本与标签、字数上限、是否含归档）、发送前确认的时机、是否允许对
// 私密日记使用单篇功能，以及重置“不再提示”。
//
// 排除的日记本只列可见性为 normal 的本子：私密本子本来就永远不会发送，
// 列出来反而像是“需要手动排除”。

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../../core/database/notebook_payload.dart';
import '../../../../core/services/app_service.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../home/widgets/home_hint_visibility_scope.dart';
import '../../../notebooks/providers/notebook_providers.dart';
import '../../../notebooks/viewmodels/notebook_tree.dart';
import '../../../notebooks/viewmodels/notebook_tree_rows.dart';
import '../../../notebooks/viewmodels/notebook_view.dart';
import '../../../notebooks/widgets/notebook_foldable_rows.dart';
import '../../../notebooks/widgets/notebook_tree_toggle.dart';
import '../../../settings/widgets/settings_card_group.dart';
import '../../../settings/widgets/settings_option_tiles.dart';
import '../../../widgets/app_modal/app_modal_bottom_sheet.dart';
import '../../../widgets/expressive_button_group.dart';
import '../../models/ai_preference_parts.dart';
import '../../models/ai_privacy_options.dart';
import '../../providers/ai_providers.dart';
import '../../providers/ai_records_providers.dart';
import '../../widgets/ai_dialogs.dart';
import '../../widgets/ai_page_scaffold.dart';

class AiPrivacyPage extends ConsumerWidget {
  const AiPrivacyPage({super.key, this.scopeOnly = false});

  /// 为 true 时只显示 AI 与 MCP 共用的数据字段、排除项与字数上限分组，
  /// 隐藏内置 AI 专属的发送前确认、单篇私密开关与清除 AI 记录分组。
  final bool scopeOnly;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final privacy = ref.watch(aiPreferencesProvider.select((p) => p.privacy));

    void update(AiPrivacyOptions Function(AiPrivacyOptions p) change) =>
        updateAiPreferences(ref, (p) => p.copyWith(privacy: change(p.privacy)));

    String count(Set<String> values) => values.isEmpty
        ? l10n.aiPrivacyExcludedNone
        : l10n.aiPrivacyExcludedCount(values.length);

    Future<void> pickNotebooks() async {
      final notebooks = await ref.read(notebooksProvider.future);
      if (!context.mounted) return;
      // 树序缩进、可收起；上级没列出（智能本、私密）时子本往外提一级。
      final rows = notebookTreeRows(
        NotebookTree.fromViews(notebooks),
        // 只有手动本有成员行可以排除；私密本本来就永远不会发送。
        include: (NotebookView notebook) =>
            notebook.kind == NotebookKind.manual &&
            notebook.effectiveVisibility == NotebookVisibility.normal,
      );
      final picked = await _showMultiPicker(
        context,
        title: l10n.aiPrivacyPickNotebooks,
        options: <String, String>{
          for (final row in rows) row.notebook.id: row.notebook.name,
        },
        notebookRows: rows,
        selected: privacy.excludedNotebookIds,
      );
      if (picked != null) {
        update((p) => p.copyWith(excludedNotebookIds: picked));
      }
    }

    Future<void> pickTags() async {
      final tags = await ref.read(tagListProvider.future);
      if (!context.mounted) return;
      final picked = await _showMultiPicker(
        context,
        title: l10n.aiPrivacyPickTags,
        options: <String, String>{for (final tag in tags) tag.name: tag.name},
        selected: privacy.excludedTagNames,
      );
      if (picked != null) {
        update((p) => p.copyWith(excludedTagNames: picked));
      }
    }

    return AiPageScaffold(
      title: l10n.aiPrivacyTitle,
      children: <Widget>[
        SettingsCardGroup(
          title: l10n.aiPrivacySendGroup,
          footer: l10n.aiPrivacySendFooter,
          children: <Widget>[
            SettingsSwitchTile(
              title: l10n.aiPrivacyDate,
              value: privacy.sendDate,
              onChanged: (bool v) => update((p) => p.copyWith(sendDate: v)),
            ),
            SettingsSwitchTile(
              title: l10n.aiPrivacyMood,
              value: privacy.sendMood,
              onChanged: (bool v) => update((p) => p.copyWith(sendMood: v)),
            ),
            SettingsSwitchTile(
              title: l10n.aiPrivacyTags,
              value: privacy.sendTags,
              onChanged: (bool v) => update((p) => p.copyWith(sendTags: v)),
            ),
            SettingsSwitchTile(
              title: l10n.aiPrivacyWeather,
              value: privacy.sendWeather,
              onChanged: (bool v) => update((p) => p.copyWith(sendWeather: v)),
            ),
            SettingsSwitchTile(
              title: l10n.aiPrivacyLocation,
              value: privacy.sendLocation,
              onChanged: (bool v) => update((p) => p.copyWith(sendLocation: v)),
            ),
          ],
        ),
        const SizedBox(height: 16),
        SettingsCardGroup(
          title: l10n.aiPrivacyScopeGroup,
          children: <Widget>[
            SettingsSwitchTile(
              title: l10n.aiPrivacyIncludeArchived,
              value: privacy.includeArchived,
              onChanged: (bool v) =>
                  update((p) => p.copyWith(includeArchived: v)),
            ),
            AiNavTile(
              icon: FontAwesomeIcons.book,
              title: l10n.aiPrivacyExcludedNotebooks,
              subtitle: count(privacy.excludedNotebookIds),
              onTap: pickNotebooks,
            ),
            AiNavTile(
              icon: FontAwesomeIcons.tags,
              title: l10n.aiPrivacyExcludedTags,
              subtitle: count(privacy.excludedTagNames),
              onTap: pickTags,
            ),
            _ChoiceSlider(
              title: l10n.aiPrivacyBudget,
              subtitle: l10n.aiPrivacyBudgetSubtitle,
              choices: AiPrivacyOptions.contextBudgetChoices,
              value: privacy.contextBudget,
              label: l10n.aiWords,
              onChanged: (int v) => update((p) => p.copyWith(contextBudget: v)),
            ),
          ],
        ),
        if (!scopeOnly) ...<Widget>[
          const SizedBox(height: 16),
          SettingsCardGroup(
            title: l10n.aiPrivacyConfirmGroup,
            children: <Widget>[
              SettingsChoiceTile(
                title: l10n.aiPrivacyConfirmGroup,
                child: ExpressiveButtonGroup<AiConfirmMode>(
                  minSegmentWidth: 88,
                  segments: <ButtonSegment<AiConfirmMode>>[
                    ButtonSegment(
                      value: AiConfirmMode.firstTime,
                      label: Text(l10n.aiConfirmFirstTime),
                    ),
                    ButtonSegment(
                      value: AiConfirmMode.multiDiary,
                      label: Text(l10n.aiConfirmMultiDiary),
                    ),
                    ButtonSegment(
                      value: AiConfirmMode.always,
                      label: Text(l10n.aiConfirmAlways),
                    ),
                  ],
                  selected: {privacy.confirm},
                  onSelectionChanged: (Set<AiConfirmMode> value) =>
                      update((p) => p.copyWith(confirm: value.single)),
                ),
              ),
              SettingsSwitchTile(
                title: l10n.aiPrivacyAllowPrivate,
                subtitle: l10n.aiPrivacyAllowPrivateSubtitle,
                value: privacy.allowPrivate,
                onChanged: (bool v) =>
                    update((p) => p.copyWith(allowPrivate: v)),
              ),
              ListTile(
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 4,
                ),
                title: Text(l10n.aiPrivacyResetHosts),
                subtitle: Text(l10n.aiPrivacyResetHostsSubtitle),
                onTap: () async {
                  await updateAiLocalConfig(
                    ref,
                    (c) => c.copyWith(acknowledgedHosts: const <String>{}),
                  );
                  if (!context.mounted) return;
                  await HomeHintVisibilityScope.showTrackedSnackBar(
                    context: context,
                    snackBar: SnackBar(
                      content: Text(l10n.aiPrivacyResetHostsDone),
                    ),
                  );
                },
              ),
            ],
          ),
          const SizedBox(height: 16),
          SettingsCardGroup(
            title: l10n.aiPrivacyRecordsGroup,
            footer: l10n.aiPrivacyRecordsFooter,
            children: <Widget>[
              Consumer(
                builder: (BuildContext context, WidgetRef ref, Widget? child) {
                  final count = ref.watch(aiRecordCountProvider).value ?? 0;
                  final colors = Theme.of(context).colorScheme;
                  return ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 4,
                    ),
                    leading: FaIcon(
                      FontAwesomeIcons.trashCan,
                      size: 16,
                      color: colors.error,
                    ),
                    title: Text(
                      l10n.aiPrivacyClearRecords,
                      style: TextStyle(color: colors.error),
                    ),
                    subtitle: Text(l10n.aiPrivacyClearRecordsSubtitle(count)),
                    onTap: count == 0
                        ? null
                        : () => _clearRecords(context, ref),
                  );
                },
              ),
            ],
          ),
        ],
      ],
    );
  }

  Future<void> _clearRecords(BuildContext context, WidgetRef ref) async {
    final l10n = context.l10n;
    final confirmed = await confirmAiAction(
      context,
      title: l10n.aiPrivacyClearRecordsTitle,
      content: l10n.aiPrivacyClearRecordsBody,
      action: l10n.aiPrivacyClearRecords,
      destructive: true,
    );
    if (!confirmed) return;
    await ref.read(appDatabaseProvider).clearAllAiRecords();
    if (!context.mounted) return;
    await HomeHintVisibilityScope.showTrackedSnackBar(
      context: context,
      snackBar: SnackBar(content: Text(l10n.aiPrivacyClearRecordsDone)),
    );
  }
}

/// 在离散取值之间选择（拖动中只改本地预览，松手才写入）。
class _ChoiceSlider extends StatefulWidget {
  const _ChoiceSlider({
    required this.title,
    this.subtitle,
    required this.choices,
    required this.value,
    required this.label,
    required this.onChanged,
  });

  final String title;
  final String? subtitle;
  final List<int> choices;
  final int value;
  final String Function(int value) label;
  final ValueChanged<int> onChanged;

  @override
  State<_ChoiceSlider> createState() => _ChoiceSliderState();
}

class _ChoiceSliderState extends State<_ChoiceSlider> {
  double? _dragging;

  @override
  Widget build(BuildContext context) {
    final index = widget.choices.indexOf(widget.value);
    return SettingsSliderTile(
      title: widget.title,
      subtitle: widget.subtitle,
      value: _dragging ?? (index < 0 ? 0 : index).toDouble(),
      min: 0,
      max: (widget.choices.length - 1).toDouble(),
      divisions: widget.choices.length - 1,
      valueLabel: (double v) => widget.label(widget.choices[v.round()]),
      onChanged: (double v) => setState(() => _dragging = v),
      onChangeEnd: (double v) {
        setState(() => _dragging = null);
        widget.onChanged(widget.choices[v.round()]);
      },
    );
  }
}

/// 多选面板：[options] 为 值 → 显示名；返回新的选中集合，关掉为 null。
///
/// 给了 [notebookRows]（日记本，值为业务 id）时按树序缩进列出，有子本的行
/// 可收起 / 展开（`NotebookFoldableRows`，与管理页共用收起状态），已选的本子
/// 所在的上级打开时按展开排。
Future<Set<String>?> _showMultiPicker(
  BuildContext context, {
  required String title,
  required Map<String, String> options,
  required Set<String> selected,
  List<NotebookTreeRow>? notebookRows,
}) {
  return showAppModalBottomSheet<Set<String>>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    constraints: const BoxConstraints(maxWidth: 640),
    builder: (BuildContext sheetContext) => _MultiPicker(
      title: title,
      options: options,
      initial: selected,
      notebookRows: notebookRows,
    ),
  );
}

class _MultiPicker extends StatefulWidget {
  const _MultiPicker({
    required this.title,
    required this.options,
    required this.initial,
    this.notebookRows,
  });

  final String title;
  final Map<String, String> options;
  final Set<String> initial;
  final List<NotebookTreeRow>? notebookRows;

  @override
  State<_MultiPicker> createState() => _MultiPickerState();
}

class _MultiPickerState extends State<_MultiPicker> {
  late final Set<String> _selected = {...widget.initial};

  void _flip(String value) => setState(() {
    if (!_selected.remove(value)) _selected.add(value);
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final notebookRows = widget.notebookRows;
    final theme = Theme.of(context);
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.8,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
            child: Text(
              widget.title,
              style: theme.textTheme.titleLarge?.copyWith(
                fontSize: 20,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          Flexible(
            child: widget.options.isEmpty
                ? Padding(
                    padding: const EdgeInsets.all(32),
                    child: Text(
                      l10n.aiPrivacyPickEmpty,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  )
                : ListView(
                    shrinkWrap: true,
                    children: <Widget>[
                      if (notebookRows != null)
                        LayoutBuilder(
                          builder:
                              (
                                BuildContext context,
                                BoxConstraints constraints,
                              ) {
                                final maxIndent = notebookMaxRowIndent(
                                  notebookRows,
                                );
                                return NotebookFoldableRows(
                                  rows: notebookRows,
                                  reveal: widget.initial,
                                  itemBuilder: (context, row, toggle) =>
                                      _NotebookCheckTile(
                                        key: ValueKey<String>(
                                          'ai_privacy_notebook_${row.notebook.id}',
                                        ),
                                        row: row,
                                        toggle: toggle,
                                        availableWidth: constraints.maxWidth,
                                        maxIndent: maxIndent,
                                        checked: _selected.contains(
                                          row.notebook.id,
                                        ),
                                        onChanged: () => _flip(row.notebook.id),
                                      ),
                                );
                              },
                        )
                      else
                        for (final entry in widget.options.entries)
                          CheckboxListTile(
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 24,
                            ),
                            value: _selected.contains(entry.key),
                            title: Text(entry.value),
                            onChanged: (_) => _flip(entry.key),
                          ),
                    ],
                  ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
            child: FilledButton(
              onPressed: () => Navigator.of(context).pop(_selected),
              child: Text(l10n.commonConfirm),
            ),
          ),
        ],
      ),
    );
  }
}

/// 排除日记本面板的一行：按层缩进的名称，行尾为展开 / 收起（有列出来的
/// 子本时）与勾选框；点整行切换勾选。
class _NotebookCheckTile extends StatelessWidget {
  const _NotebookCheckTile({
    super.key,
    required this.row,
    required this.toggle,
    required this.availableWidth,
    required this.maxIndent,
    required this.checked,
    required this.onChanged,
  });

  final NotebookTreeRow row;
  final NotebookRowToggle? toggle;
  final double availableWidth;
  final int maxIndent;
  final bool checked;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final toggle = this.toggle;
    return ListTile(
      contentPadding: EdgeInsetsDirectional.only(
        start:
            24 +
            notebookTreeIndentWidth(
              row.indent,
              availableWidth: availableWidth,
              reservedWidth: 196,
              maxIndentInList: maxIndent,
            ),
        end: 12,
      ),
      title: Text(row.notebook.name),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (toggle != null)
            NotebookTreeToggleButton(toggle: toggle, compact: true),
          Checkbox(value: checked, onChanged: (_) => onChanged()),
        ],
      ),
      onTap: onChanged,
    );
  }
}
