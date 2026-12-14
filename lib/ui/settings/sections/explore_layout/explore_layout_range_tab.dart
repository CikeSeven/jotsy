import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../explore/controllers/explore_period_picker.dart';
import '../../../explore/sections/explore_period_bar.dart';
import '../../../notebooks/providers/notebook_insights_providers.dart';
import '../../controllers/explore_layout_editor_controller.dart';
import '../../providers/day_start_settings_provider.dart';
import '../../widgets/settings_card_group.dart';
import '../../widgets/settings_option_tiles.dart';
import '../../widgets/style_editor/style_editor_common.dart';

/// “范围”标签页：是否在探索页顶部显示统计范围条，以及当前的统计范围（范围
/// 条关掉时在这里改，同样支持手动选择日期范围）。统计范围属于行为，不随预设、
/// 我的布局与布局码改变。
class ExploreLayoutRangeTab extends ConsumerWidget {
  const ExploreLayoutRangeTab({super.key, required this.controller});

  final ExploreLayoutEditorController controller;

  Future<void> _pickCustomRange(
    BuildContext context,
    WidgetRef ref,
    int firstWeekday,
  ) async {
    final picked = await pickExploreDateRange(
      context,
      period: controller.period,
      customRange: controller.customRange,
      firstWeekday: firstWeekday,
      boundary: ref.read(diaryDayBoundaryProvider),
    );
    if (!context.mounted || picked == null) return;
    await controller.setCustomRange(picked);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final firstWeekday = watchGoalFirstWeekday(context, ref);
    return StyleEditorTabList(
      children: <Widget>[
        SettingsCardGroup(
          footer: l10n.exploreRangeFooter,
          children: <Widget>[
            SettingsSwitchTile(
              title: l10n.exploreRangeBar,
              value: controller.style.showPeriodBar,
              onChanged: controller.setShowPeriodBar,
            ),
            SettingsChoiceTile(
              title: l10n.exploreRangeCurrent,
              child: ExplorePeriodBar(
                period: controller.period,
                customRange: controller.customRange,
                onChanged: controller.setPeriod,
                onPickCustomRange: () =>
                    unawaited(_pickCustomRange(context, ref, firstWeekday)),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
