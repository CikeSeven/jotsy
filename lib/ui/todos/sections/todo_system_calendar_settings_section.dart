import 'dart:async';

import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../core/services/app_platform.dart';
import '../../../core/services/todo_reminders/todo_system_calendar_gateway.dart';
import '../../../core/services/todo_reminders/todo_system_calendar_settings.dart';
import '../../settings/widgets/settings_card_group.dart';
import '../../settings/widgets/settings_nav_tile.dart';
import '../../settings/widgets/settings_option_tiles.dart';
import '../../settings/widgets/settings_reveal.dart';
import '../controllers/todo_system_calendar_controller.dart';
import '../providers/todo_system_calendar_providers.dart';
import '../widgets/todo_calendar_picker_sheet.dart';
import '../widgets/todo_sheet.dart';

/// 待办提醒分组里的“本地日历提醒”子区块：
/// - Android / iOS / macOS：原生联动开关 + 权限状态 + 写入日历选择 + 同步天数 +
///   打卡开关 + 立即同步；
/// - Windows / Linux：桌面替代“导出提醒日程到系统日历（.ics）”。
class TodoSystemCalendarSettingsSection extends StatelessWidget {
  const TodoSystemCalendarSettingsSection({
    super.key,
    required this.settings,
    required this.systemStatus,
    required this.syncState,
    required this.enabled,
    required this.onToggle,
    required this.onFixPermission,
    required this.onSaveSettings,
    required this.onCreateDedicatedCalendar,
    required this.onSyncNow,
    required this.onExportIcs,
  });

  final TodoSystemCalendarSettings settings;
  final TodoSystemCalendarSystemStatus? systemStatus;
  final TodoSystemCalendarSyncState syncState;

  /// 设置服务就绪时为 true；未就绪时控件禁用。
  final bool enabled;
  final Future<void> Function(bool value) onToggle;
  final Future<void> Function() onFixPermission;
  final Future<void> Function(TodoSystemCalendarSettings next) onSaveSettings;
  final Future<void> Function() onCreateDedicatedCalendar;
  final Future<void> Function() onSyncNow;
  final Future<void> Function() onExportIcs;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    if (AppPlatform.supportsCalendarIcsExport) {
      return SettingsNavTile(
        icon: FontAwesomeIcons.calendarPlus,
        title: l10n.todoSettingsCalendarExportIcs,
        subtitle: l10n.todoSettingsCalendarExportIcsSubtitle,
        onTap: enabled ? () => unawaited(onExportIcs()) : null,
      );
    }
    if (!AppPlatform.supportsSystemCalendarSync) {
      return const SizedBox.shrink();
    }

    final scheme = Theme.of(context).colorScheme;
    final permission = systemStatus?.permission;
    final needsPermissionFix = permission != null && !permission.isGranted;

    Future<void> pickTargetCalendar() async {
      final calendars =
          systemStatus?.calendars ?? const <SystemCalendarAccount>[];
      final choice = await showTodoCalendarPickerSheet(
        context,
        calendars: calendars,
        selectedCalendarId: settings.calendarId,
      );
      if (choice == null) return;
      switch (choice) {
        case TodoCalendarPickerAuto():
          await onSaveSettings(settings.copyWith(clearCalendar: true));
        case TodoCalendarPickerSelected(:final account):
          await onSaveSettings(
            settings.copyWith(
              calendarId: account.id,
              calendarName: account.name,
            ),
          );
        case TodoCalendarPickerCreateDedicated():
          await onCreateDedicatedCalendar();
      }
    }

    Future<void> pickHorizon() async {
      final days = await showTodoSheet<int>(
        context: context,
        builder: (BuildContext sheetContext) => TodoSheetBody(
          title: l10n.todoSettingsCalendarHorizon,
          children: <Widget>[
            for (final choice in TodoSystemCalendarSettings.horizonChoices)
              TodoSheetOption(
                icon: FontAwesomeIcons.calendarWeek,
                label: l10n.todoSettingsCalendarHorizonDays(choice),
                selected: choice == settings.horizonDays,
                onTap: () => Navigator.of(sheetContext).pop(choice),
              ),
          ],
        ),
      );
      if (days == null) return;
      await onSaveSettings(settings.copyWith(horizonDays: days));
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        SettingsSwitchTile(
          title: l10n.todoSettingsCalendarSync,
          subtitle: l10n.todoSettingsCalendarSyncSubtitle(settings.horizonDays),
          value: settings.enabled,
          onChanged: enabled
              ? (bool value) => unawaited(onToggle(value))
              : null,
        ),
        SettingsReveal(
          visible: settings.enabled,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (needsPermissionFix) ...<Widget>[
                const SettingsCardGroupDivider(),
                SettingsNavTile(
                  icon: FontAwesomeIcons.shieldHalved,
                  title: l10n.todoSettingsCalendarPermission,
                  value: _permissionLabel(l10n, permission),
                  subtitle:
                      permission == SystemCalendarPermissionStatus.writeOnly
                      ? l10n.todoSettingsCalendarPermissionWriteOnlySubtitle
                      : null,
                  subtitleColor: scheme.error,
                  onTap: permission == SystemCalendarPermissionStatus.restricted
                      ? null
                      : () => unawaited(onFixPermission()),
                ),
              ],
              const SettingsCardGroupDivider(),
              SettingsNavTile(
                icon: FontAwesomeIcons.calendarDay,
                title: l10n.todoSettingsCalendarTarget,
                value: _targetCalendarLabel(l10n),
                onTap: enabled && !needsPermissionFix
                    ? () => unawaited(pickTargetCalendar())
                    : needsPermissionFix
                    ? () => unawaited(onFixPermission())
                    : null,
              ),
              const SettingsCardGroupDivider(),
              SettingsNavTile(
                icon: FontAwesomeIcons.calendarWeek,
                title: l10n.todoSettingsCalendarHorizon,
                value: l10n.todoSettingsCalendarHorizonDays(
                  settings.horizonDays,
                ),
                onTap: enabled ? () => unawaited(pickHorizon()) : null,
              ),
              const SettingsCardGroupDivider(),
              SettingsSwitchTile(
                title: l10n.todoSettingsCalendarIncludeHabits,
                value: settings.includeHabits,
                onChanged: enabled
                    ? (bool value) => unawaited(
                        onSaveSettings(settings.copyWith(includeHabits: value)),
                      )
                    : null,
              ),
              const SettingsCardGroupDivider(),
              SettingsNavTile(
                icon: FontAwesomeIcons.arrowsRotate,
                title: l10n.todoSettingsCalendarSyncNow,
                value: _syncStatusLabel(l10n),
                subtitle: _syncErrorLabel(l10n),
                subtitleColor: scheme.error,
                onTap: enabled && !syncState.syncing
                    ? () => unawaited(onSyncNow())
                    : null,
              ),
            ],
          ),
        ),
      ],
    );
  }

  String _permissionLabel(
    AppLocalizations l10n,
    SystemCalendarPermissionStatus status,
  ) {
    return switch (status) {
      SystemCalendarPermissionStatus.granted => l10n.todoSettingsPermissionOn,
      SystemCalendarPermissionStatus.writeOnly =>
        l10n.todoSettingsCalendarPermissionWriteOnly,
      SystemCalendarPermissionStatus.restricted =>
        l10n.todoSettingsCalendarPermissionRestricted,
      SystemCalendarPermissionStatus.denied ||
      SystemCalendarPermissionStatus.permanentlyDenied ||
      SystemCalendarPermissionStatus.unsupported =>
        l10n.todoSettingsPermissionOff,
    };
  }

  String _targetCalendarLabel(AppLocalizations l10n) {
    final calendars =
        systemStatus?.calendars ?? const <SystemCalendarAccount>[];
    final selectedId = settings.calendarId;
    if (selectedId != null) {
      for (final account in calendars) {
        if (account.id == selectedId) return account.name;
      }
      if (settings.calendarName != null && settings.calendarName!.isNotEmpty) {
        return settings.calendarName!;
      }
    }
    final activeName = syncState.lastResult?.calendarName;
    if (activeName != null && activeName.isNotEmpty) {
      return '${l10n.todoSettingsCalendarTargetAuto} · $activeName';
    }
    return l10n.todoSettingsCalendarTargetAuto;
  }

  String? _syncStatusLabel(AppLocalizations l10n) {
    if (syncState.syncing) return l10n.todoSettingsCalendarSyncing;
    final result = syncState.lastResult;
    if (result == null) return null;
    return result.syncedCount == 0
        ? l10n.todoSettingsCalendarSyncedEmpty
        : l10n.todoSettingsCalendarSyncedCount(result.syncedCount);
  }

  String? _syncErrorLabel(AppLocalizations l10n) {
    return switch (syncState.errorCode) {
      'no_writable_calendar' => l10n.todoSettingsCalendarNoWritableError,
      'sync_failed' => l10n.todoSettingsCalendarSyncFailed,
      _ => null,
    };
  }
}
