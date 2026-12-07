/// 正文引用评论标记的控制器：维护锚点索引、已绘制命中热区、桌面悬停态与
/// 跳转落点微光状态。
///
/// 职责边界：
/// - 输入：当前日记的 [DiaryEditorController]（监听正文事务以实时重定位）、
///   [DiaryCommentRow] 列表与落点微光透明度通知；
/// - 输出：每个文字块对应的 [DiaryQuoteNodeSpan] 列表、命中测试结果
///   （[hitTestGlobal]）以及面向渲染层的定向失效回调；
/// - 副作用：只通知已挂载的渲染层重绘，不触发 `AppFlowyEditor` 重建，也不改写
///   文档或数据库。
library;

import 'dart:async';

import 'package:appflowy_editor/appflowy_editor.dart' as af;
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';

import '../../../core/database/app_database.dart';
import 'diary_comment_quote_anchor.dart';
import 'diary_editor_controller.dart';

/// 单个文字块在某次绘制中产出的引用命中热区（段落局部坐标）。
@immutable
class DiaryQuoteHitRegion {
  const DiaryQuoteHitRegion({
    required this.commentIds,
    required this.textRects,
    this.badgeRect,
  });

  /// 命中此热区对应的留言业务 id（按时间顺序去重）。
  final List<String> commentIds;

  /// 该热区覆盖的文字紧致矩形（段落局部坐标）。
  final List<Rect> textRects;

  /// 句尾批注角标矩形（段落局部坐标）；非末段时为 null。
  final Rect? badgeRect;
}

/// 命中测试结果：命中的留言 id 列表及是否点中了句尾角标。
@immutable
class DiaryQuoteHitResult {
  const DiaryQuoteHitResult({required this.commentIds, required this.hitBadge});

  final List<String> commentIds;
  final bool hitBadge;
}

class _NodeHitEntry {
  const _NodeHitEntry({required this.paragraph, required this.regions});

  final RenderParagraph paragraph;
  final List<DiaryQuoteHitRegion> regions;
}

/// 驱动单篇日记正文引用标注（下划线、微晕、角标与双向跳转微光）的状态中心。
class DiaryQuoteAnnotationController extends ChangeNotifier {
  DiaryEditorController? _editorController;
  int _lastEditorRevision = -1;
  List<DiaryCommentRow> _comments = const <DiaryCommentRow>[];
  DiaryQuoteAnchorIndex _index = DiaryQuoteAnchorIndex.empty;

  /// 活跃节点的命中热区缓存：由渲染对象在绘制时写入，滚动时通过
  /// `RenderParagraph.globalToLocal` 实时换算，无需随滚动重录。
  final Map<af.Node, _NodeHitEntry> _hitEntries = <af.Node, _NodeHitEntry>{};

  /// 桌面端当前鼠标悬停在正文引用上对应的留言 id 集合。
  Set<String> _hoveredCommentIds = const <String>{};

  /// 正在播放落点微光的正文引用（由 [DiaryQuoteGlowHost] 驱动）。
  String? _glowingCommentId;
  final Set<int> _claimedTapPointers = <int>{};
  final ValueNotifier<double> _glowOpacity = ValueNotifier<double>(0);
  final ValueNotifier<int> _anchorVersion = ValueNotifier<int>(0);

  void Function(String commentId, {required bool reduced})? _onFlashQuote;
  VoidCallback? _onClearGlow;
  bool _disposed = false;
  bool _deferredNotifyScheduled = false;
  Timer? _recomputeDebounce;
  bool _recomputePending = false;

  /// 编辑态连续打字时合并整篇引用重新锚定的防抖窗口（不是动画时长）。
  static const Duration _editRecomputeDebounce = Duration(milliseconds: 220);

  /// 正文引用微光的不透明度（0..1），渲染对象可直接订阅以零重建重绘。
  ValueListenable<double> get glowOpacity => _glowOpacity;

  /// 仅当锚点索引发生变化时递增，供留言引用卡片按需刷新“已定位 / 原文已变动”态。
  ValueListenable<int> get anchorListenable => _anchorVersion;

  /// 当前正在发光的正文引用留言 id；未发光时为 null。
  String? get glowingCommentId => _glowingCommentId;

  /// 当前桌面悬停中的引用留言 id 集合。
  Set<String> get hoveredCommentIds => _hoveredCommentIds;

  /// 当前完整的引用锚定索引。
  DiaryQuoteAnchorIndex get index => _index;

  /// 当前文档下是否有至少一条可锚定的引用评论。
  bool get hasResolvedQuotes => !_index.isEmpty;

  /// 绑定或切换正文控制器：正文编辑事务会自动触发重新锚定。
  void attachEditor(DiaryEditorController? controller) {
    if (identical(_editorController, controller)) return;
    _cancelPendingRecompute();
    _editorController?.removeListener(_onEditorChanged);
    _editorController = controller;
    _lastEditorRevision = controller?.revision ?? -1;
    _hitEntries.clear();
    controller?.addListener(_onEditorChanged);
    _recomputeIndex();
  }

  /// 更新当前日记的全部留言列表。
  void updateComments(List<DiaryCommentRow> comments) {
    if (_sameQuotedComments(_comments, comments)) return;
    _cancelPendingRecompute();
    _comments = List<DiaryCommentRow>.unmodifiable(comments);
    _recomputeIndex();
  }

  /// 查询某个节点上需要绘制的全部引用片段。
  List<DiaryQuoteNodeSpan> spansForNode(af.Node node) =>
      _index.spansForNode(node);

  /// 查询某条留言当前是否能锚定回正文及其定位结果；若有待防抖重算则立刻落定。
  ResolvedDiaryQuote? resolveComment(String commentId) {
    if (_recomputePending) {
      _cancelPendingRecompute();
      _recomputeIndex();
    }
    return _index[commentId];
  }

  /// 渲染对象在绘制某节点引用标注后登记其命中热区。
  void recordHitRegions(
    af.Node node,
    RenderParagraph paragraph,
    List<DiaryQuoteHitRegion> regions,
  ) {
    if (regions.isEmpty) {
      _hitEntries.remove(node);
    } else {
      _hitEntries[node] = _NodeHitEntry(paragraph: paragraph, regions: regions);
    }
  }

  /// 渲染对象卸载时清理对应节点的热区缓存。
  void clearHitRegions(af.Node node) {
    _hitEntries.remove(node);
  }

  /// 记录已被编辑态引用角标消费的指针 id，通知 `DiaryEditorKeyboardReopen`
  /// 不为同一次点按重弹软键盘。
  void claimTapPointer(int pointer) {
    if (_claimedTapPointers.length > 16) {
      _claimedTapPointers.clear();
    }
    _claimedTapPointers.add(pointer);
  }

  /// 查询并消费已被引用角标接管的指针标记。
  bool consumeClaimedTapPointer(int pointer) =>
      _claimedTapPointers.remove(pointer);

  /// 测试用：返回指定留言对应的句尾角标全局矩形，便于精确模拟角标轻点与长按。
  @visibleForTesting
  Rect? debugBadgeGlobalRectFor(String commentId) {
    for (final entry in _hitEntries.values) {
      final paragraph = entry.paragraph;
      if (!paragraph.attached || !paragraph.hasSize) continue;
      for (final region in entry.regions) {
        final badge = region.badgeRect;
        if (badge == null || !region.commentIds.contains(commentId)) continue;
        final topLeft = paragraph.localToGlobal(badge.topLeft);
        final bottomRight = paragraph.localToGlobal(badge.bottomRight);
        return Rect.fromPoints(topLeft, bottomRight);
      }
    }
    return null;
  }

  /// 更新桌面鼠标悬停中的引用集合；仅变化时通知重绘。
  void setHoveredCommentIds(Set<String> ids) {
    if (setEquals(_hoveredCommentIds, ids)) return;
    _hoveredCommentIds = Set<String>.unmodifiable(ids);
    notifyListeners();
  }

  /// 按全局坐标命中测试：先查句尾角标（带适度外扩触控区），再查引用文字
  /// 紧致矩形。返回命中的所有留言 id（保持时间顺序）及是否点中角标。
  ///
  /// [badgeOnly] 为 true 时仅响应角标命中（编辑态下避免打断普通点按定位）。
  DiaryQuoteHitResult? hitTestGlobal(Offset global, {bool badgeOnly = false}) {
    if (_hitEntries.isEmpty || _index.isEmpty) return null;

    // 触控容差：角标稍放大以便手指轻松点中，文字区上下微扩。
    const badgeInflate = 6.0;
    const textInflateV = 3.0;
    const textInflateH = 1.5;

    final badgeHits = <String>[];
    final textHits = <String>[];

    for (final entry in _hitEntries.entries) {
      final node = entry.key;
      if (node.parent == null) continue;
      final paragraph = entry.value.paragraph;
      if (!paragraph.attached || !paragraph.hasSize) continue;
      final local = paragraph.globalToLocal(global);
      // 快速包络剔除。短段落会收缩到文字宽度，句尾图钉可能画在收缩宽度之外，
      // 横向按布局约束宽度放行。
      final constraints = paragraph.constraints;
      final lineWidth = constraints.hasBoundedWidth
          ? constraints.maxWidth
          : paragraph.size.width;
      if (local.dx < -16 ||
          local.dy < -16 ||
          local.dx > lineWidth + 24 ||
          local.dy > paragraph.size.height + 16) {
        continue;
      }
      for (final region in entry.value.regions) {
        final badge = region.badgeRect;
        if (badge != null && badge.inflate(badgeInflate).contains(local)) {
          for (final id in region.commentIds) {
            if (!badgeHits.contains(id)) badgeHits.add(id);
          }
        }
        if (!badgeOnly) {
          for (final rect in region.textRects) {
            final expanded = Rect.fromLTRB(
              rect.left - textInflateH,
              rect.top - textInflateV,
              rect.right + textInflateH,
              rect.bottom + textInflateV,
            );
            if (expanded.contains(local)) {
              for (final id in region.commentIds) {
                if (!textHits.contains(id)) textHits.add(id);
              }
              break;
            }
          }
        }
      }
    }

    if (badgeHits.isNotEmpty) {
      return DiaryQuoteHitResult(
        commentIds: List<String>.unmodifiable(badgeHits),
        hitBadge: true,
      );
    }
    if (textHits.isNotEmpty) {
      return DiaryQuoteHitResult(
        commentIds: List<String>.unmodifiable(textHits),
        hitBadge: false,
      );
    }
    return null;
  }

  /// 在正文中为 [commentId] 对应的引用文字播放一次落点微光。
  void flashQuote(String commentId, {required bool reduced}) {
    _onFlashQuote?.call(commentId, reduced: reduced);
  }

  /// 立刻停止正文引用微光。
  void clearGlow() => _onClearGlow?.call();

  /// 由 [DiaryQuoteGlowHost] 挂载动画驱动回调。
  void attachGlowHost({
    required void Function(String commentId, {required bool reduced}) onFlash,
    required VoidCallback onClear,
  }) {
    _onFlashQuote = onFlash;
    _onClearGlow = onClear;
  }

  void detachGlowHost() {
    _onFlashQuote = null;
    _onClearGlow = null;
  }

  /// 由 [DiaryQuoteGlowHost] 更新当前发光目标与不透明度。
  void setGlowState({required String? commentId, required double opacity}) {
    final targetChanged = _glowingCommentId != commentId;
    _glowingCommentId = commentId;
    if (_glowOpacity.value != opacity) {
      _glowOpacity.value = opacity;
    }
    if (targetChanged) {
      notifyListeners();
    }
  }

  void _cancelPendingRecompute() {
    _recomputeDebounce?.cancel();
    _recomputeDebounce = null;
    _recomputePending = false;
  }

  void _onEditorChanged() {
    final editor = _editorController;
    if (editor == null || editor.isDisposed) return;
    // 只在文档内容版本变化时重算锚点，选区/焦点移动零开销。
    if (editor.revision == _lastEditorRevision) return;
    _lastEditorRevision = editor.revision;
    if (_comments.isEmpty) {
      _cancelPendingRecompute();
      return;
    }
    // 编辑态连续打字时防抖合并，避免几万字长日记每次按键都扫描全篇拼平文本；
    // 只读预览（如勾选待办）或首轮无已解析引用时照常同步刷新。
    if (!editor.readOnly) {
      _recomputePending = true;
      _recomputeDebounce?.cancel();
      _recomputeDebounce = Timer(_editRecomputeDebounce, () {
        _recomputeDebounce = null;
        if (_disposed || !_recomputePending) return;
        _recomputePending = false;
        _recomputeIndex();
      });
      return;
    }
    _recomputeIndex();
  }

  void _recomputeIndex() {
    final editor = _editorController;
    final next = (editor == null || editor.isDisposed || _comments.isEmpty)
        ? DiaryQuoteAnchorIndex.empty
        : DiaryQuoteAnchorIndex.resolve(
            editor.document,
            _comments,
            previous: _index,
          );
    _index = next;
    // 清理已不存在引用的节点热区缓存。
    _hitEntries.removeWhere(
      (af.Node node, _) => !next.byNode.containsKey(node),
    );
    _notifySafe(anchorChanged: true);
  }

  /// 在 build / layout 阶段更新留言列表时推迟到微任务再通知监听者，避免触发
  /// 帧内重入；常规事件直接同步通知。
  void _notifySafe({bool anchorChanged = false}) {
    if (_disposed) return;
    final phase = SchedulerBinding.instance.schedulerPhase;
    if (phase == SchedulerPhase.persistentCallbacks ||
        phase == SchedulerPhase.midFrameMicrotasks) {
      if (_deferredNotifyScheduled) return;
      _deferredNotifyScheduled = true;
      scheduleMicrotask(() {
        _deferredNotifyScheduled = false;
        if (!_disposed) {
          if (anchorChanged) _anchorVersion.value++;
          notifyListeners();
        }
      });
      return;
    }
    if (anchorChanged) _anchorVersion.value++;
    notifyListeners();
  }

  static bool _sameQuotedComments(
    List<DiaryCommentRow> a,
    List<DiaryCommentRow> b,
  ) {
    if (identical(a, b)) return true;
    final qa = <(String, String?)>[
      for (final c in a)
        if (c.quote != null) (c.commentId, c.quote),
    ];
    final qb = <(String, String?)>[
      for (final c in b)
        if (c.quote != null) (c.commentId, c.quote),
    ];
    if (qa.length != qb.length) return false;
    for (var i = 0; i < qa.length; i++) {
      if (qa[i] != qb[i]) return false;
    }
    return true;
  }

  @override
  void dispose() {
    _disposed = true;
    _cancelPendingRecompute();
    _editorController?.removeListener(_onEditorChanged);
    _editorController = null;
    _hitEntries.clear();
    _claimedTapPointers.clear();
    _glowOpacity.dispose();
    _anchorVersion.dispose();
    super.dispose();
  }
}
