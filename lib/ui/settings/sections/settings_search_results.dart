import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../app_surface/widgets/app_page_backdrop.dart';
import '../../widgets/empty_hint.dart';
import '../../widgets/form_width.dart';
import '../../widgets/glass/glass_reveal.dart';
import '../models/settings_search_entry.dart';
import '../widgets/settings_card_group.dart';
import '../widgets/settings_search_tile.dart';

/// 设置搜索结果列表与无结果空态。
///
/// 结果装进设置页统一的 [SettingsCardGroup]（24 圆角分组卡），支持高亮命中词、
/// 面包屑路径、实时状态值与桌面键盘焦点行（[focusedIndex] + [focusedRowKey]）。
/// 各自持有独立 [ScrollController]，在 [scrollResetListenable] 触发（搜索词或
/// 分类变更）时立刻归零滚动位置，避免更换条件后停留在旧结果的滚动偏移处。
class SettingsSearchResults extends StatefulWidget {
  const SettingsSearchResults({
    super.key,
    required this.matches,
    required this.highlightTerms,
    required this.hasCategoryFilter,
    required this.maxWidth,
    required this.bottomInset,
    required this.focusedIndex,
    required this.focusedRowKey,
    required this.scrollResetListenable,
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
  final Listenable scrollResetListenable;
  final ValueChanged<SettingsSearchEntry> onOpenEntry;
  final VoidCallback onClearCategory;

  @override
  State<SettingsSearchResults> createState() => _SettingsSearchResultsState();
}

class _SettingsSearchResultsState extends State<SettingsSearchResults> {
  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    widget.scrollResetListenable.addListener(_resetScroll);
  }

  @override
  void didUpdateWidget(covariant SettingsSearchResults oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.scrollResetListenable != widget.scrollResetListenable) {
      oldWidget.scrollResetListenable.removeListener(_resetScroll);
      widget.scrollResetListenable.addListener(_resetScroll);
    }
  }

  @override
  void dispose() {
    widget.scrollResetListenable.removeListener(_resetScroll);
    _scrollController.dispose();
    super.dispose();
  }

  void _resetScroll() {
    if (_scrollController.hasClients && _scrollController.offset > 0) {
      _scrollController.jumpTo(0);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    if (widget.matches.isEmpty) {
      return GlassRevealContent(
        child: Center(
          child: SingleChildScrollView(
            padding: EdgeInsets.only(bottom: widget.bottomInset),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                EmptyHint(
                  icon: FontAwesomeIcons.magnifyingGlass,
                  message: l10n.settingsSearchNoResults,
                  detail: l10n.settingsSearchNoResultsDetail,
                ),
                if (widget.hasCategoryFilter) ...<Widget>[
                  const SizedBox(height: 8),
                  TextButton(
                    key: const ValueKey<String>(
                      'settings_search_clear_category_empty',
                    ),
                    onPressed: widget.onClearCategory,
                    child: Text(l10n.settingsSearchInAllCategories),
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    }

    final theme = Theme.of(context);
    final gutter = FormWidth.gutter(widget.maxWidth);
    final extra = FormWidth.extra(widget.maxWidth);

    return ListView(
      controller: _scrollController,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: EdgeInsets.only(top: 4, bottom: 24 + widget.bottomInset),
      children: <Widget>[
        GlassRevealContent(
          child: Padding(
            padding: EdgeInsetsDirectional.fromSTEB(
              gutter + 8,
              2,
              gutter + 4,
              8,
            ),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    l10n.settingsSearchResultCount(widget.matches.length),
                    style: AppPageBackdrop.onBackgroundTextStyle(
                      context,
                      theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ),
                if (widget.hasCategoryFilter)
                  TextButton(
                    onPressed: widget.onClearCategory,
                    style: TextButton.styleFrom(
                      foregroundColor: theme.colorScheme.primary,
                      visualDensity: VisualDensity.compact,
                    ),
                    child: Text(l10n.diarySearchClearFilters),
                  ),
              ],
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: extra),
          child: SettingsCardGroup(
            children: <Widget>[
              for (var i = 0; i < widget.matches.length; i++)
                _buildResultRow(
                  widget.matches[i],
                  focused: widget.focusedIndex == i,
                ),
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
      highlightTerms: widget.highlightTerms,
      showBreadcrumb: true,
      matchedSubtitle: match.matchedSubtitle,
      focused: focused,
      onTap: () => widget.onOpenEntry(match.entry),
    );
    if (!focused) return tile;
    return KeyedSubtree(key: widget.focusedRowKey, child: tile);
  }
}
