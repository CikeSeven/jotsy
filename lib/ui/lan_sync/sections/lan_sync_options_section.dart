import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../core/services/app_platform.dart';
import '../../app_surface/widgets/app_card_surface.dart';
import '../../settings/widgets/settings_card_group.dart';
import '../../settings/widgets/settings_nav_tile.dart';
import '../../settings/widgets/settings_option_tiles.dart';
import '../../settings/widgets/settings_reveal.dart';
import '../widgets/lan_sync_section_header.dart';

/// “同步选项”分组：自动同步、后台同步（Android 开启时展开电池优化与后台权限入口）、
/// 同步设置。
class LanSyncOptionsSection extends StatelessWidget {
  const LanSyncOptionsSection({
    super.key,
    required this.autoSync,
    required this.backgroundSync,
    required this.syncSettings,
    required this.onAutoSyncChanged,
    required this.onBackgroundSyncChanged,
    required this.onSyncSettingsChanged,
    this.ignoringBatteryOptimizations,
    this.onRequestBatteryOptimization,
    this.onOpenAutoStartSettings,
  });

  final bool autoSync;
  final bool backgroundSync;
  final bool syncSettings;
  final ValueChanged<bool> onAutoSyncChanged;
  final ValueChanged<bool> onBackgroundSyncChanged;
  final ValueChanged<bool> onSyncSettingsChanged;

  /// Android：是否已忽略电池优化；非 Android 或尚未读取完成时为 null。
  final bool? ignoringBatteryOptimizations;
  final VoidCallback? onRequestBatteryOptimization;
  final VoidCallback? onOpenAutoStartSettings;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final isAndroid = AppPlatform.isAndroid;
    final ignoringBattery = ignoringBatteryOptimizations;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        LanSyncSectionHeader(title: l10n.lanSyncSectionOptions),
        AppCardSurface(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (AppPlatform.supportsLanSyncDiscovery) ...[
                SettingsSwitchTile(
                  title: l10n.lanSyncAutoSync,
                  subtitle: l10n.lanSyncAutoSyncSubtitle,
                  value: autoSync,
                  onChanged: onAutoSyncChanged,
                ),
                const SettingsCardGroupDivider(),
              ],
              if (AppPlatform.supportsLanSyncBackground) ...[
                SettingsSwitchTile(
                  title: l10n.lanSyncBackgroundSync,
                  subtitle: isAndroid
                      ? l10n.lanSyncBackgroundSyncAndroidSubtitle
                      : l10n.lanSyncBackgroundSyncDesktopSubtitle,
                  value: backgroundSync,
                  onChanged: onBackgroundSyncChanged,
                ),
                if (isAndroid)
                  SettingsReveal(
                    visible: backgroundSync,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        const SettingsCardGroupDivider(),
                        SettingsNavTile(
                          icon: FontAwesomeIcons.bolt,
                          title: l10n.lanSyncBatteryTitle,
                          value: ignoringBattery == null
                              ? null
                              : ignoringBattery
                              ? l10n.lanSyncBatteryUnrestricted
                              : l10n.lanSyncBatteryRestricted,
                          subtitle: ignoringBattery == false
                              ? l10n.lanSyncBatterySubtitle
                              : null,
                          subtitleColor: scheme.error,
                          onTap: onRequestBatteryOptimization,
                        ),
                        const SettingsCardGroupDivider(),
                        SettingsNavTile(
                          icon: FontAwesomeIcons.shieldHalved,
                          title: l10n.lanSyncAutoStartTitle,
                          subtitle: l10n.lanSyncAutoStartSubtitle,
                          onTap: onOpenAutoStartSettings,
                        ),
                      ],
                    ),
                  ),
                const SettingsCardGroupDivider(),
              ],
              SettingsSwitchTile(
                title: l10n.lanSyncSyncSettings,
                subtitle: l10n.lanSyncSyncSettingsSubtitle,
                value: syncSettings,
                onChanged: onSyncSettingsChanged,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
