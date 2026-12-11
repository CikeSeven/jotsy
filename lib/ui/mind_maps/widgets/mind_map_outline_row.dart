import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../app/theme/expressive_motion.dart';
import '../../../core/database/diary_blocks/diary_link_target.dart';
import '../../../core/database/mind_map/mind_map_document.dart';
import '../../../core/database/mind_map/mind_map_image.dart';
import '../../../core/database/mind_map/mind_map_ops.dart';
import '../../../core/database/mind_map/mind_map_rich_text.dart';
import '../../../core/database/mind_map/mind_map_schema.dart';
import '../../../core/services/app_platform.dart';
import '../../../l10n/app_localizations.dart';
import '../../diaries/viewmodels/diary_text_appearance.dart';
import '../../widgets/rich_text/inline_rich_text_controller.dart';
import '../../widgets/text_selection_menu/app_text_context_menu.dart';
import '../controllers/mind_map_editing_controller.dart';
import '../models/mind_map_markers.dart';
import '../viewmodels/mind_map_outline_style.dart';
import '../viewmodels/mind_map_visuals.dart';
import 'mind_map_outline_guides_painter.dart';
import 'mind_map_outline_parts.dart';

/// 大纲视图里的一行主题（见 MindMapOutlineView）。
///
/// - 文字样式见 [mindMapOutlineTextStyle]（随正文排版、层级与主题字号）；
///   行首的折叠箭头 / 圆点、待办框、贴纸与行尾的旧版节点链接标记都对齐到
///   文字第一行的中线，字号与行距变了也不错开；二级及以下在左侧缩进区
///   经 [MindMapOutlineGuidesPainter] 绘制各祖先（一级起）的层级竖线；
/// - 备注在文字下方以次级灰色小字预览（点按打开备注面板），标签胶囊紧随
///   其后（点按打开标签面板）；
/// - 点一行按点击坐标经 `RenderParagraph.getPositionForOffset` 精准落光标并
///   编辑文字（只读时展开收起）；长按（手机）或右键（桌面）弹出与画布相同
///   的主题菜单（[onNodeMenu]），正在编辑的这一行不弹，长按留给输入框选字；
/// - 开始编辑时不主动滚动：输入框获得焦点、键盘升起、打字换行时自己把光标
///   露出来（只在被挡住时最小幅度地滚），[revealPadding] 是光标四周要让开
///   的距离（顶上盖着顶栏与视图切换）。为什么不用 `Scrollable.ensureVisible`
///   按比例对齐：那会把本来就看得见的行也挪走，键盘升着时视口只剩上面一
///   小截，40% 处紧贴顶栏，点哪行哪行就跳到最上面；
/// - 编辑中的按键：Enter 在后面加同级（行首回车加在前面，手机软键盘的回车
///   同样、键盘不收起），空行退格删除这一行并编辑上一行；桌面另有 Tab /
///   Shift + Tab 缩进与取消缩进、Alt + ↑ / ↓ 上移下移、Esc 结束编辑。
class MindMapOutlineRow extends StatefulWidget {
  const MindMapOutlineRow({
    super.key,
    required this.controller,
    required this.styles,
    required this.appearance,
    required this.node,
    required this.depth,
    required this.branchColor,
    required this.collapsed,
    required this.onToggle,
    required this.onNodePart,
    required this.onNodeMenu,
    required this.previousVisible,
    this.onOpenInlineLink,
    this.onLinkShortcut,
    this.notebookLinks = true,
    this.openNotebookLinks,
    this.previousDepth = 0,
    this.nextDepth = 0,
    this.revealPadding = const EdgeInsets.all(20),
  });

  final MindMapEditingController controller;
  final MindMapStyleResolver styles;
  final DiaryTextAppearance appearance;
  final MindMapNode node;
  final int depth;
  final Color branchColor;
  final bool collapsed;
  final VoidCallback onToggle;
  final void Function(String id, String part)? onNodePart;
  final void Function(String id, Offset globalPosition)? onNodeMenu;
  final ValueChanged<String>? onOpenInlineLink;
  final VoidCallback? onLinkShortcut;
  final bool notebookLinks;

  /// 当前页面是否允许点击打开日记本链接；未传时跟随 [notebookLinks]。
  final bool? openNotebookLinks;

  /// 列表里上一行的节点（空行退格后编辑它）。
  final String? previousVisible;

  /// 可见列表里上一行与下一行的层级（用于决定左侧层级竖线的起止与衔接）。
  final int previousDepth;
  final int nextDepth;

  /// 编辑框露出光标时四周让开的距离（`TextField.scrollPadding`）。
  final EdgeInsets revealPadding;

  /// 文字上下的留白（编辑框与只读文字相同，开始编辑时行高不跳）。
  static const double textPadding = 6;

  /// 每级缩进与行首标记几何常量（与 [MindMapOutlineGuidesPainter] 共用，确保
  /// 竖线精确对齐各层祖先的折叠箭头 / 圆点中心）。
  static const double indentStep = 22;
  static const double rowHorizontalPadding = 4;
  static const double rowVerticalPadding = 2;
  static const double rowBottomGap = 2;
  static const double leadingWidth = 28;
  static const double leadingCenterOffset =
      rowHorizontalPadding + leadingWidth / 2;

  @override
  State<MindMapOutlineRow> createState() => _MindMapOutlineRowState();
}

class _MindMapOutlineRowState extends State<MindMapOutlineRow> {
  final GlobalKey _textKey = GlobalKey();
  final List<TapGestureRecognizer> _linkRecognizers = <TapGestureRecognizer>[];
  InlineRichTextController? _text;
  FocusNode? _focus;
  Offset? _lastTapDownGlobal;

  MindMapEditingController get _controller => widget.controller;
  bool get _editing => _controller.editingId == widget.node.id;

  void _disposeLinkRecognizers() {
    for (final recognizer in _linkRecognizers) {
      recognizer.dispose();
    }
    _linkRecognizers.clear();
  }

  @override
  void didUpdateWidget(MindMapOutlineRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncEditor();
  }

  @override
  void initState() {
    super.initState();
    _syncEditor();
  }

  @override
  void dispose() {
    _disposeLinkRecognizers();
    _disposeEditor();
    super.dispose();
  }

  void _syncEditor() {
    if (_editing && _text == null) {
      final initialOffset =
          (_controller.takeInitialCaretOffset() ?? widget.node.text.length)
              .clamp(0, widget.node.text.length);
      final text = InlineRichTextController(
        runs: mindMapRunsOf(widget.node),
        onChanged: _onChanged,
      )..selection = TextSelection.collapsed(offset: initialOffset);
      _text = text;
      _controller.textSession.attach(text);
      _focus = FocusNode(onKeyEvent: _onKey);
      _focus!.addListener(_onFocus);
      _controller.textSession.toolbarFocus.addListener(_onFocus);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focus?.requestFocus();
      });
    } else if (!_editing && _text != null) {
      _disposeEditor();
    }
  }

  /// 根据点击的全局坐标，在非编辑态已渲染的 [RenderParagraph] 上算出对应字符
  /// 下标，让大纲点击一次即可就地落光标，不再总是跳到行尾。
  int? _caretOffsetForTap(Offset? globalPosition) {
    if (widget.node.text.isEmpty) return 0;
    if (globalPosition == null) return null;
    final render = _textKey.currentContext?.findRenderObject();
    if (render is! RenderParagraph || !render.hasSize) return null;
    final local = render.globalToLocal(globalPosition);
    final position = render.getPositionForOffset(local);
    return position.offset.clamp(0, widget.node.text.length);
  }

  void _disposeEditor() {
    if (_text case final text?) {
      _controller.textSession.detach(text);
      _controller.textSession.toolbarFocus.removeListener(_onFocus);
    }
    _text?.dispose();
    _focus?.removeListener(_onFocus);
    _focus?.dispose();
    _text = null;
    _focus = null;
  }

  void _onChanged(
    String text,
    List<InlineTextRun> runs, {
    bool format = false,
  }) => _controller.setRichText(widget.node.id, text, runs, format: format);

  void _onFocus() {
    if (!(_focus?.hasFocus ?? true) &&
        !_controller.textSession.keepsEditing &&
        _editing) {
      _controller.stopEditing();
    }
  }

  void _openMenu(Offset globalPosition) {
    final id = widget.node.id;
    _controller.select(id);
    widget.onNodeMenu?.call(id, globalPosition);
  }

  /// 回车：在这一行后面加同级（光标在有字的行首时加在前面），中心主题加
  /// 子主题；新主题接着编辑，键盘不收起。硬件回车与手机软键盘的动作键都
  /// 走这里。
  void _addNextTopic() {
    final text = _text;
    if (text == null) return;
    final id = widget.node.id;
    _controller.select(id);
    final atStart =
        text.selection.isCollapsed &&
        text.selection.baseOffset == 0 &&
        text.text.isNotEmpty;
    if (id == _controller.document.root.id) {
      _controller.addChild(parentId: id);
    } else {
      _controller.addSibling(before: atStart);
    }
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final text = _text;
    if (text == null || text.value.composing.isValid) {
      return KeyEventResult.ignored;
    }
    if (inlineFormatShortcut(event) case final mark?) {
      text.toggle(mark);
      return KeyEventResult.handled;
    }
    final keys = HardwareKeyboard.instance;
    final key = event.logicalKey;
    if (AppPlatform.isDesktop &&
        event is KeyDownEvent &&
        key == LogicalKeyboardKey.keyK &&
        (keys.isControlPressed || keys.isMetaPressed) &&
        !keys.isAltPressed &&
        !keys.isShiftPressed &&
        widget.onLinkShortcut != null) {
      widget.onLinkShortcut!();
      return KeyEventResult.handled;
    }
    final id = widget.node.id;
    final isRoot = id == _controller.document.root.id;
    if (key == LogicalKeyboardKey.enter && !keys.isShiftPressed) {
      _addNextTopic();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.backspace && text.text.isEmpty && !isRoot) {
      final previous = widget.previousVisible;
      _controller.select(id);
      _controller.deleteSelected();
      if (previous != null) _controller.startEditing(previous);
      return KeyEventResult.handled;
    }
    if (!AppPlatform.isDesktop) return KeyEventResult.ignored;
    if (key == LogicalKeyboardKey.tab) {
      _controller.commit(
        keys.isShiftPressed
            ? MindMapOps.outdent(_controller.document, id)
            : MindMapOps.indent(_controller.document, id),
        select: id,
      );
      _controller.startEditing(id);
      return KeyEventResult.handled;
    }
    if (keys.isAltPressed &&
        (key == LogicalKeyboardKey.arrowUp ||
            key == LogicalKeyboardKey.arrowDown)) {
      _controller.commit(
        MindMapOps.shift(
          _controller.document,
          id,
          up: key == LogicalKeyboardKey.arrowUp,
        ),
        select: id,
      );
      _controller.startEditing(id);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.escape) {
      _controller.stopEditing();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final node = widget.node;
    final depth = widget.depth;
    final selected = _controller.selectedId == node.id;
    final style = mindMapOutlineTextStyle(
      (theme.textTheme.bodyLarge ?? const TextStyle()).copyWith(
        color: scheme.onSurface,
      ),
      appearance: widget.appearance,
      styles: widget.styles,
      node: node,
      depth: depth,
    );
    TextStyle? runStyle(InlineTextMarks marks) => widget.styles.runStyle(
      marks,
      base: style.decoration,
      ink: style.color,
      backdrop: scheme.surface,
      taskDone: node.taskDone,
    );
    _text
      ?..runStyle = runStyle
      ..base = inlineBaseMarksOf(style);
    // 第一行文字的中线：行首行尾的小部件按它居中（字号、行距、系统字体
    // 缩放都会改变行高）。
    final lineExtent =
        MediaQuery.textScalerOf(context).scale(style.fontSize ?? 16) *
        (style.height ?? 1.2);
    final lineCenter = MindMapOutlineRow.textPadding + lineExtent / 2;
    EdgeInsets alignTo(double height, {double left = 0, double right = 0}) =>
        EdgeInsets.only(
          top: math.max(0, lineCenter - height / 2),
          left: left,
          right: right,
        );
    final placeholder = depth == 0
        ? context.l10n.mindMapRootPlaceholder
        : context.l10n.mindMapNodePlaceholder;
    final hasChildren = node.children.isNotEmpty;
    final leading = SizedBox(
      width: MindMapOutlineRow.leadingWidth,
      height: MindMapOutlineRow.leadingWidth,
      child: hasChildren
          ? IconButton(
              padding: EdgeInsets.zero,
              iconSize: 13,
              onPressed: widget.onToggle,
              icon: AnimatedRotation(
                turns: widget.collapsed ? 0 : 0.25,
                duration: ExpressiveMotion.duration(
                  context,
                  ExpressiveMotion.fast,
                ),
                curve: ExpressiveMotion.effects,
                child: FaIcon(
                  FontAwesomeIcons.angleRight,
                  size: 13,
                  color: widget.branchColor,
                ),
              ),
            )
          : Center(
              child: Container(
                width: depth == 0 ? 10 : 7,
                height: depth == 0 ? 10 : 7,
                decoration: BoxDecoration(
                  color: widget.branchColor,
                  shape: BoxShape.circle,
                ),
              ),
            ),
    );
    final markers = <MindMapMarker>[
      for (final id in node.icons) ?MindMapMarker.parse(id),
    ];
    const textPadding = EdgeInsets.symmetric(
      vertical: MindMapOutlineRow.textPadding,
    );
    final canOpenNotebookLinks =
        widget.openNotebookLinks ?? widget.notebookLinks;
    _disposeLinkRecognizers();
    InlineSpan buildReadOnlyRun(InlineTextRun run) {
      final href = run.marks.href?.trim();
      final active =
          href != null &&
          href.isNotEmpty &&
          mindMapLinkActive(href, notebooksEnabled: canOpenNotebookLinks) &&
          widget.onOpenInlineLink != null;
      if (!active) {
        return TextSpan(text: run.text, style: runStyle(run.marks));
      }
      final recognizer = TapGestureRecognizer()
        ..onTap = () => widget.onOpenInlineLink?.call(href);
      _linkRecognizers.add(recognizer);
      return TextSpan(
        text: run.text,
        style: runStyle(run.marks),
        recognizer: recognizer,
        mouseCursor: SystemMouseCursors.click,
      );
    }

    final Widget text = _editing && _text != null
        ? TextField(
            controller: _text,
            focusNode: _focus,
            style: style,
            maxLines: null,
            maxLength: kMindMapMaxTextLength,
            maxLengthEnforcement: MaxLengthEnforcement.enforced,
            contextMenuBuilder: appTextContextMenuBuilder,
            scrollPadding: widget.revealPadding,
            keyboardType: TextInputType.multiline,
            // 手机软键盘的回车是动作键（不输入换行），按下同硬件回车加下一
            // 个主题，所以标成“下一项”而不是“完成”；结束编辑经附件条的
            // 完成。必须给 onEditingComplete：不给时 next / done 动作会先
            // 让输入框失焦、收起键盘。桌面的回车由 [_onKey] 接走。
            textInputAction: AppPlatform.isDesktop
                ? TextInputAction.newline
                : TextInputAction.next,
            onEditingComplete: _addNextTopic,
            decoration: InputDecoration(
              isCollapsed: true,
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              filled: false,
              counterText: '',
              hintText: placeholder,
              contentPadding: textPadding,
            ),
          )
        : Padding(
            padding: textPadding,
            child: node.text.trim().isEmpty
                ? Text(
                    placeholder,
                    style: style.copyWith(color: scheme.onSurfaceVariant),
                  )
                : Text.rich(
                    TextSpan(
                      style: style,
                      children: <InlineSpan>[
                        for (final run in mindMapRunsOf(node))
                          buildReadOnlyRun(run),
                      ],
                    ),
                    key: _textKey,
                  ),
          );
    // 小号的 IconButton（compact）是 40dp 见方。
    const compactButton = 40.0;
    const markerSize = 18.0;
    final href = node.href?.trim() ?? '';
    final note = node.note?.trim() ?? '';
    final nodeImage = mindMapImageOf(node);
    final hasLabels = node.labels.any((label) => label.trim().isNotEmpty);
    // 始终用 Column 包裹文字与附加内容，避免编辑途中增删备注 / 标签 / 图片
    // 时改变 TextField 所在树结构导致输入框重新挂载、丢失焦点。
    final Widget body = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        text,
        if (note.isNotEmpty)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: MindMapOutlineNotePreview(
              note: note,
              fontFamily: style.fontFamily,
              fontFamilyFallback: style.fontFamilyFallback,
              onTap: widget.onNodePart == null
                  ? null
                  : () => widget.onNodePart!(node.id, 'note'),
            ),
          ),
        if (nodeImage != null)
          MindMapOutlineImage(
            image: nodeImage,
            onTap: () => widget.onNodePart?.call(node.id, 'image'),
            onManage: _controller.readOnly || widget.onNodePart == null
                ? null
                : () => widget.onNodePart!(node.id, 'image_manage'),
          ),
        if (hasLabels)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: MindMapOutlineLabels(
              labels: node.labels,
              branchColor: widget.branchColor,
              onTap: _controller.readOnly || widget.onNodePart == null
                  ? null
                  : () => widget.onNodePart!(node.id, 'labels'),
            ),
          ),
      ],
    );
    // 菜单手势始终挂着（不用时回调为 null），开始 / 结束编辑时这一行的子树
    // 不重新挂载。
    final menuEnabled =
        widget.onNodeMenu != null && !_controller.readOnly && !_editing;
    // CustomPaint 始终保留在子树外层（浅层传 null painter），避免编辑时 Tab /
    // Shift+Tab 在 depth 1 与 2 之间切换导致输入框重新挂载、焦点丢失。
    return CustomPaint(
      painter: depth >= 2
          ? MindMapOutlineGuidesPainter(
              depth: depth,
              previousDepth: widget.previousDepth,
              nextDepth: widget.nextDepth,
              color: scheme.outlineVariant,
              indentStep: MindMapOutlineRow.indentStep,
              leadingCenterOffset: MindMapOutlineRow.leadingCenterOffset,
              startInset: MindMapOutlineRow.rowVerticalPadding,
              endInset:
                  MindMapOutlineRow.rowBottomGap +
                  MindMapOutlineRow.rowVerticalPadding,
            )
          : null,
      child: Padding(
        padding: EdgeInsets.only(
          left: depth * MindMapOutlineRow.indentStep,
          bottom: MindMapOutlineRow.rowBottomGap,
        ),
        child: GestureDetector(
          onLongPressStart: menuEnabled
              ? (details) => _openMenu(details.globalPosition)
              : null,
          onSecondaryTapUp: menuEnabled
              ? (details) => _openMenu(details.globalPosition)
              : null,
          child: Material(
            color: selected ? scheme.secondaryContainer : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTapDown: (details) =>
                  _lastTapDownGlobal = details.globalPosition,
              onTapCancel: () => _lastTapDownGlobal = null,
              onTap: () {
                final tapGlobal = _lastTapDownGlobal;
                _lastTapDownGlobal = null;
                if (_controller.readOnly) {
                  if (hasChildren) widget.onToggle();
                  return;
                }
                if (_editing) return;
                _controller.startEditing(
                  node.id,
                  caretOffset: _caretOffsetForTap(tapGlobal),
                );
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: MindMapOutlineRow.rowHorizontalPadding,
                  vertical: MindMapOutlineRow.rowVerticalPadding,
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Padding(
                      padding: alignTo(MindMapOutlineRow.leadingWidth),
                      child: leading,
                    ),
                    if (node.isTask)
                      Padding(
                        padding: alignTo(compactButton),
                        child: IconButton(
                          padding: EdgeInsets.zero,
                          visualDensity: VisualDensity.compact,
                          onPressed: _controller.readOnly
                              ? null
                              : () => _controller.toggleTask(node.id),
                          icon: FaIcon(
                            node.taskDone
                                ? FontAwesomeIcons.solidSquareCheck
                                : FontAwesomeIcons.square,
                            size: 17,
                            color: widget.branchColor,
                          ),
                        ),
                      ),
                    for (final marker in markers)
                      Padding(
                        padding: alignTo(markerSize, right: 4),
                        child: SizedBox(
                          height: markerSize,
                          child: Center(
                            child: MindMapOutlineMarker(marker: marker),
                          ),
                        ),
                      ),
                    const SizedBox(width: 4),
                    Expanded(child: body),
                    if (href.isNotEmpty &&
                        mindMapLinkActive(
                          href,
                          notebooksEnabled: canOpenNotebookLinks,
                        ))
                      Padding(
                        padding: alignTo(compactButton),
                        child: IconButton(
                          visualDensity: VisualDensity.compact,
                          onPressed: () =>
                              widget.onNodePart?.call(node.id, 'link'),
                          icon: FaIcon(
                            DiaryLinkTarget.isLink(href)
                                ? FontAwesomeIcons.bookOpen
                                : FontAwesomeIcons.link,
                            size: 14,
                            color: scheme.primary,
                          ),
                        ),
                      ),
                    if (node.collapsed && hasChildren)
                      Padding(
                        padding: alignTo(markerSize, left: 6),
                        child: SizedBox(
                          height: markerSize,
                          child: Center(
                            child: Text(
                              '+${_controller.document.index.descendantCountOf(node.id)}',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: widget.branchColor,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
