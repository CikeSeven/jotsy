import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/app_service.dart';
import '../../app_surface/models/app_surface_enums.dart';
import '../../app_surface/widgets/app_page_background.dart';
import '../../widgets/container_transform/container_transform_route.dart';
import '../../widgets/container_transform/container_transform_source.dart';

import '../pages/todo_achievements_page.dart';
import '../pages/todo_focus_page.dart';
import '../pages/todo_lists_page.dart';
import '../pages/todo_search_page.dart';
import '../pages/todo_settings_page.dart';
import '../pages/todo_tags_page.dart';
import '../sections/todo_detail_sheet.dart';
import '../sections/todo_habit_detail_sheet.dart';
import '../providers/todo_reminder_providers.dart';

/// 待办相关页面的统一导航入口（待办页、日历、日记预览页、通知点开共用）；
/// 禁止另拼路由。

/// 打开一条待办的详情：可拖动的底部面板（日历、日记、搜索、通知点开与窄
/// 窗口的待办页）。宽窗口待办页的三栏布局由页面自己放进右侧详情栏。
Future<void> openTodoDetail(BuildContext context, String todoId) =>
    showTodoDetailSheet(context, todoId);

Future<void> openTodoNotificationDetail(
  BuildContext context,
  TodoNotificationTarget target,
) async {
  if (!target.habit) return openTodoDetail(context, target.todoId);
  final database = ProviderScope.containerOf(
    context,
    listen: false,
  ).read(appDatabaseProvider);
  final row = await database.getTodo(target.todoId);
  if (context.mounted && row?.habit != null) {
    await showTodoHabitDetailSheet(context, target.todoId);
  }
}

/// 打开待办搜索页。
Future<void> openTodoSearch(BuildContext context) {
  return Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (BuildContext context) => const TodoSearchPage(),
    ),
  );
}

/// 打开清单管理页（改名、颜色、图标、拖动排序、删除）。
Future<void> openTodoListsManage(BuildContext context) {
  return Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (BuildContext context) => const TodoListsPage(),
    ),
  );
}

/// 打开待办标签管理页（改名 / 合并、删除）。
Future<void> openTodoTagsManage(BuildContext context) {
  return Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (BuildContext context) => const TodoTagsPage(),
    ),
  );
}

/// 打开成就页（待办“更多”菜单、待办设置、探索页成就卡与里程碑弹窗）。
Future<void> openTodoAchievementsPage(BuildContext context) {
  return Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (BuildContext context) => const TodoAchievementsPage(),
    ),
  );
}

/// 打开待办设置页（设置 → 待办）。
Future<void> openTodoSettings(BuildContext context) {
  return Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (BuildContext context) => const TodoSettingsPage(),
    ),
  );
}

/// 打开专注计时页（正在进行的那一段；开始一段经 `startTodoFocus`）。
///
/// 给出 [origin]（今天视图的专注卡，见 `ContainerTransformSource`）时专注页
/// 从这张卡片展开成整页、返回时缩回卡片；否则按普通页面打开。
Future<void> openTodoFocusPage(
  BuildContext context, {
  ContainerTransformOrigin? origin,
}) {
  Widget page(BuildContext context) => const TodoFocusPage();
  return Navigator.of(context).push<void>(
    origin == null
        ? MaterialPageRoute<void>(builder: page)
        : ContainerTransformPageRoute<void>(
            builder: page,
            origin: origin,
            backdrop: const AppPageBackgroundFill(
              area: AppBackgroundArea.other,
            ),
          ),
  );
}
