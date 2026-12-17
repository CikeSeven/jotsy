// 设置搜索结果的统一导航编排。
//
// 输入：[BuildContext]、[WidgetRef] 与选中的 [SettingsSearchDestination]。
// 输出 / 副作用：按目标推入对应设置页（带可选的 `SettingsSpotlightScope`
// 精准定位与样式页 `initialTabIndex`），或直接打开语言选择弹窗 / 支持开发者
// 面板；从存储管理页返回后刷新设置首页的已用空间缓存。

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/app_service.dart';
import '../../../core/services/settings_service.dart';
import '../../ai/models/ai_preference_parts.dart';
import '../../ai/pages/settings/ai_actions_page.dart';
import '../../ai/pages/settings/ai_memory_page.dart';
import '../../ai/pages/settings/ai_model_routing_page.dart';
import '../../ai/pages/settings/ai_personas_page.dart';
import '../../ai/pages/settings/ai_privacy_page.dart';
import '../../ai/pages/settings/ai_profile_page.dart';
import '../../ai/pages/settings/ai_providers_page.dart';
import '../../ai/pages/settings/ai_settings_page.dart';
import '../../ai/pages/settings/ai_usage_page.dart';
import '../../ai/providers/ai_providers.dart';
import '../../app_lock/pages/app_lock_settings_page.dart';
import '../../diaries/pages/diary_drafts_page.dart';
import '../../diaries/pages/diary_export_page.dart';
import '../../diary_templates/pages/diary_templates_page.dart';
import '../../home_widgets/pages/home_widgets_page.dart';
import '../../lan_sync/pages/lan_sync_page.dart';
import '../../mcp/pages/mcp_settings_page.dart';
import '../../notebooks/pages/notebooks_page.dart';
import '../../storage/pages/storage_duplicates_page.dart';
import '../../storage/pages/storage_media_page.dart';
import '../../storage/pages/storage_page.dart';
import '../../storage/providers/storage_providers.dart';
import '../../todos/controllers/todo_navigation.dart';
import '../../todos/pages/todo_settings_page.dart';
import '../models/settings_search_entry.dart';
import '../pages/about_page.dart';
import '../pages/app_features_page.dart';
import '../pages/app_surface_page.dart';
import '../pages/app_update_page.dart';
import '../pages/appearance_page.dart';
import '../pages/changelog_page.dart';
import '../pages/cloud_backup_page.dart';
import '../pages/data_management_page.dart';
import '../pages/day_start_settings_page.dart';
import '../pages/diary_card_style_page.dart';
import '../pages/diary_code_block_style_page.dart';
import '../pages/diary_preview_style_page.dart';
import '../pages/diary_toolbar_order_page.dart';
import '../pages/diary_typography_page.dart';
import '../pages/editor_settings_page.dart';
import '../pages/explore_layout_page.dart';
import '../pages/home_bar_style_page.dart';
import '../pages/local_backup_page.dart';
import '../pages/log_recording_page.dart';
import '../pages/mood_options_page.dart';
import '../pages/recycle_bin_page.dart';
import '../pages/tag_management_page.dart';
import '../sections/settings_language_tile.dart';
import '../widgets/settings_spotlight.dart';
import '../widgets/support_developer_sheet.dart';

/// 打开设置搜索结果对应的目标页面或操作弹窗。
Future<void> openSettingsSearchDestination(
  BuildContext context,
  WidgetRef ref,
  SettingsSearchDestination destination,
) async {
  Future<SettingsService?> resolveSettings() async {
    final cached = ref.read(settingsServiceProvider).asData?.value;
    if (cached != null) return cached;
    try {
      return await ref.read(settingsServiceProvider.future);
    } on Object {
      return null;
    }
  }

  Future<void> pushPage(Widget page) {
    final spotlightId = destination.spotlightId;
    final wrapped = spotlightId == null
        ? page
        : SettingsSpotlightScope(targetId: spotlightId, child: page);
    return Navigator.of(context).push<void>(
      MaterialPageRoute<void>(builder: (BuildContext context) => wrapped),
    );
  }

  switch (destination.kind) {
    case SettingsSearchDestinationKind.appearance:
      await pushPage(const AppearancePage());
    case SettingsSearchDestinationKind.appSurface:
      final settings = await resolveSettings();
      if (settings == null || !context.mounted) return;
      await pushPage(
        AppSurfacePage(
          settingsService: settings,
          initialTabIndex: destination.initialTabIndex,
        ),
      );
    case SettingsSearchDestinationKind.homeBarStyle:
      final settings = await resolveSettings();
      if (settings == null || !context.mounted) return;
      await pushPage(
        HomeBarStylePage(
          settingsService: settings,
          initialTabIndex: destination.initialTabIndex,
        ),
      );
    case SettingsSearchDestinationKind.diaryCardStyle:
      final settings = await resolveSettings();
      if (settings == null || !context.mounted) return;
      await pushPage(DiaryCardStylePage(settingsService: settings));
    case SettingsSearchDestinationKind.diaryPreviewStyle:
      final settings = await resolveSettings();
      if (settings == null || !context.mounted) return;
      await pushPage(
        DiaryPreviewStylePage(
          settingsService: settings,
          initialTabIndex: destination.initialTabIndex,
        ),
      );
    case SettingsSearchDestinationKind.exploreLayout:
      final settings = await resolveSettings();
      if (settings == null || !context.mounted) return;
      await pushPage(
        ExploreLayoutPage(
          settingsService: settings,
          initialTabIndex: destination.initialTabIndex,
        ),
      );
    case SettingsSearchDestinationKind.languageDialog:
      final settings = await resolveSettings();
      if (settings == null || !context.mounted) return;
      await showLanguagePickerDialog(context, settings);
    case SettingsSearchDestinationKind.dayStart:
      await pushPage(const DayStartSettingsPage());
    case SettingsSearchDestinationKind.appFeatures:
      await pushPage(const AppFeaturesPage());
    case SettingsSearchDestinationKind.homeWidgets:
      final settings = await resolveSettings();
      if (settings == null || !context.mounted) return;
      await pushPage(HomeWidgetsPage(settingsService: settings));
    case SettingsSearchDestinationKind.editorSettings:
      await pushPage(const EditorSettingsPage());
    case SettingsSearchDestinationKind.diaryTypography:
      await pushPage(const DiaryTypographyPage());
    case SettingsSearchDestinationKind.codeBlockStyle:
      final settings = await resolveSettings();
      if (settings == null || !context.mounted) return;
      await pushPage(
        DiaryCodeBlockStylePage(
          settingsService: settings,
          initialTabIndex: destination.initialTabIndex,
        ),
      );
    case SettingsSearchDestinationKind.toolbarOrder:
      final settings = await resolveSettings();
      if (settings == null || !context.mounted) return;
      final aiWriting = ref.read(aiModuleAvailableProvider(AiModule.writing));
      await pushPage(
        DiaryToolbarOrderPage(
          aiAvailable: aiWriting,
          settingsService: settings,
        ),
      );
    case SettingsSearchDestinationKind.diaryTemplates:
      await pushPage(const DiaryTemplatesPage());
    case SettingsSearchDestinationKind.diaryDrafts:
      await pushPage(const DiaryDraftsPage());
    case SettingsSearchDestinationKind.tagManagement:
      await pushPage(const TagManagementPage());
    case SettingsSearchDestinationKind.moodOptions:
      final settings = await resolveSettings();
      if (settings == null || !context.mounted) return;
      await pushPage(MoodOptionsPage(settingsService: settings));
    case SettingsSearchDestinationKind.notebooks:
      await pushPage(const NotebooksPage());
    case SettingsSearchDestinationKind.todoSettings:
      await pushPage(const TodoSettingsPage());
    case SettingsSearchDestinationKind.todoAchievements:
      await openTodoAchievementsPage(context);
    case SettingsSearchDestinationKind.todoLists:
      await openTodoListsManage(context);
    case SettingsSearchDestinationKind.recycleBin:
      await pushPage(const RecycleBinPage());
    case SettingsSearchDestinationKind.dataManagement:
      await pushPage(const DataManagementPage());
    case SettingsSearchDestinationKind.localBackup:
      await pushPage(const LocalBackupPage());
    case SettingsSearchDestinationKind.cloudBackup:
      await pushPage(const CloudBackupPage());
    case SettingsSearchDestinationKind.diaryExport:
      await pushPage(const DiaryExportPage());
    case SettingsSearchDestinationKind.storage:
      await pushPage(const StoragePage());
      if (context.mounted) ref.invalidate(storageQuickTotalProvider);
    case SettingsSearchDestinationKind.storageMedia:
      await pushPage(const StorageMediaPage());
      if (context.mounted) ref.invalidate(storageQuickTotalProvider);
    case SettingsSearchDestinationKind.storageDuplicates:
      await pushPage(const StorageDuplicatesPage());
      if (context.mounted) ref.invalidate(storageQuickTotalProvider);
    case SettingsSearchDestinationKind.lanSync:
      await pushPage(const LanSyncPage());
    case SettingsSearchDestinationKind.appLock:
      await pushPage(const AppLockSettingsPage());
    case SettingsSearchDestinationKind.aiSettings:
      await pushPage(const AiSettingsPage());
    case SettingsSearchDestinationKind.aiProviders:
      await pushPage(const AiProvidersPage());
    case SettingsSearchDestinationKind.aiModelRouting:
      await pushPage(const AiModelRoutingPage());
    case SettingsSearchDestinationKind.aiPersonas:
      await pushPage(const AiPersonasPage());
    case SettingsSearchDestinationKind.aiActions:
      await pushPage(const AiActionsPage());
    case SettingsSearchDestinationKind.aiMemory:
      await pushPage(const AiMemoryPage());
    case SettingsSearchDestinationKind.aiProfile:
      await pushPage(const AiProfilePage());
    case SettingsSearchDestinationKind.aiPrivacy:
      await pushPage(const AiPrivacyPage());
    case SettingsSearchDestinationKind.aiUsage:
      await pushPage(const AiUsagePage());
    case SettingsSearchDestinationKind.mcpSettings:
      await pushPage(const McpSettingsPage());
    case SettingsSearchDestinationKind.mcpDataScope:
      await pushPage(const AiPrivacyPage(scopeOnly: true));
    case SettingsSearchDestinationKind.about:
      await pushPage(const AboutPage());
    case SettingsSearchDestinationKind.appUpdate:
      await pushPage(const AppUpdatePage());
    case SettingsSearchDestinationKind.changelog:
      await pushPage(const ChangelogPage());
    case SettingsSearchDestinationKind.logRecording:
      await pushPage(const LogRecordingPage());
    case SettingsSearchDestinationKind.supportDeveloperSheet:
      await showSupportDeveloperSheet(context);
  }
}
