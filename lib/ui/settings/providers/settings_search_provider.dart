import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/app_service.dart';
import '../../../l10n/app_localizations.dart';
import '../controllers/app_update_controller.dart';
import '../controllers/settings_search_catalog.dart';
import '../models/settings_search_entry.dart';
import '../models/settings_search_preferences.dart';
import 'app_features_provider.dart';
import 'ios_liquid_glass_provider.dart';

/// 列表与键盘导航共用目录。原生能力可能晚于首次搜索返回；关闭偏好不能隐藏入口。
final settingsSearchCatalogProvider = Provider.autoDispose
    .family<List<SettingsSearchEntry>, AppLocalizations>((ref, l10n) {
      return buildSettingsSearchCatalog(
        l10n: l10n,
        features: ref.watch(appFeaturesProvider),
        platform: SettingsSearchPlatformCaps.current(
          supportsIosLiquidGlass: ref.watch(iosLiquidGlassSupportedProvider),
          supportsPackageUpdates: ref.watch(
            appUpdateControllerProvider.select(
              (state) => state.supportsPackageUpdates,
            ),
          ),
        ),
      );
    });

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
