/// 设置搜索精准定位用的稳定锚点 ID，供目录声明与目标页面里的
/// `SettingsSpotlightTarget` 共用，避免散写字符串常量。
abstract final class SettingsSpotlightIds {
  // 外观
  static const String appearanceIosLiquidGlass = 'appearance.ios_liquid_glass';
  static const String appearanceThemeMode = 'appearance.theme_mode';
  static const String appearanceThemeColor = 'appearance.theme_color';
  static const String appearanceFontScale = 'appearance.font_scale';

  // 功能管理
  static const String featureCalendar = 'features.calendar';
  static const String featureAnniversaries = 'features.anniversaries';
  static const String featureTodos = 'features.todos';
  static const String featureTodoFocus = 'features.todo_focus';
  static const String featureExplore = 'features.explore';
  static const String featureNotebooks = 'features.notebooks';
  static const String featureTemplates = 'features.templates';
  static const String featureMindMaps = 'features.mind_maps';
  static const String featureTimeCapsules = 'features.time_capsules';
  static const String featureComments = 'features.comments';
  static const String featureAi = 'features.ai';
  static const String featureMcp = 'features.mcp';
  static const String featureSwipeArchive = 'features.swipe_archive';

  // 编辑器设置
  static const String editorToolbarSize = 'editor.toolbar_size';
  static const String editorToolbarAlwaysVisible =
      'editor.toolbar_always_visible';
  static const String editorOpenInEditor = 'editor.open_in_editor';
  static const String editorRememberScroll = 'editor.remember_scroll';
  static const String editorPublishOnLeave = 'editor.publish_on_leave';
  static const String editorExpandPublishPanel = 'editor.expand_publish_panel';
  static const String editorManualSave = 'editor.manual_save';
  static const String editorDefaultThumbnail = 'editor.default_thumbnail';
  static const String editorAutoLocation = 'editor.auto_location';
  static const String editorDayPhotoSuggestions =
      'editor.day_photo_suggestions';

  // 正文字体与排版
  static const String typographyApplyToApp = 'typography.apply_to_app';
  static const String typographyPangu = 'typography.pangu';

  // 标签管理
  static const String tagFilterMemory = 'tags.filter_memory';

  // 待办设置
  static const String todoShowCompleted = 'todo.show_completed';
  static const String todoDefaultView = 'todo.default_view';
  static const String todoRepeatLead = 'todo.repeat_lead';
  static const String todoDefaultList = 'todo.default_list';
  static const String todoSmartParse = 'todo.smart_parse';
  static const String todoSwipeActions = 'todo.swipe_actions';
  static const String todoReminders = 'todo.reminders';
  static const String todoDigest = 'todo.digest';
  static const String todoSystemCalendar = 'todo.system_calendar';
  static const String todoHideContent = 'todo.hide_content';
  static const String todoFocusGroup = 'todo.focus_group';

  // 数据管理
  static const String dataExportBackup = 'data.export_backup';
  static const String dataImportBackup = 'data.import_backup';
  static const String dataImportJournal = 'data.import_journal';

  // 存储管理
  static const String storageLocation = 'storage.location';

  // 局域网同步
  static const String lanSyncOptions = 'lan_sync.options';

  // 应用锁与密码
  static const String appLockTriggers = 'app_lock.triggers';
  static const String appLockMethod = 'app_lock.method';
  static const String appLockPrivacy = 'app_lock.privacy';

  // AI 助手
  static const String aiModules = 'ai.modules';
  static const String aiOutputLanguage = 'ai.output_language';

  // MCP 服务
  static const String mcpAccess = 'mcp.access';
  static const String mcpPermissions = 'mcp.permissions';
}
