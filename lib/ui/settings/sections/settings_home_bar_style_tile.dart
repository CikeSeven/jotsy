import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../core/services/settings_service.dart';
import '../../../l10n/app_localizations.dart';
import '../../home/models/home_bar_style/home_bar_settings.dart';
import '../pages/home_bar_style_page.dart';
import '../providers/ios_liquid_glass_provider.dart';
import 'home_bar_style/home_bar_style_labels.dart';

/// 外观页“页面样式”组里的“导航栏样式”入口。
///
/// 副标题显示当前外观的名字：内置预设名、我的样式名或“材质（自定义）”，
/// 跟随 raw notifier 实时更新（从样式页返回、恢复备份后都会刷新）。
class SettingsHomeBarStyleTile extends ConsumerWidget {
  const SettingsHomeBarStyleTile({
    super.key,
    required this.settingsAsync,
    this.showCurrentLabel = true,
  });

  final AsyncValue<SettingsService> settingsAsync;
  final bool showCurrentLabel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final native = ref.watch(iosLiquidGlassEnabledProvider);
    const padding = EdgeInsets.symmetric(horizontal: 16, vertical: 4);
    return settingsAsync.when(
      data: (SettingsService settings) => ValueListenableBuilder<String?>(
        valueListenable: settings.homeBarStyleRawNotifier,
        builder: (BuildContext context, String? raw, Widget? child) {
          final name = native
              ? l10n.settingsIosLiquidGlass
              : homeBarStyleDisplayName(l10n, HomeBarSettings.decode(raw));
          return ListTile(
            contentPadding: padding,
            title: Text(l10n.homeBarStyleTitle),
            subtitle: Text(
              showCurrentLabel ? l10n.homeBarStyleEntrySubtitle(name) : name,
            ),
            trailing: const FaIcon(FontAwesomeIcons.angleRight, size: 14),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (BuildContext context) =>
                    HomeBarStylePage(settingsService: settings),
              ),
            ),
          );
        },
      ),
      loading: () => ListTile(
        enabled: false,
        contentPadding: padding,
        title: Text(l10n.homeBarStyleTitle),
      ),
      error: (Object error, StackTrace stackTrace) => ListTile(
        enabled: false,
        contentPadding: padding,
        title: Text(l10n.homeBarStyleTitle),
      ),
    );
  }
}
