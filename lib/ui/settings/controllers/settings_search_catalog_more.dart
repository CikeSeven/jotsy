// 设置搜索项目录：“更多”分组（AI 助手、MCP 服务、关于与诊断）。

import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../core/services/app_features.dart';
import '../../ai/models/ai_preference_parts.dart';
import '../../ai/viewmodels/ai_labels.dart';
import '../models/settings_search_entry.dart';
import '../models/settings_spotlight_ids.dart';
import 'settings_search_catalog.dart';

List<SettingsSearchEntry> buildSettingsSearchMoreEntries(
  AppLocalizations l10n,
  AppFeatures features,
  SettingsSearchPlatformCaps caps,
) {
  final more = l10n.settingsSearchGroupMore;
  final aiTitle = l10n.aiSettingsTitle;
  final mcpTitle = l10n.mcpSettingsTitle;
  final aboutTitle = l10n.settingsAbout;

  return <SettingsSearchEntry>[
    if (features.ai) ...<SettingsSearchEntry>[
      SettingsSearchEntry(
        id: 'ai_settings',
        category: SettingsSearchCategory.more,
        icon: FontAwesomeIcons.wandMagicSparkles,
        title: aiTitle,
        breadcrumb: <String>[more],
        keywords: <String>[l10n.settingsSearchAiKeywords],
        destination: const SettingsSearchDestination(
          SettingsSearchDestinationKind.aiSettings,
        ),
        isTopLevel: true,
      ),
      SettingsSearchEntry(
        id: 'ai_providers',
        category: SettingsSearchCategory.more,
        icon: FontAwesomeIcons.server,
        title: l10n.aiProvidersTitle,
        breadcrumb: <String>[more, aiTitle],
        keywords: <String>[l10n.settingsSearchAiKeywords],
        destination: const SettingsSearchDestination(
          SettingsSearchDestinationKind.aiProviders,
        ),
      ),
      SettingsSearchEntry(
        id: 'ai_routing',
        category: SettingsSearchCategory.more,
        icon: FontAwesomeIcons.shuffle,
        title: l10n.aiRoutingTitle,
        breadcrumb: <String>[more, aiTitle],
        keywords: <String>[l10n.settingsSearchAiKeywords],
        destination: const SettingsSearchDestination(
          SettingsSearchDestinationKind.aiModelRouting,
        ),
      ),
      SettingsSearchEntry(
        id: 'ai_modules',
        category: SettingsSearchCategory.more,
        icon: FontAwesomeIcons.cubes,
        title: l10n.aiGroupFeatures,
        breadcrumb: <String>[more, aiTitle],
        subtitle: AiModule.values
            .take(4)
            .map((AiModule m) => aiModuleLabel(l10n, m))
            .join(' · '),
        keywords: <String>[
          for (final m in AiModule.values) aiModuleLabel(l10n, m),
          l10n.aiOptionAgent,
          l10n.settingsSearchAiKeywords,
        ],
        destination: const SettingsSearchDestination(
          SettingsSearchDestinationKind.aiSettings,
          spotlightId: SettingsSpotlightIds.aiModules,
        ),
      ),
      SettingsSearchEntry(
        id: 'ai_personas',
        category: SettingsSearchCategory.more,
        icon: FontAwesomeIcons.masksTheater,
        title: l10n.aiPersonasTitle,
        breadcrumb: <String>[more, aiTitle],
        keywords: <String>[l10n.settingsSearchAiKeywords],
        destination: const SettingsSearchDestination(
          SettingsSearchDestinationKind.aiPersonas,
        ),
      ),
      SettingsSearchEntry(
        id: 'ai_actions',
        category: SettingsSearchCategory.more,
        icon: FontAwesomeIcons.penNib,
        title: l10n.aiActionsTitle,
        breadcrumb: <String>[more, aiTitle],
        keywords: <String>[l10n.settingsSearchAiKeywords],
        destination: const SettingsSearchDestination(
          SettingsSearchDestinationKind.aiActions,
        ),
      ),
      SettingsSearchEntry(
        id: 'ai_memory',
        category: SettingsSearchCategory.more,
        icon: FontAwesomeIcons.brain,
        title: l10n.aiMemoryTitle,
        breadcrumb: <String>[more, aiTitle],
        keywords: <String>[l10n.settingsSearchAiKeywords],
        destination: const SettingsSearchDestination(
          SettingsSearchDestinationKind.aiMemory,
        ),
      ),
      SettingsSearchEntry(
        id: 'ai_profile',
        category: SettingsSearchCategory.more,
        icon: FontAwesomeIcons.idCard,
        title: l10n.aiProfileStyleOnlyTitle,
        breadcrumb: <String>[more, aiTitle],
        keywords: <String>[l10n.settingsSearchAiKeywords],
        destination: const SettingsSearchDestination(
          SettingsSearchDestinationKind.aiProfile,
        ),
      ),
      SettingsSearchEntry(
        id: 'ai_style_prefs',
        category: SettingsSearchCategory.more,
        icon: FontAwesomeIcons.sliders,
        title: l10n.aiOutputLanguage,
        breadcrumb: <String>[more, aiTitle, l10n.aiGroupPersonal],
        subtitle: '${l10n.aiResponseLength} · ${l10n.aiCreativity}',
        keywords: <String>[l10n.settingsSearchAiKeywords],
        destination: const SettingsSearchDestination(
          SettingsSearchDestinationKind.aiSettings,
          spotlightId: SettingsSpotlightIds.aiOutputLanguage,
        ),
      ),
      SettingsSearchEntry(
        id: 'ai_privacy',
        category: SettingsSearchCategory.more,
        icon: FontAwesomeIcons.userShield,
        title: l10n.aiPrivacyTitle,
        breadcrumb: <String>[more, aiTitle],
        keywords: <String>[l10n.settingsSearchAiKeywords],
        destination: const SettingsSearchDestination(
          SettingsSearchDestinationKind.aiPrivacy,
        ),
      ),
      SettingsSearchEntry(
        id: 'ai_usage',
        category: SettingsSearchCategory.more,
        icon: FontAwesomeIcons.chartColumn,
        title: l10n.aiUsageTitle,
        breadcrumb: <String>[more, aiTitle],
        keywords: <String>[l10n.settingsSearchAiKeywords],
        destination: const SettingsSearchDestination(
          SettingsSearchDestinationKind.aiUsage,
        ),
      ),
    ],
    if (features.mcp && caps.supportsMcp) ...<SettingsSearchEntry>[
      SettingsSearchEntry(
        id: 'mcp_settings',
        category: SettingsSearchCategory.more,
        icon: FontAwesomeIcons.plug,
        title: mcpTitle,
        breadcrumb: <String>[more],
        keywords: <String>[l10n.settingsSearchMcpKeywords],
        destination: const SettingsSearchDestination(
          SettingsSearchDestinationKind.mcpSettings,
        ),
        isTopLevel: true,
        liveStatus: SettingsSearchLiveStatus.mcp,
      ),
      SettingsSearchEntry(
        id: 'mcp_access',
        category: SettingsSearchCategory.more,
        icon: FontAwesomeIcons.key,
        title: l10n.mcpGroupAccess,
        breadcrumb: <String>[more, mcpTitle],
        subtitle:
            '${l10n.mcpTokenTitle} · ${l10n.mcpPortTitle} · ${l10n.mcpAllowLanTitle}',
        keywords: <String>[l10n.settingsSearchMcpKeywords],
        destination: const SettingsSearchDestination(
          SettingsSearchDestinationKind.mcpSettings,
          spotlightId: SettingsSpotlightIds.mcpAccess,
        ),
      ),
      SettingsSearchEntry(
        id: 'mcp_permissions',
        category: SettingsSearchCategory.more,
        icon: FontAwesomeIcons.shieldHalved,
        title: l10n.mcpGroupPermissions,
        breadcrumb: <String>[more, mcpTitle],
        subtitle:
            '${l10n.mcpAllowWritesTitle} · ${l10n.mcpAllowDeletesTitle} · ${l10n.mcpAllowImagesTitle}',
        keywords: <String>[l10n.settingsSearchMcpKeywords],
        destination: const SettingsSearchDestination(
          SettingsSearchDestinationKind.mcpSettings,
          spotlightId: SettingsSpotlightIds.mcpPermissions,
        ),
      ),
      SettingsSearchEntry(
        id: 'mcp_data_scope',
        category: SettingsSearchCategory.more,
        icon: FontAwesomeIcons.userShield,
        title: l10n.mcpDataScopeTitle,
        breadcrumb: <String>[more, mcpTitle],
        subtitle: l10n.mcpDataScopeSubtitle,
        keywords: <String>[l10n.settingsSearchMcpKeywords],
        destination: const SettingsSearchDestination(
          SettingsSearchDestinationKind.mcpDataScope,
        ),
      ),
    ],
    SettingsSearchEntry(
      id: 'about',
      category: SettingsSearchCategory.more,
      icon: FontAwesomeIcons.circleInfo,
      title: aboutTitle,
      breadcrumb: <String>[more],
      keywords: <String>[
        l10n.aboutOpenSourceRepo,
        l10n.aboutPrivacyAndData,
        l10n.aboutOpenSourceLicenses,
        l10n.aboutSubmitIssue,
        l10n.aboutQqFeedbackGroup,
      ],
      destination: const SettingsSearchDestination(
        SettingsSearchDestinationKind.about,
      ),
      isTopLevel: true,
      liveStatus: SettingsSearchLiveStatus.updateBadge,
    ),
    SettingsSearchEntry(
      id: 'app_update',
      category: SettingsSearchCategory.more,
      icon: FontAwesomeIcons.arrowsRotate,
      title: l10n.appUpdateTitle,
      breadcrumb: <String>[more, aboutTitle],
      subtitle: caps.supportsPackageUpdates
          ? '${l10n.appUpdateAutoCheck} · ${l10n.appUpdateSource}'
          : l10n.appUpdateActionCheck,
      keywords: <String>[l10n.aboutCheckUpdate],
      destination: const SettingsSearchDestination(
        SettingsSearchDestinationKind.appUpdate,
      ),
      liveStatus: SettingsSearchLiveStatus.updateBadge,
    ),
    SettingsSearchEntry(
      id: 'changelog',
      category: SettingsSearchCategory.more,
      icon: FontAwesomeIcons.clockRotateLeft,
      title: l10n.aboutChangelog,
      breadcrumb: <String>[more, aboutTitle],
      destination: const SettingsSearchDestination(
        SettingsSearchDestinationKind.changelog,
      ),
    ),
    SettingsSearchEntry(
      id: 'log_recording',
      category: SettingsSearchCategory.more,
      icon: FontAwesomeIcons.fileLines,
      title: l10n.logRecordingTitle,
      breadcrumb: <String>[more, aboutTitle],
      subtitle: l10n.logRecordingHistory,
      keywords: const <String>['log', 'debug', 'diagnostics'],
      destination: const SettingsSearchDestination(
        SettingsSearchDestinationKind.logRecording,
      ),
    ),
    SettingsSearchEntry(
      id: 'support_developer',
      category: SettingsSearchCategory.more,
      icon: FontAwesomeIcons.mugHot,
      title: l10n.supportDeveloperTitle,
      breadcrumb: <String>[more, aboutTitle],
      subtitle: l10n.supportDeveloperEntrySubtitle,
      destination: const SettingsSearchDestination(
        SettingsSearchDestinationKind.supportDeveloperSheet,
      ),
    ),
  ];
}
