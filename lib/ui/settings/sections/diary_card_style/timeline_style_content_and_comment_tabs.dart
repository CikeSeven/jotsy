import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../l10n/app_localizations.dart';
import '../../../diaries/models/diary_card_style/diary_card_style.dart';
import '../../../diaries/providers/diary_comments_provider.dart';
import '../../controllers/diary_card_style_editor_controller.dart';
import '../../providers/app_features_provider.dart';
import '../../widgets/settings_card_group.dart';
import '../../widgets/settings_option_tiles.dart';
import '../../widgets/style_editor/style_editor_common.dart';
import 'timeline_style_controls.dart';

/// 时间线样式“内容”标签页：标题与正文、媒体、信息胶囊与标签上限。
class TimelineStyleContentTab extends ConsumerWidget {
  const TimelineStyleContentTab({super.key, required this.controller});

  final DiaryCardStyleEditorController controller;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final tl = controller.timelineStyle;
    final notebooksEnabled = ref.watch(
      appFeaturesProvider.select((f) => f.notebooks),
    );

    return StyleEditorTabList(
      children: <Widget>[
        SettingsCardGroup(
          title: l10n.timelineStyleSectionTitleBody,
          children: <Widget>[
            TimelineChoiceTile<TimelineUntitledMode>(
              title: l10n.timelineStyleUntitled,
              value: tl.untitled,
              choices: <(TimelineUntitledMode, String)>[
                (TimelineUntitledMode.body, l10n.timelineStyleUntitledBody),
                (TimelineUntitledMode.first, l10n.timelineStyleUntitledFirst),
              ],
              onChanged: (TimelineUntitledMode v) =>
                  controller.commitTimeline((s) => s.copyWith(untitled: v)),
            ),
            TimelineStepperTile(
              title: l10n.timelineStyleLines,
              subtitle: l10n.timelineStyleLinesSub,
              value: tl.lines,
              defaultValue: DiaryTimelineStyle.defaults.lines,
              min: 2,
              max: 20,
              valueText: l10n.timelineStyleLinesValue,
              allLabel: l10n.timelineStyleFullText,
              onChanged: (int v) =>
                  controller.commitTimeline((s) => s.copyWith(lines: v)),
            ),
            TimelineChoiceTile<TimelineExpandMode>(
              title: l10n.timelineStyleExpand,
              value: tl.expand,
              choices: <(TimelineExpandMode, String)>[
                (TimelineExpandMode.inline, l10n.timelineStyleExpandInline),
                (TimelineExpandMode.open, l10n.timelineStyleExpandOpen),
              ],
              onChanged: (TimelineExpandMode v) =>
                  controller.commitTimeline((s) => s.copyWith(expand: v)),
            ),
          ],
        ),
        SettingsCardGroup(
          title: l10n.timelineStyleSectionMedia,
          children: <Widget>[
            TimelineChoiceTile<TimelineImageLayout>(
              title: l10n.timelineStyleImgLayout,
              subtitle: l10n.timelineStyleImgLayoutSub,
              value: tl.imgLayout,
              minSegmentWidth: 56,
              segmentPadding: const EdgeInsets.symmetric(
                horizontal: 6,
                vertical: 12,
              ),
              choices: <(TimelineImageLayout, String)>[
                (TimelineImageLayout.grid, l10n.timelineStyleImgLayoutGrid),
                (TimelineImageLayout.hero, l10n.timelineStyleImgLayoutHero),
                (TimelineImageLayout.strip, l10n.timelineStyleImgLayoutStrip),
                (TimelineImageLayout.none, l10n.timelineStyleImgLayoutNone),
              ],
              onChanged: (TimelineImageLayout v) =>
                  controller.commitTimeline((s) => s.copyWith(imgLayout: v)),
            ),
            TimelineChoiceTile<int>(
              title: l10n.timelineStyleImgMax,
              subtitle: l10n.timelineStyleImgMaxSub,
              value: _nearestInt(tl.imgMax, const <int>[3, 4, 6, 9]),
              minSegmentWidth: 52,
              choices: const <(int, String)>[
                (3, '3'),
                (4, '4'),
                (6, '6'),
                (9, '9'),
              ],
              onChanged: (int v) =>
                  controller.commitTimeline((s) => s.copyWith(imgMax: v)),
            ),
            SettingsSwitchTile(
              title: l10n.timelineStyleMediaPlay,
              subtitle: l10n.timelineStyleMediaPlaySub,
              value: tl.mediaPlay,
              onChanged: (bool v) =>
                  controller.commitTimeline((s) => s.copyWith(mediaPlay: v)),
            ),
          ],
        ),
        SettingsCardGroup(
          title: l10n.timelineStyleSectionInfo,
          footer: l10n.timelineStyleInfoNote,
          children: <Widget>[
            TimelineFilterChipsTile(
              title: l10n.timelineStyleInfoShow,
              items:
                  <
                    ({
                      String label,
                      bool selected,
                      ValueChanged<bool> onSelected,
                    })
                  >[
                    (
                      label: l10n.timelineStyleChipWeather,
                      selected: tl.showWeather,
                      onSelected: (bool v) => controller.commitTimeline(
                        (s) => s.copyWith(showWeather: v),
                      ),
                    ),
                    (
                      label: l10n.timelineStyleChipLocation,
                      selected: tl.showLocation,
                      onSelected: (bool v) => controller.commitTimeline(
                        (s) => s.copyWith(showLocation: v),
                      ),
                    ),
                    if (notebooksEnabled)
                      (
                        label: l10n.timelineStyleChipNotebook,
                        selected: tl.showNotebook,
                        onSelected: (bool v) => controller.commitTimeline(
                          (s) => s.copyWith(showNotebook: v),
                        ),
                      ),
                    (
                      label: l10n.timelineStyleChipTags,
                      selected: tl.showTags,
                      onSelected: (bool v) => controller.commitTimeline(
                        (s) => s.copyWith(showTags: v),
                      ),
                    ),
                    (
                      label: l10n.timelineStyleChipEnergy,
                      selected: tl.showEnergy,
                      onSelected: (bool v) => controller.commitTimeline(
                        (s) => s.copyWith(showEnergy: v),
                      ),
                    ),
                    (
                      label: l10n.timelineStyleChipWords,
                      selected: tl.showWords,
                      onSelected: (bool v) => controller.commitTimeline(
                        (s) => s.copyWith(showWords: v),
                      ),
                    ),
                    (
                      label: l10n.timelineStyleChipLinks,
                      selected: tl.showLinks,
                      onSelected: (bool v) => controller.commitTimeline(
                        (s) => s.copyWith(showLinks: v),
                      ),
                    ),
                  ],
            ),
            TimelineChoiceTile<int>(
              title: l10n.timelineStyleTagMax,
              subtitle: l10n.timelineStyleTagMaxSub,
              value: _nearestInt(tl.tagMax, const <int>[1, 2, 3, 5]),
              minSegmentWidth: 52,
              choices: const <(int, String)>[
                (1, '1'),
                (2, '2'),
                (3, '3'),
                (5, '5'),
              ],
              onChanged: (int v) =>
                  controller.commitTimeline((s) => s.copyWith(tagMax: v)),
            ),
          ],
        ),
      ],
    );
  }
}

/// 时间线样式“留言”标签页。
class TimelineStyleCommentTab extends ConsumerWidget {
  const TimelineStyleCommentTab({super.key, required this.controller});

  final DiaryCardStyleEditorController controller;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final tl = controller.timelineStyle;
    final commentsEnabled = ref.watch(diaryCommentsEnabledProvider);

    return StyleEditorTabList(
      children: <Widget>[
        SettingsCardGroup(
          title: l10n.timelineStyleSectionCommentQty,
          footer: commentsEnabled
              ? null
              : l10n.timelineStyleCommentDisabledNote,
          children: <Widget>[
            TimelineStepperTile(
              title: l10n.timelineStyleCommentCount,
              subtitle: l10n.timelineStyleCommentCountSub,
              value: tl.commentCount,
              defaultValue: DiaryTimelineStyle.defaults.commentCount,
              min: 0,
              max: 10,
              valueText: l10n.timelineStyleCommentCountValue,
              allLabel: l10n.timelineStyleAllItems,
              onChanged: (int v) =>
                  controller.commitTimeline((s) => s.copyWith(commentCount: v)),
            ),
            TimelineChoiceTile<TimelineCommentPick>(
              title: l10n.timelineStyleCommentPick,
              subtitle: l10n.timelineStyleCommentPickSub,
              value: tl.commentPick,
              choices: <(TimelineCommentPick, String)>[
                (
                  TimelineCommentPick.latest,
                  l10n.timelineStyleCommentPickLatest,
                ),
                (
                  TimelineCommentPick.earliest,
                  l10n.timelineStyleCommentPickEarliest,
                ),
                (TimelineCommentPick.ends, l10n.timelineStyleCommentPickEnds),
              ],
              onChanged: (TimelineCommentPick v) =>
                  controller.commitTimeline((s) => s.copyWith(commentPick: v)),
            ),
            TimelineChoiceTile<TimelineCommentOrder>(
              title: l10n.timelineStyleCommentOrder,
              value: tl.commentOrder,
              choices: <(TimelineCommentOrder, String)>[
                (TimelineCommentOrder.asc, l10n.timelineStyleCommentOrderAsc),
                (TimelineCommentOrder.desc, l10n.timelineStyleCommentOrderDesc),
              ],
              onChanged: (TimelineCommentOrder v) =>
                  controller.commitTimeline((s) => s.copyWith(commentOrder: v)),
            ),
            TimelineChoiceTile<TimelineCommentMore>(
              title: l10n.timelineStyleCommentMore,
              subtitle: l10n.timelineStyleCommentMoreSub,
              value: tl.commentMore,
              choices: <(TimelineCommentMore, String)>[
                (TimelineCommentMore.link, l10n.timelineStyleCommentMoreLink),
                (
                  TimelineCommentMore.expand,
                  l10n.timelineStyleCommentMoreExpand,
                ),
              ],
              onChanged: (TimelineCommentMore v) =>
                  controller.commitTimeline((s) => s.copyWith(commentMore: v)),
            ),
          ],
        ),
        SettingsCardGroup(
          title: l10n.timelineStyleSectionCommentLook,
          children: <Widget>[
            TimelineChoiceTile<TimelineCommentStyle>(
              title: l10n.timelineStyleCommentStyle,
              value: tl.commentStyle,
              choices: <(TimelineCommentStyle, String)>[
                (
                  TimelineCommentStyle.block,
                  l10n.timelineStyleCommentStyleBlock,
                ),
                (
                  TimelineCommentStyle.thread,
                  l10n.timelineStyleCommentStyleThread,
                ),
                (
                  TimelineCommentStyle.bubble,
                  l10n.timelineStyleCommentStyleBubble,
                ),
              ],
              onChanged: (TimelineCommentStyle v) =>
                  controller.commitTimeline((s) => s.copyWith(commentStyle: v)),
            ),
            TimelineStepperTile(
              title: l10n.timelineStyleCommentLines,
              value: tl.commentLines,
              defaultValue: DiaryTimelineStyle.defaults.commentLines,
              min: 1,
              max: 6,
              valueText: l10n.timelineStyleLinesValue,
              allLabel: l10n.timelineStyleFullText,
              onChanged: (int v) =>
                  controller.commitTimeline((s) => s.copyWith(commentLines: v)),
            ),
            TimelineChoiceTile<TimelineCommentTime>(
              title: l10n.timelineStyleCommentTime,
              value: tl.commentTime,
              choices: <(TimelineCommentTime, String)>[
                (TimelineCommentTime.after, l10n.timelineStyleCommentTimeAfter),
                (TimelineCommentTime.date, l10n.timelineStyleCommentTimeDate),
              ],
              onChanged: (TimelineCommentTime v) =>
                  controller.commitTimeline((s) => s.copyWith(commentTime: v)),
            ),
            SettingsSwitchTile(
              title: l10n.timelineStyleCommentMood,
              value: tl.commentMood,
              onChanged: (bool v) =>
                  controller.commitTimeline((s) => s.copyWith(commentMood: v)),
            ),
            SettingsSwitchTile(
              title: l10n.timelineStyleCommentImages,
              value: tl.commentImages,
              onChanged: (bool v) => controller.commitTimeline(
                (s) => s.copyWith(commentImages: v),
              ),
            ),
            SettingsSwitchTile(
              title: l10n.timelineStyleCommentQuote,
              subtitle: l10n.timelineStyleCommentQuoteSub,
              value: tl.commentQuote,
              onChanged: (bool v) =>
                  controller.commitTimeline((s) => s.copyWith(commentQuote: v)),
            ),
          ],
        ),
      ],
    );
  }
}

int _nearestInt(int value, List<int> stops) {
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
