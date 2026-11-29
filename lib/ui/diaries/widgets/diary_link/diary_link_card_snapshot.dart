import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/database/app_database.dart';
import '../../../notebooks/viewmodels/notebook_tree.dart';
import '../../../notebooks/viewmodels/notebook_view.dart';

/// 离屏长图导出期间冻结的链接卡片数据快照。
///
/// 在首带布局锁定前由 `prewarmDiaryLongImageLinks` 一次性采样生成，整次导出
/// 过程内 [DiaryLinkCard] 直接读取这份不可变快照而不再订阅实时数据库
/// `StreamProvider`；即便某条查询在预热阶段超时、或导出途中后台同步更新了
/// 目标日记 / 日记本，卡片高度也绝不会在分带中途变化，避免后续条带拼接错位。
@immutable
class DiaryLinkCardSnapshot {
  const DiaryLinkCardSnapshot({
    required this.now,
    this.diaries = const <String, AsyncValue<DiaryWithTags?>>{},
    this.privateDiaryIds = const <String>{},
    this.notebooksEnabled = true,
    this.notebookTree,
    this.notebookEntryCounts = const <String, int>{},
    this.computedNotebookCounts = const <String, int?>{},
  });

  /// 空快照（日记中无可见链接卡片时使用，仍提供一致的冻结上下文）。
  factory DiaryLinkCardSnapshot.empty({DateTime? now}) =>
      DiaryLinkCardSnapshot(now: now ?? DateTime.now());

  /// 采样时刻（固定时间胶囊是否已解封的判断口径）。
  final DateTime now;

  /// 按日记 id 冻结的查询结果：已加载时为 `AsyncData`（含目标不存在 / 私密的
  /// `AsyncData(null)`），预热超时未返回时固定为 `AsyncLoading`。
  final Map<String, AsyncValue<DiaryWithTags?>> diaries;

  /// 预热阶段采样到的私密日记 id 集合。
  final Set<String> privateDiaryIds;

  /// 采样时的日记本功能开关状态。
  final bool notebooksEnabled;

  /// 预热阶段采样到的日记本书架树；尚未加载完成时为 null。
  final NotebookTree? notebookTree;

  /// 普通日记本的篇数映射。
  final Map<String, int> notebookEntryCounts;

  /// 智能日记本与有子本的日记本的合并篇数映射。
  final Map<String, int?> computedNotebookCounts;

  AsyncValue<DiaryWithTags?> diaryFor(String diaryId) =>
      diaries[diaryId] ?? const AsyncValue<DiaryWithTags?>.loading();

  /// 与 `watchNotebookDisplayCount` 保持一致的冻结篇数读取。
  int? notebookDisplayCount(NotebookView notebook) {
    if (notebook.isSmart || notebook.hasChildren) {
      return computedNotebookCounts[notebook.id];
    }
    return notebook.isManual ? notebookEntryCounts[notebook.id] ?? 0 : null;
  }
}

/// 向离屏长图捕获子树提供冻结后的 [DiaryLinkCardSnapshot]。
///
/// 非捕获场景下 [maybeOf] 返回 null，[DiaryLinkCard] 照常订阅实时 provider。
class DiaryLinkCardSnapshotScope extends InheritedWidget {
  const DiaryLinkCardSnapshotScope({
    super.key,
    required this.snapshot,
    required super.child,
  });

  final DiaryLinkCardSnapshot snapshot;

  static DiaryLinkCardSnapshot? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<DiaryLinkCardSnapshotScope>()
      ?.snapshot;

  @override
  bool updateShouldNotify(DiaryLinkCardSnapshotScope oldWidget) =>
      !identical(snapshot, oldWidget.snapshot);
}
