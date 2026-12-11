import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../app/theme/expressive_motion.dart';
import '../../../core/database/mind_map/mind_map_ops.dart';
import '../../../core/database/mind_map/mind_map_rich_text.dart';
import '../../../core/database/mind_map/mind_map_schema.dart';
import '../../../l10n/app_localizations.dart';
import '../../diaries/models/diary_material_colors.dart';
import '../../diaries/models/diary_text_colors.dart';
import '../../diaries/providers/diary_saved_colors_provider.dart';
import '../../diaries/widgets/diary_color_panel/diary_color_host.dart';
import '../../diaries/widgets/diary_color_panel/diary_color_panel.dart';
import '../controllers/mind_map_editing_controller.dart';
import '../../widgets/desktop_horizontal_scroll.dart';
import '../../widgets/expressive_button_group.dart';
import '../../widgets/rich_text/inline_format_button.dart';
import '../../widgets/rich_text/inline_rich_text_controller.dart';
import '../controllers/mind_map_text_session.dart';
import '../models/mind_map_options.dart';
import '../viewmodels/mind_map_labels.dart';
import '../viewmodels/mind_map_visuals.dart';
import '../viewmodels/mind_map_text_colors.dart';

/// 编辑主题文字时工具栏里的快捷插入 / 属性操作回调（手机附件条与桌面浮动
/// 编辑栏共用），让用户在编辑途中无需先点“完成”退出即可操作节点富内容。
class MindMapEditInsertActions {
  const MindMapEditInsertActions({
    required this.onToggleTask,
    required this.onLink,
    required this.onNote,
    required this.onMarkers,
    required this.onLabels,
    this.onImage,
  });

  final VoidCallback onToggleTask;
  final VoidCallback onLink;
  final VoidCallback onNote;
  final VoidCallback onMarkers;
  final VoidCallback onLabels;
  final VoidCallback? onImage;
}

/// 编辑主题文字时的格式条（一行 [height] 高）：粗体、斜体、下划线、删除线
/// | 文字颜色、高亮 | 字号；桌面上还可附上 [insertActions]（待办、链接、
/// 图片、备注、贴纸、标签），编辑文字时不用先退出即可操作。
///
/// - 作用对象是 [MindMapEditingController.textSession] 里正在编辑的输入框：
///   有选区时改选中的字，没有时设“接下来打的字”的样式（见
///   [InlineRichTextController]）；按钮状态随选区实时刷新；
/// - 两个颜色按钮在按钮行之上展开正文同款的颜色面板 [DiaryColorPanel]
///   （色板 + 我的颜色、色系、自定义），颜色按原色写入；两个按钮就是目标
///   切换，再点一次收起。面板不走路由或对话框，键盘与输入框的焦点都不动；
///   自定义页的颜色代码输入框拿走焦点时，输入框不结束编辑（焦点在
///   [MindMapTextSession.toolbarFocus] 之内），应用后焦点还给输入框；
/// - 字号按钮同样在按钮行之上展开一排档位（小 / 中 / 大 / 特大，与主题样式
///   面板同一份 `style.size`），改的是正在编辑的整个主题（局部文字没有
///   字号），画布与大纲都按它放大；与颜色面板同一时间只开一个；
/// - 面板高度经 [onPanelExtentChanged]（缺省时直接经
///   [MindMapTextSession.setPanelExtent]）报给宿主，正在编辑的节点一并让开；
/// - 整条包在 [TextFieldTapRegion] 里：桌面上用鼠标点它不会让输入框失焦
///   （手机上触摸本就不会）。
class MindMapFormatBar extends ConsumerStatefulWidget {
  const MindMapFormatBar({
    super.key,
    required this.controller,
    this.onPanelExtentChanged,
    this.insertActions,
  });

  /// 按钮行的高度。
  static const double height = 44;

  /// 面板与上边、按钮行之间的留白。
  static const double _panelTopGap = 8;
  static const double _panelBottomGap = 4;

  /// 面板左右的留白。
  static const double _panelInset = 8;

  final MindMapEditingController controller;

  /// 展开的颜色 / 字号子面板高度变化时回调；为 null 时直接写入
  /// [MindMapTextSession.setPanelExtent]。手机附件条借此把格式行自身高度与
  /// 子面板高度合并上报。
  final ValueChanged<double>? onPanelExtentChanged;

  /// 可选的快捷插入动作（桌面端编辑浮动栏使用）；为 null 时只显示格式按钮。
  final MindMapEditInsertActions? insertActions;

  @override
  ConsumerState<MindMapFormatBar> createState() => _MindMapFormatBarState();
}

class _MindMapFormatBarState extends ConsumerState<MindMapFormatBar> {
  /// 颜色面板正在编辑的目标；null 为收起。
  DiaryColorTarget? _target;

  /// 字号面板展开着（与颜色面板互斥）。
  bool _sizeOpen = false;
  DiaryColorPanelMode _mode = DiaryColorPanelMode.swatches;
  DiaryMaterialFamily _family = DiaryMaterialFamily.red;
  List<Color> _documentColors = const <Color>[];
  double _reportedExtent = 0;

  MindMapTextSession get _session => widget.controller.textSession;

  @override
  void dispose() {
    if (_reportedExtent != 0) {
      if (widget.onPanelExtentChanged == null) {
        _session.setPanelExtent(0);
      }
    }
    super.dispose();
  }

  void _toggle(DiaryColorTarget target) {
    setState(() {
      _sizeOpen = false;
      if (_target == target) {
        _target = null;
      } else {
        _target = target;
        _scanDocumentColors();
      }
    });
  }

  void _toggleSize() => setState(() {
    _target = null;
    _sizeOpen = !_sizeOpen;
  });

  /// 给正在编辑的整个主题设字号（中号为默认，不写）。不带转场：输入框跟着
  /// 节点一起变大，不追着动画晃。点的就是当前档位时不提交（不留空的撤销）。
  void _setSize(MindMapTextSize size) {
    final controller = widget.controller;
    final id = controller.editingId;
    final node = id == null ? null : controller.document.index[id];
    if (id == null || node == null) return;
    if (MindMapNodeStyle(node.style).size == size) return;
    controller.commit(
      MindMapOps.setStyle(
        controller.document,
        id,
        kMindMapStyleSizeKey,
        size == MindMapTextSize.medium ? null : size.id,
      ),
      animate: false,
    );
  }

  void _scanDocumentColors() {
    final target = _target;
    if (target == null) return;
    _documentColors = mindMapDocumentColors(widget.controller.document, target);
  }

  void _onModeChanged(DiaryColorPanelMode mode) {
    if (mode == _mode) return;
    setState(() {
      _mode = mode;
      // 回到色板时把刚在色系页或自定义页用过的颜色排进来。
      if (mode == DiaryColorPanelMode.swatches) _scanDocumentColors();
    });
  }

  void _report(double extent) {
    if (extent == _reportedExtent) return;
    _reportedExtent = extent;
    final callback = widget.onPanelExtentChanged;
    if (callback != null) {
      callback(extent);
    } else {
      _session.setPanelExtent(extent);
    }
  }

  @override
  Widget build(BuildContext context) {
    return TextFieldTapRegion(
      child: Focus(
        focusNode: _session.toolbarFocus,
        child: ListenableBuilder(
          listenable: _session,
          builder: (BuildContext context, Widget? _) {
            final text = _session.current;
            if (text == null) {
              _report(0);
              return _buttons(null);
            }
            return ListenableBuilder(
              listenable: text,
              builder: (BuildContext context, Widget? _) => Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  AnimatedSize(
                    duration: ExpressiveMotion.duration(
                      context,
                      ExpressiveMotion.medium,
                    ),
                    curve: ExpressiveMotion.spatial,
                    alignment: Alignment.bottomCenter,
                    child: _panel(text),
                  ),
                  _buttons(text),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _panel(InlineRichTextController text) {
    if (_sizeOpen) return _sizePanel();
    final target = _target;
    if (target == null) {
      _report(0);
      return const SizedBox(width: double.infinity);
    }
    final l10n = context.l10n;
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final grid = DiaryColorGridLayout.resolve(
          innerWidth: constraints.maxWidth - 2 * MindMapFormatBar._panelInset,
        );
        final body = diaryColorPanelNaturalHeight(_mode, grid);
        _report(
          body +
              MindMapFormatBar._panelTopGap +
              MindMapFormatBar._panelBottomGap,
        );
        return Padding(
          padding: const EdgeInsets.fromLTRB(
            MindMapFormatBar._panelInset,
            MindMapFormatBar._panelTopGap,
            MindMapFormatBar._panelInset,
            MindMapFormatBar._panelBottomGap,
          ),
          child: DiaryColorPanel(
            host: _RichTextColorHost(text),
            target: target,
            title: target == DiaryColorTarget.text
                ? l10n.mindMapTextColor
                : l10n.mindMapHighlight,
            mode: _mode,
            onModeChanged: _onModeChanged,
            grid: grid,
            savedColors: ref.watch(diarySavedColorsProvider).forTarget(target),
            documentColors: _documentColors,
            bodyHeight: body,
            active: true,
            onEditSavedColors: ref.read(diarySavedColorsProvider.notifier).edit,
            materialFamily: _family,
            onMaterialFamilyChanged: (DiaryMaterialFamily family) =>
                _family = family,
          ),
        );
      },
    );
  }

  /// 字号面板：左边标题，右边一组紧凑的档位按钮，固定 [_sizeRowHeight] 高
  /// （紧凑按钮组不改为纵向，报给画布与大纲的高度才准）。
  Widget _sizePanel() {
    _report(
      _sizeRowHeight +
          MindMapFormatBar._panelTopGap +
          MindMapFormatBar._panelBottomGap,
    );
    final l10n = context.l10n;
    final controller = widget.controller;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        MindMapFormatBar._panelInset + 4,
        MindMapFormatBar._panelTopGap,
        MindMapFormatBar._panelInset,
        MindMapFormatBar._panelBottomGap,
      ),
      child: SizedBox(
        height: _sizeRowHeight,
        child: ListenableBuilder(
          listenable: controller,
          builder: (BuildContext context, Widget? _) {
            final node = switch (controller.editingId) {
              final id? => controller.document.index[id],
              null => null,
            };
            final size = node == null
                ? MindMapTextSize.medium
                : MindMapNodeStyle(node.style).size;
            return Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    l10n.mindMapFontSize,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                ),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: ExpressiveButtonGroup<MindMapTextSize>(
                    dense: true,
                    segments: <ButtonSegment<MindMapTextSize>>[
                      for (final value in MindMapTextSize.values)
                        ButtonSegment<MindMapTextSize>(
                          value: value,
                          label: Text(mindMapTextSizeLabel(l10n, value)),
                        ),
                    ],
                    selected: <MindMapTextSize>{size},
                    onSelectionChanged: node == null
                        ? null
                        : (value) => _setSize(value.first),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  /// 字号面板一排的高度（紧凑按钮组的高度）。
  static const double _sizeRowHeight = 36;

  Widget _buttons(InlineRichTextController? text) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final insert = widget.insertActions;

    Widget slot(Widget child) => insert == null
        ? Expanded(child: child)
        : SizedBox(width: 42, height: MindMapFormatBar.height, child: child);

    Widget toggle(FaIconData icon, String label, InlineMark mark) => slot(
      InlineFormatButton(
        icon: icon,
        label: label,
        selected: text?.isActive(mark) ?? false,
        onTap: text == null ? null : () => text.toggle(mark),
      ),
    );
    Widget color(FaIconData icon, String label, DiaryColorTarget target) {
      final value = parseDiaryColorValue(
        text?.colorOf(mindMapColorMarkOf(target)),
      );
      return slot(
        InlineFormatButton(
          icon: icon,
          label: label,
          selected: _target == target,
          indicator: value ?? scheme.outlineVariant,
          onTap: text == null ? null : () => _toggle(target),
        ),
      );
    }

    Widget divider() => Container(
      width: 1,
      height: 20,
      margin: EdgeInsets.symmetric(horizontal: insert == null ? 0 : 4),
      color: scheme.outlineVariant.withValues(alpha: 0.6),
    );

    final formatChildren = <Widget>[
      toggle(FontAwesomeIcons.bold, l10n.mindMapBold, InlineMark.bold),
      toggle(FontAwesomeIcons.italic, l10n.mindMapItalic, InlineMark.italic),
      toggle(
        FontAwesomeIcons.underline,
        l10n.mindMapUnderline,
        InlineMark.underline,
      ),
      toggle(
        FontAwesomeIcons.strikethrough,
        l10n.mindMapStrike,
        InlineMark.strike,
      ),
      divider(),
      color(
        FontAwesomeIcons.font,
        l10n.mindMapTextColor,
        DiaryColorTarget.text,
      ),
      color(
        FontAwesomeIcons.highlighter,
        l10n.mindMapHighlight,
        DiaryColorTarget.background,
      ),
      slot(
        InlineFormatButton(
          icon: FontAwesomeIcons.textHeight,
          label: l10n.mindMapFontSize,
          selected: _sizeOpen,
          onTap: text == null ? null : _toggleSize,
        ),
      ),
    ];

    if (insert == null) {
      return SizedBox(
        height: MindMapFormatBar.height,
        child: Row(children: formatChildren),
      );
    }

    return SizedBox(
      height: MindMapFormatBar.height,
      child: ListenableBuilder(
        listenable: widget.controller,
        builder: (BuildContext context, Widget? _) {
          final id = widget.controller.editingId;
          final node = id == null ? null : widget.controller.document.index[id];
          final hasLink =
              (text?.linkRange != null) ||
              (node?.href?.trim().isNotEmpty ?? false);
          Widget insertButton(
            FaIconData icon,
            String label,
            bool selected,
            VoidCallback onTap,
          ) => slot(
            InlineFormatButton(
              icon: icon,
              label: label,
              selected: selected,
              onTap: node == null ? null : onTap,
            ),
          );
          return DesktopHorizontalScroll(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  ...formatChildren,
                  divider(),
                  insertButton(
                    FontAwesomeIcons.squareCheck,
                    l10n.mindMapTask,
                    node?.isTask ?? false,
                    insert.onToggleTask,
                  ),
                  insertButton(
                    FontAwesomeIcons.link,
                    l10n.mindMapLink,
                    hasLink,
                    insert.onLink,
                  ),
                  if (insert.onImage case final onImage?)
                    insertButton(
                      FontAwesomeIcons.image,
                      l10n.mindMapImage,
                      node?.image != null,
                      onImage,
                    ),
                  insertButton(
                    FontAwesomeIcons.noteSticky,
                    l10n.mindMapNote,
                    (node?.note ?? '').trim().isNotEmpty,
                    insert.onNote,
                  ),
                  insertButton(
                    FontAwesomeIcons.faceSmile,
                    l10n.mindMapMarkers,
                    node?.icons.isNotEmpty ?? false,
                    insert.onMarkers,
                  ),
                  insertButton(
                    FontAwesomeIcons.tag,
                    l10n.mindMapLabels,
                    node?.labels.isNotEmpty ?? false,
                    insert.onLabels,
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// 颜色面板作用在正在编辑的主题文字上：有选区时改选中的字，没有时设接下来
/// 打的字（见 [InlineRichTextController.setColor]）。按输入框判等，每次
/// 构建新建一个也不会让面板重新订阅。
final class _RichTextColorHost implements DiaryColorHost {
  const _RichTextColorHost(this.text);

  final InlineRichTextController text;

  @override
  DiaryColorValue colorValue(DiaryColorTarget target) =>
      DiaryColorValue.parse(text.colorOf(mindMapColorMarkOf(target)));

  @override
  void applyColor(DiaryColorTarget target, Color? color) => text.setColor(
    mindMapColorMarkOf(target),
    color == null ? null : encodeDiaryColor(color),
  );

  @override
  Object? get selectionToken => text.selection;

  @override
  void addListener(VoidCallback listener) => text.addListener(listener);

  @override
  void removeListener(VoidCallback listener) => text.removeListener(listener);

  @override
  bool operator ==(Object other) =>
      other is _RichTextColorHost && identical(other.text, text);

  @override
  int get hashCode => identityHashCode(text);
}
