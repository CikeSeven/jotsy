import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../diaries/models/diary_card_style/diary_card_style.dart';
import '../../../widgets/expressive_button_group.dart';
import '../../widgets/settings_option_tiles.dart';

/// 时间线样式设置页共用的分段单选行（基于 `SettingsChoiceTile` + `ExpressiveButtonGroup`）。
class TimelineChoiceTile<T> extends StatelessWidget {
  const TimelineChoiceTile({
    super.key,
    required this.title,
    this.subtitle,
    this.nested = false,
    required this.value,
    required this.choices,
    required this.onChanged,
    this.minSegmentWidth = 64,
    this.segmentPadding,
  });

  final String title;
  final String? subtitle;
  final bool nested;
  final T value;
  final List<(T, String)> choices;
  final ValueChanged<T> onChanged;
  final double minSegmentWidth;
  final EdgeInsetsGeometry? segmentPadding;

  @override
  Widget build(BuildContext context) {
    return SettingsChoiceTile(
      title: title,
      subtitle: subtitle,
      nested: nested,
      child: ExpressiveButtonGroup<T>(
        minSegmentWidth: minSegmentWidth,
        segmentPadding: segmentPadding,
        segments: <ButtonSegment<T>>[
          for (final (v, label) in choices)
            ButtonSegment<T>(value: v, label: Text(label)),
        ],
        selected: <T>{value},
        onSelectionChanged: (Set<T> next) => onChanged(next.single),
      ),
    );
  }
}

/// 时间线样式设置页共用的步进器 + “全文 / 全部”切换胶囊行（对应设计稿 `step` 控件）。
class TimelineStepperTile extends StatelessWidget {
  const TimelineStepperTile({
    super.key,
    required this.title,
    this.subtitle,
    required this.value,
    required this.defaultValue,
    required this.min,
    required this.max,
    required this.valueText,
    required this.allLabel,
    required this.onChanged,
  });

  final String title;
  final String? subtitle;
  final int value;
  final int defaultValue;
  final int min;
  final int max;
  final String Function(int value) valueText;
  final String allLabel;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isAll = value == DiaryTimelineStyle.allValue;
    final decEnabled = isAll || value > min;
    final incEnabled = !isAll;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      title,
                      style:
                          theme.listTileTheme.titleTextStyle ??
                          theme.textTheme.bodyLarge,
                    ),
                    if (subtitle != null) ...<Widget>[
                      const SizedBox(height: 2),
                      Text(
                        subtitle!,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  _StepIconButton(
                    icon: FontAwesomeIcons.minus,
                    enabled: decEnabled,
                    onTap: () =>
                        onChanged(isAll ? max : (value - 1).clamp(min, max)),
                  ),
                  SizedBox(
                    width: 62,
                    child: Text(
                      isAll ? allLabel : valueText(value),
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: colorScheme.onSurface,
                        fontFeatures: const <FontFeature>[
                          FontFeature.tabularFigures(),
                        ],
                      ),
                    ),
                  ),
                  _StepIconButton(
                    icon: FontAwesomeIcons.plus,
                    enabled: incEnabled,
                    onTap: () => onChanged(
                      value >= max ? DiaryTimelineStyle.allValue : value + 1,
                    ),
                  ),
                  const SizedBox(width: 6),
                  ChoiceChip(
                    label: Text(allLabel),
                    selected: isAll,
                    showCheckmark: false,
                    visualDensity: VisualDensity.compact,
                    onSelected: (_) => onChanged(
                      isAll
                          ? (defaultValue == DiaryTimelineStyle.allValue
                                ? max
                                : defaultValue)
                          : DiaryTimelineStyle.allValue,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _StepIconButton extends StatelessWidget {
  const _StepIconButton({
    required this.icon,
    required this.enabled,
    required this.onTap,
  });

  final FaIconData icon;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Material(
      color: enabled
          ? colorScheme.surfaceContainerHigh
          : colorScheme.surfaceContainerLow,
      shape: const CircleBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: enabled ? onTap : null,
        child: SizedBox(
          width: 32,
          height: 32,
          child: Center(
            child: FaIcon(
              icon,
              size: 11,
              color: enabled
                  ? colorScheme.onSurface
                  : colorScheme.onSurface.withValues(alpha: 0.32),
            ),
          ),
        ),
      ),
    );
  }
}

/// 时间线“内容 → 信息”的多选胶囊组。
class TimelineFilterChipsTile extends StatelessWidget {
  const TimelineFilterChipsTile({
    super.key,
    required this.title,
    required this.items,
  });

  final String title;
  final List<({String label, bool selected, ValueChanged<bool> onSelected})>
  items;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            title,
            style:
                theme.listTileTheme.titleTextStyle ?? theme.textTheme.bodyLarge,
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              for (final item in items)
                FilterChip(
                  label: Text(item.label),
                  selected: item.selected,
                  onSelected: item.onSelected,
                  visualDensity: VisualDensity.compact,
                ),
            ],
          ),
        ],
      ),
    );
  }
}
