// 点桌面小组件后打开哪个页面（由首页在收到 `homeWidgetLaunchRequestProvider`
// 时调用）。
//
// 每个目标只走应用里的统一入口（AGENTS.md §6）：写日记 `runDiaryCreateEntryFlow`
// （拍照记 / 录音记带 `initialAction`）、打开日记 `openDiaryPage`、
// 新待办 `showTodoQuickAddSheet`、日历切 Tab 后经 `calendarFocusRequestProvider`
// 选中那天、搜索 `DiarySearchPage.buildRoute`、纪念日 `openAnniversaryList` /
// `openAnniversaryDetail`、重新配置打开小组件工作室。
//
// 链接来自桌面，可能早于功能开关或日记本的变化：每一步都按当前状态再判断
// 一次——功能已关闭、日记本已不能写时降级为只打开首页或不指定日记本，日记
// 已变成私密时只打开首页（按 id 打开本身不过滤私密），绝不因为桌面上留着旧
// 链接而绕过功能开关或私密规则。应用锁的遮罩盖在导航
// 之上，打开的页面同样要先解锁。

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/app_service.dart';
import '../../../core/services/home_widgets/home_widget_launch.dart';
import '../../ai/controllers/ai_assistant_entry.dart';
import '../../ai/pages/settings/ai_settings_page.dart';
import '../../ai/providers/ai_providers.dart';
import '../../anniversaries/controllers/anniversary_navigation.dart';
import '../../calendar/providers/calendar_focus_request_provider.dart';
import '../../diaries/controllers/diary_create_entry_flow.dart';
import '../../diaries/controllers/diary_open_flow.dart';
import '../../diaries/pages/diary_search_page.dart';
import '../../home/models/home_tab.dart';
import '../../notebooks/controllers/notebook_navigation.dart';
import '../../notebooks/providers/notebook_providers.dart';
import '../../notebooks/viewmodels/notebook_book_layout.dart';
import '../../notebooks/viewmodels/notebook_tree.dart';
import '../../settings/providers/app_features_provider.dart';
import '../../todos/controllers/todo_focus_controller.dart';
import '../../todos/controllers/todo_navigation.dart';
import '../../todos/models/todo_view.dart';
import '../../todos/providers/todo_reminder_providers.dart';
import '../../todos/sections/todo_habit_detail_sheet.dart';
import '../../todos/widgets/todo_quick_add_sheet.dart';
import '../pages/home_widget_studio_page.dart';
import '../pages/home_widgets_page.dart';
import '../providers/home_widget_providers.dart';

/// 切到首页的某个 Tab；该 Tab 因功能关闭不可见时返回 false。
typedef HomeTabSwitcher = Future<bool> Function(HomeTab tab);

Future<void> openHomeWidgetLaunch(
  BuildContext context,
  WidgetRef ref,
  HomeWidgetLaunch launch, {
  required HomeTabSwitcher switchToTab,
}) async {
  final features = ref.read(appFeaturesProvider);
  switch (launch) {
    case HomeWidgetOpenAppLaunch():
      return;
    case HomeWidgetBrowseDiariesLaunch():
      Navigator.of(context).popUntil((Route<dynamic> route) => route.isFirst);
      await switchToTab(HomeTab.diaries);
    case HomeWidgetWriteLaunch(
      :final notebookId,
      :final chapterId,
      :final capture,
    ):
      if (capture == HomeWidgetCapture.mindMap && !features.mindMaps) return;
      final target = features.notebooks && notebookId != null
          ? await _resolveWriteTarget(ref, notebookId, chapterId)
          : (notebookId: null, chapterId: null);
      if (!context.mounted) return;
      await runDiaryCreateEntryFlow(
        context,
        ref,
        notebookId: target.notebookId,
        chapterId: target.chapterId,
        initialAction: switch (capture) {
          HomeWidgetCapture.camera => DiaryCreateInitialAction.camera,
          HomeWidgetCapture.voice => DiaryCreateInitialAction.voice,
          HomeWidgetCapture.mindMap => DiaryCreateInitialAction.mindMap,
          null => null,
        },
      );
    case HomeWidgetDiaryLaunch(:final diaryId):
      // 快照里不会有私密日记，但日记可能在小组件上次刷新后被收进了私密本子。
      if (await ref.read(appDatabaseProvider).isDiaryPrivate(diaryId) ||
          !context.mounted) {
        return;
      }
      Navigator.of(context).popUntil((Route<dynamic> route) => route.isFirst);
      await openDiaryPage(context, ref, diaryId: diaryId);
    case HomeWidgetNewTodoLaunch(:final listId):
      if (!features.todos) return;
      // 清单已被删除时快速新建面板自己按“不放进清单”处理。
      await showTodoQuickAddSheet(
        context,
        preset: TodoQuickAddPreset(listId: listId),
      );
    case HomeWidgetTodoLaunch(:final todoId):
      if (!features.todos) return;
      // 与点待办提醒通知同一做法：切到待办 Tab 再打开详情。
      Navigator.of(context).popUntil((Route<dynamic> route) => route.isFirst);
      if (!await switchToTab(HomeTab.todos) || !context.mounted) return;
      await openTodoDetail(context, todoId);
    case HomeWidgetTodosLaunch():
      if (!features.todos) return;
      Navigator.of(context).popUntil((Route<dynamic> route) => route.isFirst);
      await switchToTab(HomeTab.todos);
    case HomeWidgetHabitsLaunch():
      if (!features.todos) return;
      Navigator.of(context).popUntil((Route<dynamic> route) => route.isFirst);
      ref
          .read(todoViewRequestProvider.notifier)
          .request(const TodoView.smart(TodoSmartView.habits));
      await switchToTab(HomeTab.todos);
    case HomeWidgetHabitDetailLaunch(:final todoId):
      if (!features.todos) return;
      Navigator.of(context).popUntil((Route<dynamic> route) => route.isFirst);
      ref
          .read(todoViewRequestProvider.notifier)
          .request(const TodoView.smart(TodoSmartView.habits));
      if (!await switchToTab(HomeTab.todos) || !context.mounted) return;
      final row = await ref.read(appDatabaseProvider).getTodo(todoId);
      if (!context.mounted || row?.habit == null) return;
      await showTodoHabitDetailSheet(context, todoId);
    case HomeWidgetFocusLaunch(:final start):
      if (!features.todoFocusEnabled) return;
      if (start && ref.read(todoFocusProvider).run == null) {
        await ref
            .read(todoFocusProvider.notifier)
            .start(todoId: null, title: '');
      }
      if (!context.mounted) return;
      await openTodoFocusPage(context);
    case HomeWidgetAiLaunch():
      if (!features.ai) return;
      if (ref.read(aiHubAvailableProvider)) {
        await openAiAssistant(context, ref);
      } else {
        await Navigator.of(context).push<void>(
          MaterialPageRoute<void>(builder: (_) => const AiSettingsPage()),
        );
      }
    case HomeWidgetNotebookLaunch(:final notebookId):
      if (!features.notebooks) return;
      var tree = ref.read(notebookTreeProvider);
      if (tree == null) {
        final rows = await ref.read(appDatabaseProvider).watchNotebooks().first;
        if (!context.mounted) return;
        tree = NotebookTree(rows);
      }
      final notebook = tree[notebookId];
      if (notebook == null || notebook.isPrivate) return;
      await openNotebookFromAnywhere(context, ref, notebook);
    case HomeWidgetCalendarLaunch(:final day):
      if (!features.calendar) return;
      Navigator.of(context).popUntil((Route<dynamic> route) => route.isFirst);
      if (!await switchToTab(HomeTab.calendar)) return;
      ref
          .read(calendarFocusRequestProvider.notifier)
          .request(day ?? DateTime.now());
    case HomeWidgetSearchLaunch():
      await Navigator.of(context).push(DiarySearchPage.buildRoute());
    case HomeWidgetExploreLaunch():
      if (!features.explore) return;
      Navigator.of(context).popUntil((Route<dynamic> route) => route.isFirst);
      await switchToTab(HomeTab.explore);
    case HomeWidgetAnniversaryLaunch(:final anniversaryId):
      if (!features.anniversariesEnabled) return;
      // 纪念日已被删除时详情页自己显示“已删除”，不必在这里先查。
      if (anniversaryId == null) {
        await openAnniversaryList(context);
      } else {
        await openAnniversaryDetail(context, anniversaryId: anniversaryId);
      }
    case HomeWidgetConfigureLaunch(:final widgetId, :final kind):
      final settings = await ref.read(settingsServiceProvider.future);
      if (!context.mounted) return;
      final resolved =
          kind ??
          ref.read(homeWidgetSettingsProvider).instances[widgetId]?.kind;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          // 种类认不出（旧版本留下的链接）时打开小组件页，用户在列表里选。
          builder: (_) => resolved == null
              ? HomeWidgetsPage(settingsService: settings)
              : HomeWidgetStudioPage(
                  settingsService: settings,
                  kind: resolved,
                  widgetId: widgetId,
                ),
        ),
      );
  }
}

/// 复核桌面写日记链接里的目标日记本与章节：
/// - 只认现在仍能写进去的普通日记本（已删除、合上、变成私密含继承或智能本时
///   整体按不指定处理，连带丢弃章节）；
/// - 章节已不存在时只退回该本的未分章，仍保留日记本；
/// - 冷启动时书架 provider 尚未推送，退回读一次数据库以免误丢预设目标。
Future<({String? notebookId, String? chapterId})> _resolveWriteTarget(
  WidgetRef ref,
  String notebookId,
  String? chapterId,
) async {
  var tree = ref.read(notebookTreeProvider);
  if (tree == null) {
    final rows = await ref.read(appDatabaseProvider).watchNotebooks().first;
    tree = NotebookTree(rows);
  }
  final notebook = tree[notebookId];
  if (notebook == null ||
      !notebook.isManual ||
      notebook.isPrivate ||
      notebook.isClosed) {
    return (notebookId: null, chapterId: null);
  }
  final validChapterId = validNotebookChapterId(
    notebook.payload.chapters,
    chapterId,
  );
  return (notebookId: notebook.id, chapterId: validChapterId);
}
