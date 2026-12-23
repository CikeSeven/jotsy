// 设置搜索项目录：“通用”分组（外观与样式、语言、跨日作息、功能管理与小组件）。

import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../core/services/app_features.dart';
import '../models/settings_search_entry.dart';
import '../models/settings_spotlight_ids.dart';
import 'settings_search_catalog.dart';

List<SettingsSearchEntry> buildSettingsSearchGeneralEntries(
  AppLocalizations l10n,
  AppFeatures features,
  SettingsSearchPlatformCaps caps,
) {
  final general = l10n.settingsGroupGeneral;
  final appearance = l10n.settingsAppearance;
  final surfaceTitle = l10n.appSurfaceTitle;
  final navBarTitle = l10n.homeBarStyleTitle;
  final previewTitle = l10n.diaryPreviewStyleTitle;

  return <SettingsSearchEntry>[
    SettingsSearchEntry(
      id: 'appearance',
      category: SettingsSearchCategory.general,
      icon: FontAwesomeIcons.palette,
      title: appearance,
      breadcrumb: <String>[general],
      keywords: <String>[
        l10n.settingsThemeGroup,
        l10n.settingsInterfaceGroup,
        l10n.settingsPageStylesGroup,
        l10n.settingsSearchDarkModeKeywords,
        l10n.settingsSearchThemeColorKeywords,
      ],
      destination: const SettingsSearchDestination(
        SettingsSearchDestinationKind.appearance,
      ),
      isTopLevel: true,
      quickAccess: true,
    ),
    if (caps.supportsIosLiquidGlass)
      SettingsSearchEntry(
        id: 'appearance_ios_liquid_glass',
        category: SettingsSearchCategory.general,
        icon: FontAwesomeIcons.layerGroup,
        title: l10n.settingsIosLiquidGlass,
        breadcrumb: <String>[general, appearance],
        subtitle: l10n.settingsIosLiquidGlassHint,
        destination: const SettingsSearchDestination(
          SettingsSearchDestinationKind.appearance,
          spotlightId: SettingsSpotlightIds.appearanceIosLiquidGlass,
        ),
      ),
    SettingsSearchEntry(
      id: 'appearance_theme_mode',
      category: SettingsSearchCategory.general,
      icon: FontAwesomeIcons.circleHalfStroke,
      title: l10n.settingsSearchThemeMode,
      breadcrumb: <String>[general, appearance, l10n.settingsThemeGroup],
      subtitle: '${l10n.autoT0046} · ${l10n.autoT0047} · ${l10n.autoT0048}',
      keywords: <String>[l10n.settingsSearchDarkModeKeywords],
      destination: const SettingsSearchDestination(
        SettingsSearchDestinationKind.appearance,
        spotlightId: SettingsSpotlightIds.appearanceThemeMode,
      ),
    ),
    SettingsSearchEntry(
      id: 'appearance_theme_color',
      category: SettingsSearchCategory.general,
      icon: FontAwesomeIcons.droplet,
      title: l10n.settingsSearchThemeColor,
      breadcrumb: <String>[general, appearance, l10n.settingsThemeGroup],
      keywords: <String>[l10n.settingsSearchThemeColorKeywords],
      destination: const SettingsSearchDestination(
        SettingsSearchDestinationKind.appearance,
        spotlightId: SettingsSpotlightIds.appearanceThemeColor,
      ),
    ),
    SettingsSearchEntry(
      id: 'appearance_font_scale',
      category: SettingsSearchCategory.general,
      icon: FontAwesomeIcons.textHeight,
      title: l10n.settingsFontScale,
      breadcrumb: <String>[general, appearance, l10n.settingsInterfaceGroup],
      keywords: <String>[l10n.settingsSearchTypographyKeywords],
      destination: const SettingsSearchDestination(
        SettingsSearchDestinationKind.appearance,
        spotlightId: SettingsSpotlightIds.appearanceFontScale,
      ),
    ),
    SettingsSearchEntry(
      id: 'appearance_surface',
      category: SettingsSearchCategory.general,
      icon: FontAwesomeIcons.image,
      title: surfaceTitle,
      breadcrumb: <String>[general, appearance],
      subtitle: '${l10n.appSurfaceTabBackground} · ${l10n.appSurfaceTabGlass}',
      keywords: <String>[l10n.settingsSearchBackgroundKeywords],
      destination: const SettingsSearchDestination(
        SettingsSearchDestinationKind.appSurface,
      ),
      quickAccess: true,
    ),
    SettingsSearchEntry(
      id: 'appearance_surface_glass',
      category: SettingsSearchCategory.general,
      icon: FontAwesomeIcons.wandSparkles,
      title: l10n.appSurfaceTabGlass,
      breadcrumb: <String>[general, appearance, surfaceTitle],
      subtitle:
          '${l10n.appSurfaceGlassStyle} · ${l10n.appSurfaceGlassTexture} · ${l10n.appSurfaceGlassOpacity}',
      keywords: <String>[l10n.settingsSearchBackgroundKeywords],
      destination: const SettingsSearchDestination(
        SettingsSearchDestinationKind.appSurface,
        initialTabIndex: 1,
      ),
    ),
    SettingsSearchEntry(
      id: 'appearance_home_bar',
      category: SettingsSearchCategory.general,
      icon: FontAwesomeIcons.barsStaggered,
      title: navBarTitle,
      breadcrumb: <String>[general, appearance],
      subtitle:
          '${l10n.homeBarStyleTabPresets} · ${l10n.homeBarStyleTabAppearance} · ${l10n.homeBarStyleTabBehavior}',
      keywords: <String>[l10n.settingsSearchNavBarKeywords],
      destination: const SettingsSearchDestination(
        SettingsSearchDestinationKind.homeBarStyle,
      ),
    ),
    SettingsSearchEntry(
      id: 'appearance_home_bar_behavior',
      category: SettingsSearchCategory.general,
      icon: FontAwesomeIcons.house,
      title: l10n.homeBarStyleInitialTab,
      breadcrumb: <String>[
        general,
        appearance,
        navBarTitle,
        l10n.homeBarStyleTabBehavior,
      ],
      subtitle:
          '${l10n.homeBarStyleTabOrderGroup} · ${l10n.homeBarStyleSettingsEntry}',
      keywords: <String>[
        l10n.homeBarStyleHideOnScroll,
        l10n.homeBarStyleIndicatorFollows,
        l10n.settingsSearchNavBarKeywords,
      ],
      destination: const SettingsSearchDestination(
        SettingsSearchDestinationKind.homeBarStyle,
        initialTabIndex: 2,
      ),
    ),
    SettingsSearchEntry(
      id: 'appearance_diary_card_style',
      category: SettingsSearchCategory.general,
      icon: FontAwesomeIcons.addressCard,
      title: l10n.diaryCardStyleTitle,
      breadcrumb: <String>[general, appearance],
      subtitle:
          '${l10n.diaryCardStyleTabPresets} · ${l10n.diaryCardStyleTabLayout} · ${l10n.diaryCardStyleTabCover} · ${l10n.diaryCardStyleTabTexture}',
      keywords: <String>[
        l10n.diaryCardStyleTabContent,
        l10n.diaryCardStyleTabColor,
        l10n.diaryCardStyleTabText,
      ],
      destination: const SettingsSearchDestination(
        SettingsSearchDestinationKind.diaryCardStyle,
      ),
    ),
    SettingsSearchEntry(
      id: 'appearance_diary_preview_style',
      category: SettingsSearchCategory.general,
      icon: FontAwesomeIcons.bookOpen,
      title: previewTitle,
      breadcrumb: <String>[general, appearance],
      subtitle:
          '${l10n.diaryPreviewStyleTabPage} · ${l10n.diaryPreviewStyleTabCover} · ${l10n.diaryPreviewStyleTabBody}',
      keywords: <String>[
        l10n.diaryPreviewStyleTabPresets,
        l10n.diaryPreviewStyleTabTitle,
        l10n.diaryPreviewStyleTabMeta,
      ],
      destination: const SettingsSearchDestination(
        SettingsSearchDestinationKind.diaryPreviewStyle,
      ),
    ),
    SettingsSearchEntry(
      id: 'appearance_diary_preview_paging',
      category: SettingsSearchCategory.general,
      icon: FontAwesomeIcons.arrowsLeftRight,
      title: l10n.diaryPreviewStyleTabPaging,
      breadcrumb: <String>[general, appearance, previewTitle],
      subtitle: l10n.diaryPreviewStyleSwipe,
      keywords: <String>[
        l10n.diaryPreviewStyleSwipeSensitivity,
        l10n.diaryPreviewStyleNeighborCards,
        l10n.diaryPreviewStyleTransition,
      ],
      destination: const SettingsSearchDestination(
        SettingsSearchDestinationKind.diaryPreviewStyle,
        initialTabIndex: 6,
      ),
    ),
    if (features.explore)
      SettingsSearchEntry(
        id: 'appearance_explore_layout',
        category: SettingsSearchCategory.general,
        icon: FontAwesomeIcons.compass,
        title: l10n.exploreCustomize,
        breadcrumb: <String>[general, appearance],
        subtitle:
            '${l10n.exploreLayoutTabPresets} · ${l10n.exploreLayoutTabCards} · ${l10n.exploreLayoutTabRange}',
        keywords: <String>[l10n.navExplore, l10n.exploreLayoutTabAppearance],
        destination: const SettingsSearchDestination(
          SettingsSearchDestinationKind.exploreLayout,
        ),
      ),
    SettingsSearchEntry(
      id: 'language',
      category: SettingsSearchCategory.general,
      icon: FontAwesomeIcons.language,
      title: l10n.settingsLanguage,
      breadcrumb: <String>[general],
      keywords: const <String>[
        'English',
        '中文',
        '日本語',
        'Русский',
        'locale',
        'i18n',
      ],
      destination: const SettingsSearchDestination(
        SettingsSearchDestinationKind.languageDialog,
      ),
      isTopLevel: true,
      quickAccess: true,
      liveStatus: SettingsSearchLiveStatus.language,
    ),
    SettingsSearchEntry(
      id: 'day_start',
      category: SettingsSearchCategory.general,
      icon: FontAwesomeIcons.moon,
      title: l10n.settingsDayStartTitle,
      breadcrumb: <String>[general],
      subtitle: l10n.settingsDayStartHourGroup,
      keywords: <String>[
        l10n.settingsDayStartScopeGroup,
        l10n.settingsDayStartTimeDisplayGroup,
        l10n.settingsSearchDayStartKeywords,
      ],
      destination: const SettingsSearchDestination(
        SettingsSearchDestinationKind.dayStart,
      ),
      isTopLevel: true,
      liveStatus: SettingsSearchLiveStatus.dayStart,
    ),
    ..._featureEntries(l10n, features, caps),
    if (caps.supportsHomeWidgets)
      SettingsSearchEntry(
        id: 'home_widgets',
        category: SettingsSearchCategory.general,
        icon: FontAwesomeIcons.tableCellsLarge,
        title: l10n.homeWidgetsTitle,
        breadcrumb: <String>[general],
        destination: const SettingsSearchDestination(
          SettingsSearchDestinationKind.homeWidgets,
        ),
        isTopLevel: true,
      ),
  ];
}

List<SettingsSearchEntry> _featureEntries(
  AppLocalizations l10n,
  AppFeatures features,
  SettingsSearchPlatformCaps caps,
) {
  final general = l10n.settingsGroupGeneral;
  final featuresTitle = l10n.settingsFeaturesTitle;
  SettingsSearchEntry sw(
    String id,
    String title,
    String spotlightId,
    FaIconData icon, {
    String? subtitle,
    List<String> keywords = const <String>[],
  }) => SettingsSearchEntry(
    id: id,
    category: SettingsSearchCategory.general,
    icon: icon,
    title: title,
    breadcrumb: <String>[general, featuresTitle],
    subtitle: subtitle,
    keywords: keywords,
    destination: SettingsSearchDestination(
      SettingsSearchDestinationKind.appFeatures,
      spotlightId: spotlightId,
    ),
  );

  return <SettingsSearchEntry>[
    SettingsSearchEntry(
      id: 'features',
      category: SettingsSearchCategory.general,
      icon: FontAwesomeIcons.toggleOn,
      title: featuresTitle,
      breadcrumb: <String>[general],
      subtitle:
          '${l10n.settingsFeaturesPagesGroup} · ${l10n.settingsFeaturesFeaturesGroup}',
      destination: const SettingsSearchDestination(
        SettingsSearchDestinationKind.appFeatures,
      ),
      isTopLevel: true,
      quickAccess: true,
    ),
    sw(
      'feature_calendar',
      l10n.navCalendar,
      SettingsSpotlightIds.featureCalendar,
      FontAwesomeIcons.calendarDays,
      subtitle: l10n.settingsFeaturesCalendarSubtitle,
    ),
    if (features.calendar)
      sw(
        'feature_anniversaries',
        l10n.settingsFeaturesAnniversaries,
        SettingsSpotlightIds.featureAnniversaries,
        FontAwesomeIcons.heart,
        subtitle: l10n.settingsFeaturesAnniversariesSubtitle,
      ),
    sw(
      'feature_todos',
      l10n.navTodos,
      SettingsSpotlightIds.featureTodos,
      FontAwesomeIcons.squareCheck,
      subtitle: l10n.settingsFeaturesTodosSubtitle,
    ),
    if (features.todos)
      sw(
        'feature_todo_focus',
        l10n.settingsFeaturesTodoFocus,
        SettingsSpotlightIds.featureTodoFocus,
        FontAwesomeIcons.stopwatch,
        subtitle: l10n.settingsFeaturesTodoFocusSubtitle,
      ),
    sw(
      'feature_explore',
      l10n.navExplore,
      SettingsSpotlightIds.featureExplore,
      FontAwesomeIcons.compass,
      subtitle: l10n.settingsFeaturesExploreSubtitle,
    ),
    sw(
      'feature_notebooks',
      l10n.notebookTitle,
      SettingsSpotlightIds.featureNotebooks,
      FontAwesomeIcons.book,
      subtitle: l10n.settingsFeaturesNotebooksSubtitle,
    ),
    sw(
      'feature_templates',
      l10n.settingsFeaturesTemplates,
      SettingsSpotlightIds.featureTemplates,
      FontAwesomeIcons.layerGroup,
    ),
    sw(
      'feature_mind_maps',
      l10n.settingsFeaturesMindMaps,
      SettingsSpotlightIds.featureMindMaps,
      FontAwesomeIcons.sitemap,
      subtitle: l10n.settingsFeaturesMindMapsSubtitle,
    ),
    sw(
      'feature_time_capsules',
      l10n.settingsFeaturesTimeCapsules,
      SettingsSpotlightIds.featureTimeCapsules,
      FontAwesomeIcons.hourglassHalf,
      subtitle: l10n.settingsFeaturesTimeCapsulesSubtitle,
    ),
    sw(
      'feature_comments',
      l10n.settingsFeaturesComments,
      SettingsSpotlightIds.featureComments,
      FontAwesomeIcons.commentDots,
      subtitle: l10n.settingsFeaturesCommentsSubtitle,
    ),
    sw(
      'feature_ai',
      l10n.settingsFeaturesAi,
      SettingsSpotlightIds.featureAi,
      FontAwesomeIcons.wandMagicSparkles,
      subtitle: l10n.settingsFeaturesAiSubtitle,
      keywords: <String>[l10n.settingsSearchAiKeywords],
    ),
    if (caps.supportsMcp)
      sw(
        'feature_mcp',
        l10n.settingsFeaturesMcp,
        SettingsSpotlightIds.featureMcp,
        FontAwesomeIcons.plug,
        subtitle: l10n.settingsFeaturesMcpSubtitle,
        keywords: <String>[l10n.settingsSearchMcpKeywords],
      ),
    if (!caps.isDesktop)
      sw(
        'feature_swipe_archive',
        l10n.settingsFeaturesSwipeArchive,
        SettingsSpotlightIds.featureSwipeArchive,
        FontAwesomeIcons.boxArchive,
        subtitle: l10n.settingsFeaturesSwipeArchiveSubtitle,
      ),
  ];
}
