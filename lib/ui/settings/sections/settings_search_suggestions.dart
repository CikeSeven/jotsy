import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../app_surface/widgets/app_page_backdrop.dart';
import '../../widgets/form_width.dart';
import '../../widgets/glass/glass_reveal.dart';
import '../models/settings_search_entry.dart';
import '../widgets/settings_card_group.dart';
import '../widgets/settings_search_chip.dart';
import '../widgets/settings_search_tile.dart';

/// 设置搜索页空闲态（无输入词也未选分类）：
/// 最近搜索胶囊（点按即搜、行尾 × 删除、标题行清空）→ 常用设置快捷卡片
/// （`SettingsCardGroup`）→ 底部一行搜索提示。
class SettingsSearchSuggestions extends StatelessWidget {
  const SettingsSearchSuggestions({
    super.key,
    required this.recent,
    required this.quickEntries,
    required this.maxWidth,
    required this.bottomInset,
    required this.onTapRecent,
    required this.onRemoveRecent,
    required this.onClearRecent,
    required this.onOpenEntry,
  });

  final List<String> recent;
  final List<SettingsSearchEntry> quickEntries;
  final double maxWidth;
  final double bottomInset;
  final ValueChanged<String> onTapRecent;
  final ValueChanged<String> onRemoveRecent;
  final VoidCallback onClearRecent;
  final ValueChanged<SettingsSearchEntry> onOpenEntry;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final gutter = FormWidth.gutter(maxWidth);
    final extra = FormWidth.extra(maxWidth);

    return ListView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: EdgeInsets.only(top: 8, bottom: 24 + bottomInset),
      children: <Widget>[
        if (recent.isNotEmpty) ...<Widget>[
          GlassRevealContent(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: gutter),
                  child: _SuggestionsHeader(
                    icon: FontAwesomeIcons.clockRotateLeft,
                    label: l10n.diarySearchRecentTitle,
                    trailing: TextButton(
                      onPressed: onClearRecent,
                      style: TextButton.styleFrom(
                        foregroundColor: theme.colorScheme.onSurfaceVariant,
                        visualDensity: VisualDensity.compact,
                      ),
                      child: Semantics(
                        label: l10n.diarySearchClearRecent,
                        excludeSemantics: true,
                        child: Text(l10n.autoT0130),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: gutter),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: <Widget>[
                      for (final query in recent)
                        SettingsSearchChip(
                          key: ValueKey<String>(
                            'settings_search_recent_$query',
                          ),
                          label: query,
                          active: false,
                          onTap: () => onTapRecent(query),
                          onRemove: () => onRemoveRecent(query),
                          removeLabel: l10n.diarySearchRecentRemove(query),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
        ],
        if (quickEntries.isNotEmpty) ...<Widget>[
          Padding(
            padding: EdgeInsets.symmetric(horizontal: extra),
            child: SettingsCardGroup(
              title: l10n.settingsSearchCommonTitle,
              children: <Widget>[
                for (final entry in quickEntries)
                  SettingsSearchTile(
                    key: ValueKey<String>('settings_search_quick_${entry.id}'),
                    entry: entry,
                    showBreadcrumb: false,
                    onTap: () => onOpenEntry(entry),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),
        ],
        GlassRevealContent(
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: gutter + 8),
            child: Text(
              l10n.settingsSearchEmptyTip,
              style: AppPageBackdrop.onBackgroundTextStyle(
                context,
                theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  height: 1.45,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _SuggestionsHeader extends StatelessWidget {
  const _SuggestionsHeader({
    required this.icon,
    required this.label,
    this.trailing,
  });

  final FaIconData icon;
  final String label;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final iconStyle = AppPageBackdrop.onBackgroundTextStyle(
      context,
      TextStyle(color: theme.colorScheme.primary),
    );
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 40),
      child: Row(
        children: <Widget>[
          FaIcon(
            icon,
            size: 14,
            color: iconStyle?.color,
            shadows: iconStyle?.shadows,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Semantics(
              header: true,
              child: Text(
                label,
                style: AppPageBackdrop.onBackgroundTextStyle(
                  context,
                  theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}
