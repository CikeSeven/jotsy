import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../../core/services/settings_service.dart';
import '../../../l10n/app_localizations.dart';
import '../../app_surface/models/app_surface_enums.dart';
import '../controllers/home_bar_style_editor_controller.dart';
import '../providers/ios_liquid_glass_provider.dart';
import '../sections/diary_card_style/diary_card_style_samples.dart';
import '../sections/home_bar_style/home_bar_style_appearance_tab.dart';
import '../sections/home_bar_style/home_bar_style_behavior_tab.dart';
import '../sections/home_bar_style/home_bar_style_presets_tab.dart';
import '../sections/home_bar_style/home_bar_style_preview.dart';
import '../sections/home_bar_style/home_bar_style_preview_toolbar.dart';
import '../widgets/style_editor/style_editor_common.dart';
import '../widgets/style_editor/style_editor_scaffold.dart';

/// 设置 → 外观 → 导航栏样式。
///
/// 页面壳层：上方是实时预览（一个缩小的首页：顶栏、示例日记列表与底栏），
/// 下方三个标签页（预设、外观、行为）；布局与三档面板见
/// [StyleEditorScaffold]。状态与写入由 [HomeBarStyleEditorController] 负责，
/// 改动即时生效；右上角“重置”回到默认外观并提供撤销，栏的行为不受重置
/// 影响。
class HomeBarStylePage extends ConsumerStatefulWidget {
  const HomeBarStylePage({
    super.key,
    required this.settingsService,
    this.initialTabIndex = 0,
  });

  final SettingsService settingsService;
  final int initialTabIndex;

  @override
  ConsumerState<HomeBarStylePage> createState() => _HomeBarStylePageState();
}

class _HomeBarStylePageState extends ConsumerState<HomeBarStylePage> {
  late final HomeBarStyleEditorController _controller =
      HomeBarStyleEditorController(settingsService: widget.settingsService);
  late final List<DiaryWithTags> _samples = buildDiaryCardStyleSamples(
    context.l10n,
    now: DateTime.now(),
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _reset() async {
    final message = context.l10n.styleEditorResetDone;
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

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    // 预设、导入和重置会替换整套样式。原生模式只开放能逐项修改的选项，
    // 让用户切回经典模式时仍能取回原来的形状、字号和我的样式。
    final native = ref.watch(iosLiquidGlassEnabledProvider);
    return StyleEditorScaffold(
      title: l10n.homeBarStyleTitle,
      listenable: _controller,
      isDefault: () => _controller.style.isDefault,
      onReset: native ? null : _reset,
      // 搜索落点按完整标签顺序编号，原生模式省略首个“预设”标签。
      initialIndex: native && widget.initialTabIndex > 0
          ? widget.initialTabIndex - 1
          : widget.initialTabIndex,
      tabs: <String>[
        if (!native) l10n.homeBarStyleTabPresets,
        l10n.homeBarStyleTabAppearance,
        l10n.homeBarStyleTabBehavior,
      ],
      tabViews: () => <Widget>[
        if (!native) HomeBarStylePresetsTab(controller: _controller),
        HomeBarStyleAppearanceTab(controller: _controller, native: native),
        HomeBarStyleBehaviorTab(controller: _controller, native: native),
      ],
      toolbarBuilder: native
          ? null
          : (_) => HomeBarStylePreviewToolbar(controller: _controller),
      previewArea: AppBackgroundArea.diaries,
      previewBuilder: native
          ? null
          : ({required bool showToolbar, required double bottomPadding}) =>
                HomeBarStylePreview(
                  controller: _controller,
                  samples: _samples,
                  showToolbar: showToolbar,
                  bottomPadding: bottomPadding,
                ),
    );
  }
}
