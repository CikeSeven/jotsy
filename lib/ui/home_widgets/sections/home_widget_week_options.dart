import 'package:flutter/material.dart';

import '../../../core/services/home_widgets/home_widget_content.dart';
import '../../../l10n/app_localizations.dart';
import '../../settings/widgets/settings_card_group.dart';
import '../../settings/widgets/settings_option_tiles.dart';

/// 本周小组件的内容选项：每天的心情脸与 4×2 每日字数胶囊柱。
class HomeWidgetWeekOptions extends StatelessWidget {
  const HomeWidgetWeekOptions({
    super.key,
    required this.content,
    required this.onChanged,
  });

  final WeekContent content;
  final ValueChanged<WeekContent> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: <Widget>[
        SettingsCardGroup(
          children: <Widget>[
            SettingsSwitchTile(
              title: l10n.homeWidgetMoodCalendarMoods,
              value: content.showMoods,
              onChanged: (bool value) =>
                  onChanged(content.copyWith(showMoods: value)),
            ),
            SettingsSwitchTile(
              title: l10n.homeWidgetWeekShowWords,
              value: content.showWords,
              onChanged: (bool value) =>
                  onChanged(content.copyWith(showWords: value)),
            ),
          ],
        ),
      ],
    );
  }
}
