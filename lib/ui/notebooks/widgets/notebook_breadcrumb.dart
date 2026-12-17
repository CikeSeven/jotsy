import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../app/theme/app_spacing.dart';
import '../../widgets/desktop_horizontal_scroll.dart';
import '../providers/notebook_providers.dart';
import '../viewmodels/notebook_view.dart';

/// 子本头部卡片名称上方的上级路径：“旅行 › 2025 ›”，每一级可点，点按经
/// [onOpen] 回到那一本（由日记页切换范围，往上走不需要验证）。
///
/// 层级只读 `notebookTreeProvider`（顶层本子没有上级，什么也不画）。两级以内
/// 整行按比例省略、不折行；超过两级（嵌套较深）时改为横向滚动，自动定位到
/// 末端露出离当前本子最近的直接上级，避免窄屏挤压或溢出。
class NotebookBreadcrumb extends ConsumerStatefulWidget {
  const NotebookBreadcrumb({
    super.key,
    required this.notebook,
    required this.onOpen,
  });

  final NotebookView notebook;
  final ValueChanged<String> onOpen;

  @override
  ConsumerState<NotebookBreadcrumb> createState() => _NotebookBreadcrumbState();
}

class _NotebookBreadcrumbState extends ConsumerState<NotebookBreadcrumb> {
  static const double _scrollableCrumbMaxWidth = 160;
  static const double _endSnapTolerance = 1.0;

  final ScrollController _scrollController = ScrollController();

  /// 上一次安排滚到末端时的祖先路径键；路径不变时重绘不打断用户手动左滑。
  String? _lastTrailKey;

  /// 是否应紧贴末端露出直接上级：路径刚切换时为 true；用户主动往左滑动离
  /// 开末端后变为 false，滑回末端再变回 true；窗口缩窄导致滚动范围变大时
  /// 据此决定是否继续跟到新末端。
  bool _pinnedToEnd = true;

  /// 避免程序自己 `jumpTo` 末端时被 `ScrollUpdateNotification` 误判为用户滚动。
  bool _syncingToEnd = false;
  bool _endJumpScheduled = false;

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _scheduleJumpToEnd() {
    if (_endJumpScheduled) return;
    _endJumpScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _endJumpScheduled = false;
      if (!mounted || !_pinnedToEnd || !_scrollController.hasClients) return;
      final position = _scrollController.position;
      final maxExtent = position.maxScrollExtent;
      if ((maxExtent - position.pixels).abs() <= 0.5) return;
      _syncingToEnd = true;
      try {
        _scrollController.jumpTo(maxExtent);
      } finally {
        _syncingToEnd = false;
      }
    });
  }

  void _scrollToEndIfNeeded(String trailKey) {
    if (_lastTrailKey == trailKey) return;
    _lastTrailKey = trailKey;
    _pinnedToEnd = true;
    _scheduleJumpToEnd();
  }

  bool _handleScroll(ScrollNotification notification) {
    if (notification.metrics.axis != Axis.horizontal) return false;
    if (_syncingToEnd) return true;
    if (notification is ScrollUpdateNotification ||
        notification is ScrollEndNotification) {
      final metrics = notification.metrics;
      _pinnedToEnd =
          metrics.maxScrollExtent <= 0 ||
          (metrics.maxScrollExtent - metrics.pixels) <= _endSnapTolerance;
    }
    return true;
  }

  bool _handleScrollMetrics(ScrollMetricsNotification notification) {
    if (notification.metrics.axis != Axis.horizontal) return false;
    // 窗口缩窄或内容重排导致可滚范围增大时，原本停在末端的继续贴到新末端；
    // 用户已经主动左滑的则保持当前位置不动。
    if (_pinnedToEnd &&
        (notification.metrics.maxScrollExtent - notification.metrics.pixels)
                .abs() >
            0.5) {
      _scheduleJumpToEnd();
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final ancestors =
        ref.watch(notebookTreeProvider)?.ancestorsOf(widget.notebook.id) ??
        const <NotebookView>[];
    if (ancestors.isEmpty) {
      _lastTrailKey = null;
      _pinnedToEnd = true;
      return const SizedBox.shrink();
    }
    final scheme = Theme.of(context).colorScheme;
    // 分隔符画在每一级之后（最后一个指向下面的名称），读作“这本在哪里”。
    Widget separator() => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: FaIcon(
        FontAwesomeIcons.angleRight,
        size: 10,
        color: scheme.onSurfaceVariant,
      ),
    );
    final scrollable = ancestors.length > 2;
    if (scrollable) {
      _scrollToEndIfNeeded(
        ancestors.map((NotebookView ancestor) => ancestor.id).join('/'),
      );
    } else {
      _lastTrailKey = null;
      _pinnedToEnd = true;
    }

    final Widget content;
    if (scrollable) {
      content = NotificationListener<ScrollMetricsNotification>(
        onNotification: _handleScrollMetrics,
        child: NotificationListener<ScrollNotification>(
          onNotification: _handleScroll,
          child: DesktopHorizontalScroll(
            child: SingleChildScrollView(
              controller: _scrollController,
              scrollDirection: Axis.horizontal,
              child: Row(
                children: <Widget>[
                  for (final ancestor in ancestors) ...<Widget>[
                    ConstrainedBox(
                      constraints: const BoxConstraints(
                        maxWidth: _scrollableCrumbMaxWidth,
                      ),
                      child: _Crumb(
                        key: ValueKey<String>('notebook_crumb_${ancestor.id}'),
                        notebook: ancestor,
                        onTap: () => widget.onOpen(ancestor.id),
                      ),
                    ),
                    separator(),
                  ],
                ],
              ),
            ),
          ),
        ),
      );
    } else {
      content = Row(
        children: <Widget>[
          for (final ancestor in ancestors) ...<Widget>[
            Flexible(
              child: _Crumb(
                key: ValueKey<String>('notebook_crumb_${ancestor.id}'),
                notebook: ancestor,
                onTap: () => widget.onOpen(ancestor.id),
              ),
            ),
            separator(),
          ],
        ],
      );
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xs),
      child: content,
    );
  }
}

/// 路径里的一级：primary 色的名称，墨水层贴着文字。读屏读作“回到「旅行」”。
class _Crumb extends StatelessWidget {
  const _Crumb({super.key, required this.notebook, required this.onTap});

  final NotebookView notebook;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final label = context.l10n.notebookNestGoUp(notebook.name);
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: Tooltip(
        message: label,
        excludeFromSemantics: true,
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: onTap,
          // 竖向留出点按高度；横向不加内边距，第一级与下方名称左缘对齐。
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 32),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              widthFactor: 1,
              child: Text(
                notebook.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelLarge?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: theme.colorScheme.primary,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
