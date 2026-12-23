import 'dart:async';

import 'package:appflowy_editor/appflowy_editor.dart' as af;
import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/app/theme/expressive_controls.dart';
import 'package:node_diary/core/database/diary_blocks/diary_blocks_schema.dart';
import 'package:node_diary/core/services/diary_media_storage_service.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/diaries/controllers/diary_block_editing.dart';
import 'package:node_diary/ui/diaries/controllers/diary_editor_controller.dart';
import 'package:node_diary/ui/diaries/controllers/diary_editor_insert.dart';
import 'package:node_diary/ui/diaries/controllers/diary_paragraph_indent_editing.dart';
import 'package:node_diary/ui/diaries/controllers/diary_table_editing.dart';
import 'package:node_diary/ui/diaries/controllers/diary_text_style_editing.dart';
import 'package:node_diary/ui/diaries/controllers/diary_toggle_editing.dart';
import 'package:node_diary/ui/diaries/models/diary_toolbar_layout.dart';
import 'package:node_diary/ui/diaries/models/diary_toolbar_preferences.dart';
import 'package:node_diary/ui/diaries/models/diary_text_style_options.dart';
import 'package:node_diary/ui/diaries/models/diary_toolbar_time_format.dart';
import 'package:node_diary/ui/widgets/expressive_loading_indicator.dart';
import 'package:node_diary/ui/widgets/expressive_state_blend.dart';

import 'diary_link_dialog.dart';

/// 工具栏保持同一套尺寸与图标，动作直接作用于 AppFlowy 选区和节点。
const double kDiaryToolbarIconSize = 14;
const BoxConstraints kDiaryToolbarButtonConstraints = BoxConstraints.tightFor(
  width: 32,
  height: 32,
);

bool isDiaryToolbarItemActive(
  DiaryToolbarItem item,
  Map<String, Object?> attributes,
) => switch (item) {
  DiaryToolbarItem.bold => attributes['bold'] == true,
  DiaryToolbarItem.italic => attributes['italic'] == true,
  DiaryToolbarItem.underline => attributes['underline'] == true,
  DiaryToolbarItem.strikeThrough => attributes['strikethrough'] == true,
  DiaryToolbarItem.superscript =>
    attributes[kDiaryInlineScript] == kDiaryScriptSuper,
  DiaryToolbarItem.subscript =>
    attributes[kDiaryInlineScript] == kDiaryScriptSub,
  DiaryToolbarItem.inlineCode => attributes['code'] == true,
  DiaryToolbarItem.textColor => attributes['font_color'] != null,
  DiaryToolbarItem.backgroundColor => attributes['bg_color'] != null,
  DiaryToolbarItem.headerStyle => attributes['type'] == 'heading',
  DiaryToolbarItem.align =>
    DiaryTextAlign.fromAttribute(attributes['align']) != DiaryTextAlign.left,
  DiaryToolbarItem.fontSize => attributes['size'] != null,
  DiaryToolbarItem.orderedList => attributes['type'] == 'numbered_list',
  DiaryToolbarItem.bulletList => attributes['type'] == 'bulleted_list',
  DiaryToolbarItem.checkList => attributes['type'] == 'todo_list',
  DiaryToolbarItem.codeBlock => attributes['type'] == 'code',
  DiaryToolbarItem.quote => attributes['type'] == 'quote',
  // 光标在提示块里（选区的块都是提示块）；面板开着时由工具栏经
  // `panelOpen` 另行点亮。
  DiaryToolbarItem.callout => attributes['type'] == 'callout',
  // 光标在折叠块的标题里（选区的块都是折叠块）。
  DiaryToolbarItem.toggle => attributes['type'] == 'toggle_list',
  DiaryToolbarItem.indent =>
    attributes[kDiaryParagraphIndentKey] == true ||
        (attributes['depth'] is num && (attributes['depth'] as num) > 0),
  DiaryToolbarItem.link => attributes['href'] != null,
  _ => false,
};

/// 把标准尺寸（[width] × 一格高）的工具按工具栏大小 [scale] 缩放：图标、
/// 可见按钮、选中底色、按压水波与点按区域一起等比变化，各按钮自己不必知道
/// 大小。标准大小原样返回，与改版前逐像素一致。悬浮工具栏与段落操作栏
/// 共用。
Widget diaryToolbarScaledTool(
  Widget tool, {
  required double width,
  required double scale,
}) {
  final standard = SizedBox(
    width: width,
    height: kDiaryToolbarButtonExtent,
    child: Center(child: tool),
  );
  if (scale == 1) return standard;
  return SizedBox(
    width: width * scale,
    height: diaryToolbarButtonExtent(scale),
    child: FittedBox(child: standard),
  );
}

/// 构建一个工具按钮。[onPressed] 给出时取代默认动作（有序 / 无序列表由
/// 工具栏决定转为列表还是打开列表面板，标题、对齐、字号打开各自的面板），
/// [panelOpen] 为它的面板正开着，与“选区正处在这种格式里”一样显示选中态。
/// 对齐按钮的图标随选区当前的对齐变化。
Widget buildDiaryToolbarItem(
  BuildContext context,
  DiaryToolbarItem item,
  DiaryEditorController controller, {
  VoidCallback? onPressed,
  bool panelOpen = false,
  String? currentTimeFormatPattern,
  VoidCallback? onRecordingPressed,
  bool recordingOpen = false,
  VoidCallback? onAiPressed,
  bool aiOpen = false,
  void Function(DiaryMediaKind)? onMediaPressed,
  DiaryMediaKind? activeMediaKind,
  bool mediaImportBusy = false,
}) => DiaryToolbarAction(
  tool: item,
  controller: controller,
  onPressed: onPressed,
  panelOpen: panelOpen,
  currentTimeFormatPattern: currentTimeFormatPattern,
  onRecordingPressed: onRecordingPressed,
  recordingOpen: recordingOpen,
  onAiPressed: onAiPressed,
  aiOpen: aiOpen,
  onMediaPressed: onMediaPressed,
  activeMediaKind: activeMediaKind,
  mediaImportBusy: mediaImportBusy,
).buildButton();

typedef DiaryToolbarButtonSnapshot = ({
  bool active,
  bool enabled,
  DiaryTextAlign? align,
});

/// Flutter 与原生常驻行共用的工具动作。只读取当前会话，监听范围由渲染端决定。
@immutable
class DiaryToolbarAction {
  const DiaryToolbarAction({
    required this.tool,
    required this.controller,
    this.onPressed,
    this.panelOpen = false,
    this.currentTimeFormatPattern,
    this.onRecordingPressed,
    this.recordingOpen = false,
    this.onAiPressed,
    this.aiOpen = false,
    this.onMediaPressed,
    this.activeMediaKind,
    this.mediaImportBusy = false,
  });

  final DiaryToolbarItem tool;
  final DiaryEditorController controller;
  final VoidCallback? onPressed;
  final bool panelOpen;
  final String? currentTimeFormatPattern;
  final VoidCallback? onRecordingPressed;
  final bool recordingOpen;
  final VoidCallback? onAiPressed;
  final bool aiOpen;
  final void Function(DiaryMediaKind)? onMediaPressed;
  final DiaryMediaKind? activeMediaKind;
  final bool mediaImportBusy;

  Listenable? get listenable => switch (tool) {
    DiaryToolbarItem.image ||
    DiaryToolbarItem.video ||
    DiaryToolbarItem.attachment ||
    DiaryToolbarItem.recording ||
    DiaryToolbarItem.ai ||
    DiaryToolbarItem.currentTime ||
    DiaryToolbarItem.divider ||
    DiaryToolbarItem.clearFormat => null,
    // 撤销 / 重做直接订阅 historyState，既在 AppFlowy 记入撤销栈后同步刷新，
    // 又避免每次输入或移动光标时无谓唤醒这两颗按钮。
    DiaryToolbarItem.undo || DiaryToolbarItem.redo => controller.historyState,
    _ => controller,
  };

  DiaryToolbarButtonSnapshot snapshot({bool outdent = false}) {
    final active =
        panelOpen ||
        switch (tool) {
          DiaryToolbarItem.recording => recordingOpen,
          DiaryToolbarItem.ai => aiOpen,
          // 颜色只用标记展示选区色，面板打开才点亮整个按钮。
          DiaryToolbarItem.textColor ||
          DiaryToolbarItem.backgroundColor => false,
          DiaryToolbarItem.table => diarySelectionInTable(controller),
          DiaryToolbarItem.codeBlock => diarySelectionInCodeBlock(controller),
          _ =>
            listenable == controller &&
                isDiaryToolbarItemActive(tool, controller.activeAttributes),
        };
    final enabled =
        !controller.readOnly &&
        switch (tool) {
          DiaryToolbarItem.undo => controller.hasUndo,
          DiaryToolbarItem.redo => controller.hasRedo,
          DiaryToolbarItem.recording =>
            !mediaImportBusy && onRecordingPressed != null,
          DiaryToolbarItem.ai => !mediaImportBusy && onAiPressed != null,
          DiaryToolbarItem.image ||
          DiaryToolbarItem.video ||
          DiaryToolbarItem.attachment =>
            !mediaImportBusy && !recordingOpen && onMediaPressed != null,
          // 格子里只能放段落，不缩进（缩进即成为上一段的子块）。
          // 正文段落只缩进首行（见 diary_paragraph_indent_editing）。
          DiaryToolbarItem.indent =>
            !diarySelectionInTable(controller) &&
                switch (diaryFirstLineIndentTargets(controller)) {
                  final targets? =>
                    outdent
                        ? canOutdentDiaryFirstLine(controller, targets)
                        : canIndentDiaryFirstLine(controller, targets),
                  null =>
                    outdent
                        ? af.isOutdentable(controller.state)
                        : af.isIndentable(controller.state),
                },
          // 代码块里的文字是原文，不写上下标：选区只落在代码块里时停用。
          DiaryToolbarItem.superscript || DiaryToolbarItem.subscript =>
            controller.selection == null ||
                diaryTextStyleTargets(controller).isNotEmpty,
          _ => true,
        };
    final align = tool == DiaryToolbarItem.align
        ? DiaryTextAlign.fromAttribute(controller.activeAttributes['align'])
        : null;
    return (active: active, enabled: enabled, align: align);
  }

  DiaryMediaKind? get mediaKind => switch (tool) {
    DiaryToolbarItem.image => DiaryMediaKind.image,
    DiaryToolbarItem.video => DiaryMediaKind.video,
    DiaryToolbarItem.attachment => DiaryMediaKind.attachment,
    _ => null,
  };

  bool get loading => activeMediaKind != null && activeMediaKind == mediaKind;

  String label(AppLocalizations l10n, {bool outdent = false}) =>
      tool == DiaryToolbarItem.indent
      ? (outdent ? l10n.diaryEditorOutdent : l10n.diaryEditorIndent)
      : tool.label(l10n);

  FaIconData icon(
    DiaryToolbarButtonSnapshot snapshot, {
    bool outdent = false,
  }) => outdent
      ? FontAwesomeIcons.outdent
      : snapshot.align != null
      ? diaryTextAlignIcon(snapshot.align!)
      : tool.iconData;

  VoidCallback? callback(
    BuildContext context,
    DiaryToolbarButtonSnapshot snapshot, {
    bool outdent = false,
  }) {
    if (!snapshot.enabled) return null;
    if (onPressed != null) return onPressed;
    if (mediaKind case final kind?) return () => onMediaPressed!(kind);
    return switch (tool) {
      DiaryToolbarItem.recording => onRecordingPressed,
      DiaryToolbarItem.ai => onAiPressed,
      DiaryToolbarItem.currentTime => () => insertDiaryToolbarCurrentTime(
        context,
        controller,
        formatPattern: currentTimeFormatPattern,
      ),
      DiaryToolbarItem.link => () => unawaited(
        editDiaryLink(context, controller),
      ),
      _ => () => _apply(tool, controller, outdent: outdent),
    };
  }

  Widget buildButton() {
    final button = _DiaryToolbarItemButton(action: this);
    if (tool != DiaryToolbarItem.indent) return button;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        button,
        const SizedBox(width: kDiaryToolbarIndentGap),
        _DiaryToolbarItemButton(action: this, outdent: true),
      ],
    );
  }
}

/// Flutter 按钮只订阅所需的控制器，快照变化时才重建。
class _DiaryToolbarItemButton extends StatefulWidget {
  const _DiaryToolbarItemButton({required this.action, this.outdent = false});

  final DiaryToolbarAction action;
  final bool outdent;

  @override
  State<_DiaryToolbarItemButton> createState() =>
      _DiaryToolbarItemButtonState();
}

class _DiaryToolbarItemButtonState extends State<_DiaryToolbarItemButton> {
  late DiaryToolbarButtonSnapshot _snapshot;
  Listenable? _listened;

  @override
  void initState() {
    super.initState();
    _listened = widget.action.listenable;
    _snapshot = widget.action.snapshot(outdent: widget.outdent);
    _listened?.addListener(_onControllerChanged);
  }

  @override
  void didUpdateWidget(_DiaryToolbarItemButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    final nextListened = widget.action.listenable;
    if (!identical(_listened, nextListened)) {
      _listened?.removeListener(_onControllerChanged);
      _listened = nextListened;
      _listened?.addListener(_onControllerChanged);
    }
    _snapshot = widget.action.snapshot(outdent: widget.outdent);
  }

  @override
  void dispose() {
    _listened?.removeListener(_onControllerChanged);
    super.dispose();
  }

  void _onControllerChanged() {
    if (!mounted) return;
    final next = widget.action.snapshot(outdent: widget.outdent);
    if (next != _snapshot) {
      setState(() => _snapshot = next);
    }
  }

  @override
  Widget build(BuildContext context) {
    final action = widget.action;
    final outdent = widget.outdent;
    final snapshot = _snapshot;
    return ExpressiveStateBlend(
      active: snapshot.active,
      builder: (context, t, _) {
        final colors = Theme.of(context).colorScheme;
        return IconButton(
          tooltip: action.label(context.l10n, outdent: outdent),
          onPressed: action.callback(context, snapshot, outdent: outdent),
          constraints: kDiaryToolbarButtonConstraints,
          padding: EdgeInsets.zero,
          visualDensity: VisualDensity.compact,
          style: ButtonStyle(
            tapTargetSize: MaterialTapTargetSize.padded,
            shape: ExpressiveControls.shape,
            backgroundColor: WidgetStatePropertyAll(
              colors.primaryContainer.withValues(alpha: t),
            ),
            foregroundColor: WidgetStatePropertyAll(
              Color.lerp(colors.onSurface, colors.onPrimaryContainer, t),
            ),
          ),
          icon: action.loading
              ? ExpressiveLoadingIndicator(
                  size: 16,
                  semanticLabel: context.l10n.diaryMediaImporting,
                )
              : FaIcon(
                  action.icon(snapshot, outdent: outdent),
                  size: kDiaryToolbarIconSize,
                ),
        );
      },
    );
  }
}

void _apply(
  DiaryToolbarItem item,
  DiaryEditorController controller, {
  bool outdent = false,
}) {
  final inline = switch (item) {
    DiaryToolbarItem.bold => 'bold',
    DiaryToolbarItem.italic => 'italic',
    DiaryToolbarItem.underline => 'underline',
    DiaryToolbarItem.strikeThrough => 'strikethrough',
    DiaryToolbarItem.inlineCode => 'code',
    _ => null,
  };
  if (inline != null) {
    controller.toggle(inline);
    return;
  }
  final type = switch (item) {
    DiaryToolbarItem.checkList => 'todo_list',
    DiaryToolbarItem.quote => 'quote',
    _ => null,
  };
  if (type != null) {
    controller.setBlockType(
      controller.activeAttributes['type'] == type ? 'paragraph' : type,
      attributes: type == 'todo_list' ? {'checked': false} : const {},
    );
    return;
  }
  switch (item) {
    case DiaryToolbarItem.superscript:
      toggleDiaryScript(controller, DiaryScript.superscript);
    case DiaryToolbarItem.subscript:
      toggleDiaryScript(controller, DiaryScript.subscript);
    case DiaryToolbarItem.toggle:
      // 不全是折叠块时转为折叠块，全是时转回正文（代码块除外）。
      toggleDiaryToggleBlocks(controller);
    case DiaryToolbarItem.divider:
      // 与 `/` 菜单同一条插入（落点规则见 insertDiaryDivider）。
      insertDiaryDivider(controller);
    case DiaryToolbarItem.undo:
      controller.undo();
    case DiaryToolbarItem.redo:
      controller.redo();
    case DiaryToolbarItem.indent:
      // 正文段落：只缩进首行，多行段落折行后的各行仍顶格；列表、待办等
      // 仍是真实的嵌套层级。
      final paragraphs = diaryFirstLineIndentTargets(controller);
      if (paragraphs != null) {
        outdent
            ? outdentDiaryFirstLine(controller, paragraphs)
            : indentDiaryFirstLine(controller, paragraphs);
      } else {
        (outdent ? af.outdentCommand : af.indentCommand).handler(
          controller.state,
        );
      }
    case DiaryToolbarItem.clearFormat:
      final transaction = controller.state.transaction;
      addDiaryClearFormat(transaction, controller.selectedNodes);
      transaction.afterSelection = controller.selection;
      controller.apply(transaction);
    default:
      break;
  }
}

/// 对齐的图标：工具栏「对齐」按钮（按选区当前的对齐）与对齐面板共用。
FaIconData diaryTextAlignIcon(DiaryTextAlign align) => switch (align) {
  DiaryTextAlign.left => FontAwesomeIcons.alignLeft,
  DiaryTextAlign.center => FontAwesomeIcons.alignCenter,
  DiaryTextAlign.right => FontAwesomeIcons.alignRight,
  DiaryTextAlign.justify => FontAwesomeIcons.alignJustify,
};
