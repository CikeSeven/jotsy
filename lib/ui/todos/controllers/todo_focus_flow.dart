import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../widgets/container_transform/container_transform_source.dart';
import 'todo_focus_controller.dart';
import 'todo_navigation.dart';

/// 为 [row]（null 为不关联、只计时）开始专注并打开专注页（详情“更多”、
/// 侧滑、计时打卡的详情、今天视图的专注卡与桌面快捷键共用）。
///
/// 已经在为别的待办计时时不打断它：直接打开专注页，看到的是正在进行的那
/// 一段（要换一条，先在那里结束）。走完、等下一步的那一段让位给新的这条。
///
/// 不等开始写完再翻页：计时状态在 `start` 里同步换好，存本机与排通知随后
/// 完成，专注页（[origin] 给出时从那张卡片展开）首帧就是走着的样子，转场
/// 不被这些 IO 拖慢。
Future<void> startTodoFocus(
  BuildContext context,
  WidgetRef ref,
  TodoRow? row, {
  ContainerTransformOrigin? origin,
}) async {
  final focus = ref.read(todoFocusProvider);
  if (focus.run == null) {
    unawaited(
      ref
          .read(todoFocusProvider.notifier)
          .start(todoId: row?.todoId, title: row?.title ?? ''),
    );
  }
  if (!context.mounted) return;
  await openTodoFocusPage(context, origin: origin);
}
