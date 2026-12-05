import 'package:flutter/material.dart';

import '../../../../l10n/app_localizations.dart';
import '../../../diaries/models/diary_card_style/diary_card_style.dart';
import '../../controllers/diary_card_style_editor_controller.dart';
import '../../widgets/settings_card_group.dart';
import '../../widgets/settings_option_tiles.dart';
import '../../widgets/style_editor/style_editor_common.dart';
import 'timeline_style_controls.dart';

/// 时间线样式“外观”标签页：卡片形态、圆角、卡片底色、疏密。
class TimelineStyleLookTab extends StatelessWidget {
  const TimelineStyleLookTab({super.key, required this.controller});

  final DiaryCardStyleEditorController controller;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final tl = controller.timelineStyle;
    final surface = controller.style.surface;

    return StyleEditorTabList(
      children: <Widget>[
        SettingsCardGroup(
          title: l10n.timelineStyleSectionCard,
          footer: l10n.timelineStyleCardInheritNote,
          children: <Widget>[
            TimelineChoiceTile<TimelineCardMaterial>(
              title: l10n.timelineStyleMaterial,
              subtitle: l10n.timelineStyleMaterialSub,
              value: tl.material,
              choices: <(TimelineCardMaterial, String)>[
                (TimelineCardMaterial.bubble, l10n.timelineStyleMaterialBubble),
                (TimelineCardMaterial.card, l10n.timelineStyleMaterialCard),
                (TimelineCardMaterial.flat, l10n.timelineStyleMaterialFlat),
              ],
              onChanged: (TimelineCardMaterial v) =>
                  controller.commitTimeline((s) => s.copyWith(material: v)),
            ),
            TimelineChoiceTile<double>(
              title: l10n.timelineStyleRadius,
              value: _nearestRadius(tl.radius),
              minSegmentWidth: 52,
              choices: const <(double, String)>[
                (12, '12'),
                (18, '18'),
                (22, '22'),
                (28, '28'),
              ],
              onChanged: (double v) =>
                  controller.commitTimeline((s) => s.copyWith(radius: v)),
            ),
            TimelineChoiceTile<TimelineCardTint>(
              title: l10n.timelineStyleTint,
              value: tl.tint,
              choices: <(TimelineCardTint, String)>[
                (TimelineCardTint.theme, l10n.timelineStyleTintTheme),
                (TimelineCardTint.mood, l10n.timelineStyleTintMood),
              ],
              onChanged: (TimelineCardTint v) =>
                  controller.commitTimeline((s) => s.copyWith(tint: v)),
            ),
            TimelineChoiceTile<TimelineDensity>(
              title: l10n.timelineStyleDensity,
              subtitle: l10n.timelineStyleDensitySub,
              value: tl.density,
              choices: <(TimelineDensity, String)>[
                (TimelineDensity.compact, l10n.timelineStyleDensityCompact),
                (TimelineDensity.standard, l10n.timelineStyleDensityStandard),
                (TimelineDensity.relaxed, l10n.timelineStyleDensityRelaxed),
              ],
              onChanged: (TimelineDensity v) =>
                  controller.commitTimeline((s) => s.copyWith(density: v)),
            ),
            SettingsSwitchTile(
              title: l10n.diaryCardStyleMaterialGlass,
              value: surface.isGlass,
              onChanged: (bool glass) => controller.commit(
                controller.style.copyWith(
                  surface: surface.copyWith(
                    material: glass
                        ? DiaryCardMaterial.glass
                        : DiaryCardMaterial.solid,
                    opacity: glass && surface.opacity >= 0.95
                        ? 0.55
                        : (!glass && surface.opacity <= 0.6
                              ? 1.0
                              : surface.opacity),
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  static double _nearestRadius(double value) {
    const stops = <double>[12, 18, 22, 28];
    var best = stops.first;
    var bestDiff = (value - best).abs();
    for (final s in stops.skip(1)) {
      final diff = (value - s).abs();
      if (diff < bestDiff) {
        bestDiff = diff;
        best = s;
      }
    }
    return best;
  }
}

/// 时间线样式“轨道与日期”标签页。
class TimelineStyleRailTab extends StatelessWidget {
  const TimelineStyleRailTab({super.key, required this.controller});

  final DiaryCardStyleEditorController controller;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final tl = controller.timelineStyle;

    return StyleEditorTabList(
      children: <Widget>[
        SettingsCardGroup(
          title: l10n.timelineStyleSectionRailNode,
          children: <Widget>[
            TimelineChoiceTile<TimelineRailStyle>(
              title: l10n.timelineStyleRail,
              value: tl.rail,
              choices: <(TimelineRailStyle, String)>[
                (TimelineRailStyle.solid, l10n.timelineStyleRailSolid),
                (TimelineRailStyle.dashed, l10n.timelineStyleRailDashed),
                (TimelineRailStyle.none, l10n.timelineStyleRailNone),
              ],
              onChanged: (TimelineRailStyle v) =>
                  controller.commitTimeline((s) => s.copyWith(rail: v)),
            ),
            SettingsSwitchTile(
              title: l10n.timelineStyleTodayRail,
              subtitle: l10n.timelineStyleTodayRailSub,
              value: tl.todayRail,
              onChanged: (bool v) =>
                  controller.commitTimeline((s) => s.copyWith(todayRail: v)),
            ),
            TimelineChoiceTile<TimelineNodeStyle>(
              title: l10n.timelineStyleNode,
              subtitle: l10n.timelineStyleNodeSub,
              value: tl.node,
              minSegmentWidth: 52,
              choices: <(TimelineNodeStyle, String)>[
                (TimelineNodeStyle.face, l10n.timelineStyleNodeFace),
                (TimelineNodeStyle.emoji, l10n.timelineStyleNodeEmoji),
                (TimelineNodeStyle.dot, l10n.timelineStyleNodeDot),
                (TimelineNodeStyle.time, l10n.timelineStyleNodeTime),
                (TimelineNodeStyle.thumb, l10n.timelineStyleNodeThumb),
              ],
              onChanged: (TimelineNodeStyle v) =>
                  controller.commitTimeline((s) => s.copyWith(node: v)),
            ),
            TimelineChoiceTile<TimelineNodeSize>(
              title: l10n.timelineStyleNodeSize,
              value: tl.nodeSize,
              minSegmentWidth: 56,
              choices: <(TimelineNodeSize, String)>[
                (TimelineNodeSize.s, l10n.timelineStyleSizeS),
                (TimelineNodeSize.m, l10n.timelineStyleSizeM),
                (TimelineNodeSize.l, l10n.timelineStyleSizeL),
              ],
              onChanged: (TimelineNodeSize v) =>
                  controller.commitTimeline((s) => s.copyWith(nodeSize: v)),
            ),
            SettingsSwitchTile(
              title: l10n.timelineStyleHalo,
              subtitle: l10n.timelineStyleHaloSub,
              value: tl.halo,
              onChanged: (bool v) =>
                  controller.commitTimeline((s) => s.copyWith(halo: v)),
            ),
          ],
        ),
        SettingsCardGroup(
          title: l10n.timelineStyleSectionDates,
          children: <Widget>[
            TimelineChoiceTile<TimelineAnchorStyle>(
              title: l10n.timelineStyleAnchor,
              subtitle: l10n.timelineStyleAnchorSub,
              value: tl.anchor,
              choices: <(TimelineAnchorStyle, String)>[
                (TimelineAnchorStyle.big, l10n.timelineStyleAnchorBig),
                (TimelineAnchorStyle.label, l10n.timelineStyleAnchorLabel),
                (TimelineAnchorStyle.none, l10n.timelineStyleAnchorNone),
              ],
              onChanged: (TimelineAnchorStyle v) =>
                  controller.commitTimeline((s) => s.copyWith(anchor: v)),
            ),
            TimelineChoiceTile<TimelineGroupBy>(
              title: l10n.timelineStyleGroup,
              subtitle: l10n.timelineStyleGroupSub,
              value: tl.group,
              choices: <(TimelineGroupBy, String)>[
                (TimelineGroupBy.day, l10n.timelineStyleGroupDay),
                (TimelineGroupBy.week, l10n.timelineStyleGroupWeek),
                (TimelineGroupBy.month, l10n.timelineStyleGroupMonth),
              ],
              onChanged: (TimelineGroupBy v) =>
                  controller.commitTimeline((s) => s.copyWith(group: v)),
            ),
            SettingsSwitchTile(
              title: l10n.timelineStyleWeekday,
              value: tl.weekday,
              onChanged: (bool v) =>
                  controller.commitTimeline((s) => s.copyWith(weekday: v)),
            ),
            SettingsSwitchTile(
              title: l10n.timelineStyleLunar,
              subtitle: l10n.timelineStyleLunarSub,
              value: tl.lunar,
              onChanged: (bool v) =>
                  controller.commitTimeline((s) => s.copyWith(lunar: v)),
            ),
            SettingsSwitchTile(
              title: l10n.timelineStyleDayStats,
              value: tl.dayStats,
              onChanged: (bool v) =>
                  controller.commitTimeline((s) => s.copyWith(dayStats: v)),
            ),
            TimelineChoiceTile<TimelineMonthCardStyle>(
              title: l10n.timelineStyleMonthCard,
              value: tl.monthCard,
              choices: <(TimelineMonthCardStyle, String)>[
                (TimelineMonthCardStyle.mood, l10n.timelineStyleMonthCardMood),
                (
                  TimelineMonthCardStyle.stats,
                  l10n.timelineStyleMonthCardStats,
                ),
                (TimelineMonthCardStyle.none, l10n.timelineStyleMonthCardNone),
              ],
              onChanged: (TimelineMonthCardStyle v) =>
                  controller.commitTimeline((s) => s.copyWith(monthCard: v)),
            ),
            TimelineChoiceTile<TimelineTimeFormat>(
              title: l10n.timelineStyleTimeFmt,
              value: tl.timeFmt,
              choices: <(TimelineTimeFormat, String)>[
                (TimelineTimeFormat.clock, l10n.timelineStyleTimeFmtClock),
                (
                  TimelineTimeFormat.relative,
                  l10n.timelineStyleTimeFmtRelative,
                ),
                (TimelineTimeFormat.period, l10n.timelineStyleTimeFmtPeriod),
              ],
              onChanged: (TimelineTimeFormat v) =>
                  controller.commitTimeline((s) => s.copyWith(timeFmt: v)),
            ),
          ],
        ),
      ],
    );
  }
}
