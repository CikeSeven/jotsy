import 'package:flutter/material.dart';
import 'dart:async';
import 'dart:math' as math;
import '../../diaries/widgets/diary_editor/diary_editor.dart';
import '../../diaries/controllers/diary_editor_insert.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/widgets/text_selection_menu/app_text_context_menu.dart';

import '../../../app/theme/app_breakpoints.dart';
import '../../widgets/snack_bar_clearance.dart';
import '../../widgets/width_layout_builder.dart';
import '../../../app/theme/app_spacing.dart';
import '../../../core/services/app_platform.dart';
import '../../../core/services/app_service.dart';
import '../../diaries/models/diary_saved_colors.dart';
import '../../diaries/providers/diary_saved_colors_provider.dart';
import '../../diaries/providers/diary_typography_provider.dart';
import '../../diaries/viewmodels/diary_text_appearance.dart';
import '../../diaries/widgets/diary_floating_toolbar_surface.dart';
import '../../diaries/widgets/diary_toolbar_panel_limit.dart';
import '../../diaries/widgets/diary_mobile_toolbar.dart';
import '../controllers/diary_template_editor_controller.dart';
import '../widgets/diary_template_variable_bar.dart';

/// 模板编辑页的“内容”标签：标题格式、插入变量条与正文。
///
/// 正文是独立的 AppFlowy 编辑器（自带滚动），不走日记编辑页的光标跟随机制；
/// 键盘弹起且正文有焦点时（打开“始终显示工具栏”后一直），底部显示与日记
/// 编辑页同一套悬浮工具栏，但去掉图片、视频、附件、录音与插入时间——模板
/// 里不能有媒体，时间应当用变量。桌面上没有软键盘，工具栏一直显示。宽窗口里
/// 标题、变量条与正文收成与日记编辑页同宽（最宽 760）的一列居中，工具栏同宽。
///
/// 变量插到最后一个获得焦点的输入框（标题或正文）的光标处；变量面板会抢走
/// 焦点，插入后把焦点还回去。
class DiaryTemplateEditorContentTab extends ConsumerStatefulWidget {
  const DiaryTemplateEditorContentTab({
    super.key,
    required this.controller,
    required this.keyboardVisible,
  });

  final DiaryTemplateEditorController controller;

  /// 软键盘是否弹起。由页面在 Scaffold 之上读取：Scaffold 会把键盘高度从
  /// body 的 MediaQuery 里扣掉，这里读不到。
  final bool keyboardVisible;

  /// 模板正文工具栏里不出现的工具。
  static const Set<DiaryToolbarItem> excludedToolbarItems = <DiaryToolbarItem>{
    DiaryToolbarItem.image,
    DiaryToolbarItem.video,
    DiaryToolbarItem.attachment,
    DiaryToolbarItem.recording,
    DiaryToolbarItem.currentTime,
    // 模板正文不发给 AI。
    DiaryToolbarItem.ai,
  };

  @override
  ConsumerState<DiaryTemplateEditorContentTab> createState() =>
      _DiaryTemplateEditorContentTabState();
}

class _DiaryTemplateEditorContentTabState
    extends ConsumerState<DiaryTemplateEditorContentTab> {
  final FocusNode _titleFocus = FocusNode();
  final FocusNode _bodyFocus = FocusNode();
  // 包住悬浮工具栏，自身不可获得焦点：颜色面板的颜色代码输入框拿到焦点时
  // 正文失焦，工具栏仍须留着，否则输入框随之卸载。
  final FocusNode _toolbarFocus = FocusNode(
    debugLabel: 'template-floating-toolbar',
    canRequestFocus: false,
    skipTraversal: true,
  );
  bool _lastFocusedBody = true;

  /// 工具栏面板的上限，布局时按剩余高度写入（见 DiaryToolbarPanelLimit）。
  final ValueNotifier<double> _maxPanelExtent = ValueNotifier<double>(
    double.infinity,
  );

  @override
  void initState() {
    super.initState();
    _titleFocus.addListener(_trackFocus);
    _bodyFocus.addListener(_trackFocus);
    _toolbarFocus.addListener(_trackFocus);
    // 段落选择模式进出时重建：工具栏换成段落操作栏，键盘收起也显示。
    widget.controller.body.blockSelection.active.addListener(_trackFocus);
  }

  void _trackFocus() {
    if (_titleFocus.hasFocus) _lastFocusedBody = false;
    if (_bodyFocus.hasFocus) _lastFocusedBody = true;
    // 工具栏只在正文（或工具栏里的输入框）有焦点时出现。
    setState(() {});
  }

  @override
  void dispose() {
    widget.controller.body.blockSelection.active.removeListener(_trackFocus);
    _titleFocus.dispose();
    _bodyFocus.dispose();
    _toolbarFocus.dispose();
    _maxPanelExtent.dispose();
    super.dispose();
  }

  void _insert(String token) {
    if (_lastFocusedBody) {
      unawaited(
        insertDiaryEditorText(widget.controller.body, token).then((_) {
          if (mounted) _bodyFocus.requestFocus();
        }),
      );
      return;
    }
    final title = widget.controller.titlePattern;
    final value = title.value;
    final text = value.text;
    final selection = value.selection;
    var start = selection.isValid ? selection.start : text.length;
    var end = selection.isValid ? selection.end : text.length;
    // 插入变量会结束输入法组字，保留已显示的组字文本并在其后插入。
    if (value.isComposingRangeValid &&
        !value.composing.isCollapsed &&
        start < value.composing.end &&
        end >= value.composing.start) {
      start = end = value.composing.end;
    }
    title.value = TextEditingValue(
      text: text.replaceRange(start, end, token),
      selection: TextSelection.collapsed(offset: start + token.length),
    );
    _titleFocus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final appearance = ref.watch(diaryTextAppearanceProvider);
    widget.controller.titlePattern.panguSpacing =
        appearance.typography.panguSpacing;
    final titleStyle = appearance.titleStyle(theme.textTheme.headlineSmall);
    final settings = ref.watch(settingsServiceProvider).asData?.value;
    // 工具栏会为旧版排序补全缺项，模板限制和用户隐藏项不能靠截短排序表达。
    final hiddenItems = {
      ...DiaryTemplateEditorContentTab.excludedToolbarItems,
      ...decodeDiaryToolbarHiddenItems(settings?.diaryToolbarHiddenItemsRaw),
    };
    final order = filterEnabledDiaryToolbarOrder(
      decodeDiaryToolbarOrder(settings?.diaryToolbarOrderRaw),
      hiddenItems,
    );
    // 焦点在工具栏内（颜色代码输入框）时不看键盘：交接焦点时输入法可能先收起
    // 再弹出，键盘短暂消失也不能卸载工具栏（与日记编辑页同一口径）。打开
    // “始终显示工具栏”后不看键盘与焦点，接实体键盘时也能排版。
    final alwaysVisible =
        AppPlatform.isDesktop ||
        (settings?.isDiaryToolbarAlwaysVisible ?? false);
    // 段落选择模式里换成段落操作栏：键盘已收起、工具都被隐藏时同样显示。
    final blockMode = widget.controller.body.blockSelection.isActive;
    final showToolbar =
        blockMode ||
        ((alwaysVisible ||
                (widget.keyboardVisible && _bodyFocus.hasFocus) ||
                _toolbarFocus.hasFocus) &&
            order.any((item) => !hiddenItems.contains(item)));
    final savedColors = ref.watch(diarySavedColorsProvider);
    // 只随宽度重建：键盘升降时正文区逐帧变矮，不必逐帧重建整列（见
    // WidthLayoutBuilder；按高度限制面板的那一层仍是 LayoutBuilder）。
    return WidthLayoutBuilder(
      builder: (BuildContext context, double maxWidth) {
        // 正文列每侧的留白；手机上就是原来的 16。
        final gutter = AppContentWidth.gutter(
          maxWidth,
          AppContentWidth.editor,
          minGutter: AppSpacing.l,
        );
        return _buildColumn(
          context,
          gutter: gutter,
          appearance: appearance,
          savedColors: savedColors,
          titleStyle: titleStyle,
          order: order,
          hiddenItems: hiddenItems,
          toolbarSize: DiaryToolbarSize.decode(settings?.diaryToolbarSizeRaw),
          showToolbar: showToolbar,
        );
      },
    );
  }

  Widget _buildColumn(
    BuildContext context, {
    required double gutter,
    required DiaryTextAppearance appearance,
    required DiarySavedColors savedColors,
    required TextStyle? titleStyle,
    required List<DiaryToolbarItem> order,
    required Set<DiaryToolbarItem> hiddenItems,
    required DiaryToolbarSize toolbarSize,
    required bool showToolbar,
  }) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: EdgeInsets.fromLTRB(
            gutter,
            AppSpacing.m,
            gutter,
            AppSpacing.s,
          ),
          child: TextField(
            controller: widget.controller.titlePattern,
            focusNode: _titleFocus,
            style: titleStyle,
            maxLength: 200,
            buildCounter:
                (
                  BuildContext context, {
                  required int currentLength,
                  required bool isFocused,
                  int? maxLength,
                }) => null,
            decoration: InputDecoration(
              filled: false,
              isDense: true,
              contentPadding: const EdgeInsets.fromLTRB(0, 6, 0, 6),
              hintText: l10n.diaryTemplateEditorTitleHint,
              hintStyle: titleStyle?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
              border: UnderlineInputBorder(
                borderSide: BorderSide(color: theme.colorScheme.outlineVariant),
              ),
              enabledBorder: UnderlineInputBorder(
                borderSide: BorderSide(color: theme.colorScheme.outlineVariant),
              ),
              focusedBorder: UnderlineInputBorder(
                borderSide: BorderSide(
                  color: theme.colorScheme.primary,
                  width: 2,
                ),
              ),
            ),
            contextMenuBuilder: appTextContextMenuBuilder,
          ),
        ),
        // 变量条自带 16 的左右边距，宽窗口里只补多出来的留白。
        Padding(
          padding: EdgeInsets.symmetric(horizontal: gutter - AppSpacing.l),
          child: DiaryTemplateVariableBar(onInsert: _insert),
        ),
        Expanded(
          // 键盘、标题和变量条都已扣除；按这里的剩余高度限制面板，给正文
          // 留出至少一行与触控空间，避免展开后把虚拟列表压到零高度。上限在
          // 布局时写入，编辑器与工具栏不随键盘升降逐帧重建。
          child: DiaryToolbarPanelLimit(
            limit: _maxPanelExtent,
            extentOf: (context, constraints) {
              final editorMinHeight = math.max(
                kMinInteractiveDimension,
                appearance.typography.fontSize *
                    appearance.typography.lineHeight,
              );
              return math.min(
                MediaQuery.sizeOf(context).height / 3,
                math.max(
                  0.0,
                  constraints.maxHeight -
                      diaryToolbarBarHeight(toolbarSize.scale) -
                      AppSpacing.s -
                      editorMinHeight,
                ),
              );
            },
            child: Column(
              children: [
                Expanded(
                  // 边距交给编辑器本身：段落把手画在页面左边距里，边距包在
                  // 外面时把手只能压在文字上。
                  child: DiaryEditor(
                    controller: widget.controller.body,
                    appearance: appearance,
                    focusNode: _bodyFocus,
                    placeholder: l10n.diaryTemplateEditorBodyHint,
                    padding: EdgeInsets.symmetric(horizontal: gutter),
                    header: const SizedBox(height: 12),
                    footer: const SizedBox(height: 24),
                    // 工具栏在正文下方，不遮挡正文。上游移动端仍会自动滚动，
                    // 沿用悬浮工具栏的 80dp 边缘区时，矮视口放不下目标矩形，
                    // 零时长滚动就会在微任务里反复换向，阻塞整个 UI。
                    autoScrollEdgeOffset: 0,
                  ),
                ),
                if (showToolbar)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      kDiaryFloatingToolbarInset,
                      0,
                      kDiaryFloatingToolbarInset,
                      AppSpacing.s,
                    ),
                    child: CenteredContent(
                      maxWidth: AppContentWidth.editor,
                      child: SnackBarClearanceArea(
                        child: DiaryFloatingToolbarSurface(
                          child: Focus(
                            focusNode: _toolbarFocus,
                            child: DiaryFloatingToolbar(
                              controller: widget.controller.body,
                              order: order,
                              hiddenItems: hiddenItems,
                              maxPanelExtent: _maxPanelExtent,
                              savedColors: savedColors,
                              onEditSavedColors: ref
                                  .read(diarySavedColorsProvider.notifier)
                                  .edit,
                              size: toolbarSize,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
