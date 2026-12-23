// 设置搜索项目录：“数据与安全”分组（备份恢复、导入导出、存储、局域网同步、应用锁）。

import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../core/services/app_features.dart';
import '../models/settings_search_entry.dart';
import '../models/settings_spotlight_ids.dart';
import 'settings_search_catalog.dart';

List<SettingsSearchEntry> buildSettingsSearchDataSecurityEntries(
  AppLocalizations l10n,
  AppFeatures features,
  SettingsSearchPlatformCaps caps,
) {
  final group = l10n.settingsGroupDataSecurity;
  final dataMgmt = l10n.settingsDataManagement;
  final storage = l10n.storageMgmtTitle;
  final lanSync = l10n.lanSyncTitle;
  final appLock = l10n.settingsAppLockAndPasscode;

  return <SettingsSearchEntry>[
    SettingsSearchEntry(
      id: 'data_management',
      category: SettingsSearchCategory.dataSecurity,
      icon: FontAwesomeIcons.database,
      title: dataMgmt,
      breadcrumb: <String>[group],
      subtitle: l10n.settingsDataManagementSubtitle,
      keywords: <String>[
        l10n.settingsSearchBackupKeywords,
        l10n.settingsSearchExportImportKeywords,
      ],
      destination: const SettingsSearchDestination(
        SettingsSearchDestinationKind.dataManagement,
      ),
      isTopLevel: true,
      quickAccess: true,
    ),
    SettingsSearchEntry(
      id: 'data_export_backup',
      category: SettingsSearchCategory.dataSecurity,
      icon: FontAwesomeIcons.fileExport,
      title: l10n.dataMgmtExport,
      breadcrumb: <String>[group, dataMgmt],
      subtitle: l10n.dataMgmtExportSubtitle,
      keywords: <String>[l10n.settingsSearchBackupKeywords],
      destination: const SettingsSearchDestination(
        SettingsSearchDestinationKind.dataManagement,
        spotlightId: SettingsSpotlightIds.dataExportBackup,
      ),
    ),
    SettingsSearchEntry(
      id: 'data_import_backup',
      category: SettingsSearchCategory.dataSecurity,
      icon: FontAwesomeIcons.fileImport,
      title: l10n.dataMgmtImport,
      breadcrumb: <String>[group, dataMgmt],
      subtitle: l10n.dataMgmtImportSubtitle,
      keywords: <String>[l10n.settingsSearchBackupKeywords],
      destination: const SettingsSearchDestination(
        SettingsSearchDestinationKind.dataManagement,
        spotlightId: SettingsSpotlightIds.dataImportBackup,
      ),
    ),
    SettingsSearchEntry(
      id: 'local_backup',
      category: SettingsSearchCategory.dataSecurity,
      icon: FontAwesomeIcons.hardDrive,
      title: l10n.dataMgmtLocalBackup,
      breadcrumb: <String>[group, dataMgmt],
      subtitle: l10n.dataMgmtLocalBackupSubtitle,
      keywords: <String>[l10n.settingsSearchBackupKeywords],
      destination: const SettingsSearchDestination(
        SettingsSearchDestinationKind.localBackup,
      ),
    ),
    SettingsSearchEntry(
      id: 'cloud_backup',
      category: SettingsSearchCategory.dataSecurity,
      icon: FontAwesomeIcons.cloudArrowUp,
      title: l10n.dataMgmtCloudBackup,
      breadcrumb: <String>[group, dataMgmt],
      subtitle: l10n.dataMgmtCloudBackupSubtitle,
      keywords: <String>[l10n.settingsSearchBackupKeywords],
      destination: const SettingsSearchDestination(
        SettingsSearchDestinationKind.cloudBackup,
      ),
    ),
    SettingsSearchEntry(
      id: 'diary_export',
      category: SettingsSearchCategory.dataSecurity,
      icon: FontAwesomeIcons.bookOpen,
      title: l10n.dataMgmtExportDiaries,
      breadcrumb: <String>[group, dataMgmt],
      subtitle: l10n.dataMgmtExportDiariesSubtitle,
      keywords: <String>[l10n.settingsSearchExportImportKeywords],
      destination: const SettingsSearchDestination(
        SettingsSearchDestinationKind.diaryExport,
      ),
    ),
    SettingsSearchEntry(
      id: 'journal_import',
      category: SettingsSearchCategory.dataSecurity,
      icon: FontAwesomeIcons.rightToBracket,
      title: l10n.dataMgmtImportJournal,
      breadcrumb: <String>[group, dataMgmt],
      subtitle: l10n.dataMgmtImportJournalSubtitle,
      keywords: <String>[l10n.settingsSearchExportImportKeywords],
      destination: const SettingsSearchDestination(
        SettingsSearchDestinationKind.dataManagement,
        spotlightId: SettingsSpotlightIds.dataImportJournal,
      ),
    ),
    SettingsSearchEntry(
      id: 'storage',
      category: SettingsSearchCategory.dataSecurity,
      icon: FontAwesomeIcons.chartPie,
      title: storage,
      breadcrumb: <String>[group],
      keywords: <String>[
        l10n.storageMgmtReclaimable,
        if (caps.supportsMediaCompression) l10n.storageMgmtCompress,
        l10n.storageMgmtSuggestCache,
      ],
      destination: const SettingsSearchDestination(
        SettingsSearchDestinationKind.storage,
      ),
      isTopLevel: true,
      liveStatus: SettingsSearchLiveStatus.storage,
    ),
    if (caps.supportsCustomDataDirectory)
      SettingsSearchEntry(
        id: 'storage_location',
        category: SettingsSearchCategory.dataSecurity,
        icon: FontAwesomeIcons.folderOpen,
        title: l10n.storageLocationTitle,
        breadcrumb: <String>[group, storage],
        subtitle: l10n.storageLocationDescription,
        keywords: <String>[
          l10n.storageLocationChangeButton,
          l10n.storageLocationPortableBadge,
        ],
        destination: const SettingsSearchDestination(
          SettingsSearchDestinationKind.storage,
          spotlightId: SettingsSpotlightIds.storageLocation,
        ),
      ),
    SettingsSearchEntry(
      id: 'storage_media',
      category: SettingsSearchCategory.dataSecurity,
      icon: FontAwesomeIcons.photoFilm,
      title: l10n.storageMgmtAllMedia,
      breadcrumb: <String>[group, storage],
      subtitle:
          '${l10n.storageMgmtCategoryImages} · ${l10n.storageMgmtCategoryVideos} · ${l10n.storageMgmtCategoryAudio}',
      keywords: <String>[
        if (caps.supportsMediaCompression) l10n.storageMgmtCompress,
      ],
      destination: const SettingsSearchDestination(
        SettingsSearchDestinationKind.storageMedia,
      ),
    ),
    SettingsSearchEntry(
      id: 'storage_duplicates',
      category: SettingsSearchCategory.dataSecurity,
      icon: FontAwesomeIcons.clone,
      title: l10n.storageMgmtSuggestDuplicates,
      breadcrumb: <String>[group, storage],
      subtitle: l10n.storageMgmtMerge,
      destination: const SettingsSearchDestination(
        SettingsSearchDestinationKind.storageDuplicates,
      ),
    ),
    if (caps.supportsLanSync) ...<SettingsSearchEntry>[
      SettingsSearchEntry(
        id: 'lan_sync',
        category: SettingsSearchCategory.dataSecurity,
        icon: FontAwesomeIcons.wifi,
        title: lanSync,
        breadcrumb: <String>[group],
        keywords: <String>[l10n.settingsSearchSyncKeywords],
        destination: const SettingsSearchDestination(
          SettingsSearchDestinationKind.lanSync,
        ),
        isTopLevel: true,
        liveStatus: SettingsSearchLiveStatus.lanSync,
      ),
      SettingsSearchEntry(
        id: 'lan_sync_options',
        category: SettingsSearchCategory.dataSecurity,
        icon: FontAwesomeIcons.arrowsRotate,
        title: l10n.lanSyncSectionOptions,
        breadcrumb: <String>[group, lanSync],
        subtitle: [
          if (caps.supportsLanSyncDiscovery) l10n.lanSyncAutoSync,
          if (caps.supportsLanSyncBackground) l10n.lanSyncBackgroundSync,
          l10n.lanSyncSyncSettings,
        ].join(' · '),
        keywords: <String>[l10n.settingsSearchSyncKeywords],
        destination: const SettingsSearchDestination(
          SettingsSearchDestinationKind.lanSync,
          spotlightId: SettingsSpotlightIds.lanSyncOptions,
        ),
      ),
    ],
    SettingsSearchEntry(
      id: 'app_lock',
      category: SettingsSearchCategory.dataSecurity,
      icon: FontAwesomeIcons.lock,
      title: appLock,
      breadcrumb: <String>[group],
      keywords: <String>[
        l10n.settingsAppLock,
        l10n.settingsSearchSecurityKeywords,
        if (caps.supportsBiometricOnly) l10n.settingsSearchBiometricKeywords,
        if (caps.supportsSecureScreen) l10n.settingsSearchSecureScreenKeywords,
      ],
      destination: const SettingsSearchDestination(
        SettingsSearchDestinationKind.appLock,
      ),
      isTopLevel: true,
      quickAccess: true,
      liveStatus: SettingsSearchLiveStatus.appLock,
    ),
    SettingsSearchEntry(
      id: 'app_lock_triggers',
      category: SettingsSearchCategory.dataSecurity,
      icon: FontAwesomeIcons.clock,
      title: l10n.appLockAfterLeaving,
      breadcrumb: <String>[group, appLock],
      subtitle: l10n.appLockAutoPrompt,
      keywords: <String>[
        if (caps.supportsScreenOffLock) l10n.appLockOnScreenOff,
        if (caps.supportsIdleLock) l10n.appLockWhenIdle,
        l10n.settingsSearchSecurityKeywords,
      ],
      destination: const SettingsSearchDestination(
        SettingsSearchDestinationKind.appLock,
        spotlightId: SettingsSpotlightIds.appLockTriggers,
      ),
    ),
    SettingsSearchEntry(
      id: 'app_lock_method',
      category: SettingsSearchCategory.dataSecurity,
      icon: FontAwesomeIcons.key,
      title: l10n.appLockMethodTitle,
      breadcrumb: <String>[group, appLock],
      subtitle: caps.supportsDeviceAuth
          ? '${l10n.appLockMethodSystem} · ${l10n.appLockMethodPasscode}'
          : l10n.appLockMethodPasscode,
      keywords: <String>[
        l10n.passcodeChangeTitle,
        if (caps.supportsBiometricOnly) ...<String>[
          l10n.passcodeBiometric,
          l10n.settingsSearchBiometricKeywords,
        ],
        l10n.settingsSearchSecurityKeywords,
      ],
      destination: const SettingsSearchDestination(
        SettingsSearchDestinationKind.appLock,
        spotlightId: SettingsSpotlightIds.appLockMethod,
      ),
    ),
    if (caps.supportsSecureScreen)
      SettingsSearchEntry(
        id: 'app_lock_secure_screen',
        category: SettingsSearchCategory.dataSecurity,
        icon: FontAwesomeIcons.shieldHalved,
        title: l10n.appLockSecureScreen,
        breadcrumb: <String>[group, appLock, l10n.appLockPrivacyTitle],
        subtitle: l10n.appLockSecureScreenSubtitle,
        keywords: <String>[
          l10n.settingsSearchSecureScreenKeywords,
          l10n.settingsSearchSecurityKeywords,
        ],
        destination: const SettingsSearchDestination(
          SettingsSearchDestinationKind.appLock,
          spotlightId: SettingsSpotlightIds.appLockPrivacy,
        ),
      ),
  ];
}
