import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/database/app_database.dart';
import '../../../core/services/settings_service.dart';
import '../../../l10n/app_localizations.dart';
import '../../app_surface/models/app_surface_enums.dart';
import '../../diaries/models/diary_card_style/diary_card_style.dart';
import '../../diaries/models/diary_card_style/diary_timeline_behavior.dart';
import '../../diaries/sections/diary_head_section.dart';
import '../../diaries/viewmodels/diary_view_preferences.dart';
import '../controllers/diary_card_style_editor_controller.dart';
import '../sections/diary_card_style/diary_card_style_color_tab.dart';
import '../sections/diary_card_style/diary_card_style_content_tab.dart';
import '../sections/diary_card_style/diary_card_style_cover_tab.dart';
import '../sections/diary_card_style/diary_card_style_date_tab.dart';
import '../sections/diary_card_style/diary_card_style_layout_tab.dart';
import '../sections/diary_card_style/diary_card_style_order_tab.dart';
import '../sections/diary_card_style/diary_card_style_presets_tab.dart';
import '../sections/diary_card_style/diary_card_style_preview.dart';
import '../sections/diary_card_style/diary_card_style_samples.dart';
import '../sections/diary_card_style/diary_card_style_text_tab.dart';
import '../sections/diary_card_style/diary_card_style_texture_tab.dart';
import '../sections/diary_card_style/timeline_style_behavior_tabs.dart';
import '../sections/diary_card_style/timeline_style_content_and_comment_tabs.dart';
import '../sections/diary_card_style/timeline_style_look_and_rail_tabs.dart';
import '../sections/diary_card_style/timeline_style_presets_tab.dart';
import '../widgets/style_editor/style_editor_common.dart';
import '../widgets/style_editor/style_editor_scaffold.dart';

/// 设置 → 外观 → 日记卡片样式。
///
/// 页面壳层：上方实时预览，下方按标签页分组调整（预设、布局、封面、内容、
/// 日期、排序、字体、色彩、质感）；布局与三档面板见 [StyleEditorScaffold]。
/// 预览顶部的工具条切换列表 / 瀑布流与明暗。状态与写入由
/// [DiaryCardStyleEditorController] 负责，改动即时生效、无需保存；右上角
/// “重置”回到默认样式并提供撤销。
class DiaryCardStylePage extends StatefulWidget {
  const DiaryCardStylePage({
    super.key,
    required this.settingsService,
    this.initialMode,
  });

  final SettingsService settingsService;

  /// 打开时预览与编辑的布局：从日记页进入时传页面当前布局；不传（从设置等
  /// 处进入）时取日记页保存的布局，与首页看到的一致。
  final DiaryCardMode? initialMode;

  @override
  State<DiaryCardStylePage> createState() => _DiaryCardStylePageState();
}

class _DiaryCardStylePageState extends State<DiaryCardStylePage> {
  late final DiaryCardStyleEditorController _controller =
      DiaryCardStyleEditorController(
        settingsService: widget.settingsService,
        initialMode: widget.initialMode ?? _savedHomeMode(),
      );
  late final Listenable _editorListenable = Listenable.merge(<Listenable>[
    _controller,
    _controller.timeline,
  ]);

  DiaryCardMode _savedHomeMode() {
    final layout = DiaryViewPreferences.fromRaw(
      sortRaw: widget.settingsService.diarySortModeRaw,
      layoutRaw: widget.settingsService.diaryLayoutModeRaw,
    ).layoutMode;
    return switch (layout) {
      DiaryLayoutMode.list => DiaryCardMode.list,
      DiaryLayoutMode.waterfall => DiaryCardMode.waterfall,
      DiaryLayoutMode.timeline => DiaryCardMode.timeline,
    };
  }

  List<DiaryWithTags>? _samples;
  DiaryCardMode? _lastMode;

  @override
  void initState() {
    super.initState();
    _lastMode = _controller.mode;
    _controller.addListener(_handleModeChange);
  }

  void _handleModeChange() {
    if (_controller.mode != _lastMode && mounted) {
      setState(() => _lastMode = _controller.mode);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _samples ??= buildDiaryCardStyleSamples(context.l10n, now: DateTime.now());
  }

  @override
  void dispose() {
    _controller.removeListener(_handleModeChange);
    _controller.dispose();
    super.dispose();
  }

  Future<void> _reset() async {
    final message = context.l10n.styleEditorResetDone;
    if (_controller.mode == DiaryCardMode.timeline) {
      final previousBehavior = _controller.timeline.behavior;
      final previousTimeline = await _controller.timeline.reset();
      if (!previousBehavior.isDefault) {
        await _controller.timeline.setBehavior(DiaryTimelineBehavior.defaults);
      }
      if (!mounted) {
        return;
      }
      unawaited(
        showStyleEditorUndoSnackBar(
          context,
          message: message,
          onUndo: () async {
            await _controller.timeline.applyStyle(previousTimeline);
            if (!previousBehavior.isDefault) {
              await _controller.timeline.setBehavior(previousBehavior);
            }
          },
        ),
      );
      return;
    }

    final previous = await _controller.reset();
    if (!mounted) {
      return;
    }
    unawaited(
      showStyleEditorUndoSnackBar(
        context,
        message: message,
        onUndo: () => _controller.applyStyle(previous),
      ),
    );
  }

  Widget _behaviorTab(BuildContext context, String label) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return Tab(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(label),
          const SizedBox(width: 5),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
            decoration: BoxDecoration(
              color: colorScheme.tertiaryContainer,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              context.l10n.timelineStyleBehaviorBadge,
              style: theme.textTheme.labelSmall?.copyWith(
                fontSize: 9.5,
                fontWeight: FontWeight.w700,
                color: colorScheme.onTertiaryContainer,
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final isTimeline = _controller.mode == DiaryCardMode.timeline;

    final tabs = isTimeline
        ? <String>[
            l10n.timelineStyleTabPresets,
            l10n.timelineStyleTabLook,
            l10n.timelineStyleTabRail,
            l10n.timelineStyleTabContent,
            l10n.timelineStyleTabComments,
            l10n.timelineStyleTabInsert,
            l10n.timelineStyleTabInteraction,
          ]
        : <String>[
            l10n.diaryCardStyleTabPresets,
            l10n.diaryCardStyleTabLayout,
            l10n.diaryCardStyleTabCover,
            l10n.diaryCardStyleTabContent,
            l10n.diaryCardStyleTabDate,
            l10n.diaryCardStyleTabOrder,
            l10n.diaryCardStyleTabText,
            l10n.diaryCardStyleTabColor,
            l10n.diaryCardStyleTabTexture,
          ];

    final tabWidgets = isTimeline
        ? <Widget>[
            Tab(text: l10n.timelineStyleTabPresets),
            Tab(text: l10n.timelineStyleTabLook),
            Tab(text: l10n.timelineStyleTabRail),
            Tab(text: l10n.timelineStyleTabContent),
            Tab(text: l10n.timelineStyleTabComments),
            _behaviorTab(context, l10n.timelineStyleTabInsert),
            _behaviorTab(context, l10n.timelineStyleTabInteraction),
          ]
        : null;

    return StyleEditorScaffold(
      title: l10n.diaryCardStyleTitle,
      listenable: _editorListenable,
      isDefault: () => isTimeline
          ? _controller.timeline.style.isDefault &&
                _controller.timeline.behavior.isDefault
          : _controller.style.isDefault,
      onReset: _reset,
      tabs: tabs,
      tabWidgets: tabWidgets,
      onTabChanged: isTimeline
          ? (int index) => _controller.scrollTimelinePreviewTo(
              index == 3 || index == 4 ? 'postA' : 'top',
            )
          : null,
      tabViews: () => isTimeline
          ? <Widget>[
              TimelineStylePresetsTab(controller: _controller),
              TimelineStyleLookTab(controller: _controller),
              TimelineStyleRailTab(controller: _controller),
              TimelineStyleContentTab(controller: _controller),
              TimelineStyleCommentTab(controller: _controller),
              TimelineStyleInsertTab(controller: _controller),
              TimelineStyleInteractionTab(controller: _controller),
            ]
          : <Widget>[
              DiaryCardStylePresetsTab(controller: _controller),
              DiaryCardStyleLayoutTab(controller: _controller),
              DiaryCardStyleCoverTab(controller: _controller),
              DiaryCardStyleContentTab(controller: _controller),
              DiaryCardStyleDateTab(controller: _controller),
              DiaryCardStyleOrderTab(controller: _controller),
              DiaryCardStyleTextTab(controller: _controller),
              DiaryCardStyleColorTab(controller: _controller),
              DiaryCardStyleTextureTab(controller: _controller),
            ],
      toolbarBuilder: (_) =>
          DiaryCardStylePreviewToolbar(controller: _controller),
      previewArea: AppBackgroundArea.diaries,
      previewBuilder:
          ({required bool showToolbar, required double bottomPadding}) =>
              DiaryCardStylePreview(
                controller: _controller,
                samples: _samples!,
                showToolbar: showToolbar,
                bottomPadding: bottomPadding,
              ),
    );
  }
}
