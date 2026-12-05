import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../controllers/todo_navigation.dart';
import '../providers/todo_achievement_providers.dart';
import 'todo_milestone_dialog.dart';

/// 里程碑庆祝的宿主（挂在首页外壳里，不占位置）：看着
/// [todoMilestoneCelebrationProvider]，有刚解锁的里程碑且首页是当前页时弹
/// 一次 [showTodoMilestoneDialog]；点“查看成就”打开成就页。
///
/// 等“首页是当前页”：在打卡详情面板、专注页等上层页面里解锁时，先不弹，
/// 回到首页再弹（`ModalRoute.of` 在当前页变化时让这里重建）。
class TodoMilestoneCelebrationHost extends ConsumerStatefulWidget {
  const TodoMilestoneCelebrationHost({super.key});

  @override
  ConsumerState<TodoMilestoneCelebrationHost> createState() =>
      _TodoMilestoneCelebrationHostState();
}

class _TodoMilestoneCelebrationHostState
    extends ConsumerState<TodoMilestoneCelebrationHost> {
  bool _showing = false;

  @override
  Widget build(BuildContext context) {
    final pending = ref.watch(todoMilestoneCelebrationProvider);
    final current = ModalRoute.of(context)?.isCurrent ?? true;
    if (pending != null && current && !_showing) {
      _showing = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_show()));
    }
    return const SizedBox.shrink();
  }

  Future<void> _show() async {
    if (!mounted || !(ModalRoute.of(context)?.isCurrent ?? true)) {
      _showing = false;
      return;
    }
    final milestone = ref
        .read(todoMilestoneCelebrationProvider.notifier)
        .take();
    if (milestone == null) {
      _showing = false;
      return;
    }
    final next = ref.read(todoMilestoneBoardProvider)?.nextAfter(milestone.id);
    final view = await showTodoMilestoneDialog(
      context,
      milestone: milestone,
      next: next,
    );
    _showing = false;
    if (view && mounted) unawaited(openTodoAchievementsPage(context));
  }
}
