// 设置搜索项目录总入口：定义平台能力快照并汇总五个语义分组的可搜索设置项。
//
// 输入：当前界面的 [AppLocalizations]、功能开关 [AppFeatures] 与平台能力快照
// [SettingsSearchPlatformCaps]（默认取自 `AppPlatform`，测试可注入）。
// 输出：当前平台与当前功能开关下全部可达的设置搜索条目列表（纯函数、无副作用）。

import 'package:flutter/foundation.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../core/services/app_features.dart';
import '../../../core/services/app_platform.dart';
import '../models/settings_search_entry.dart';
import 'settings_search_catalog_data.dart';
import 'settings_search_catalog_general.dart';
import 'settings_search_catalog_more.dart';
import 'settings_search_catalog_organize.dart';
import 'settings_search_catalog_writing.dart';

/// 平台能力快照：封装目录所需的 `AppPlatform` 门控，便于纯函数测试不同平台组合。
@immutable
class SettingsSearchPlatformCaps {
  const SettingsSearchPlatformCaps({
    required this.isDesktop,
    required this.isAndroid,
    required this.supportsHomeWidgets,
    required this.supportsLanSync,
    required this.supportsMcp,
    required this.supportsAutoLocation,
    required this.supportsReminders,
    required this.supportsSystemCalendarSync,
    required this.supportsCalendarIcsExport,
    required this.supportsNotificationVisibility,
    required this.supportsCustomDataDirectory,
    required this.supportsMediaCompression,
    required this.supportsDeviceAuth,
    required this.supportsBiometricOnly,
    required this.supportsScreenOffLock,
    required this.supportsIdleLock,
    required this.supportsSecureScreen,
  });

  factory SettingsSearchPlatformCaps.current() => SettingsSearchPlatformCaps(
    isDesktop: AppPlatform.isDesktop,
    isAndroid: AppPlatform.isAndroid,
    supportsHomeWidgets: AppPlatform.supportsHomeWidgets,
    supportsLanSync: AppPlatform.supportsLanSync,
    supportsMcp: AppPlatform.supportsMcp,
    supportsAutoLocation: AppPlatform.supportsAutoLocation,
    supportsReminders: AppPlatform.supportsReminders,
    supportsSystemCalendarSync: AppPlatform.supportsSystemCalendarSync,
    supportsCalendarIcsExport: AppPlatform.supportsCalendarIcsExport,
    supportsNotificationVisibility: AppPlatform.supportsNotificationVisibility,
    supportsCustomDataDirectory: AppPlatform.supportsCustomDataDirectory,
    supportsMediaCompression: AppPlatform.supportsMediaCompression,
    supportsDeviceAuth: AppPlatform.supportsDeviceAuth,
    supportsBiometricOnly: AppPlatform.supportsBiometricOnly,
    supportsScreenOffLock: AppPlatform.supportsScreenOffLock,
    supportsIdleLock: AppPlatform.supportsIdleLock,
    supportsSecureScreen: AppPlatform.supportsSecureScreen,
  );

  final bool isDesktop;
  final bool isAndroid;
  final bool supportsHomeWidgets;
  final bool supportsLanSync;
  final bool supportsMcp;
  final bool supportsAutoLocation;
  final bool supportsReminders;
  final bool supportsSystemCalendarSync;
  final bool supportsCalendarIcsExport;
  final bool supportsNotificationVisibility;
  final bool supportsCustomDataDirectory;
  final bool supportsMediaCompression;
  final bool supportsDeviceAuth;
  final bool supportsBiometricOnly;
  final bool supportsScreenOffLock;
  final bool supportsIdleLock;
  final bool supportsSecureScreen;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SettingsSearchPlatformCaps &&
          isDesktop == other.isDesktop &&
          isAndroid == other.isAndroid &&
          supportsHomeWidgets == other.supportsHomeWidgets &&
          supportsLanSync == other.supportsLanSync &&
          supportsMcp == other.supportsMcp &&
          supportsAutoLocation == other.supportsAutoLocation &&
          supportsReminders == other.supportsReminders &&
          supportsSystemCalendarSync == other.supportsSystemCalendarSync &&
          supportsCalendarIcsExport == other.supportsCalendarIcsExport &&
          supportsNotificationVisibility ==
              other.supportsNotificationVisibility &&
          supportsCustomDataDirectory == other.supportsCustomDataDirectory &&
          supportsMediaCompression == other.supportsMediaCompression &&
          supportsDeviceAuth == other.supportsDeviceAuth &&
          supportsBiometricOnly == other.supportsBiometricOnly &&
          supportsScreenOffLock == other.supportsScreenOffLock &&
          supportsIdleLock == other.supportsIdleLock &&
          supportsSecureScreen == other.supportsSecureScreen;

  @override
  int get hashCode => Object.hashAll(<Object>[
    isDesktop,
    isAndroid,
    supportsHomeWidgets,
    supportsLanSync,
    supportsMcp,
    supportsAutoLocation,
    supportsReminders,
    supportsSystemCalendarSync,
    supportsCalendarIcsExport,
    supportsNotificationVisibility,
    supportsCustomDataDirectory,
    supportsMediaCompression,
    supportsDeviceAuth,
    supportsBiometricOnly,
    supportsScreenOffLock,
    supportsIdleLock,
    supportsSecureScreen,
  ]);
}

/// 构建当前语言、功能开关与平台下全部可搜索的设置项。
List<SettingsSearchEntry> buildSettingsSearchCatalog({
  required AppLocalizations l10n,
  required AppFeatures features,
  SettingsSearchPlatformCaps? platform,
}) {
  final caps = platform ?? SettingsSearchPlatformCaps.current();
  return <SettingsSearchEntry>[
    ...buildSettingsSearchGeneralEntries(l10n, features, caps),
    ...buildSettingsSearchWritingEntries(l10n, features, caps),
    ...buildSettingsSearchOrganizeEntries(l10n, features, caps),
    ...buildSettingsSearchDataSecurityEntries(l10n, features, caps),
    ...buildSettingsSearchMoreEntries(l10n, features, caps),
  ];
}
