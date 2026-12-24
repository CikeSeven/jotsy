import 'dart:async';

import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../../app/theme/expressive_motion.dart';
import '../../../../core/database/app_database.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../widgets/scroll_ensure_visible.dart';
import '../../viewmodels/diary_comment_timeline.dart';
import '../diary_editor/diary_sliver_page.dart';
import 'diary_comment_focus_controller.dart';
import 'diary_comment_item.dart';

/// 留言的动作（预览页经 `diary_comment_flows.dart` 接线）。
@immutable
class DiaryCommentActions {
  const DiaryCommentActions({
    required this.onWrite,
    required this.onEdit,
    required this.onCopy,
    required this.onDelete,
    this.onOpenLink,
    this.onJumpToQuote,
  });

  final VoidCallback onWrite;
  final ValueChanged<DiaryCommentRow> onEdit;
  final ValueChanged<DiaryCommentRow> onCopy;
  final ValueChanged<DiaryCommentRow> onDelete;

  /// 点按留言里的链接（设了链接的字与直接写出的网址）；null 时不可点。
  final ValueChanged<String>? onOpenLink;

  /// 点按引用评论的原文卡片，跳回正文对应位置；null 时卡片不可点。
  final ValueChanged<DiaryCommentRow>? onJumpToQuote;
}

/// 预览页留言区的数据与动作（`DiaryPreviewContent.comments`）；为 null 时
/// 不显示留言区（功能关闭、日记在回收站、截取分享长图时）。
@immutable
class DiaryPreviewComments {
  const DiaryPreviewComments({
    required this.diaryCreatedAt,
    required this.comments,
    this.actions,
    this.sectionKey,
    this.notebookLinks = true,
    this.focusController,
    this.isQuoteAnchored,
    this.quoteAnchorListenable,
  });

  /// 日记写下的时间：每条留言的“写下后 N 天”从它算起。
  final DateTime diaryCreatedAt;

  /// 按写下时间旧 → 新。
  final List<DiaryCommentRow> comments;

  /// 为 null 时只读（设置页的样式预览）：“写留言…”一行点按无反应，没有
  /// 长按菜单。
  final DiaryCommentActions? actions;

  /// 挂在留言区上：信息栏的留言数与“更多 → 写留言”据此滚到这里。
  final GlobalKey? sectionKey;

  /// 日记本功能是否开着：关着时留言里的日记本链接按普通文字绘制、不可点。
  final bool notebookLinks;

  /// 定向跳到单条留言并播放落点微光的控制器；设置页预览为 null。
  final DiaryCommentsFocusController? focusController;

  /// 判定某条引用评论此刻在正文中是否仍能定位；null 时默认视为已定位。
  final bool Function(String commentId)? isQuoteAnchored;

  /// 正文编辑引起锚点变化时触发引用卡片局部刷新。
  final Listenable? quoteAnchorListenable;
}

/// 预览页正文末尾的留言区：标题“留言 · N”、批注时间线与“写留言…”。
///
/// 时间线左边一条竖线，节点为这条留言的心情 emoji，没选心情时是小圆点；
/// 按写下时间旧 → 新，条数多时折叠中间的（[DiaryCommentFold]）。
///
/// 状态：只有“是否展开”与“已经出现过的留言”。首次构建时已有的留言直接
/// 显示；之后新出现的（刚写下、撤销删除）淡入，高度变化（增删、展开收起）
/// 经 [AnimatedSize] 补间，下方的上一篇 / 下一篇不会在一帧内跳动。
class DiaryCommentsSection extends StatefulWidget {
  const DiaryCommentsSection({super.key, required this.data, this.textColor});

  final DiaryPreviewComments data;

  /// 留言正文的颜色（预览页样式的正文色）；null 时取主题色。
  final Color? textColor;

  /// 滚到留言区：[end] 为 true 时让留言区末尾（最新一条与“写留言…”）
  /// 进入视口，否则让留言区开头对齐视口顶部。虚拟化预览页中若留言区尚未挂载，
  /// 先借 [scrollController] 跳至底部挂载页尾，再平滑对齐。
  static Future<void> reveal(
    BuildContext context,
    GlobalKey sectionKey, {
    bool end = false,
    ScrollController? scrollController,
  }) async {
    var target = sectionKey.currentContext;
    if (target == null &&
        scrollController != null &&
        scrollController.hasClients &&
        scrollController.positions.length == 1) {
      final bridge = diarySliverPageBridgeOf(scrollController);
      if (bridge != null && bridge.isAttached) {
        await bridge.revealFooter(isCancelled: () => !context.mounted);
        if (!context.mounted) return;
        target = sectionKey.currentContext;
      } else {
        final pos = scrollController.position;
        if (pos.hasContentDimensions) {
          pos.jumpTo(pos.maxScrollExtent);
          await WidgetsBinding.instance.endOfFrame;
          if (!context.mounted) return;
          target = sectionKey.currentContext;
        }
      }
    }
    if (target == null || !target.mounted) return;
    final duration = context.mounted
        ? ExpressiveMotion.duration(context)
        : Duration.zero;
    await ensureVisibleAlongAxis(
      target,
      alignment: end ? 1 : 0,
      duration: duration,
      curve: ExpressiveMotion.effects,
    );
  }

  @override
  State<DiaryCommentsSection> createState() => _DiaryCommentsSectionState();
}

class _DiaryCommentsSectionState extends State<DiaryCommentsSection>
    with SingleTickerProviderStateMixin {
  static final Duration _glowTotalDuration =
      ExpressiveMotion.tocGlowIn +
      ExpressiveMotion.tocGlowHold +
      ExpressiveMotion.tocGlowOut;
  static final double _glowInEnd =
      ExpressiveMotion.tocGlowIn.inMilliseconds /
      _glowTotalDuration.inMilliseconds;
  static final double _glowHoldEnd =
      (ExpressiveMotion.tocGlowIn.inMilliseconds +
          ExpressiveMotion.tocGlowHold.inMilliseconds) /
      _glowTotalDuration.inMilliseconds;

  bool _expanded = false;

  /// 已经显示过的留言 id；不在其中的是本次打开后新出现的，淡入。
  Set<String>? _seen;

  late final AnimationController _glowAnim =
      AnimationController(vsync: this, duration: _glowTotalDuration)
        ..addListener(_syncGlowOpacity)
        ..addStatusListener(_onGlowStatus);
  String? _glowingCommentId;
  Timer? _reducedGlowTimer;

  @override
  void initState() {
    super.initState();
    _attachFocus(widget.data.focusController);
  }

  @override
  void didUpdateWidget(DiaryCommentsSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(
      oldWidget.data.focusController,
      widget.data.focusController,
    )) {
      oldWidget.data.focusController?.detachSection();
      _clearGlow(oldWidget.data.focusController);
      _attachFocus(widget.data.focusController);
    }
  }

  @override
  void dispose() {
    widget.data.focusController?.detachSection();
    _reducedGlowTimer?.cancel();
    _glowAnim.dispose();
    super.dispose();
  }

  void _attachFocus(DiaryCommentsFocusController? controller) {
    controller?.attachSection(
      onRequestExpand: _expandForComment,
      onFlash: _flashComment,
      onClearGlow: () => _clearGlow(widget.data.focusController),
    );
  }

  bool _expandForComment(String commentId) {
    if (_expanded) return false;
    final fold = DiaryCommentFold<DiaryCommentRow>.of(
      widget.data.comments,
      expanded: false,
    );
    if (!fold.folded) return false;
    final visible =
        fold.head.any((c) => c.commentId == commentId) ||
        fold.tail.any((c) => c.commentId == commentId);
    if (visible) return false;
    setState(() => _expanded = true);
    return true;
  }

  void _flashComment(String commentId, {required bool reduced}) {
    final controller = widget.data.focusController;
    if (controller == null) return;
    _reducedGlowTimer?.cancel();
    _reducedGlowTimer = null;
    _glowAnim.stop();
    _glowingCommentId = commentId;
    if (reduced) {
      controller.setGlowState(commentId: commentId, opacity: 1.0);
      _reducedGlowTimer = Timer(ExpressiveMotion.tocGlowHold, () {
        _reducedGlowTimer = null;
        _clearGlow(widget.data.focusController);
      });
      return;
    }
    controller.setGlowState(commentId: commentId, opacity: 0.0);
    _glowAnim.forward(from: 0);
  }

  void _clearGlow(DiaryCommentsFocusController? controller) {
    _reducedGlowTimer?.cancel();
    _reducedGlowTimer = null;
    _glowAnim.stop();
    _glowingCommentId = null;
    controller?.setGlowState(commentId: null, opacity: 0.0);
  }

  void _syncGlowOpacity() {
    final id = _glowingCommentId;
    final controller = widget.data.focusController;
    if (id == null || controller == null) return;
    final t = _glowAnim.value;
    final double opacity;
    if (t <= _glowInEnd) {
      final p = (t / _glowInEnd).clamp(0.0, 1.0);
      opacity = ExpressiveMotion.effects.transform(p);
    } else if (t <= _glowHoldEnd) {
      opacity = 1.0;
    } else {
      final p = ((t - _glowHoldEnd) / (1.0 - _glowHoldEnd)).clamp(0.0, 1.0);
      opacity = 1.0 - Curves.fastOutSlowIn.transform(p);
    }
    controller.setGlowState(commentId: id, opacity: opacity);
  }

  void _onGlowStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed) {
      _clearGlow(widget.data.focusController);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final data = widget.data;
    final comments = data.comments;
    final focus = data.focusController;
    if (focus != null) {
      focus.retainKeys(<String>{for (final c in comments) c.commentId});
    }
    final seen = _seen ??= <String>{
      for (final comment in comments) comment.commentId,
    };
    final fold = DiaryCommentFold<DiaryCommentRow>.of(
      comments,
      expanded: _expanded,
    );
    Widget item(DiaryCommentRow comment) {
      // 在 build 里登记：条目的入场只在它的 State 创建时读取一次。
      final appearing = seen.add(comment.commentId);
      Widget child = DiaryCommentItem(
        key: ValueKey<String>(comment.commentId),
        comment: comment,
        diaryCreatedAt: data.diaryCreatedAt,
        actions: data.actions,
        notebookLinks: data.notebookLinks,
        textColor: widget.textColor,
        appearing: appearing,
        isQuoteAnchored: data.isQuoteAnchored,
        quoteAnchorListenable: data.quoteAnchorListenable,
      );
      if (focus != null) {
        child = KeyedSubtree(
          key: focus.keyFor(comment.commentId),
          child: DiaryCommentGlowBackdrop(
            commentId: comment.commentId,
            focusController: focus,
            child: child,
          ),
        );
      }
      return child;
    }

    final muted = theme.colorScheme.onSurfaceVariant;
    return Column(
      key: data.sectionKey,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (comments.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              l10n.diaryCommentsHeading(comments.length),
              style: theme.textTheme.titleSmall?.copyWith(
                color: muted,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        AnimatedSize(
          duration: ExpressiveMotion.durationNonZero(
            context,
            ExpressiveMotion.medium,
          ),
          curve: ExpressiveMotion.effects,
          alignment: Alignment.topCenter,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              ...fold.head.map(item),
              if (fold.folded)
                _CommentsLinkRow(
                  icon: FontAwesomeIcons.ellipsis,
                  label: l10n.diaryCommentsExpand(fold.hiddenCount),
                  onTap: () => setState(() => _expanded = true),
                ),
              ...fold.tail.map(item),
              if (_expanded &&
                  DiaryCommentFold<DiaryCommentRow>.of(
                    comments,
                    expanded: false,
                  ).folded)
                _CommentsLinkRow(
                  icon: FontAwesomeIcons.angleUp,
                  label: l10n.diaryCommentsCollapse,
                  onTap: () => setState(() => _expanded = false),
                ),
            ],
          ),
        ),
        _CommentsLinkRow(
          icon: FontAwesomeIcons.plus,
          label: l10n.diaryCommentsWrite,
          onTap: data.actions?.onWrite,
          emphasized: true,
        ),
      ],
    );
  }
}

/// 时间线下方的一行文字按钮（展开 / 收起 / 写留言），左侧图标与节点对齐。
class _CommentsLinkRow extends StatelessWidget {
  const _CommentsLinkRow({
    required this.icon,
    required this.label,
    required this.onTap,
    this.emphasized = false,
  });

  final FaIconData icon;
  final String label;
  final VoidCallback? onTap;

  /// “写留言…”用主色，展开 / 收起用次要色。
  final bool emphasized;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = emphasized
        ? theme.colorScheme.primary
        : theme.colorScheme.onSurfaceVariant;
    return Semantics(
      button: true,
      enabled: onTap != null,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Row(
            children: <Widget>[
              SizedBox(
                width: DiaryCommentItem.railWidth,
                child: Center(child: FaIcon(icon, size: 13, color: color)),
              ),
              const SizedBox(width: DiaryCommentItem.railGap),
              Flexible(
                child: Text(
                  label,
                  style: theme.textTheme.bodyMedium?.copyWith(color: color),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
