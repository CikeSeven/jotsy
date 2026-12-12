import '../../../core/database/app_database.dart';
import '../models/diary_edit_neighbors.dart';
import '../models/diary_preview_sequence.dart';
import 'diary_open_flow.dart';

/// 按 [sequence] 记下的列表条件一次取出全部日记 id，只把快照之后的部分接在
/// 后面（见 [DiaryPreviewSequence.extendedWith]），已有的序号不变。列表本就
/// 加载完（没有条件）时原样返回快照。
///
/// 预览页左右翻页（`DiaryPreviewPager`）与直接编辑时编辑页的上一篇 /
/// 下一篇（`DiaryEditSequencePage`，#539）共用；只读 id，不读正文。失败时
/// 抛出，调用方停在已加载的部分。
Future<List<String>> loadFullDiaryPreviewSequence(
  AppDatabase database,
  DiaryPreviewSequence sequence,
) async {
  final query = sequence.query;
  if (query == null) return sequence.ids;
  final all = await database.getActiveDiaryIds(
    keyword: query.keyword,
    requiredTagIds: query.requiredTagIds,
    sortMode: query.sortMode,
    scope: query.scope,
    matchComments: query.matchComments,
    includeArchived: query.includeArchived,
    ignorePinned: query.ignorePinned,
    filter: query.filter,
  );
  return sequence.extendedWith(all);
}

/// 沿顺序 [ids] 从 [startIndex] 往 [direction]（-1 上一篇 / +1 下一篇）分批
/// 查库，跳过已移入回收站、未解封的时间胶囊、查不到的日记与导图日记，返回
/// 最近一篇可直接编辑的邻篇；到达列表末尾仍无结果时返回 null。
///
/// 首批只查紧邻的 1 篇（常规场景它即可编辑，避免多读正文），遇到不可编辑
/// 记录后再按 [batchSize] 逐批扫描，不设总扫描上限，直到找到或扫至末尾。
/// 每批结束后经 [isCancelled] 检查是否已失效。
Future<DiaryEditNeighbor?> findEditableDiaryNeighbor({
  required AppDatabase database,
  required List<String> ids,
  required int startIndex,
  required int direction,
  int batchSize = 20,
  bool Function()? isCancelled,
  DateTime Function()? now,
}) async {
  var cursor = startIndex + direction;
  var limit = 1;
  while (cursor >= 0 && cursor < ids.length) {
    final batch = <String>[];
    while (batch.length < limit && cursor >= 0 && cursor < ids.length) {
      batch.add(ids[cursor]);
      cursor += direction;
    }
    limit = batchSize;
    final rows = await database.getDiariesByDiaryIds(batch);
    if (isCancelled?.call() ?? false) return null;
    final clock = (now ?? DateTime.now)();
    for (final id in batch) {
      final row = rows[id];
      if (canOpenDiaryRowInEditor(row, now: clock) && !isMindMapDiaryRow(row)) {
        return DiaryEditNeighbor(diaryId: id, title: row!.title);
      }
    }
  }
  return null;
}
