part of 'diary_card_style.dart';

// DiaryTimelineStyle 的稀疏 JSON 编解码：逐字段容错，越界夹紧，-1 保留为“全部/全文”。

const DiaryCardRange _timelineRadiusRange = DiaryCardStyleLimits.cornerRadius;
const DiaryCardRange _timelineImgMaxRange = DiaryCardRange(1, 9, 1);
const DiaryCardRange _timelineTagMaxRange = DiaryCardRange(1, 5, 1);

int _timelineStepInt(
  Object? raw,
  int fallback, {
  required int min,
  required int max,
  bool allowAll = true,
}) {
  if (raw is! num || !raw.isFinite) {
    return fallback;
  }
  final n = raw.round();
  if (allowAll && n == DiaryTimelineStyle.allValue) {
    return DiaryTimelineStyle.allValue;
  }
  return n.clamp(min, max);
}

DiaryTimelineStyle _timelineFromJson(Object? raw) {
  final json = _map(raw);
  if (json == null) {
    return DiaryTimelineStyle.defaults;
  }
  const d = DiaryTimelineStyle.defaults;
  return DiaryTimelineStyle(
    material: _enumByName(
      TimelineCardMaterial.values,
      json['material'],
      d.material,
    ),
    radius: _double(json['radius'], d.radius, _timelineRadiusRange),
    tint: _enumByName(TimelineCardTint.values, json['tint'], d.tint),
    density: _enumByName(TimelineDensity.values, json['density'], d.density),
    glass: _bool(json['glass'], d.glass),
    rail: _enumByName(TimelineRailStyle.values, json['rail'], d.rail),
    todayRail: _bool(json['todayRail'], d.todayRail),
    node: _enumByName(TimelineNodeStyle.values, json['node'], d.node),
    nodeSize: _enumByName(
      TimelineNodeSize.values,
      json['nodeSize'],
      d.nodeSize,
    ),
    halo: _bool(json['halo'], d.halo),
    anchor: _enumByName(TimelineAnchorStyle.values, json['anchor'], d.anchor),
    group: _enumByName(TimelineGroupBy.values, json['group'], d.group),
    weekday: _bool(json['weekday'], d.weekday),
    lunar: _bool(json['lunar'], d.lunar),
    dayStats: _bool(json['dayStats'], d.dayStats),
    monthCard: _enumByName(
      TimelineMonthCardStyle.values,
      json['monthCard'],
      d.monthCard,
    ),
    timeFmt: _enumByName(TimelineTimeFormat.values, json['timeFmt'], d.timeFmt),
    untitled: _enumByName(
      TimelineUntitledMode.values,
      json['untitled'],
      d.untitled,
    ),
    lines: _timelineStepInt(json['lines'], d.lines, min: 2, max: 20),
    expand: _enumByName(TimelineExpandMode.values, json['expand'], d.expand),
    imgLayout: _enumByName(
      TimelineImageLayout.values,
      json['imgLayout'],
      d.imgLayout,
    ),
    imgMax: _int(json['imgMax'], d.imgMax, _timelineImgMaxRange),
    mediaPlay: _bool(json['mediaPlay'], d.mediaPlay),
    showWeather: _bool(json['showWeather'], d.showWeather),
    showLocation: _bool(json['showLocation'], d.showLocation),
    showNotebook: _bool(json['showNotebook'], d.showNotebook),
    showTags: _bool(json['showTags'], d.showTags),
    showEnergy: _bool(json['showEnergy'], d.showEnergy),
    showWords: _bool(json['showWords'], d.showWords),
    showLinks: _bool(json['showLinks'], d.showLinks),
    tagMax: _int(json['tagMax'], d.tagMax, _timelineTagMaxRange),
    commentCount: _timelineStepInt(
      json['commentCount'],
      d.commentCount,
      min: 0,
      max: 10,
    ),
    commentPick: _enumByName(
      TimelineCommentPick.values,
      json['commentPick'],
      d.commentPick,
    ),
    commentOrder: _enumByName(
      TimelineCommentOrder.values,
      json['commentOrder'],
      d.commentOrder,
    ),
    commentMore: _enumByName(
      TimelineCommentMore.values,
      json['commentMore'],
      d.commentMore,
    ),
    commentStyle: _enumByName(
      TimelineCommentStyle.values,
      json['commentStyle'],
      d.commentStyle,
    ),
    commentLines: _timelineStepInt(
      json['commentLines'],
      d.commentLines,
      min: 1,
      max: 6,
    ),
    commentTime: _enumByName(
      TimelineCommentTime.values,
      json['commentTime'],
      d.commentTime,
    ),
    commentMood: _bool(json['commentMood'], d.commentMood),
    commentImages: _bool(json['commentImages'], d.commentImages),
    commentQuote: _bool(json['commentQuote'], d.commentQuote),
  );
}

Map<String, Object> _timelineToJson(DiaryTimelineStyle s) {
  const d = DiaryTimelineStyle.defaults;
  final json = <String, Object>{};
  _putEnum(json, 'material', s.material, d.material);
  _put(json, 'radius', s.radius, d.radius);
  _putEnum(json, 'tint', s.tint, d.tint);
  _putEnum(json, 'density', s.density, d.density);
  _put(json, 'glass', s.glass, d.glass);
  _putEnum(json, 'rail', s.rail, d.rail);
  _put(json, 'todayRail', s.todayRail, d.todayRail);
  _putEnum(json, 'node', s.node, d.node);
  _putEnum(json, 'nodeSize', s.nodeSize, d.nodeSize);
  _put(json, 'halo', s.halo, d.halo);
  _putEnum(json, 'anchor', s.anchor, d.anchor);
  _putEnum(json, 'group', s.group, d.group);
  _put(json, 'weekday', s.weekday, d.weekday);
  _put(json, 'lunar', s.lunar, d.lunar);
  _put(json, 'dayStats', s.dayStats, d.dayStats);
  _putEnum(json, 'monthCard', s.monthCard, d.monthCard);
  _putEnum(json, 'timeFmt', s.timeFmt, d.timeFmt);
  _putEnum(json, 'untitled', s.untitled, d.untitled);
  _put(json, 'lines', s.lines, d.lines);
  _putEnum(json, 'expand', s.expand, d.expand);
  _putEnum(json, 'imgLayout', s.imgLayout, d.imgLayout);
  _put(json, 'imgMax', s.imgMax, d.imgMax);
  _put(json, 'mediaPlay', s.mediaPlay, d.mediaPlay);
  _put(json, 'showWeather', s.showWeather, d.showWeather);
  _put(json, 'showLocation', s.showLocation, d.showLocation);
  _put(json, 'showNotebook', s.showNotebook, d.showNotebook);
  _put(json, 'showTags', s.showTags, d.showTags);
  _put(json, 'showEnergy', s.showEnergy, d.showEnergy);
  _put(json, 'showWords', s.showWords, d.showWords);
  _put(json, 'showLinks', s.showLinks, d.showLinks);
  _put(json, 'tagMax', s.tagMax, d.tagMax);
  _put(json, 'commentCount', s.commentCount, d.commentCount);
  _putEnum(json, 'commentPick', s.commentPick, d.commentPick);
  _putEnum(json, 'commentOrder', s.commentOrder, d.commentOrder);
  _putEnum(json, 'commentMore', s.commentMore, d.commentMore);
  _putEnum(json, 'commentStyle', s.commentStyle, d.commentStyle);
  _put(json, 'commentLines', s.commentLines, d.commentLines);
  _putEnum(json, 'commentTime', s.commentTime, d.commentTime);
  _put(json, 'commentMood', s.commentMood, d.commentMood);
  _put(json, 'commentImages', s.commentImages, d.commentImages);
  _put(json, 'commentQuote', s.commentQuote, d.commentQuote);
  return json;
}
