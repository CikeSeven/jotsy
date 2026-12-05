import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../l10n/app_localizations.dart';
import '../../../diaries/models/diary_card_style/diary_timeline_style_enums.dart';
import '../../controllers/diary_card_style_editor_controller.dart';
import '../../providers/app_features_provider.dart';
import '../../widgets/settings_card_group.dart';
import '../../widgets/settings_option_tiles.dart';
import '../../widgets/settings_reveal.dart';
import '../../widgets/style_editor/style_editor_common.dart';
import 'timeline_style_controls.dart';

/// 时间线样式“插入（行为）”标签页：顶部、回顾与当天插入项。
class TimelineStyleInsertTab extends ConsumerWidget {
  const TimelineStyleInsertTab({super.key, required this.controller});

  final DiaryCardStyleEditorController controller;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final beh = controller.timelineBehavior;
    final features = ref.watch(appFeaturesProvider);

    return StyleEditorTabList(
      children: <Widget>[
        SettingsCardGroup(
          title: l10n.timelineStyleSectionTop,
          children: <Widget>[
            Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                SettingsSwitchTile(
                  title: l10n.timelineStyleComposer,
                  value: beh.composer,
                  onChanged: (bool v) => controller.commitTimelineBehavior(
                    (b) => b.copyWith(composer: v),
                  ),
                ),
                SettingsReveal(
                  visible: beh.composer,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      settingsNestedDivider,
                      SettingsSwitchTile(
                        title: l10n.timelineStyleDrafts,
                        nested: true,
                        value: beh.drafts,
                        onChanged: (bool v) =>
                            controller.commitTimelineBehavior(
                              (b) => b.copyWith(drafts: v),
                            ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                SettingsSwitchTile(
                  title: l10n.timelineStylePinned,
                  subtitle: l10n.timelineStylePinnedSub,
                  value: beh.pinned,
                  onChanged: (bool v) => controller.commitTimelineBehavior(
                    (b) => b.copyWith(pinned: v),
                  ),
                ),
                SettingsReveal(
                  visible: beh.pinned,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      settingsNestedDivider,
                      TimelineChoiceTile<int>(
                        title: l10n.timelineStylePinnedMax,
                        nested: true,
                        value: _nearestPinnedMax(beh.pinnedMax),
                        minSegmentWidth: 56,
                        choices: const <(int, String)>[
                          (3, '3'),
                          (5, '5'),
                          (8, '8'),
                        ],
                        onChanged: (int v) => controller.commitTimelineBehavior(
                          (b) => b.copyWith(pinnedMax: v),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
        SettingsCardGroup(
          title: l10n.timelineStyleSectionRecap,
          children: <Widget>[
            Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                SettingsSwitchTile(
                  title: l10n.timelineStyleOtd,
                  value: beh.onThisDay,
                  onChanged: (bool v) => controller.commitTimelineBehavior(
                    (b) => b.copyWith(onThisDay: v),
                  ),
                ),
                SettingsReveal(
                  visible: beh.onThisDay,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      settingsNestedDivider,
                      TimelineChoiceTile<TimelineOtdRange>(
                        title: l10n.timelineStyleOtdRange,
                        nested: true,
                        value: beh.onThisDayRange,
                        choices: <(TimelineOtdRange, String)>[
                          (TimelineOtdRange.day, l10n.timelineStyleOtdRangeDay),
                          (
                            TimelineOtdRange.week,
                            l10n.timelineStyleOtdRangeWeek,
                          ),
                        ],
                        onChanged: (TimelineOtdRange v) =>
                            controller.commitTimelineBehavior(
                              (b) => b.copyWith(onThisDayRange: v),
                            ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (features.ai)
              SettingsSwitchTile(
                title: l10n.timelineStyleWeekly,
                subtitle: l10n.timelineStyleWeeklySub,
                value: beh.weeklyRecap,
                onChanged: (bool v) => controller.commitTimelineBehavior(
                  (b) => b.copyWith(weeklyRecap: v),
                ),
              ),
          ],
        ),
        SettingsCardGroup(
          title: l10n.timelineStyleSectionDay,
          children: <Widget>[
            if (features.todos)
              TimelineChoiceTile<TimelineTodosMode>(
                title: l10n.timelineStyleTodos,
                subtitle: l10n.timelineStyleTodosSub,
                value: beh.todos,
                choices: <(TimelineTodosMode, String)>[
                  (TimelineTodosMode.fold, l10n.timelineStyleTodosFold),
                  (TimelineTodosMode.list, l10n.timelineStyleTodosList),
                  (TimelineTodosMode.none, l10n.timelineStyleTodosNone),
                ],
                onChanged: (TimelineTodosMode v) => controller
                    .commitTimelineBehavior((b) => b.copyWith(todos: v)),
              ),
            SettingsSwitchTile(
              title: l10n.timelineStyleDayChips,
              value: beh.dayChips,
              onChanged: (bool v) => controller.commitTimelineBehavior(
                (b) => b.copyWith(dayChips: v),
              ),
            ),
            if (features.timeCapsules)
              TimelineChoiceTile<TimelineCapsuleMode>(
                title: l10n.timelineStyleCapsule,
                value: beh.capsule,
                choices: <(TimelineCapsuleMode, String)>[
                  (
                    TimelineCapsuleMode.countdown,
                    l10n.timelineStyleCapsuleCountdown,
                  ),
                  (TimelineCapsuleMode.lock, l10n.timelineStyleCapsuleLock),
                ],
                onChanged: (TimelineCapsuleMode v) => controller
                    .commitTimelineBehavior((b) => b.copyWith(capsule: v)),
              ),
          ],
        ),
      ],
    );
  }

  static int _nearestPinnedMax(int value) {
    if (value <= 4) return 3;
    if (value <= 6) return 5;
    return 8;
  }
}

/// 时间线样式“交互（行为）”标签页：日期锚交互与列表手势/动效。
class TimelineStyleInteractionTab extends StatelessWidget {
  const TimelineStyleInteractionTab({super.key, required this.controller});

  final DiaryCardStyleEditorController controller;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final beh = controller.timelineBehavior;

    return StyleEditorTabList(
      children: <Widget>[
        SettingsCardGroup(
          title: l10n.timelineStyleSectionAnchorAct,
          children: <Widget>[
            TimelineChoiceTile<TimelineAnchorTap>(
              title: l10n.timelineStyleAnchorTap,
              subtitle: l10n.timelineStyleAnchorTapSub,
              value: beh.anchorTap,
              choices: <(TimelineAnchorTap, String)>[
                (TimelineAnchorTap.start, l10n.timelineStyleAnchorTapStart),
                (TimelineAnchorTap.jump, l10n.timelineStyleAnchorTapJump),
                (
                  TimelineAnchorTap.calendar,
                  l10n.timelineStyleAnchorTapCalendar,
                ),
              ],
              onChanged: (TimelineAnchorTap v) => controller
                  .commitTimelineBehavior((b) => b.copyWith(anchorTap: v)),
            ),
            SettingsSwitchTile(
              title: l10n.timelineStyleAnchorDial,
              value: beh.anchorDial,
              onChanged: (bool v) => controller.commitTimelineBehavior(
                (b) => b.copyWith(anchorDial: v),
              ),
            ),
            SettingsSwitchTile(
              title: l10n.timelineStyleSticky,
              value: beh.sticky,
              onChanged: (bool v) => controller.commitTimelineBehavior(
                (b) => b.copyWith(sticky: v),
              ),
            ),
          ],
        ),
        SettingsCardGroup(
          title: l10n.timelineStyleSectionListAct,
          children: <Widget>[
            TimelineChoiceTile<TimelineSwipeAction>(
              title: l10n.timelineStyleSwipe,
              subtitle: l10n.timelineStyleSwipeSub,
              value: beh.swipe,
              choices: <(TimelineSwipeAction, String)>[
                (TimelineSwipeAction.archive, l10n.timelineStyleSwipeArchive),
                (TimelineSwipeAction.none, l10n.timelineStyleSwipeNone),
              ],
              onChanged: (TimelineSwipeAction v) => controller
                  .commitTimelineBehavior((b) => b.copyWith(swipe: v)),
            ),
            TimelineChoiceTile<TimelineEntranceStyle>(
              title: l10n.timelineStyleEntrance,
              subtitle: l10n.timelineStyleEntranceSub,
              value: beh.entrance,
              choices: <(TimelineEntranceStyle, String)>[
                (TimelineEntranceStyle.grow, l10n.timelineStyleEntranceGrow),
                (TimelineEntranceStyle.fade, l10n.timelineStyleEntranceFade),
                (TimelineEntranceStyle.none, l10n.timelineStyleEntranceNone),
              ],
              onChanged: (TimelineEntranceStyle v) => controller
                  .commitTimelineBehavior((b) => b.copyWith(entrance: v)),
            ),
            SettingsSwitchTile(
              title: l10n.timelineStyleBackToday,
              value: beh.backToday,
              onChanged: (bool v) => controller.commitTimelineBehavior(
                (b) => b.copyWith(backToday: v),
              ),
            ),
            SettingsSwitchTile(
              title: l10n.timelineStyleJumpBack,
              value: beh.jumpBack,
              onChanged: (bool v) => controller.commitTimelineBehavior(
                (b) => b.copyWith(jumpBack: v),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
