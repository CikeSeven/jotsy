import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:node_diary/ui/diaries/controllers/diary_editor_controller.dart'
    as editor;
import 'package:node_diary/app/theme/expressive_motion.dart';
import 'package:node_diary/core/database/diary_blocks/diary_blocks_schema.dart';
import 'package:node_diary/core/services/diary_media_storage_service.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/diaries/controllers/diary_block_editing.dart';
import 'package:node_diary/ui/diaries/controllers/diary_callout_editing.dart';
import 'package:node_diary/ui/diaries/controllers/diary_list_style_editing.dart';
import 'package:node_diary/ui/diaries/controllers/diary_media_import_controller.dart';
import 'package:node_diary/ui/diaries/controllers/diary_table_editing.dart';
import 'package:node_diary/ui/diaries/models/diary_material_colors.dart';
import 'package:node_diary/ui/diaries/models/diary_saved_colors.dart';
import 'package:node_diary/ui/diaries/models/diary_text_colors.dart';
import 'package:node_diary/ui/diaries/models/diary_toolbar_layout.dart';
import 'package:node_diary/ui/diaries/models/diary_toolbar_preferences.dart';
import 'package:node_diary/ui/diaries/models/diary_toolbar_size.dart';
import 'package:node_diary/ui/diaries/widgets/diary_block_actions/diary_block_action_bar.dart';
import 'package:node_diary/ui/diaries/widgets/diary_callout/diary_callout_panel.dart';
import 'package:node_diary/ui/diaries/widgets/diary_code_block/diary_code_block_panel.dart';
import 'package:node_diary/ui/diaries/widgets/diary_code_block/diary_toolbar_code_block_button.dart';
import 'package:node_diary/ui/diaries/widgets/diary_color_panel/diary_color_host.dart';
import 'package:node_diary/ui/diaries/widgets/diary_color_panel/diary_color_panel.dart';
import 'package:node_diary/ui/diaries/widgets/diary_color_panel/diary_toolbar_color_button.dart';
import 'package:node_diary/ui/diaries/widgets/diary_list_style/diary_list_style_panel.dart';
import 'package:node_diary/ui/diaries/widgets/diary_table/diary_table_panel.dart';
import 'package:node_diary/ui/diaries/widgets/diary_table/diary_toolbar_table_button.dart';
import 'package:node_diary/ui/diaries/widgets/diary_text_style/diary_text_style_panel.dart';
import 'package:node_diary/ui/diaries/widgets/diary_text_style/diary_text_style_panels.dart';
import 'package:node_diary/ui/diaries/widgets/diary_toolbar_config.dart';
import 'package:node_diary/ui/diaries/widgets/diary_toolbar_media_button.dart';
import 'package:node_diary/ui/diaries/widgets/diary_toolbar_more_button.dart';
import 'package:node_diary/ui/diaries/widgets/diary_toolbar_more_panel.dart';
import 'package:node_diary/ui/widgets/expressive_menu/ios_expressive_menu.dart';
import 'package:node_diary/ui/widgets/glass/ios_liquid_glass_toolbar.dart';

part 'diary_floating_toolbar_bar.dart';
part 'diary_floating_toolbar_blocks.dart';
part 'diary_floating_toolbar_callout.dart';
part 'diary_floating_toolbar_code.dart';
part 'diary_floating_toolbar_list.dart';
part 'diary_floating_toolbar_native.dart';
part 'diary_floating_toolbar_table.dart';
part 'diary_floating_toolbar_text_style.dart';

/// 卡片内正在展开的面板。
enum _ToolbarPanel {
  none,
  more,
  color,
  code,
  list,
  heading,
  align,
  fontSize,
  callout,
  table,
}

/// 编辑页悬浮工具栏：一排放得下的工具常驻，其余收进「更多」面板就地展开；
/// 文字颜色 / 背景颜色在同一位置展开颜色面板，光标在代码块里时代码块工具
/// 展开代码块面板，光标在列表里时列表工具展开列表样式面板。
///
/// - 输入：工具顺序与隐藏项、正文控制器、各工具回调。卡片外观（表面、圆角、
///   阴影）由编辑页提供，这里只排布卡片内的内容；
/// - 输出：[onPanelExtentChanged] 报告面板展开后的目标高度（收起或卸载后为 0），
///   编辑页据此给正文末尾让位，并把光标滚到面板上方；
/// - 状态：展开哪块面板只在本次挂载内有效。工具栏随键盘收起而卸载，下次从
///   收起态开始；录音面板打开时立即收起，两块浮层不叠在一起。
///
/// 面板在卡片内部展开而不走 BottomSheet / 对话框：新路由会抢走焦点、收起
/// 键盘，而这条工具栏本身就跟着键盘显示，会连同面板一起消失。
///
/// 面板状态机（[_panel] / [_colorTarget] / [_panelFromMore]）：
/// - 「更多」按钮的展开态 = 「更多」面板开着，或颜色 / 代码块面板是从「更多」
///   里点开的（用户眼里仍在「更多」之内）。点按：展开态 → 收起；颜色面板开着
///   → 换回「更多」；否则打开「更多」；
/// - 常驻的颜色工具：颜色面板正为它的目标、且不是从「更多」打开时再点收起，
///   其余情况都切到它的目标；「更多」里的颜色工具一律切到颜色面板并记下来源；
/// - 代码块工具：选区没碰到代码块时只把当前行转为代码块，面板原样不动；
///   碰到时与颜色工具同一套路由（常驻的再点收起，「更多」里的记下来源）。
///   面板开着时选区离开所有代码块（含退出、转为正文）即收起，从「更多」
///   打开的回到「更多」（见 diary_floating_toolbar_code.dart）；
/// - 有序 / 无序列表工具：选区不全是这种列表时转为列表，全是时打开列表面板，
///   路由同代码块；面板随选区换成另一种列表或收起（见
///   diary_floating_toolbar_list.dart）；
/// - 提示块工具：选区不在提示块里时转为提示块，在时打开提示块面板，路由同
///   代码块；面板随选区离开提示块收起（见 diary_floating_toolbar_callout.dart）；
/// - 表格工具：光标不在表格里时插入表格，在时打开表格面板，路由同代码块；
///   面板随选区离开表格收起（见 diary_floating_toolbar_table.dart）；
/// - 标题、对齐、字号工具：点按即打开各自的面板，路由同颜色工具；面板不随
///   选区收起，只跟着显示选区当前的取值（见
///   diary_floating_toolbar_text_style.dart）；
/// - 面板之间切换（更多 ↔ 颜色 / 代码块）时外层展开系数保持 1，高度由 AnimatedSize
///   补间、内容交叉淡入，新的目标高度立即报告（变高时编辑页随即揭示光标）；
/// - 颜色面板的页签（[_colorMode]：色板 / 色系 / 自定义）与色系页看的色系
///   （[_materialFamily]）记在这里，本次挂载内切换目标、收起再打开都沿用；
///   各页高度不同时（宽屏），切换同样立即报告新高度。
///
/// 工具栏大小（[size]）只缩放一排与「更多」面板里的工具格（见 [_scaledTool]）
/// 与排布用的格宽、行高；颜色、代码块等面板的内容保持原尺寸。
///
/// 段落选择模式（`DiaryBlockSelection.active`）里整张卡片换成段落操作栏
/// （[DiaryBlockActionBar]，见 diary_floating_toolbar_blocks.dart）。
class DiaryFloatingToolbar extends StatefulWidget {
  const DiaryFloatingToolbar({
    super.key,
    required this.controller,
    required this.order,
    this.hiddenItems = const <DiaryToolbarItem>{},
    this.currentTimeFormatPattern,
    this.onRecordingPressed,
    this.recordingOpen = false,
    this.onAiPressed,
    this.aiOpen = false,
    this.mediaImportController,
    this.onMediaPressed,
    this.onCameraPressed,
    this.onPanelExtentChanged,
    this.maxPanelExtent,
    this.savedColors = DiarySavedColors.empty,
    this.onEditSavedColors,
    this.size = DiaryToolbarSize.standard,
  });

  final editor.DiaryEditorController controller;
  final List<DiaryToolbarItem> order;
  final Set<DiaryToolbarItem> hiddenItems;

  /// 工具栏大小（设置里的本机偏好）。
  final DiaryToolbarSize size;
  final String? currentTimeFormatPattern;
  final VoidCallback? onRecordingPressed;
  final bool recordingOpen;

  /// AI 写作工具：null 时工具停用（编辑页在 AI 不可用时不传，工具本身也
  /// 已被剔除）；[aiOpen] 为面板正开着，工具显示选中态。
  final VoidCallback? onAiPressed;
  final bool aiOpen;

  /// 媒体控制器由编辑页持有：系统选择器收起键盘时工具栏会卸载，导入不能跟着
  /// 取消。这里只读取它的进行中状态。
  final DiaryMediaImportController? mediaImportController;
  final void Function(DiaryMediaKind)? onMediaPressed;

  /// 拍照（图片）/ 录像（视频）。给出时图片与视频按钮点按先弹出来源菜单
  /// （[DiaryToolbarMediaSourceButton]）；null（不支持拍摄的平台）时按钮
  /// 仍直接打开选择器。
  final void Function(DiaryMediaKind)? onCameraPressed;

  /// 面板目标高度（含分隔线）变化时回调：展开为面板高度，收起或卸载后为 0。
  final ValueChanged<double>? onPanelExtentChanged;

  /// 面板（含分隔线）最多占多高，超出部分在面板内纵向滚动；null 为不限。
  ///
  /// 用可监听的值而不是数值：上限随软键盘升降逐帧变化，作为参数传入时整条
  /// 工具栏会跟着逐帧重建。面板收着时用不到它，只有面板展开期间才随它
  /// 重建（由 `DiaryToolbarPanelLimit` 在布局时写入）。
  final ValueListenable<double>? maxPanelExtent;

  /// 跨日记保存的“我的颜色”：色板页预设下方一行，排在本篇用过的颜色之前。
  final DiarySavedColors savedColors;

  /// 改写我的颜色（自定义页保存、色板里移除或收藏），由编辑页交给 provider
  /// 在最新记录上执行；为 null 时面板里的改动不保存。
  final ValueChanged<DiarySavedColorsEdit>? onEditSavedColors;

  @override
  State<DiaryFloatingToolbar> createState() => _DiaryFloatingToolbarState();
}

class _DiaryFloatingToolbarState extends State<DiaryFloatingToolbar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _panelController = AnimationController(
    vsync: this,
  );

  /// 尺寸与透明度都不越界：SizeTransition 的系数一旦超过 1，面板下方会多出
  /// 一截空白，所以这里不用弹簧曲线。
  late final CurvedAnimation _panelAnimation = CurvedAnimation(
    parent: _panelController,
    curve: ExpressiveMotion.effects,
    reverseCurve: ExpressiveMotion.exit,
  );

  _ToolbarPanel _panel = _ToolbarPanel.none;

  /// 最近一次展开的内容：收起动画期间沿用它，面板随卡片收拢而不是先变空。
  _ToolbarPanel _content = _ToolbarPanel.none;
  DiaryColorTarget _colorTarget = DiaryColorTarget.text;

  /// 「更多」之外的面板（颜色、代码块、列表、标题、对齐、字号、提示块）
  /// 是不是从「更多」里点开的。
  bool _panelFromMore = false;

  /// 列表面板对应的列表块类型（有序或无序）。
  String _listType = kDiaryBlockNumberedList;
  DiaryColorPanelMode _colorMode = DiaryColorPanelMode.swatches;

  /// 色系页上次看的色系。只在下次建页时读取，改动不需要重建工具栏。
  DiaryMaterialFamily _materialFamily = DiaryMaterialFamily.red;

  /// 这篇日记里用过的非预设颜色（我的颜色一行接在已保存的后面）。只在打开
  /// 颜色面板、切换目标与回到色板时扫描，不随每次输入重算。
  List<Color> _documentColors = const <Color>[];

  /// 最近一次构建时的排布与宽度：点按发生在构建之外，要立即算出新面板的
  /// 目标高度报告给编辑页。
  DiaryToolbarLayout? _layout;
  double _width = 0;

  /// 已经报告给编辑页的高度，避免重复回调。
  double _reportedExtent = 0;

  double get _maxPanelExtent => widget.maxPanelExtent?.value ?? double.infinity;

  /// 上限由祖先 DiaryToolbarPanelLimit 的 LayoutBuilder 写入。该布局构建
  /// 作用域允许标脏尚未布局的后代，因此展开时要在当前帧刷新；推到帧后会让
  /// 缩窗首帧沿用旧高度并溢出。收着时仍不重建整条工具栏。
  void _handleMaxPanelExtentChanged() {
    final layout = _layout;
    if (layout == null) return;
    if (_visiblePanel(layout) == _ToolbarPanel.none &&
        (_panel != _ToolbarPanel.none || _panelController.isDismissed)) {
      return;
    }
    setState(() {});
  }

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_handleSelectionChanged);
    widget.controller.blockSelection.active.addListener(_handleBlockMode);
    widget.maxPanelExtent?.addListener(_handleMaxPanelExtentChanged);
  }

  @override
  void didUpdateWidget(covariant DiaryFloatingToolbar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_handleSelectionChanged);
      oldWidget.controller.blockSelection.active.removeListener(
        _handleBlockMode,
      );
      widget.controller.addListener(_handleSelectionChanged);
      widget.controller.blockSelection.active.addListener(_handleBlockMode);
    }
    if (oldWidget.maxPanelExtent != widget.maxPanelExtent) {
      oldWidget.maxPanelExtent?.removeListener(_handleMaxPanelExtentChanged);
      widget.maxPanelExtent?.addListener(_handleMaxPanelExtentChanged);
    }
    // 录音面板打开时直接收起、不播收起动画：外层 AnimatedSize 会把“面板消失 +
    // 录音面板插入”当作一次尺寸变化统一补间；若内层同时逐帧收拢，外层只能
    // 逐帧追随内层，录音面板的插入过渡就没了。目标高度在本次 build 里报告。
    // AI 写作面板打开时同理（它与录音面板在同一位置）。
    final bottomPanelOpened =
        (widget.recordingOpen && !oldWidget.recordingOpen) ||
        (widget.aiOpen && !oldWidget.aiOpen);
    if (bottomPanelOpened && _panel != _ToolbarPanel.none) {
      _panel = _ToolbarPanel.none;
      _panelController.value = 0;
    }
  }

  @override
  void dispose() {
    // 卸载发生在构建收尾阶段，此时回调会让编辑页在锁定的树上刷新，改到下一帧。
    _reportExtent(0, deferred: true);
    widget.controller.removeListener(_handleSelectionChanged);
    widget.controller.blockSelection.active.removeListener(_handleBlockMode);
    widget.maxPanelExtent?.removeListener(_handleMaxPanelExtentChanged);
    _panelAnimation.dispose();
    _panelController.dispose();
    super.dispose();
  }

  /// 类成员而非扩展方法：注册与注销要用同一个函数对象。
  ///
  /// 通知可能落在构建阶段（编辑器在布局中纠正选区）：此时改状态会在锁定的
  /// 树上 setState，并让编辑页在构建中刷新，所以推到这一帧结束后再检查。
  void _handleSelectionChanged() {
    if (_panel != _ToolbarPanel.code &&
        _panel != _ToolbarPanel.list &&
        _panel != _ToolbarPanel.callout &&
        _panel != _ToolbarPanel.table) {
      return;
    }
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (mounted) _handleSelectionChanged();
      });
      return;
    }
    switch (_panel) {
      case _ToolbarPanel.code:
        _syncCodePanelWithSelection();
      case _ToolbarPanel.callout:
        _syncCalloutPanelWithSelection();
      case _ToolbarPanel.table:
        _syncTablePanelWithSelection();
      default:
        _syncListPanelWithSelection();
    }
  }

  double get _scale => widget.size.scale;

  bool get _moreExpanded =>
      _panel == _ToolbarPanel.more ||
      (_panel != _ToolbarPanel.none && _panelFromMore);

  /// 当前排布下实际显示的面板：横竖屏切换后全部放得下时，「更多」面板没有
  /// 位置，暂不显示，回到放不下时按用户上次的选择恢复。
  _ToolbarPanel _visiblePanel(DiaryToolbarLayout layout) =>
      _panel == _ToolbarPanel.more && !layout.hasOverflow
      ? _ToolbarPanel.none
      : _panel;

  void _toggleMore() {
    if (_moreExpanded) {
      _setPanel(_ToolbarPanel.none);
    } else {
      _setPanel(_ToolbarPanel.more);
    }
  }

  void _handleColorTool(DiaryColorTarget target, {required bool fromMore}) {
    if (!fromMore &&
        _panel == _ToolbarPanel.color &&
        _colorTarget == target &&
        !_panelFromMore) {
      _setPanel(_ToolbarPanel.none);
      return;
    }
    final rescan = _panel != _ToolbarPanel.color || _colorTarget != target;
    _colorTarget = target;
    _panelFromMore = fromMore;
    if (rescan) _scanDocumentColors();
    _setPanel(_ToolbarPanel.color);
  }

  void _handleColorModeChanged(DiaryColorPanelMode mode) {
    if (mode == _colorMode) return;
    setState(() {
      _colorMode = mode;
      // 回到色板时把刚在色系页或自定义页写进正文的颜色排进来。
      if (mode == DiaryColorPanelMode.swatches) _scanDocumentColors();
    });
    _reportExtent(_targetExtent());
  }

  void _handleEditSavedColors(DiarySavedColorsEdit edit) {
    widget.onEditSavedColors?.call(edit);
  }

  void _scanDocumentColors() {
    _documentColors = collectDiaryDocumentColors(
      widget.controller.document,
      _colorTarget,
    );
  }

  /// 列表面板换成另一种列表的样式（扩展里不能直接 setState）：两种列表的
  /// 格子数不同，宽度一定时行数可能变，立即报告新高度。
  void _showListType(String type) {
    setState(() => _listType = type);
    _reportExtent(_targetExtent());
  }

  void _setPanel(_ToolbarPanel next) {
    setState(() {
      _panel = next;
      if (next != _ToolbarPanel.none) _content = next;
    });
    _panelController.duration = ExpressiveMotion.duration(
      context,
      ExpressiveMotion.medium,
    );
    if (next == _ToolbarPanel.none) {
      _panelController.reverse();
    } else {
      _panelController.forward();
    }
    // 点按发生在构建之外，立即报告：编辑页在面板开始展开（或换内容）的同一帧
    // 让出空间。
    _reportExtent(_targetExtent());
  }

  void _reportExtent(double extent, {bool deferred = false}) {
    if (extent == _reportedExtent) {
      return;
    }
    _reportedExtent = extent;
    final callback = widget.onPanelExtentChanged;
    if (callback == null) {
      return;
    }
    if (deferred) {
      WidgetsBinding.instance.addPostFrameCallback((_) => callback(extent));
    } else {
      callback(extent);
    }
  }

  /// 面板内容的宽度：卡片宽度扣掉左右留白。
  double get _panelInnerWidth => _width - 2 * kDiaryToolbarHorizontalPadding;

  DiaryColorGridLayout _colorGrid() =>
      DiaryColorGridLayout.resolve(innerWidth: _panelInnerWidth);

  /// 面板内容实际占的高度（已按 [DiaryFloatingToolbar.maxPanelExtent] 夹住）。
  double _bodyHeight(_ToolbarPanel panel) {
    final layout = _layout;
    if (layout == null) return 0;
    return switch (panel) {
      _ToolbarPanel.none => 0,
      _ToolbarPanel.more => diaryToolbarMorePanelBodyHeight(
        layout.overflowRows.length,
        _maxPanelExtent,
        scale: _scale,
      ),
      _ToolbarPanel.color => diaryToolbarPanelBodyLimit(
        diaryColorPanelNaturalHeight(_colorMode, _colorGrid()),
        _maxPanelExtent,
      ),
      _ToolbarPanel.code => diaryToolbarPanelBodyLimit(
        kDiaryCodeBlockPanelHeight,
        _maxPanelExtent,
      ),
      _ToolbarPanel.list => diaryToolbarPanelBodyLimit(
        diaryListStylePanelHeight(_panelInnerWidth, _listType),
        _maxPanelExtent,
      ),
      _ToolbarPanel.heading || _ToolbarPanel.align || _ToolbarPanel.fontSize =>
        diaryToolbarPanelBodyLimit(kDiaryTextStylePanelHeight, _maxPanelExtent),
      _ToolbarPanel.callout => diaryToolbarPanelBodyLimit(
        kDiaryCalloutPanelHeight,
        _maxPanelExtent,
      ),
      _ToolbarPanel.table => diaryToolbarPanelBodyLimit(
        kDiaryTablePanelHeight,
        _maxPanelExtent,
      ),
    };
  }

  /// 当前选择下的面板目标高度（含外框），收起为 0。
  double _targetExtent() {
    final layout = _layout;
    if (layout == null) return 0;
    if (_maxPanelExtent <= kDiaryToolbarPanelChrome) return 0;
    final panel = _visiblePanel(layout);
    if (panel == _ToolbarPanel.none) return 0;
    return kDiaryToolbarPanelChrome + _bodyHeight(panel);
  }

  /// 段落选择模式进出（类成员而非扩展方法：注册与注销要用同一个函数对象）。
  /// 进入时收起正在展开的面板（不播动画：卡片内容整个换成段落操作栏）；
  /// 两边的高度报告交接：工具栏记成 0，与操作栏卸载时报告的一致，退出后
  /// 工具栏回到收起态、下次构建照常报告自己的高度。
  void _handleBlockMode() {
    if (!mounted) return;
    if (widget.controller.blockSelection.isActive) {
      _panel = _ToolbarPanel.none;
      _content = _ToolbarPanel.none;
      _panelFromMore = false;
      _panelController.value = 0;
    }
    _reportedExtent = 0;
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    if (widget.controller.blockSelection.isActive) {
      return _buildBlockActionBar();
    }
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable?>[widget.mediaImportController]),
      builder: (BuildContext context, Widget? child) => LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) =>
            _buildContent(context, constraints.maxWidth),
      ),
    );
  }

  Widget _buildContent(BuildContext context, double width) {
    // AI 写作工具只在宿主给出处理（AI 可用的编辑页）时出现；模板编辑页等
    // 不给的地方不画一个点了没反应的按钮，排布也不为它留格子。
    final items = filterEnabledDiaryToolbarOrder(
      widget.order,
      <DiaryToolbarItem>{
        ...widget.hiddenItems,
        if (widget.onAiPressed == null) DiaryToolbarItem.ai,
      },
    );
    if (items.isEmpty) {
      _reportExtent(0, deferred: true);
      return const SizedBox.shrink();
    }
    final layout = resolveDiaryToolbarLayout(
      items,
      width: width,
      scale: _scale,
    );
    _layout = layout;
    _width = width;
    _reportExtent(_targetExtent(), deferred: true);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        _buildPanelArea(context, layout),
        SizedBox(
          height: diaryToolbarBarHeight(_scale),
          child: _buildBar(context, layout, width),
        ),
      ],
    );
  }

  /// 面板区：展开 / 收起由 [_panelController] 驱动（SizeTransition 顶端对齐 +
  /// 淡入），面板之间切换时外框不动，内容高度补间、内容交叉淡入。
  Widget _buildPanelArea(BuildContext context, DiaryToolbarLayout layout) {
    if (_maxPanelExtent <= kDiaryToolbarPanelChrome) {
      return const SizedBox.shrink();
    }
    final visible = _visiblePanel(layout);
    // 「更多」因排布变化暂时没有位置时整块不显示，不播动画。
    if (visible == _ToolbarPanel.none && _panel != _ToolbarPanel.none) {
      return const SizedBox.shrink();
    }
    final showPanel =
        visible != _ToolbarPanel.none || !_panelController.isDismissed;
    final content = visible == _ToolbarPanel.none ? _content : visible;
    return AnimatedBuilder(
      animation: _panelController,
      child: showPanel && content != _ToolbarPanel.none
          ? DiaryToolbarPanelFrame(
              contentKey: content,
              maxBodyHeight: diaryToolbarPanelBodyLimit(
                double.infinity,
                _maxPanelExtent,
              ),
              child: _buildPanelContent(context, layout, content),
            )
          : null,
      // 收起动画播完（dismissed）才移出树，收起过程中内容随卡片一起收拢。
      builder: (BuildContext context, Widget? panel) {
        if (panel == null ||
            (_panel == _ToolbarPanel.none && _panelController.isDismissed)) {
          return const SizedBox.shrink();
        }
        // 顶端对齐：面板像从工具栏后方被拉出，内容随卡片上沿一起上移。
        return SizeTransition(
          sizeFactor: _panelAnimation,
          alignment: Alignment.topCenter,
          child: FadeTransition(opacity: _panelAnimation, child: panel),
        );
      },
    );
  }

  Widget _buildPanelContent(
    BuildContext context,
    DiaryToolbarLayout layout,
    _ToolbarPanel content,
  ) {
    return switch (content) {
      _ToolbarPanel.color => DiaryColorPanel(
        host: DiaryEditorColorHost(widget.controller),
        target: _colorTarget,
        mode: _colorMode,
        onModeChanged: _handleColorModeChanged,
        grid: _colorGrid(),
        savedColors: widget.savedColors.forTarget(_colorTarget),
        documentColors: _documentColors,
        bodyHeight: _bodyHeight(_ToolbarPanel.color),
        active: _panel == _ToolbarPanel.color,
        onEditSavedColors: _handleEditSavedColors,
        materialFamily: _materialFamily,
        onMaterialFamilyChanged: (DiaryMaterialFamily family) =>
            _materialFamily = family,
      ),
      _ToolbarPanel.code => DiaryCodeBlockPanel(
        controller: widget.controller,
        bodyHeight: _bodyHeight(_ToolbarPanel.code),
        onClose: _closeCodePanel,
      ),
      _ToolbarPanel.list => DiaryListStylePanel(
        controller: widget.controller,
        type: _listType,
        innerWidth: _panelInnerWidth,
        bodyHeight: _bodyHeight(_ToolbarPanel.list),
        onClose: _closeListPanel,
      ),
      _ToolbarPanel.heading => DiaryHeadingPanel(
        controller: widget.controller,
        bodyHeight: _bodyHeight(_ToolbarPanel.heading),
      ),
      _ToolbarPanel.align => DiaryAlignPanel(
        controller: widget.controller,
        bodyHeight: _bodyHeight(_ToolbarPanel.align),
      ),
      _ToolbarPanel.fontSize => DiaryFontSizePanel(
        controller: widget.controller,
        bodyHeight: _bodyHeight(_ToolbarPanel.fontSize),
      ),
      _ToolbarPanel.callout => DiaryCalloutPanel(
        controller: widget.controller,
        bodyHeight: _bodyHeight(_ToolbarPanel.callout),
        onClose: _closeCalloutPanel,
      ),
      _ToolbarPanel.table => DiaryTablePanel(
        controller: widget.controller,
        bodyHeight: _bodyHeight(_ToolbarPanel.table),
        onClose: _closeTablePanel,
      ),
      _ => DiaryToolbarMorePanel(
        rows: layout.overflowRows,
        bodyHeight: _bodyHeight(_ToolbarPanel.more),
        scale: _scale,
        cell: (DiaryToolbarItem item) =>
            _overflowCell(context, _toolAction(item, fromMore: true), layout),
      ),
    };
  }
}
