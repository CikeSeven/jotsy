// 设置搜索项目录：“写日记”分组（编辑器、正文排版、代码块、工具栏、模板、草稿箱）。

import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../core/services/app_features.dart';
import '../models/settings_search_entry.dart';
import '../models/settings_spotlight_ids.dart';
import 'settings_search_catalog.dart';

List<SettingsSearchEntry> buildSettingsSearchWritingEntries(
  AppLocalizations l10n,
  AppFeatures features,
  SettingsSearchPlatformCaps caps,
) {
  final writing = l10n.settingsGroupWriting;
  final editor = l10n.settingsEditor;
  final behavior = l10n.settingsEditorBehaviorGroup;
  final toolbar = l10n.settingsEditorToolbarGroup;
  final typography = l10n.diaryTypographyTitle;

  SettingsSearchEntry behaviorEntry(
    String id,
    String title,
    String spotlightId,
    FaIconData icon, {
    String? subtitle,
  }) => SettingsSearchEntry(
    id: id,
    category: SettingsSearchCategory.writing,
    icon: icon,
    title: title,
    breadcrumb: <String>[writing, editor, behavior],
    subtitle: subtitle,
    destination: SettingsSearchDestination(
      SettingsSearchDestinationKind.editorSettings,
      spotlightId: spotlightId,
    ),
  );

  return <SettingsSearchEntry>[
    SettingsSearchEntry(
      id: 'editor',
      category: SettingsSearchCategory.writing,
      icon: FontAwesomeIcons.penNib,
      title: editor,
      breadcrumb: <String>[writing],
      subtitle: '${l10n.settingsEditorBodyGroup} · $toolbar · $behavior',
      destination: const SettingsSearchDestination(
        SettingsSearchDestinationKind.editorSettings,
      ),
      isTopLevel: true,
    ),
    SettingsSearchEntry(
      id: 'editor_typography',
      category: SettingsSearchCategory.writing,
      icon: FontAwesomeIcons.font,
      title: typography,
      breadcrumb: <String>[writing, editor],
      subtitle:
          '${l10n.diaryTypographyFontSection} · ${l10n.diaryTypographyLayoutSection}',
      keywords: <String>[
        l10n.diaryTypographyImportFont,
        l10n.diaryTypographyApplyToApp,
        l10n.diaryTypographyFontSize,
        l10n.diaryTypographyLineHeight,
        l10n.diaryTypographyLetterSpacing,
        l10n.diaryTypographyParagraphSpacing,
        l10n.diaryTypographyFirstLineIndent,
        l10n.settingsSearchTypographyKeywords,
      ],
      destination: const SettingsSearchDestination(
        SettingsSearchDestinationKind.diaryTypography,
      ),
      quickAccess: true,
    ),
    SettingsSearchEntry(
      id: 'editor_typography_pangu',
      category: SettingsSearchCategory.writing,
      icon: FontAwesomeIcons.textWidth,
      title: l10n.diaryTypographyPanguSpacing,
      breadcrumb: <String>[writing, editor, typography],
      subtitle: l10n.diaryTypographyPanguSpacingHint,
      keywords: <String>[l10n.settingsSearchTypographyKeywords],
      destination: const SettingsSearchDestination(
        SettingsSearchDestinationKind.diaryTypography,
        spotlightId: SettingsSpotlightIds.typographyPangu,
      ),
    ),
    SettingsSearchEntry(
      id: 'editor_typography_apply_app',
      category: SettingsSearchCategory.writing,
      icon: FontAwesomeIcons.font,
      title: l10n.diaryTypographyApplyToApp,
      breadcrumb: <String>[writing, editor, typography],
      subtitle: l10n.diaryTypographyApplyToAppHint,
      keywords: <String>[l10n.settingsSearchTypographyKeywords],
      destination: const SettingsSearchDestination(
        SettingsSearchDestinationKind.diaryTypography,
        spotlightId: SettingsSpotlightIds.typographyApplyToApp,
      ),
    ),
    SettingsSearchEntry(
      id: 'editor_code_block',
      category: SettingsSearchCategory.writing,
      icon: FontAwesomeIcons.code,
      title: l10n.codeBlockStyleTitle,
      breadcrumb: <String>[writing, editor],
      subtitle:
          '${l10n.codeBlockStyleTabTheme} · ${l10n.codeBlockStyleTabDisplay} · ${l10n.codeBlockStyleTabFont}',
      destination: const SettingsSearchDestination(
        SettingsSearchDestinationKind.codeBlockStyle,
      ),
    ),
    SettingsSearchEntry(
      id: 'editor_toolbar_order',
      category: SettingsSearchCategory.writing,
      icon: FontAwesomeIcons.bars,
      title: l10n.autoT0043,
      breadcrumb: <String>[writing, editor, toolbar],
      destination: const SettingsSearchDestination(
        SettingsSearchDestinationKind.toolbarOrder,
      ),
    ),
    SettingsSearchEntry(
      id: 'editor_toolbar_size',
      category: SettingsSearchCategory.writing,
      icon: FontAwesomeIcons.upRightAndDownLeftFromCenter,
      title: l10n.diaryToolbarSizeTitle,
      breadcrumb: <String>[writing, editor, toolbar],
      destination: const SettingsSearchDestination(
        SettingsSearchDestinationKind.editorSettings,
        spotlightId: SettingsSpotlightIds.editorToolbarSize,
      ),
    ),
    if (!caps.isDesktop)
      SettingsSearchEntry(
        id: 'editor_toolbar_always_visible',
        category: SettingsSearchCategory.writing,
        icon: FontAwesomeIcons.thumbtack,
        title: l10n.settingsToolbarAlwaysVisible,
        breadcrumb: <String>[writing, editor, toolbar],
        subtitle: l10n.settingsToolbarAlwaysVisibleSubtitle,
        destination: const SettingsSearchDestination(
          SettingsSearchDestinationKind.editorSettings,
          spotlightId: SettingsSpotlightIds.editorToolbarAlwaysVisible,
        ),
      ),
    behaviorEntry(
      'editor_open_in_editor',
      l10n.settingsOpenDiaryInEditor,
      SettingsSpotlightIds.editorOpenInEditor,
      FontAwesomeIcons.penToSquare,
    ),
    behaviorEntry(
      'editor_remember_scroll',
      l10n.diaryPreviewStyleRememberScrollPosition,
      SettingsSpotlightIds.editorRememberScroll,
      FontAwesomeIcons.bookmark,
    ),
    behaviorEntry(
      'editor_publish_on_leave',
      l10n.settingsPublishOnLeave,
      SettingsSpotlightIds.editorPublishOnLeave,
      FontAwesomeIcons.paperPlane,
      subtitle: l10n.settingsPublishOnLeaveSubtitle,
    ),
    behaviorEntry(
      'editor_expand_publish_panel',
      l10n.settingsExpandPublishPanel,
      SettingsSpotlightIds.editorExpandPublishPanel,
      FontAwesomeIcons.sliders,
    ),
    behaviorEntry(
      'editor_manual_save',
      l10n.settingsManualSave,
      SettingsSpotlightIds.editorManualSave,
      FontAwesomeIcons.floppyDisk,
      subtitle: l10n.settingsManualSaveSubtitle,
    ),
    behaviorEntry(
      'editor_default_thumbnail',
      l10n.settingsDefaultMediaThumbnail,
      SettingsSpotlightIds.editorDefaultThumbnail,
      FontAwesomeIcons.photoFilm,
    ),
    if (caps.supportsAutoLocation)
      behaviorEntry(
        'editor_auto_location',
        l10n.settingsAutoLocation,
        SettingsSpotlightIds.editorAutoLocation,
        FontAwesomeIcons.locationDot,
        subtitle: l10n.settingsAutoLocationSubtitle,
      ),
    behaviorEntry(
      'editor_day_photo_suggestions',
      l10n.settingsDayPhotoSuggestions,
      SettingsSpotlightIds.editorDayPhotoSuggestions,
      FontAwesomeIcons.images,
      subtitle: l10n.settingsDayPhotoSuggestionsSubtitle,
    ),
    if (features.templates)
      SettingsSearchEntry(
        id: 'diary_templates',
        category: SettingsSearchCategory.writing,
        icon: FontAwesomeIcons.layerGroup,
        title: l10n.diaryTemplatesTitle,
        breadcrumb: <String>[writing],
        destination: const SettingsSearchDestination(
          SettingsSearchDestinationKind.diaryTemplates,
        ),
        isTopLevel: true,
      ),
    SettingsSearchEntry(
      id: 'diary_drafts',
      category: SettingsSearchCategory.writing,
      icon: FontAwesomeIcons.filePen,
      title: l10n.diaryDraftsTitle,
      breadcrumb: <String>[writing],
      destination: const SettingsSearchDestination(
        SettingsSearchDestinationKind.diaryDrafts,
      ),
      isTopLevel: true,
    ),
  ];
}
