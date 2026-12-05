import 'diary_card_style.dart';
import 'diary_card_style_presets.dart';

/// 时间线布局专属内置预设（与列表 / 瀑布流预设完全独立、互不影响）。
///
/// 共用 [DiaryCardPresetId] 作为标识与名称/图标来源，但套用与匹配只作用于
/// [DiaryTimelineStyle]。
abstract final class DiaryTimelinePresets {
  static const Map<DiaryCardPresetId, DiaryTimelineStyle> styles =
      <DiaryCardPresetId, DiaryTimelineStyle>{
        DiaryCardPresetId.classic: DiaryTimelineStyle.defaults,
        DiaryCardPresetId.compact: _compact,
        DiaryCardPresetId.magazine: _magazine,
        DiaryCardPresetId.minimal: _minimal,
        DiaryCardPresetId.gallery: _gallery,
        DiaryCardPresetId.sticky: _sticky,
        DiaryCardPresetId.journal: _journal,
        DiaryCardPresetId.mood: _mood,
        DiaryCardPresetId.glass: _glass,
      };

  static DiaryTimelineStyle styleOf(DiaryCardPresetId id) => styles[id]!;

  /// 与 [style] 完全相同的第一个预设；不是任何预设时为 null。
  static DiaryCardPresetId? match(DiaryTimelineStyle style) {
    for (final entry in styles.entries) {
      if (entry.value == style) {
        return entry.key;
      }
    }
    return null;
  }

  static const DiaryTimelineStyle _compact = DiaryTimelineStyle(
    density: TimelineDensity.compact,
    nodeSize: TimelineNodeSize.s,
    node: TimelineNodeStyle.dot,
    lines: 3,
    imgMax: 3,
    commentCount: 0,
    tagMax: 2,
  );

  static const DiaryTimelineStyle _magazine = DiaryTimelineStyle(
    material: TimelineCardMaterial.card,
    radius: 28,
    density: TimelineDensity.relaxed,
    imgLayout: TimelineImageLayout.hero,
    lines: 8,
  );

  static const DiaryTimelineStyle _minimal = DiaryTimelineStyle(
    material: TimelineCardMaterial.flat,
    rail: TimelineRailStyle.dashed,
    node: TimelineNodeStyle.dot,
    showWeather: false,
    showNotebook: false,
    showTags: false,
    showLocation: false,
    commentCount: 0,
    monthCard: TimelineMonthCardStyle.stats,
  );

  static const DiaryTimelineStyle _gallery = DiaryTimelineStyle(
    imgLayout: TimelineImageLayout.hero,
    lines: 2,
    node: TimelineNodeStyle.thumb,
    nodeSize: TimelineNodeSize.l,
  );

  static const DiaryTimelineStyle _sticky = DiaryTimelineStyle(
    material: TimelineCardMaterial.card,
    radius: 12,
    tint: TimelineCardTint.mood,
    node: TimelineNodeStyle.emoji,
  );

  static const DiaryTimelineStyle _journal = DiaryTimelineStyle(
    rail: TimelineRailStyle.dashed,
    anchor: TimelineAnchorStyle.label,
    node: TimelineNodeStyle.emoji,
    tint: TimelineCardTint.mood,
    commentStyle: TimelineCommentStyle.thread,
    commentCount: 3,
    lunar: true,
  );

  static const DiaryTimelineStyle _mood = DiaryTimelineStyle(
    tint: TimelineCardTint.mood,
    nodeSize: TimelineNodeSize.l,
  );

  static const DiaryTimelineStyle _glass = DiaryTimelineStyle(glass: true);
}
