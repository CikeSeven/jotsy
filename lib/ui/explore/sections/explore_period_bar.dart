import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../app/theme/expressive_motion.dart';
import '../../app_surface/widgets/app_glass_field.dart';
import '../../widgets/day_boundary_scope.dart';
import '../../widgets/expressive_button_group.dart';
import '../models/explore_period.dart';
import '../viewmodels/explore_labels.dart';

/// 探索页顶部的统计范围条：本周 / 本月 / 今年 / 全部 + 手动选择日期范围按钮。
///
/// 只影响跟随统计范围的卡片（数据看板、标签、写作习惯、心情分布、足迹、
/// 天气），选中即保存。处于手动范围时按钮高亮为实心主色，并在下方平滑展开
/// 当前日期区间摘要条（点按可重新选择，点右侧清除回到“全部”）。
class ExplorePeriodBar extends StatelessWidget {
  const ExplorePeriodBar({
    super.key,
    required this.period,
    required this.onChanged,
    this.customRange,
    this.onPickCustomRange,
    this.now,
  });

  final ExplorePeriod period;
  final ExploreDateRange? customRange;
  final ValueChanged<ExplorePeriod>? onChanged;
  final VoidCallback? onPickCustomRange;

  /// 格式化自定义区间时判断“是否今年”的基准时刻；null 时取当前逻辑今天。
  final DateTime? now;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final isCustom = period == ExplorePeriod.custom && customRange != null;
    final referenceDay = DiaryDayBoundaryScope.of(
      context,
    ).dayOf(now ?? DateTime.now());
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: ExpressiveButtonGroup<ExplorePeriod>(
                // 留出右侧 48dp 日历按钮后，360dp 手机的设置页卡片里（约 240dp）
                // 仍能稳稳横排，不无故折成纵向堆叠。
                minSegmentWidth: 56,
                segmentPadding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 12,
                ),
                allowEmpty: true,
                segments: <ButtonSegment<ExplorePeriod>>[
                  for (final value in explorePresetPeriods)
                    ButtonSegment<ExplorePeriod>(
                      value: value,
                      // 长标签（This month / За всё время）整体缩小、不折行。
                      label: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          ExploreLabels.period(l10n, value),
                          maxLines: 1,
                        ),
                      ),
                    ),
                ],
                selected: isCustom
                    ? const <ExplorePeriod>{}
                    : <ExplorePeriod>{period},
                onSelectionChanged: onChanged == null
                    ? null
                    : (Set<ExplorePeriod> next) => onChanged!(next.single),
              ),
            ),
            const SizedBox(width: 8),
            _CustomRangeButton(
              selected: isCustom,
              tooltip: l10n.explorePeriodCustomPick,
              onPressed: onPickCustomRange,
            ),
          ],
        ),
        AnimatedSize(
          duration: ExpressiveMotion.durationNonZero(
            context,
            ExpressiveMotion.medium,
          ),
          curve: ExpressiveMotion.effects,
          alignment: Alignment.topCenter,
          child: isCustom
              ? Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: _CustomRangeBanner(
                    label: ExploreLabels.customRangeSummary(
                      l10n,
                      customRange!,
                      now: referenceDay,
                    ),
                    onTap: onPickCustomRange,
                    onClear: onChanged == null
                        ? null
                        : () => onChanged!(ExplorePeriod.all),
                  ),
                )
              : const SizedBox(width: double.infinity),
        ),
      ],
    );
  }
}

/// 范围条右侧的日期选择图标按钮：与左侧按钮组等高（48dp）并共用材质规则。
class _CustomRangeButton extends StatelessWidget {
  const _CustomRangeButton({
    required this.selected,
    required this.tooltip,
    required this.onPressed,
  });

  final bool selected;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    const icon = FaIcon(FontAwesomeIcons.calendarDays, size: 16);
    if (selected) {
      return Semantics(
        selected: true,
        child: IconButton.filled(
          key: const ValueKey<String>('explore_period_custom_button'),
          tooltip: tooltip,
          onPressed: onPressed,
          style: IconButton.styleFrom(
            minimumSize: const Size(48, 48),
            backgroundColor: colors.primary,
            foregroundColor: colors.onPrimary,
          ),
          icon: icon,
        ),
      );
    }
    final baseStyle = ButtonStyle(
      minimumSize: const WidgetStatePropertyAll<Size>(Size(48, 48)),
      backgroundColor: WidgetStateProperty.resolveWith(
        (Set<WidgetState> states) => states.contains(WidgetState.disabled)
            ? null
            : colors.surfaceContainerHighest,
      ),
      foregroundColor: WidgetStateProperty.resolveWith(
        (Set<WidgetState> states) =>
            states.contains(WidgetState.disabled) ? null : colors.onSurface,
      ),
    );
    // 玻璃模式下由 AppGlassField.tonalButtonStyle 优先提供半透明底色与描边，
    // 经典模式下回落到与左侧未选中段落一致的凹槽底色。
    final style =
        AppGlassField.tonalButtonStyle(context)?.merge(baseStyle) ?? baseStyle;
    return Semantics(
      selected: false,
      child: IconButton.filledTonal(
        key: const ValueKey<String>('explore_period_custom_button'),
        tooltip: tooltip,
        onPressed: onPressed,
        style: style,
        icon: icon,
      ),
    );
  }
}

/// 选中自定义范围时在范围条下方展开的紧凑日期区间条：点按主体可重新选日期，
/// 点右侧清除回到“全部”。玻璃模式下与按钮组共用无模糊半透明底色。
class _CustomRangeBanner extends StatelessWidget {
  const _CustomRangeBanner({
    required this.label,
    required this.onTap,
    required this.onClear,
  });

  final String label;
  final VoidCallback? onTap;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final glassField = AppGlassField.of(context);
    final fill = glassField?.fill ?? colors.surfaceContainerHighest;
    final border = glassField != null
        ? (glassField.border ?? BorderSide.none)
        : BorderSide(color: colors.outlineVariant.withValues(alpha: 0.45));
    return Material(
      color: fill,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: border,
      ),
      clipBehavior: Clip.antiAlias,
      child: Row(
        children: <Widget>[
          Expanded(
            child: InkWell(
              key: const ValueKey<String>('explore_period_custom_banner'),
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(14, 10, 8, 10),
                child: Row(
                  children: <Widget>[
                    FaIcon(
                      FontAwesomeIcons.calendarDays,
                      size: 13,
                      color: colors.primary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: colors.onSurface,
                          fontWeight: FontWeight.w600,
                          fontFeatures: const <FontFeature>[
                            FontFeature.tabularFigures(),
                          ],
                        ),
                      ),
                    ),
                    if (onTap != null) ...<Widget>[
                      const SizedBox(width: 6),
                      FaIcon(
                        FontAwesomeIcons.pen,
                        size: 11,
                        color: colors.onSurfaceVariant,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          if (onClear != null)
            IconButton(
              key: const ValueKey<String>('explore_period_custom_clear'),
              tooltip: l10n.explorePeriodCustomClear,
              onPressed: onClear,
              visualDensity: VisualDensity.compact,
              icon: FaIcon(
                FontAwesomeIcons.xmark,
                size: 14,
                color: colors.onSurfaceVariant,
              ),
            ),
        ],
      ),
    );
  }
}
