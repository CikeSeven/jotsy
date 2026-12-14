import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../core/services/home_widgets/home_widget_content.dart';
import '../../../l10n/app_localizations.dart';
import '../../ai/providers/ai_providers.dart';
import '../../settings/providers/app_features_provider.dart';
import '../../settings/widgets/settings_card_group.dart';
import '../../settings/widgets/settings_option_tiles.dart';
import '../viewmodels/home_widget_native_config.dart';
import '../widgets/home_widget_kind_labels.dart';
import 'home_widget_notebook_choice.dart';

/// 单键快捷小组件（1×1 / 2×1）的内容选项：
/// 选择单个常用动作、写作类动作的目标日记本与章节，以及 2×1 第二行状态文案开关。
class HomeWidgetQuickShortcutOptions extends ConsumerWidget {
  const HomeWidgetQuickShortcutOptions({
    super.key,
    required this.content,
    required this.onChanged,
  });

  final QuickShortcutContent content;
  final ValueChanged<QuickShortcutContent> onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final features = ref.watch(appFeaturesProvider);
    final aiAvailable = ref.watch(aiHubAvailableProvider);
    final choices = <QuickCaptureAction>[
      for (final action in QuickCaptureAction.values)
        if (quickCaptureActionAvailable(
              action,
              features,
              aiHubAvailable: aiAvailable,
            ) ||
            action == content.action)
          action,
    ];
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 4, 10),
          child: Text(
            l10n.homeWidgetShortcutPickAction,
            style: theme.textTheme.titleSmall?.copyWith(
              color: scheme.onSurface,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            for (final action in choices)
              ChoiceChip(
                avatar: FaIcon(
                  quickCaptureActionIcon(action),
                  size: 13,
                  color: action == content.action
                      ? scheme.onSecondaryContainer
                      : scheme.onSurfaceVariant,
                ),
                label: Text(quickCaptureActionName(l10n, action)),
                selected: action == content.action,
                onSelected: (bool selected) {
                  if (!selected) return;
                  onChanged(content.copyWith(action: action));
                },
              ),
          ],
        ),
        const SizedBox(height: 16),
        SettingsCardGroup(
          children: <Widget>[
            if (features.notebooks && content.action.supportsNotebookTarget)
              HomeWidgetNotebookChoice(
                notebookId: content.notebookId,
                chapterId: content.chapterId,
                onChanged: (String? id, String? chapterId) => onChanged(
                  content.copyWith(
                    notebookId: () => id,
                    chapterId: () => chapterId,
                  ),
                ),
              ),
            SettingsSwitchTile(
              title: l10n.homeWidgetShortcutShowStatus,
              value: content.showStatus,
              onChanged: (bool value) =>
                  onChanged(content.copyWith(showStatus: value)),
            ),
          ],
        ),
      ],
    );
  }
}
