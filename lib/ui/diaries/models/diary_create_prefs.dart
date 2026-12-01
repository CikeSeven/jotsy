// 新建日记的偏好（设置 → 编辑器设置 → 编辑行为）。
//
// 存储：单个 JSON 设置键 `app.settings.diary_create_prefs`（经
// `SettingsService.setDiaryCreatePrefsRaw`），逐字段容错解析；全为默认时不存
// 这个键。随备份导出，导入失败时回滚（与编辑器的其他写作偏好一样）。

import 'dart:convert';

import 'package:flutter/foundation.dart';

/// 新建日记时按返回（返回键、顶栏返回、桌面 Esc）怎样处理这篇（#196）。
enum DiaryCreateLeaveAction {
  /// 存进草稿箱，之后从草稿箱续写、发表。默认，也是改版前的行为。
  keepDraft('draft'),

  /// 直接发表成日记，不经发布页（带时间胶囊的仍经发布页，见
  /// `EditDiaryCreateLeaveFlow`）。
  publish('publish');

  const DiaryCreateLeaveAction(this.storageName);

  /// 在设置 JSON 里的取值。改名会让已选的用户回到默认，不要改。
  final String storageName;

  /// 认不出的取值（类型不对、较新版本写入的）按默认处理。
  static DiaryCreateLeaveAction fromStorage(Object? value) {
    for (final action in values) {
      if (action.storageName == value) return action;
    }
    return keepDraft;
  }
}

/// 新建日记的偏好。不可变。
@immutable
class DiaryCreatePrefs {
  const DiaryCreatePrefs({
    this.leaveAction = DiaryCreateLeaveAction.keepDraft,
    this.expandPublishPanel = true,
    this.autoLocation = true,
  });

  static const DiaryCreatePrefs defaults = DiaryCreatePrefs();

  static const _keyLeave = 'leave';
  static const _keyExpandPublishPanel = 'expand_publish_panel';
  static const _keyAutoLocation = 'auto_location';

  /// 按返回时怎样处理这篇新日记。
  final DiaryCreateLeaveAction leaveAction;

  /// 进入发布页时是否自动展开下方的详细信息面板（默认开）。
  final bool expandPublishPanel;

  /// 写日记时是否允许自动获取地点与天气（默认开；仅 Android 有定位与天气服务）。
  final bool autoLocation;

  /// 按返回时直接发表。
  bool get publishOnLeave => leaveAction == DiaryCreateLeaveAction.publish;

  DiaryCreatePrefs copyWith({
    DiaryCreateLeaveAction? leaveAction,
    bool? expandPublishPanel,
    bool? autoLocation,
  }) => DiaryCreatePrefs(
    leaveAction: leaveAction ?? this.leaveAction,
    expandPublishPanel: expandPublishPanel ?? this.expandPublishPanel,
    autoLocation: autoLocation ?? this.autoLocation,
  );

  /// 解析设置原文：空值、坏 JSON 或不是对象时为 [defaults]；每个字段单独
  /// 容错。
  static DiaryCreatePrefs decode(String? raw) {
    if (raw == null || raw.trim().isEmpty) return defaults;
    final Object? node;
    try {
      node = jsonDecode(raw);
    } on FormatException {
      return defaults;
    }
    if (node is! Map) return defaults;
    final expand = node[_keyExpandPublishPanel];
    final autoLoc = node[_keyAutoLocation];
    return DiaryCreatePrefs(
      leaveAction: DiaryCreateLeaveAction.fromStorage(node[_keyLeave]),
      expandPublishPanel: expand is bool ? expand : defaults.expandPublishPanel,
      autoLocation: autoLoc is bool ? autoLoc : defaults.autoLocation,
    );
  }

  /// 编码为设置原文；全为默认时为 null（移除这个键，备份里不留冗余配置）。
  String? encode() {
    if (this == defaults) return null;
    final json = <String, Object>{
      if (leaveAction != DiaryCreateLeaveAction.keepDraft)
        _keyLeave: leaveAction.storageName,
      if (expandPublishPanel != defaults.expandPublishPanel)
        _keyExpandPublishPanel: expandPublishPanel,
      if (autoLocation != defaults.autoLocation) _keyAutoLocation: autoLocation,
    };
    return json.isEmpty ? null : jsonEncode(json);
  }

  @override
  bool operator ==(Object other) =>
      other is DiaryCreatePrefs &&
      other.leaveAction == leaveAction &&
      other.expandPublishPanel == expandPublishPanel &&
      other.autoLocation == autoLocation;

  @override
  int get hashCode =>
      Object.hash(leaveAction, expandPublishPanel, autoLocation);
}
