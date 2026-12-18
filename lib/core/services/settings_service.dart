import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../l10n/app_languages.dart';
import 'diary_typography.dart';
import 'feature_tips.dart';

export 'diary_typography.dart';

part 'settings_service_backup.dart';

const String _defaultDiaryToolbarCurrentTimeFormat = 'M月d日 HH:mm';

class SettingsService {
  static const int defaultThemeSeedColorValue = 0xFF1E6586;
  static const double defaultFontScale = 1.0;
  static const double minFontScale = 0.85;
  static const double maxFontScale = 1.25;
  static const double fontScaleStep = 0.05;
  static const int defaultDiaryCardTagLimit = 2;
  static const int minDiaryCardTagLimit = 0;
  static const int maxDiaryCardTagLimit = 20;

  static const int moodOptionCount = 10;
  static const List<String> defaultMoodOptions = <String>[
    '😭',
    '😢',
    '😞',
    '😕',
    '😐',
    '🙂',
    '😊',
    '😄',
    '😀',
    '🤩',
  ];
  SettingsService._({
    required this._prefs,
    required ThemeMode mode,
    required Color themeSeedColor,
    required DiaryTypography diaryTypography,
    required double fontScale,
    required Locale locale,
    required bool appLockEnabled,
    required bool tagFilterMemoryEnabled,
    required bool dayPhotoSuggestionsEnabled,
    required bool diaryToolbarAlwaysVisible,
    required bool diaryTocSidebarPinned,
    required String? diaryToolbarSizeRaw,
    required int diaryCardTagLimit,
    required String? diaryToolbarOrderRaw,
    required String? diaryToolbarHiddenItemsRaw,
    required String? diaryToolbarCurrentTimeFormatRaw,
    required String? moodOptionsRaw,
    required String? moodColorsRaw,
    required String? calendarDisplayOptionsRaw,
    required String? diaryCardStyleRaw,
    required String? diaryPreviewStyleRaw,
    required String? diaryCodeBlockStyleRaw,
    required String? homeBarStyleRaw,
    required String? appSurfaceRaw,
    required String? diaryTemplatePrefsRaw,
    required String? diarySavedColorsRaw,
    required String? appFeaturesRaw,
    required String? exploreLayoutRaw,
    required String? diaryCreatePrefsRaw,
    required String? diaryEditPrefsRaw,
    required String? todoSettingsRaw,
    required String? aiPrefsRaw,
    required String? dayStartSettingsRaw,
    required String? appLockOptionsRaw,
    required String? homeWidgetsRaw,
    required String? todoSystemCalendarRaw,
    required String? onboardingRaw,
  }) : themeModeNotifier = ValueNotifier<ThemeMode>(mode),
       themeSeedColorNotifier = ValueNotifier<Color>(themeSeedColor),
       diaryTypographyNotifier = ValueNotifier<DiaryTypography>(
         diaryTypography,
       ),
       fontScaleNotifier = ValueNotifier<double>(fontScale),
       localeNotifier = ValueNotifier<Locale>(locale),
       appLockEnabledNotifier = ValueNotifier<bool>(appLockEnabled),
       tagFilterMemoryEnabledNotifier = ValueNotifier<bool>(
         tagFilterMemoryEnabled,
       ),
       dayPhotoSuggestionsEnabledNotifier = ValueNotifier<bool>(
         dayPhotoSuggestionsEnabled,
       ),
       diaryToolbarAlwaysVisibleNotifier = ValueNotifier<bool>(
         diaryToolbarAlwaysVisible,
       ),
       diaryTocSidebarPinnedNotifier = ValueNotifier<bool>(
         diaryTocSidebarPinned,
       ),
       diaryToolbarSizeRawNotifier = ValueNotifier<String?>(
         diaryToolbarSizeRaw,
       ),
       diaryCardTagLimitNotifier = ValueNotifier<int>(diaryCardTagLimit),
       diaryToolbarOrderRawNotifier = ValueNotifier<String?>(
         diaryToolbarOrderRaw,
       ),
       diaryToolbarHiddenItemsRawNotifier = ValueNotifier<String?>(
         diaryToolbarHiddenItemsRaw,
       ),
       diaryToolbarCurrentTimeFormatRawNotifier = ValueNotifier<String?>(
         diaryToolbarCurrentTimeFormatRaw,
       ),
       moodOptionsRawNotifier = ValueNotifier<String?>(moodOptionsRaw),
       moodColorsRawNotifier = ValueNotifier<String?>(moodColorsRaw),
       calendarDisplayOptionsRawNotifier = ValueNotifier<String?>(
         calendarDisplayOptionsRaw,
       ),
       diaryCardStyleRawNotifier = ValueNotifier<String?>(diaryCardStyleRaw),
       diaryPreviewStyleRawNotifier = ValueNotifier<String?>(
         diaryPreviewStyleRaw,
       ),
       diaryCodeBlockStyleRawNotifier = ValueNotifier<String?>(
         diaryCodeBlockStyleRaw,
       ),
       homeBarStyleRawNotifier = ValueNotifier<String?>(homeBarStyleRaw),
       appSurfaceRawNotifier = ValueNotifier<String?>(appSurfaceRaw),
       diaryTemplatePrefsRawNotifier = ValueNotifier<String?>(
         diaryTemplatePrefsRaw,
       ),
       diarySavedColorsRawNotifier = ValueNotifier<String?>(
         diarySavedColorsRaw,
       ),
       appFeaturesRawNotifier = ValueNotifier<String?>(appFeaturesRaw),
       exploreLayoutRawNotifier = ValueNotifier<String?>(exploreLayoutRaw),
       diaryCreatePrefsRawNotifier = ValueNotifier<String?>(
         diaryCreatePrefsRaw,
       ),
       diaryEditPrefsRawNotifier = ValueNotifier<String?>(diaryEditPrefsRaw),
       todoSettingsRawNotifier = ValueNotifier<String?>(todoSettingsRaw),
       aiPrefsRawNotifier = ValueNotifier<String?>(aiPrefsRaw),
       dayStartSettingsRawNotifier = ValueNotifier<String?>(
         dayStartSettingsRaw,
       ),
       appLockOptionsRawNotifier = ValueNotifier<String?>(appLockOptionsRaw),
       homeWidgetsRawNotifier = ValueNotifier<String?>(homeWidgetsRaw),
       todoSystemCalendarRawNotifier = ValueNotifier<String?>(
         todoSystemCalendarRaw,
       ),
       onboardingRawNotifier = ValueNotifier<String?>(onboardingRaw);

  final SharedPreferences _prefs;
  final ValueNotifier<ThemeMode> themeModeNotifier;
  final ValueNotifier<Color> themeSeedColorNotifier;

  /// 日记正文排版（编辑 / 预览 / 发布三处共用）。
  final ValueNotifier<DiaryTypography> diaryTypographyNotifier;
  final ValueNotifier<double> fontScaleNotifier;
  final ValueNotifier<Locale> localeNotifier;
  final ValueNotifier<bool> appLockEnabledNotifier;
  final ValueNotifier<bool> tagFilterMemoryEnabledNotifier;

  /// 补写过去某天的日记时，是否在编辑页列出相册里这天拍的照片（默认开）。
  /// 与相册权限一样属于本机偏好，不随备份导出。
  final ValueNotifier<bool> dayPhotoSuggestionsEnabledNotifier;

  /// 编辑器悬浮工具栏是否常驻页面底部、不随软键盘出现与消失（默认关）。
  /// 是否接实体键盘因设备而异，属于本机偏好，不随备份导出。
  final ValueNotifier<bool> diaryToolbarAlwaysVisibleNotifier;

  /// 宽窗口下标题目录是否常驻右侧边栏（默认开；收起为边缘细条时为 false）。
  /// 属于当前设备的窗口阅读偏好，不随备份导出、不参与同步。
  final ValueNotifier<bool> diaryTocSidebarPinnedNotifier;

  /// 编辑器工具栏大小的存储值（`DiaryToolbarSize.storageKey`，解码在 UI 层）。
  /// 本机偏好，不随备份导出；未设置为 null（标准大小）。
  final ValueNotifier<String?> diaryToolbarSizeRawNotifier;
  final ValueNotifier<int> diaryCardTagLimitNotifier;
  final ValueNotifier<String?> diaryToolbarOrderRawNotifier;
  final ValueNotifier<String?> diaryToolbarHiddenItemsRawNotifier;
  final ValueNotifier<String?> diaryToolbarCurrentTimeFormatRawNotifier;

  /// 心情符号（10 个，JSON 数组）；未设置为 null（默认符号）。随备份导出，
  /// 局域网同步时始终同步（日记里存的是符号本身，见 docs/lan_sync.md §2.2
  /// prefs 行）。
  final ValueNotifier<String?> moodOptionsRawNotifier;

  /// 心情颜色（单个 JSON 字符串，按心情槽位稀疏记录用户改过的颜色）；解析
  /// 与默认色板由 `DiaryMoodColors` 负责，服务层只保存原文。与心情符号一样
  /// 随备份导出、局域网同步时始终同步。
  final ValueNotifier<String?> moodColorsRawNotifier;

  /// 日历页显示选项（单个 JSON 字符串）；解析与默认值由日历模块负责，
  /// 服务层只保存原文，不依赖 UI 模型。
  final ValueNotifier<String?> calendarDisplayOptionsRawNotifier;

  /// 日记卡片样式设置（单个 JSON 字符串：当前样式 + 已保存的样式）；解析与
  /// 默认值由日记模块负责，服务层只保存原文。
  final ValueNotifier<String?> diaryCardStyleRawNotifier;

  /// 日记预览页设置（单个 JSON 字符串：当前样式 + 已保存的样式 + 阅读行为）；
  /// 解析与默认值由日记模块负责，服务层只保存原文。
  final ValueNotifier<String?> diaryPreviewStyleRawNotifier;

  /// 正文代码块样式（单个 JSON 字符串：配色、明暗、行号、标题栏、字体等）；
  /// 解析与默认值由日记模块（`DiaryCodeBlockStyle`）负责，服务层只保存原文。
  final ValueNotifier<String?> diaryCodeBlockStyleRawNotifier;

  /// 首页栏样式设置（单个 JSON 字符串：当前样式 + 已保存的样式 + 栏的行为，
  /// 悬浮底栏与各 Tab 顶栏的玻璃参数等）；解析与默认值由首页模块
  /// （`HomeBarSettings`）负责，服务层只保存原文。
  final ValueNotifier<String?> homeBarStyleRawNotifier;

  /// 设备级的原生组件偏好。独立于样式库和背景材质，不进备份或局域网同步。
  late final ValueNotifier<bool> iosLiquidGlassEnabledNotifier = ValueNotifier(
    _readIosLiquidGlassEnabled(),
  );

  /// 背景与材质（单个 JSON 字符串：全局 / 各区域背景、各类组件的经典 /
  /// 玻璃材质）；解析与默认值由 `AppSurfaceSettings` 负责，服务层只保存原文。
  /// 背景图本身存于托管目录 `app_backgrounds/`，这里只有文件名。
  final ValueNotifier<String?> appSurfaceRawNotifier;

  /// 日记模板偏好（单个 JSON 字符串：建议条开关、自动套用的模板、隐藏的
  /// 内置模板、最近使用）；解析与默认值由模板模块负责，服务层只保存原文。
  /// 用户模板本身存在数据库 `diary_templates` 表里。
  final ValueNotifier<String?> diaryTemplatePrefsRawNotifier;

  /// 编辑器颜色面板的“我的颜色”（单个 JSON 字符串，文字色与背景色各一组）；
  /// 解析与上限由日记模块（`DiarySavedColors`）负责。
  final ValueNotifier<String?> diarySavedColorsRawNotifier;

  /// 功能管理（单个 JSON 字符串：日历、探索、日记本、纪念日、模板、时间胶囊
  /// 各自是否开启）；解析与默认值由 `AppFeatures` 负责，服务层只保存原文。
  /// 用 notifier 是因为首页底栏与各处入口要在开关变化（含备份恢复与失败
  /// 回滚）时立即重建。
  final ValueNotifier<String?> appFeaturesRawNotifier;

  /// 探索页布局（单个 JSON 字符串：卡片顺序与设置、外观、我的布局与统计
  /// 范围）；解析与默认值由 `ExploreSettings` 负责，服务层只保存原文。
  final ValueNotifier<String?> exploreLayoutRawNotifier;

  /// 新建日记的偏好（单个 JSON 字符串，目前只有“返回时”怎样处理这篇）；
  /// 解析与默认值由 `DiaryCreatePrefs` 负责，服务层只保存原文。随备份导出。
  final ValueNotifier<String?> diaryCreatePrefsRawNotifier;

  /// 编辑已有日记的偏好（单个 JSON 字符串，目前只有自动 / 手动保存）；
  /// 解析与默认值由 `DiaryEditPrefs` 负责，服务层只保存原文。随备份导出。
  final ValueNotifier<String?> diaryEditPrefsRawNotifier;

  /// 待办的偏好（单个 JSON 字符串：显示已完成、默认清单、排序、全天待办的
  /// 默认提醒时间、稍后提醒时长、锁屏隐藏内容）；解析与默认值由
  /// `TodoSettings` 负责，服务层只保存原文。随备份导出。
  final ValueNotifier<String?> todoSettingsRawNotifier;

  /// AI 助手的偏好（单个 JSON 字符串：各模块开关、人设、写作指令、关于我、
  /// 输出、隐私、回顾与对话的设置）；解析与默认值由 `AiPreferences` 负责，
  /// 服务层只保存原文。**不含任何密钥**：服务商与 API 密钥只在本机的
  /// `AiProviderStore`，所以这一项可以随备份导出与“同步设置”同步。
  final ValueNotifier<String?> aiPrefsRawNotifier;

  /// 新的一天开始时间（跨日分界，单个 JSON 字符串：分界整点 0–6、日记 / 待办
  /// 生效范围与跨日时刻展示方式）；解析与默认值由 `DayStartSettings` 负责，
  /// 随备份导出与局域网“同步设置”同步。
  final ValueNotifier<String?> dayStartSettingsRawNotifier;

  /// 应用锁的上锁时机与隐私选项（单个 JSON 字符串：离开后多久上锁、锁屏 /
  /// 闲置时上锁、自动弹出验证、防截屏）；解析与默认值由 `AppLockOptions`
  /// 负责，服务层只保存原文。本机偏好：不随备份导出、不参与同步，所以不在
  /// 备份快照的键列表里。
  final ValueNotifier<String?> appLockOptionsRawNotifier;

  /// 桌面小组件的设置（单个 JSON 字符串：桌面上各实例的种类、外观与内容，
  /// 以及等待领取的“添加到桌面”配置）；解析由 `HomeWidgetSettings` 负责。
  /// 本机偏好：实例按启动器分配的 id 记，换设备没有意义，不随备份导出、
  /// 不参与同步，所以不在备份快照的键列表里。
  final ValueNotifier<String?> homeWidgetsRawNotifier;

  /// 待办提醒联动本地日历的本机配置（单个 JSON 字符串：开关、目标系统日历 id、
  /// 同步天数与是否包含打卡）；解析由 `TodoSystemCalendarSettings` 负责。
  /// 本机专属：不同设备的系统日历 id 与授权状态独立，且避免多端同步时向同一
  /// 云日历重复写入，因此不随备份导出、不参与局域网同步。
  final ValueNotifier<String?> todoSystemCalendarRawNotifier;

  /// 首次启动欢迎页与协议同意状态（单个 JSON 字符串，格式与容错见
  /// `OnboardingPreferences`）。本机专属：不随备份导出、不参与同步，不在
  /// 备份快照（`captureBackupSnapshot`）的键列表里。
  final ValueNotifier<String?> onboardingRawNotifier;

  /// 首次引导状态键（公开给启动与测试构造初始状态使用）。
  static const String onboardingKey = 'app.settings.onboarding';

  static const _keyThemeMode = 'app.settings.theme_mode';
  static const _keyThemeSeedColorValue = 'app.settings.theme_seed_color_value';
  // 旧版“标签页切换曲线”（首页切页改为弹簧后移除）；启动时删除。
  static const _keyLegacyHomeTabSwitchCurve =
      'app.settings.home_tab_switch_curve';
  static const _keyDiaryTypography = 'app.settings.diary_typography';
  // 旧版三档预设，只在启动迁移时读取一次，迁移后删除。
  static const _keyLegacyEditorBodyFontSizePreset =
      'app.settings.editor_body_font_size_preset';
  static const _keyLegacyEditorBodyLineHeightPreset =
      'app.settings.editor_body_line_height_preset';
  static const _keyFontScale = 'app.settings.font_scale';
  static const _keyDiarySortMode = 'app.settings.diary_sort_mode';
  static const _keyDiaryLayoutMode = 'app.settings.diary_layout_mode';
  static const _keyDiaryToolbarOrder = 'app.settings.diary_toolbar_order';
  static const _keyDiaryToolbarHiddenItems =
      'app.settings.diary_toolbar_hidden_items';
  static const _keyDiaryToolbarCurrentTimeFormat =
      'app.settings.diary_toolbar_current_time_format';
  static const _keyMoodOptions = 'app.settings.mood_options';
  static const _keyMoodColors = 'app.settings.mood_colors';
  static const _keyTagFilterMemoryEnabled =
      'app.settings.tag_filter_memory_enabled';
  static const _keyDayPhotoSuggestionsEnabled =
      'app.settings.day_photo_suggestions_enabled';
  static const _keyDiaryToolbarAlwaysVisible =
      'app.settings.diary_toolbar_always_visible';
  static const _keyDiaryTocSidebarPinned =
      'app.settings.diary_toc_sidebar_pinned';
  static const _keyDiaryToolbarSize = 'app.settings.diary_toolbar_size';
  static const _keyRememberedTagFilterIds =
      'app.settings.remembered_tag_filter_ids';

  /// 首页“日记”页上次所在的范围（日记本 / 章节 / 未收录），冷启动时恢复。
  /// 本机偏好：记的是这台设备上的浏览位置，不随备份导出、不参与同步。
  static const _keyHomeLastScope = 'app.settings.home_last_scope';

  /// 日记预览与阅读式编辑页的滚动位置记忆（单个 JSON 字符串，LRU 有界，格式
  /// 与容错见 `DiaryScrollPositions`）。本机偏好：记的是这台设备上的阅读位置，
  /// 不随备份导出、不参与同步，所以不在备份快照（`captureBackupSnapshot`）里。
  static const _keyDiaryScrollPositions = 'app.settings.diary_scroll_positions';

  /// 一次性功能提示的进度（单个 JSON 字符串，格式与容错见 `FeatureTips`）。
  /// 本机偏好：记的是用这台设备的人见过、用过没有，不随备份导出、不参与
  /// 同步，所以不在备份快照（`captureBackupSnapshot`）的键列表里。
  static const _keyFeatureTips = 'app.settings.feature_tips';

  /// 搜索页的最近搜索与结果排序（单个 JSON 字符串，格式与容错见
  /// `DiarySearchPreferences`）。本机偏好：搜过什么只属于这台设备，不随
  /// 备份导出、不参与同步，所以不在备份快照（`captureBackupSnapshot`）的
  /// 键列表里。
  static const _keyDiarySearchPreferences = 'app.search.preferences';

  /// 设置搜索页的最近搜索记录（单个 JSON 字符串，格式与容错见
  /// `SettingsSearchPreferences`）。本机偏好：不随备份导出、不参与同步，
  /// 所以不在备份快照（`captureBackupSnapshot`）的键列表里。
  static const _keySettingsSearchPreferences = 'app.settings.settings_search';

  /// 存储管理页的排序、视图与压缩档位（单个 JSON 字符串，格式与容错见
  /// `StoragePreferences`）。本机偏好：不随备份导出、不参与同步，不在备份
  /// 快照（`captureBackupSnapshot`）的键列表里。
  static const _keyStoragePreferences = 'app.settings.storage_manager';
  static const _keyDiaryCardTagLimit = 'app.settings.diary_card_tag_limit';
  static const _keyCalendarDisplayOptions =
      'app.settings.calendar_display_options';
  static const _keyDiaryCardStyle = 'app.settings.diary_card_style';
  static const _keyDiaryPreviewStyle = 'app.settings.diary_preview_style';
  static const _keyDiaryCodeBlockStyle = 'app.settings.diary_code_block_style';
  static const _keyHomeBarStyle = 'app.settings.home_bar_style';
  static const _keyIosLiquidGlass = 'app.settings.ios_liquid_glass';
  static const _keyAppSurface = 'app.settings.app_surface';
  static const _keyDiaryTemplatePrefs = 'app.settings.diary_template_prefs';
  // 键名沿用早先“最近颜色”的叫法，已有记录原样成为我的颜色。
  static const _keyDiarySavedColors = 'app.settings.diary_recent_colors';
  static const _keyDiaryShareOptions = 'app.settings.diary_share_options';
  static const _keyDiaryExportOptions = 'app.settings.diary_export_options';
  static const _keyAppFeatures = 'app.settings.app_features';
  static const _keyExploreLayout = 'app.settings.explore_layout';
  static const _keyDiaryCreatePrefs = 'app.settings.diary_create_prefs';
  static const _keyDiaryEditPrefs = 'app.settings.diary_edit_prefs';
  static const _keyTodoSettings = 'app.settings.todos';
  static const _keyAiPrefs = 'app.settings.ai_prefs';
  static const _keyDayStartSettings = 'app.settings.day_start';

  static const _keyTagOrder = 'app.settings.tag_order';
  static const _keyTagPickerSort = 'app.settings.tag_picker_sort';
  // 草稿箱之前的单份新建草稿：只作迁移来源（见 migrateLegacyCreateDraft），
  // 不再写入；迁移成功或覆盖恢复后清除。
  static const _keyCreateDiaryDraft = 'app.settings.diary_create_draft';
  static const _keyDiaryLocationPrecision =
      'app.settings.diary_location_precision';
  // 旧版更新检查记录的镜像序号，已并入 [_keyAppUpdatePreferences]；启动时删除。
  static const _keyLegacyReleaseMirrorStartIndex =
      'app.settings.release_mirror_start_index';
  static const _keyAppUpdatePreferences = 'app.update.preferences';
  static const _keyAppLocaleCode = 'app.settings.locale_code';
  static const _keyAppLockEnabled = 'app.settings.app_lock_enabled';
  static const _keyAppLockOptions = 'app.settings.app_lock_options';
  static const _keyHomeWidgets = 'app.settings.home_widgets';
  static const _keyTodoSystemCalendar = 'app.settings.todo_system_calendar';

  static Future<SettingsService> create() async {
    final prefs = await SharedPreferences.getInstance();
    final storedOnboarding = prefs.get(onboardingKey);
    final mode = _parseMode(prefs.getString(_keyThemeMode));
    final themeSeedColorValue =
        prefs.getInt(_keyThemeSeedColorValue) ?? defaultThemeSeedColorValue;
    final diaryTypography = await _loadDiaryTypography(prefs);
    final fontScale = _normalizeFontScale(
      prefs.getDouble(_keyFontScale) ?? defaultFontScale,
    );
    if (!prefs.containsKey(_keyFontScale)) {
      await prefs.setDouble(_keyFontScale, fontScale);
    }
    if (prefs.containsKey(_keyLegacyReleaseMirrorStartIndex)) {
      await prefs.remove(_keyLegacyReleaseMirrorStartIndex);
    }
    if (prefs.containsKey(_keyLegacyHomeTabSwitchCurve)) {
      await prefs.remove(_keyLegacyHomeTabSwitchCurve);
    }
    final storedLocaleCode = _normalizeLocaleCode(
      prefs.getString(_keyAppLocaleCode),
    );
    final localeCode =
        storedLocaleCode ?? _resolveInitialLocaleCodeFromSystem();
    if (storedLocaleCode == null) {
      await prefs.setString(_keyAppLocaleCode, localeCode);
    }
    final appLockEnabled = prefs.getBool(_keyAppLockEnabled) ?? false;
    final tagFilterMemoryEnabled =
        prefs.getBool(_keyTagFilterMemoryEnabled) ?? false;
    final storedDayPhotoSuggestions = prefs.get(_keyDayPhotoSuggestionsEnabled);
    final storedToolbarAlwaysVisible = prefs.get(_keyDiaryToolbarAlwaysVisible);
    final storedDiaryTocSidebarPinned = prefs.get(_keyDiaryTocSidebarPinned);
    final storedToolbarSize = prefs.get(_keyDiaryToolbarSize);
    final storedDiaryCardTagLimit = prefs.get(_keyDiaryCardTagLimit);
    final diaryCardTagLimit = _normalizeDiaryCardTagLimit(
      storedDiaryCardTagLimit is int
          ? storedDiaryCardTagLimit
          : defaultDiaryCardTagLimit,
    );
    if (storedDiaryCardTagLimit is! int ||
        storedDiaryCardTagLimit != diaryCardTagLimit) {
      await prefs.setInt(_keyDiaryCardTagLimit, diaryCardTagLimit);
    }
    // getString 遇到类型不符的旧值会抛异常；卡片样式只是外观偏好，读不出来
    // 就按默认样式展示，不能让它阻断启动。
    final storedDiaryCardStyle = prefs.get(_keyDiaryCardStyle);
    final storedDiaryPreviewStyle = prefs.get(_keyDiaryPreviewStyle);
    final storedDiaryCodeBlockStyle = prefs.get(_keyDiaryCodeBlockStyle);
    final storedHomeBarStyle = prefs.get(_keyHomeBarStyle);
    final storedAppSurface = prefs.get(_keyAppSurface);
    final storedDiaryTemplatePrefs = prefs.get(_keyDiaryTemplatePrefs);
    final storedDiarySavedColors = prefs.get(_keyDiarySavedColors);
    final storedAppFeatures = prefs.get(_keyAppFeatures);
    final storedExploreLayout = prefs.get(_keyExploreLayout);
    final storedDiaryCreatePrefs = prefs.get(_keyDiaryCreatePrefs);
    final storedDiaryEditPrefs = prefs.get(_keyDiaryEditPrefs);
    final storedTodoSettings = prefs.get(_keyTodoSettings);
    final storedAiPrefs = prefs.get(_keyAiPrefs);
    final storedDayStartSettings = prefs.get(_keyDayStartSettings);
    final storedAppLockOptions = prefs.get(_keyAppLockOptions);
    final storedHomeWidgets = prefs.get(_keyHomeWidgets);
    final storedTodoSystemCalendar = prefs.get(_keyTodoSystemCalendar);
    return SettingsService._(
      prefs: prefs,
      mode: mode,
      themeSeedColor: Color(themeSeedColorValue),
      diaryTypography: diaryTypography,
      fontScale: fontScale,
      locale: _localeFromCode(localeCode),
      appLockEnabled: appLockEnabled,
      tagFilterMemoryEnabled: tagFilterMemoryEnabled,
      dayPhotoSuggestionsEnabled: storedDayPhotoSuggestions is bool
          ? storedDayPhotoSuggestions
          : true,
      diaryToolbarAlwaysVisible: storedToolbarAlwaysVisible is bool
          ? storedToolbarAlwaysVisible
          : false,
      diaryTocSidebarPinned: storedDiaryTocSidebarPinned is bool
          ? storedDiaryTocSidebarPinned
          : true,
      diaryToolbarSizeRaw: storedToolbarSize is String
          ? storedToolbarSize
          : null,
      diaryCardTagLimit: diaryCardTagLimit,
      diaryToolbarOrderRaw: prefs.getString(_keyDiaryToolbarOrder),
      diaryToolbarHiddenItemsRaw: prefs.getString(_keyDiaryToolbarHiddenItems),
      diaryToolbarCurrentTimeFormatRaw:
          prefs.getString(_keyDiaryToolbarCurrentTimeFormat) ??
          _defaultDiaryToolbarCurrentTimeFormat,
      moodOptionsRaw: prefs.getString(_keyMoodOptions),
      moodColorsRaw: prefs.getString(_keyMoodColors),
      calendarDisplayOptionsRaw: prefs.getString(_keyCalendarDisplayOptions),
      diaryCardStyleRaw: storedDiaryCardStyle is String
          ? storedDiaryCardStyle
          : null,
      diaryPreviewStyleRaw: storedDiaryPreviewStyle is String
          ? storedDiaryPreviewStyle
          : null,
      diaryCodeBlockStyleRaw: storedDiaryCodeBlockStyle is String
          ? storedDiaryCodeBlockStyle
          : null,
      homeBarStyleRaw: storedHomeBarStyle is String ? storedHomeBarStyle : null,
      appSurfaceRaw: storedAppSurface is String ? storedAppSurface : null,
      diaryTemplatePrefsRaw: storedDiaryTemplatePrefs is String
          ? storedDiaryTemplatePrefs
          : null,
      diarySavedColorsRaw: storedDiarySavedColors is String
          ? storedDiarySavedColors
          : null,
      appFeaturesRaw: storedAppFeatures is String ? storedAppFeatures : null,
      exploreLayoutRaw: storedExploreLayout is String
          ? storedExploreLayout
          : null,
      diaryCreatePrefsRaw: storedDiaryCreatePrefs is String
          ? storedDiaryCreatePrefs
          : null,
      diaryEditPrefsRaw: storedDiaryEditPrefs is String
          ? storedDiaryEditPrefs
          : null,
      todoSettingsRaw: storedTodoSettings is String ? storedTodoSettings : null,
      aiPrefsRaw: storedAiPrefs is String ? storedAiPrefs : null,
      dayStartSettingsRaw: storedDayStartSettings is String
          ? storedDayStartSettings
          : null,
      appLockOptionsRaw: storedAppLockOptions is String
          ? storedAppLockOptions
          : null,
      homeWidgetsRaw: storedHomeWidgets is String ? storedHomeWidgets : null,
      todoSystemCalendarRaw: storedTodoSystemCalendar is String
          ? storedTodoSystemCalendar
          : null,
      onboardingRaw: storedOnboarding is String ? storedOnboarding : null,
    );
  }

  bool _readIosLiquidGlassEnabled() {
    final raw = _prefs.get(_keyIosLiquidGlass);
    if (raw is! String) return true;
    try {
      final json = jsonDecode(raw);
      return json is! Map || json['enabled'] != false;
    } on FormatException {
      return true;
    }
  }

  Future<void> setIosLiquidGlassEnabled(bool enabled) async {
    final notifier = iosLiquidGlassEnabledNotifier;
    await _writePreference(
      _prefs.setString(_keyIosLiquidGlass, jsonEncode({'enabled': enabled})),
    );
    notifier.value = enabled;
  }

  /// 设置主题模式
  Future<void> setThemeMode(ThemeMode mode) async {
    themeModeNotifier.value = mode;
    await _writePreference(_prefs.setString(_keyThemeMode, mode.name));
  }

  Future<void> setThemeSeedColor(Color color) async {
    final value = color.toARGB32();
    themeSeedColorNotifier.value = Color(value);
    await _writePreference(_prefs.setInt(_keyThemeSeedColorValue, value));
  }

  Future<void> setDiaryTypography(DiaryTypography typography) async {
    // 经 copyWith 归一化：调用方直接构造的越界值不会落盘。
    final normalized = typography.copyWith();
    diaryTypographyNotifier.value = normalized;
    await _writePreference(
      _prefs.setString(_keyDiaryTypography, normalized.toRaw()),
    );
  }

  Future<void> setFontScale(double scale) async {
    final normalized = _normalizeFontScale(scale);
    fontScaleNotifier.value = normalized;
    await _writePreference(_prefs.setDouble(_keyFontScale, normalized));
  }

  String get diarySortModeRaw =>
      _prefs.getString(_keyDiarySortMode) ?? 'updatedDesc';

  /// 首页日记布局，没选过时默认瀑布流：列表的卡片可左滑归档，与左右滑动
  /// 切换 Tab、上下滑动时的斜向手势容易混淆而误归档（#311）；瀑布流不挂
  /// 侧滑。解析与未知值回落见 `DiaryViewPreferences`。
  String get diaryLayoutModeRaw =>
      _prefs.getString(_keyDiaryLayoutMode) ?? 'waterfall';

  String? get diaryToolbarOrderRaw => diaryToolbarOrderRawNotifier.value;
  String? get diaryToolbarHiddenItemsRaw =>
      diaryToolbarHiddenItemsRawNotifier.value;
  String? get diaryToolbarCurrentTimeFormatRaw =>
      diaryToolbarCurrentTimeFormatRawNotifier.value;
  String? get moodOptionsRaw => moodOptionsRawNotifier.value;
  String? get moodColorsRaw => moodColorsRawNotifier.value;
  String? get calendarDisplayOptionsRaw =>
      calendarDisplayOptionsRawNotifier.value;
  String? get diaryCardStyleRaw => diaryCardStyleRawNotifier.value;
  String? get diaryPreviewStyleRaw => diaryPreviewStyleRawNotifier.value;
  String? get diaryCodeBlockStyleRaw => diaryCodeBlockStyleRawNotifier.value;
  String? get homeBarStyleRaw => homeBarStyleRawNotifier.value;
  String? get appSurfaceRaw => appSurfaceRawNotifier.value;
  String? get diaryTemplatePrefsRaw => diaryTemplatePrefsRawNotifier.value;

  String? get diarySavedColorsRaw => diarySavedColorsRawNotifier.value;
  String? get appFeaturesRaw => appFeaturesRawNotifier.value;
  String? get exploreLayoutRaw => exploreLayoutRawNotifier.value;

  String? get diaryCreatePrefsRaw => diaryCreatePrefsRawNotifier.value;
  String? get diaryEditPrefsRaw => diaryEditPrefsRawNotifier.value;
  String? get todoSettingsRaw => todoSettingsRawNotifier.value;
  String? get aiPrefsRaw => aiPrefsRawNotifier.value;
  String? get dayStartSettingsRaw => dayStartSettingsRawNotifier.value;
  List<String> get moodOptions =>
      decodeMoodOptions(moodOptionsRawNotifier.value);
  int get diaryCardTagLimit => diaryCardTagLimitNotifier.value;
  String? get tagOrderRaw => _prefs.getString(_keyTagOrder);

  /// 发布面板标签子页的排序方式（枚举名）；解析与未知值回退由日记模块
  /// （`TagPickerSort`）负责。类型不符的旧值按未设置处理。
  String? get tagPickerSortRaw {
    final value = _prefs.get(_keyTagPickerSort);
    return value is String ? value : null;
  }

  bool get isTagFilterMemoryEnabled => tagFilterMemoryEnabledNotifier.value;
  bool get isDayPhotoSuggestionsEnabled =>
      dayPhotoSuggestionsEnabledNotifier.value;
  bool get isDiaryToolbarAlwaysVisible =>
      diaryToolbarAlwaysVisibleNotifier.value;
  bool get isDiaryTocSidebarPinned => diaryTocSidebarPinnedNotifier.value;
  String? get diaryToolbarSizeRaw => diaryToolbarSizeRawNotifier.value;

  /// 记住的标签筛选原文；类型不符的损坏值按未设置处理，避免启动读取抛出异常。
  String? get rememberedTagFilterIdsRaw {
    final value = _prefs.get(_keyRememberedTagFilterIds);
    return value is String ? value : null;
  }

  /// 上次所在的首页范围原文（格式与容错见 `HomeNotebookScopeMemory`）。
  String? get homeLastScopeRaw => _prefs.getString(_keyHomeLastScope);

  /// 日记滚动位置记忆原文；类型不符的旧值按未设置处理。
  String? get diaryScrollPositionsRaw {
    final value = _prefs.get(_keyDiaryScrollPositions);
    return value is String ? value : null;
  }

  /// 一次性功能提示的进度原文；类型不符的旧值按未设置处理。
  String? get featureTipsRaw {
    final value = _prefs.get(_keyFeatureTips);
    return value is String ? value : null;
  }

  /// 搜索页偏好原文；类型不符的旧值按未设置处理。
  String? get diarySearchPreferencesRaw {
    final value = _prefs.get(_keyDiarySearchPreferences);
    return value is String ? value : null;
  }

  /// 设置搜索页偏好原文；类型不符的旧值按未设置处理。
  String? get settingsSearchPreferencesRaw {
    final value = _prefs.get(_keySettingsSearchPreferences);
    return value is String ? value : null;
  }

  /// 存储管理偏好原文；类型不符的旧值按未设置处理。
  String? get storagePreferencesRaw {
    final value = _prefs.get(_keyStoragePreferences);
    return value is String ? value : null;
  }

  String? get createDiaryDraftRaw => _prefs.getString(_keyCreateDiaryDraft);

  /// 最近一次选择的日记地址层级，新建日记沿用；原样保存枚举名，解析与
  /// 未知值回退由日记模块负责，服务层不依赖 UI 模型。
  String? get diaryLocationPrecisionRaw =>
      _prefs.getString(_keyDiaryLocationPrecision);

  /// 分享面板的内容开关（单个 JSON 字符串）；解析与默认值由日记模块负责。
  /// 只在打开分享面板时读取，不需要通知。类型不符的旧值按未设置处理。
  String? get diaryShareOptionsRaw {
    final value = _prefs.get(_keyDiaryShareOptions);
    return value is String ? value : null;
  }

  /// 导出面板上次的格式与开关（单个 JSON 字符串）；解析由日记模块负责。
  String? get diaryExportOptionsRaw {
    final value = _prefs.get(_keyDiaryExportOptions);
    return value is String ? value : null;
  }

  /// 应用更新的本机偏好（单个 JSON 字符串，见 `AppUpdatePreferences`）；
  /// 只描述本机，不随备份导出。类型不符的旧值按未设置处理。
  String? get appUpdatePreferencesRaw {
    final value = _prefs.get(_keyAppUpdatePreferences);
    return value is String ? value : null;
  }

  Future<void> setDiarySortModeRaw(String value) async {
    await _writePreference(_prefs.setString(_keyDiarySortMode, value));
  }

  Future<void> setDiaryLayoutModeRaw(String value) async {
    await _writePreference(_prefs.setString(_keyDiaryLayoutMode, value));
  }

  Future<void> setDiaryToolbarOrderRaw(String value) async {
    diaryToolbarOrderRawNotifier.value = value;
    await _writePreference(_prefs.setString(_keyDiaryToolbarOrder, value));
  }

  /// 回到未设置（默认工具栏顺序）。局域网同步把对方“从没设置过”的值写到
  /// 本机时使用：`BackupSettings.restore` 遇到空值什么也不做。
  Future<void> clearDiaryToolbarOrderRaw() async {
    diaryToolbarOrderRawNotifier.value = null;
    await _writePreference(_prefs.remove(_keyDiaryToolbarOrder));
  }

  Future<void> setDiaryToolbarHiddenItemsRaw(String value) async {
    final normalized = value.trim();
    diaryToolbarHiddenItemsRawNotifier.value = normalized.isEmpty
        ? null
        : normalized;
    if (normalized.isEmpty) {
      await _writePreference(_prefs.remove(_keyDiaryToolbarHiddenItems));
      return;
    }
    await _writePreference(
      _prefs.setString(_keyDiaryToolbarHiddenItems, normalized),
    );
  }

  Future<void> setDiaryToolbarCurrentTimeFormatRaw(String value) async {
    final normalized = value.trim().isEmpty
        ? _defaultDiaryToolbarCurrentTimeFormat
        : value.trim();
    diaryToolbarCurrentTimeFormatRawNotifier.value = normalized;
    await _writePreference(
      _prefs.setString(_keyDiaryToolbarCurrentTimeFormat, normalized),
    );
  }

  Future<void> setMoodOptions(List<String> options) async {
    final encoded = encodeMoodOptions(options);
    moodOptionsRawNotifier.value = encoded;
    await _prefs.setString(_keyMoodOptions, encoded);
  }

  Future<void> resetMoodOptions() async {
    moodOptionsRawNotifier.value = null;
    await _prefs.remove(_keyMoodOptions);
  }

  /// 保存心情颜色；空值（全部为默认色）时移除该键。
  Future<void> setMoodColorsRaw(String? value) async {
    final normalized = value?.trim();
    if (normalized == null || normalized.isEmpty) {
      moodColorsRawNotifier.value = null;
      await _writePreference(_prefs.remove(_keyMoodColors));
      return;
    }
    moodColorsRawNotifier.value = normalized;
    await _writePreference(_prefs.setString(_keyMoodColors, normalized));
  }

  /// 保存日历显示选项；空值移除该键，回到默认选项。
  Future<void> setCalendarDisplayOptionsRaw(String? value) async {
    final normalized = value?.trim();
    if (normalized == null || normalized.isEmpty) {
      calendarDisplayOptionsRawNotifier.value = null;
      await _writePreference(_prefs.remove(_keyCalendarDisplayOptions));
      return;
    }
    calendarDisplayOptionsRawNotifier.value = normalized;
    await _writePreference(
      _prefs.setString(_keyCalendarDisplayOptions, normalized),
    );
  }

  /// 保存分享面板的内容开关；空值移除该键，回到默认开关。
  Future<void> setDiaryShareOptionsRaw(String? value) async {
    final normalized = value?.trim();
    if (normalized == null || normalized.isEmpty) {
      await _writePreference(_prefs.remove(_keyDiaryShareOptions));
      return;
    }
    await _writePreference(_prefs.setString(_keyDiaryShareOptions, normalized));
  }

  /// 保存导出面板的格式与开关；空值移除该键，回到默认选项。
  Future<void> setDiaryExportOptionsRaw(String? value) async {
    final normalized = value?.trim();
    if (normalized == null || normalized.isEmpty) {
      await _writePreference(_prefs.remove(_keyDiaryExportOptions));
      return;
    }
    await _writePreference(
      _prefs.setString(_keyDiaryExportOptions, normalized),
    );
  }

  /// 保存日记卡片样式设置；空值移除该键，回到默认样式。
  Future<void> setDiaryCardStyleRaw(String? value) async {
    final normalized = value?.trim();
    if (normalized == null || normalized.isEmpty) {
      diaryCardStyleRawNotifier.value = null;
      await _writePreference(_prefs.remove(_keyDiaryCardStyle));
      return;
    }
    diaryCardStyleRawNotifier.value = normalized;
    await _writePreference(_prefs.setString(_keyDiaryCardStyle, normalized));
  }

  /// 保存日记预览页设置；空值移除该键，回到默认外观与阅读行为。
  Future<void> setDiaryPreviewStyleRaw(String? value) async {
    final normalized = value?.trim();
    if (normalized == null || normalized.isEmpty) {
      diaryPreviewStyleRawNotifier.value = null;
      await _writePreference(_prefs.remove(_keyDiaryPreviewStyle));
      return;
    }
    diaryPreviewStyleRawNotifier.value = normalized;
    await _writePreference(_prefs.setString(_keyDiaryPreviewStyle, normalized));
  }

  /// 保存正文代码块样式；空值移除该键，回到默认样式。
  Future<void> setDiaryCodeBlockStyleRaw(String? value) async {
    final normalized = value?.trim();
    if (normalized == null || normalized.isEmpty) {
      diaryCodeBlockStyleRawNotifier.value = null;
      await _writePreference(_prefs.remove(_keyDiaryCodeBlockStyle));
      return;
    }
    diaryCodeBlockStyleRawNotifier.value = normalized;
    await _writePreference(
      _prefs.setString(_keyDiaryCodeBlockStyle, normalized),
    );
  }

  /// 保存首页栏样式设置；空值移除该键，回到默认样式与默认行为。
  Future<void> setHomeBarStyleRaw(String? value) async {
    final normalized = value?.trim();
    if (normalized == null || normalized.isEmpty) {
      homeBarStyleRawNotifier.value = null;
      await _writePreference(_prefs.remove(_keyHomeBarStyle));
      return;
    }
    homeBarStyleRawNotifier.value = normalized;
    await _writePreference(_prefs.setString(_keyHomeBarStyle, normalized));
  }

  /// 保存背景与材质设置；空值移除该键，回到无背景、全部经典材质。
  Future<void> setAppSurfaceRaw(String? value) async {
    final normalized = value?.trim();
    if (normalized == null || normalized.isEmpty) {
      appSurfaceRawNotifier.value = null;
      await _writePreference(_prefs.remove(_keyAppSurface));
      return;
    }
    appSurfaceRawNotifier.value = normalized;
    await _writePreference(_prefs.setString(_keyAppSurface, normalized));
  }

  /// 保存日记模板偏好；空值移除该键，回到默认（显示建议条、不自动套用）。
  Future<void> setDiaryTemplatePrefsRaw(String? value) async {
    final normalized = value?.trim();
    if (normalized == null || normalized.isEmpty) {
      diaryTemplatePrefsRawNotifier.value = null;
      await _writePreference(_prefs.remove(_keyDiaryTemplatePrefs));
      return;
    }
    diaryTemplatePrefsRawNotifier.value = normalized;
    await _writePreference(
      _prefs.setString(_keyDiaryTemplatePrefs, normalized),
    );
  }

  /// 保存功能管理开关；空值移除该键，回到默认（纪念日关闭，其余开启）。
  Future<void> setAppFeaturesRaw(String? value) async {
    final normalized = value?.trim();
    if (normalized == null || normalized.isEmpty) {
      appFeaturesRawNotifier.value = null;
      await _writePreference(_prefs.remove(_keyAppFeatures));
      return;
    }
    appFeaturesRawNotifier.value = normalized;
    await _writePreference(_prefs.setString(_keyAppFeatures, normalized));
  }

  /// 保存探索页布局；空值移除该键，回到默认布局与“全部”统计范围。
  Future<void> setExploreLayoutRaw(String? value) async {
    final normalized = value?.trim();
    if (normalized == null || normalized.isEmpty) {
      exploreLayoutRawNotifier.value = null;
      await _writePreference(_prefs.remove(_keyExploreLayout));
      return;
    }
    exploreLayoutRawNotifier.value = normalized;
    await _writePreference(_prefs.setString(_keyExploreLayout, normalized));
  }

  /// 保存新建日记的偏好；空值移除该键，回到默认（返回时存进草稿箱）。
  Future<void> setDiaryCreatePrefsRaw(String? value) async {
    final normalized = value?.trim();
    if (normalized == null || normalized.isEmpty) {
      diaryCreatePrefsRawNotifier.value = null;
      await _writePreference(_prefs.remove(_keyDiaryCreatePrefs));
      return;
    }
    diaryCreatePrefsRawNotifier.value = normalized;
    await _writePreference(_prefs.setString(_keyDiaryCreatePrefs, normalized));
  }

  /// 保存编辑已有日记的偏好；空值移除该键，回到默认（自动保存）。
  Future<void> setDiaryEditPrefsRaw(String? value) async {
    final normalized = value?.trim();
    if (normalized == null || normalized.isEmpty) {
      diaryEditPrefsRawNotifier.value = null;
      await _writePreference(_prefs.remove(_keyDiaryEditPrefs));
      return;
    }
    diaryEditPrefsRawNotifier.value = normalized;
    await _writePreference(_prefs.setString(_keyDiaryEditPrefs, normalized));
  }

  /// 保存待办的偏好；空值移除该键，回到默认。
  Future<void> setTodoSettingsRaw(String? value) async {
    final normalized = value?.trim();
    if (normalized == null || normalized.isEmpty) {
      todoSettingsRawNotifier.value = null;
      await _writePreference(_prefs.remove(_keyTodoSettings));
      return;
    }
    todoSettingsRawNotifier.value = normalized;
    await _writePreference(_prefs.setString(_keyTodoSettings, normalized));
  }

  /// 保存 AI 助手偏好；空值移除该键，回到默认。
  Future<void> setAiPrefsRaw(String? value) async {
    final normalized = value?.trim();
    if (normalized == null || normalized.isEmpty) {
      aiPrefsRawNotifier.value = null;
      await _writePreference(_prefs.remove(_keyAiPrefs));
      return;
    }
    aiPrefsRawNotifier.value = normalized;
    await _writePreference(_prefs.setString(_keyAiPrefs, normalized));
  }

  /// 保存跨日分界（新的一天开始时间）设置；空值移除该键，回到默认（00:00）。
  Future<void> setDayStartSettingsRaw(String? value) async {
    final normalized = value?.trim();
    if (normalized == null || normalized.isEmpty) {
      dayStartSettingsRawNotifier.value = null;
      await _writePreference(_prefs.remove(_keyDayStartSettings));
      return;
    }
    dayStartSettingsRawNotifier.value = normalized;
    await _writePreference(_prefs.setString(_keyDayStartSettings, normalized));
  }

  /// 保存颜色面板的“我的颜色”；空值移除该键（什么都没存）。
  Future<void> setDiarySavedColorsRaw(String? value) async {
    final normalized = value?.trim();
    if (normalized == null || normalized.isEmpty) {
      diarySavedColorsRawNotifier.value = null;
      await _writePreference(_prefs.remove(_keyDiarySavedColors));
      return;
    }
    diarySavedColorsRawNotifier.value = normalized;
    await _writePreference(_prefs.setString(_keyDiarySavedColors, normalized));
  }

  Future<void> setDiaryCardTagLimit(int value) async {
    final normalized = _normalizeDiaryCardTagLimit(value);
    diaryCardTagLimitNotifier.value = normalized;
    await _writePreference(_prefs.setInt(_keyDiaryCardTagLimit, normalized));
  }

  Future<void> setTagFilterMemoryEnabled(bool enabled) async {
    tagFilterMemoryEnabledNotifier.value = enabled;
    await _writePreference(_prefs.setBool(_keyTagFilterMemoryEnabled, enabled));
    if (!enabled) {
      await clearRememberedTagFilterIds();
    }
  }

  Future<void> setDayPhotoSuggestionsEnabled(bool enabled) async {
    dayPhotoSuggestionsEnabledNotifier.value = enabled;
    await _writePreference(
      _prefs.setBool(_keyDayPhotoSuggestionsEnabled, enabled),
    );
  }

  Future<void> setDiaryToolbarAlwaysVisible(bool enabled) async {
    diaryToolbarAlwaysVisibleNotifier.value = enabled;
    await _writePreference(
      _prefs.setBool(_keyDiaryToolbarAlwaysVisible, enabled),
    );
  }

  Future<void> setDiaryTocSidebarPinned(bool pinned) async {
    diaryTocSidebarPinnedNotifier.value = pinned;
    await _writePreference(_prefs.setBool(_keyDiaryTocSidebarPinned, pinned));
  }

  Future<void> setDiaryToolbarSizeRaw(String value) async {
    diaryToolbarSizeRawNotifier.value = value;
    await _writePreference(_prefs.setString(_keyDiaryToolbarSize, value));
  }

  Future<void> setRememberedTagFilterIdsRaw(String value) async {
    final normalized = value.trim();
    if (normalized.isEmpty) {
      await clearRememberedTagFilterIds();
      return;
    }
    await _writePreference(
      _prefs.setString(_keyRememberedTagFilterIds, normalized),
    );
  }

  Future<void> clearRememberedTagFilterIds() async {
    await _writePreference(_prefs.remove(_keyRememberedTagFilterIds));
  }

  /// 写入上次所在的首页范围；null（回到全部日记）删除键。
  Future<void> setHomeLastScopeRaw(String? value) async {
    await _writePreference(
      value == null
          ? _prefs.remove(_keyHomeLastScope)
          : _prefs.setString(_keyHomeLastScope, value),
    );
  }

  /// 写入日记滚动位置记忆；null 或空串时删除键。
  Future<void> setDiaryScrollPositionsRaw(String? value) async {
    final normalized = value?.trim();
    await _writePreference(
      normalized == null || normalized.isEmpty
          ? _prefs.remove(_keyDiaryScrollPositions)
          : _prefs.setString(_keyDiaryScrollPositions, normalized),
    );
  }

  Future<void> setFeatureTipsRaw(String value) async {
    await _writePreference(_prefs.setString(_keyFeatureTips, value));
  }

  /// 读出最新的整份功能提示进度，经 [change] 改动后整份写回；没有变化时
  /// 不写。几条提示共用一个键、由各自的控制器维护：各自缓存一份再整份
  /// 写回会互相覆盖，所以写之前一律从这里重新读。读与改都是同步的（偏好
  /// 有内存缓存），中间不会插进别的写入。
  Future<void> updateFeatureTips(
    FeatureTips Function(FeatureTips latest) change,
  ) async {
    final latest = FeatureTips.decode(featureTipsRaw);
    final next = change(latest);
    if (identical(next, latest)) {
      return;
    }
    await setFeatureTipsRaw(next.encode());
  }

  Future<void> setDiarySearchPreferencesRaw(String value) async {
    await _writePreference(_prefs.setString(_keyDiarySearchPreferences, value));
  }

  Future<void> setSettingsSearchPreferencesRaw(String value) async {
    await _writePreference(
      _prefs.setString(_keySettingsSearchPreferences, value),
    );
  }

  Future<void> setStoragePreferencesRaw(String value) async {
    await _writePreference(_prefs.setString(_keyStoragePreferences, value));
  }

  Future<void> setTagOrderRaw(String value) async {
    await _writePreference(_prefs.setString(_keyTagOrder, value));
  }

  Future<void> setTagPickerSortRaw(String value) async {
    await _writePreference(_prefs.setString(_keyTagPickerSort, value));
  }

  /// 回到未设置（同 [clearDiaryToolbarOrderRaw] 的用途）。
  Future<void> clearTagPickerSortRaw() async {
    await _writePreference(_prefs.remove(_keyTagPickerSort));
  }

  /// 供本地数据目录迁移重绑旧版单条草稿路径及测试构造旧草稿使用；应用内日常编辑不再写入此键。
  Future<void> setCreateDiaryDraftRaw(String value) async {
    await _writePreference(_prefs.setString(_keyCreateDiaryDraft, value));
  }

  Future<void> clearCreateDiaryDraft() async {
    await _writePreference(_prefs.remove(_keyCreateDiaryDraft));
  }

  Future<void> setDiaryLocationPrecisionRaw(String value) async {
    await _writePreference(_prefs.setString(_keyDiaryLocationPrecision, value));
  }

  /// 回到未设置（同 [clearDiaryToolbarOrderRaw] 的用途）。
  Future<void> clearDiaryLocationPrecisionRaw() async {
    await _writePreference(_prefs.remove(_keyDiaryLocationPrecision));
  }

  Future<void> setAppUpdatePreferencesRaw(String value) async {
    await _writePreference(_prefs.setString(_keyAppUpdatePreferences, value));
  }

  String get appLocaleCode => _codeFromLocale(localeNotifier.value);
  bool get isAppLockEnabled => appLockEnabledNotifier.value;
  int get themeSeedColorValue => themeSeedColorNotifier.value.toARGB32();
  DiaryTypography get diaryTypography => diaryTypographyNotifier.value;
  double get fontScaleValue => fontScaleNotifier.value;

  Future<void> setAppLocale(Locale locale) async {
    await setAppLocaleCode(_codeFromLocale(locale));
  }

  Future<void> setAppLocaleCode(String localeCode) async {
    final normalized =
        _normalizeLocaleCode(localeCode) ?? appFallbackLanguageCode;
    final nextLocale = _localeFromCode(normalized);
    localeNotifier.value = nextLocale;
    await _writePreference(_prefs.setString(_keyAppLocaleCode, normalized));
  }

  Future<void> setAppLockEnabled(bool enabled) async {
    appLockEnabledNotifier.value = enabled;
    await _writePreference(_prefs.setBool(_keyAppLockEnabled, enabled));
  }

  /// 保存应用锁的上锁时机与隐私选项（整份 JSON）。
  Future<void> setAppLockOptionsRaw(String value) async {
    appLockOptionsRawNotifier.value = value;
    await _writePreference(_prefs.setString(_keyAppLockOptions, value));
  }

  /// 保存桌面小组件的设置（整份 JSON）。
  Future<void> setHomeWidgetsRaw(String value) async {
    homeWidgetsRawNotifier.value = value;
    await _writePreference(_prefs.setString(_keyHomeWidgets, value));
  }

  String? get todoSystemCalendarRaw => todoSystemCalendarRawNotifier.value;

  /// 保存待办本地日历联动的本机配置；空值移除该键，回到默认（关闭）。
  Future<void> setTodoSystemCalendarRaw(String? value) async {
    final normalized = value?.trim();
    if (normalized == null || normalized.isEmpty) {
      todoSystemCalendarRawNotifier.value = null;
      await _writePreference(_prefs.remove(_keyTodoSystemCalendar));
      return;
    }
    todoSystemCalendarRawNotifier.value = normalized;
    await _writePreference(
      _prefs.setString(_keyTodoSystemCalendar, normalized),
    );
  }

  /// 首次引导状态原文（格式与容错见 `OnboardingPreferences`）。
  String? get onboardingRaw => onboardingRawNotifier.value;

  /// 保存首次引导状态；空值移除该键。
  Future<void> setOnboardingRaw(String? value) async {
    final normalized = value?.trim();
    if (normalized == null || normalized.isEmpty) {
      onboardingRawNotifier.value = null;
      await _writePreference(_prefs.remove(onboardingKey));
      return;
    }
    onboardingRawNotifier.value = normalized;
    await _writePreference(_prefs.setString(onboardingKey, normalized));
  }

  static String _resolveInitialLocaleCodeFromSystem() {
    final locales = WidgetsBinding.instance.platformDispatcher.locales;
    for (final locale in locales) {
      final normalized = _normalizeLocaleCode(locale.languageCode);
      if (normalized != null) {
        return normalized;
      }
    }
    return appFallbackLanguageCode;
  }

  /// 归一为 [appLanguages] 里的语言代码，不支持的语言返回 null。
  static String? _normalizeLocaleCode(String? rawCode) =>
      normalizeAppLanguageCode(rawCode);

  static Locale _localeFromCode(String code) =>
      Locale(normalizeAppLanguageCode(code) ?? appFallbackLanguageCode);

  static String _codeFromLocale(Locale locale) {
    return _normalizeLocaleCode(locale.languageCode) ?? appFallbackLanguageCode;
  }

  static ThemeMode _parseMode(String? modeRaw) {
    switch (modeRaw) {
      case 'light':
        return ThemeMode.light;
      case 'dark':
        return ThemeMode.dark;
      case 'system':
      default:
        return ThemeMode.system;
    }
  }

  /// 读取正文排版；没有新键但存在旧版三档预设时迁移一次：写入新键后删除
  /// 旧键，之后旧键不再参与读取，避免两处来源互相覆盖。
  static Future<DiaryTypography> _loadDiaryTypography(
    SharedPreferences prefs,
  ) async {
    if (prefs.containsKey(_keyDiaryTypography)) {
      return DiaryTypography.fromRaw(prefs.getString(_keyDiaryTypography));
    }
    final legacyFontSize = prefs.getString(_keyLegacyEditorBodyFontSizePreset);
    final legacyLineHeight = prefs.getString(
      _keyLegacyEditorBodyLineHeightPreset,
    );
    if (legacyFontSize == null && legacyLineHeight == null) {
      return const DiaryTypography();
    }
    final migrated = DiaryTypography.fromLegacyPresets(
      fontSizePreset: legacyFontSize,
      lineHeightPreset: legacyLineHeight,
    );
    await prefs.setString(_keyDiaryTypography, migrated.toRaw());
    await prefs.remove(_keyLegacyEditorBodyFontSizePreset);
    await prefs.remove(_keyLegacyEditorBodyLineHeightPreset);
    return migrated;
  }

  static List<String> decodeMoodOptions(String? raw) {
    if (raw == null || raw.trim().isEmpty) {
      return List<String>.unmodifiable(defaultMoodOptions);
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return normalizeMoodOptions(
          decoded.map((item) => item?.toString() ?? ''),
        );
      }
    } catch (_) {
      // 旧版或损坏配置回退到默认值，避免设置脏数据阻断编辑/发布流程。
    }
    return List<String>.unmodifiable(defaultMoodOptions);
  }

  static String encodeMoodOptions(List<String> options) {
    return jsonEncode(normalizeMoodOptions(options));
  }

  static List<String> normalizeMoodOptions(Iterable<String> options) {
    final raw = options.toList(growable: false);
    final normalized = <String>[];
    for (var index = 0; index < moodOptionCount; index += 1) {
      final candidate = index < raw.length ? raw[index].trim() : '';
      normalized.add(candidate.isEmpty ? defaultMoodOptions[index] : candidate);
    }
    return List<String>.unmodifiable(normalized);
  }

  static Map<String, int> buildMoodWeightMap(List<String> moodOptions) {
    final normalized = normalizeMoodOptions(moodOptions);
    final weights = <String, int>{};
    for (var index = 0; index < defaultMoodOptions.length; index += 1) {
      weights[defaultMoodOptions[index]] = index + 1;
    }
    for (var index = 0; index < normalized.length; index += 1) {
      weights[normalized[index]] = index + 1;
    }
    return weights;
  }

  static int? moodWeight(String? mood, List<String> moodOptions) {
    final normalizedMood = mood?.trim();
    if (normalizedMood == null || normalizedMood.isEmpty) {
      return null;
    }
    return buildMoodWeightMap(moodOptions)[normalizedMood];
  }

  static double? moodScore(String? mood, List<String> moodOptions) {
    final weight = moodWeight(mood, moodOptions);
    if (weight == null) {
      return null;
    }
    return _moodScoreForWeight(weight);
  }

  /// 批量聚合时一次建立评分表；沿用默认符号别名与自定义符号的覆盖顺序，
  /// 避免为每篇日记重新规范化设置、分配两份映射。
  static Map<String, double> buildMoodScoreMap(List<String> moodOptions) =>
      buildMoodWeightMap(
        moodOptions,
      ).map((mood, weight) => MapEntry(mood, _moodScoreForWeight(weight)));

  static double _moodScoreForWeight(int weight) =>
      1 + ((weight - 1) / (moodOptionCount - 1)) * 4;

  static String moodForWeight(int weight, List<String> moodOptions) {
    final normalized = normalizeMoodOptions(moodOptions);
    final clamped = weight.clamp(1, moodOptionCount).toInt();
    return normalized[clamped - 1];
  }

  static double _normalizeFontScale(double raw) {
    return raw.clamp(minFontScale, maxFontScale).toDouble();
  }

  static int _normalizeDiaryCardTagLimit(int value) {
    return value.clamp(minDiaryCardTagLimit, maxDiaryCardTagLimit).toInt();
  }
}
