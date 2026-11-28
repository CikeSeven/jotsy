import 'package:flutter/material.dart';

import '../../../core/services/home_widgets/home_widget_content.dart';
import '../../../l10n/app_localizations.dart';
import '../../settings/widgets/settings_card_group.dart';
import '../../settings/widgets/settings_option_tiles.dart';
import '../../widgets/expressive_button_group.dart';

/// 时光进度小组件的内容选项：2×2 与 4×1 小尺寸聚焦哪一个时间维度（4×2 固定四条并排）。
class HomeWidgetTimeProgressOptions extends StatelessWidget {
  const HomeWidgetTimeProgressOptions({
    super.key,
    required this.content,
    required this.onChanged,
  });

  final TimeProgressContent content;
  final ValueChanged<TimeProgressContent> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: <Widget>[
        SettingsCardGroup(
          children: <Widget>[
            SettingsChoiceTile(
              title: l10n.homeWidgetTimePeriod,
              child: ExpressiveButtonGroup<TimeProgressPeriod>(
                minSegmentWidth: 68,
                segments: <ButtonSegment<TimeProgressPeriod>>[
                  ButtonSegment(
                    value: TimeProgressPeriod.day,
                    label: Text(l10n.homeWidgetTimeDay),
                  ),
                  ButtonSegment(
                    value: TimeProgressPeriod.week,
                    label: Text(l10n.homeWidgetTimeWeek),
                  ),
                  ButtonSegment(
                    value: TimeProgressPeriod.month,
                    label: Text(l10n.homeWidgetTimeMonth),
                  ),
                  ButtonSegment(
                    value: TimeProgressPeriod.year,
                    label: Text(l10n.homeWidgetTimeYear),
                  ),
                ],
                selected: <TimeProgressPeriod>{content.period},
                onSelectionChanged: (Set<TimeProgressPeriod> value) =>
                    onChanged(content.copyWith(period: value.first)),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
