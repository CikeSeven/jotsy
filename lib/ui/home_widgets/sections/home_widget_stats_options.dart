import 'package:flutter/material.dart';

import '../../../core/services/home_widgets/home_widget_content.dart';
import '../../../l10n/app_localizations.dart';
import '../../settings/widgets/settings_card_group.dart';
import '../../settings/widgets/settings_option_tiles.dart';
import '../../widgets/expressive_button_group.dart';

/// 写作统计的内容选项：1×1–2×2 的主数字、是否显示热力图、热力图着色依据与 4×4 本月目标。
class HomeWidgetStatsOptions extends StatelessWidget {
  const HomeWidgetStatsOptions({
    super.key,
    required this.content,
    required this.onChanged,
    required this.onPreviewChanged,
    required this.onCommit,
  });

  final WritingStatsContent content;
  final ValueChanged<WritingStatsContent> onChanged;
  final ValueChanged<WritingStatsContent> onPreviewChanged;
  final VoidCallback onCommit;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 4, 10),
          child: Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              Text(
                l10n.homeWidgetStatsPrimaryMetric,
                style: theme.textTheme.titleSmall?.copyWith(
                  color: scheme.onSurface,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                l10n.homeWidgetStatsPrimaryMetricHint,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            for (final metric in WritingStatsMetric.values)
              ChoiceChip(
                label: Text(_metricLabel(l10n, metric)),
                selected: content.primaryMetric == metric,
                onSelected: (bool selected) {
                  if (!selected) return;
                  onChanged(content.copyWith(primaryMetric: metric));
                },
              ),
          ],
        ),
        const SizedBox(height: 16),
        SettingsCardGroup(
          children: <Widget>[
            SettingsSwitchTile(
              title: l10n.homeWidgetStatsShowHeatmap,
              subtitle: l10n.homeWidgetStatsShowHeatmapHint,
              value: content.showHeatmap,
              onChanged: (bool value) =>
                  onChanged(content.copyWith(showHeatmap: value)),
            ),
            if (content.showHeatmap)
              SettingsChoiceTile(
                title: l10n.exploreOptBasis,
                child: ExpressiveButtonGroup<WritingHeatBasis>(
                  minSegmentWidth: 72,
                  segments: <ButtonSegment<WritingHeatBasis>>[
                    ButtonSegment(
                      value: WritingHeatBasis.entries,
                      label: Text(l10n.exploreValEntries),
                    ),
                    ButtonSegment(
                      value: WritingHeatBasis.words,
                      label: Text(l10n.exploreValWords),
                    ),
                  ],
                  selected: <WritingHeatBasis>{content.basis},
                  onSelectionChanged: (Set<WritingHeatBasis> value) =>
                      onChanged(content.copyWith(basis: value.first)),
                ),
              ),
          ],
        ),
        const SizedBox(height: 16),
        SettingsCardGroup(
          children: <Widget>[
            SettingsSwitchTile(
              title: l10n.homeWidgetStatsMonthlyGoal,
              subtitle: l10n.homeWidgetStatsMonthlyGoalHint,
              value: content.monthlyGoal > 0,
              onChanged: (bool value) => onChanged(
                content.copyWith(
                  monthlyGoal: value
                      ? WritingStatsContent.defaultMonthlyGoal
                      : 0,
                ),
              ),
            ),
            if (content.monthlyGoal > 0)
              SettingsSliderTile(
                title: l10n.homeWidgetStatsMonthlyGoal,
                nested: true,
                value: content.monthlyGoal.toDouble().clamp(5, 60),
                min: 5,
                max: 60,
                divisions: 11,
                valueLabel: (double value) => '${value.round()}',
                onChanged: (double value) => onPreviewChanged(
                  content.copyWith(monthlyGoal: value.round()),
                ),
                onChangeEnd: (_) => onCommit(),
              ),
          ],
        ),
      ],
    );
  }
}

String _metricLabel(AppLocalizations l10n, WritingStatsMetric metric) =>
    switch (metric) {
      WritingStatsMetric.streak => l10n.homeWidgetStatsMetricStreak,
      WritingStatsMetric.writtenDays => l10n.homeWidgetStatsMetricWrittenDays,
      WritingStatsMetric.totalEntries => l10n.homeWidgetStatsMetricTotalEntries,
      WritingStatsMetric.totalWords => l10n.homeWidgetStatsMetricTotalWords,
      WritingStatsMetric.monthEntries => l10n.homeWidgetStatsMetricMonthEntries,
      WritingStatsMetric.monthWords => l10n.homeWidgetStatsMetricMonthWords,
      WritingStatsMetric.yearEntries => l10n.homeWidgetStatsMetricYearEntries,
    };
