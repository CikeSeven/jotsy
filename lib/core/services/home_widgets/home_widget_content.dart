// 桌面小组件的内容选项（每个实例各自一份，按种类不同）。
//
// 与外观（`HomeWidgetStyle`）分开：外观各种类通用，内容只对自己的种类有
// 意义。每个种类一个子类，JSON 逐字段容错解析，认不出的种类回到该种类的
// 默认内容。哪些动作 / 字段在当前功能开关下可用，由快照构建时判断
// （`HomeWidgetFeatureGate`），这里只存用户的选择——功能重新开启时选择原样恢复。

import 'home_widget_kind.dart';

part 'home_widget_content_today.dart';
part 'home_widget_content_diaries.dart';
part 'home_widget_content_stats.dart';
part 'home_widget_content_time.dart';
part 'home_widget_content_todos.dart';
part 'home_widget_content_new.dart';
part 'home_widget_content_habits.dart';

/// 农历、节气与法定节假日的显示口径：与日历页的同名选项一致，`locale`
/// 只在中文界面显示（只与中国相关的能力不随界面语言改变内容，只决定默认
/// 是否显示）。
enum HomeWidgetAlmanacMode { locale, always, never }

sealed class HomeWidgetContent {
  const HomeWidgetContent();

  Map<String, Object?> toJson();

  static HomeWidgetContent defaultsFor(HomeWidgetKind kind) => switch (kind) {
    HomeWidgetKind.quickCapture => QuickCaptureContent.defaults,
    HomeWidgetKind.quickShortcut => QuickShortcutContent.defaults,
    HomeWidgetKind.notebook => NotebookWidgetContent.defaults,
    HomeWidgetKind.onThisDay => OnThisDayContent.defaults,
    HomeWidgetKind.recentDiaries => RecentDiariesContent.defaults,
    HomeWidgetKind.glance => GlanceContent.defaults,
    HomeWidgetKind.today => TodayContent.defaults,
    HomeWidgetKind.week => WeekContent.defaults,
    HomeWidgetKind.timeProgress => TimeProgressContent.defaults,
    HomeWidgetKind.anniversary => AnniversaryContent.defaults,
    HomeWidgetKind.moodCalendar => MoodCalendarContent.defaults,
    HomeWidgetKind.habits => HabitsWidgetContent.defaults,
    HomeWidgetKind.todos => TodoListContent.defaults,
    HomeWidgetKind.focus => FocusContent.defaults,
    HomeWidgetKind.writingStats => WritingStatsContent.defaults,
    HomeWidgetKind.yearPixels => YearPixelsContent.defaults,
    HomeWidgetKind.photoMemories => PhotoMemoriesContent.defaults,
  };

  static HomeWidgetContent fromJson(HomeWidgetKind kind, Object? json) {
    final map = json is Map ? json : const <Object?, Object?>{};
    return switch (kind) {
      HomeWidgetKind.quickCapture => QuickCaptureContent._fromJson(map),
      HomeWidgetKind.quickShortcut => QuickShortcutContent._fromJson(map),
      HomeWidgetKind.notebook => NotebookWidgetContent._fromJson(map),
      HomeWidgetKind.onThisDay => OnThisDayContent._fromJson(map),
      HomeWidgetKind.recentDiaries => RecentDiariesContent._fromJson(map),
      HomeWidgetKind.glance => GlanceContent._fromJson(map),
      HomeWidgetKind.today => TodayContent._fromJson(map),
      HomeWidgetKind.week => WeekContent._fromJson(map),
      HomeWidgetKind.timeProgress => TimeProgressContent._fromJson(map),
      HomeWidgetKind.anniversary => AnniversaryContent._fromJson(map),
      HomeWidgetKind.moodCalendar => MoodCalendarContent._fromJson(map),
      HomeWidgetKind.habits => HabitsWidgetContent._fromJson(map),
      HomeWidgetKind.todos => TodoListContent._fromJson(map),
      HomeWidgetKind.focus => FocusContent._fromJson(map),
      HomeWidgetKind.writingStats => WritingStatsContent._fromJson(map),
      HomeWidgetKind.yearPixels => YearPixelsContent._fromJson(map),
      HomeWidgetKind.photoMemories => PhotoMemoriesContent._fromJson(map),
    };
  }
}

T _pick<T extends Enum>(List<T> values, Object? raw, T fallback) {
  for (final value in values) {
    if (value.name == raw) return value;
  }
  return fallback;
}

bool _bool(Object? raw, bool fallback) => raw is bool ? raw : fallback;

int _int(Object? raw, int fallback, int min, int max) =>
    raw is int ? raw.clamp(min, max) : fallback;

/// 快速记录与单键快捷上的一个动作。枚举名即持久化值。
enum QuickCaptureAction {
  /// 写日记（可指定写进哪个日记本与章节）。
  write,

  /// 拍照记：新建日记并直接打开相机，拍到的照片插进正文（能拍摄的平台）。
  camera,

  /// 录音记：新建日记并直接开始录音（能录音的平台）。
  voice,

  /// 新待办（待办功能开启时）。
  todo,

  /// 打开日历的今天（日历开启时）。
  calendar,

  /// 搜索日记。
  search,

  /// 浏览日记：打开首页日记列表。
  browse,

  /// 打卡：打开待办的打卡视图（待办功能开启时）。
  habit,

  /// 开始专注：直接开始一轮专注（待办与专注计时开启时）。
  focus,

  /// 新思维导图：新建一篇空白思维导图日记（思维导图开启时）。
  mindMap,

  /// 问 AI：打开 AI 助手的新对话（AI 助手开启时）。
  ai;

  /// 是否属于“新建日记”类动作（可绑定目标日记本与章节）。
  bool get supportsNotebookTarget =>
      this == write || this == camera || this == voice || this == mindMap;
}

class QuickCaptureContent extends HomeWidgetContent {
  const QuickCaptureContent({
    this.actions = const <QuickCaptureAction>[
      QuickCaptureAction.write,
      QuickCaptureAction.camera,
      QuickCaptureAction.voice,
      QuickCaptureAction.todo,
      QuickCaptureAction.calendar,
    ],
    this.notebookId,
    this.chapterId,
    this.showLabels = true,
    this.showGreeting = true,
  });

  static const QuickCaptureContent defaults = QuickCaptureContent();

  /// 一个小组件最多放几个动作：4×2 便当格为主按钮 + 右侧 2×2 共 5 个。
  static const int maxActions = 5;

  /// 有序、不重复，1 到 [maxActions] 个；第一个是主动作（强调色、最大）。
  final List<QuickCaptureAction> actions;

  /// “写日记 / 拍照记 / 录音记”写进的日记本（业务 id）；null 为不指定。只能选
  /// 普通日记本，本子后来变成私密、合上或被删除时按不指定处理（见快照构建）。
  final String? notebookId;

  /// 写进目标日记本里的哪个章节（章节 id）；null 为未分章。仅在指定了
  /// [notebookId] 时有效，章节后来被删除或转移时按未分章处理。
  final String? chapterId;

  /// 动作下方显示文字；关掉只留图标。
  final bool showLabels;

  /// 2×2 及以上的尺寸显示日期与问候语。
  final bool showGreeting;

  QuickCaptureContent copyWith({
    List<QuickCaptureAction>? actions,
    String? Function()? notebookId,
    String? Function()? chapterId,
    bool? showLabels,
    bool? showGreeting,
  }) {
    final nextNotebookId = notebookId == null ? this.notebookId : notebookId();
    // 清除或切换日记本且未显式传入新章节时，旧本子的章节一并清掉，避免串本。
    final nextChapterId = nextNotebookId == null
        ? null
        : chapterId != null
        ? chapterId()
        : (nextNotebookId == this.notebookId ? this.chapterId : null);
    return QuickCaptureContent(
      actions: actions ?? this.actions,
      notebookId: nextNotebookId,
      chapterId: nextChapterId,
      showLabels: showLabels ?? this.showLabels,
      showGreeting: showGreeting ?? this.showGreeting,
    );
  }

  @override
  Map<String, Object?> toJson() => <String, Object?>{
    'actions': <String>[for (final action in actions) action.name],
    if (notebookId != null) 'notebook': notebookId,
    if (notebookId != null && chapterId != null) 'chapter': chapterId,
    'labels': showLabels,
    'greeting': showGreeting,
  };

  static QuickCaptureContent _fromJson(Map<Object?, Object?> json) {
    final rawActions = json['actions'];
    final actions = <QuickCaptureAction>[];
    if (rawActions is List) {
      for (final raw in rawActions) {
        for (final action in QuickCaptureAction.values) {
          if (action.name == raw && !actions.contains(action)) {
            actions.add(action);
          }
        }
      }
    }
    final notebook = json['notebook'];
    final notebookId = notebook is String && notebook.isNotEmpty
        ? notebook
        : null;
    final chapter = json['chapter'];
    final chapterId =
        notebookId != null && chapter is String && chapter.isNotEmpty
        ? chapter
        : null;
    return QuickCaptureContent(
      actions: actions.isEmpty
          ? defaults.actions
          : actions.take(maxActions).toList(growable: false),
      notebookId: notebookId,
      chapterId: chapterId,
      showLabels: _bool(json['labels'], defaults.showLabels),
      showGreeting: _bool(json['greeting'], defaults.showGreeting),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is QuickCaptureContent &&
      _sameList(other.actions, actions) &&
      other.notebookId == notebookId &&
      other.chapterId == chapterId &&
      other.showLabels == showLabels &&
      other.showGreeting == showGreeting;

  @override
  int get hashCode => Object.hash(
    Object.hashAll(actions),
    notebookId,
    chapterId,
    showLabels,
    showGreeting,
  );
}

bool _sameList<T>(List<T> a, List<T> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
