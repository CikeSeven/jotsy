import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../app_surface/widgets/app_page_backdrop.dart';
import '../../widgets/empty_hint.dart';
import '../../widgets/form_width.dart';
import '../models/settings_search_entry.dart';
import '../widgets/settings_card_group.dart';
import '../widgets/settings_search_tile.dart';

/// 设置搜索结果列表与无结果空态。
///
/// 结果装进设置页统一的 [SettingsCardGroup]（24 圆角分组卡），支持高亮命中词、
/// 面包屑路径、实时状态值与桌面键盘焦点行（[focusedIndex] + [focusedRowKey]）。
class SettingsSearchResults extends StatelessWidget {
  const SettingsSearchResults({
    super.key,
    required this.matches,
    required this.highlightTerms,
    required this.hasCategoryFilter,
    required this.maxWidth,
    required this.bottomInset,
    required this.focusedIndex,
    required this.focusedRowKey,
    required this.onOpenEntry,
    required this.onClearCategory,
  });

  final List<SettingsSearchMatch> matches;
  final List<String> highlightTerms;
  final bool hasCategoryFilter;
  final double maxWidth;
  final double bottomInset;
  final int? focusedIndex;
  final GlobalKey focusedRowKey;
  final ValueChanged<SettingsSearchEntry> onOpenEntry;
  final VoidCallback onClearCategory;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    if (matches.isEmpty) {
      return Center(
        child: SingleChildScrollView(
          padding: EdgeInsets.only(bottom: bottomInset),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              EmptyHint(
                icon: FontAwesomeIcons.magnifyingGlass,
                message: l10n.settingsSearchNoResults,
                detail: l10n.settingsSearchNoResultsDetail,
              ),
              if (hasCategoryFilter) ...<Widget>[
                const SizedBox(height: 8),
                TextButton(
                  key: const ValueKey<String>(
                    'settings_search_clear_category_empty',
                  ),
                  onPressed: onClearCategory,
                  child: Text(l10n.settingsSearchInAllCategories),
                ),
              ],
            ],
          ),
        ),
      );
    }

    final theme = Theme.of(context);
    final gutter = FormWidth.gutter(maxWidth);
    final extra = FormWidth.extra(maxWidth);

    return ListView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: EdgeInsets.only(top: 4, bottom: 24 + bottomInset),
      children: <Widget>[
        Padding(
          padding: EdgeInsetsDirectional.fromSTEB(gutter + 8, 2, gutter + 4, 8),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  l10n.settingsSearchResultCount(matches.length),
                  style: AppPageBackdrop.onBackgroundTextStyle(
                    context,
                    theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ),
              if (hasCategoryFilter)
                TextButton(
                  onPressed: onClearCategory,
                  style: TextButton.styleFrom(
                    foregroundColor: theme.colorScheme.primary,
                    visualDensity: VisualDensity.compact,
                  ),
                  child: Text(l10n.diarySearchClearFilters),
                ),
            ],
          ),
        ),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: extra),
          child: SettingsCardGroup(
            children: <Widget>[
              for (var i = 0; i < matches.length; i++)
                _buildResultRow(matches[i], focused: focusedIndex == i),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildResultRow(SettingsSearchMatch match, {required bool focused}) {
    final tile = SettingsSearchTile(
      key: ValueKey<String>('settings_search_result_${match.entry.id}'),
      entry: match.entry,
      highlightTerms: highlightTerms,
      showBreadcrumb: true,
      matchedSubtitle: match.matchedSubtitle,
      focused: focused,
      onTap: () => onOpenEntry(match.entry),
    );
    if (!focused) return tile;
    return KeyedSubtree(key: focusedRowKey, child: tile);
  }
}
