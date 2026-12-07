import 'dart:convert';

import 'package:appflowy_editor/appflowy_editor.dart' as af;
import 'package:flutter/foundation.dart';

import '../../../core/database/app_database.dart';
import '../../../core/database/diary_blocks/diary_blocks_media.dart';
import '../../../core/database/diary_blocks/diary_blocks_schema.dart';
import '../../../core/database/mind_map/mind_map_blocks.dart';
import '../../../core/database/mind_map/mind_map_document.dart';
import '../../../utils/text_stats.dart';
import '../../todos/viewmodels/diary_todo_items.dart';
import 'diary_card_media_summary.dart';

/// 预览页的派生展示数据：metadata.context 里的心情、精力、地点与天气，看图页
/// 的图片来源，以及字数统计、媒体数量与正文里的待办列表项（惰性计算）。
///
/// 图片来源的顺序：显式封面在前，其后是正文中的全部图片（不去重，看图页
/// 打开时再去重）。预览页封面与正文图片共用这一组来源，点按任一张都能进入
/// 看图页左右切换；头图取第一张（显式封面，否则正文第一张图）。
///
/// 为什么记忆化：正文可能很长，整段 jsonDecode 只在封面、正文或 metadata
/// 变化时重做（见 [resolve]）。入口数据渲染首帧后，详情查询往往在路由滑入
/// 途中返回同一份正文，此时直接复用上一次的结果，避免转场半途多出一次长
/// 任务；加载遮罩等局部重建也不再重新解析。无副作用。
@immutable
class DiaryPreviewViewData {
  DiaryPreviewViewData._(
    this._content,
    this._contentText,
    this._cover,
    this._metadata,
    this._bodyImages,
    this._bodyScanned,
    this._statsDeferred,
    this._precomputedTodoItems,
    this._precomputedMedia,
    this._hasPrecomputedMindMap,
    this._precomputedMindMap, {
    required this.images,
    this.moodEmoji,
    this.energyLevel,
    this.location,
    this.weather,
    this.weatherIconCode,
  });

  /// 解析 [diary]；与 [previous] 的来源相同时直接返回 [previous]。
  ///
  /// 预览页与编辑页已持有内存中的活文档 [document]（或已提取的 [bodyImages] /
  /// [todoItems]）时，单遍遍历活文档即可同时得到图片、待办、媒体计数与导图页，
  /// 彻底免去打开长日记与预构建翻页邻页时 3–4 次重复的全篇 `jsonDecode`。
  ///
  /// [scanBody] 为 false 且尚未传入 [document]（例如离屏翻页邻页延迟解码或
  /// 超大正文后台 Isolate 解码中）时跳过正文 JSON 扫描，待正文就绪后再次调用
  /// 会自动补全真实结果；[deferStats] 为 true 时连带延迟计算 [textStats]。
  static DiaryPreviewViewData resolve(
    Diary diary, {
    DiaryPreviewViewData? previous,
    af.Document? document,
    List<String>? bodyImages,
    List<DiaryTodoItem>? todoItems,
    bool scanBody = true,
    bool deferStats = false,
  }) {
    if (previous != null &&
        previous._content == diary.content &&
        previous._contentText == diary.contentText &&
        previous._cover == diary.cover &&
        previous._metadata == diary.metadata &&
        (previous._bodyScanned || !scanBody) &&
        (!previous._statsDeferred || deferStats) &&
        (document == null || previous._bodyScanned)) {
      return previous;
    }
    final context = _decodeContext(diary.metadata);
    final energyRaw = context?['energyLevel'];
    final sameContent = previous != null && previous._content == diary.content;
    final reuseBody = sameContent && previous._bodyScanned;
    final extracted = reuseBody || document == null
        ? null
        : _extractFromDocument(document);
    final bodyScanned =
        bodyImages != null || reuseBody || extracted != null || scanBody;
    final resolvedBodyImages =
        bodyImages ??
        (reuseBody ? previous._bodyImages : null) ??
        extracted?.bodyImages ??
        (scanBody ? extractDiaryImageSources(diary.content) : const <String>[]);
    final resolvedTodos =
        todoItems ??
        (reuseBody ? previous._precomputedTodoItems : null) ??
        extracted?.todoItems ??
        (bodyScanned ? null : const <DiaryTodoItem>[]);
    final resolvedMedia = reuseBody
        ? previous._precomputedMedia
        : (extracted?.media ??
              (bodyScanned ? null : DiaryCardMediaSummary.empty));
    final hasPrecomputedMindMap = reuseBody
        ? previous._hasPrecomputedMindMap
        : (extracted != null || !bodyScanned);
    final resolvedMindMap = reuseBody
        ? previous._precomputedMindMap
        : extracted?.mindMapPage;
    final unmodifiableBodyImages = List<String>.unmodifiable(
      resolvedBodyImages,
    );
    return DiaryPreviewViewData._(
      diary.content,
      diary.contentText,
      diary.cover,
      diary.metadata,
      unmodifiableBodyImages,
      bodyScanned,
      deferStats,
      resolvedTodos == null
          ? null
          : List<DiaryTodoItem>.unmodifiable(resolvedTodos),
      resolvedMedia,
      hasPrecomputedMindMap,
      resolvedMindMap,
      images: List<String>.unmodifiable(<String>[
        if (diary.cover?.trim() case final cover? when cover.isNotEmpty) cover,
        ...unmodifiableBodyImages,
      ]),
      moodEmoji: _nonEmpty(context?['moodEmoji']),
      energyLevel: switch (energyRaw) {
        num value => value.toDouble(),
        String value => double.tryParse(value),
        _ => null,
      },
      location: _nonEmpty(context?['location']),
      weather: _nonEmpty(context?['weather']),
      weatherIconCode: _nonEmpty(context?['weatherIconCode']),
    );
  }

  final String _content;
  final String _contentText;
  final String? _cover;
  final String _metadata;
  final List<String> _bodyImages;
  final bool _bodyScanned;
  final bool _statsDeferred;
  final List<DiaryTodoItem>? _precomputedTodoItems;
  final DiaryCardMediaSummary? _precomputedMedia;
  final bool _hasPrecomputedMindMap;
  final MindMapDocument? _precomputedMindMap;

  /// 正文字数统计（口径见 [TextStats]）；只在显示字数或打开明细时计算。
  late final TextStats textStats = _statsDeferred
      ? TextStats.empty
      : TextStats.of(_contentText);

  /// 正文媒体数量（字数明细面板用）。
  late final DiaryCardMediaSummary media =
      _precomputedMedia ?? DiaryCardMediaSummary.scan(_content);

  /// 正文里的待办列表项（“更多 → 转为独立待办”的候选）：预览页每次构建都
  /// 要决定这一项出不出现，按正文记忆化，只在待办功能开启时才解析。
  late final List<DiaryTodoItem> todoItems =
      _precomputedTodoItems ?? diaryTodoItems(_content);

  /// 正文为整篇思维导图时的导图文档（普通日记为 null）；记忆化避免每次构建重扫原文。
  late final MindMapDocument? mindMapPage = _hasPrecomputedMindMap
      ? _precomputedMindMap
      : storedDiaryMindMapPage(_content);

  /// 看图页的图片来源（显式封面在前，其后是正文图片）。
  final List<String> images;

  final String? moodEmoji;

  /// 原始精力值（未归一化，由展示组件按需处理）。
  final double? energyLevel;
  final String? location;
  final String? weather;
  final String? weatherIconCode;

  /// 头图来源：显式封面，否则正文第一张图；都没有时为 null。
  String? get coverSource => images.firstOrNull;

  /// 换掉心情的副本（设置页预览的“预览心情”用）；心情相同时返回自身。
  DiaryPreviewViewData withMood(String moodEmoji) {
    if (moodEmoji == this.moodEmoji) {
      return this;
    }
    return DiaryPreviewViewData._(
      _content,
      _contentText,
      _cover,
      _metadata,
      _bodyImages,
      _bodyScanned,
      _statsDeferred,
      _precomputedTodoItems,
      _precomputedMedia,
      _hasPrecomputedMindMap,
      _precomputedMindMap,
      images: images,
      moodEmoji: moodEmoji,
      energyLevel: energyLevel,
      location: location,
      weather: weather,
      weatherIconCode: weatherIconCode,
    );
  }

  /// 单遍扫描已解码的 [af.Document]，一次性提取图片列表、待办列表、媒体计数与
  /// 整篇导图状态，避免在打开长日记时再执行多次 `jsonDecode`。
  static ({
    List<String> bodyImages,
    List<DiaryTodoItem> todoItems,
    DiaryCardMediaSummary media,
    MindMapDocument? mindMapPage,
  })
  _extractFromDocument(af.Document document) {
    final bodyImages = <String>[];
    final collageImages = <String>[];
    final todoItems = <DiaryTodoItem>[];
    var imageCount = 0;
    var audioCount = 0;
    var videoCount = 0;
    var attachmentCount = 0;

    void recordMedia(DiaryBlockMedia? media) {
      if (media == null) return;
      switch (media.kind) {
        case DiaryBlockMediaKind.image:
          final path = media.path;
          if (path != null) {
            bodyImages.add(path);
            imageCount++;
            if (collageImages.length < DiaryCardMediaSummary.maxImages &&
                !collageImages.contains(path)) {
              collageImages.add(path);
            }
          }
        case DiaryBlockMediaKind.audio:
          audioCount++;
        case DiaryBlockMediaKind.video:
          videoCount++;
        case DiaryBlockMediaKind.attachment:
          attachmentCount++;
      }
    }

    void visit(af.Node node) {
      final type = node.type;
      if (type == kDiaryBlockUnknownEmbed) {
        final value = node.attributes[kDiaryBlockValueKey];
        if (value is Map) {
          for (final entry in value.entries) {
            recordMedia(diaryBlockMediaOf(entry.key, entry.value));
          }
        }
      } else if (type == kDiaryBlockImage ||
          type == kDiaryBlockVideo ||
          type == kDiaryBlockAudio ||
          type == kDiaryBlockAttachment ||
          type == 'file') {
        recordMedia(diaryBlockMediaOf(type, node.attributes));
      } else if (type == kDiaryBlockTodoList) {
        final text = node.delta?.toPlainText().trim() ?? '';
        if (text.isNotEmpty) {
          todoItems.add(
            DiaryTodoItem(
              text: text,
              checked: node.attributes[kDiaryBlockCheckedKey] == true,
            ),
          );
        }
      }
      for (final child in node.children) {
        visit(child);
      }
    }

    final topChildren = document.root.children;
    for (final child in topChildren) {
      visit(child);
    }

    MindMapDocument? mindMapPage;
    if (topChildren.isNotEmpty) {
      final first = topChildren.first;
      if (first.type == kDiaryBlockMindMap &&
          isMindMapPageData(first.attributes)) {
        var onlyEmptyTrailing = true;
        for (var i = 1; i < topChildren.length; i++) {
          final rest = topChildren[i];
          if (rest.type != kDiaryBlockParagraph ||
              (rest.delta?.toPlainText().trim().isNotEmpty ?? false) ||
              rest.children.isNotEmpty) {
            onlyEmptyTrailing = false;
            break;
          }
        }
        if (onlyEmptyTrailing) {
          mindMapPage = mindMapOfBlockData(first.attributes);
        }
      }
    }

    final media = imageCount + audioCount + videoCount + attachmentCount == 0
        ? DiaryCardMediaSummary.empty
        : DiaryCardMediaSummary(
            images: List<String>.unmodifiable(collageImages),
            imageCount: imageCount,
            audioCount: audioCount,
            videoCount: videoCount,
            attachmentCount: attachmentCount,
          );

    return (
      bodyImages: bodyImages,
      todoItems: todoItems,
      media: media,
      mindMapPage: mindMapPage,
    );
  }

  static Map<String, dynamic>? _decodeContext(String metadata) {
    try {
      final decoded = jsonDecode(metadata);
      if (decoded is! Map<String, dynamic>) {
        return null;
      }
      final context = decoded['context'];
      return context is Map<String, dynamic> ? context : null;
    } catch (_) {
      return null;
    }
  }

  static String? _nonEmpty(Object? value) {
    final text = value?.toString().trim();
    return text == null || text.isEmpty ? null : text;
  }
}
