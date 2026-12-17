import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/l10n/app_languages.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../core/services/app_passcode/app_passcode_store.dart';
import '../../../core/services/app_service.dart';
import '../../lan_sync/models/lan_sync_view_state.dart';
import '../../lan_sync/providers/lan_sync_providers.dart';
import '../../mcp/models/mcp_server_state.dart';
import '../../mcp/providers/mcp_providers.dart';
import '../../storage/providers/storage_providers.dart';
import '../controllers/app_update_controller.dart';
import '../models/settings_search_engine.dart';
import '../models/settings_search_entry.dart';
import '../providers/app_features_provider.dart';
import '../providers/day_start_settings_provider.dart';
import 'app_update_badge.dart';

/// 设置搜索结果行与快捷设置行。
///
/// 视觉沿用 `SettingsNavTile`（36dp 圆角 12 `primaryContainer` 图标方块 +
/// 标题 + 面包屑 / 命中说明副标题 + 行尾实时值或徽章 + `angleRight`）。
/// 桌面方向键移动焦点时以 `secondaryContainer` 淡底 + `secondary` 描边标出
/// （与待办页键盘焦点行一致）。
class SettingsSearchTile extends ConsumerWidget {
  const SettingsSearchTile({
    super.key,
    required this.entry,
    required this.onTap,
    this.highlightTerms = const <String>[],
    this.showBreadcrumb = true,
    this.matchedSubtitle = false,
    this.focused = false,
  });

  final SettingsSearchEntry entry;
  final VoidCallback onTap;
  final List<String> highlightTerms;
  final bool showBreadcrumb;
  final bool matchedSubtitle;
  final bool focused;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final listenable = _liveListenable(ref, entry.liveStatus);
    if (listenable == null) {
      return _buildTile(context, ref);
    }
    return ListenableBuilder(
      listenable: listenable,
      builder: (BuildContext context, Widget? _) => _buildTile(context, ref),
    );
  }

  Listenable? _liveListenable(WidgetRef ref, SettingsSearchLiveStatus kind) {
    switch (kind) {
      case SettingsSearchLiveStatus.language:
        return ref.watch(settingsServiceProvider).asData?.value?.localeNotifier;
      case SettingsSearchLiveStatus.appLock:
        return ref
            .watch(settingsServiceProvider)
            .asData
            ?.value
            ?.appLockEnabledNotifier;
      case SettingsSearchLiveStatus.lanSync:
        return ref.watch(lanSyncControllerProvider).state;
      case SettingsSearchLiveStatus.mcp:
        return ref.watch(mcpServerControllerProvider).state;
      case SettingsSearchLiveStatus.none:
      case SettingsSearchLiveStatus.dayStart:
      case SettingsSearchLiveStatus.storage:
      case SettingsSearchLiveStatus.updateBadge:
        return null;
    }
  }

  Widget _buildTile(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final highlight = SettingsSearchEngine.highlightStyle(colors);
    final status = _resolveLiveStatus(context, ref, entry.liveStatus);

    final subtitleParts = <Widget>[];
    if (showBreadcrumb && entry.breadcrumb.isNotEmpty) {
      subtitleParts.add(
        Text.rich(
          TextSpan(
            children: SettingsSearchEngine.highlightSpans(
              entry.breadcrumbText,
              highlightTerms,
              highlight,
            ),
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      );
    }
    final detail = entry.subtitle;
    if (detail != null &&
        detail.isNotEmpty &&
        (matchedSubtitle || !showBreadcrumb)) {
      subtitleParts.add(
        Text.rich(
          TextSpan(
            children: SettingsSearchEngine.highlightSpans(
              detail,
              highlightTerms,
              highlight,
            ),
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      );
    }

    Widget buildListTile(double? maxValueWidth) => ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
      leading: Container(
        width: 36,
        height: 36,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: colors.primaryContainer.withValues(alpha: 0.7),
          borderRadius: BorderRadius.circular(12),
        ),
        child: FaIcon(entry.icon, size: 16, color: colors.onPrimaryContainer),
      ),
      title: Text.rich(
        TextSpan(
          children: SettingsSearchEngine.highlightSpans(
            entry.title,
            highlightTerms,
            highlight,
          ),
        ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: subtitleParts.isEmpty
          ? null
          : subtitleParts.length == 1
          ? subtitleParts.first
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: subtitleParts,
            ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (status.value case final value?) ...<Widget>[
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: maxValueWidth ?? 130),
              child: Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: status.valueColor ?? colors.onSurfaceVariant,
                ),
              ),
            ),
            const SizedBox(width: 8),
          ],
          if (status.badge case final badge?) ...<Widget>[
            badge,
            const SizedBox(width: 8),
          ],
          FaIcon(
            FontAwesomeIcons.angleRight,
            size: 14,
            color: colors.onSurfaceVariant.withValues(alpha: 0.6),
          ),
        ],
      ),
      onTap: onTap,
    );

    final tile = status.value == null
        ? buildListTile(null)
        : LayoutBuilder(
            builder: (BuildContext context, BoxConstraints constraints) {
              final maxWidth = constraints.hasBoundedWidth
                  ? (constraints.maxWidth * 0.36).clamp(56.0, 200.0)
                  : 130.0;
              return buildListTile(maxWidth);
            },
          );

    if (!focused) return tile;
    final dark = colors.brightness == Brightness.dark;
    // 用独立 Material 承接焦点底色与描边，确保 ListTile 水波纹画在这一层之上，
    // 不被 DecoratedBox 挡住。
    return Material(
      color: colors.secondaryContainer.withValues(alpha: dark ? 0.42 : 0.55),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: colors.secondary.withValues(alpha: dark ? 0.65 : 0.5),
          width: 1.2,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: tile,
    );
  }

  _LiveStatusDisplay _resolveLiveStatus(
    BuildContext context,
    WidgetRef ref,
    SettingsSearchLiveStatus kind,
  ) {
    final l10n = context.l10n;
    final colors = Theme.of(context).colorScheme;
    switch (kind) {
      case SettingsSearchLiveStatus.none:
        return const _LiveStatusDisplay();
      case SettingsSearchLiveStatus.language:
        final settings = ref.watch(settingsServiceProvider).asData?.value;
        if (settings == null) return const _LiveStatusDisplay();
        final code = settings.appLocaleCode;
        final current = appLanguages
            .where((AppLanguage lang) => lang.code == code)
            .firstOrNull;
        return _LiveStatusDisplay(value: current?.nativeName);
      case SettingsSearchLiveStatus.dayStart:
        final dayStart = ref.watch(dayStartSettingsProvider);
        final todosEnabled = ref.watch(
          appFeaturesProvider.select((features) => features.todos),
        );
        final diariesActive = dayStart.isCustom && dayStart.applyToDiaries;
        final todosActive =
            dayStart.isCustom && todosEnabled && dayStart.applyToTodos;
        final value = !dayStart.isCustom || (!diariesActive && !todosActive)
            ? '00:00'
            : '${dayStart.normalizedHour.toString().padLeft(2, '0')}:00';
        return _LiveStatusDisplay(value: value);
      case SettingsSearchLiveStatus.storage:
        final total = ref.watch(storageQuickTotalProvider).value;
        return total == null
            ? const _LiveStatusDisplay()
            : _LiveStatusDisplay(value: l10n.formatByteSize(total));
      case SettingsSearchLiveStatus.lanSync:
        final LanSyncViewState state = ref
            .watch(lanSyncControllerProvider)
            .state
            .value;
        if (state.needsAttention) {
          return _LiveStatusDisplay(
            value: l10n.lanSyncEntrySubtitleAttention,
            valueColor: colors.error,
          );
        }
        return const _LiveStatusDisplay();
      case SettingsSearchLiveStatus.appLock:
        final settings = ref.watch(settingsServiceProvider).asData?.value;
        if (settings == null) return const _LiveStatusDisplay();
        final enabled = settings.appLockEnabledNotifier.value;
        final passcode = ref.watch(
          appPasscodeConfigProvider.select((config) => config.hasPasscode),
        );
        if (enabled) {
          return _LiveStatusDisplay(
            value: passcode
                ? l10n.appLockMethodPasscode
                : l10n.appLockMethodSystem,
          );
        }
        return _LiveStatusDisplay(value: l10n.appLockStatusOff);
      case SettingsSearchLiveStatus.mcp:
        final McpServerState state = ref
            .watch(mcpServerControllerProvider)
            .state
            .value;
        return switch (state.status) {
          McpServerStatus.running => _LiveStatusDisplay(
            value: l10n.mcpEntrySubtitleRunning(
              state.boundPort ?? ref.read(mcpConfigProvider).port,
            ),
            valueColor: colors.primary,
          ),
          McpServerStatus.error => _LiveStatusDisplay(
            value: l10n.mcpEntrySubtitleError,
            valueColor: colors.error,
          ),
          McpServerStatus.starting => _LiveStatusDisplay(
            value: l10n.mcpStatusStarting,
          ),
          McpServerStatus.stopped => _LiveStatusDisplay(
            value: l10n.mcpEntrySubtitleStopped,
          ),
        };
      case SettingsSearchLiveStatus.updateBadge:
        final hasUpdate = ref.watch(
          appUpdateControllerProvider.select((state) => state.hasUpdate),
        );
        return hasUpdate
            ? const _LiveStatusDisplay(badge: AppUpdateBadge())
            : const _LiveStatusDisplay();
    }
  }
}

class _LiveStatusDisplay {
  const _LiveStatusDisplay({this.value, this.valueColor, this.badge});

  final String? value;
  final Color? valueColor;
  final Widget? badge;
}
