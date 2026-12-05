part of 'app_database.dart';

/// 日记留言表：重读旧日记时写给这一篇的回应或批注，与正文相互独立。
///
/// 设计要点：
/// 1. `commentId` 是业务唯一标识（UUID v4），备份合并按它判定“同一条”；
///    `id` 只用于本地；
/// 2. `diaryId` 存日记的**业务 id**、不建外键（与纪念日的 `linkedDiaryId`
///    同理）：备份恢复与合并时日记的本地 id 会变、业务 id 不变，合并时不必
///    换算；彻底删除日记时由删除事务一并删掉它的留言，软删除不动（从回收站
///    恢复后留言还在）；
/// 3. 文字、可选心情与可选图片：`mood` 为日记心情选项里的 emoji 原文（与
///    日记 metadata 的心情同一口径），用户之后改了心情选项，旧留言仍显示原来
///    的 emoji；`images`（v18）为托管图片路径的 JSON 数组，没有图片为 NULL，
///    编解码只经 `diary_comment_images.dart`。文字与图片至少有一样：只有图片
///    的留言 `content` 为空串；`delta`（v23）为文字的格式（粗体等与链接），
///    `content` 仍是权威的纯文字，格式与文字对不上时按没有格式读，编解码只经
///    `diary_comment_rich_text.dart`；`quote`（v27）为可选的正文引用片段与
///    锚点 JSON（`diary_comment_quote.dart`），独立于正文存储、不改写日记；
/// 4. `createdAt` 是写下的时间，编辑不改它（时间线按它排序、相对时间从它
///    算起）；`editedAt` 非空即“已编辑”；
/// 5. 预览页按日记读、卡片按日记计数、搜索按日记 EXISTS，都以 `diary_id`
///    开头，建 `(diary_id, created_at)` 索引。
@DataClassName('DiaryCommentRow')
@TableIndex(
  name: 'idx_diary_comments_diary',
  columns: <Symbol>{#diaryId, #createdAt},
)
class DiaryComments extends Table {
  IntColumn get id => integer().autoIncrement()();

  TextColumn get commentId => text().named('comment_id').unique()();

  TextColumn get diaryId => text().named('diary_id')();

  TextColumn get content => text()();

  TextColumn get mood => text().nullable()();

  DateTimeColumn get createdAt => dateTime().named('created_at')();

  DateTimeColumn get editedAt => dateTime().named('edited_at').nullable()();

  TextColumn get images => text().nullable()();

  TextColumn get delta => text().nullable()();

  TextColumn get quote => text().nullable()();
}

/// 一条留言最多的字数（输入框 `maxLength`，按字形簇计）。只在写留言的面板
/// 限制：数据库层只拒绝既没有文字也没有图片的留言，备份里更长的留言原样恢复。
const int kDiaryCommentMaxLength = 1000;

/// 留言行的图片、格式与引用读取（解码只经各自编解码模块）。
extension DiaryCommentRowImages on DiaryCommentRow {
  /// 附带的图片路径，按添加顺序；没有图片时为空列表。
  List<String> get imagePaths => decodeDiaryCommentImages(images);

  /// 是否写了文字（只有图片的留言为 false）。
  bool get hasText => content.trim().isNotEmpty;

  /// 文字按格式分好的段（经 [decodeDiaryCommentRuns]）；没有格式时整段一个
  /// 无格式的段，只有图片的留言为空列表。
  List<InlineTextRun> get textRuns => decodeDiaryCommentRuns(delta, content);

  /// 引用的正文片段与锚点（经 [decodeDiaryCommentQuote]）；非引用留言为 null。
  DiaryCommentQuote? get parsedQuote => decodeDiaryCommentQuote(quote);

  /// 是否为引用评论。
  bool get hasQuote => parsedQuote != null;
}
