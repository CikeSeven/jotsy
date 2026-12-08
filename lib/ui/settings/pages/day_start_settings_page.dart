// 设置 → 通用 → 新的一天开始时间二级页。
//
// 输入：`dayStartSettingsProvider`、`appFeaturesProvider` 与
// `settingsServiceProvider`；
// 输出 / 副作用：每次修改立即经 `saveDayStartSettings` 写入单个设置键
// `app.settings.day_start`，所有订阅该设置的模块（日记、日历、探索、待办、
// 小组件等）即时刷新。

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../app/theme/expressive_motion.dart';
import '../../../core/services/app_service.dart';
import '../../../core/services/day_start_settings.dart';
import '../../app_surface/models/app_surface_enums.dart';
import '../../app_surface/widgets/app_glass_field.dart';
import '../../app_surface/widgets/app_page_background.dart';
import '../../widgets/app_top_bar.dart';
import '../../widgets/expressive_button_group.dart';
import '../../widgets/form_width.dart';
import '../providers/app_features_provider.dart';
import '../providers/day_start_settings_provider.dart';
import '../widgets/settings_card_group.dart';
import '../widgets/settings_option_tiles.dart';
import '../widgets/settings_reveal.dart';

/// 新的一天开始时间（24–30 小时制）设置页。
class DayStartSettingsPage extends ConsumerWidget {
  const DayStartSettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final dayStart = ref.watch(dayStartSettingsProvider);
    final todosFeatureOn = ref.watch(
      appFeaturesProvider.select((features) => features.todos),
    );
    final settings = ref.watch(settingsServiceProvider).asData?.value;

    void write(DayStartSettings next) {
      if (settings == null) return;
      saveDayStartSettings(settings, next);
    }

    return AppPageBackground(
      area: AppBackgroundArea.settings,
      child: Builder(
        builder: (BuildContext context) => Scaffold(
          backgroundColor: AppPageBackdrop.pageColorOf(context),
          appBar: AppTopBar(
            contentMaxWidth: FormWidth.maxWidth,
            title: Text(l10n.settingsDayStartTitle),
            leading: IconButton(
              tooltip: l10n.commonBack,
              onPressed: () => Navigator.of(context).maybePop(),
              icon: const FaIcon(FontAwesomeIcons.angleLeft, size: 18),
            ),
          ),
          body: LayoutBuilder(
            builder: (BuildContext context, BoxConstraints constraints) {
              final side = FormWidth.extra(constraints.maxWidth);
              return ListView(
                padding: EdgeInsets.fromLTRB(
                  side,
                  12,
                  side,
                  24 + MediaQuery.paddingOf(context).bottom,
                ),
                children: <Widget>[
                  _DayStartPreviewCard(
                    dayStart: dayStart,
                    todosFeatureOn: todosFeatureOn,
                  ),
                  const SizedBox(height: 16),
                  SettingsCardGroup(
                    title: l10n.settingsDayStartHourGroup,
                    footer: l10n.settingsDayStartHourFooter,
                    children: <Widget>[
                      _DayStartHourSelector(
                        hour: dayStart.normalizedHour,
                        onSelected: settings == null
                            ? null
                            : (int hour) =>
                                  write(dayStart.copyWith(hour: hour)),
                      ),
                    ],
                  ),
                  SettingsReveal(
                    visible: dayStart.isCustom,
                    child: Padding(
                      padding: const EdgeInsets.only(top: 16),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          SettingsCardGroup(
                            title: l10n.settingsDayStartScopeGroup,
                            footer: l10n.settingsDayStartScopeFooter,
                            children: <Widget>[
                              SettingsSwitchTile(
                                title: l10n.settingsDayStartScopeDiaries,
                                subtitle:
                                    l10n.settingsDayStartScopeDiariesSubtitle,
                                value: dayStart.applyToDiaries,
                                onChanged: settings == null
                                    ? null
                                    : (bool value) => write(
                                        dayStart.copyWith(
                                          applyToDiaries: value,
                                        ),
                                      ),
                              ),
                              if (todosFeatureOn)
                                SettingsSwitchTile(
                                  title: l10n.settingsDayStartScopeTodos,
                                  subtitle:
                                      l10n.settingsDayStartScopeTodosSubtitle,
                                  value: dayStart.applyToTodos,
                                  onChanged: settings == null
                                      ? null
                                      : (bool value) => write(
                                          dayStart.copyWith(
                                            applyToTodos: value,
                                          ),
                                        ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 16),
                          SettingsCardGroup(
                            title: l10n.settingsDayStartTimeDisplayGroup,
                            children: <Widget>[
                              Padding(
                                padding: const EdgeInsets.all(16),
                                child: ExpressiveButtonGroup<DayStartTimeDisplay>(
                                  minSegmentWidth: 140,
                                  segments: <ButtonSegment<DayStartTimeDisplay>>[
                                    ButtonSegment<DayStartTimeDisplay>(
                                      value: DayStartTimeDisplay.extended24,
                                      label: Text(
                                        l10n.settingsDayStartTimeDisplayExtended,
                                      ),
                                    ),
                                    ButtonSegment<DayStartTimeDisplay>(
                                      value: DayStartTimeDisplay.nextDay,
                                      label: Text(
                                        l10n.settingsDayStartTimeDisplayNextDay,
                                      ),
                                    ),
                                  ],
                                  selected: <DayStartTimeDisplay>{
                                    dayStart.timeDisplay,
                                  },
                                  onSelectionChanged: settings == null
                                      ? null
                                      : (Set<DayStartTimeDisplay> selection) =>
                                            write(
                                              dayStart.copyWith(
                                                timeDisplay: selection.first,
                                              ),
                                            ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

/// 实时示例卡片：以固定的“12月9日 01:30”展示当前跨日分界与显示方式的效果。
class _DayStartPreviewCard extends StatelessWidget {
  const _DayStartPreviewCard({
    required this.dayStart,
    required this.todosFeatureOn,
  });

  final DayStartSettings dayStart;
  final bool todosFeatureOn;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final sampleInstant = DateTime(2026, 12, 9, 1, 30);
    final effectiveAny =
        dayStart.isCustom &&
        (dayStart.applyToDiaries || (todosFeatureOn && dayStart.applyToTodos));

    final String message;
    if (!dayStart.isCustom) {
      message = l10n.settingsDayStartPreviewMidnight;
    } else if (!effectiveAny) {
      message = l10n.settingsDayStartScopeNoneActive;
    } else {
      // 01:00 分界时 01:30 已进入新一天，改用 00:30 演示归入前一天；其余用 01:30。
      final isOneAm = dayStart.normalizedHour < 2;
      final previewInstant = isOneAm
          ? DateTime(2026, 12, 9, 0, 30)
          : sampleInstant;
      final rawTime = isOneAm ? '00:30' : '01:30';
      final previewBoundary = DayBoundary(
        startHour: dayStart.normalizedHour,
        timeDisplay: dayStart.timeDisplay,
      );
      final clock = l10n.formatClockTime(
        previewInstant,
        boundary: previewBoundary,
      );
      final dayText = l10n.formatMonthDay(
        previewBoundary.dayOf(previewInstant),
      );
      message = l10n.settingsDayStartPreviewShifted(
        rawTime,
        '$dayText · $clock',
      );
    }

    return SettingsCardGroup(
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Container(
                width: 36,
                height: 36,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: effectiveAny
                      ? colors.primaryContainer
                      : colors.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: FaIcon(
                  effectiveAny ? FontAwesomeIcons.moon : FontAwesomeIcons.clock,
                  size: 16,
                  color: effectiveAny
                      ? colors.onPrimaryContainer
                      : colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Text(
                          l10n.settingsDayStartPreviewTitle,
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: colors.primary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (dayStart.isCustom) ...<Widget>[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: colors.secondaryContainer,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              l10n.settingsDayStartExtendedHint(
                                24 + dayStart.normalizedHour,
                              ),
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: colors.onSecondaryContainer,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      message,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// 00:00–06:00 整点选择区：单行标签 + 整点胶囊网格，无需滚长列表。
class _DayStartHourSelector extends StatelessWidget {
  const _DayStartHourSelector({required this.hour, required this.onSelected});

  final int hour;
  final ValueChanged<int>? onSelected;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final glassField = AppGlassField.of(context);
    final summary = hour == 0
        ? l10n.settingsDayStartMidnightValue
        : '${_formatHour(hour)} · ${l10n.settingsDayStartExtendedHint(24 + hour)}';

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  l10n.settingsDayStartTitle,
                  style:
                      theme.listTileTheme.titleTextStyle ??
                      theme.textTheme.titleMedium,
                ),
              ),
              const SizedBox(width: 12),
              Text(
                summary,
                style: theme.textTheme.labelLarge?.copyWith(
                  color: colors.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              for (
                var h = DayStartSettings.minHour;
                h <= DayStartSettings.maxHour;
                h++
              )
                _HourChipButton(
                  label: _formatHour(h),
                  selected: h == hour,
                  glassField: glassField,
                  onPressed: onSelected == null ? null : () => onSelected!(h),
                ),
            ],
          ),
        ],
      ),
    );
  }

  static String _formatHour(int hour) =>
      '${hour.toString().padLeft(2, '0')}:00';
}

class _HourChipButton extends StatelessWidget {
  const _HourChipButton({
    required this.label,
    required this.selected,
    required this.glassField,
    required this.onPressed,
  });

  final String label;
  final bool selected;
  final AppGlassField? glassField;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final labelStyle = theme.textTheme.labelLarge?.copyWith(
      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
    );
    return Semantics(
      selected: selected,
      inMutuallyExclusiveGroup: true,
      child: FilledButton.tonal(
        onPressed: onPressed,
        style: ButtonStyle(
          animationDuration: ExpressiveMotion.duration(
            context,
            ExpressiveMotion.fast,
          ),
          minimumSize: const WidgetStatePropertyAll<Size>(Size(72, 42)),
          padding: const WidgetStatePropertyAll<EdgeInsetsGeometry>(
            EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          ),
          shape: WidgetStatePropertyAll<OutlinedBorder>(
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          ),
          backgroundColor: WidgetStateProperty.resolveWith<Color?>((states) {
            if (states.contains(WidgetState.disabled)) return null;
            return selected
                ? colors.primary
                : glassField?.fill ?? colors.surfaceContainerHighest;
          }),
          foregroundColor: WidgetStateProperty.resolveWith<Color?>((states) {
            if (states.contains(WidgetState.disabled)) return null;
            return selected ? colors.onPrimary : colors.onSurface;
          }),
          side: selected || glassField?.border == null
              ? null
              : WidgetStatePropertyAll<BorderSide?>(glassField!.border),
          textStyle: WidgetStatePropertyAll<TextStyle?>(labelStyle),
        ),
        child: Text(label),
      ),
    );
  }
}
