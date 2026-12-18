import 'package:flutter/foundation.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/l10n/app_localizations.dart';

/// 设置搜索的顶级分类，与设置首页五个语义分组一一对应（DESIGN.md §5.3）。
enum SettingsSearchCategory {
  general,
  writing,
  organize,
  dataSecurity,
  more;

  String label(AppLocalizations l10n) => switch (this) {
    SettingsSearchCategory.general => l10n.settingsGroupGeneral,
    SettingsSearchCategory.writing => l10n.settingsGroupWriting,
    SettingsSearchCategory.organize => l10n.settingsGroupOrganize,
    SettingsSearchCategory.dataSecurity => l10n.settingsGroupDataSecurity,
    SettingsSearchCategory.more => l10n.settingsSearchGroupMore,
  };

  FaIconData get icon => switch (this) {
    SettingsSearchCategory.general => FontAwesomeIcons.sliders,
    SettingsSearchCategory.writing => FontAwesomeIcons.penNib,
    SettingsSearchCategory.organize => FontAwesomeIcons.layerGroup,
    SettingsSearchCategory.dataSecurity => FontAwesomeIcons.shieldHalved,
    SettingsSearchCategory.more => FontAwesomeIcons.wandMagicSparkles,
  };
}

/// 搜索条目的动态状态槽位：按需在结果行尾显示实时值或徽章（语言、应用锁、
/// 跨日时间、存储占用、MCP 状态、应用更新等）。
enum SettingsSearchLiveStatus {
  none,
  language,
  dayStart,
  storage,
  lanSync,
  appLock,
  mcp,
  updateBadge,
}

/// 搜索结果的跳转目标。
///
/// [page] 决定打开哪一个设置页面或直接弹窗；[spotlightId] 不为空时，目标页
/// 入场结束后会自动滚动到对应设置项并播放落点呼吸微光；[initialTabIndex] 用于
/// 样式编辑页直达指定标签页（如背景与材质的“玻璃”页、导航栏样式的“行为”页）。
enum SettingsSearchDestinationKind {
  appearance,
  appSurface,
  homeBarStyle,
  diaryCardStyle,
  diaryPreviewStyle,
  exploreLayout,
  languageDialog,
  dayStart,
  appFeatures,
  homeWidgets,
  editorSettings,
  diaryTypography,
  codeBlockStyle,
  toolbarOrder,
  diaryTemplates,
  diaryDrafts,
  tagManagement,
  moodOptions,
  notebooks,
  todoSettings,
  todoAchievements,
  todoLists,
  recycleBin,
  dataManagement,
  localBackup,
  cloudBackup,
  diaryExport,
  storage,
  storageMedia,
  storageDuplicates,
  lanSync,
  appLock,
  aiSettings,
  aiProviders,
  aiModelRouting,
  aiPersonas,
  aiActions,
  aiMemory,
  aiProfile,
  aiPrivacy,
  aiUsage,
  mcpSettings,
  mcpDataScope,
  about,
  appUpdate,
  changelog,
  logRecording,
  supportDeveloperSheet,
}

@immutable
class SettingsSearchDestination {
  const SettingsSearchDestination(
    this.kind, {
    this.spotlightId,
    this.initialTabIndex = 0,
  });

  final SettingsSearchDestinationKind kind;

  /// 目标页内需要定位并高亮的设置项标识；null 表示只打开页面顶部。
  final String? spotlightId;

  /// 样式编辑页打开时默认停在的标签页下标。
  final int initialTabIndex;
}

/// 一条可搜索的设置条目。
@immutable
class SettingsSearchEntry {
  const SettingsSearchEntry({
    required this.id,
    required this.category,
    required this.icon,
    required this.title,
    required this.breadcrumb,
    required this.destination,
    this.subtitle,
    this.keywords = const <String>[],
    this.isTopLevel = false,
    this.quickAccess = false,
    this.liveStatus = SettingsSearchLiveStatus.none,
  });

  /// 稳定唯一标识（用于测试与列表键）。
  final String id;

  final SettingsSearchCategory category;
  final FaIconData icon;
  final String title;

  /// 所属路径面包屑（不含自身标题，如 `['通用', '外观']`）。
  final List<String> breadcrumb;

  /// 可选功能说明（搜索命中说明时在结果副标题展示）。
  final String? subtitle;

  /// 额外搜索别名（本地化同义词 / 协议名 / 格式名，不直接展示在 UI）。
  final List<String> keywords;

  final SettingsSearchDestination destination;

  /// 是否为设置首页一级入口（同分排序时优先展示入口页）。
  final bool isTopLevel;

  /// 是否出现在搜索页空闲态的“常用设置”快捷列表中。
  final bool quickAccess;

  final SettingsSearchLiveStatus liveStatus;

  /// 拼好的面包屑文本（`A › B`）。
  String get breadcrumbText => breadcrumb.join(' › ');
}

/// 一条带相关性得分与命中词的检索结果。
@immutable
class SettingsSearchMatch {
  const SettingsSearchMatch({
    required this.entry,
    required this.score,
    required this.matchedSubtitle,
  });

  final SettingsSearchEntry entry;
  final int score;

  /// 是否在副标题中存在直接命中（用于在结果行补出副标题摘要）。
  final bool matchedSubtitle;
}
