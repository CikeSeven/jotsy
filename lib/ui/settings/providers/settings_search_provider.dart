import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/app_service.dart';
import '../models/settings_search_preferences.dart';

/// 设置搜索页的本机偏好（最近搜索），见 [SettingsSearchPreferences]。
///
/// autoDispose：离开搜索页即释放，下次打开从 `SettingsService` 重新读取；
/// 设置服务未就绪时按默认值工作，改动仅留在内存。
final settingsSearchPreferencesProvider =
    NotifierProvider.autoDispose<
      SettingsSearchPreferencesNotifier,
      SettingsSearchPreferences
    >(SettingsSearchPreferencesNotifier.new);

class SettingsSearchPreferencesNotifier
    extends Notifier<SettingsSearchPreferences> {
  @override
  SettingsSearchPreferences build() {
    final settings = ref.watch(settingsServiceProvider).asData?.value;
    return SettingsSearchPreferences.decode(
      settings?.settingsSearchPreferencesRaw,
    );
  }

  void remember(String keyword) => _update(state.remember(keyword));

  void forget(String keyword) => _update(state.forget(keyword));

  void clearRecent() => _update(state.clearRecent());

  void _update(SettingsSearchPreferences next) {
    if (next == state) return;
    state = next;
    final settings = ref.read(settingsServiceProvider).asData?.value;
    if (settings != null) {
      unawaited(settings.setSettingsSearchPreferencesRaw(next.encode()));
    }
  }
}
