import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../../core/database/todo_lead.dart';
import 'todo_focus_settings.dart';
import 'todo_milestone_settings.dart';
import 'todo_view.dart';

export 'todo_focus_settings.dart';
export 'todo_milestone_settings.dart';

/// 清单与智能视图里待办的排序方式。枚举名即持久化值。
enum TodoSortMode {
  /// 拖动顺序（新建的在前）；日期分组的视图里按截止时刻。只有这种排序下
  /// 收集箱与清单能拖动。
  manual,

  /// 截止日期近的在前，没有日期的在最后。
  due,

  /// 优先级高的在前，同级按截止日期与时刻（默认）。
  priority,

  /// 新建的在前。
  created,
}

/// 手机上左右侧滑一行待办做什么。枚举名即持久化值。
enum TodoSwipeAction {
  /// 完成 / 恢复（右滑默认）。
  complete,

  /// 改期：弹出截止日面板，这一行弹回原位。
  reschedule,

  /// 移到清单：弹出清单面板，这一行弹回原位。
  moveToList,

  /// 更改优先级：弹出优先级面板，这一行弹回原位。
  priority,

  /// 开始专注：为这一条开始专注并打开专注页，这一行弹回原位。专注计时关着
  /// 时按无操作处理（[effective]）。
  focus,

  /// 删除（可撤销，左滑默认）。
  delete,

  /// 无操作：该方向不响应卡片侧滑，拖动交给外层。
  none;

  /// 实际生效的动作：专注计时关着时“开始专注”退为无操作（设置保留，
  /// 重新打开后照旧）。
  TodoSwipeAction effective({required bool focusEnabled}) =>
      this == focus && !focusEnabled ? none : this;
}

/// 待办的偏好。
///
/// 存储：单个 JSON 设置键 `app.settings.todos`（经
/// `SettingsService.setTodoSettingsRaw`），逐字段容错解析，随完整备份导出、
/// 导入失败时随设置快照回滚；局域网同步只在两端都开启“同步设置”时同步。
/// 全部为默认值时移除该键。
///
/// 排序默认为优先级（#256）。排序存在字段 `sortMode`；旧版本存在 `sort`，
/// 且旧版 [encode] 只要有一项不是默认值就把所有字段一起写出，`sort: manual`
/// 分不清是用户选的还是顺带写出的旧默认值。所以读旧字段时只认主动选过的
/// `due / priority / created`，`manual` 当作没选、落到新默认值；之后再选
/// “手动”写进 `sortMode`，会被记住。备份导入与局域网同步来的旧设置同样经此
/// 兼容。
///
/// 打开时显示的视图同理（默认由“今天”改为“接下来”）：旧版本存在
/// `defaultView`，同样随其他字段一起写出，`today` 分不清是选的还是顺带写出的
/// 旧默认值。所以只认新字段 `startView`；旧字段里只认主动选过的非 `today`
/// 视图，`today` 落到新默认值“接下来”，之后再选“今天”写进 `startView`。
@immutable
class TodoSettings {
  const TodoSettings({
    this.showCompleted = true,
    this.defaultListId,
    this.sort = TodoSortMode.priority,
    this.defaultViewKey = 'next',
    this.allDayReminderMinute = 9 * 60,
    this.snoozeMinutes = 10,
    this.hideContentOnLockScreen = false,
    this.smartParse = true,
    this.swipeLeft = TodoSwipeAction.delete,
    this.swipeRight = TodoSwipeAction.complete,
    this.focus = TodoFocusSettings.defaults,
    this.digestMinute,
    this.milestones = TodoMilestoneSettings.defaults,
    this.repeatLead = TodoLead.dueDay,
  });

  static const TodoSettings defaults = TodoSettings();

  /// 打开每日摘要时默认的时刻（8:00）。
  static const int defaultDigestMinute = 8 * 60;

  /// 稍后提醒可选的时长（分钟）。
  static const List<int> snoozeChoices = <int>[5, 10, 15, 30, 60];

  /// 清单与收集箱底部是否显示已完成的待办。
  final bool showCompleted;

  /// 在智能视图里新建的待办默认放进哪个清单；null 为收集箱。清单被删掉后
  /// 读取方按收集箱处理。
  final String? defaultListId;

  final TodoSortMode sort;

  /// 打开待办页时停在哪个视图（[TodoView.key]）。
  final String defaultViewKey;

  /// 全天待办“当天提醒”默认的时刻（一天中的分钟数）。
  final int allDayReminderMinute;

  /// 通知上“稍后提醒”的时长（分钟）。
  final int snoozeMinutes;

  /// 锁屏上的提醒只写“你有一个待办”，不写内容。
  final bool hideContentOnLockScreen;

  /// 新建待办时从输入里识别日期、时刻、`#清单` 与 `!` 优先级（见
  /// `parseTodoQuickInput`）。
  final bool smartParse;

  /// 左滑（RTL 为右滑）一行待办的动作。
  final TodoSwipeAction swipeLeft;

  /// 右滑（RTL 为左滑）一行待办的动作。
  final TodoSwipeAction swipeRight;

  /// 专注计时的节奏（存在 `focus` 对象里，见 [TodoFocusSettings]）。
  final TodoFocusSettings focus;

  /// 每日摘要的时刻（一天中的分钟数）；null 为关（默认）。见
  /// `planTodoDigests`。
  final int? digestMinute;

  /// 里程碑弹窗与庆祝过的里程碑（存在 `milestones` 对象里，见
  /// [TodoMilestoneSettings]）。
  final TodoMilestoneSettings milestones;

  /// 没自己设显示时机的重复待办从哪天起出现在“接下来”（见 [TodoLead]）；
  /// 默认截止当天，每天、每周的例行事项不会一直堆在列表里。一次性待办没设
  /// 时总是立即显示。
  final TodoLead repeatLead;

  /// 打开时显示的视图；认不出时为“接下来”（清单已删时由调用方回退）。
  TodoView get defaultView => TodoView.parse(defaultViewKey) ?? TodoView.next;

  static const _keyShowCompleted = 'showCompleted';
  static const _keyDefaultList = 'defaultList';
  static const _keySort = 'sortMode';

  /// 旧版本的排序字段，只读不写（见类注释）。
  static const _keyLegacySort = 'sort';
  static const _keyStartView = 'startView';

  /// 旧版本的打开时视图字段，只读不写（见类注释）。
  static const _keyLegacyView = 'defaultView';
  static const _keyAllDayReminder = 'allDayReminderMinute';
  static const _keySnooze = 'snoozeMinutes';
  static const _keyHideContent = 'hideContentOnLockScreen';
  static const _keySmartParse = 'smartParse';
  static const _keySwipeLeft = 'swipeLeft';
  static const _keySwipeRight = 'swipeRight';
  static const _keyFocus = 'focus';
  static const _keyDigest = 'digestMinute';
  static const _keyMilestones = 'milestones';
  static const _keyRepeatLead = 'repeatLead';

  static TodoSettings decode(String? raw) {
    if (raw == null || raw.trim().isEmpty) return defaults;
    final Object? node;
    try {
      node = jsonDecode(raw);
    } on FormatException {
      return defaults;
    }
    if (node is! Map) return defaults;
    final map = node;
    final minute = map[_keyAllDayReminder];
    final snooze = map[_keySnooze];
    final list = map[_keyDefaultList];
    final digest = map[_keyDigest];
    final swipeActions = TodoSwipeAction.values.asNameMap();
    return TodoSettings(
      showCompleted: map[_keyShowCompleted] is bool
          ? map[_keyShowCompleted] as bool
          : defaults.showCompleted,
      defaultListId: list is String && list.isNotEmpty ? list : null,
      sort: _decodeSort(map),
      defaultViewKey: _decodeView(map),
      allDayReminderMinute: minute is int && minute >= 0 && minute < 24 * 60
          ? minute
          : defaults.allDayReminderMinute,
      snoozeMinutes: snooze is int && snoozeChoices.contains(snooze)
          ? snooze
          : defaults.snoozeMinutes,
      hideContentOnLockScreen: map[_keyHideContent] is bool
          ? map[_keyHideContent] as bool
          : defaults.hideContentOnLockScreen,
      smartParse: map[_keySmartParse] is bool
          ? map[_keySmartParse] as bool
          : defaults.smartParse,
      swipeLeft: swipeActions[map[_keySwipeLeft]] ?? defaults.swipeLeft,
      swipeRight: swipeActions[map[_keySwipeRight]] ?? defaults.swipeRight,
      focus: TodoFocusSettings.fromJson(map[_keyFocus]),
      digestMinute: digest is int && digest >= 0 && digest < 24 * 60
          ? digest
          : null,
      milestones: TodoMilestoneSettings.fromJson(map[_keyMilestones]),
      repeatLead: TodoLead.fromJson(map[_keyRepeatLead]) ?? defaults.repeatLead,
    );
  }

  /// 打开时的视图：新字段认得出就用它；否则旧字段里主动选过的（非
  /// `today`）；都没有时为默认。
  static String _decodeView(Map<Object?, Object?> map) {
    final current = map[_keyStartView];
    if (current is String && TodoView.parse(current) != null) return current;
    final legacy = map[_keyLegacyView];
    if (legacy is String &&
        legacy != TodoSmartView.today.name &&
        TodoView.parse(legacy) != null) {
      return legacy;
    }
    return defaults.defaultViewKey;
  }

  /// 排序：新字段认得出就用它；否则旧字段里主动选过的（非 `manual`）；都
  /// 没有时为默认。
  static TodoSortMode _decodeSort(Map<Object?, Object?> map) {
    final modes = TodoSortMode.values.asNameMap();
    final current = modes[map[_keySort]];
    if (current != null) return current;
    final legacy = modes[map[_keyLegacySort]];
    if (legacy != null && legacy != TodoSortMode.manual) return legacy;
    return defaults.sort;
  }

  /// 编码；全部为默认值时为 null（移除设置键）。
  String? encode() {
    if (this == defaults) return null;
    return jsonEncode(<String, Object?>{
      _keyShowCompleted: showCompleted,
      if (defaultListId != null) _keyDefaultList: defaultListId,
      _keySort: sort.name,
      // 默认值时不写：旧版本不认 `startView`，按它自己的默认打开。
      if (defaultViewKey != defaults.defaultViewKey)
        _keyStartView: defaultViewKey,
      _keyAllDayReminder: allDayReminderMinute,
      _keySnooze: snoozeMinutes,
      _keyHideContent: hideContentOnLockScreen,
      _keySmartParse: smartParse,
      _keySwipeLeft: swipeLeft.name,
      // 默认值时不写：旧版本写出的设置与升级后逐字节相同。
      if (swipeRight != defaults.swipeRight) _keySwipeRight: swipeRight.name,
      if (focus != TodoFocusSettings.defaults) _keyFocus: focus.toJson(),
      // 关着时不写：旧版本写出的设置与升级后逐字节相同。
      if (digestMinute != null) _keyDigest: digestMinute,
      if (milestones != TodoMilestoneSettings.defaults)
        _keyMilestones: milestones.toJson(),
      if (repeatLead != defaults.repeatLead)
        _keyRepeatLead: repeatLead.toJson(),
    });
  }

  TodoSettings copyWith({
    bool? showCompleted,
    String? defaultListId,
    bool clearDefaultList = false,
    TodoSortMode? sort,
    String? defaultViewKey,
    int? allDayReminderMinute,
    int? snoozeMinutes,
    bool? hideContentOnLockScreen,
    bool? smartParse,
    TodoSwipeAction? swipeLeft,
    TodoSwipeAction? swipeRight,
    TodoFocusSettings? focus,
    int? digestMinute,
    bool clearDigest = false,
    TodoMilestoneSettings? milestones,
    TodoLead? repeatLead,
  }) {
    return TodoSettings(
      showCompleted: showCompleted ?? this.showCompleted,
      defaultListId: clearDefaultList
          ? null
          : (defaultListId ?? this.defaultListId),
      sort: sort ?? this.sort,
      defaultViewKey: defaultViewKey ?? this.defaultViewKey,
      allDayReminderMinute: allDayReminderMinute ?? this.allDayReminderMinute,
      snoozeMinutes: snoozeMinutes ?? this.snoozeMinutes,
      hideContentOnLockScreen:
          hideContentOnLockScreen ?? this.hideContentOnLockScreen,
      smartParse: smartParse ?? this.smartParse,
      swipeLeft: swipeLeft ?? this.swipeLeft,
      swipeRight: swipeRight ?? this.swipeRight,
      focus: focus ?? this.focus,
      digestMinute: clearDigest ? null : (digestMinute ?? this.digestMinute),
      milestones: milestones ?? this.milestones,
      repeatLead: repeatLead ?? this.repeatLead,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is TodoSettings &&
      other.showCompleted == showCompleted &&
      other.defaultListId == defaultListId &&
      other.sort == sort &&
      other.defaultViewKey == defaultViewKey &&
      other.allDayReminderMinute == allDayReminderMinute &&
      other.snoozeMinutes == snoozeMinutes &&
      other.hideContentOnLockScreen == hideContentOnLockScreen &&
      other.smartParse == smartParse &&
      other.swipeLeft == swipeLeft &&
      other.swipeRight == swipeRight &&
      other.focus == focus &&
      other.digestMinute == digestMinute &&
      other.milestones == milestones &&
      other.repeatLead == repeatLead;

  @override
  int get hashCode => Object.hash(
    showCompleted,
    defaultListId,
    sort,
    defaultViewKey,
    allDayReminderMinute,
    snoozeMinutes,
    hideContentOnLockScreen,
    smartParse,
    swipeLeft,
    swipeRight,
    focus,
    digestMinute,
    milestones,
    repeatLead,
  );
}
