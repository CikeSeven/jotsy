import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../app/theme/expressive_motion.dart';
import '../../../core/database/mind_map/mind_map_document.dart';
import '../../../core/database/mind_map/mind_map_ops.dart';
import '../../../core/database/mind_map/mind_map_schema.dart';
import '../../../l10n/app_localizations.dart';
import '../../diaries/widgets/diary_floating_toolbar_surface.dart';
import '../../widgets/desktop_horizontal_scroll.dart';
import '../controllers/mind_map_editing_controller.dart';
import 'mind_map_format_bar.dart';

/// 手机上编辑主题文字时键盘上方的附件条（画布与大纲各一种）：
///
/// - 默认收起为单行浮动卡片（[actionsHeight] 高），可横向滚动操作区 +
///   右侧固定“完成”；
/// - 首位“Aa / 格式”按钮点击后在主行上方就地展开文字格式条
///   [MindMapFormatBar]（粗 / 斜 / 下划线 / 删除线 | 文字色 / 高亮 / 字号），
///   展开高度（含颜色 / 字号面板）统一经 `textSession.setPanelExtent` 报给
///   画布与大纲，使正在编辑的主题一并让开；
/// - 快捷插入项（待办、链接、图片、备注、图标、标签）直接位于主行中，
///   编辑文字途中无需先点“完成”退出即可操作（待办一键切换不收键盘，面板类
///   操作关闭后自动恢复原节点与光标）。
abstract final class MindMapAccessoryBar {
  /// 主操作行的高度。
  static const double actionsHeight = 52;

  /// 附件条默认收起态（连同与键盘之间的间距）的总高度。
  static const double height = actionsHeight + _bottomGap;

  static const double _bottomGap = 8;
}

/// 把内容视口的底边抬到键盘与附件条（连同展开的格式条 / 颜色面板）之上，
/// 大纲用；画布不缩视口、自己挪镜头（见 MindMapCanvas 的 `_revealPadding`）。
///
/// 为什么缩视口而不是在列表末尾加留白：导图页不随键盘缩
/// （`resizeToAvoidBottomInset: false`），内容原本铺到键盘底下；输入框自己
/// 让光标露出来（获得焦点、键盘升起的每一帧、打字换行）只按所在视口算，
/// 视口还伸在键盘底下时，靠下正在编辑的行照样被盖住，也滚不到最后几行。
///
/// 只有这一层读 viewInsets、随键盘动画逐帧重建；[child] 由外层构建好传进来
/// 原样交回。不显示附件条时也套着同一个 Padding（结构恒定），开始 / 结束
/// 编辑时子树不重新挂载，列表的滚动位置不丢。
class MindMapAccessoryBarInset extends StatelessWidget {
  const MindMapAccessoryBarInset({
    super.key,
    required this.controller,
    required this.showsBar,
    required this.child,
  });

  final MindMapEditingController controller;

  /// 附件条此刻是否显示（手机上编辑主题文字时）。
  final bool showsBar;

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    return ValueListenableBuilder<double>(
      valueListenable: controller.textSession.panelExtent,
      builder: (BuildContext context, double panel, Widget? child) => Padding(
        padding: EdgeInsets.only(
          bottom: showsBar
              ? keyboard + MindMapAccessoryBar.height + panel
              : keyboard,
        ),
        child: child,
      ),
      child: child,
    );
  }
}

/// 画布上编辑文字时的附件条。
class MindMapEditingAccessoryBar extends StatelessWidget {
  const MindMapEditingAccessoryBar({
    super.key,
    required this.controller,
    this.insertActions,
  });

  final MindMapEditingController controller;
  final MindMapEditInsertActions? insertActions;

  void _insertNewLine() {
    final primary = FocusManager.instance.primaryFocus?.context;
    final editable = primary?.findAncestorStateOfType<EditableTextState>();
    if (editable == null) return;
    final value = editable.textEditingValue;
    final selection = value.selection;
    if (!selection.isValid) return;
    final text = value.text.replaceRange(selection.start, selection.end, '\n');
    editable.userUpdateTextEditingValue(
      TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: selection.start + 1),
      ),
      SelectionChangedCause.keyboard,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final editing = controller.editingId ?? controller.selectedId;
    final sides =
        editing == controller.document.root.id && controller.canChooseSide;
    return _AccessoryCard(
      controller: controller,
      insertActions: insertActions,
      structureActions: <Widget>[
        if (sides) ...<Widget>[
          _AccessoryAction(
            icon: FontAwesomeIcons.arrowLeftLong,
            label: l10n.mindMapAddLeft,
            onTap: () => controller.addBranch(kMindMapSideLeft),
          ),
          _AccessoryAction(
            icon: FontAwesomeIcons.arrowRightLong,
            label: l10n.mindMapAddRight,
            onTap: () => controller.addBranch(kMindMapSideRight),
          ),
        ] else ...<Widget>[
          _AccessoryAction(
            icon: FontAwesomeIcons.diagramSuccessor,
            label: l10n.mindMapAddChild,
            onTap: () => controller.addChild(),
          ),
          _AccessoryAction(
            icon: FontAwesomeIcons.diagramNext,
            label: l10n.mindMapAddSibling,
            onTap: () => controller.addSibling(),
          ),
        ],
        _AccessoryAction(
          icon: FontAwesomeIcons.turnDown,
          label: l10n.mindMapNewLine,
          onTap: _insertNewLine,
        ),
      ],
    );
  }
}

/// 大纲里编辑文字时的附件条。
class MindMapOutlineAccessoryBar extends StatelessWidget {
  const MindMapOutlineAccessoryBar({
    super.key,
    required this.controller,
    this.insertActions,
  });

  final MindMapEditingController controller;
  final MindMapEditInsertActions? insertActions;

  void _apply(MindMapDocument Function(MindMapDocument, String) op) {
    final id = controller.editingId;
    if (id == null) return;
    controller.commit(op(controller.document, id), select: id);
    controller.startEditing(id);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return _AccessoryCard(
      controller: controller,
      insertActions: insertActions,
      structureActions: <Widget>[
        _AccessoryAction(
          icon: FontAwesomeIcons.outdent,
          label: l10n.mindMapOutdent,
          onTap: () => _apply(MindMapOps.outdent),
        ),
        _AccessoryAction(
          icon: FontAwesomeIcons.indent,
          label: l10n.mindMapIndent,
          onTap: () => _apply(MindMapOps.indent),
        ),
        _AccessoryAction(
          icon: FontAwesomeIcons.arrowUp,
          label: l10n.mindMapMoveUp,
          onTap: () => _apply(
            (document, id) => MindMapOps.shift(document, id, up: true),
          ),
        ),
        _AccessoryAction(
          icon: FontAwesomeIcons.arrowDown,
          label: l10n.mindMapMoveDown,
          onTap: () => _apply(
            (document, id) => MindMapOps.shift(document, id, up: false),
          ),
        ),
      ],
    );
  }
}

/// 单行可横滑主操作栏 + 可展开格式条的浮动卡片。
class _AccessoryCard extends StatefulWidget {
  const _AccessoryCard({
    required this.controller,
    required this.structureActions,
    this.insertActions,
  });

  final MindMapEditingController controller;
  final List<Widget> structureActions;
  final MindMapEditInsertActions? insertActions;

  @override
  State<_AccessoryCard> createState() => _AccessoryCardState();
}

class _AccessoryCardState extends State<_AccessoryCard> {
  static const double _formatDividerHeight = 1;

  bool _formatOpen = false;
  double _formatSubExtent = 0;

  void _syncPanelExtent() {
    final extent = _formatOpen
        ? MindMapFormatBar.height + _formatDividerHeight + _formatSubExtent
        : 0.0;
    widget.controller.textSession.setPanelExtent(extent);
  }

  void _toggleFormat() {
    setState(() {
      _formatOpen = !_formatOpen;
      if (!_formatOpen) _formatSubExtent = 0;
    });
    _syncPanelExtent();
  }

  void _onFormatSubExtent(double extent) {
    if (extent == _formatSubExtent) return;
    _formatSubExtent = extent;
    if (_formatOpen) _syncPanelExtent();
  }

  @override
  void dispose() {
    if (_formatOpen || _formatSubExtent != 0) {
      widget.controller.textSession.setPanelExtent(0);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final dividerColor = scheme.outlineVariant.withValues(alpha: 0.55);
    Widget verticalDivider() => Container(
      width: 1,
      height: 24,
      margin: const EdgeInsets.symmetric(horizontal: 3),
      color: dividerColor,
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        8,
        0,
        8,
        MindMapAccessoryBar._bottomGap,
      ),
      child: DiaryFloatingToolbarSurface(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              AnimatedSize(
                duration: ExpressiveMotion.duration(
                  context,
                  ExpressiveMotion.medium,
                ),
                curve: ExpressiveMotion.spatial,
                alignment: Alignment.bottomCenter,
                child: _formatOpen
                    ? Column(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          MindMapFormatBar(
                            controller: widget.controller,
                            onPanelExtentChanged: _onFormatSubExtent,
                          ),
                          Divider(
                            height: _formatDividerHeight,
                            thickness: _formatDividerHeight,
                            color: dividerColor,
                          ),
                        ],
                      )
                    : const SizedBox(width: double.infinity),
              ),
              TextFieldTapRegion(
                child: SizedBox(
                  height: MindMapAccessoryBar.actionsHeight,
                  child: ListenableBuilder(
                    listenable: Listenable.merge(<Listenable>[
                      widget.controller,
                      widget.controller.textSession,
                    ]),
                    builder: (BuildContext context, Widget? _) {
                      final text = widget.controller.textSession.current;
                      Widget buildRow(BuildContext context, Widget? _) {
                        final id =
                            widget.controller.editingId ??
                            widget.controller.selectedId;
                        final node = id == null
                            ? null
                            : widget.controller.document.index[id];
                        final insert = widget.insertActions;
                        final hasLink =
                            (text?.linkRange != null) ||
                            (node?.href?.trim().isNotEmpty ?? false);
                        return Row(
                          children: <Widget>[
                            Expanded(
                              child: DesktopHorizontalScroll(
                                child: SingleChildScrollView(
                                  scrollDirection: Axis.horizontal,
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: <Widget>[
                                      _FormatToggleAction(
                                        label: l10n.mindMapFormat,
                                        selected: _formatOpen,
                                        onTap: _toggleFormat,
                                      ),
                                      ...widget.structureActions,
                                      if (insert != null) ...<Widget>[
                                        verticalDivider(),
                                        if (insert.onImage case final onImage?)
                                          _AccessoryAction(
                                            icon: FontAwesomeIcons.image,
                                            label: l10n.mindMapImage,
                                            selected: node?.image != null,
                                            onTap: node == null
                                                ? null
                                                : onImage,
                                          ),
                                        _AccessoryAction(
                                          icon: FontAwesomeIcons.squareCheck,
                                          label: l10n.mindMapTask,
                                          selected: node?.isTask ?? false,
                                          onTap: node == null
                                              ? null
                                              : insert.onToggleTask,
                                        ),
                                        _AccessoryAction(
                                          icon: FontAwesomeIcons.link,
                                          label: l10n.mindMapLink,
                                          selected: hasLink,
                                          onTap: node == null
                                              ? null
                                              : insert.onLink,
                                        ),
                                        _AccessoryAction(
                                          icon: FontAwesomeIcons.noteSticky,
                                          label: l10n.mindMapNote,
                                          selected: (node?.note ?? '')
                                              .trim()
                                              .isNotEmpty,
                                          onTap: node == null
                                              ? null
                                              : insert.onNote,
                                        ),
                                        _AccessoryAction(
                                          icon: FontAwesomeIcons.faceSmile,
                                          label: l10n.mindMapMarkers,
                                          selected:
                                              node?.icons.isNotEmpty ?? false,
                                          onTap: node == null
                                              ? null
                                              : insert.onMarkers,
                                        ),
                                        _AccessoryAction(
                                          icon: FontAwesomeIcons.tag,
                                          label: l10n.mindMapLabels,
                                          selected:
                                              node?.labels.isNotEmpty ?? false,
                                          onTap: node == null
                                              ? null
                                              : insert.onLabels,
                                        ),
                                      ],
                                      verticalDivider(),
                                      _DeleteAction(
                                        controller: widget.controller,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            verticalDivider(),
                            _AccessoryAction(
                              icon: FontAwesomeIcons.check,
                              label: l10n.mindMapDone,
                              width: 54,
                              onTap: widget.controller.stopEditing,
                            ),
                          ],
                        );
                      }

                      if (text == null) return buildRow(context, null);
                      return ListenableBuilder(
                        listenable: text,
                        builder: buildRow,
                      );
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// “Aa / 格式”开关按钮：展开 / 收起上方的文字格式条。
class _FormatToggleAction extends StatelessWidget {
  const _FormatToggleAction({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final ink = selected ? scheme.onSecondaryContainer : scheme.onSurface;
    return Tooltip(
      message: label,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 1, vertical: 3),
        child: Material(
          type: selected ? MaterialType.canvas : MaterialType.transparency,
          color: selected ? scheme.secondaryContainer : null,
          borderRadius: BorderRadius.circular(14),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(14),
            child: SizedBox(
              width: 52,
              height: MindMapAccessoryBar.actionsHeight - 6,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  Text(
                    'Aa',
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: ink,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      height: 1.05,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: ink,
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AccessoryAction extends StatelessWidget {
  const _AccessoryAction({
    required this.icon,
    required this.label,
    required this.onTap,
    this.color,
    this.selected = false,
    this.width = 52,
  });

  final FaIconData icon;
  final String label;
  final VoidCallback? onTap;

  /// 图标与文字的颜色；缺省为表面上的文字色。
  final Color? color;
  final bool selected;
  final double width;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final base =
        color ?? (selected ? scheme.onSecondaryContainer : scheme.onSurface);
    final ink = onTap == null ? base.withValues(alpha: 0.38) : base;
    return Tooltip(
      message: label,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 1, vertical: 3),
        child: Material(
          type: selected ? MaterialType.canvas : MaterialType.transparency,
          color: selected ? scheme.secondaryContainer : null,
          borderRadius: BorderRadius.circular(14),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(14),
            child: SizedBox(
              width: width,
              height: MindMapAccessoryBar.actionsHeight - 6,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  FaIcon(icon, size: 15, color: ink),
                  const SizedBox(height: 4),
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: ink,
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 删除正在编辑的主题（中心主题置灰）。
class _DeleteAction extends StatelessWidget {
  const _DeleteAction({required this.controller});

  final MindMapEditingController controller;

  @override
  Widget build(BuildContext context) {
    final id = controller.editingId ?? controller.selectedId;
    final isRoot = id == null || id == controller.document.root.id;
    return _AccessoryAction(
      icon: FontAwesomeIcons.trashCan,
      label: context.l10n.mindMapDelete,
      color: Theme.of(context).colorScheme.error,
      // 删掉后接着编辑相邻的主题，键盘不收起。
      onTap: isRoot
          ? null
          : () {
              controller.select(id);
              controller.deleteSelected(keepEditing: true);
            },
    );
  }
}
