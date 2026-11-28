import 'package:flutter/material.dart';

import '../../../core/services/home_widgets/home_widget_content.dart';
import '../../../l10n/app_localizations.dart';
import '../../settings/widgets/settings_card_group.dart';
import '../../settings/widgets/settings_option_tiles.dart';

/// 专注小组件的内容选项：每日专注目标（分钟）与 4×2 今天的专注记录列表。
class HomeWidgetFocusOptions extends StatelessWidget {
  const HomeWidgetFocusOptions({
    super.key,
    required this.content,
    required this.onChanged,
    required this.onPreviewChanged,
    required this.onCommit,
  });

  final FocusContent content;
  final ValueChanged<FocusContent> onChanged;
  final ValueChanged<FocusContent> onPreviewChanged;
  final VoidCallback onCommit;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: <Widget>[
        SettingsCardGroup(
          children: <Widget>[
            SettingsSliderTile(
              title: l10n.homeWidgetFocusDailyGoal,
              value: content.dailyGoalMinutes.toDouble().clamp(30, 300),
              min: 30,
              max: 300,
              divisions: 18,
              valueLabel: (double value) =>
                  l10n.homeWidgetFocusMinutesShort(value.round()),
              onChanged: (double value) => onPreviewChanged(
                content.copyWith(dailyGoalMinutes: value.round()),
              ),
              onChangeEnd: (_) => onCommit(),
            ),
            SettingsSwitchTile(
              title: l10n.homeWidgetFocusShowSessions,
              value: content.showSessions,
              onChanged: (bool value) =>
                  onChanged(content.copyWith(showSessions: value)),
            ),
          ],
        ),
      ],
    );
  }
}
