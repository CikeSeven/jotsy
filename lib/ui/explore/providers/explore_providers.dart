import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../../core/services/app_service.dart';
import '../../../utils/provider_retention.dart';
import '../controllers/explore_comment_stats.dart';
import '../controllers/explore_media_stats.dart';
import '../models/explore_module_options.dart';
import '../models/explore_view_data.dart';

/// 探索页轻量日记流：
/// - 读取全部未删除日记（含归档）的概览字段；
/// - 不携带富文本 Delta 正文，避免切入探索页时做全量大字段传输；
/// - 与日记列表页筛选条件解耦，保证探索统计口径稳定。
final exploreDiariesProvider =
    StreamProvider.autoDispose<List<ExploreDiaryOverview>>((ref) {
      var retainedBytes = 0;
      final checkBudget = retainQueryWhileRecentlyUsed(
        ref,
        estimatedBytes: () => retainedBytes,
      );
      final db = ref.watch(appDatabaseProvider);
      return db.watchExploreDiaryOverviews().map((rows) {
        retainedBytes = rows.fold<int>(
          0,
          (total, row) =>
              total +
              160 +
              2 *
                  (row.title.length +
                      row.contentText.length +
                      row.metadata.length +
                      (row.cover?.length ?? 0)),
        );
        checkBudget();
        return rows;
      });
    });

/// 还没解封的时间胶囊（时间胶囊卡）。只在卡片显示时订阅。
final exploreLockedCapsulesProvider =
    StreamProvider.autoDispose<List<LockedCapsuleSummary>>(
      (Ref ref) => ref.watch(appDatabaseProvider).watchLockedCapsules(),
    );

/// “最近的留言”卡片最多显示的条数（数量选项里的最大值）。
final int exploreRecentCommentsMax = ExploreOptions.commentsCount.values.reduce(
  max,
);

/// 最近写下的留言（新 → 旧，“最近的留言”卡片）。只在卡片显示时订阅（留言
/// 功能关闭时卡片不出现，也就不查询）。
///
/// 固定取选项的最大条数、由卡片按选项截取：不按条数分 family，切换选项时
/// 不必重新订阅，自定义页预览也只需替换这一个 provider 换成示例数据。
final exploreRecentCommentsProvider =
    StreamProvider.autoDispose<List<DiaryCommentSummary>>(
      (Ref ref) => ref
          .watch(appDatabaseProvider)
          .watchRecentDiaryComments(limit: exploreRecentCommentsMax),
    );

/// 留言的回看统计（“最近的留言”卡片顶部）：只读留言与日记的时间，每次推送
/// 现算（[ExploreCommentStats.of]）。只在卡片显示时订阅。
final exploreCommentStatsProvider =
    StreamProvider.autoDispose<ExploreCommentStats>(
      (Ref ref) => ref
          .watch(appDatabaseProvider)
          .watchDiaryCommentTimings()
          .map(ExploreCommentStats.of),
    );

/// 媒体卡“包括正文里的图片”：最近更新的几篇带图日记里的图片（封面在前，
/// 再按正文顺序），同一来源只出现一次，最多 [limit] 张。
///
/// 只查最近的 `limit * 2` 篇：每篇至少一张图，通常够用；不够时就少显示几张，
/// 完整的图片在媒体画廊页里分页加载。
final exploreRecentMediaProvider = StreamProvider.autoDispose
    .family<List<ExploreMediaItem>, int>((Ref ref, int limit) {
      return ref
          .watch(appDatabaseProvider)
          .watchRecentMediaContents(limit: limit * 2)
          .asyncMap((rows) => ExploreMediaStats.loadRecent(rows, limit: limit));
    });

/// 数据看板的照片数：日记 id → 这篇的图片数（封面与正文图片去重）。只在
/// 看板选了“照片”时订阅（要读带图日记的正文）。
final explorePhotoCountsProvider = StreamProvider.autoDispose<Map<String, int>>(
  (Ref ref) {
    return ref
        .watch(appDatabaseProvider)
        .watchScopedMediaContents(DiaryListScope.all)
        .asyncMap(ExploreMediaStats.photoCounts);
  },
);
