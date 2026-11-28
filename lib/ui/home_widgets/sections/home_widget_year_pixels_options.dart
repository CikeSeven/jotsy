import 'package:flutter/material.dart';

import '../../../core/services/home_widgets/home_widget_content.dart';
import '../../../l10n/app_localizations.dart';
import '../../settings/widgets/settings_card_group.dart';
import '../../settings/widgets/settings_option_tiles.dart';

/// 心情年历的内容选项：顶栏图例与 4×4 底部年度统计。
class HomeWidgetYearPixelsOptions extends StatelessWidget {
  const HomeWidgetYearPixelsOptions({
    super.key,
    required this.content,
    required this.onChanged,
  });

  final YearPixelsContent content;
  final ValueChanged<YearPixelsContent> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: <Widget>[
        SettingsCardGroup(
          children: <Widget>[
            SettingsSwitchTile(
              title: l10n.homeWidgetYearPixelsShowLegend,
              value: content.showLegend,
              onChanged: (bool value) =>
                  onChanged(content.copyWith(showLegend: value)),
            ),
            SettingsSwitchTile(
              title: l10n.homeWidgetYearPixelsShowSummary,
              value: content.showSummary,
              onChanged: (bool value) =>
                  onChanged(content.copyWith(showSummary: value)),
            ),
          ],
        ),
      ],
    );
  }
}
