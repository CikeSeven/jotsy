import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../../../core/database/app_database.dart';
import '../../../core/database/audio_embed_codec.dart';
import '../../../core/database/diary_blocks/diary_blocks_codec.dart';
import '../../../core/database/diary_blocks/diary_blocks_media.dart';
import '../../../core/database/diary_blocks/diary_blocks_schema.dart';
import '../../../core/database/diary_blocks/diary_blocks_walk.dart';
import '../../../core/database/diary_blocks/diary_link_target.dart';
import '../../../core/database/file_embed_codec.dart';
import '../../../core/database/mind_map/mind_map_blocks.dart';
import '../../../core/database/mind_map/mind_map_document.dart';
import '../../../utils/text_stats.dart';
import 'diary_leading_line.dart';

/// 时间线单条日记中内联展示的一条待办勾选框。
@immutable
class TimelineChecklistItem {
  const TimelineChecklistItem({
    required this.path,
    required this.text,
    required this.checked,
  });

  /// 该块在 `document.children` 树中的下标路径，用于就地勾选回写。
  final List<int> path;
  final String text;
  final bool checked;
}

/// 时间线中展示的思维导图缩略结构（中心主题 + 最多 4 个一级分支 + 节点总数）。
@immutable
class TimelineMindMapSummary {
  const TimelineMindMapSummary({
    required this.rootText,
    required this.branches,
    required this.totalNodes,
    required this.isPage,
  });

  final String rootText;
  final List<String> branches;
  final int totalNodes;
  final bool isPage;
}

/// 时间线中展示的首张日记链接卡片摘要。
@immutable
class TimelineLinkCardItem {
  const TimelineLinkCardItem({required this.target, this.titleSnapshot});

  final DiaryLinkTarget target;
  final String? titleSnapshot;
}

/// 时间线单条日记的正文、媒体、待办、导图与链接卡片解析结果。
///
/// 输入：[Diary]；输出：保留段内换行的正文文本、字数与长文标记、全部图片、
/// 视频、录音、正文待办列表、思维导图摘要与日记链接卡片。按
/// `(diaryId, updatedAt)` 做固定容量 LRU 缓存，避免滚动帧里重复解析 JSON。
@immutable
class DiaryTimelinePostContent {
  const DiaryTimelinePostContent({
    required this.bodyText,
    required this.bodyWithoutLeadingLine,
    required this.leadingLine,
    required this.wordCount,
    required this.readingMinutes,
    required this.isLongArticle,
    required this.images,
    required this.videos,
    required this.audios,
    required this.checklistItems,
    this.mindMap,
    this.linkCard,
  });

  static const int longArticleThreshold = 1500;
  static const int _maxBodyChars = 6000;
  static const int _maxImages = 24;
  static const int _maxCacheEntries = 300;

  static final LinkedHashMap<String, _CachedTimelinePostContent> _cache =
      LinkedHashMap<String, _CachedTimelinePostContent>();

  final String bodyText;
  final String bodyWithoutLeadingLine;
  final String? leadingLine;
  final int wordCount;
  final int readingMinutes;
  final bool isLongArticle;
  final List<String> images;
  final List<String> videos;
  final List<DiaryAudioAttachment> audios;
  final List<TimelineChecklistItem> checklistItems;
  final TimelineMindMapSummary? mindMap;
  final TimelineLinkCardItem? linkCard;

  bool get hasMedia =>
      images.isNotEmpty ||
      videos.isNotEmpty ||
      audios.isNotEmpty ||
      mindMap != null ||
      linkCard != null;

  static DiaryTimelinePostContent of(Diary diary) {
    // 不能仅以 updatedAt 做缓存键：SQLite/Drift 以整秒存储时间戳，同一秒内
    // 连续勾选多条待办时 updatedAt 不变，会导致命中旧缓存、界面无反应。
    // 这里按 diaryId 索引并精确比对正文/纯文本/封面，确保同一秒内修改立即可见。
    final key = diary.diaryId;
    final cached = _cache.remove(key);
    if (cached != null && cached.matches(diary)) {
      _cache[key] = cached;
      return cached.parsed;
    }
    final parsed = _parse(diary);
    _cache[key] = _CachedTimelinePostContent(
      content: diary.content,
      contentText: diary.contentText,
      cover: diary.cover,
      parsed: parsed,
    );
    while (_cache.length > _maxCacheEntries) {
      _cache.remove(_cache.keys.first);
    }
    return parsed;
  }

  static void clearCache() => _cache.clear();

  static DiaryTimelinePostContent _parse(Diary diary) {
    final wordCount = DiaryWordCounts.of(
      diaryId: diary.diaryId,
      updatedAt: diary.updatedAt,
      text: diary.contentText,
    );
    final readingMinutes = math.max(1, (wordCount / 350).ceil());
    final isLongArticle = wordCount > longArticleThreshold;

    final images = <String>[];
    final imageSet = <String>{};
    void addImage(String? raw) {
      final path = raw?.trim();
      if (path == null || path.isEmpty) return;
      if (images.length >= _maxImages || !imageSet.add(path)) return;
      images.add(path);
    }

    addImage(diary.cover);

    final videos = <String>[];
    final audios = <DiaryAudioAttachment>[];
    final checklists = <TimelineChecklistItem>[];
    TimelineMindMapSummary? mindMap;
    TimelineLinkCardItem? linkCard;

    final rawContent = diary.content;
    final needsDocParse =
        rawContent.contains('"image"') ||
        rawContent.contains('"video"') ||
        rawContent.contains('"audio"') ||
        rawContent.contains('"todo_list"') ||
        rawContent.contains('"mind_map"') ||
        rawContent.contains('"link_card"') ||
        rawContent.contains('"unknown_embed"') ||
        rawContent.contains(r'\u');

    if (needsDocParse) {
      final document = decodeStoredDiaryBlocks(rawContent);
      final root = diaryBlocksRoot(document);
      if (root != null) {
        final pageMap = diaryMindMapPage(document);
        if (pageMap != null && !mindMapIsBlankSummary(pageMap)) {
          mindMap = _summarizeMindMap(pageMap, isPage: true);
        }

        void visit(List<Map<String, Object?>> nodes, List<int> prefix) {
          for (var i = 0; i < nodes.length; i += 1) {
            final node = nodes[i];
            final path = <int>[...prefix, i];
            final type = node[kDiaryBlockTypeKey];
            final data = diaryBlockData(node);
            switch (type) {
              case kDiaryBlockImage:
                final media = diaryBlockMediaOf(type, data);
                if (media?.path != null) addImage(media!.path);
              case kDiaryBlockVideo:
                final pathStr = DiaryFileAttachment.tryDecode(data)?.path;
                if (pathStr != null && !videos.contains(pathStr)) {
                  videos.add(pathStr);
                }
              case kDiaryBlockAudio:
                final audio = DiaryAudioAttachment.tryDecode(data);
                if (audio != null) audios.add(audio);
              case kDiaryBlockTodoList:
                final text = diaryBlockText(node).trim();
                if (text.isNotEmpty) {
                  checklists.add(
                    TimelineChecklistItem(
                      path: List<int>.unmodifiable(path),
                      text: text,
                      checked: data[kDiaryBlockCheckedKey] == true,
                    ),
                  );
                }
              case kDiaryBlockMindMap:
                if (mindMap == null) {
                  final map = mindMapOfBlockData(data);
                  if (!mindMapIsBlankSummary(map)) {
                    mindMap = _summarizeMindMap(
                      map,
                      isPage: isMindMapPageData(data),
                    );
                  }
                }
              case kDiaryBlockLinkCard:
                if (linkCard == null) {
                  final target = diaryLinkCardTarget(data);
                  if (target != null) {
                    linkCard = TimelineLinkCardItem(
                      target: target,
                      titleSnapshot: diaryLinkCardTitle(data),
                    );
                  }
                }
              case kDiaryBlockUnknownEmbed:
                for (final media in diaryNodeMedia(node)) {
                  if (media.kind == DiaryBlockMediaKind.image &&
                      media.path != null) {
                    addImage(media.path);
                  } else if (media.kind == DiaryBlockMediaKind.video &&
                      media.path != null &&
                      !videos.contains(media.path)) {
                    videos.add(media.path!);
                  }
                }
            }
            final children = diaryBlockChildren(node);
            if (children.isNotEmpty) {
              visit(children, path);
            }
          }
        }

        visit(diaryBlockChildren(root), const <int>[]);
      }
    }

    // 整篇导图日记的正文由缩略图承担，不再把节点纯文本镜像重复排在下方。
    final rawText = (mindMap?.isPage ?? false) ? '' : diary.contentText;
    final bodyText = _formatParagraphBody(rawText);
    final leading = DiaryLeadingLine.of(rawText, maxLength: 200);
    final bodyWithoutLeading = leading == null
        ? bodyText
        : _formatParagraphBody(leading.restOf(rawText));

    return DiaryTimelinePostContent(
      bodyText: bodyText,
      bodyWithoutLeadingLine: bodyWithoutLeading,
      leadingLine: leading?.line,
      wordCount: wordCount,
      readingMinutes: readingMinutes,
      isLongArticle: isLongArticle,
      images: List<String>.unmodifiable(images),
      videos: List<String>.unmodifiable(videos),
      audios: List<DiaryAudioAttachment>.unmodifiable(audios),
      checklistItems: List<TimelineChecklistItem>.unmodifiable(checklists),
      mindMap: mindMap,
      linkCard: linkCard,
    );
  }

  static String _formatParagraphBody(String raw) {
    if (raw.isEmpty) return '';
    final normalized = raw
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .trim();
    if (normalized.isEmpty) return '';
    final collapsed = normalized.replaceAll(RegExp(r'\n{3,}'), '\n\n');
    if (collapsed.length <= _maxBodyChars) {
      return collapsed;
    }
    return '${collapsed.substring(0, _maxBodyChars).trimRight()}…';
  }

  static bool mindMapIsBlankSummary(MindMapDocument map) =>
      map.root.text.trim().isEmpty && map.root.children.isEmpty;

  static TimelineMindMapSummary _summarizeMindMap(
    MindMapDocument map, {
    required bool isPage,
  }) {
    var total = 0;
    void countNodes(MindMapNode node) {
      total += 1;
      for (final child in node.children) {
        countNodes(child);
      }
    }

    countNodes(map.root);
    final branches = <String>[
      for (final child in map.root.children.take(4))
        child.text.replaceAll(RegExp(r'\s+'), ' ').trim(),
    ].where((s) => s.isNotEmpty).toList(growable: false);
    final rootText = map.root.text.replaceAll(RegExp(r'\s+'), ' ').trim();
    return TimelineMindMapSummary(
      rootText: rootText,
      branches: List<String>.unmodifiable(branches),
      totalNodes: total,
      isPage: isPage,
    );
  }
}

class _CachedTimelinePostContent {
  const _CachedTimelinePostContent({
    required this.content,
    required this.contentText,
    required this.cover,
    required this.parsed,
  });

  final String content;
  final String contentText;
  final String? cover;
  final DiaryTimelinePostContent parsed;

  bool matches(Diary diary) =>
      diary.content == content &&
      diary.contentText == contentText &&
      diary.cover == cover;
}

/// 按 `diaryId` 串行化时间线卡片的就地待办写回，避免快速连点多条待办时
/// 后一次写入读取到旧快照而覆盖前一次的勾选结果。
final Map<String, Future<void>> _checklistWriteQueues =
    <String, Future<void>>{};

/// 在时间线卡片中直接勾选/取消勾选正文里的 `todo_list` 块。
///
/// 走 `AppDatabase.updateDiaryContent`（只改正文与纯文本镜像，不动置顶、归档、
/// 标签、日记本或元数据），与预览页勾选待办保持同一持久化口径。同篇日记的
/// 多次连续点击会按顺序排队并在写前读取数据库最新正文，避免并发互相覆盖。
Future<bool> toggleTimelineChecklistItem({
  required AppDatabase database,
  required Diary diary,
  required List<int> path,
  required bool checked,
}) {
  if (path.isEmpty) return Future<bool>.value(false);
  final diaryId = diary.diaryId;
  final previous = _checklistWriteQueues[diaryId] ?? Future<void>.value();
  final completer = Completer<bool>();
  final next = previous
      .catchError((Object _) {})
      .then((_) async {
        final result = await _applyChecklistToggle(
          database: database,
          fallbackDiary: diary,
          path: path,
          checked: checked,
        );
        completer.complete(result);
      })
      .catchError((Object error, StackTrace stackTrace) {
        if (!completer.isCompleted) {
          completer.completeError(error, stackTrace);
        }
      });
  _checklistWriteQueues[diaryId] = next;
  next.whenComplete(() {
    if (identical(_checklistWriteQueues[diaryId], next)) {
      _checklistWriteQueues.remove(diaryId);
    }
  });
  return completer.future;
}

Future<bool> _applyChecklistToggle({
  required AppDatabase database,
  required Diary fallbackDiary,
  required List<int> path,
  required bool checked,
}) async {
  // 每次落库前读取最新正文，确保快速连点多条待办时逐次叠加生效而不丢改动。
  final latest = await database.getDiaryWithTagsByDiaryId(
    fallbackDiary.diaryId,
  );
  final rawContent = latest?.diary.content ?? fallbackDiary.content;
  final document = decodeStoredDiaryBlocks(rawContent);
  final root = diaryBlocksRoot(document);
  if (root == null) return false;

  Map<String, Object?>? current = root;
  for (final index in path) {
    final children = current?[kDiaryBlockChildrenKey];
    if (children is! List || index < 0 || index >= children.length) {
      return false;
    }
    final next = children[index];
    if (next is! Map) return false;
    current = next.cast<String, Object?>();
  }
  if (current == null || current[kDiaryBlockTypeKey] != kDiaryBlockTodoList) {
    return false;
  }
  final data = Map<String, Object?>.of(diaryBlockData(current));
  if ((data[kDiaryBlockCheckedKey] == true) == checked) {
    return false;
  }
  data[kDiaryBlockCheckedKey] = checked;
  current[kDiaryBlockDataKey] = data;

  final nextJson = encodeDiaryBlocks(document);
  final nextText = diaryBlocksPlainText(document);
  await database.updateDiaryContent(
    diaryId: fallbackDiary.diaryId,
    contentDocJson: nextJson,
    contentText: nextText,
  );
  return true;
}
