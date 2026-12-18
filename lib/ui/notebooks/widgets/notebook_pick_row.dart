import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../app/theme/expressive_motion.dart';
import '../../../core/database/app_database.dart';
import '../../app_surface/widgets/on_glass.dart';
import '../../widgets/expressive_icon_swap.dart';
import '../../widgets/expressive_state_blend.dart';
import '../models/notebook_pick_selection.dart';
import '../viewmodels/notebook_tree_rows.dart';
import '../viewmodels/notebook_view.dart';
import 'notebook_cover_parts.dart';
import 'notebook_pick_chapter_strip.dart';
import 'notebook_tree_toggle.dart';

/// 收录选择器的一行（底部面板与发布面板的日记本子页共用），外观沿用发布
/// 面板的标签行：32dp 图标圆（日记本的容器色）、名称（bodyLarge w600）、
/// 篇数与私密图标，行尾为勾选状态。
///
/// - [state] 为三态：空心圆 / 实心勾 / 实心减号（“部分已收进”）；切换经
///   [ExpressiveIconSwap]，底色经 [ExpressiveStateBlend] 补间；
/// - [showCheck] 为 false 时行尾不显示勾选（“移动到…”点一下就选定）；
/// - [indent] 为树形列表里的缩进级数（子本缩在上级下面，见
///   `notebookTreeRows`）；私密图标看生效可见性（上级私密的子本同样标出）；
/// - [toggle] 不为 null 时（下面有列出来的子本）勾选前多一个展开 / 收起按钮
///   （40 × 40，见 `NotebookFoldableRows`），点它不改勾选；
/// - 画在玻璃面板上时（[OnGlass]）未选中的行底换成半透明凹槽色（与发布
///   面板里的标签行同一口径），选中的本子容器色不变。
/// - [showChapters] 为 true 且 [chapters] 非空时，在行内顺滑展开章节胶囊
///   供直接挑选（[onSelectChapter] 回调目标章节 id，null 为“未分章”）。
class NotebookPickRow extends StatelessWidget {
  const NotebookPickRow({
    super.key,
    required this.notebook,
    required this.state,
    required this.onTap,
    this.count,
    this.showCheck = true,
    this.indent = 0,
    this.maxIndent,
    this.toggle,
    this.chapters = const <NotebookChapter>[],
    this.selectedChapterId,
    this.showChapters = false,
    this.allowNoChapterHighlight = false,
    this.onSelectChapter,
  });

  final NotebookView notebook;
  final NotebookPickState state;
  final VoidCallback? onTap;

  /// 篇数；null 时不显示。
  final int? count;
  final bool showCheck;

  /// 缩进级数，绘制时经 [notebookTreeIndentWidth] 按可用宽度换算并封顶。
  final int indent;

  /// 所在列表里的最大逻辑缩进级数，用于窄屏等比收紧步长时保持各层对齐。
  final int? maxIndent;

  /// 子本的展开 / 收起；没有列出来的子本时为 null。
  final NotebookRowToggle? toggle;

  /// 这本日记本的章节列表；空时不展开章节选择区。
  final List<NotebookChapter> chapters;

  /// 当前选中的章节 id；null 表示未分章。
  final String? selectedChapterId;

  /// 是否在行内展开章节选择区。
  final bool showChapters;

  /// 单选模式下不预先高亮“未分章”，由用户点击具体项确认。
  final bool allowNoChapterHighlight;

  /// 点击章节胶囊时的回调；为 null 时不提供章节选择。
  final ValueChanged<String?>? onSelectChapter;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isLight = theme.brightness == Brightness.light;
    final accent = notebookAccentColors(notebook.color, scheme);
    final active = state != NotebookPickState.none;
    final count = this.count;
    final toggle = this.toggle;
    final onSelectChapter = this.onSelectChapter;
    final supportsChapters = chapters.isNotEmpty && onSelectChapter != null;
    final privateIcon = switch (notebook.effectiveVisibility) {
      NotebookVisibility.locked => FontAwesomeIcons.lock,
      NotebookVisibility.hidden => FontAwesomeIcons.eyeSlash,
      NotebookVisibility.normal => null,
    };
    final mutedStyle = theme.textTheme.bodySmall?.copyWith(
      color: scheme.onSurfaceVariant,
    );
    final (checkIcon, checkColor) = switch (state) {
      NotebookPickState.all => (
        FontAwesomeIcons.solidCircleCheck,
        accent.onContainer,
      ),
      NotebookPickState.some => (
        FontAwesomeIcons.circleMinus,
        accent.onContainer,
      ),
      NotebookPickState.none => (
        FontAwesomeIcons.circle,
        scheme.outlineVariant,
      ),
    };
    final mainRow = Semantics(
      checked: showCheck ? state == NotebookPickState.all : null,
      mixed: showCheck && state == NotebookPickState.some ? true : null,
      button: !showCheck,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              children: <Widget>[
                NotebookIconCircle(
                  icon: notebook.icon,
                  accent: accent,
                  size: 32,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(
                        notebook.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyLarge?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (count != null || privateIcon != null)
                        Row(
                          children: <Widget>[
                            if (count != null)
                              Flexible(
                                child: Text(
                                  l10n.notebookEntryCount(count),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: mutedStyle,
                                ),
                              ),
                            if (privateIcon != null) ...<Widget>[
                              if (count != null) const SizedBox(width: 6),
                              FaIcon(
                                privateIcon,
                                size: 11,
                                color: scheme.onSurfaceVariant,
                                semanticLabel:
                                    notebook.effectiveVisibility ==
                                        NotebookVisibility.locked
                                    ? l10n.notebookStateLocked
                                    : l10n.notebookStateHidden,
                              ),
                            ],
                          ],
                        ),
                    ],
                  ),
                ),
                if (toggle != null)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(start: 4),
                    child: NotebookTreeToggleButton(
                      key: ValueKey<String>(
                        'notebook_pick_toggle_${notebook.id}',
                      ),
                      toggle: toggle,
                      compact: true,
                    ),
                  ),
                if (showCheck) ...<Widget>[
                  SizedBox(width: toggle == null ? 8 : 4),
                  ExpressiveIconSwap(
                    switchKey: state,
                    child: FaIcon(checkIcon, size: 18, color: checkColor),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
    final card = ExpressiveStateBlend(
      active: active && (showCheck || showChapters),
      builder: (context, t, child) => Material(
        color: Color.lerp(
          notebookPickRowColor(context),
          accent.container.withValues(alpha: isLight ? 0.72 : 0.6),
          t,
        ),
        borderRadius: BorderRadius.circular(12),
        child: child,
      ),
      child: supportsChapters
          ? Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                mainRow,
                AnimatedSize(
                  duration: ExpressiveMotion.duration(
                    context,
                    ExpressiveMotion.fast,
                  ),
                  curve: ExpressiveMotion.effects,
                  alignment: Alignment.topCenter,
                  child: showChapters
                      ? NotebookPickChapterStrip(
                          notebookId: notebook.id,
                          accent: accent,
                          chapters: chapters,
                          selectedChapterId: selectedChapterId,
                          allowNoneSelected: allowNoChapterHighlight,
                          onSelect: onSelectChapter,
                        )
                      : const SizedBox(width: double.infinity),
                ),
              ],
            )
          : mainRow,
    );
    if (indent <= 0) {
      return Padding(padding: const EdgeInsets.only(bottom: 8), child: card);
    }
    // 固定件（内边距 24 + 图标圆 32 + 缝 12 + 折叠 44 + 勾选 26）+ 最小标题 64dp。
    final reservedWidth = showCheck ? 202.0 : 176.0;
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) => Padding(
        padding: EdgeInsetsDirectional.only(
          start: notebookTreeIndentWidth(
            indent,
            availableWidth: constraints.maxWidth,
            reservedWidth: reservedWidth,
            maxIndentInList: maxIndent,
          ),
          bottom: 8,
        ),
        child: card,
      ),
    );
  }
}

/// 选择器顶部的“＋ 新建日记本”行，与 [NotebookPickRow] 同一表面。
/// [label] 缺省时使用“新建日记本”（转移到子日记本面板传入“新建子日记本”）。
class NotebookPickCreateRow extends StatelessWidget {
  const NotebookPickCreateRow({super.key, required this.onTap, this.label});

  final VoidCallback onTap;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: notebookPickRowColor(context),
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                FaIcon(FontAwesomeIcons.plus, size: 12, color: scheme.primary),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    label ?? context.l10n.notebookNew,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: scheme.primary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 选择器各行（含上级选择面板的“无”）未选中时的行底：玻璃面板上为半透明
/// 凹槽色，否则为原来的浅灰底。
Color notebookPickRowColor(BuildContext context) {
  final scheme = Theme.of(context).colorScheme;
  return OnGlass.of(context)
      ? OnGlass.wellColor(scheme)
      : scheme.surfaceContainerHighest.withValues(alpha: 0.45);
}
