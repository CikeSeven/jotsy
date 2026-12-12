import '../../../core/database/app_database.dart';
import '../models/diary_preview_sequence.dart';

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
