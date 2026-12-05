import 'package:flutter/foundation.dart';

/// 里程碑的偏好，存在待办偏好的 `milestones` 对象里（见 `TodoSettings`），
/// 随备份与“同步设置”：
/// - [popup]：解锁里程碑时弹窗庆祝（默认开）；
/// - [celebrated]：庆祝过的里程碑（`TodoMilestoneId` 的名字）。每个里程碑
///   只庆祝一次：删掉记录后再解锁、或在另一台设备上解锁后同步过来，都不再
///   弹。认不出的名字原样保留（新版本的里程碑写回时不丢）。
@immutable
class TodoMilestoneSettings {
  const TodoMilestoneSettings({
    this.popup = true,
    this.celebrated = const <String>{},
  });

  static const TodoMilestoneSettings defaults = TodoMilestoneSettings();

  static const _keyPopup = 'popup';
  static const _keyCelebrated = 'celebrated';

  final bool popup;
  final Set<String> celebrated;

  /// 逐字段容错：类型不对的项回默认。
  static TodoMilestoneSettings fromJson(Object? raw) {
    if (raw is! Map) return defaults;
    final popup = raw[_keyPopup];
    final celebrated = raw[_keyCelebrated];
    return TodoMilestoneSettings(
      popup: popup is bool ? popup : defaults.popup,
      celebrated: celebrated is List
          ? <String>{
              for (final name in celebrated)
                if (name is String && name.isNotEmpty) name,
            }
          : const <String>{},
    );
  }

  /// 只写出与默认不同的字段。
  Map<String, Object?> toJson() => <String, Object?>{
    if (popup != defaults.popup) _keyPopup: popup,
    if (celebrated.isNotEmpty) _keyCelebrated: (celebrated.toList()..sort()),
  };

  TodoMilestoneSettings copyWith({bool? popup, Set<String>? celebrated}) =>
      TodoMilestoneSettings(
        popup: popup ?? this.popup,
        celebrated: celebrated ?? this.celebrated,
      );

  @override
  bool operator ==(Object other) =>
      other is TodoMilestoneSettings &&
      other.popup == popup &&
      setEquals(other.celebrated, celebrated);

  @override
  int get hashCode => Object.hash(popup, Object.hashAllUnordered(celebrated));
}
