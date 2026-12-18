// 设置搜索项目录：“整理”分组（标签管理、心情符号、日记本、待办设置与回收站）。

import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../core/services/app_features.dart';
import '../models/settings_search_entry.dart';
import '../models/settings_spotlight_ids.dart';
import 'settings_search_catalog.dart';

List<SettingsSearchEntry> buildSettingsSearchOrganizeEntries(
  AppLocalizations l10n,
  AppFeatures features,
  SettingsSearchPlatformCaps caps,
) {
  final organize = l10n.settingsGroupOrganize;
  final todoTitle = l10n.todoSettingsTitle;

  return <SettingsSearchEntry>[
    SettingsSearchEntry(
      id: 'tag_management',
      category: SettingsSearchCategory.organize,
      icon: FontAwesomeIcons.tags,
      title: l10n.settingsTagManagement,
      breadcrumb: <String>[organize],
      destination: const SettingsSearchDestination(
        SettingsSearchDestinationKind.tagManagement,
      ),
      isTopLevel: true,
    ),
    SettingsSearchEntry(
      id: 'tag_filter_memory',
      category: SettingsSearchCategory.organize,
      icon: FontAwesomeIcons.filter,
      title: l10n.settingsTagMemory,
      breadcrumb: <String>[organize, l10n.settingsTagManagement],
      subtitle: l10n.settingsTagMemorySubtitle,
      destination: const SettingsSearchDestination(
        SettingsSearchDestinationKind.tagManagement,
        spotlightId: SettingsSpotlightIds.tagFilterMemory,
      ),
    ),
    SettingsSearchEntry(
      id: 'mood_options',
      category: SettingsSearchCategory.organize,
      icon: FontAwesomeIcons.faceSmile,
      title: l10n.settingsMoodOptionsTitle,
      breadcrumb: <String>[organize],
      subtitle: l10n.settingsMoodOptionsColorsHint,
      destination: const SettingsSearchDestination(
        SettingsSearchDestinationKind.moodOptions,
      ),
      isTopLevel: true,
    ),
    if (features.notebooks)
      SettingsSearchEntry(
        id: 'notebooks',
        category: SettingsSearchCategory.organize,
        icon: FontAwesomeIcons.book,
        title: l10n.notebookTitle,
        breadcrumb: <String>[organize],
        destination: const SettingsSearchDestination(
          SettingsSearchDestinationKind.notebooks,
        ),
        isTopLevel: true,
      ),
    if (features.todos) ...<SettingsSearchEntry>[
      SettingsSearchEntry(
        id: 'todo_settings',
        category: SettingsSearchCategory.organize,
        icon: FontAwesomeIcons.squareCheck,
        title: todoTitle,
        breadcrumb: <String>[organize],
        subtitle:
            '${l10n.todoSettingsDisplayGroup} · ${l10n.todoSettingsRemindersGroup}',
        destination: const SettingsSearchDestination(
          SettingsSearchDestinationKind.todoSettings,
        ),
        isTopLevel: true,
      ),
      SettingsSearchEntry(
        id: 'todo_show_completed',
        category: SettingsSearchCategory.organize,
        icon: FontAwesomeIcons.circleCheck,
        title: l10n.todoShowCompleted,
        breadcrumb: <String>[organize, todoTitle],
        destination: const SettingsSearchDestination(
          SettingsSearchDestinationKind.todoSettings,
          spotlightId: SettingsSpotlightIds.todoShowCompleted,
        ),
      ),
      SettingsSearchEntry(
        id: 'todo_default_view',
        category: SettingsSearchCategory.organize,
        icon: FontAwesomeIcons.solidSun,
        title: l10n.todoSettingsDefaultView,
        breadcrumb: <String>[organize, todoTitle],
        destination: const SettingsSearchDestination(
          SettingsSearchDestinationKind.todoSettings,
          spotlightId: SettingsSpotlightIds.todoDefaultView,
        ),
      ),
      SettingsSearchEntry(
        id: 'todo_repeat_lead',
        category: SettingsSearchCategory.organize,
        icon: FontAwesomeIcons.eye,
        title: l10n.todoSettingsRepeatLead,
        breadcrumb: <String>[organize, todoTitle],
        subtitle: l10n.todoSettingsRepeatLeadHint,
        destination: const SettingsSearchDestination(
          SettingsSearchDestinationKind.todoSettings,
          spotlightId: SettingsSpotlightIds.todoRepeatLead,
        ),
      ),
      SettingsSearchEntry(
        id: 'todo_default_list',
        category: SettingsSearchCategory.organize,
        icon: FontAwesomeIcons.inbox,
        title: l10n.todoSettingsDefaultList,
        breadcrumb: <String>[organize, todoTitle],
        destination: const SettingsSearchDestination(
          SettingsSearchDestinationKind.todoSettings,
          spotlightId: SettingsSpotlightIds.todoDefaultList,
        ),
      ),
      SettingsSearchEntry(
        id: 'todo_smart_parse',
        category: SettingsSearchCategory.organize,
        icon: FontAwesomeIcons.wandMagicSparkles,
        title: l10n.todoSettingsSmartParse,
        breadcrumb: <String>[organize, todoTitle],
        subtitle: l10n.todoSettingsSmartParseSubtitle,
        destination: const SettingsSearchDestination(
          SettingsSearchDestinationKind.todoSettings,
          spotlightId: SettingsSpotlightIds.todoSmartParse,
        ),
      ),
      if (!caps.isDesktop)
        SettingsSearchEntry(
          id: 'todo_swipe_actions',
          category: SettingsSearchCategory.organize,
          icon: FontAwesomeIcons.arrowsLeftRight,
          title:
              '${l10n.todoSettingsSwipeLeft} / ${l10n.todoSettingsSwipeRight}',
          breadcrumb: <String>[organize, todoTitle],
          destination: const SettingsSearchDestination(
            SettingsSearchDestinationKind.todoSettings,
            spotlightId: SettingsSpotlightIds.todoSwipeActions,
          ),
        ),
      if (caps.supportsReminders) ...<SettingsSearchEntry>[
        SettingsSearchEntry(
          id: 'todo_reminders',
          category: SettingsSearchCategory.organize,
          icon: FontAwesomeIcons.bell,
          title: l10n.todoSettingsRemindersGroup,
          breadcrumb: <String>[organize, todoTitle],
          subtitle:
              '${l10n.todoSettingsAllDayTime} · ${l10n.todoSettingsSnooze}',
          keywords: <String>[
            l10n.todoSettingsPermission,
            if (caps.isAndroid) l10n.todoSettingsReliability,
          ],
          destination: const SettingsSearchDestination(
            SettingsSearchDestinationKind.todoSettings,
            spotlightId: SettingsSpotlightIds.todoReminders,
          ),
        ),
        SettingsSearchEntry(
          id: 'todo_digest',
          category: SettingsSearchCategory.organize,
          icon: FontAwesomeIcons.sun,
          title: l10n.todoSettingsDigest,
          breadcrumb: <String>[
            organize,
            todoTitle,
            l10n.todoSettingsRemindersGroup,
          ],
          subtitle: l10n.todoSettingsDigestSubtitle,
          keywords: <String>[l10n.todoSettingsDigestTime],
          destination: const SettingsSearchDestination(
            SettingsSearchDestinationKind.todoSettings,
            spotlightId: SettingsSpotlightIds.todoDigest,
          ),
        ),
        if (caps.supportsSystemCalendarSync)
          SettingsSearchEntry(
            id: 'todo_system_calendar',
            category: SettingsSearchCategory.organize,
            icon: FontAwesomeIcons.calendarCheck,
            title: l10n.todoSettingsCalendarSync,
            breadcrumb: <String>[
              organize,
              todoTitle,
              l10n.todoSettingsRemindersGroup,
            ],
            keywords: <String>[
              l10n.todoSettingsCalendarTarget,
              l10n.todoSettingsCalendarHorizon,
            ],
            destination: const SettingsSearchDestination(
              SettingsSearchDestinationKind.todoSettings,
              spotlightId: SettingsSpotlightIds.todoSystemCalendar,
            ),
          )
        else if (caps.supportsCalendarIcsExport)
          SettingsSearchEntry(
            id: 'todo_calendar_ics',
            category: SettingsSearchCategory.organize,
            icon: FontAwesomeIcons.calendarPlus,
            title: l10n.todoSettingsCalendarExportIcs,
            breadcrumb: <String>[
              organize,
              todoTitle,
              l10n.todoSettingsRemindersGroup,
            ],
            subtitle: l10n.todoSettingsCalendarExportIcsSubtitle,
            keywords: const <String>['ics', 'iCalendar'],
            destination: const SettingsSearchDestination(
              SettingsSearchDestinationKind.todoSettings,
              spotlightId: SettingsSpotlightIds.todoSystemCalendar,
            ),
          ),
        if (caps.supportsNotificationVisibility)
          SettingsSearchEntry(
            id: 'todo_hide_content',
            category: SettingsSearchCategory.organize,
            icon: FontAwesomeIcons.eyeSlash,
            title: l10n.todoSettingsHideContent,
            breadcrumb: <String>[
              organize,
              todoTitle,
              l10n.todoSettingsRemindersGroup,
            ],
            destination: const SettingsSearchDestination(
              SettingsSearchDestinationKind.todoSettings,
              spotlightId: SettingsSpotlightIds.todoHideContent,
            ),
          ),
      ],
      if (features.todoFocusEnabled)
        SettingsSearchEntry(
          id: 'todo_focus_settings',
          category: SettingsSearchCategory.organize,
          icon: FontAwesomeIcons.stopwatch,
          title: l10n.todoSettingsFocusGroup,
          breadcrumb: <String>[organize, todoTitle],
          subtitle:
              '${l10n.todoSettingsFocusLength} · ${l10n.todoSettingsShortBreak} · ${l10n.todoSettingsLongBreak}',
          keywords: <String>[l10n.todoSettingsLongBreakEvery],
          destination: const SettingsSearchDestination(
            SettingsSearchDestinationKind.todoSettings,
            spotlightId: SettingsSpotlightIds.todoFocusGroup,
          ),
        ),
      SettingsSearchEntry(
        id: 'todo_achievements',
        category: SettingsSearchCategory.organize,
        icon: FontAwesomeIcons.trophy,
        title: l10n.todoAchievementsTitle,
        breadcrumb: <String>[organize, todoTitle],
        subtitle: l10n.todoMilestonePopupTitle,
        destination: const SettingsSearchDestination(
          SettingsSearchDestinationKind.todoAchievements,
        ),
      ),
      SettingsSearchEntry(
        id: 'todo_lists',
        category: SettingsSearchCategory.organize,
        icon: FontAwesomeIcons.listCheck,
        title: l10n.todoListManage,
        breadcrumb: <String>[organize, todoTitle],
        destination: const SettingsSearchDestination(
          SettingsSearchDestinationKind.todoLists,
        ),
      ),
    ],
    SettingsSearchEntry(
      id: 'recycle_bin',
      category: SettingsSearchCategory.organize,
      icon: FontAwesomeIcons.trashCan,
      title: l10n.settingsRecycleBin,
      breadcrumb: <String>[organize],
      destination: const SettingsSearchDestination(
        SettingsSearchDestinationKind.recycleBin,
      ),
      isTopLevel: true,
    ),
  ];
}
