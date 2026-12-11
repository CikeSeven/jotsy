import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../core/database/diary_blocks/diary_link_target.dart';
import '../../../core/database/mind_map/mind_map_rich_text.dart';
import '../../../core/database/mind_map/mind_map_schema.dart';
import '../../../core/database/mind_map/mind_map_text.dart';
import '../../../core/services/app_platform.dart';
import '../../../l10n/app_localizations.dart';
import '../../app_surface/widgets/app_glass_scope.dart';
import '../../app_surface/widgets/app_glass_surface.dart';
import '../../diaries/controllers/diary_link_open_flow.dart';
import '../../diaries/providers/diary_typography_provider.dart';
import '../../diaries/widgets/diary_floating_toolbar_surface.dart';
import '../../settings/providers/app_features_provider.dart';
import '../../settings/widgets/external_link.dart';
import '../../widgets/expressive_menu/expressive_menu.dart';
import '../../widgets/floating_top_bar/floating_top_bar_host.dart';
import '../../widgets/keyboard_visibility.dart';
import '../../widgets/snack_bar_clearance.dart';
import '../../ai/models/ai_preference_parts.dart';
import '../../ai/providers/ai_providers.dart';
import '../controllers/mind_map_ai_scope.dart';
import '../controllers/mind_map_ai_session.dart';
import '../controllers/mind_map_clipboard.dart';
import '../controllers/mind_map_editing_controller.dart';
import '../controllers/mind_map_image_flow.dart';
import '../controllers/mind_map_io_flow.dart';
import '../controllers/mind_map_link_flow.dart';
import '../controllers/mind_map_viewport_controller.dart';
import '../models/mind_map_templates.dart';
import '../layout/mind_map_node_content.dart';
import '../sections/mind_map_ai_sheet.dart';
import '../sections/mind_map_node_sheets.dart';
import '../sections/mind_map_style_sheet.dart';
import '../viewmodels/mind_map_hit_test.dart';
import '../viewmodels/mind_map_look.dart';
import 'mind_map_accessory_bars.dart';
import 'mind_map_canvas.dart';
import 'mind_map_dock.dart';
import 'mind_map_format_bar.dart';
import 'mind_map_outline_view.dart';
import 'mind_map_starter_card.dart';

/// 导图编辑工作区：画布或大纲（切换在宿主顶栏的中间岛，见
/// `MindMapPageScaffold`）+ 底部工具坞 + 起步卡 + 键盘附件条 + 缩放胶囊，
/// 以及桌面快捷键与节点的右键 / 长按菜单。导图日记的编辑页与正文里嵌入
/// 导图的全屏编辑页共用它，宿主只负责外框（顶栏）与保存。
///
/// 顶栏显隐：画布被手指 / 触控板拖动、捏合或滚轮移动时冒泡
/// [FloatingTopBarRevealNotification] 请求浮岛收起，点画布或大纲的空白处
/// 请求浮出（大纲滚动由宿主按滚动通知处理）；不在浮岛顶栏下时没有效果。
///
/// 输入：编辑会话 [controller]（宿主持有，改动经它的 `onChanged` 写回）、
/// 被顶栏盖住的高度 [topInset]。[onConvertBack] 给出时空图起步卡里有
/// “转回文字日记”。[readOnly] 时只能平移缩放（查看页）。
///
/// 桌面快捷键（只在 `AppPlatform.isDesktop`，编辑文字时一律交给输入框）：
/// Tab / Insert 子主题、Enter 同级（Shift + Enter 加在前面）、Delete /
/// Backspace 删除、F2 / 空格编辑、方向键在节点间移动、Ctrl / ⌘ + Z / Y /
/// Shift + Z 撤销重做、Ctrl / ⌘ + 0 适应屏幕、+ / − 缩放、Ctrl / ⌘ + 1 实际
/// 大小、Ctrl / ⌘ + / 收起或展开、Ctrl / ⌘ + C / X / V 复制剪切粘贴、Esc
/// 取消选中（没选中时交给页面返回）。编辑文字时底部的工具坞换成格式条
/// [MindMapFormatBar]，Ctrl / ⌘ + B / I / U、Ctrl / ⌘ + Shift + S 设局部
/// 样式（由输入框处理，见 `inlineFormatShortcut`）。
///
/// 节点里的备注与链接标记：点备注打开备注面板（只读时只能看），点链接打开
/// 网址或日记（日记链接经 `openDiaryLinkTarget`）。
class MindMapWorkspace extends ConsumerStatefulWidget {
  const MindMapWorkspace({
    super.key,
    required this.controller,
    this.topInset = 0,
    this.onConvertBack,
    this.readOnly = false,
  });

  final MindMapEditingController controller;
  final double topInset;
  final VoidCallback? onConvertBack;
  final bool readOnly;

  @override
  ConsumerState<MindMapWorkspace> createState() => MindMapWorkspaceState();
}

class MindMapWorkspaceState extends ConsumerState<MindMapWorkspace> {
  final MindMapViewportController _viewport = MindMapViewportController();
  final GlobalKey<MindMapCanvasState> _canvas = GlobalKey<MindMapCanvasState>();
  final GlobalKey<ExpressiveMenuAnchorState> _nodeMenu =
      GlobalKey<ExpressiveMenuAnchorState>();
  final ValueNotifier<double> _keyboardInset = ValueNotifier<double>(0);
  final FocusNode _focus = FocusNode(debugLabel: 'mind-map-workspace');
  String? _menuNodeId;

  /// 底部工具坞占的高度（含与屏幕底边的间距）。
  static const double _dockReserve = 92;

  MindMapEditingController get _controller => widget.controller;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onControllerChanged);
    _controller.placedRootSides = _placedRootSides;
  }

  @override
  void didUpdateWidget(MindMapWorkspace oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onControllerChanged);
      _detachPlacedSides(oldWidget.controller);
      widget.controller.addListener(_onControllerChanged);
      widget.controller.placedRootSides = _placedRootSides;
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_onControllerChanged);
    _detachPlacedSides(_controller);
    _viewport.dispose();
    _keyboardInset.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _onControllerChanged() {
    if (!mounted) return;
    // 结束编辑后把键盘焦点收回工作区，快捷键接着可用。
    if (_controller.editingId == null &&
        AppPlatform.isDesktop &&
        !_focus.hasFocus &&
        (FocusManager.instance.primaryFocus == null ||
            FocusManager.instance.primaryFocus?.context == null)) {
      _focus.requestFocus();
    }
    setState(() {});
  }

  /// 画布上各分支此刻在哪一侧；大纲视图没有画布，为 null（不固定）。
  Map<String, String>? _placedRootSides() =>
      _canvas.currentState?.scene?.rootSides;

  void _detachPlacedSides(MindMapEditingController controller) {
    if (controller.placedRootSides == _placedRootSides) {
      controller.placedRootSides = null;
    }
  }

  /// 请求宿主的浮岛顶栏收起或浮出（见类注释）。
  void _requestTopBar({required bool revealed}) {
    FloatingTopBarRevealNotification(revealed: revealed).dispatch(context);
  }

  /// 适应屏幕（顶栏按钮等外部入口用）。
  void fitToScreen() => _canvas.currentState?.fitToScreen();

  void _openStyle() {
    _controller.stopEditing();
    showMindMapStyleSheet(context, _controller);
  }

  void _applyTemplate(MindMapTemplate template) {
    _controller.commit(
      template.applyTo(_controller.document, context.l10n),
      select: null,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => fitToScreen());
  }

  void _openNodeStyle(String id) {
    _controller.stopEditing();
    final look = MindMapLook.of(context, _controller.document);
    showMindMapNodeStyleSheet(context, _controller, id, look.palette);
  }

  /// AI 入口在这里可用：宿主提供了私密判断（[MindMapAiScope]）、AI 写作
  /// 模块可用、不是只读。
  bool _aiReady(BuildContext context) =>
      !widget.readOnly &&
      MindMapAiScope.maybeOf(context) != null &&
      ref.watch(aiModuleAvailableProvider(AiModule.writing));

  /// 先经宿主判断这篇日记能不能用 AI（不能时宿主自己提示），再打开面板。
  Future<void> _openAi(MindMapAiTask task, {String? nodeId}) async {
    final scope = MindMapAiScope.maybeOf(context);
    if (scope == null) return;
    _controller.stopEditing();
    if (!await scope.allowed() || !mounted) return;
    await showMindMapAiSheet(
      context,
      task: task,
      controller: _controller,
      nodeId: nodeId,
    );
    if (mounted && task == MindMapAiTask.generate) {
      WidgetsBinding.instance.addPostFrameCallback((_) => fitToScreen());
    }
  }

  void _openInsert(String id) {
    _controller.stopEditing();
    showMindMapInsertSheet(context, _controller, id);
  }

  /// 在编辑文字途中打开某个节点面板，关闭后自动恢复原节点的编辑态与光标，
  /// 不打断连续记录流程。
  Future<void> _runSheetPreservingEdit(
    String id,
    Future<void> Function() open,
  ) async {
    final wasEditing = _controller.editingId == id;
    final selection = wasEditing
        ? _controller.textSession.current?.selection
        : null;
    final savedOffset = selection != null && selection.isValid
        ? selection.extentOffset
        : null;
    if (wasEditing) _controller.stopEditing();
    await open();
    if (!mounted || !wasEditing) return;
    if (_controller.document.index.contains(id)) {
      _controller.startEditing(id, caretOffset: savedOffset);
    }
  }

  MindMapEditInsertActions _editInsertActions() {
    String? activeId() => _controller.editingId ?? _controller.selectedId;
    return MindMapEditInsertActions(
      onToggleTask: () {
        final id = activeId();
        if (id != null) _controller.toggleIsTask(id);
      },
      onLink: () {
        final id = activeId();
        if (id == null) return;
        editMindMapInlineLink(context, _controller, id);
      },
      onImage: () {
        final id = activeId();
        if (id == null) return;
        _runSheetPreservingEdit(
          id,
          () => manageMindMapNodeImage(context, _controller, id),
        );
      },
      onNote: () {
        final id = activeId();
        if (id == null) return;
        _runSheetPreservingEdit(
          id,
          () => showMindMapNoteSheet(context, _controller, id),
        );
      },
      onMarkers: () {
        final id = activeId();
        if (id == null) return;
        _runSheetPreservingEdit(
          id,
          () => showMindMapMarkerSheet(context, _controller, id),
        );
      },
      onLabels: () {
        final id = activeId();
        if (id == null) return;
        _runSheetPreservingEdit(
          id,
          () => showMindMapLabelsSheet(context, _controller, id),
        );
      },
    );
  }

  void _onNodePart(String id, MindMapNodePart part) {
    final node = _controller.document.index[id];
    if (node == null) return;
    switch (part) {
      case MindMapNodePart.note:
        _runSheetPreservingEdit(
          id,
          () => showMindMapNoteSheet(
            context,
            _controller,
            id,
            readOnly: widget.readOnly,
          ),
        );
      case MindMapNodePart.link:
        final href = node.href?.trim() ?? '';
        if (href.isNotEmpty) _openLink(href);
      case MindMapNodePart.image:
        openMindMapImageViewer(context, _controller.document, id);
      case MindMapNodePart.checkbox:
        _controller.toggleTask(id);
    }
  }

  void _openLink(String href) {
    final canOpenNotebookLinks =
        widget.readOnly && ref.read(appFeaturesProvider).notebooks;
    if (!mindMapLinkActive(href, notebooksEnabled: canOpenNotebookLinks)) {
      return;
    }
    final target = DiaryLinkTarget.tryParse(href);
    if (target != null) {
      openDiaryLinkTarget(context, ref, target, fromEditor: !widget.readOnly);
      return;
    }
    openExternalLink(context, href);
  }

  void _openLinkShortcut() {
    final id = _controller.editingId;
    if (id != null) editMindMapInlineLink(context, _controller, id);
  }

  void _copy() {
    final id = _controller.selectedId;
    if (id != null) MindMapClipboard.copy(_controller.document, id);
  }

  void _cut() => MindMapClipboard.cut(_controller);

  void _paste() => MindMapClipboard.paste(_controller);

  void _openNodeMenu(String id, Offset globalPosition) {
    setState(() => _menuNodeId = id);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _nodeMenu.currentState?.openAt(globalPosition);
    });
  }

  // ---------------- 键盘 ----------------

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (!AppPlatform.isDesktop || widget.readOnly) {
      return KeyEventResult.ignored;
    }
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final controller = _controller;
    if (controller.editingId != null) return KeyEventResult.ignored;
    final keys = HardwareKeyboard.instance;
    final primary = AppPlatform.isMacOS
        ? keys.isMetaPressed
        : keys.isControlPressed;
    final key = event.logicalKey;
    final canvas = _canvas.currentState;
    final selected = controller.selectedId;

    if (primary) {
      if (key == LogicalKeyboardKey.keyZ) {
        keys.isShiftPressed ? controller.redo() : controller.undo();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.keyY) {
        controller.redo();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.digit0 ||
          key == LogicalKeyboardKey.numpad0) {
        canvas?.fitToScreen();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.digit1 ||
          key == LogicalKeyboardKey.numpad1) {
        canvas?.zoomToActual();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.equal ||
          key == LogicalKeyboardKey.numpadAdd) {
        canvas?.zoomBy(1.25);
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.minus ||
          key == LogicalKeyboardKey.numpadSubtract) {
        canvas?.zoomBy(0.8);
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.slash && selected != null) {
        controller.toggleCollapsed(selected);
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.keyC && selected != null) {
        _copy();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.keyX && selected != null) {
        _cut();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.keyV) {
        _paste();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }

    if (key == LogicalKeyboardKey.tab || key == LogicalKeyboardKey.insert) {
      controller.addChild();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      if (selected == null) {
        controller.select(controller.document.root.id);
      } else {
        controller.addSibling(before: keys.isShiftPressed);
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.delete ||
        key == LogicalKeyboardKey.backspace) {
      controller.deleteSelected();
      return KeyEventResult.handled;
    }
    if ((key == LogicalKeyboardKey.f2 || key == LogicalKeyboardKey.space) &&
        selected != null) {
      controller.startEditing(selected);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.escape && selected != null) {
      controller.select(null);
      return KeyEventResult.handled;
    }
    final direction = switch (key) {
      LogicalKeyboardKey.arrowLeft => AxisDirection.left,
      LogicalKeyboardKey.arrowRight => AxisDirection.right,
      LogicalKeyboardKey.arrowUp => AxisDirection.up,
      LogicalKeyboardKey.arrowDown => AxisDirection.down,
      _ => null,
    };
    if (direction != null) {
      final scene = canvas?.scene;
      if (scene == null) return KeyEventResult.ignored;
      if (selected == null) {
        controller.select(controller.document.root.id);
      } else if (mindMapNeighbour(scene, selected, direction)
          case final next?) {
        controller.select(next);
      }
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  // ---------------- 界面 ----------------

  List<Widget> _nodeMenuItems(BuildContext context) {
    final l10n = context.l10n;
    final id = _menuNodeId;
    final node = id == null ? null : _controller.document.index[id];
    if (node == null) return const <Widget>[];
    final isRoot = id == _controller.document.root.id;
    return <Widget>[
      ExpressiveMenuItem(
        leadingIcon: const FaIcon(FontAwesomeIcons.pen),
        onPressed: () => _controller.startEditing(node.id),
        child: Text(l10n.mindMapEditText),
      ),
      // 平衡结构画布上的中心主题：子主题与同级换成向左 / 向右添加（同工具坞）。
      if (isRoot && _controller.canChooseSide) ...<Widget>[
        ExpressiveMenuItem(
          leadingIcon: const FaIcon(FontAwesomeIcons.arrowLeftLong),
          onPressed: () => _controller.addBranch(kMindMapSideLeft),
          child: Text(l10n.mindMapAddLeft),
        ),
        ExpressiveMenuItem(
          leadingIcon: const FaIcon(FontAwesomeIcons.arrowRightLong),
          onPressed: () => _controller.addBranch(kMindMapSideRight),
          child: Text(l10n.mindMapAddRight),
        ),
      ] else ...<Widget>[
        ExpressiveMenuItem(
          leadingIcon: const FaIcon(FontAwesomeIcons.diagramSuccessor),
          onPressed: () => _controller.addChild(parentId: node.id),
          child: Text(l10n.mindMapAddChild),
        ),
        ExpressiveMenuItem(
          leadingIcon: const FaIcon(FontAwesomeIcons.diagramNext),
          onPressed: () {
            _controller.select(node.id);
            _controller.addSibling();
          },
          child: Text(l10n.mindMapAddSibling),
        ),
      ],
      ExpressiveMenuItem(
        leadingIcon: const FaIcon(FontAwesomeIcons.faceSmile),
        onPressed: () => _openInsert(node.id),
        child: Text(l10n.mindMapInsert),
      ),
      ExpressiveMenuItem(
        leadingIcon: const FaIcon(FontAwesomeIcons.palette),
        onPressed: () => _openNodeStyle(node.id),
        child: Text(l10n.mindMapNodeStyleTitle),
      ),
      if (_aiReady(context))
        ExpressiveMenuItem(
          leadingIcon: const FaIcon(FontAwesomeIcons.wandMagicSparkles),
          onPressed: () => _openAi(MindMapAiTask.expand, nodeId: node.id),
          child: Text(l10n.mindMapAiExpand),
        ),
      ExpressiveMenuItem(
        leadingIcon: const FaIcon(FontAwesomeIcons.copy),
        onPressed: () {
          _controller.select(node.id);
          _copy();
        },
        child: Text(l10n.mindMapCopy),
      ),
      if (!isRoot)
        ExpressiveMenuItem(
          leadingIcon: const FaIcon(FontAwesomeIcons.scissors),
          onPressed: () {
            _controller.select(node.id);
            _cut();
          },
          child: Text(l10n.mindMapCut),
        ),
      ExpressiveMenuItem(
        leadingIcon: const FaIcon(FontAwesomeIcons.paste),
        onPressed: () {
          _controller.select(node.id);
          _paste();
        },
        child: Text(l10n.mindMapPaste),
      ),
      if (node.children.isNotEmpty)
        ExpressiveMenuItem(
          leadingIcon: FaIcon(
            node.collapsed
                ? FontAwesomeIcons.upRightAndDownLeftFromCenter
                : FontAwesomeIcons.downLeftAndUpRightToCenter,
          ),
          onPressed: () => _controller.toggleCollapsed(node.id),
          child: Text(
            node.collapsed ? l10n.mindMapExpand : l10n.mindMapCollapse,
          ),
        ),
      if (!isRoot)
        ExpressiveMenuItem(
          leadingIcon: const FaIcon(FontAwesomeIcons.trashCan),
          destructive: true,
          onPressed: () {
            _controller.select(node.id);
            _controller.deleteSelected();
          },
          child: Text(l10n.mindMapDelete),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    final outline = controller.outlineView;
    // 大纲按正文排版排字（编辑器设置里改了即时生效）。
    final appearance = ref.watch(diaryTextAppearanceProvider);
    final notebookLinks = ref.watch(
      appFeaturesProvider.select((features) => features.notebooks),
    );
    // 编辑态按日记链接规范不打开日记本，只读查看页且开启日记本功能时才可点击打开。
    final openNotebookLinks = widget.readOnly && notebookLinks;
    final editing = controller.editingId != null;
    final keyboardUp = KeyboardVisibility.of(context);
    // 还只有中心主题时浮出模板起步卡（中心主题写了字也一样：套用模板保留它）。
    final onlyRoot = mindMapHasOnlyRoot(controller.document);
    final aiReady = _aiReady(context);
    final showStarter = !widget.readOnly && onlyRoot && !editing && !keyboardUp;
    // 编辑文字时：手机上工具坞让位给键盘上方的附件条，桌面上换成格式条
    // （增删主题仍用 Enter / Tab / Esc）。
    final showDock = !widget.readOnly && !editing;
    final showFormatBar = !widget.readOnly && editing && AppPlatform.isDesktop;
    final showAccessoryBar = editing && !AppPlatform.isDesktop;
    final bottomSafe = MediaQuery.paddingOf(context).bottom;
    final padding = EdgeInsets.only(
      top: widget.topInset,
      bottom: widget.readOnly ? bottomSafe : _dockReserve + bottomSafe,
    );
    return Focus(
      focusNode: _focus,
      autofocus: AppPlatform.isDesktop,
      onKeyEvent: _onKey,
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          _KeyboardInsetProbe(notifier: _keyboardInset),
          if (outline)
            MindMapAccessoryBarInset(
              controller: controller,
              showsBar: showAccessoryBar,
              // 行与标记自己的点按先赢下竞技场，这里只收到空白处（末行
              // 之下、行间留白）的点按。
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onTap: () => _requestTopBar(revealed: true),
                child: MindMapOutlineView(
                  controller: controller,
                  appearance: appearance,
                  padding: padding,
                  // 光标让开顶栏；桌面编辑时底部浮着格式条（手机上的附件条
                  // 已经从视口里让掉了）。
                  revealPadding: EdgeInsets.fromLTRB(
                    20,
                    widget.topInset + 12,
                    20,
                    AppPlatform.isDesktop
                        ? 20 + MindMapFormatBar.height + 12
                        : 20,
                  ),
                  onNodePart: (id, part) {
                    switch (part) {
                      case 'labels':
                        if (!widget.readOnly) {
                          _runSheetPreservingEdit(
                            id,
                            () => showMindMapLabelsSheet(
                              context,
                              _controller,
                              id,
                            ),
                          );
                        }
                      case 'image':
                        _onNodePart(id, MindMapNodePart.image);
                      case 'image_manage':
                        if (!widget.readOnly) {
                          _runSheetPreservingEdit(
                            id,
                            () => manageMindMapNodeImage(
                              context,
                              _controller,
                              id,
                            ),
                          );
                        }
                      case 'note':
                        _onNodePart(id, MindMapNodePart.note);
                      case 'link':
                        _onNodePart(id, MindMapNodePart.link);
                    }
                  },
                  onNodeMenu: widget.readOnly ? null : _openNodeMenu,
                  onOpenInlineLink: _openLink,
                  onLinkShortcut: widget.readOnly ? null : _openLinkShortcut,
                  notebookLinks: notebookLinks,
                  openNotebookLinks: openNotebookLinks,
                ),
              ),
            )
          else
            Semantics(
              label: context.l10n.mindMapCanvasLabel,
              child: MindMapCanvas(
                key: _canvas,
                controller: controller,
                viewport: _viewport,
                padding: padding,
                keyboardInset: _keyboardInset,
                interactive: !widget.readOnly,
                onNodeMenu: _openNodeMenu,
                onNodePart: _onNodePart,
                onOpenInlineLink: _openLink,
                onLinkShortcut: widget.readOnly ? null : _openLinkShortcut,
                notebookLinks: notebookLinks,
                openNotebookLinks: openNotebookLinks,
                onViewportGesture: () => _requestTopBar(revealed: false),
                onEmptyTap: () => _requestTopBar(revealed: true),
              ),
            ),
          if (!outline)
            Positioned(
              top: widget.topInset + 10,
              right: 12,
              child: _ZoomChip(
                viewport: _viewport,
                onFit: () => _canvas.currentState?.fitToScreen(),
                onActual: () => _canvas.currentState?.zoomToActual(),
                onZoomIn: () => _canvas.currentState?.zoomBy(1.25),
                onZoomOut: () => _canvas.currentState?.zoomBy(0.8),
              ),
            ),
          if (showDock || showStarter || showFormatBar)
            Positioned(
              left: 12,
              right: 12,
              bottom: 0,
              child: SafeArea(
                top: false,
                minimum: const EdgeInsets.only(bottom: 12),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 560),
                    child: SnackBarClearanceArea(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          if (showStarter) ...<Widget>[
                            MindMapStarterCard(
                              onTemplate: _applyTemplate,
                              onConvertBack: widget.onConvertBack,
                              onImport: () =>
                                  importMindMapFromFile(context, controller),
                              onAiGenerate: aiReady
                                  ? () => _openAi(MindMapAiTask.generate)
                                  : null,
                            ),
                            const SizedBox(height: 10),
                          ],
                          if (showFormatBar)
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 640),
                              child: DiaryFloatingToolbarSurface(
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 4,
                                  ),
                                  child: MindMapFormatBar(
                                    controller: controller,
                                    insertActions: _editInsertActions(),
                                  ),
                                ),
                              ),
                            ),
                          if (showDock)
                            MindMapDock(
                              controller: controller,
                              onOpenStyle: _openStyle,
                              onFit: outline
                                  ? null
                                  : () => _canvas.currentState?.fitToScreen(),
                              onInsert: _openInsert,
                              onNodeStyle: _openNodeStyle,
                              onCopy: _copy,
                              onCut: _cut,
                              onPaste: _paste,
                              onAiGenerate: aiReady
                                  ? () => _openAi(MindMapAiTask.generate)
                                  : null,
                              onAiSummarize: aiReady
                                  ? () => _openAi(MindMapAiTask.summarize)
                                  : null,
                              onAiExpand: aiReady
                                  ? (id) => _openAi(
                                      MindMapAiTask.expand,
                                      nodeId: id,
                                    )
                                  : null,
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          if (showAccessoryBar)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: KeyboardInsetPadding(
                child: SnackBarClearanceArea(
                  child: outline
                      ? MindMapOutlineAccessoryBar(
                          controller: controller,
                          insertActions: _editInsertActions(),
                        )
                      : MindMapEditingAccessoryBar(
                          controller: controller,
                          insertActions: _editInsertActions(),
                        ),
                ),
              ),
            ),
          Positioned(
            left: 0,
            top: 0,
            child: ExpressiveMenuAnchor(
              key: _nodeMenu,
              menuChildren: _nodeMenuItems(context),
              builder: (_, _, _) => const SizedBox.shrink(),
            ),
          ),
        ],
      ),
    );
  }
}

/// 只读 viewInsets 的一层：键盘升降时只有它逐帧重建，把高度交给画布。
class _KeyboardInsetProbe extends StatelessWidget {
  const _KeyboardInsetProbe({required this.notifier});

  final ValueNotifier<double> notifier;

  @override
  Widget build(BuildContext context) {
    final inset = MediaQuery.viewInsetsOf(context).bottom;
    if (inset != notifier.value) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        notifier.value = inset;
      });
    }
    return const SizedBox.shrink();
  }
}

/// 右上角的缩放比例胶囊：点开为适应屏幕、实际大小、放大、缩小。
class _ZoomChip extends StatelessWidget {
  const _ZoomChip({
    required this.viewport,
    required this.onFit,
    required this.onActual,
    required this.onZoomIn,
    required this.onZoomOut,
  });

  final MindMapViewportController viewport;
  final VoidCallback onFit;
  final VoidCallback onActual;
  final VoidCallback onZoomIn;
  final VoidCallback onZoomOut;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    return ExpressiveMenuAnchor(
      menuChildren: <Widget>[
        ExpressiveMenuItem(
          leadingIcon: const FaIcon(FontAwesomeIcons.expand),
          onPressed: onFit,
          child: Text(l10n.mindMapFit),
        ),
        ExpressiveMenuItem(
          leadingIcon: const FaIcon(FontAwesomeIcons.crosshairs),
          onPressed: onActual,
          child: Text(l10n.mindMapZoomActual),
        ),
        ExpressiveMenuItem(
          leadingIcon: const FaIcon(FontAwesomeIcons.magnifyingGlassPlus),
          closeOnActivate: false,
          onPressed: onZoomIn,
          child: Text(l10n.mindMapZoomIn),
        ),
        ExpressiveMenuItem(
          leadingIcon: const FaIcon(FontAwesomeIcons.magnifyingGlassMinus),
          closeOnActivate: false,
          onPressed: onZoomOut,
          child: Text(l10n.mindMapZoomOut),
        ),
      ],
      builder:
          (BuildContext context, ExpressiveMenuAnchorState menu, Widget? _) =>
              ListenableBuilder(
                listenable: viewport,
                builder: (BuildContext context, Widget? _) {
                  final percent = (viewport.scale * 100).round();
                  return _ChipSurface(
                    child: InkWell(
                      onTap: menu.toggle,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        child: Text(
                          '${math.max(1, percent)}%',
                          style: theme.textTheme.labelMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                            fontFeatures: const <FontFeature>[
                              FontFeature.tabularFigures(),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
    );
  }
}

/// 缩放胶囊的表面：玻璃时为控件玻璃（不加投影，叠在画布上很轻），经典时
/// 为一块 `surfaceContainerHigh` 胶囊。
class _ChipSurface extends StatelessWidget {
  const _ChipSurface({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(18);
    if (AppGlass.of(context).isGlass(AppGlassComponent.controls)) {
      return AppGlassSurface(
        component: AppGlassComponent.controls,
        borderRadius: radius,
        blur: AppGlassBlur.always,
        child: Material(type: MaterialType.transparency, child: child),
      );
    }
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainerHigh,
      borderRadius: radius,
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }
}
