import 'dart:collection';
import 'dart:convert';
import 'dart:math' as math;

import '../../../core/database/app_database.dart';
import '../../../core/database/diary_blocks/diary_blocks_media.dart';
import '../../../core/database/mind_map/mind_map_blocks.dart';
import '../../../core/database/mind_map/mind_map_document.dart';
import '../../../utils/text_stats.dart';
import '../../../utils/text_truncate.dart';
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
    Diary source,
    this._retainedTextUnits, {
    required this.moodEmoji,
    required this.weather,
    required this.weatherIconCode,
    required this.location,
    required this.energyLevel,
    required this.previewText,
    required this.explicitCover,
  }) : _sourceRef = WeakReference<Diary>(source);

  /// 解析（或从缓存取回）指定日记的展示数据。
  factory DiaryCardViewData.of(Diary diary) {
    final key = '${diary.diaryId}_${diary.updatedAt.microsecondsSinceEpoch}';
    final cached = _cache.remove(key);
    if (cached != null) {
      // 刷新当前在屏 Diary 的弱引用，供尚未计算过的惰性字段按需取用；
      // 滚出屏幕后 Diary 随查询结果释放，缓存本身绝不强引用原始正文。
      cached._sourceRef = WeakReference<Diary>(diary);
      // 重新插入到末尾，维持“最近使用”顺序。
      _cache[key] = cached;
      return cached;
    }
    final data = DiaryCardViewData._parse(diary);
    // 条目数不能代表内存成本：600 篇长文或内嵌 data URI 可远超可用内存。
    // 以原始文本权重再设一层预算；单篇超预算仍正常展示，但不长期缓存，
    // 也不为它挤掉全部普通条目。缓存对象仅弱引用当前在屏 Diary，不强持有正文。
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
    return DiaryCardViewData._(
      diary,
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
      previewText: _buildPreviewText(diary.contentText),
      explicitCover: explicitCover,
    );
  }

  /// 单行摘要截断上限（日历迷你卡、时间线、卡片 1 行摘要等共用）；超长正文
  /// 截断后再交给 Text，避免每次排版都测量整篇纯文本。
  static const int previewTextMaxLength = 240;

  /// 多行卡片摘要（摘要最多行数 ≥ 2）的截断上限：调大到 8 行或在宽窗口里
  /// 展示时保留换行且不易过早截断。
  static const int multilinePreviewTextMaxLength = 600;

  /// 多行摘要最多保留的非空行数（大于最大可选行数 8，确保超出时仍触发省略号）。
  static const int _multilinePreviewMaxLines = 10;

  /// 扫描多行摘要时最多向后读取的 UTF-16 码元数，防止满篇空行拖慢滚动帧。
  static const int _multilinePreviewScanLimit = 4096;

  /// 缓存所对应原始文本权重预算（UTF-16 码元）；对象本身仅弱引用原 Diary。
  static const int cacheTextCodeUnitLimit = 4 * 1024 * 1024;
  static const int _maxEntries = 600;
  static final LinkedHashMap<String, DiaryCardViewData> _cache =
      LinkedHashMap<String, DiaryCardViewData>();
  static int _cachedTextUnits = 0;

  final int _retainedTextUnits;
  WeakReference<Diary>? _sourceRef;

  final String? moodEmoji;
  final String? weather;
  final String? weatherIconCode;
  final String? location;

  /// 原始精力值（未做 1~5 归一化，由展示组件按需处理）。
  final double? energyLevel;

  /// 单行化、去首尾空白并截断后的正文摘要；可能为空字符串。
  final String previewText;

  /// 日记里手动设置的封面（去首尾空白）；没设时为 null。
  final String? explicitCover;

  bool _leadingLineComputed = false;
  DiaryLeadingLine? _leadingLine;
  String? _previewTextAfterLeadingLine;
  String? _multilinePreviewText;
  String? _multilinePreviewTextAfterLeadingLine;
  int? _wordCount;
  DiaryCardMediaSummary? _media;
  bool _previewCoverComputed = false;
  String? _previewCover;
  bool _mindMapComputed = false;
  MindMapDocument? _mindMap;
  List<String>? _collageImages;

  /// 正文第一行（单行化，最长 [previewTextMaxLength]）；没写标题的日记用它
  /// 当标题行。正文没有文字时为 null。按需惰性计算。
  DiaryLeadingLine? get leadingLine {
    if (!_leadingLineComputed) {
      _leadingLineComputed = true;
      final text = _sourceRef?.target?.contentText;
      if (text != null) {
        _leadingLine = DiaryLeadingLine.of(
          text,
          maxLength: previewTextMaxLength,
        );
      }
    }
    return _leadingLine;
  }

  /// 第一行顶替标题时的摘要：从第二行起，不重复已当作标题的那一行；第一行
  /// 之后没有文字时为空字符串。按需惰性计算。
  String get previewTextAfterLeadingLine {
    final existing = _previewTextAfterLeadingLine;
    if (existing != null) return existing;
    final text = _sourceRef?.target?.contentText;
    if (text == null) return _previewTextAfterLeadingLine = '';
    final line = leadingLine;
    return _previewTextAfterLeadingLine = _buildPreviewText(
      text,
      start: line?.restStart ?? text.length,
    );
  }

  /// 保留正文换行的多行摘要（日记卡片摘要最多行数 ≥ 2 时使用）：跳过空行
  /// 与仅含空白的行，避免图片嵌入占行或空行挤占可见行数。按需惰性计算。
  String get multilinePreviewText {
    final existing = _multilinePreviewText;
    if (existing != null) return existing;
    final text = _sourceRef?.target?.contentText;
    if (text == null) return _multilinePreviewText = previewText;
    return _multilinePreviewText = _buildMultilinePreviewText(text);
  }

  /// 第一行顶替标题时的多行摘要：从第二行起并保留后续正文换行。按需惰性计算。
  String get multilinePreviewTextAfterLeadingLine {
    final existing = _multilinePreviewTextAfterLeadingLine;
    if (existing != null) return existing;
    final text = _sourceRef?.target?.contentText;
    if (text == null) return _multilinePreviewTextAfterLeadingLine = '';
    final line = leadingLine;
    return _multilinePreviewTextAfterLeadingLine = _buildMultilinePreviewText(
      text,
      start: line?.restStart ?? text.length,
    );
  }

  /// 正文字数（口径见 [TextStats]）。仅在卡片展示字数时按需计算并缓存。
  int get wordCount {
    final existing = _wordCount;
    if (existing != null) return existing;
    final diary = _sourceRef?.target;
    if (diary == null) return _wordCount = 0;
    return _wordCount = DiaryWordCounts.of(
      diaryId: diary.diaryId,
      updatedAt: diary.updatedAt,
      text: diary.contentText,
    );
  }

  /// 正文媒体概况（图片、录音、视频、附件）。仅在卡片需要媒体角标或拼贴时按需解析。
  DiaryCardMediaSummary get media {
    final existing = _media;
    if (existing != null) return existing;
    final content = _sourceRef?.target?.content;
    if (content == null) return _media = DiaryCardMediaSummary.empty;
    return _media = DiaryCardMediaSummary.scan(content);
  }

  /// 预览封面：显式封面字段优先，否则按需取正文中第一张图片。
  String? get previewCover {
    if (!_previewCoverComputed) {
      _previewCoverComputed = true;
      if (explicitCover != null) {
        _previewCover = explicitCover;
      } else {
        final existingMedia = _media;
        if (existingMedia != null) {
          _previewCover = existingMedia.images.firstOrNull;
        } else {
          final content = _sourceRef?.target?.content;
          _previewCover = content == null ? null : firstImageInContent(content);
        }
      }
    }
    return _previewCover;
  }

  /// 日记卡片用的封面：[firstImage] 对应卡片样式的“用正文第一张图当封面”
  /// （`DiaryCardContentStyle.firstImageCover`）。关闭时只认显式封面（不解析正文）；
  /// 开启时同 [previewCover]。
  String? cardCover({required bool firstImage}) =>
      firstImage ? previewCover : explicitCover;

  /// 导图日记的导图（正文就是一张导图时），卡片画它的缩略图；不是导图日记
  /// 时为 null。按需惰性解析。
  MindMapDocument? get mindMap {
    if (!_mindMapComputed) {
      _mindMapComputed = true;
      final content = _sourceRef?.target?.content;
      if (content != null) {
        _mindMap = storedDiaryMindMapPage(content);
      }
    }
    return _mindMap;
  }

  /// 多图拼贴使用的图片：预览封面在前，再接正文中其余的图片，最多三张。按需计算。
  List<String> get collageImages =>
      _collageImages ??= _resolveCollageImages(previewCover, media);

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

  /// 从 [start] 起安全截取不超过 [previewTextMaxLength] 个码元并单行化（不拆开代理对与复合 Emoji）。
  static String _buildPreviewText(String contentText, {int start = 0}) {
    final end = safeCodeUnitEnd(
      contentText,
      math.min(contentText.length, start + previewTextMaxLength),
      minEnd: start,
    );
    return contentText.substring(start, end).replaceAll('\n', ' ').trim();
  }

  /// 从 [start] 起按行收集非空文本并保留换行，限制总行数与码元数（安全截断，
  /// 不拆开代理对与复合 Emoji）。
  static String _buildMultilinePreviewText(
    String contentText, {
    int start = 0,
  }) {
    if (start >= contentText.length) {
      return '';
    }
    final scanEnd = safeCodeUnitEnd(
      contentText,
      math.min(contentText.length, start + _multilinePreviewScanLimit),
      minEnd: start,
    );
    final buffer = StringBuffer();
    var lineCount = 0;
    var cursor = start;
    while (cursor < scanEnd &&
        lineCount < _multilinePreviewMaxLines &&
        buffer.length < multilinePreviewTextMaxLength) {
      var lineEnd = contentText.indexOf('\n', cursor);
      if (lineEnd < 0 || lineEnd > scanEnd) {
        lineEnd = scanEnd;
      }
      final trimmed = contentText.substring(cursor, lineEnd).trim();
      cursor = lineEnd + 1;
      if (trimmed.isEmpty) {
        continue;
      }
      final remaining =
          multilinePreviewTextMaxLength -
          buffer.length -
          (lineCount > 0 ? 1 : 0);
      if (remaining <= 0) {
        break;
      }
      final piece = trimmed.length <= remaining
          ? trimmed
          : trimmed
                .substring(0, safeCodeUnitEnd(trimmed, remaining))
                .trimRight();
      if (piece.isEmpty) {
        break;
      }
      if (lineCount > 0) {
        buffer.write('\n');
      }
      buffer.write(piece);
      lineCount += 1;
    }
    return buffer.toString();
  }
}
