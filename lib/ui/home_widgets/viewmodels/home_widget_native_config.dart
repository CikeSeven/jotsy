// 把一个实例的配置换成原生绘制用的口径：用户的选择按当前功能开关、界面
// 语言与数据过一遍，原生只管画，不再判断功能开关或隐私规则。
//
// - 快速记录：功能已关闭的动作剔除（待办、日历），剔完为空时只留“写日记”；
//   “写进日记本”指向的本子已不能写（删除、合上、变成私密）或日记本功能
//   关闭时按不指定处理（连带丢弃章节）；“写进章节”指向的章节已不存在时
//   只丢弃章节、保留日记本。
// - 今日：农历 / 节假日的“跟随语言”按界面语言落成显示与否；待办关闭时不显示
//   待办数；日历关闭时点按改为打开应用。
// - 照片回忆：来源同样落成快照「照片」一节的键（[homeWidgetPhotoSourceKey]），日记本
//   不能看了时按全部。
// - 最近日记：来源落成快照「最近日记」一节的键（[homeWidgetRecentSourceKey]），
//   日记本已不能看（删除、变成私密）、日记本功能关闭或标签已不存在时按全部日记；
//   表头的“写一篇”只在来源是能写进去的日记本时预先选好这本。
//
// [disabled] 为 true 时原生显示“功能已关闭”占位（所需功能整体关闭）。

import '../../../core/services/app_features.dart';
import '../../../core/services/app_platform.dart';
import '../../../core/services/home_widgets/home_widget_content.dart';
import '../../../core/services/home_widgets/home_widget_kind.dart';
import '../../../core/services/home_widgets/home_widget_settings.dart';

/// 原生口径需要的上下文。
class HomeWidgetNativeContext {
  const HomeWidgetNativeContext({
    required this.features,
    this.aiHubAvailable = false,
    required this.languageCode,
    required this.writableNotebooks,
    this.writableNotebookChapters = const <String, Set<String>>{},
    this.readableNotebooks = const <String, String>{},
    this.tagNames = const <String>{},
  });

  final AppFeatures features;

  /// AI 助手主页是否真正可用（与 `aiHubAvailableProvider` 同口径）。
  final bool aiHubAvailable;
  final String languageCode;

  /// 能写进去的日记本 id → 名字（见 `HomeWidgetDataSource`）。
  final Map<String, String> writableNotebooks;

  /// 能写进去的日记本 id → 当前有效的章节 id 集合。
  final Map<String, Set<String>> writableNotebookChapters;

  /// 能看的日记本（非私密）id → 名字，最近日记的来源只认这些。
  final Map<String, String> readableNotebooks;

  /// 现有标签的名字。
  final Set<String> tagNames;

  bool get isZh => languageCode.startsWith('zh');
}

/// 某种类的小组件所需的功能整体是否开启。
bool homeWidgetKindAvailable(HomeWidgetKind kind, AppFeatures features) =>
    switch (kind.requirement) {
      HomeWidgetRequirement.none => true,
      HomeWidgetRequirement.calendar => features.calendar,
      HomeWidgetRequirement.todos => features.todos,
      HomeWidgetRequirement.todoFocus => features.todoFocusEnabled,
      HomeWidgetRequirement.anniversaries => features.anniversariesEnabled,
      HomeWidgetRequirement.explore => features.explore,
      HomeWidgetRequirement.notebooks => features.notebooks,
    };

/// 快速记录与单键快捷在当前功能开关下可用的动作。
bool quickCaptureActionAvailable(
  QuickCaptureAction action,
  AppFeatures features, {
  bool aiHubAvailable = false,
}) => switch (action) {
  QuickCaptureAction.write ||
  QuickCaptureAction.search ||
  QuickCaptureAction.browse => true,
  QuickCaptureAction.camera => AppPlatform.supportsCameraCapture,
  QuickCaptureAction.voice => AppPlatform.supportsAudioRecording,
  QuickCaptureAction.todo || QuickCaptureAction.habit => features.todos,
  QuickCaptureAction.focus => features.todoFocusEnabled,
  QuickCaptureAction.calendar => features.calendar,
  QuickCaptureAction.mindMap => features.mindMaps,
  QuickCaptureAction.ai => features.ai && aiHubAvailable,
};

String _quickActionIconKey(QuickCaptureAction action) => switch (action) {
  QuickCaptureAction.write => 'write',
  QuickCaptureAction.camera => 'camera',
  QuickCaptureAction.voice => 'voice',
  QuickCaptureAction.todo => 'todo',
  QuickCaptureAction.calendar => 'calendar',
  QuickCaptureAction.search => 'search',
  QuickCaptureAction.browse => 'browse',
  QuickCaptureAction.habit => 'habit',
  QuickCaptureAction.focus => 'play',
  QuickCaptureAction.mindMap => 'mindMap',
  QuickCaptureAction.ai => 'ai',
};

/// 最近日记一个实例实际取数的来源键：`all`、`pinned`、`notebook:<id>` 或
/// `tag:<名字>`；失效的来源落回 `all`。快照「最近日记」一节按这个键存。
String homeWidgetRecentSourceKey(
  RecentDiariesContent content,
  HomeWidgetNativeContext context,
) => switch (content.source) {
  RecentDiariesSource.all => 'all',
  RecentDiariesSource.pinned => 'pinned',
  RecentDiariesSource.notebook =>
    context.features.notebooks &&
            context.readableNotebooks.containsKey(content.notebookId)
        ? 'notebook:${content.notebookId}'
        : 'all',
  RecentDiariesSource.tag =>
    context.tagNames.contains(content.tagName)
        ? 'tag:${content.tagName}'
        : 'all',
};

Map<String, Object?> homeWidgetNativeConfig(
  HomeWidgetInstance instance,
  HomeWidgetNativeContext context,
) {
  var disabled = !homeWidgetKindAvailable(instance.kind, context.features);
  String? disabledIcon;
  if (!disabled) {
    final content = instance.content;
    if (content is QuickShortcutContent &&
        !quickCaptureActionAvailable(
          content.action,
          context.features,
          aiHubAvailable: context.aiHubAvailable,
        )) {
      disabled = true;
      disabledIcon = _quickActionIconKey(content.action);
    } else if (content is QuickCaptureContent &&
        content.actions.isNotEmpty &&
        content.actions.every(
          (QuickCaptureAction action) => !quickCaptureActionAvailable(
            action,
            context.features,
            aiHubAvailable: context.aiHubAvailable,
          ),
        )) {
      disabled = true;
      disabledIcon = _quickActionIconKey(content.actions.first);
    }
  }
  return <String, Object?>{
    'kind': instance.kind.id,
    'disabled': disabled,
    if (disabledIcon != null) 'disabledIcon': disabledIcon,
    'style': instance.style.toNative(),
    'content': switch (instance.content) {
      final QuickCaptureContent content => _quickCapture(content, context),
      final QuickShortcutContent content => _quickShortcut(content, context),
      final TodayContent content => _today(content, context),
      final AnniversaryContent content => <String, Object?>{
        'display': content.display.name,
        'id': ?content.anniversaryId,
        'date': content.showDate,
      },
      final HabitsWidgetContent content => <String, Object?>{
        'mode': content.mode.name,
        'habit': ?content.habitId,
        'tap': content.tapAction.name,
      },
      final TodoListContent content => <String, Object?>{
        'view': content.view.name,
        'list': ?content.listId,
        'completed': content.showCompleted,
        'due': content.showDue,
      },
      final MoodCalendarContent content => <String, Object?>{
        'moods': content.showMoods,
        'written': content.showWritten,
        'holiday': _almanac(content.holiday, context),
      },
      final OnThisDayContent content => <String, Object?>{
        'match': content.match.name,
        'photo': content.showPhoto,
        'excerpt': content.showExcerpt,
      },
      final RecentDiariesContent content => _recent(content, context),
      final WritingStatsContent content => <String, Object?>{
        'basis': content.basis.name,
        'heatmap': content.showHeatmap,
        'goal': content.monthlyGoal,
        'metric': content.primaryMetric.name,
      },
      final PhotoMemoriesContent content => <String, Object?>{
        'source': homeWidgetPhotoSourceKey(content, context),
        'date': content.showDate,
        'shape': content.shape.name,
      },
      final GlanceContent content => <String, Object?>{
        'lunar': _almanac(content.lunar, context),
        'streak': content.showStreak && context.features.explore,
        'todos': content.showTodos && context.features.todos,
        'mood': content.showMood,
        'anniversary':
            content.showAnniversary && context.features.anniversariesEnabled,
        'onThisDay': content.showOnThisDay,
        'calendar': context.features.calendar,
      },
      final WeekContent content => <String, Object?>{
        'moods': content.showMoods,
        'words': content.showWords,
      },
      final YearPixelsContent content => <String, Object?>{
        'legend': content.showLegend,
        'summary': content.showSummary,
      },
      final FocusContent content => <String, Object?>{
        'goalMinutes': content.dailyGoalMinutes,
        'sessions': content.showSessions,
      },
      final NotebookWidgetContent content => <String, Object?>{
        if (content.notebookId != null &&
            context.writableNotebooks.containsKey(content.notebookId))
          'notebook': content.notebookId,
        'goal': content.showGoal,
        'desc': content.showDescription,
        'smallTap': content.smallTapAction.name,
      },
      final TimeProgressContent content => <String, Object?>{
        'period': content.period.name,
      },
    },
  };
}

Map<String, Object?> _quickShortcut(
  QuickShortcutContent content,
  HomeWidgetNativeContext context,
) {
  final notebook = content.action.supportsNotebookTarget
      ? content.notebookId
      : null;
  final validNotebook =
      notebook != null &&
          context.features.notebooks &&
          context.writableNotebooks.containsKey(notebook)
      ? notebook
      : null;
  final chapter = content.chapterId;
  final validChapter =
      validNotebook != null &&
          chapter != null &&
          (context.writableNotebookChapters[validNotebook]?.contains(chapter) ??
              false)
      ? chapter
      : null;
  return <String, Object?>{
    'actions': <String>[content.action.name],
    if (validNotebook != null) 'notebook': validNotebook,
    if (validChapter != null) 'chapter': validChapter,
    'labels': true,
    'greeting': content.showStatus,
    'status': content.showStatus,
  };
}

Map<String, Object?> _quickCapture(
  QuickCaptureContent content,
  HomeWidgetNativeContext context,
) {
  final actions = <String>[
    for (final action in content.actions)
      if (quickCaptureActionAvailable(
        action,
        context.features,
        aiHubAvailable: context.aiHubAvailable,
      ))
        action.name,
  ];
  final notebook = content.notebookId;
  final validNotebook =
      notebook != null &&
          context.features.notebooks &&
          context.writableNotebooks.containsKey(notebook)
      ? notebook
      : null;
  final chapter = content.chapterId;
  final validChapter =
      validNotebook != null &&
          chapter != null &&
          (context.writableNotebookChapters[validNotebook]?.contains(chapter) ??
              false)
      ? chapter
      : null;
  return <String, Object?>{
    'actions': actions.isEmpty
        ? <String>[QuickCaptureAction.write.name]
        : actions,
    if (validNotebook != null) 'notebook': validNotebook,
    if (validChapter != null) 'chapter': validChapter,
    'labels': content.showLabels,
    'greeting': content.showGreeting,
  };
}

Map<String, Object?> _today(
  TodayContent content,
  HomeWidgetNativeContext context,
) {
  bool resolve(HomeWidgetAlmanacMode mode) => _almanac(mode, context);
  final tap = switch (content.tapAction) {
    TodayTapAction.calendar when !context.features.calendar =>
      TodayTapAction.app,
    final action => action,
  };
  return <String, Object?>{
    'lunar': resolve(content.lunar),
    'holiday': resolve(content.holiday),
    'writing': content.showWriting,
    'todos': content.showTodos && context.features.todos,
    'yearProgress': content.showYearProgress,
    'mood': content.showMood,
    'tap': tap.name,
  };
}

/// 照片回忆一个实例取照片的来源键：`all`、`onThisDay` 或 `notebook:<id>`；失效的
/// 日记本落回 `all`。
String homeWidgetPhotoSourceKey(
  PhotoMemoriesContent content,
  HomeWidgetNativeContext context,
) => switch (content.source) {
  PhotoMemorySource.all => 'all',
  PhotoMemorySource.onThisDay => 'onThisDay',
  PhotoMemorySource.notebook =>
    context.features.notebooks &&
            context.readableNotebooks.containsKey(content.notebookId)
        ? 'notebook:${content.notebookId}'
        : 'all',
};

Map<String, Object?> _recent(
  RecentDiariesContent content,
  HomeWidgetNativeContext context,
) {
  final key = homeWidgetRecentSourceKey(content, context);
  final notebook = key.startsWith('notebook:') ? content.notebookId : null;
  return <String, Object?>{
    'source': key,
    // 表头：日记本名、“#标签”；全部与置顶由原生取快照里的文案。
    if (notebook != null) 'title': context.readableNotebooks[notebook],
    if (key.startsWith('tag:')) 'title': '#${content.tagName}',
    if (notebook != null && context.writableNotebooks.containsKey(notebook))
      'notebook': notebook,
    'photos': content.showPhotos,
    'excerpt': content.showExcerpt,
  };
}

/// 农历 / 节假日的“跟随语言”按界面语言落成显示与否（与日历页同一规则）。
bool _almanac(HomeWidgetAlmanacMode mode, HomeWidgetNativeContext context) =>
    switch (mode) {
      HomeWidgetAlmanacMode.locale => context.isZh,
      HomeWidgetAlmanacMode.always => true,
      HomeWidgetAlmanacMode.never => false,
    };
