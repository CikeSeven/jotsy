import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:meta/meta.dart';

/// 系统日历权限状态。
///
/// 显式区分 iOS 17+ / macOS 14+ 的「仅添加日程（writeOnly）」与 Android 的
/// 「永久拒绝（permanentlyDenied）」，让设置页能给出准确的系统引导。
enum SystemCalendarPermissionStatus {
  /// 已拥有完整读写权限，可正常列出日历、写入并差量更新 / 删除日程。
  granted,

  /// 尚未授权或单次拒绝（仍可弹出系统权限框）。
  denied,

  /// 已被永久拒绝（再次申请不会弹窗，需引导前往系统设置开启）。
  permanentlyDenied,

  /// 仅允许写入日程（iOS 17+ / macOS 14+ 的 Write-Only 权限）：无法查询与
  /// 清理已同步日程，需引导升级为「完全访问权限」。
  writeOnly,

  /// 受系统策略限制（家长控制 / MDM），应用无法自行申请。
  restricted,

  /// 当前运行平台不支持原生系统日历读写。
  unsupported;

  bool get isGranted => this == granted;

  /// 是否应直接跳转系统设置而不是再次请求弹窗。
  bool get needsSystemSettings =>
      this == permanentlyDenied || this == writeOnly;

  static SystemCalendarPermissionStatus parse(String? raw) {
    return switch (raw) {
      'granted' => granted,
      'denied' => denied,
      'permanentlyDenied' => permanentlyDenied,
      'writeOnly' => writeOnly,
      'restricted' => restricted,
      _ => unsupported,
    };
  }
}

/// 系统中一个可写日历账户的摘要信息。
@immutable
class SystemCalendarAccount {
  const SystemCalendarAccount({
    required this.id,
    required this.name,
    this.accountName = '',
    this.accountType = '',
    this.colorValue,
    this.isPrimary = false,
    this.isLocal = false,
    this.isAppOwned = false,
  });

  final String id;
  final String name;
  final String accountName;
  final String accountType;
  final int? colorValue;
  final bool isPrimary;
  final bool isLocal;

  /// 是否为 Jotsy 自己创建的专属日历。
  final bool isAppOwned;

  static SystemCalendarAccount? fromMap(Map<Object?, Object?>? map) {
    if (map == null) return null;
    final id = map['id']?.toString().trim();
    final name = map['name']?.toString().trim();
    if (id == null || id.isEmpty) return null;
    final colorRaw = map['colorValue'];
    return SystemCalendarAccount(
      id: id,
      name: (name == null || name.isEmpty) ? id : name,
      accountName: map['accountName']?.toString().trim() ?? '',
      accountType: map['accountType']?.toString().trim() ?? '',
      colorValue: colorRaw is int ? colorRaw : null,
      isPrimary: map['isPrimary'] == true,
      isLocal: map['isLocal'] == true,
      isAppOwned: map['isAppOwned'] == true,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is SystemCalendarAccount &&
      other.id == id &&
      other.name == name &&
      other.accountName == accountName &&
      other.accountType == accountType &&
      other.colorValue == colorValue &&
      other.isPrimary == isPrimary &&
      other.isLocal == isLocal &&
      other.isAppOwned == isAppOwned;

  @override
  int get hashCode => Object.hash(
    id,
    name,
    accountName,
    accountType,
    colorValue,
    isPrimary,
    isLocal,
    isAppOwned,
  );
}

/// 一条计划同步到系统日历的待办 / 打卡日程（所有时间均为本地时间，非全天事件，
/// 避免 Android / 国产 ROM 对 `ALL_DAY` 事件 UTC 午夜提醒偏移的兼容性问题）。
@immutable
class PlannedCalendarEvent {
  PlannedCalendarEvent({
    required this.syncKey,
    required this.todoId,
    required this.occurrence,
    required this.title,
    required this.notes,
    required this.startAt,
    required this.endAt,
    required List<int> alarmOffsetsMinutes,
    this.habit = false,
  }) : alarmOffsetsMinutes = List<int>.unmodifiable(alarmOffsetsMinutes),
       fingerprint = computeFingerprint(
         title: title,
         notes: notes,
         startAt: startAt,
         endAt: endAt,
         alarmOffsetsMinutes: alarmOffsetsMinutes,
       );

  /// 跨会话稳定唯一键（如 `todo:<id>:<YYYY-MM-DD>:due`）。
  final String syncKey;
  final String todoId;

  /// 对应的截止日或逻辑日 `YYYY-MM-DD`。
  final String occurrence;
  final String title;
  final String notes;
  final DateTime startAt;
  final DateTime endAt;

  /// 相对 [startAt] 的提前提醒分钟数（非负、升序去重，0 表示准时提醒）。
  final List<int> alarmOffsetsMinutes;
  final bool habit;

  /// 确定性内容指纹（SHA-256 前 16 位），用于差量对账跳过未变更日程。
  final String fingerprint;

  /// 该事件最晚一次提醒的触发时刻（用于保留 24 小时内刚触发过的日程）。
  DateTime get latestAlarmAt {
    if (alarmOffsetsMinutes.isEmpty) return startAt;
    // alarmOffsetsMinutes 升序排列，最小提前量对应最晚触发时刻。
    return startAt.subtract(Duration(minutes: alarmOffsetsMinutes.first));
  }

  Map<String, Object?> toMethodMap() => <String, Object?>{
    'syncKey': syncKey,
    'todoId': todoId,
    'occurrence': occurrence,
    'title': title,
    'notes': notes,
    'startAtMillis': startAt.millisecondsSinceEpoch,
    'endAtMillis': endAt.millisecondsSinceEpoch,
    'alarmOffsetsMinutes': alarmOffsetsMinutes,
    'habit': habit,
    'fingerprint': fingerprint,
  };

  static String computeFingerprint({
    required String title,
    required String notes,
    required DateTime startAt,
    required DateTime endAt,
    required List<int> alarmOffsetsMinutes,
  }) {
    final encoded = jsonEncode(<Object?>[
      title,
      notes,
      startAt.millisecondsSinceEpoch,
      endAt.millisecondsSinceEpoch,
      startAt.timeZoneOffset.inMinutes,
      alarmOffsetsMinutes,
    ]);
    return sha256.convert(utf8.encode(encoded)).toString().substring(0, 16);
  }

  @override
  bool operator ==(Object other) =>
      other is PlannedCalendarEvent &&
      other.syncKey == syncKey &&
      other.todoId == todoId &&
      other.occurrence == occurrence &&
      other.fingerprint == fingerprint &&
      other.habit == habit;

  @override
  int get hashCode =>
      Object.hash(syncKey, todoId, occurrence, fingerprint, habit);
}

/// 一次系统日历对账同步的执行摘要。
@immutable
class CalendarSyncResult {
  const CalendarSyncResult({
    required this.syncedCount,
    required this.createdCount,
    required this.updatedCount,
    required this.deletedCount,
    this.calendarId,
    this.calendarName,
  });

  static const CalendarSyncResult empty = CalendarSyncResult(
    syncedCount: 0,
    createdCount: 0,
    updatedCount: 0,
    deletedCount: 0,
  );

  final int syncedCount;
  final int createdCount;
  final int updatedCount;
  final int deletedCount;
  final String? calendarId;
  final String? calendarName;

  static CalendarSyncResult fromMap(Map<Object?, Object?>? map) {
    if (map == null) return empty;
    return CalendarSyncResult(
      syncedCount: (map['syncedCount'] as num?)?.toInt() ?? 0,
      createdCount: (map['createdCount'] as num?)?.toInt() ?? 0,
      updatedCount: (map['updatedCount'] as num?)?.toInt() ?? 0,
      deletedCount: (map['deletedCount'] as num?)?.toInt() ?? 0,
      calendarId: map['calendarId']?.toString(),
      calendarName: map['calendarName']?.toString(),
    );
  }
}

/// 系统本地日历的统一网关接口。
///
/// 生产实现为 [PluginTodoSystemCalendarGateway]（经原生 MethodChannel 接入
/// Android `CalendarContract` 与 iOS / macOS `EventKit`），测试替换为假实现。
abstract class TodoSystemCalendarGateway {
  Future<SystemCalendarPermissionStatus> checkPermission();

  Future<SystemCalendarPermissionStatus> requestPermission();

  /// 打开系统日历权限设置页（Android 应用详情 / iOS 应用设置 / macOS 隐私日历面板）。
  Future<bool> openCalendarSettings();

  /// 列出系统中所有可写日历（按主日历与可见性排序）。
  Future<List<SystemCalendarAccount>> listWritableCalendars();

  /// 在设备上创建一个 Jotsy 专属日历；若已存在则直接返回它。
  Future<SystemCalendarAccount?> createAppCalendar({
    required String displayName,
    required int colorValue,
  });

  /// 读取当前已由 Jotsy 同步至系统日历的事件 syncKey 集合（用于保留 24 小时内
  /// 刚触发过的日程）。
  Future<Set<String>> syncedKeys();

  /// 将期望的 [events] 差量同步到目标日历，清理不再需要的 Jotsy 托管日程。
  Future<CalendarSyncResult> reconcile({
    required List<PlannedCalendarEvent> events,
    required String? preferredCalendarId,
    required String appCalendarName,
    required int appCalendarColor,
    bool allowCreateFallbackCalendar = true,
  });

  /// 清除所有由 Jotsy 写入系统日历的托管日程（不影响用户的任何其他日程）。
  Future<int> clearAllManagedEvents();

  /// 后台快速清理某一条待办的指定次数的已同步日程（如通知按钮 / 桌面小组件完成）。
  Future<void> cancelOccurrence({required String todoId, String? occurrence});
}
