// 桌面小组件的种类（docs/rules/home_widgets.md）。
//
// 每个种类对应 Android 上的一个 `AppWidgetProvider`（Glance 接收器，
// `android/app/src/main/kotlin/com/jotsy/diary/widgets/kinds/`），在启动器的
// 小组件列表里是独立的一项。[id] 是持久化值：写进小组件设置
// （`app.settings.home_widgets`）与发给原生的快照，改名等同于改存储格式。

/// 组件库里的分组，决定小组件页画廊的分区顺序。
enum HomeWidgetGroup { capture, time, todos, stats }

/// 一种小组件需要的功能开关；对应功能关闭时组件库隐藏它，已放在桌面上的
/// 显示“功能已关闭”占位（见 `HomeWidgetFeatureGate`）。
enum HomeWidgetRequirement {
  none,
  calendar,
  todos,
  todoFocus,
  anniversaries,
  explore,
  notebooks,
}

enum HomeWidgetKind {
  /// 快速记录：一到五个自选的快捷动作。
  quickCapture(
    id: 'quick_capture',
    receiverName: 'QuickCaptureWidgetReceiver',
    group: HomeWidgetGroup.capture,
    requirement: HomeWidgetRequirement.none,
  ),

  /// 单键快捷：单个常用动作（默认 1×1 图标，可拉成 2×1 状态胶囊），独立放置多个。
  quickShortcut(
    id: 'quick_shortcut',
    receiverName: 'QuickShortcutWidgetReceiver',
    group: HomeWidgetGroup.capture,
    requirement: HomeWidgetRequirement.none,
  ),

  /// 日记本：选定一本非私密、可写的日记本，封面、目标进度与快捷写一篇。
  notebook(
    id: 'notebook',
    receiverName: 'NotebookWidgetReceiver',
    group: HomeWidgetGroup.capture,
    requirement: HomeWidgetRequirement.notebooks,
  ),

  /// 那年今日：往年这一天（或前后几天、同月）写下的日记，照片优先，多篇时
  /// 在桌面上翻看。
  onThisDay(
    id: 'on_this_day',
    receiverName: 'OnThisDayWidgetReceiver',
    group: HomeWidgetGroup.capture,
    requirement: HomeWidgetRequirement.none,
  ),

  /// 最近日记：全部、某个日记本、某个标签或置顶的最近几篇。
  recentDiaries(
    id: 'recent_diaries',
    receiverName: 'RecentDiariesWidgetReceiver',
    group: HomeWidgetGroup.capture,
    requirement: HomeWidgetRequirement.none,
  ),

  /// 今日速览：把日期、连续记录、待办进度、今天心情（大尺寸再加纪念日与那年今日）
  /// 拼成便当格。
  glance(
    id: 'glance',
    receiverName: 'GlanceWidgetReceiver',
    group: HomeWidgetGroup.time,
    requirement: HomeWidgetRequirement.none,
  ),

  /// 今日：日期、农历、节气与法定节假日，今天写了多少、今年进度与心情按钮组。
  today(
    id: 'today',
    receiverName: 'TodayWidgetReceiver',
    group: HomeWidgetGroup.time,
    requirement: HomeWidgetRequirement.none,
  ),

  /// 本周：一周七天的每日字数柱、心情与是否写了日记，点某天打开日历。
  week(
    id: 'week',
    receiverName: 'WeekWidgetReceiver',
    group: HomeWidgetGroup.time,
    requirement: HomeWidgetRequirement.calendar,
  ),

  /// 时光进度：今天、本周、本月、今年各自过去了多少（波浪进度线）。
  timeProgress(
    id: 'time_progress',
    receiverName: 'TimeProgressWidgetReceiver',
    group: HomeWidgetGroup.time,
    requirement: HomeWidgetRequirement.none,
  ),

  /// 纪念日：一个纪念日的大号倒数，或接下来几个纪念日的列表。
  anniversary(
    id: 'anniversary',
    receiverName: 'AnniversaryWidgetReceiver',
    group: HomeWidgetGroup.time,
    requirement: HomeWidgetRequirement.anniversaries,
  ),

  /// 心情月历：这个月每天的心情与写过的日子，大尺寸底部带心情统计。
  moodCalendar(
    id: 'mood_calendar',
    receiverName: 'MoodCalendarWidgetReceiver',
    group: HomeWidgetGroup.time,
    requirement: HomeWidgetRequirement.calendar,
  ),

  /// 打卡：待办里的每日 / 每周打卡，点圆环直接记一次，无需打开应用。
  habits(
    id: 'habits',
    receiverName: 'HabitsWidgetReceiver',
    group: HomeWidgetGroup.todos,
    requirement: HomeWidgetRequirement.todos,
  ),

  /// 待办清单：今天 / 计划 / 全部 / 某个清单的待办，在桌面上直接勾选完成。
  todos(
    id: 'todos',
    receiverName: 'TodosWidgetReceiver',
    group: HomeWidgetGroup.todos,
    requirement: HomeWidgetRequirement.todos,
  ),

  /// 专注：今日专注时长与每日目标波浪环，点播放键直接开始一轮专注。
  focus(
    id: 'focus',
    receiverName: 'FocusWidgetReceiver',
    group: HomeWidgetGroup.todos,
    requirement: HomeWidgetRequirement.todoFocus,
  ),

  /// 写作统计：连续记录天数、最长记录、本月目标、本月与今年统计以及热力图。
  writingStats(
    id: 'writing_stats',
    receiverName: 'WritingStatsWidgetReceiver',
    group: HomeWidgetGroup.stats,
    requirement: HomeWidgetRequirement.explore,
  ),

  /// 心情年历：全年 365 天的心情像素阵或十二个月小月历。
  yearPixels(
    id: 'year_pixels',
    receiverName: 'YearPixelsWidgetReceiver',
    group: HomeWidgetGroup.stats,
    requirement: HomeWidgetRequirement.calendar,
  ),

  /// 照片回忆：日记里的照片满幅或裁成标志形状显示，每天换一张，也可以在桌面上换。
  photoMemories(
    id: 'photo_memories',
    receiverName: 'PhotoMemoriesWidgetReceiver',
    group: HomeWidgetGroup.stats,
    requirement: HomeWidgetRequirement.none,
  );

  const HomeWidgetKind({
    required this.id,
    required this.receiverName,
    required this.group,
    required this.requirement,
  });

  /// 持久化 id（设置与快照里的 `kind`）。
  final String id;

  /// 原生接收器的类名（不含包名）。
  final String receiverName;

  final HomeWidgetGroup group;

  final HomeWidgetRequirement requirement;

  /// 原生接收器所在的包；与 `AndroidManifest.xml` 里登记的保持一致。
  static const String androidPackage = 'com.jotsy.diary.widgets.kinds';

  /// 刷新与固定到桌面时交给 home_widget 的完整类名。
  String get qualifiedAndroidName => '$androidPackage.$receiverName';

  /// 按持久化 id 查找；认不出（更新版本写入的新种类）时返回 null。
  static HomeWidgetKind? byId(String? id) {
    for (final kind in values) {
      if (kind.id == id) return kind;
    }
    return null;
  }

  /// 按 `getInstalledWidgets` 报告的类名查找；接收器改名或来自旧版本时
  /// 返回 null，调用方跳过这个实例。
  static HomeWidgetKind? byAndroidClassName(String? className) {
    if (className == null) return null;
    for (final kind in values) {
      if (className == kind.qualifiedAndroidName ||
          className.endsWith('.${kind.receiverName}')) {
        return kind;
      }
    }
    return null;
  }
}
