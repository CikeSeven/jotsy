import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/services/app_features.dart';
import 'package:node_diary/core/services/app_service.dart';
import 'package:node_diary/core/services/settings_service.dart';
import 'package:node_diary/core/services/tag_order_codec.dart';
import 'package:node_diary/ui/diaries/models/diary_card_style/diary_card_style_settings.dart';
import 'package:node_diary/ui/diaries/sections/diary_head_section.dart'
    show DiaryLayoutMode;
import 'package:node_diary/ui/diaries/viewmodels/diary_view_preferences.dart';
import 'package:node_diary/ui/notebooks/models/notebook_scope_resolver.dart';
import 'package:node_diary/ui/notebooks/providers/home_notebook_scope_provider.dart'
    show scopeTagIdsProvider;
import 'package:node_diary/ui/notebooks/providers/home_notebook_scope_restore.dart';
import 'package:node_diary/ui/notebooks/providers/notebook_providers.dart';
import 'package:node_diary/utils/provider_retention.dart';

/// 列表筛选状态：关键词 + 选中的标签集合 + 标签栏是否处在多选模式。
class DiaryFilterState {
  const DiaryFilterState({
    this.keyword = '',
    this.selectedTagIds = const <int>{},
    this.multiSelect = false,
  });

  final String keyword;
  final Set<int> selectedTagIds;

  /// 首页标签栏是否已由长按进入多选模式（见 [isMultiSelect]）。
  final bool multiSelect;

  /// 是否处在多选模式：长按进入、点 ✕ 退出；选中两个以上（如恢复记住的
  /// 筛选）时一定是多选。多选模式下单击标签增减、不丢掉已选的，单选模式
  /// 下单击只选这一个。
  bool get isMultiSelect => multiSelect || selectedTagIds.length > 1;

  /// 生成新的筛选状态副本，保持不可变数据流。
  DiaryFilterState copyWith({
    String? keyword,
    Set<int>? selectedTagIds,
    bool? multiSelect,
  }) {
    return DiaryFilterState(
      keyword: keyword ?? this.keyword,
      selectedTagIds: selectedTagIds ?? this.selectedTagIds,
      multiSelect: multiSelect ?? this.multiSelect,
    );
  }
}

/// 已分页的日记查询结果。
class PagedDiariesResult {
  const PagedDiariesResult({
    required this.items,
    required this.limit,
    required this.hasMore,
  });

  final List<DiaryWithTags> items;
  final int limit;
  final bool hasMore;
}

/// 日记列表分页查询参数。
class DiaryPageQuery {
  const DiaryPageQuery({
    required this.keyword,
    required this.requiredTagIds,
    required this.limit,
    required this.sortMode,
    this.scope = DiaryListScope.all,
    this.matchComments = false,
    this.includeArchived = false,
    this.ignorePinned = false,
    this.filter,
  });

  final String keyword;
  final List<int> requiredTagIds;
  final int limit;
  final DiarySortMode sortMode;

  /// 是否连归档的日记一起查：只有搜索页勾选“含归档”时为 true。
  final bool includeArchived;

  /// 是否不在 SQL 排序里把置顶提到最前：时间线布局下置顶不插队，改由顶部
  /// 置顶横条承接，正文时间流保持严格时间顺序。
  final bool ignorePinned;

  /// 搜索页的筛选谓词（由 `DiarySearchFilters` 经智能日记本规则编译），
  /// null 即不筛选。谓词实现了值相等，同一组筛选重建出的查询命中同一个
  /// provider 实例。
  final DiaryScopePredicate? filter;

  /// 关键词是否也匹配留言：只有搜索页在开启留言功能时为 true，参与相等
  /// 比较（开关一变即换一个 provider 实例）。
  final bool matchComments;

  /// 查询范围（全部日记或某本日记本），参与相等比较：切换日记本即换一个
  /// provider 实例，不会命中别的范围的缓存。
  final DiaryListScope scope;

  /// 同一组筛选、排序与范围，窗口大小归零：不随翻页变化的查询 key（见
  /// `diaryTimelineProvider`）。
  DiaryPageQuery get timelineKey => limit == 0
      ? this
      : DiaryPageQuery(
          keyword: keyword,
          requiredTagIds: requiredTagIds,
          limit: 0,
          sortMode: sortMode,
          scope: scope,
          matchComments: matchComments,
          includeArchived: includeArchived,
          ignorePinned: ignorePinned,
          filter: filter,
        );

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }
    if (other is! DiaryPageQuery) {
      return false;
    }
    if (keyword != other.keyword ||
        limit != other.limit ||
        sortMode != other.sortMode ||
        scope != other.scope ||
        matchComments != other.matchComments ||
        includeArchived != other.includeArchived ||
        ignorePinned != other.ignorePinned ||
        filter != other.filter ||
        requiredTagIds.length != other.requiredTagIds.length) {
      return false;
    }
    for (var index = 0; index < requiredTagIds.length; index += 1) {
      if (requiredTagIds[index] != other.requiredTagIds[index]) {
        return false;
      }
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(
    keyword,
    limit,
    sortMode,
    scope,
    matchComments,
    includeArchived,
    ignorePinned,
    filter,
    Object.hashAll(requiredTagIds),
  );
}

/// 从设置里同步解析冷启动应恢复的“全部日记”标签筛选（去重、过滤无效 id 并排序）。
///
/// 由 [startupDiariesProvider]、[DiaryFilterNotifier] 与
/// `HomeNotebookScopeNotifier` 共用，保证预热查询与日记页首帧命中同一份
/// [DiaryPageQuery]，不再挂载首帧后再异步换查询导致列表闪空或二次刷新。
/// 偏好存储损坏或读取异常时按空筛选兜底，绝不阻断应用启动。
List<int> startupRememberedTagIds(SettingsService settings) {
  try {
    if (!settings.isTagFilterMemoryEnabled) {
      return const <int>[];
    }
    final normalized = <int>{
      for (final tagId in decodeTagOrder(settings.rememberedTagFilterIdsRaw))
        if (tagId > 0) tagId,
    }.toList(growable: false)..sort();
    return normalized;
  } catch (_) {
    return const <int>[];
  }
}

/// 日记筛选状态控制器。
///
/// 负责维护筛选条件，并向列表查询 provider 提供统一输入。
class DiaryFilterNotifier extends Notifier<DiaryFilterState> {
  bool _startupTagMemoryApplied = false;

  /// 是否已在冷启动构建时采纳过设置中的“记住标签筛选”。
  bool get startupTagMemoryApplied => _startupTagMemoryApplied;

  @override
  DiaryFilterState build() {
    _startupTagMemoryApplied = false;
    final settings = ref.read(settingsServiceProvider).asData?.value;
    final restored = ref.read(homeNotebookScopeRestoreProvider).value;
    if (settings != null && (restored == null || restored.isAll)) {
      _startupTagMemoryApplied = true;
      final remembered = startupRememberedTagIds(settings);
      if (remembered.isNotEmpty) {
        return DiaryFilterState(
          selectedTagIds: remembered.toSet(),
          multiSelect: remembered.length > 1,
        );
      }
    }
    return const DiaryFilterState();
  }

  /// 更新关键词筛选。
  void setKeyword(String value) {
    state = state.copyWith(keyword: value);
  }

  /// 单个标签开关，保留其余已选的标签（多选：同时带有这些标签才匹配），
  /// 并进入多选模式。把最后一个已选的也取消掉时直接回到单选模式，与点 ✕
  /// 的结果相同：一个都没选时留在多选模式没有意义，还得再点 ✕ 才能恢复。
  void toggleTag(int tagId, bool selected) {
    final next = <int>{...state.selectedTagIds};
    if (selected) {
      next.add(tagId);
    } else {
      next.remove(tagId);
    }
    state = state.copyWith(selectedTagIds: next, multiSelect: next.isNotEmpty);
  }

  /// 进入多选模式，已选的标签不变（单选模式下长按已选中的那一个）。
  void enterMultiSelect() {
    if (state.isMultiSelect) {
      return;
    }
    state = state.copyWith(multiSelect: true);
  }

  /// 单选模式下单击标签：只选这一个（#196），它已是唯一选中的标签时取消
  /// 选择。多选模式下的单击走 [toggleTag]（由 `DiariesPageController` 按
  /// [DiaryFilterState.isMultiSelect] 分流）。
  void selectOnlyTag(int tagId) {
    final current = state.selectedTagIds;
    final onlyThis = current.length == 1 && current.contains(tagId);
    state = state.copyWith(
      selectedTagIds: onlyThis ? <int>{} : <int>{tagId},
      multiSelect: false,
    );
  }

  /// 批量替换标签筛选，用于从设置中的“标签记忆”恢复状态、切换日记本时
  /// 换回各自的选择。模式按数量推断：两个以上为多选，否则回到单选。
  void setTags(Iterable<int> tagIds) {
    final normalized = <int>{
      for (final tagId in tagIds)
        if (tagId > 0) tagId,
    };
    state = state.copyWith(
      selectedTagIds: normalized,
      multiSelect: normalized.length > 1,
    );
  }

  /// 清空标签筛选（保留关键词）并回到单选模式（标签栏的 ✕）。
  void clearTags() {
    if (state.selectedTagIds.isEmpty && !state.multiSelect) {
      return;
    }
    state = state.copyWith(selectedTagIds: <int>{}, multiSelect: false);
  }
}

/// 筛选状态 provider。
final diaryFilterProvider =
    NotifierProvider<DiaryFilterNotifier, DiaryFilterState>(
      DiaryFilterNotifier.new,
    );

/// 分页/搜索查询实例在无人监听后的保留时长。
///
/// 两个查询 family 以（关键词、标签、窗口大小、排序）为 key：每次翻页、切换
/// 标签、输入搜索词都会产生新实例。实例此前永不释放，每个都常驻一份完整
/// 结果列表（含正文），用得越久内存只增不减。现在无人监听超过该时长才释放：
/// 短时间内来回切换（取消再勾回同一标签、从搜索返回）仍直接命中缓存，首帧
/// 不必等待重新查询；更早的查询不再常驻。
const Duration diaryQueryIdleRetention = queryIdleRetention;

/// 日记列表分页流 provider。
///
/// 列表页只订阅当前可见窗口大小，数据库层通过 `LIMIT` 直接返回窗口内数据，
/// 不再把全量命中结果交给 UI 层 `take()` 截断。
final pagedDiariesProvider = StreamProvider.autoDispose
    .family<PagedDiariesResult, DiaryPageQuery>((
      Ref ref,
      DiaryPageQuery query,
    ) {
      var retainedBytes = 0;
      final checkBudget = retainQueryWhileRecentlyUsed(
        ref,
        groupKey: ('paged', query.timelineKey),
        estimatedBytes: () => retainedBytes,
      );
      final db = ref.watch(appDatabaseProvider);
      final fetchLimit = query.limit + 1;
      return db
          .watchDiaries(
            keyword: query.keyword,
            requiredTagIds: query.requiredTagIds,
            limit: fetchLimit,
            sortMode: query.sortMode,
            scope: query.scope,
            matchComments: query.matchComments,
            ignorePinned: query.ignorePinned,
          )
          .map((items) {
            retainedBytes = estimateDiaryWithTagsListBytes(items);
            checkBudget();
            final hasMore = items.length > query.limit;
            return PagedDiariesResult(
              items: hasMore
                  ? items.take(query.limit).toList(growable: false)
                  : items,
              limit: query.limit,
              hasMore: hasMore,
            );
          })
          .distinct(_samePagedDiariesResult);
    });

/// 时间线顶部置顶横条的数据流：复用 [DiaryPageQuery] 的范围、关键词、标签与
/// 时间排序，单独查询 `is_pinned = 1` 的前 [DiaryPageQuery.limit] 条。
final pinnedDiariesProvider = StreamProvider.autoDispose
    .family<List<DiaryWithTags>, DiaryPageQuery>((
      Ref ref,
      DiaryPageQuery query,
    ) {
      retainQueryWhileRecentlyUsed(ref);
      final db = ref.watch(appDatabaseProvider);
      return db
          .watchPinnedDiaries(
            keyword: query.keyword,
            requiredTagIds: query.requiredTagIds,
            limit: query.limit,
            sortMode: query.sortMode,
            scope: query.scope,
            matchComments: query.matchComments,
          )
          .distinct(_sameDiaryWithTagsList);
    });

/// 时间线不按标题排序：当用户全局排序选的是标题时，时间线回落到同方向的
/// 创建时间顺序（由页面和启动预热共用同一口径）。
DiarySortMode timelineEffectiveSortMode(DiarySortMode sortMode) {
  if (sortMode.field != DiarySortField.title) {
    return sortMode;
  }
  return sortMode.direction == DiarySortDirection.ascending
      ? DiarySortMode.createdAsc
      : DiarySortMode.createdDesc;
}

/// 时间线是否处于“最早的在前”反向模式：视图以 `reverse: true` 默认落底在今天，
/// 向上滚动按需分页加载更早的历史日记。
bool isTimelineReversedSort({
  required DiaryLayoutMode layoutMode,
  required bool isBookOrder,
  required DiarySortMode sortMode,
}) =>
    layoutMode == DiaryLayoutMode.timeline &&
    !isBookOrder &&
    sortMode.direction == DiarySortDirection.ascending;

/// 时间线分页查询在 SQL 中使用的排序：反向模式从最新端（DESC）取窗口，
/// 避免首屏落底时需要拉取全库。
DiarySortMode timelineStorageSortMode(
  DiarySortMode effectiveSortMode, {
  required bool reversed,
}) => reversed
    ? effectiveSortMode.withDirection(DiarySortDirection.descending)
    : effectiveSortMode;

/// 日记页首屏窗口大小：日记页的初始窗口与启动预热共用，保证命中同一个查询。
const int diaryFirstPageSize = 20;

/// 启动预热：并行订阅日记页首帧将要使用的分页查询（含“记住标签筛选”恢复的
/// 标签条件）、标签流、书架流（开启日记本功能或恢复到日记本时）以及时间线
/// 置顶横条，待全部落地后再放行启动门控。
///
/// 门控放行时日记页首帧直接命中已就绪的 provider 实例：
/// - 列表与时间线置顶横条随首页一起出现，不先空白/转圈再硬切；
/// - 标签流与书架流均已到达，标签栏首帧即确定高度与“全部日记”切换胶囊，
///   消除“无标签 + 有日记本”场景下因两条流竞态产生的 36 → 0 → 36dp 跳动；
/// - 开启“记住标签筛选”的用户在全部日记下直接预热筛选后的列表，不先出全量
///   再切换查询。
/// 只依赖设置服务与启动时恢复的首页范围（两者都只在启动时变化一次）：之后
/// 的筛选、排序、范围变化不会让它切换到新实例，门控一旦放行就保持放行。
final startupDiariesProvider =
    Provider.autoDispose<AsyncValue<PagedDiariesResult>>((Ref ref) {
      final settings = ref.watch(settingsServiceProvider).asData?.value;
      final restored = ref.watch(homeNotebookScopeRestoreProvider).value;
      if (settings == null || restored == null) {
        return const AsyncValue<PagedDiariesResult>.loading();
      }
      final notebooksEnabled = AppFeatures.decode(
        settings.appFeaturesRawNotifier.value,
      ).notebooks;
      final tagsReady = ref.watch(
        tagListProvider.select((async) => async.hasValue || async.hasError),
      );
      // 恢复到日记本或“未收录”时，日记页标签栏只列当前范围用到的标签
      // （docs/rules/notebooks.md）；一并预热 scopeTagIdsProvider，避免首帧先
      // 闪出全局标签、下一帧再收掉。
      final scopeTagsReady =
          restored.isAll ||
          ref.watch(
            scopeTagIdsProvider(
              restored.scope,
            ).select((async) => async.hasValue || async.hasError),
          );
      final notebooksReady =
          (!notebooksEnabled && restored.state.notebookId == null) ||
          ref.watch(
            notebooksProvider.select(
              (async) => async.hasValue || async.hasError,
            ),
          );
      final viewPrefs = DiaryViewPreferences.fromRaw(
        sortRaw: settings.diarySortModeRaw,
        layoutRaw: settings.diaryLayoutModeRaw,
      );
      final notebookSort = restored.sort;
      final baseSortMode = notebookSort == null
          ? viewPrefs.sortMode
          : diarySortModeForNotebook(notebookSort);
      final isTimeline = viewPrefs.layoutMode == DiaryLayoutMode.timeline;
      final isBookOrder =
          restored.scope is DiaryNotebookScope &&
          (restored.scope as DiaryNotebookScope).bookOrder;
      final visualSortMode = isTimeline && !isBookOrder
          ? timelineEffectiveSortMode(baseSortMode)
          : baseSortMode;
      final reversedTimeline = isTimelineReversedSort(
        layoutMode: viewPrefs.layoutMode,
        isBookOrder: isBookOrder,
        sortMode: visualSortMode,
      );
      final querySortMode = timelineStorageSortMode(
        visualSortMode,
        reversed: reversedTimeline,
      );
      final requiredTagIds = restored.isAll
          ? startupRememberedTagIds(settings)
          : const <int>[];
      var pinnedReady = true;
      if (isTimeline) {
        final behavior = DiaryCardStyleSettings.decode(
          settings.diaryCardStyleRaw,
        ).timelineBehavior;
        if (behavior.pinned) {
          // 同步预热时间线置顶横条并纳入就绪门控，避免首帧为空后突然闪现。
          pinnedReady = ref.watch(
            pinnedDiariesProvider(
              DiaryPageQuery(
                keyword: '',
                requiredTagIds: requiredTagIds,
                limit: behavior.pinnedMax,
                sortMode: querySortMode,
                scope: restored.scope,
                ignorePinned: true,
              ),
            ).select((async) => async.hasValue || async.hasError),
          );
        }
      }
      final pageAsync = ref.watch(
        pagedDiariesProvider(
          DiaryPageQuery(
            keyword: '',
            requiredTagIds: requiredTagIds,
            limit: diaryFirstPageSize,
            sortMode: querySortMode,
            scope: restored.scope,
            ignorePinned: isTimeline,
          ),
        ),
      );
      if (!tagsReady || !scopeTagsReady || !notebooksReady || !pinnedReady) {
        return const AsyncValue<PagedDiariesResult>.loading();
      }
      return pageAsync;
    });

/// 搜索页独立数据源（关键词 + 标签 + 筛选 + 范围）。
///
/// 设计目的：
/// - 与主页 `diaryFilterProvider` 解耦，避免搜索页对主页筛选状态产生副作用；
/// - 支持搜索页内部以局部状态驱动联合查询（日记本“添加日记”页同样使用）。
final searchDiariesProvider = StreamProvider.autoDispose
    .family<PagedDiariesResult, DiaryPageQuery>((
      Ref ref,
      DiaryPageQuery query,
    ) {
      var retainedBytes = 0;
      final checkBudget = retainQueryWhileRecentlyUsed(
        ref,
        groupKey: ('search', query.timelineKey),
        estimatedBytes: () => retainedBytes,
      );
      final db = ref.watch(appDatabaseProvider);
      final fetchLimit = query.limit + 1;
      return db
          .watchDiaries(
            keyword: query.keyword,
            requiredTagIds: query.requiredTagIds,
            limit: fetchLimit,
            sortMode: query.sortMode,
            scope: query.scope,
            matchComments: query.matchComments,
            includeArchived: query.includeArchived,
            filter: query.filter,
          )
          .map((items) {
            retainedBytes = estimateDiaryWithTagsListBytes(items);
            checkBudget();
            final hasMore = items.length > query.limit;
            return PagedDiariesResult(
              items: hasMore
                  ? items.take(query.limit).toList(growable: false)
                  : items,
              limit: query.limit,
              hasMore: hasMore,
            );
          })
          .distinct(_samePagedDiariesResult);
    });

/// 搜索结果的总篇数（“共 N 篇”）：与 [searchDiariesProvider] 同一筛选与范围，
/// key 为不随翻页变化的 [DiaryPageQuery.timelineKey]，加载更多不会重查计数。
final searchDiaryCountProvider = StreamProvider.autoDispose
    .family<int, DiaryPageQuery>((Ref ref, DiaryPageQuery query) {
      retainQueryWhileRecentlyUsed(ref);
      final db = ref.watch(appDatabaseProvider);
      return db.watchActiveDiaryCount(
        keyword: query.keyword,
        requiredTagIds: query.requiredTagIds,
        scope: query.scope,
        matchComments: query.matchComments,
        includeArchived: query.includeArchived,
        filter: query.filter,
      );
    });

/// 比较两次分页流发射的结果是否完全一致：避免无关表写入（草稿自动保存、
/// 归档或其它日记本内的修改）引起当前可见列表反复重建与让位重绘。
bool _samePagedDiariesResult(PagedDiariesResult a, PagedDiariesResult b) {
  if (identical(a, b)) return true;
  if (a.hasMore != b.hasMore || a.limit != b.limit) {
    return false;
  }
  return _sameDiaryWithTagsList(a.items, b.items);
}

bool _sameDiaryWithTagsList(List<DiaryWithTags> a, List<DiaryWithTags> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    final left = a[i];
    final right = b[i];
    if (identical(left, right)) continue;
    if (left.diary != right.diary ||
        !listEquals(left.tags, right.tags) ||
        !listEquals(left.notebooks, right.notebooks)) {
      return false;
    }
  }
  return true;
}
