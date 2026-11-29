// 对话记录抽屉 / 宽窗口常驻侧栏（重设计版，见设计稿 06）：
//
// - 顶行：“对话记录”标题 + 右侧色调胶囊“＋ 新对话”；
// - 胶囊搜索框（按标题与消息正文匹配）；
// - 可选的“AI 回顾”入口行（回顾模块开启时）；
// - 懒加载 `ListView.builder` 渲染扁平化分组（置顶 / 今天 / 昨天 / 最近 7 天 /
//   最近 30 天 / 按月），每行展示标题、时间与单行最新消息预览（由单次 SQLite
//   窗口查询提供，无 N+1 查询，数百段对话零卡顿）；当前对话高亮并带 ⋮ 菜单，
//   任意行支持长按 / 右键弹出操作菜单；
// - 底部固定分隔线 + “AI 助手设置”。

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:intl/intl.dart';

import '../../../../app/theme/expressive_surfaces.dart';
import '../../../../core/database/app_database.dart';
import '../../../../core/services/app_service.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../app_surface/widgets/app_glass_field.dart';
import '../../../widgets/expressive_menu/expressive_menu_anchor.dart';
import '../../../widgets/expressive_menu/expressive_menu_item.dart';
import '../../../widgets/search_pill_field.dart';
import '../../controllers/ai_chat_flows.dart';
import '../../providers/ai_records_providers.dart';
import '../../viewmodels/ai_citations.dart';

/// 列表里对话的时间：今天写时分，今年写月日，更早写年月日。
String aiConversationTime(AppLocalizations l10n, DateTime time) {
  final now = DateTime.now();
  final locale = l10n.localeName;
  if (time.year != now.year) return DateFormat.yMMMd(locale).format(time);
  if (time.month == now.month && time.day == now.day) {
    return DateFormat.Hm(locale).format(time);
  }
  return DateFormat.MMMd(locale).format(time);
}

enum AiHistoryBucket { pinned, today, yesterday, week, month, older }

/// 一组对话：[month] 只在 [AiHistoryBucket.older] 时有（按月份分）。
class AiHistoryGroup {
  AiHistoryGroup(this.bucket, {this.month});

  final AiHistoryBucket bucket;
  final DateTime? month;
  final List<AiConversationRow> rows = <AiConversationRow>[];
}

/// 按最后活动时间分组（置顶的单独在最前；输入已按置顶、时间排好）。
List<AiHistoryGroup> aiHistoryGroups(
  List<AiConversationRow> rows,
  DateTime now,
) {
  final today = DateTime(now.year, now.month, now.day);
  final groups = <AiHistoryGroup>[];
  for (final row in rows) {
    final time = row.updatedAt;
    final day = DateTime(time.year, time.month, time.day);
    final age = today.difference(day).inDays;
    final bucket = row.pinned
        ? AiHistoryBucket.pinned
        : age <= 0
        ? AiHistoryBucket.today
        : age == 1
        ? AiHistoryBucket.yesterday
        : age < 7
        ? AiHistoryBucket.week
        : age < 30
        ? AiHistoryBucket.month
        : AiHistoryBucket.older;
    final month = bucket == AiHistoryBucket.older
        ? DateTime(time.year, time.month)
        : null;
    final last = groups.lastOrNull;
    if (last != null && last.bucket == bucket && last.month == month) {
      last.rows.add(row);
    } else {
      groups.add(AiHistoryGroup(bucket, month: month)..rows.add(row));
    }
  }
  return groups;
}

sealed class _HistoryItem {
  const _HistoryItem();
}

class _HistoryHeaderItem extends _HistoryItem {
  const _HistoryHeaderItem(this.group);

  final AiHistoryGroup group;
}

class _HistoryRowItem extends _HistoryItem {
  const _HistoryRowItem(this.row);

  final AiConversationRow row;
}

class AiChatHistoryPanel extends ConsumerStatefulWidget {
  const AiChatHistoryPanel({
    super.key,
    required this.currentId,
    required this.onSelect,
    required this.onNewChat,
    required this.onSettings,
    required this.onDeleted,
    required this.onExport,
    this.onRecaps,
  });

  final String? currentId;
  final ValueChanged<String> onSelect;
  final VoidCallback onNewChat;
  final VoidCallback onSettings;

  /// 删掉了一段对话（删的是当前这段时，对话页换成新对话）。
  final ValueChanged<String> onDeleted;

  /// 导出某段对话。
  final ValueChanged<String> onExport;

  /// 打开回顾页；回顾模块关闭时为 null。
  final VoidCallback? onRecaps;

  @override
  ConsumerState<AiChatHistoryPanel> createState() => _AiChatHistoryPanelState();
}

class _AiChatHistoryPanelState extends ConsumerState<AiChatHistoryPanel> {
  final TextEditingController _search = TextEditingController();
  final FocusNode _searchFocus = FocusNode();
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  String _groupLabel(AppLocalizations l10n, AiHistoryGroup group) =>
      switch (group.bucket) {
        AiHistoryBucket.pinned => l10n.aiChatGroupPinned,
        AiHistoryBucket.today => l10n.aiChatGroupToday,
        AiHistoryBucket.yesterday => l10n.aiChatGroupYesterday,
        AiHistoryBucket.week => l10n.aiChatGroupWeek,
        AiHistoryBucket.month => l10n.aiChatGroupMonth,
        AiHistoryBucket.older => DateFormat.yMMM(
          l10n.localeName,
        ).format(group.month!),
      };

  Future<void> _delete(AiConversationRow row) async {
    final deleted = await deleteAiConversation(context, ref, row);
    if (deleted) widget.onDeleted(row.conversationId);
  }

  List<_HistoryItem> _flatten(List<AiHistoryGroup> groups) {
    final items = <_HistoryItem>[];
    for (final group in groups) {
      items.add(_HistoryHeaderItem(group));
      for (final row in group.rows) {
        items.add(_HistoryRowItem(row));
      }
    }
    return items;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final rows = ref.watch(aiConversationsProvider(_query)).value;
    final snippets =
        ref.watch(aiConversationSnippetsProvider).value ??
        const <String, String>{};
    final items = rows == null
        ? const <_HistoryItem>[]
        : _flatten(aiHistoryGroups(rows, DateTime.now()));
    final isLight = theme.brightness == Brightness.light;

    return SafeArea(
      right: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 14, 12),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    l10n.aiChatHistory,
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                FilledButton.tonalIcon(
                  style:
                      (AppGlassField.tonalButtonStyle(context) ??
                              FilledButton.styleFrom())
                          .copyWith(
                            visualDensity: VisualDensity.compact,
                            padding: const WidgetStatePropertyAll<EdgeInsets>(
                              EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            ),
                            shape: const WidgetStatePropertyAll<OutlinedBorder>(
                              StadiumBorder(),
                            ),
                            textStyle: WidgetStatePropertyAll<TextStyle?>(
                              theme.textTheme.labelLarge?.copyWith(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                  onPressed: widget.onNewChat,
                  icon: const FaIcon(FontAwesomeIcons.plus, size: 12),
                  label: Text(l10n.aiChatNewChat),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: SearchPillField(
              controller: _search,
              focusNode: _searchFocus,
              hintText: l10n.aiHubSearchChats,
              onChanged: (value) => setState(() => _query = value.trim()),
              onClear: () => setState(() => _query = ''),
              fill: isLight
                  ? ExpressiveSurfaces.cardColor(colors)
                  : colors.surfaceContainerHigh,
              idleOutline: ExpressiveSurfaces.cardBorderColor(colors),
            ),
          ),
          if (widget.onRecaps case final onRecaps?) ...<Widget>[
            const SizedBox(height: 6),
            _PanelLink(
              icon: FontAwesomeIcons.wandMagicSparkles,
              label: l10n.aiRecapTitle,
              onTap: onRecaps,
            ),
          ],
          const SizedBox(height: 4),
          Expanded(
            child: rows == null
                ? const SizedBox.shrink()
                : rows.isEmpty
                ? Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      _query.isEmpty
                          ? l10n.aiChatHistoryEmpty
                          : l10n.aiChatHistoryNoMatch,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(8, 2, 8, 12),
                    addAutomaticKeepAlives: false,
                    itemCount: items.length,
                    itemBuilder: (context, index) {
                      final entry = items[index];
                      switch (entry) {
                        case _HistoryHeaderItem(:final group):
                          return Padding(
                            padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
                            child: Text(
                              _groupLabel(l10n, group),
                              style: theme.textTheme.labelMedium?.copyWith(
                                fontSize: 12,
                                color: colors.onSurfaceVariant,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          );
                        case _HistoryRowItem(:final row):
                          final rawSnippet = snippets[row.conversationId];
                          final cleanSnippet = rawSnippet == null
                              ? null
                              : aiStripCitations(rawSnippet).trim();
                          return _HistoryRow(
                            key: ValueKey<String>(row.conversationId),
                            row: row,
                            snippet: cleanSnippet,
                            selected: row.conversationId == widget.currentId,
                            onTap: () => widget.onSelect(row.conversationId),
                            onRename: () => unawaited(
                              renameAiConversation(context, ref, row),
                            ),
                            onPin: () => unawaited(
                              ref
                                  .read(appDatabaseProvider)
                                  .updateAiConversation(
                                    row.conversationId,
                                    pinned: !row.pinned,
                                  ),
                            ),
                            onExport: () => widget.onExport(row.conversationId),
                            onDelete: () => unawaited(_delete(row)),
                          );
                      }
                    },
                  ),
          ),
          Divider(
            height: 1,
            color: colors.outlineVariant.withValues(alpha: 0.45),
          ),
          _PanelLink(
            icon: FontAwesomeIcons.gear,
            label: l10n.aiChatAssistantSettings,
            onTap: widget.onSettings,
          ),
          const SizedBox(height: 6),
        ],
      ),
    );
  }
}

class _PanelLink extends StatelessWidget {
  const _PanelLink({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final FaIconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
            child: Row(
              children: <Widget>[
                SizedBox(
                  width: 20,
                  child: FaIcon(icon, size: 15, color: colors.primary),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    label,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _HistoryRow extends StatelessWidget {
  const _HistoryRow({
    super.key,
    required this.row,
    required this.snippet,
    required this.selected,
    required this.onTap,
    required this.onRename,
    required this.onPin,
    required this.onExport,
    required this.onDelete,
  });

  final AiConversationRow row;
  final String? snippet;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onRename;
  final VoidCallback onPin;
  final VoidCallback onExport;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final titleColor = selected
        ? colors.onSecondaryContainer
        : colors.onSurface;
    final metaColor = selected
        ? colors.onSecondaryContainer.withValues(alpha: 0.78)
        : colors.onSurfaceVariant;

    return ExpressiveMenuAnchor(
      menuChildren: <Widget>[
        ExpressiveMenuItem(
          leadingIcon: const FaIcon(FontAwesomeIcons.pen),
          onPressed: onRename,
          child: Text(l10n.aiChatRename),
        ),
        ExpressiveMenuItem(
          leadingIcon: const FaIcon(FontAwesomeIcons.thumbtack),
          onPressed: onPin,
          child: Text(row.pinned ? l10n.aiChatUnpin : l10n.aiChatPin),
        ),
        ExpressiveMenuItem(
          leadingIcon: const FaIcon(FontAwesomeIcons.fileExport),
          onPressed: onExport,
          child: Text(l10n.aiChatExport),
        ),
        ExpressiveMenuItem(
          leadingIcon: const FaIcon(FontAwesomeIcons.trashCan),
          destructive: true,
          onPressed: onDelete,
          child: Text(l10n.commonDelete),
        ),
      ],
      builder: (context, menu, _) => GestureDetector(
        onLongPressStart: (details) => menu.openAt(details.globalPosition),
        onSecondaryTapDown: (details) => menu.openAt(details.globalPosition),
        child: Padding(
          padding: const EdgeInsets.only(bottom: 2),
          child: Material(
            color: selected ? colors.secondaryContainer : Colors.transparent,
            borderRadius: BorderRadius.circular(16),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              child: Padding(
                padding: EdgeInsets.fromLTRB(12, 10, selected ? 2 : 12, 10),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: <Widget>[
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Row(
                            children: <Widget>[
                              if (row.pinned) ...<Widget>[
                                FaIcon(
                                  FontAwesomeIcons.thumbtack,
                                  size: 11,
                                  color: colors.primary,
                                ),
                                const SizedBox(width: 6),
                              ],
                              Expanded(
                                child: Text(
                                  row.title.trim().isEmpty
                                      ? l10n.aiChatUntitled
                                      : row.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodyLarge?.copyWith(
                                    fontSize: 14.5,
                                    fontWeight: selected
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                    color: titleColor,
                                    height: 1.25,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                aiConversationTime(l10n, row.updatedAt),
                                style: theme.textTheme.labelSmall?.copyWith(
                                  fontSize: 11.5,
                                  color: metaColor,
                                ),
                              ),
                            ],
                          ),
                          if (snippet != null &&
                              snippet!.isNotEmpty) ...<Widget>[
                            const SizedBox(height: 3),
                            Text(
                              snippet!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(
                                fontSize: 12.5,
                                color: metaColor,
                                height: 1.25,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (selected)
                      IconButton(
                        tooltip: l10n.aiChatMore,
                        visualDensity: VisualDensity.compact,
                        onPressed: menu.open,
                        icon: FaIcon(
                          FontAwesomeIcons.ellipsisVertical,
                          size: 14,
                          color: colors.onSecondaryContainer,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
