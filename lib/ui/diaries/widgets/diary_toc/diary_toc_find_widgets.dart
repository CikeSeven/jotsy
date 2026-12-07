import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../../l10n/app_localizations.dart';

/// 目录浮动卡片与宽窗口常驻侧栏共用的关键词命中数胶囊（#504）。
///
/// 配色与正文查找高亮（`DiaryFindHighlightStyles` / DESIGN.md §5.6）同源：
/// - [isCurrent] 为 true（当前匹配落在此节）：`primary` 底 + `onPrimary` 字；
/// - 其余含匹配章节：`primaryContainer` 底 + `onPrimaryContainer` 字。
class DiaryTocFindCountBadge extends StatelessWidget {
  const DiaryTocFindCountBadge({
    super.key,
    required this.count,
    required this.isCurrent,
  });

  final int count;
  final bool isCurrent;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final label = count > 99 ? '99+' : '$count';
    final bg = isCurrent ? colors.primary : colors.primaryContainer;
    final fg = isCurrent ? colors.onPrimary : colors.onPrimaryContainer;
    final style = (theme.textTheme.labelSmall ?? const TextStyle()).copyWith(
      fontSize: 11,
      fontWeight: FontWeight.w700,
      height: 1.1,
      color: fg,
      fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
    );

    return Container(
      constraints: const BoxConstraints(minWidth: 20),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2.5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      alignment: Alignment.center,
      child: Text(label, style: style, maxLines: 1),
    );
  }
}

/// 首个标题之前（文首）存在查找命中时，在目录列表上方展示的快捷定位行（#504）。
///
/// 不插入标题 `ListView` 内部，避免改动标题下标与轨道几何；点击直达第一处文首匹配。
class DiaryTocFindLeadingRow extends StatefulWidget {
  const DiaryTocFindLeadingRow({
    super.key,
    required this.height,
    required this.count,
    required this.isCurrent,
    required this.horizontalPadding,
    required this.onTap,
  });

  final double height;
  final int count;
  final bool isCurrent;
  final EdgeInsetsDirectional horizontalPadding;
  final VoidCallback onTap;

  @override
  State<DiaryTocFindLeadingRow> createState() => _DiaryTocFindLeadingRowState();
}

class _DiaryTocFindLeadingRowState extends State<DiaryTocFindLeadingRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final l10n = context.l10n;
    final title = l10n.diaryTocFindLeading;
    final textStyle = (theme.textTheme.bodyMedium ?? const TextStyle())
        .copyWith(
          fontSize: 13,
          fontWeight: widget.isCurrent ? FontWeight.w600 : FontWeight.w500,
          color: widget.isCurrent ? colors.primary : colors.onSurfaceVariant,
          height: 1.2,
        );
    final hoverFill = colors.onSurface.withValues(alpha: isDark ? 0.08 : 0.06);

    return SizedBox(
      height: widget.height,
      child: Semantics(
        button: true,
        selected: widget.isCurrent,
        label: l10n.diaryTocSectionMatches(title, widget.count),
        onTap: widget.onTap,
        excludeSemantics: true,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: _hovered ? hoverFill : Colors.transparent,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Padding(
                  padding: widget.horizontalPadding,
                  child: Row(
                    children: <Widget>[
                      FaIcon(
                        FontAwesomeIcons.magnifyingGlass,
                        size: 11,
                        color: widget.isCurrent
                            ? colors.primary
                            : colors.tertiary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          title,
                          style: textStyle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 6),
                      DiaryTocFindCountBadge(
                        count: widget.count,
                        isCurrent: widget.isCurrent,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
