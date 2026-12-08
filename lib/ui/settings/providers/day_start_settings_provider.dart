// 跨日分界设置的 Riverpod provider 与日记侧“逻辑今天”时钟。
//
// 输入：`SettingsService.dayStartSettingsRawNotifier` 与系统时钟；
// 输出：[dayStartSettingsProvider]、[diaryDayBoundaryProvider]、
// [todoDayBoundaryProvider] 与跨分界点自动翻天的 [diaryTodayProvider]。
// 副作用：仅在 [DiaryTodayNotifier] 维护一个到下一次翻天时刻的一次性 Timer，
// 销毁时取消。

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/app_service.dart';
import '../../../core/services/day_start_settings.dart';
import '../../../core/services/settings_service.dart';

/// 跨日分界的完整设置（默认 00:00，即关闭）。
final dayStartSettingsProvider =
    NotifierProvider<DayStartSettingsNotifier, DayStartSettings>(
      DayStartSettingsNotifier.new,
    );

class DayStartSettingsNotifier extends Notifier<DayStartSettings> {
  @override
  DayStartSettings build() {
    final settings = ref.watch(settingsServiceProvider).asData?.value;
    if (settings == null) return DayStartSettings.defaults;
    final rawNotifier = settings.dayStartSettingsRawNotifier;
    void listener() {
      final next = DayStartSettings.decode(rawNotifier.value);
      if (next != state) state = next;
    }

    rawNotifier.addListener(listener);
    ref.onDispose(() => rawNotifier.removeListener(listener));
    return DayStartSettings.decode(rawNotifier.value);
  }
}

/// 日记生态实际生效的跨日分界（未勾选日记范围或设为 00:00 时为 `DayBoundary.midnight`）。
final diaryDayBoundaryProvider = Provider<DayBoundary>((Ref ref) {
  return ref.watch(dayStartSettingsProvider).diaryBoundary;
});

/// 待办 / 打卡 / 专注实际生效的跨日分界（未勾选待办范围或设为 00:00 时为 `DayBoundary.midnight`）。
final todoDayBoundaryProvider = Provider<DayBoundary>((Ref ref) {
  return ref.watch(dayStartSettingsProvider).todoBoundary;
});

/// 取当前时刻的函数（测试可覆盖它以模拟凌晨跨日时刻）。
final diaryNowProvider = Provider<DateTime Function()>(
  (Ref ref) => DateTime.now,
);

/// 日记生态的“逻辑今天”（本地零点）：在到达下一次分界整点时自动翻天，回到
/// 前台时经 [DiaryTodayNotifier.refresh] 校准。
final diaryTodayProvider = NotifierProvider<DiaryTodayNotifier, DateTime>(
  DiaryTodayNotifier.new,
);

class DiaryTodayNotifier extends Notifier<DateTime> {
  Timer? _rollover;

  @override
  DateTime build() {
    final boundary = ref.watch(diaryDayBoundaryProvider);
    final now = ref.watch(diaryNowProvider)();
    ref.onDispose(() => _rollover?.cancel());
    _scheduleAfter(now, boundary);
    return boundary.dayOf(now);
  }

  /// 按当前时刻与分界配置重算“逻辑今天”（未变时不通知），并重排下一次翻天。
  void refresh() {
    final boundary = ref.read(diaryDayBoundaryProvider);
    final now = ref.read(diaryNowProvider)();
    final today = boundary.dayOf(now);
    if (today != state) state = today;
    _scheduleAfter(now, boundary);
  }

  void _scheduleAfter(DateTime now, DayBoundary boundary) {
    _rollover?.cancel();
    final next = boundary.nextRolloverAfter(now);
    // 多等 1 秒：避开系统计时器提前几毫秒唤醒落在分界点之前。
    _rollover = Timer(
      next.difference(now) + const Duration(seconds: 1),
      refresh,
    );
  }
}

/// 持久化跨日分界设置；全为默认时移除该键。
Future<void> saveDayStartSettings(
  SettingsService settings,
  DayStartSettings value,
) => settings.setDayStartSettingsRaw(value.encode());
