import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../core/services/home_widgets/home_widget_content.dart';
import '../../../l10n/app_localizations.dart';
import '../../notebooks/providers/notebook_providers.dart';
import '../../notebooks/sections/notebook_choice_sheet.dart';
import '../../notebooks/viewmodels/notebook_tree.dart';
import '../../notebooks/viewmodels/notebook_tree_rows.dart';
import '../../notebooks/viewmodels/notebook_view.dart';
import '../../settings/widgets/settings_card_group.dart';
import '../../settings/widgets/settings_nav_tile.dart';
import '../../settings/widgets/settings_option_tiles.dart';
import '../../widgets/expressive_button_group.dart';
import 'home_widget_privacy_note.dart';

/// 日记本小组件的内容选项：选择一本普通、非私密、未合上的日记本，以及目标与简介开关。
class HomeWidgetNotebookOptions extends ConsumerWidget {
  const HomeWidgetNotebookOptions({
    super.key,
    required this.content,
    required this.onChanged,
  });

  final NotebookWidgetContent content;
  final ValueChanged<NotebookWidgetContent> onChanged;

  static bool _writable(NotebookView notebook) =>
      notebook.isManual && !notebook.isPrivate && !notebook.isClosed;

  Future<void> _pick(
    BuildContext context,
    NotebookTree? tree,
    String? current,
  ) async {
    final l10n = context.l10n;
    final picked = await showNotebookChoiceSheet(
      context,
      title: l10n.homeWidgetNotebookPick,
      rows: tree == null
          ? const <NotebookTreeRow>[]
          : notebookTreeRows(tree, include: _writable),
      selectedId: current,
      lead: NotebookChoiceLead(
        label: l10n.homeWidgetNotebookPickAuto,
        icon: FontAwesomeIcons.book,
      ),
      leadSelected: current == null,
      iconOf: (NotebookView nb) => nb.icon.data,
    );
    if (picked == null) return;
    onChanged(content.copyWith(notebookId: () => picked.notebookId));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final tree = ref.watch(notebookTreeProvider);
    final selected = content.notebookId == null
        ? null
        : tree?[content.notebookId!];
    final current = selected != null && _writable(selected) ? selected : null;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: <Widget>[
        SettingsCardGroup(
          children: <Widget>[
            SettingsNavTile(
              icon: current?.icon.data ?? FontAwesomeIcons.book,
              title: l10n.homeWidgetNotebookPick,
              value: current?.name ?? l10n.homeWidgetNotebookPickAuto,
              onTap: () => _pick(context, tree, current?.id),
            ),
            SettingsSwitchTile(
              title: l10n.homeWidgetNotebookShowGoal,
              value: content.showGoal,
              onChanged: (bool value) =>
                  onChanged(content.copyWith(showGoal: value)),
            ),
            SettingsSwitchTile(
              title: l10n.homeWidgetNotebookShowDesc,
              value: content.showDescription,
              onChanged: (bool value) =>
                  onChanged(content.copyWith(showDescription: value)),
            ),
            SettingsChoiceTile(
              title: l10n.homeWidgetNotebookSmallTap,
              child: ExpressiveButtonGroup<NotebookSmallTapAction>(
                minSegmentWidth: 88,
                segments: <ButtonSegment<NotebookSmallTapAction>>[
                  ButtonSegment(
                    value: NotebookSmallTapAction.write,
                    label: Text(l10n.homeWidgetNotebookSmallTapWrite),
                  ),
                  ButtonSegment(
                    value: NotebookSmallTapAction.open,
                    label: Text(l10n.homeWidgetNotebookSmallTapOpen),
                  ),
                ],
                selected: <NotebookSmallTapAction>{content.smallTapAction},
                onSelectionChanged: (Set<NotebookSmallTapAction> value) =>
                    onChanged(content.copyWith(smallTapAction: value.first)),
              ),
            ),
          ],
        ),
        const HomeWidgetPrivacyNote(),
      ],
    );
  }
}
