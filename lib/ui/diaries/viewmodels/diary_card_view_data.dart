import 'dart:collection';
import 'dart:convert';
import 'dart:math' as math;

import '../../../core/database/app_database.dart';
import '../../../core/database/diary_blocks/diary_blocks_media.dart';
import '../../../core/database/mind_map/mind_map_blocks.dart';
import '../../../core/database/mind_map/mind_map_document.dart';
import '../../../utils/text_stats.dart';
import 'diary_card_media_summary.dart';
import 'diary_leading_line.dart';

/// 日记卡片 / 日历时间线条目共用的派生展示数据。
///
/// 输入：[Diary] 实体；输出：metadata.context 中的心情、天气、地点、精力，
/// 单行化并截断的摘要文本、正文字数（惰性计算），没写标题时代替标题的正文第一行
/// 与去掉这一行的摘要（惰性计算），预览封面（显式封面优先，否则取正文第一张图；
/// 卡片可按样式只认显式封面，见 [cardCover]），
/// 以及按需惰性扫描的媒体概况（拼贴图片与媒体角标）。
///
/// 为什么缓存：列表滚动、日历选日/翻月、筛选过渡都会高频重建卡片，若每次
/// build 都 `jsonDecode` metadata、并在无封面时解析整段正文，开销会
/// 落在滚动与翻页动画的帧里。日记内容只会随 updatedAt 变化，因此以
/// `(diaryId, updatedAt)` 为键做固定容量 LRU 缓存；无副作用。
class DiaryCardViewData {
  DiaryCardViewData._(
    this._retainedTextUnits, {
    required this.moodEmoji,
    required this.weather,
    required this.weatherIconCode,
    required this.location,
    required this.energyLevel,
    required this.previewText,
    required this.leadingLine,
    required this.previewTextAfterLeadingLine,
    required this.wordCount,
    required this.explicitCover,
    required this.previewCover,
    required this.media,
    required this.mindMap,
    required this.collageImages,
  });

  /// 解析（或从缓存取回）指定日记的展示数据。
  factory DiaryCardViewData.of(Diary diary) {
    final key = '${diary.diaryId}_${diary.updatedAt.microsecondsSinceEpoch}';
    final cached = _cache.remove(key);
    if (cached != null) {
      // 重新插入到末尾，维持“最近使用”顺序。
      _cache[key] = cached;
      return cached;
    }
    final data = DiaryCardViewData._parse(diary);
    // 条目数不能代表内存成本：600 篇长文或内嵌 data URI 可远超可用内存。
    // 以原始文本权重再设一层预算；单篇超预算仍正常展示，但不长期缓存，
    // 也不为它挤掉全部普通条目。缓存对象本身不保留原始正文字符串。
    if (data._retainedTextUnits > cacheTextCodeUnitLimit) {
      return data;
    }
    _cache[key] = data;
    _cachedTextUnits += data._retainedTextUnits;
    while (_cache.length > _maxEntries ||
        _cachedTextUnits > cacheTextCodeUnitLimit) {
      final removed = _cache.remove(_cache.keys.first)!;
      _cachedTextUnits -= removed._retainedTextUnits;
    }
    return data;
  }

  factory DiaryCardViewData._parse(Diary diary) {
    final context = _decodeContext(diary.metadata);
    final rawCover = diary.cover?.trim();
    final explicitCover = rawCover == null || rawCover.isEmpty
        ? null
        : rawCover;
    final leadingLine = DiaryLeadingLine.of(
      diary.contentText,
      maxLength: previewTextMaxLength,
    );
    final previewText = _buildPreviewText(diary.contentText);
    final previewTextAfterLeadingLine = _buildPreviewText(
      diary.contentText,
      start: leadingLine?.restStart ?? diary.contentText.length,
    );
    final wordCount = DiaryWordCounts.of(
      diaryId: diary.diaryId,
      updatedAt: diary.updatedAt,
      text: diary.contentText,
    );
    final media = DiaryCardMediaSummary.scan(diary.content);
    final previewCover = explicitCover ?? media.images.firstOrNull;
    final mindMap = storedDiaryMindMapPage(diary.content);
    final collageImages = _resolveCollageImages(previewCover, media);
    return DiaryCardViewData._(
      diary.content.length +
          diary.contentText.length +
          diary.metadata.length +
          (diary.cover?.length ?? 0),
      moodEmoji: _nonEmptyString(context['moodEmoji']),
      weather: _nonEmptyString(context['weather']),
      weatherIconCode: _nonEmptyString(context['weatherIconCode']),
      location: _nonEmptyString(context['location']),
      energyLevel: switch (context['energyLevel']) {
        num value => value.toDouble(),
        String value => double.tryParse(value),
        _ => null,
      },
      previewText: previewText,
      leadingLine: leadingLine,
      previewTextAfterLeadingLine: previewTextAfterLeadingLine,
      wordCount: wordCount,
      explicitCover: explicitCover,
      previewCover: previewCover,
      media: media,
      mindMap: mindMap,
      collageImages: collageImages,
    );
  }

  /// 卡片最多展示 2~4 行摘要；超长正文截断后再交给 Text，避免每次排版都
  /// 测量整篇纯文本。
  static const int previewTextMaxLength = 240;

  /// 缓存所对应原始文本权重预算（UTF-16 码元）；对象本身已剥离原始正文。
  static const int cacheTextCodeUnitLimit = 4 * 1024 * 1024;
  static const int _maxEntries = 600;
  static final LinkedHashMap<String, DiaryCardViewData> _cache =
      LinkedHashMap<String, DiaryCardViewData>();
  static int _cachedTextUnits = 0;

  final int _retainedTextUnits;

  final String? moodEmoji;
  final String? weather;
  final String? weatherIconCode;
  final String? location;

  /// 原始精力值（未做 1~5 归一化，由展示组件按需处理）。
  final double? energyLevel;

  /// 单行化、去首尾空白并截断后的正文摘要；可能为空字符串。
  final String previewText;

  /// 正文第一行（单行化，最长 [previewTextMaxLength]）；没写标题的日记用它
  /// 当标题行。正文没有文字时为 null。
  final DiaryLeadingLine? leadingLine;

  /// 第一行顶替标题时的摘要：从第二行起，不重复已当作标题的那一行；第一行
  /// 之后没有文字时为空字符串。
  final String previewTextAfterLeadingLine;

  /// 正文字数（口径见 [TextStats]）。
  final int wordCount;

  /// 日记里手动设置的封面（去首尾空白）；没设时为 null。
  final String? explicitCover;

  /// 预览封面：显式封面字段优先，否则取正文中第一张图片。
  final String? previewCover;

  /// 日记卡片用的封面：[firstImage] 对应卡片样式的“用正文第一张图当封面”
  /// （`DiaryCardContentStyle.firstImageCover`）。关闭时只认显式封面；开启时
  /// 同 [previewCover]。多图拼贴以封面打头（[collageImages]），关闭时没有
  /// 显式封面的日记因此也不拼贴正文图片。
  String? cardCover({required bool firstImage}) =>
      firstImage ? previewCover : explicitCover;

  /// 正文媒体概况（图片、录音、视频、附件）。
  final DiaryCardMediaSummary media;

  /// 导图日记的导图（正文就是一张导图时），卡片画它的缩略图；不是导图日记
  /// 时为 null。
  final MindMapDocument? mindMap;

  /// 多图拼贴使用的图片：预览封面在前，再接正文中其余的图片，最多三张。
  final List<String> collageImages;

  static List<String> _resolveCollageImages(
    String? cover,
    DiaryCardMediaSummary media,
  ) {
    if (cover == null) {
      return const <String>[];
    }
    final images = <String>[cover];
    for (final image in media.images) {
      if (images.length >= 3) {
        break;
      }
      if (!images.contains(image)) {
        images.add(image);
      }
    }
    return List<String>.unmodifiable(images);
  }

  /// 任一代正文中的第一张图片；无图或正文损坏时为
  /// null。日历照片样式复用这一取图规则，与列表封面口径一致。
  static String? firstImageInContent(String contentJson) =>
      extractDiaryImageSources(contentJson).firstOrNull;

  /// 清空派生数据缓存（数据位置迁移后调用）。
  static void clearCache() {
    _cache.clear();
    _cachedTextUnits = 0;
  }

  /// 测试用：清空缓存，避免用例之间相互影响。
  static void debugClearCache() => clearCache();

  static Map<String, Object?> _decodeContext(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        final context = decoded['context'];
        if (context is Map<String, dynamic>) {
          return context;
        }
      }
    } catch (_) {
      // metadata 损坏时按“无上下文信息”展示，不影响卡片其余内容。
    }
    return const <String, Object?>{};
  }

  static String? _nonEmptyString(Object? raw) {
    final value = raw?.toString().trim();
    return value == null || value.isEmpty ? null : value;
  }

  /// 从 [start] 起截取 [previewTextMaxLength] 个码元并单行化。
  static String _buildPreviewText(String contentText, {int start = 0}) {
    final end = math.min(contentText.length, start + previewTextMaxLength);
    return contentText.substring(start, end).replaceAll('\n', ' ').trim();
  }
}
