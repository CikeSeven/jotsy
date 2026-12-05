import 'package:flutter/foundation.dart';

import '../style_library/style_json.dart';
import 'diary_timeline_style_enums.dart';

/// 时间线布局的行为设置：插入块与交互偏好。
///
/// 持久化在 `DiaryCardStyleSettings.timelineBehavior`（单键 `diaryCardStyleRaw`
/// 里的 `timelineBehavior` 字段），随备份导出；不随外观预设、“我的样式”或
/// `jotsy-card:v1:` 样式码覆盖（与 `DiaryPreviewBehavior` 同口径）。
@immutable
class DiaryTimelineBehavior {
  const DiaryTimelineBehavior({
    this.composer = true,
    this.drafts = true,
    this.pinned = true,
    this.pinnedMax = 5,
    this.onThisDay = true,
    this.onThisDayRange = TimelineOtdRange.day,
    this.weeklyRecap = false,
    this.todos = TimelineTodosMode.fold,
    this.dayChips = true,
    this.capsule = TimelineCapsuleMode.countdown,
    this.anchorTap = TimelineAnchorTap.start,
    this.anchorDial = true,
    this.sticky = true,
    this.swipe = TimelineSwipeAction.archive,
    this.entrance = TimelineEntranceStyle.grow,
    this.backToday = true,
    this.jumpBack = true,
  });

  static const DiaryTimelineBehavior defaults = DiaryTimelineBehavior();
  static const StyleRange pinnedMaxRange = StyleRange(1, 12, 1);

  factory DiaryTimelineBehavior.fromJson(Object? raw) {
    final json = StyleJson.map(raw);
    if (json == null) {
      return defaults;
    }
    const d = defaults;
    return DiaryTimelineBehavior(
      composer: StyleJson.boolean(json['composer'], d.composer),
      drafts: StyleJson.boolean(json['drafts'], d.drafts),
      pinned: StyleJson.boolean(json['pinned'], d.pinned),
      pinnedMax: StyleJson.integer(
        json['pinnedMax'],
        d.pinnedMax,
        pinnedMaxRange,
      ),
      onThisDay: StyleJson.boolean(json['onThisDay'], d.onThisDay),
      onThisDayRange: StyleJson.enumByName(
        TimelineOtdRange.values,
        json['onThisDayRange'],
        d.onThisDayRange,
      ),
      weeklyRecap: StyleJson.boolean(json['weeklyRecap'], d.weeklyRecap),
      todos: StyleJson.enumByName(
        TimelineTodosMode.values,
        json['todos'],
        d.todos,
      ),
      dayChips: StyleJson.boolean(json['dayChips'], d.dayChips),
      capsule: StyleJson.enumByName(
        TimelineCapsuleMode.values,
        json['capsule'],
        d.capsule,
      ),
      anchorTap: StyleJson.enumByName(
        TimelineAnchorTap.values,
        json['anchorTap'],
        d.anchorTap,
      ),
      anchorDial: StyleJson.boolean(json['anchorDial'], d.anchorDial),
      sticky: StyleJson.boolean(json['sticky'], d.sticky),
      swipe: StyleJson.enumByName(
        TimelineSwipeAction.values,
        json['swipe'],
        d.swipe,
      ),
      entrance: StyleJson.enumByName(
        TimelineEntranceStyle.values,
        json['entrance'],
        d.entrance,
      ),
      backToday: StyleJson.boolean(json['backToday'], d.backToday),
      jumpBack: StyleJson.boolean(json['jumpBack'], d.jumpBack),
    );
  }

  final bool composer;
  final bool drafts;
  final bool pinned;
  final int pinnedMax;
  final bool onThisDay;
  final TimelineOtdRange onThisDayRange;
  final bool weeklyRecap;
  final TimelineTodosMode todos;
  final bool dayChips;
  final TimelineCapsuleMode capsule;
  final TimelineAnchorTap anchorTap;
  final bool anchorDial;
  final bool sticky;
  final TimelineSwipeAction swipe;
  final TimelineEntranceStyle entrance;
  final bool backToday;
  final bool jumpBack;

  bool get isDefault => this == defaults;

  Map<String, Object> toJson() {
    const d = defaults;
    final json = <String, Object>{};
    StyleJson.put(json, 'composer', composer, d.composer);
    StyleJson.put(json, 'drafts', drafts, d.drafts);
    StyleJson.put(json, 'pinned', pinned, d.pinned);
    StyleJson.put(json, 'pinnedMax', pinnedMax, d.pinnedMax);
    StyleJson.put(json, 'onThisDay', onThisDay, d.onThisDay);
    StyleJson.putEnum(json, 'onThisDayRange', onThisDayRange, d.onThisDayRange);
    StyleJson.put(json, 'weeklyRecap', weeklyRecap, d.weeklyRecap);
    StyleJson.putEnum(json, 'todos', todos, d.todos);
    StyleJson.put(json, 'dayChips', dayChips, d.dayChips);
    StyleJson.putEnum(json, 'capsule', capsule, d.capsule);
    StyleJson.putEnum(json, 'anchorTap', anchorTap, d.anchorTap);
    StyleJson.put(json, 'anchorDial', anchorDial, d.anchorDial);
    StyleJson.put(json, 'sticky', sticky, d.sticky);
    StyleJson.putEnum(json, 'swipe', swipe, d.swipe);
    StyleJson.putEnum(json, 'entrance', entrance, d.entrance);
    StyleJson.put(json, 'backToday', backToday, d.backToday);
    StyleJson.put(json, 'jumpBack', jumpBack, d.jumpBack);
    return json;
  }

  DiaryTimelineBehavior copyWith({
    bool? composer,
    bool? drafts,
    bool? pinned,
    int? pinnedMax,
    bool? onThisDay,
    TimelineOtdRange? onThisDayRange,
    bool? weeklyRecap,
    TimelineTodosMode? todos,
    bool? dayChips,
    TimelineCapsuleMode? capsule,
    TimelineAnchorTap? anchorTap,
    bool? anchorDial,
    bool? sticky,
    TimelineSwipeAction? swipe,
    TimelineEntranceStyle? entrance,
    bool? backToday,
    bool? jumpBack,
  }) {
    return DiaryTimelineBehavior(
      composer: composer ?? this.composer,
      drafts: drafts ?? this.drafts,
      pinned: pinned ?? this.pinned,
      pinnedMax: pinnedMax ?? this.pinnedMax,
      onThisDay: onThisDay ?? this.onThisDay,
      onThisDayRange: onThisDayRange ?? this.onThisDayRange,
      weeklyRecap: weeklyRecap ?? this.weeklyRecap,
      todos: todos ?? this.todos,
      dayChips: dayChips ?? this.dayChips,
      capsule: capsule ?? this.capsule,
      anchorTap: anchorTap ?? this.anchorTap,
      anchorDial: anchorDial ?? this.anchorDial,
      sticky: sticky ?? this.sticky,
      swipe: swipe ?? this.swipe,
      entrance: entrance ?? this.entrance,
      backToday: backToday ?? this.backToday,
      jumpBack: jumpBack ?? this.jumpBack,
    );
  }

  @override
  bool operator ==(Object other) {
    return other is DiaryTimelineBehavior &&
        other.composer == composer &&
        other.drafts == drafts &&
        other.pinned == pinned &&
        other.pinnedMax == pinnedMax &&
        other.onThisDay == onThisDay &&
        other.onThisDayRange == onThisDayRange &&
        other.weeklyRecap == weeklyRecap &&
        other.todos == todos &&
        other.dayChips == dayChips &&
        other.capsule == capsule &&
        other.anchorTap == anchorTap &&
        other.anchorDial == anchorDial &&
        other.sticky == sticky &&
        other.swipe == swipe &&
        other.entrance == entrance &&
        other.backToday == backToday &&
        other.jumpBack == jumpBack;
  }

  @override
  int get hashCode => Object.hashAll(<Object>[
    composer,
    drafts,
    pinned,
    pinnedMax,
    onThisDay,
    onThisDayRange,
    weeklyRecap,
    todos,
    dayChips,
    capsule,
    anchorTap,
    anchorDial,
    sticky,
    swipe,
    entrance,
    backToday,
    jumpBack,
  ]);
}
