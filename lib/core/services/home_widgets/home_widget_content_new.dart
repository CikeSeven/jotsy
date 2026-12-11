part of 'home_widget_content.dart';

// 新增六种小组件（今日速览、本周、心情年历、专注、日记本、时光进度）的内容选项
// （见 home_widget_content.dart 文件头）。

class GlanceContent extends HomeWidgetContent {
  const GlanceContent({
    this.lunar = HomeWidgetAlmanacMode.locale,
    this.showStreak = true,
    this.showTodos = true,
    this.showMood = true,
    this.showAnniversary = true,
    this.showOnThisDay = true,
  });

  static const GlanceContent defaults = GlanceContent();

  /// 日期格里的农历 / 节气。
  final HomeWidgetAlmanacMode lunar;

  /// 连续记录格（探索功能开启时显示）。
  final bool showStreak;

  /// 今日待办格（待办功能开启时显示）。
  final bool showTodos;

  /// 今天心情按钮组。
  final bool showMood;

  /// 4×4 底部左侧最近的纪念日（纪念日功能开启时显示）。
  final bool showAnniversary;

  /// 4×4 底部右侧那年今日（应用锁开着时显示小锁定格）。
  final bool showOnThisDay;

  GlanceContent copyWith({
    HomeWidgetAlmanacMode? lunar,
    bool? showStreak,
    bool? showTodos,
    bool? showMood,
    bool? showAnniversary,
    bool? showOnThisDay,
  }) => GlanceContent(
    lunar: lunar ?? this.lunar,
    showStreak: showStreak ?? this.showStreak,
    showTodos: showTodos ?? this.showTodos,
    showMood: showMood ?? this.showMood,
    showAnniversary: showAnniversary ?? this.showAnniversary,
    showOnThisDay: showOnThisDay ?? this.showOnThisDay,
  );

  @override
  Map<String, Object?> toJson() => <String, Object?>{
    'lunar': lunar.name,
    'streak': showStreak,
    'todos': showTodos,
    'mood': showMood,
    'anniversary': showAnniversary,
    'onThisDay': showOnThisDay,
  };

  static GlanceContent _fromJson(Map<Object?, Object?> json) => GlanceContent(
    lunar: _pick(HomeWidgetAlmanacMode.values, json['lunar'], defaults.lunar),
    showStreak: _bool(json['streak'], defaults.showStreak),
    showTodos: _bool(json['todos'], defaults.showTodos),
    showMood: _bool(json['mood'], defaults.showMood),
    showAnniversary: _bool(json['anniversary'], defaults.showAnniversary),
    showOnThisDay: _bool(json['onThisDay'], defaults.showOnThisDay),
  );

  @override
  bool operator ==(Object other) =>
      other is GlanceContent &&
      other.lunar == lunar &&
      other.showStreak == showStreak &&
      other.showTodos == showTodos &&
      other.showMood == showMood &&
      other.showAnniversary == showAnniversary &&
      other.showOnThisDay == showOnThisDay;

  @override
  int get hashCode => Object.hash(
    lunar,
    showStreak,
    showTodos,
    showMood,
    showAnniversary,
    showOnThisDay,
  );
}

class WeekContent extends HomeWidgetContent {
  const WeekContent({this.showMoods = true, this.showWords = true});

  static const WeekContent defaults = WeekContent();

  /// 显示每天的心情脸与颜色。
  final bool showMoods;

  /// 4×2 显示每天字数的纵向胶囊柱。
  final bool showWords;

  WeekContent copyWith({bool? showMoods, bool? showWords}) => WeekContent(
    showMoods: showMoods ?? this.showMoods,
    showWords: showWords ?? this.showWords,
  );

  @override
  Map<String, Object?> toJson() => <String, Object?>{
    'moods': showMoods,
    'words': showWords,
  };

  static WeekContent _fromJson(Map<Object?, Object?> json) => WeekContent(
    showMoods: _bool(json['moods'], defaults.showMoods),
    showWords: _bool(json['words'], defaults.showWords),
  );

  @override
  bool operator ==(Object other) =>
      other is WeekContent &&
      other.showMoods == showMoods &&
      other.showWords == showWords;

  @override
  int get hashCode => Object.hash(showMoods, showWords);
}

class YearPixelsContent extends HomeWidgetContent {
  const YearPixelsContent({this.showLegend = true, this.showSummary = true});

  static const YearPixelsContent defaults = YearPixelsContent();

  /// 顶栏右上角五档发散色阶图例。
  final bool showLegend;

  /// 4×4 底部“记了 N 天 · 开心的日子占 M%”汇总。
  final bool showSummary;

  YearPixelsContent copyWith({bool? showLegend, bool? showSummary}) =>
      YearPixelsContent(
        showLegend: showLegend ?? this.showLegend,
        showSummary: showSummary ?? this.showSummary,
      );

  @override
  Map<String, Object?> toJson() => <String, Object?>{
    'legend': showLegend,
    'summary': showSummary,
  };

  static YearPixelsContent _fromJson(Map<Object?, Object?> json) =>
      YearPixelsContent(
        showLegend: _bool(json['legend'], defaults.showLegend),
        showSummary: _bool(json['summary'], defaults.showSummary),
      );

  @override
  bool operator ==(Object other) =>
      other is YearPixelsContent &&
      other.showLegend == showLegend &&
      other.showSummary == showSummary;

  @override
  int get hashCode => Object.hash(showLegend, showSummary);
}

class FocusContent extends HomeWidgetContent {
  const FocusContent({
    this.dailyGoalMinutes = defaultDailyGoalMinutes,
    this.showSessions = true,
  });

  static const int minDailyGoalMinutes = 15;
  static const int defaultDailyGoalMinutes = 120;
  static const int maxDailyGoalMinutes = 600;

  static const FocusContent defaults = FocusContent();

  /// 每日专注目标（分钟），决定波浪环的进度分母。
  final int dailyGoalMinutes;

  /// 4×2 右侧显示今天完成的几轮专注。
  final bool showSessions;

  FocusContent copyWith({int? dailyGoalMinutes, bool? showSessions}) =>
      FocusContent(
        dailyGoalMinutes: (dailyGoalMinutes ?? this.dailyGoalMinutes).clamp(
          minDailyGoalMinutes,
          maxDailyGoalMinutes,
        ),
        showSessions: showSessions ?? this.showSessions,
      );

  @override
  Map<String, Object?> toJson() => <String, Object?>{
    'goalMinutes': dailyGoalMinutes,
    'sessions': showSessions,
  };

  static FocusContent _fromJson(Map<Object?, Object?> json) => FocusContent(
    dailyGoalMinutes: _int(
      json['goalMinutes'],
      defaults.dailyGoalMinutes,
      minDailyGoalMinutes,
      maxDailyGoalMinutes,
    ),
    showSessions: _bool(json['sessions'], defaults.showSessions),
  );

  @override
  bool operator ==(Object other) =>
      other is FocusContent &&
      other.dailyGoalMinutes == dailyGoalMinutes &&
      other.showSessions == showSessions;

  @override
  int get hashCode => Object.hash(dailyGoalMinutes, showSessions);
}

/// 日记本小组件在 1×1 / 2×1 小尺寸上点按的行为。
enum NotebookSmallTapAction { write, open }

class NotebookWidgetContent extends HomeWidgetContent {
  const NotebookWidgetContent({
    this.notebookId,
    this.showGoal = true,
    this.showDescription = true,
    this.smallTapAction = NotebookSmallTapAction.write,
  });

  static const NotebookWidgetContent defaults = NotebookWidgetContent();

  /// 选定的普通、非私密、未合上的日记本业务 id；null 或已失效时取列表里第一本。
  final String? notebookId;

  /// 有写作目标时显示波浪进度条。
  final bool showGoal;

  /// 4×2 显示简介。
  final bool showDescription;

  /// 1×1 / 2×1 点按时是直接在这本里写一篇，还是打开这本日记本。
  final NotebookSmallTapAction smallTapAction;

  NotebookWidgetContent copyWith({
    String? Function()? notebookId,
    bool? showGoal,
    bool? showDescription,
    NotebookSmallTapAction? smallTapAction,
  }) => NotebookWidgetContent(
    notebookId: notebookId == null ? this.notebookId : notebookId(),
    showGoal: showGoal ?? this.showGoal,
    showDescription: showDescription ?? this.showDescription,
    smallTapAction: smallTapAction ?? this.smallTapAction,
  );

  @override
  Map<String, Object?> toJson() => <String, Object?>{
    'notebook': ?notebookId,
    'goal': showGoal,
    'desc': showDescription,
    'smallTap': smallTapAction.name,
  };

  static NotebookWidgetContent _fromJson(Map<Object?, Object?> json) {
    final notebook = json['notebook'];
    return NotebookWidgetContent(
      notebookId: notebook is String && notebook.isNotEmpty ? notebook : null,
      showGoal: _bool(json['goal'], defaults.showGoal),
      showDescription: _bool(json['desc'], defaults.showDescription),
      smallTapAction: _pick(
        NotebookSmallTapAction.values,
        json['smallTap'],
        defaults.smallTapAction,
      ),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is NotebookWidgetContent &&
      other.notebookId == notebookId &&
      other.showGoal == showGoal &&
      other.showDescription == showDescription &&
      other.smallTapAction == smallTapAction;

  @override
  int get hashCode =>
      Object.hash(notebookId, showGoal, showDescription, smallTapAction);
}

/// 时光进度在 2×2 与 4×1 小尺寸上聚焦的时间维度（4×2 固定并排显示四条）。
enum TimeProgressPeriod { day, week, month, year }

class TimeProgressContent extends HomeWidgetContent {
  const TimeProgressContent({this.period = TimeProgressPeriod.year});

  static const TimeProgressContent defaults = TimeProgressContent();

  final TimeProgressPeriod period;

  TimeProgressContent copyWith({TimeProgressPeriod? period}) =>
      TimeProgressContent(period: period ?? this.period);

  @override
  Map<String, Object?> toJson() => <String, Object?>{'period': period.name};

  static TimeProgressContent _fromJson(Map<Object?, Object?> json) =>
      TimeProgressContent(
        period: _pick(
          TimeProgressPeriod.values,
          json['period'],
          defaults.period,
        ),
      );

  @override
  bool operator ==(Object other) =>
      other is TimeProgressContent && other.period == period;

  @override
  int get hashCode => period.hashCode;
}
