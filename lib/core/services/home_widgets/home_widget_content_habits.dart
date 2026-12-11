part of 'home_widget_content.dart';

// 单键快捷与打卡小组件的内容选项（见 home_widget_content.dart 文件头）。

/// 单键快捷小组件（默认 1×1，可拉成 2×1 胶囊）的内容选项。
class QuickShortcutContent extends HomeWidgetContent {
  const QuickShortcutContent({
    this.action = QuickCaptureAction.write,
    this.notebookId,
    this.chapterId,
    this.showStatus = true,
  });

  static const QuickShortcutContent defaults = QuickShortcutContent();

  final QuickCaptureAction action;

  /// “写日记 / 拍照记 / 录音记 / 新思维导图”写进的日记本（业务 id）；null 为不指定。
  final String? notebookId;

  /// 写进目标日记本里的哪个章节（章节 id）；仅在指定了 [notebookId] 时有效。
  final String? chapterId;

  /// 2×1 胶囊第二行是否显示当前状态。
  final bool showStatus;

  QuickShortcutContent copyWith({
    QuickCaptureAction? action,
    String? Function()? notebookId,
    String? Function()? chapterId,
    bool? showStatus,
  }) {
    final nextNotebookId = notebookId == null ? this.notebookId : notebookId();
    final nextChapterId = nextNotebookId == null
        ? null
        : chapterId != null
        ? chapterId()
        : (nextNotebookId == this.notebookId ? this.chapterId : null);
    return QuickShortcutContent(
      action: action ?? this.action,
      notebookId: nextNotebookId,
      chapterId: nextChapterId,
      showStatus: showStatus ?? this.showStatus,
    );
  }

  @override
  Map<String, Object?> toJson() => <String, Object?>{
    'action': action.name,
    if (notebookId != null) 'notebook': notebookId,
    if (notebookId != null && chapterId != null) 'chapter': chapterId,
    'status': showStatus,
  };

  static QuickShortcutContent _fromJson(Map<Object?, Object?> json) {
    final notebook = json['notebook'];
    final notebookId = notebook is String && notebook.isNotEmpty
        ? notebook
        : null;
    final chapter = json['chapter'];
    final chapterId =
        notebookId != null && chapter is String && chapter.isNotEmpty
        ? chapter
        : null;
    return QuickShortcutContent(
      action: _pick(QuickCaptureAction.values, json['action'], defaults.action),
      notebookId: notebookId,
      chapterId: chapterId,
      showStatus: _bool(json['status'], defaults.showStatus),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is QuickShortcutContent &&
      other.action == action &&
      other.notebookId == notebookId &&
      other.chapterId == chapterId &&
      other.showStatus == showStatus;

  @override
  int get hashCode => Object.hash(action, notebookId, chapterId, showStatus);
}

/// 打卡小组件显示一项还是今天全部。
enum HabitsWidgetMode { single, today }

/// 点按打卡圆环时的行为：直接记一次（无快捷预设或休息/非打卡日时退化为打开详情），或直接打开详情。
enum HabitsTapAction { log, open }

class HabitsWidgetContent extends HomeWidgetContent {
  const HabitsWidgetContent({
    this.mode = HabitsWidgetMode.today,
    this.habitId,
    this.tapAction = HabitsTapAction.log,
  });

  static const HabitsWidgetContent defaults = HabitsWidgetContent();

  final HabitsWidgetMode mode;

  /// [HabitsWidgetMode.single] 时选定的打卡业务 id；已删除或已结束时退回今天全部。
  final String? habitId;

  final HabitsTapAction tapAction;

  HabitsWidgetContent copyWith({
    HabitsWidgetMode? mode,
    String? Function()? habitId,
    HabitsTapAction? tapAction,
  }) => HabitsWidgetContent(
    mode: mode ?? this.mode,
    habitId: habitId == null ? this.habitId : habitId(),
    tapAction: tapAction ?? this.tapAction,
  );

  @override
  Map<String, Object?> toJson() => <String, Object?>{
    'mode': mode.name,
    'habit': ?habitId,
    'tap': tapAction.name,
  };

  static HabitsWidgetContent _fromJson(Map<Object?, Object?> json) {
    final habit = json['habit'];
    return HabitsWidgetContent(
      mode: _pick(HabitsWidgetMode.values, json['mode'], defaults.mode),
      habitId: habit is String && habit.isNotEmpty ? habit : null,
      tapAction: _pick(HabitsTapAction.values, json['tap'], defaults.tapAction),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is HabitsWidgetContent &&
      other.mode == mode &&
      other.habitId == habitId &&
      other.tapAction == tapAction;

  @override
  int get hashCode => Object.hash(mode, habitId, tapAction);
}
