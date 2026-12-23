import 'package:flutter/material.dart';

import '../../../core/services/settings_service.dart';
import '../../../l10n/app_localizations.dart';
import '../models/settings_spotlight_ids.dart';
import '../widgets/settings_card_group.dart';
import '../widgets/settings_option_tiles.dart';
import '../widgets/settings_spotlight.dart';
import '../widgets/style_editor/style_editor_common.dart';

/// 外观页和导航栏样式页修改同一个本机偏好，开关不写入导航栏样式。
class SettingsIosLiquidGlassTile extends StatelessWidget {
  const SettingsIosLiquidGlassTile({super.key, required this.settings});

  final SettingsService settings;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return SettingsCardGroup(
      children: [
        SettingsSpotlightTarget(
          id: SettingsSpotlightIds.appearanceIosLiquidGlass,
          child: ValueListenableBuilder<bool>(
            valueListenable: settings.iosLiquidGlassEnabledNotifier,
            builder: (context, enabled, _) => SettingsSwitchTile(
              title: l10n.settingsIosLiquidGlass,
              subtitle: l10n.settingsIosLiquidGlassHint,
              value: enabled,
              onChanged: (value) async {
                try {
                  await settings.setIosLiquidGlassEnabled(value);
                } catch (_) {
                  if (context.mounted) {
                    showStyleEditorMessage(
                      context,
                      l10n.settingsIosLiquidGlassSaveFailed,
                    );
                  }
                }
              },
            ),
          ),
        ),
      ],
    );
  }
}
