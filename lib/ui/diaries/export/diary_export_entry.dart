import 'package:flutter/foundation.dart';

import '../../../core/database/app_database.dart';
import '../../../core/database/diary_blocks/diary_blocks_codec.dart';
import '../../../core/database/mind_map/mind_map_blocks.dart';
import '../../../core/database/rich_text/inline_rich_text.dart';
import '../../../utils/text_stats.dart';
import '../models/diary_context_info.dart';
import 'diary_export_blocks.dart';
import 'diary_export_book.dart';

/// 一篇待导出日记的全部素材，从详情解析一次，各写出器只读不改。
///
/// 正文直接解析为 [blocks] 并保留嵌套深度，所有格式（含 PDF）都只读它，
/// 不创建任何编辑器或旧控制器。
@immutable
class DiaryExportEntry {
  const DiaryExportEntry({
    required this.diaryId,
    required this.title,
    this.titleInlines = const <ExportInline>[],
    required this.createdAt,
    required this.updatedAt,
    required this.blocks,
    required this.wordCount,
    this.tagNames = const <String>[],
    this.cover,
    this.context = const DiaryContextInfo(),
    this.comments = const <DiaryCommentRow>[],
    this.dated = true,
  });

  /// [comments] 为这篇日记要写出的留言（旧 → 新）；不导出留言时不给。
  factory DiaryExportEntry.fromDetail(
    DiaryWithTags detail, {
    List<DiaryCommentRow> comments = const <DiaryCommentRow>[],
  }) {
    final diary = detail.diary;
    return DiaryExportEntry.parse(
      diaryId: diary.diaryId,
      title: diary.title,
      createdAt: diary.createdAt,
      updatedAt: diary.updatedAt,
      wordCount: DiaryWordCounts.of(
        diaryId: diary.diaryId,
        updatedAt: diary.updatedAt,
        text: diary.contentText,
      ),
      tagNames: detail.tags.map((Tag tag) => tag.name).toList(),
      cover: diary.cover,
      metadata: diary.metadata,
      blockDocument: decodeStoredDiaryBlocks(diary.content),
      comments: comments,
    );
  }

  /// 正文给块文档 [blockDocument]；没有时读历史 Delta 的 op 列表
  /// [deltaOps]（旧调用与以平铺正文写的测试）。
  factory DiaryExportEntry.parse({
    required String diaryId,
    required String title,
    required DateTime createdAt,
    required DateTime updatedAt,
    List<dynamic> deltaOps = const <dynamic>[],
    int? wordCount,
    List<String> tagNames = const <String>[],
    String? cover,
    String metadata = '{}',
    Map<String, Object?>? blockDocument,
    List<DiaryCommentRow> comments = const <DiaryCommentRow>[],
  }) {
    final blocks = blockDocument == null
        ? ExportBlockParser.parse(deltaOps)
        : ExportBlockParser.parseDocument(blockDocument);
    final trimmedTitle = title.trim();
    final pageMap = blockDocument == null
        ? null
        : diaryMindMapPage(blockDocument);
    final titleInlines =
        pageMap != null &&
            pageMap.root.text.replaceAll(RegExp(r'\s*\n\s*'), ' ').trim() ==
                trimmedTitle
        ? ExportBlockParser.parseMindMapTitleInlines(
            pageMap,
            fallbackTitle: trimmedTitle,
          )
        : const <ExportInline>[];
    final normalizedCover = cover?.trim();
    return DiaryExportEntry(
      diaryId: diaryId,
      title: trimmedTitle,
      titleInlines: titleInlines,
      createdAt: createdAt,
      updatedAt: updatedAt,
      blocks: blocks,
      wordCount:
          wordCount ??
          TextStats.countWords(
            blocks.map((ExportBlock block) => block.plainText).join('\n'),
          ),
      tagNames: List<String>.unmodifiable(
        tagNames
            .map((String name) => name.trim())
            .where((String name) => name.isNotEmpty),
      ),
      cover: normalizedCover == null || normalizedCover.isEmpty
          ? null
          : normalizedCover,
      context: DiaryContextInfo.parse(metadata),
      comments: List<DiaryCommentRow>.unmodifiable(comments),
    );
  }

  final String diaryId;

  /// 去掉首尾空白的标题，可能为空（写出器回落“无标题”）。
  final String title;

  /// 可选的富文本标题片段（如导图中心主题的外部链接与局部样式）；为空时各
  /// 写出器按纯文本 [title] 写出，普通日记产物逐字节不变。
  final List<ExportInline> titleInlines;
  final DateTime createdAt;
  final DateTime updatedAt;
  final List<ExportBlock> blocks;

  /// 正文字数（经 [TextStats]，与卡片、日历、探索页与预览页同一口径）。
  final int wordCount;
  final List<String> tagNames;
  final String? cover;
  final DiaryContextInfo context;

  /// 写在正文之后的留言，按写下时间旧 → 新。为空时各写出器不写留言区，
  /// 产物与没有留言功能时逐字节相同（功能关闭、开关关闭或这篇没有留言）。
  final List<DiaryCommentRow> comments;

  /// 标题下是否写日期时间。日记总是写；不属于某一天的文档（导图大纲，见
  /// `mind_map_outline_export.dart`）为 false，PDF、Word、网页（含 EPUB 正文）
  /// 与纯文本省掉这一行。Markdown 的 front matter 与表格把日期当数据照写。
  final bool dated;

  /// 封面、正文图片与要写出的留言图片，按出现顺序去重；封面在最前。
  /// 网页与 Markdown 据此收集要内嵌 / 打包的图片。
  List<String> get imageSources {
    final sources = <String>[?cover];
    for (final block in blocks) {
      if (block.kind == ExportBlockKind.image &&
          !sources.contains(block.source)) {
        sources.add(block.source!);
      }
    }
    for (final comment in comments) {
      for (final source in comment.imagePaths) {
        if (!sources.contains(source)) sources.add(source);
      }
    }
    return sources;
  }

  /// 录音、视频与附件的来源。
  Iterable<String> get attachmentSources => blocks
      .where((ExportBlock block) => block.kind == ExportBlockKind.media)
      .map((ExportBlock block) => block.source!);
}

/// 写出器需要的界面文案与日期格式，由调用方按当前语言构造。
///
/// 写出器是纯函数，不依赖 BuildContext；把文案集中成一个对象传入，测试
/// 可以直接构造固定文案验证版式。
@immutable
class DiaryExportLabels {
  const DiaryExportLabels({
    required this.untitled,
    required this.mood,
    required this.energy,
    required this.weather,
    required this.location,
    required this.tags,
    required this.date,
    required this.time,
    required this.title,
    required this.content,
    required this.wordCount,
    required this.updated,
    required this.image,
    required this.audio,
    required this.video,
    required this.attachment,
    required this.formatDateTime,
    required this.formatDate,
    required this.exportedBy,
    required this.commentsHeading,
    required this.commentEdited,
    required this.commentAge,
    required this.commentTime,
    this.book,
  });

  final String untitled;
  final String mood;
  final String energy;
  final String weather;
  final String location;
  final String tags;
  final String date;
  final String time;
  final String title;
  final String content;
  final String wordCount;
  final String updated;
  final String image;
  final String audio;
  final String video;
  final String attachment;

  /// 日记抬头用的完整日期时间（含星期），如“2026年4月3日 星期五 09:00”。
  final String Function(DateTime value) formatDateTime;

  /// 只含日期的短格式，用于合集标题的起止日期。
  final String Function(DateTime value) formatDate;

  /// HTML 页脚与 Word 文档属性中的“由 Jotsy 导出”。
  final String exportedBy;

  /// 留言区的标题（“留言”），也是表格里留言一列的列名。
  final String commentsHeading;

  /// 留言改过时说明行末尾的“已编辑”。
  final String commentEdited;

  /// 留言距日记写下过了多久（“写下后 3 天”“当天写下”），与预览页留言区
  /// 同一说法。
  final String Function(DateTime diaryCreatedAt, DateTime commentCreatedAt)
  commentAge;

  /// 留言写下的时间，带完整日期（导出文件以后在别处打开，不按当天省略）。
  final String Function(DateTime value) commentTime;

  /// 导出成书的文案（目录、未分章、扉页统计与导出日期）；只导出日记、不成书
  /// 的调用方可以不给，成书时由导出控制器检查。
  final DiaryExportBookLabels? book;

  String titleOf(DiaryExportEntry entry) =>
      entry.title.isEmpty ? untitled : entry.title;

  /// 嵌入块的一行文字说明（纯文本、PDF、Word 中不能内嵌媒体时使用）。
  String mediaLine(ExportBlock block) {
    final name = block.mediaName?.trim();
    return switch (block.mediaKind) {
      ExportMediaKind.audio =>
        '[$audio${_join(name, _duration(block.mediaDuration))}]',
      ExportMediaKind.video => '[$video${_join(name, null)}]',
      ExportMediaKind.file => '[$attachment${_join(name, null)}]',
      null => '[$image]',
    };
  }

  static String _join(String? name, String? extra) {
    final parts = <String>[if (name != null && name.isNotEmpty) name, ?extra];
    return parts.isEmpty ? '' : ' ${parts.join(' · ')}';
  }

  static String? _duration(Duration? value) {
    if (value == null || value <= Duration.zero) {
      return null;
    }
    final minutes = value.inMinutes;
    final seconds = value.inSeconds % 60;
    return '$minutes:${seconds.toString().padLeft(2, '0')}';
  }

  /// 一篇日记的信息行：“天气 · 地点 · 心情 · 精力 n/5”，没有时为空。
  String metaLine(DiaryExportEntry entry) {
    final context = entry.context;
    return <String>[
      ?context.weather,
      ?context.location,
      ?context.moodEmoji,
      if (context.energyLevel != null) '$energy ${context.energyLevel}/5',
    ].join(' · ');
  }

  /// 一条留言的说明行：“😀 写下后 3 天 · 4月5日 21:30”，改过的末尾加
  /// “· 已编辑”。各写出器共用，说法一致。
  ///
  /// 心情 emoji 放在说明行开头、空一格（没有心情时不留空格）：预览页里
  /// 心情是与说明行对齐的时间线节点，属于这条留言的“状态”，不混进留言
  /// 文字（#309：EPUB 里心情曾排在正文第一行开头）。
  String commentMetaLine(DiaryExportEntry entry, DiaryCommentRow comment) {
    final line = <String>[
      commentAge(entry.createdAt, comment.createdAt),
      commentTime(comment.createdAt),
      if (comment.editedAt != null) commentEdited,
    ].join(' · ');
    final mood = comment.mood;
    return mood == null || mood.isEmpty ? line : '$mood $line';
  }

  /// 一条留言的文字（心情在说明行里，见 [commentMetaLine]）。
  ///
  /// 留言带图片时，没有以图片写出的那几张在文字后另起一行写成
  /// “[图片]” / “[图片 ×N]”（[commentImagesNote]），只有图片的留言就只有这
  /// 一行：[unrenderedImages] 为这几张的张数，缺省为全部（纯文本、表格这类
  /// 写不了图片的格式）；能写图片的格式传入没写成的张数（关闭了媒体、文件
  /// 缺失或格式不支持）。只有心情、没有文字也没有占位时为空串，各写出器
  /// 此时只写说明行。
  String commentText(DiaryCommentRow comment, {int? unrenderedImages}) {
    final text = comment.hasText ? comment.content : '';
    final missing = unrenderedImages ?? comment.imagePaths.length;
    return <String>[
      if (text.isNotEmpty) text,
      if (missing > 0) commentImagesNote(missing),
    ].join('\n');
  }

  /// 留言有没有要写出的格式（粗体等或链接）：没有时各写出器照旧写
  /// [commentText] 的纯文字，产物与加格式之前逐字节相同。
  bool commentHasFormats(DiaryCommentRow comment) =>
      comment.textRuns.any((InlineTextRun run) => !run.marks.isEmpty);

  /// 带格式的写出器（网页 / EPUB、Markdown、Word、PDF）用的留言文字：按行
  /// 切好的行内片段，口径同 [commentText]（不含心情；图片占位另起一行）。
  /// 粗体、斜体、下划线、删除线与网址链接随文字带上，日记 / 日记本链接只留
  /// 文字（[ExportInline.fromAttributes]，与正文一致）。
  List<List<ExportInline>> commentLines(
    DiaryCommentRow comment, {
    int? unrenderedImages,
  }) {
    final inlines = <ExportInline>[
      if (comment.hasText)
        for (final run in comment.textRuns)
          for (final (index, part)
              in run.text.split('\n').indexed) ...<ExportInline>[
            if (index > 0) ExportInline.lineBreak,
            if (part.isNotEmpty)
              ExportInline.fromAttributes(part, <String, dynamic>{
                'bold': run.marks.bold == true,
                'italic': run.marks.italic == true,
                'underline': run.marks.underline == true,
                'strike': run.marks.strike == true,
                'href': ?run.marks.href,
              }),
          ],
    ];
    final missing = unrenderedImages ?? comment.imagePaths.length;
    if (missing > 0) {
      if (inlines.isNotEmpty) inlines.add(ExportInline.lineBreak);
      inlines.add(ExportInline(commentImagesNote(missing)));
    }
    if (inlines.isEmpty) return const <List<ExportInline>>[];
    return ExportBlock.splitLines(inlines);
  }

  /// 留言里没有以图片写出的 [count] 张图片的占位：“[图片]”或“[图片 ×N]”。
  String commentImagesNote(int count) =>
      count == 1 ? '[$image]' : '[$image ×$count]';

  /// 一篇的全部留言写成纯文本：每条为说明行（含心情）+ 可选引用原文（每行以
  /// `> ` 开头）+ 文字（带图片时再加一行占位；没有文字时只有说明行），条与条
  /// 之间空一行。纯文本导出的留言区与表格的留言一格共用；没有留言时为空串；
  /// 没有引用的留言产物与改版前逐字节相同。
  String commentsPlainText(DiaryExportEntry entry) {
    return entry.comments
        .map((DiaryCommentRow comment) {
          final meta = commentMetaLine(entry, comment);
          final quote = comment.parsedQuote;
          final quoteBlock = quote == null
              ? ''
              : quote.text
                    .split('\n')
                    .map((String line) => '> ${line.trimRight()}')
                    .join('\n');
          final text = commentText(comment);
          return <String>[
            meta,
            if (quoteBlock.isNotEmpty) quoteBlock,
            if (text.isNotEmpty) text,
          ].join('\n');
        })
        .join('\n\n');
  }
}
