import 'package:flutter/foundation.dart';

import '../../../core/services/settings_service.dart';
import '../../diaries/models/diary_card_style/diary_card_style.dart';
import '../../diaries/models/diary_card_style/diary_card_style_code.dart';
import '../../diaries/models/diary_card_style/diary_card_style_presets.dart';
import '../../diaries/models/diary_card_style/diary_card_style_settings.dart';
import '../../diaries/models/diary_card_style/diary_timeline_behavior.dart';
import '../../diaries/models/diary_card_style/diary_timeline_presets.dart';
import '../../diaries/providers/diary_card_style_provider.dart';
import 'style_editor_controller.dart';

/// 日记卡片样式编辑页的业务编排（列表 / 瀑布流）。
///
/// 输入：设置服务（读写 `diaryCardStyleRaw` 与独立的标签上限）；输出：列表 /
/// 瀑布流的当前样式、预览模式与明暗，以及独立的时间线子控制器 [timeline]。
/// 列表 / 瀑布流与时间线的预设、我的样式、样式码、重置与每一项配置完全隔离、
/// 互不覆盖。
class DiaryCardStyleEditorController
    extends StyleEditorController<DiaryCardStyle, DiaryCardStyleSettings> {
  DiaryCardStyleEditorController({
    required this.settingsService,
    DiaryCardMode initialMode = DiaryCardMode.list,
  }) : _mode = initialMode,
       _tagLimit = settingsService.diaryCardTagLimit,
       timeline = DiaryTimelineStyleEditorController(
         settingsService: settingsService,
       ),
       super(
         rawNotifier: settingsService.diaryCardStyleRawNotifier,
         decode: DiaryCardStyleSettings.decode,
         persist: (DiaryCardStyleSettings value) =>
             saveDiaryCardStyleSettings(settingsService, value),
         codeFormat: DiaryCardStyleCode.format,
         defaultStyle: DiaryCardStyle.defaults,
       ) {
    settingsService.diaryCardTagLimitNotifier.addListener(_syncTagLimit);
  }

  final SettingsService settingsService;

  /// 时间线专属样式与行为控制器（独立读写 `timelineStyle` / `savedTimeline` /
  /// `timelineBehavior`，不改动列表与瀑布流样式）。
  final DiaryTimelineStyleEditorController timeline;

  DiaryCardMode _mode;
  int _tagLimit;

  /// 正在编辑（也正在预览）的布局模式；“专属”分组改的就是它。
  DiaryCardMode get mode => _mode;
  DiaryCardModeStyle get modeStyle => style.mode(_mode);
  DiaryTimelineStyle get timelineStyle => timeline.style;
  DiaryTimelineBehavior get timelineBehavior => timeline.behavior;

  /// 时间线实时预览自动定位的锚点（`'top'` / `'postA'`）。
  final ValueNotifier<String> timelinePreviewAnchor = ValueNotifier<String>(
    'top',
  );

  /// 卡片标签显示上限（独立的旧设置，预览同步使用）。
  int get tagLimit => _tagLimit;

  /// 列表 / 瀑布流当前样式对应的内置预设；不是任何预设时为 null。
  DiaryCardPresetId? get matchingPreset => DiaryCardPresets.match(style);

  set mode(DiaryCardMode value) {
    if (value == _mode) {
      return;
    }
    _mode = value;
    notify();
  }

  /// 便捷写法：改当前模式的专属样式（仅列表 / 瀑布流）。
  Future<void> commitMode(
    DiaryCardModeStyle Function(DiaryCardModeStyle current) update,
  ) => commit(style.withMode(_mode, update(modeStyle)));

  void previewMode(
    DiaryCardModeStyle Function(DiaryCardModeStyle current) update,
  ) => preview(style.withMode(_mode, update(modeStyle)));

  /// 便捷写法：改时间线专属外观样式（委托给独立的 [timeline] 控制器）。
  Future<void> commitTimeline(
    DiaryTimelineStyle Function(DiaryTimelineStyle current) update,
  ) => timeline.commit(update(timeline.style));

  void previewTimeline(
    DiaryTimelineStyle Function(DiaryTimelineStyle current) update,
  ) => timeline.preview(update(timeline.style));

  /// 改时间线行为设置（与样式同存单键，但不进预设或样式码，也不动列表/瀑布流）。
  Future<void> setTimelineBehavior(DiaryTimelineBehavior next) =>
      timeline.setBehavior(next);

  Future<void> commitTimelineBehavior(
    DiaryTimelineBehavior Function(DiaryTimelineBehavior current) update,
  ) => timeline.commitBehavior(update);

  void scrollTimelinePreviewTo(String anchor) {
    if (timelinePreviewAnchor.value == anchor) return;
    timelinePreviewAnchor.value = anchor;
  }

  /// 套用列表 / 瀑布流内置预设；返回此前的样式供撤销，不改动时间线配置。
  Future<DiaryCardStyle> applyPreset(DiaryCardPresetId id) =>
      applyStyle(DiaryCardPresets.styleOf(id));

  Future<void> setTagLimit(int value) async {
    _tagLimit = value;
    notify();
    await settingsService.setDiaryCardTagLimit(value);
  }

  void _syncTagLimit() {
    final next = settingsService.diaryCardTagLimit;
    if (next == _tagLimit) {
      return;
    }
    _tagLimit = next;
    notify();
  }

  @override
  void dispose() {
    settingsService.diaryCardTagLimitNotifier.removeListener(_syncTagLimit);
    timelinePreviewAnchor.dispose();
    timeline.dispose();
    super.dispose();
  }
}

/// 时间线样式与行为的独立编辑控制器（与列表 / 瀑布流样式完全隔离）。
class DiaryTimelineStyleEditorController
    extends
        StyleEditorController<DiaryTimelineStyle, DiaryTimelineStyleLibrary> {
  DiaryTimelineStyleEditorController({required this.settingsService})
    : super(
        rawNotifier: settingsService.diaryCardStyleRawNotifier,
        decode: (String? raw) =>
            DiaryTimelineStyleLibrary(DiaryCardStyleSettings.decode(raw)),
        persist: (DiaryTimelineStyleLibrary value) =>
            saveDiaryCardStyleSettings(settingsService, value.settings),
        codeFormat: DiaryTimelineStyleCode.format,
        defaultStyle: DiaryTimelineStyle.defaults,
      );

  final SettingsService settingsService;

  DiaryTimelineBehavior get behavior => settings.behavior;

  /// 时间线当前样式对应的内置预设；不是任何预设时为 null。
  DiaryCardPresetId? get matchingPreset => DiaryTimelinePresets.match(style);

  /// 套用时间线内置预设；返回此前的样式供撤销，不改动列表 / 瀑布流与行为。
  Future<DiaryTimelineStyle> applyPreset(DiaryCardPresetId id) =>
      applyStyle(DiaryTimelinePresets.styleOf(id));

  /// 更新时间线行为设置（不改动外观与列表 / 瀑布流样式）。
  Future<void> setBehavior(DiaryTimelineBehavior next) =>
      save(settings.withBehavior(next));

  Future<void> commitBehavior(
    DiaryTimelineBehavior Function(DiaryTimelineBehavior current) update,
  ) => setBehavior(update(behavior));
}
