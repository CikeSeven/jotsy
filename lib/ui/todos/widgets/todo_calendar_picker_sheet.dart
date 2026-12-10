import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../core/services/todo_reminders/todo_system_calendar_gateway.dart';
import 'todo_sheet.dart';

/// 日历选择面板的返回结果：自动选择默认日历、选中某个已有日历、或新建专属日历。
sealed class TodoCalendarPickerChoice {
  const TodoCalendarPickerChoice();
}

final class TodoCalendarPickerAuto extends TodoCalendarPickerChoice {
  const TodoCalendarPickerAuto();
}

final class TodoCalendarPickerSelected extends TodoCalendarPickerChoice {
  const TodoCalendarPickerSelected(this.account);
  final SystemCalendarAccount account;
}

final class TodoCalendarPickerCreateDedicated extends TodoCalendarPickerChoice {
  const TodoCalendarPickerCreateDedicated();
}

/// 展示系统可写日历选择底部面板（仅经 `showTodoSheet` 弹出）。
Future<TodoCalendarPickerChoice?> showTodoCalendarPickerSheet(
  BuildContext context, {
  required List<SystemCalendarAccount> calendars,
  required String? selectedCalendarId,
}) {
  final l10n = context.l10n;
  final scheme = Theme.of(context).colorScheme;
  final hasAppOwned = calendars.any((account) => account.isAppOwned);

  return showTodoSheet<TodoCalendarPickerChoice>(
    context: context,
    builder: (BuildContext sheetContext) => TodoSheetBody(
      title: l10n.todoSettingsCalendarTarget,
      children: <Widget>[
        _CalendarOptionTile(
          leading: FaIcon(
            FontAwesomeIcons.wandMagicSparkles,
            size: 16,
            color: selectedCalendarId == null
                ? scheme.primary
                : scheme.onSurfaceVariant,
          ),
          title: l10n.todoSettingsCalendarTargetAuto,
          subtitle: l10n.todoSettingsCalendarTargetAutoSubtitle,
          selected: selectedCalendarId == null,
          onTap: () =>
              Navigator.of(sheetContext).pop(const TodoCalendarPickerAuto()),
        ),
        for (final account in calendars)
          _CalendarOptionTile(
            leading: _CalendarColorDot(
              color: account.colorValue != null
                  ? Color(account.colorValue!)
                  : scheme.primary,
            ),
            title: account.name,
            subtitle: _accountSubtitle(l10n, account),
            selected: selectedCalendarId == account.id,
            onTap: () => Navigator.of(
              sheetContext,
            ).pop(TodoCalendarPickerSelected(account)),
          ),
        if (!hasAppOwned)
          _CalendarOptionTile(
            leading: FaIcon(
              FontAwesomeIcons.calendarPlus,
              size: 16,
              color: scheme.primary,
            ),
            title: l10n.todoSettingsCalendarCreateDedicated,
            subtitle: l10n.todoSettingsCalendarCreateDedicatedSubtitle,
            selected: false,
            onTap: () => Navigator.of(
              sheetContext,
            ).pop(const TodoCalendarPickerCreateDedicated()),
          ),
      ],
    ),
  );
}

String? _accountSubtitle(AppLocalizations l10n, SystemCalendarAccount account) {
  final parts = <String>[];
  if (account.isPrimary) {
    parts.add(l10n.todoSettingsCalendarPrimaryTag);
  }
  if (account.accountName.isNotEmpty && account.accountName != account.name) {
    parts.add(account.accountName);
  } else if (account.isLocal) {
    parts.add(l10n.todoSettingsCalendarLocalTag);
  }
  return parts.isEmpty ? null : parts.join(' · ');
}

class _CalendarColorDot extends StatelessWidget {
  const _CalendarColorDot({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: 14,
      height: 14,
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        border: Border.all(
          color: scheme.outlineVariant.withValues(alpha: 0.6),
          width: 1,
        ),
      ),
    );
  }
}

class _CalendarOptionTile extends StatelessWidget {
  const _CalendarOptionTile({
    required this.leading,
    required this.title,
    this.subtitle,
    required this.selected,
    required this.onTap,
  });

  final Widget leading;
  final String title;
  final String? subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListTile(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      leading: SizedBox(width: 24, child: Center(child: leading)),
      title: Text(
        title,
        style: TextStyle(
          color: selected ? scheme.primary : scheme.onSurface,
          fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
        ),
      ),
      subtitle: subtitle == null ? null : Text(subtitle!),
      trailing: selected
          ? FaIcon(FontAwesomeIcons.check, size: 15, color: scheme.primary)
          : null,
      onTap: onTap,
    );
  }
}
