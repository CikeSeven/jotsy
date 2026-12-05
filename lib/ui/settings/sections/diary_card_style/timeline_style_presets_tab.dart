import 'package:flutter/material.dart';

import '../../../../l10n/app_localizations.dart';
import '../../../diaries/models/diary_card_style/diary_card_style.dart';
import '../../../diaries/models/diary_card_style/diary_card_style_presets.dart';
import '../../../diaries/models/diary_card_style/diary_card_style_settings.dart';
import '../../controllers/diary_card_style_editor_controller.dart';
import '../../widgets/style_editor/style_library_tab.dart';
import '../../widgets/style_editor/style_preset_grid.dart';
import 'diary_card_style_labels.dart';

/// 时间线样式的“预设”标签页：展示 9 套预设在时间线下的专属说明，并复用
/// “我的样式”与 `jotsy-card:v1:` 样式码（套用预设与导入样式码不改动行为设置）。
class TimelineStylePresetsTab extends StatelessWidget {
  const TimelineStylePresetsTab({super.key, required this.controller});

  final DiaryCardStyleEditorController controller;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return StyleLibraryTab<
      DiaryCardStyle,
      DiaryCardStyleSettings,
      DiaryCardPresetId
    >(
      controller: controller,
      presets: <StylePresetOption<DiaryCardPresetId>>[
        for (final id in DiaryCardPresetId.values)
          StylePresetOption<DiaryCardPresetId>(
            id: id,
            icon: diaryCardPresetIcon(id),
            name: diaryCardPresetName(l10n, id),
            description: _timelinePresetDesc(l10n, id),
          ),
      ],
      matchingPreset: controller.matchingPreset,
      applyPreset: controller.applyPreset,
    );
  }

  static String _timelinePresetDesc(
    AppLocalizations l10n,
    DiaryCardPresetId id,
  ) => switch (id) {
    DiaryCardPresetId.classic => l10n.timelinePresetClassicDesc,
    DiaryCardPresetId.compact => l10n.timelinePresetCompactDesc,
    DiaryCardPresetId.magazine => l10n.timelinePresetMagazineDesc,
    DiaryCardPresetId.minimal => l10n.timelinePresetMinimalDesc,
    DiaryCardPresetId.gallery => l10n.timelinePresetGalleryDesc,
    DiaryCardPresetId.sticky => l10n.timelinePresetStickyDesc,
    DiaryCardPresetId.journal => l10n.timelinePresetJournalDesc,
    DiaryCardPresetId.mood => l10n.timelinePresetMoodDesc,
    DiaryCardPresetId.glass => l10n.timelinePresetGlassDesc,
  };
}
