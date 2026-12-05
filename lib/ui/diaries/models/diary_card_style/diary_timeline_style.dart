part of 'diary_card_style.dart';

/// 时间线布局专属外观样式（独立存放于 `DiaryCardStyleSettings.timelineStyle`，
/// 拥有独立的预设、我的样式与 `jotsy-timeline:v1:` 样式码，与列表 / 瀑布流
/// 卡片样式完全隔离、互不影响）。
@immutable
class DiaryTimelineStyle {
  const DiaryTimelineStyle({
    this.material = TimelineCardMaterial.bubble,
    this.radius = 22,
    this.tint = TimelineCardTint.theme,
    this.density = TimelineDensity.standard,
    this.glass = false,
    this.rail = TimelineRailStyle.solid,
    this.todayRail = true,
    this.node = TimelineNodeStyle.face,
    this.nodeSize = TimelineNodeSize.m,
    this.halo = true,
    this.anchor = TimelineAnchorStyle.big,
    this.group = TimelineGroupBy.day,
    this.weekday = true,
    this.lunar = false,
    this.dayStats = true,
    this.monthCard = TimelineMonthCardStyle.mood,
    this.timeFmt = TimelineTimeFormat.clock,
    this.untitled = TimelineUntitledMode.body,
    this.lines = 6,
    this.expand = TimelineExpandMode.inline,
    this.imgLayout = TimelineImageLayout.grid,
    this.imgMax = 9,
    this.mediaPlay = true,
    this.showWeather = true,
    this.showLocation = true,
    this.showNotebook = true,
    this.showTags = true,
    this.showEnergy = false,
    this.showWords = false,
    this.showLinks = true,
    this.tagMax = 3,
    this.commentCount = 1,
    this.commentPick = TimelineCommentPick.latest,
    this.commentOrder = TimelineCommentOrder.asc,
    this.commentMore = TimelineCommentMore.link,
    this.commentStyle = TimelineCommentStyle.block,
    this.commentLines = 2,
    this.commentTime = TimelineCommentTime.after,
    this.commentMood = true,
    this.commentImages = true,
    this.commentQuote = true,
  });

  static const DiaryTimelineStyle defaults = DiaryTimelineStyle();

  /// 从已解码的 JSON 构造；无效字段逐项回退到默认值。
  factory DiaryTimelineStyle.fromJson(Object? raw) => _timelineFromJson(raw);

  /// 表示“全文 / 全部”的哨兵值（适用于 [lines]、[commentCount]、[commentLines]）。
  static const int allValue = -1;

  final TimelineCardMaterial material;
  final double radius;
  final TimelineCardTint tint;
  final TimelineDensity density;
  final bool glass;

  final TimelineRailStyle rail;
  final bool todayRail;
  final TimelineNodeStyle node;
  final TimelineNodeSize nodeSize;
  final bool halo;

  final TimelineAnchorStyle anchor;
  final TimelineGroupBy group;
  final bool weekday;
  final bool lunar;
  final bool dayStats;
  final TimelineMonthCardStyle monthCard;
  final TimelineTimeFormat timeFmt;

  final TimelineUntitledMode untitled;
  final int lines;
  final TimelineExpandMode expand;
  final TimelineImageLayout imgLayout;
  final int imgMax;
  final bool mediaPlay;
  final bool showWeather;
  final bool showLocation;
  final bool showNotebook;
  final bool showTags;
  final bool showEnergy;
  final bool showWords;
  final bool showLinks;
  final int tagMax;

  final int commentCount;
  final TimelineCommentPick commentPick;
  final TimelineCommentOrder commentOrder;
  final TimelineCommentMore commentMore;
  final TimelineCommentStyle commentStyle;
  final int commentLines;
  final TimelineCommentTime commentTime;
  final bool commentMood;
  final bool commentImages;
  final bool commentQuote;

  bool get isDefault => this == defaults;

  /// 稀疏 JSON：默认样式编码为空对象。
  Map<String, Object> toJson() => _timelineToJson(this);

  DiaryTimelineStyle copyWith({
    TimelineCardMaterial? material,
    double? radius,
    TimelineCardTint? tint,
    TimelineDensity? density,
    bool? glass,
    TimelineRailStyle? rail,
    bool? todayRail,
    TimelineNodeStyle? node,
    TimelineNodeSize? nodeSize,
    bool? halo,
    TimelineAnchorStyle? anchor,
    TimelineGroupBy? group,
    bool? weekday,
    bool? lunar,
    bool? dayStats,
    TimelineMonthCardStyle? monthCard,
    TimelineTimeFormat? timeFmt,
    TimelineUntitledMode? untitled,
    int? lines,
    TimelineExpandMode? expand,
    TimelineImageLayout? imgLayout,
    int? imgMax,
    bool? mediaPlay,
    bool? showWeather,
    bool? showLocation,
    bool? showNotebook,
    bool? showTags,
    bool? showEnergy,
    bool? showWords,
    bool? showLinks,
    int? tagMax,
    int? commentCount,
    TimelineCommentPick? commentPick,
    TimelineCommentOrder? commentOrder,
    TimelineCommentMore? commentMore,
    TimelineCommentStyle? commentStyle,
    int? commentLines,
    TimelineCommentTime? commentTime,
    bool? commentMood,
    bool? commentImages,
    bool? commentQuote,
  }) {
    return DiaryTimelineStyle(
      material: material ?? this.material,
      radius: radius ?? this.radius,
      tint: tint ?? this.tint,
      density: density ?? this.density,
      glass: glass ?? this.glass,
      rail: rail ?? this.rail,
      todayRail: todayRail ?? this.todayRail,
      node: node ?? this.node,
      nodeSize: nodeSize ?? this.nodeSize,
      halo: halo ?? this.halo,
      anchor: anchor ?? this.anchor,
      group: group ?? this.group,
      weekday: weekday ?? this.weekday,
      lunar: lunar ?? this.lunar,
      dayStats: dayStats ?? this.dayStats,
      monthCard: monthCard ?? this.monthCard,
      timeFmt: timeFmt ?? this.timeFmt,
      untitled: untitled ?? this.untitled,
      lines: lines ?? this.lines,
      expand: expand ?? this.expand,
      imgLayout: imgLayout ?? this.imgLayout,
      imgMax: imgMax ?? this.imgMax,
      mediaPlay: mediaPlay ?? this.mediaPlay,
      showWeather: showWeather ?? this.showWeather,
      showLocation: showLocation ?? this.showLocation,
      showNotebook: showNotebook ?? this.showNotebook,
      showTags: showTags ?? this.showTags,
      showEnergy: showEnergy ?? this.showEnergy,
      showWords: showWords ?? this.showWords,
      showLinks: showLinks ?? this.showLinks,
      tagMax: tagMax ?? this.tagMax,
      commentCount: commentCount ?? this.commentCount,
      commentPick: commentPick ?? this.commentPick,
      commentOrder: commentOrder ?? this.commentOrder,
      commentMore: commentMore ?? this.commentMore,
      commentStyle: commentStyle ?? this.commentStyle,
      commentLines: commentLines ?? this.commentLines,
      commentTime: commentTime ?? this.commentTime,
      commentMood: commentMood ?? this.commentMood,
      commentImages: commentImages ?? this.commentImages,
      commentQuote: commentQuote ?? this.commentQuote,
    );
  }

  @override
  bool operator ==(Object other) {
    return other is DiaryTimelineStyle &&
        other.material == material &&
        other.radius == radius &&
        other.tint == tint &&
        other.density == density &&
        other.glass == glass &&
        other.rail == rail &&
        other.todayRail == todayRail &&
        other.node == node &&
        other.nodeSize == nodeSize &&
        other.halo == halo &&
        other.anchor == anchor &&
        other.group == group &&
        other.weekday == weekday &&
        other.lunar == lunar &&
        other.dayStats == dayStats &&
        other.monthCard == monthCard &&
        other.timeFmt == timeFmt &&
        other.untitled == untitled &&
        other.lines == lines &&
        other.expand == expand &&
        other.imgLayout == imgLayout &&
        other.imgMax == imgMax &&
        other.mediaPlay == mediaPlay &&
        other.showWeather == showWeather &&
        other.showLocation == showLocation &&
        other.showNotebook == showNotebook &&
        other.showTags == showTags &&
        other.showEnergy == showEnergy &&
        other.showWords == showWords &&
        other.showLinks == showLinks &&
        other.tagMax == tagMax &&
        other.commentCount == commentCount &&
        other.commentPick == commentPick &&
        other.commentOrder == commentOrder &&
        other.commentMore == commentMore &&
        other.commentStyle == commentStyle &&
        other.commentLines == commentLines &&
        other.commentTime == commentTime &&
        other.commentMood == commentMood &&
        other.commentImages == commentImages &&
        other.commentQuote == commentQuote;
  }

  @override
  int get hashCode => Object.hashAll(<Object>[
    material,
    radius,
    tint,
    density,
    glass,
    rail,
    todayRail,
    node,
    nodeSize,
    halo,
    anchor,
    group,
    weekday,
    lunar,
    dayStats,
    monthCard,
    timeFmt,
    untitled,
    lines,
    expand,
    imgLayout,
    imgMax,
    mediaPlay,
    showWeather,
    showLocation,
    showNotebook,
    showTags,
    showEnergy,
    showWords,
    showLinks,
    tagMax,
    commentCount,
    commentPick,
    commentOrder,
    commentMore,
    commentStyle,
    commentLines,
    commentTime,
    commentMood,
    commentImages,
    commentQuote,
  ]);
}
