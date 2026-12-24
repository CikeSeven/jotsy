import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../../app/theme/expressive_motion.dart';
import '../../../widgets/scroll_ensure_visible.dart';

/// 留言区定向跳转与落点微光控制器：由预览页 / 阅读式编辑页持有并传给
/// [DiaryCommentsSection]。
///
/// 当用户在正文点击某条引用标记时，先按需展开折叠区、再平滑滚到对应留言条目，
/// 最后对该条目播放一次克制的 `primaryContainer` 呼吸微光。
class DiaryCommentsFocusController extends ChangeNotifier {
  final Map<String, GlobalKey> _itemKeys = <String, GlobalKey>{};
  String? _glowingCommentId;
  final ValueNotifier<double> _glowOpacity = ValueNotifier<double>(0);

  bool Function(String commentId)? _onRequestExpand;
  void Function(String commentId, {required bool reduced})? _onFlash;
  VoidCallback? _onClearGlow;

  /// 当前正在播放落点微光的留言 id；未发光时为 null。
  String? get glowingCommentId => _glowingCommentId;

  /// 落点微光不透明度（0..1），由对应条目的 `CustomPaint` 直接订阅重绘。
  ValueListenable<double> get glowOpacity => _glowOpacity;

  /// 为每条留言返回稳定的 [GlobalKey]（供 `ensureVisibleAlongAxis` 定位）。
  GlobalKey keyFor(String commentId) =>
      _itemKeys.putIfAbsent(commentId, () => GlobalKey());

  /// 清理已不存在留言的 key，避免长会话滞留。
  void retainKeys(Set<String> aliveIds) {
    _itemKeys.removeWhere((String id, _) => !aliveIds.contains(id));
  }

  /// 留言区此刻是否已挂载并完成回调绑定。
  bool get isSectionAttached => _onRequestExpand != null;

  /// 指定留言此刻是否已挂载在树中。
  bool isMounted(String commentId) =>
      _itemKeys[commentId]?.currentContext != null;

  /// 由 [DiaryCommentsSection] 绑定展开与微光驱动。
  void attachSection({
    required bool Function(String commentId) onRequestExpand,
    required void Function(String commentId, {required bool reduced}) onFlash,
    required VoidCallback onClearGlow,
  }) {
    _onRequestExpand = onRequestExpand;
    _onFlash = onFlash;
    _onClearGlow = onClearGlow;
    // 虚拟列表重新挂载页尾时，清除上次卸载前可能残留的微光状态。
    _resetGlowSilently();
  }

  void detachSection() {
    _onRequestExpand = null;
    _onFlash = null;
    _onClearGlow = null;
    // 留言区被虚拟列表卸载时清零微光目标与透明度，避免再次滚回页尾时原条目常亮；
    // 卸载期不触发 ChangeNotifier.notifyListeners，避免在树锁定阶段触发重建。
    _resetGlowSilently();
  }

  void _resetGlowSilently() {
    _glowingCommentId = null;
    if (_glowOpacity.value != 0.0) {
      _glowOpacity.value = 0.0;
    }
  }

  /// 更新当前微光目标与不透明度（仅目标切换时通知监听者）。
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

  /// 展开折叠区（若需要）、平滑滚动到 [commentId] 并触发落点微光。
  /// 若留言区尚未挂载，返回 false（调用方可先滚动展开页尾后重试）。
  Future<bool> focusComment(BuildContext context, String commentId) async {
    final reduced = ExpressiveMotion.reduceMotion(context);
    final expandedNow = _onRequestExpand?.call(commentId) ?? false;
    if (expandedNow) {
      await _nextFrame();
    }
    final target = _itemKeys[commentId]?.currentContext;
    if (target == null || !target.mounted) return false;

    final duration = context.mounted
        ? ExpressiveMotion.duration(context)
        : Duration.zero;
    await ensureVisibleAlongAxis(
      target,
      alignment: 0.28,
      duration: duration,
      curve: ExpressiveMotion.spatial,
    );
    _onFlash?.call(commentId, reduced: reduced);
    return true;
  }

  void clearGlow() => _onClearGlow?.call();

  Future<void> _nextFrame() {
    final completer = Completer<void>();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!completer.isCompleted) completer.complete();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
    return completer.future;
  }

  @override
  void dispose() {
    _itemKeys.clear();
    _glowOpacity.dispose();
    super.dispose();
  }
}

/// 留言条目背后的定位微光容器：平时 `painter` 为 null、零额外绘制；命中定位
/// 时仅重绘该条目的柔和圆角 `primaryContainer` 背光。
class DiaryCommentGlowBackdrop extends StatelessWidget {
  const DiaryCommentGlowBackdrop({
    super.key,
    required this.commentId,
    required this.focusController,
    required this.child,
  });

  final String commentId;
  final DiaryCommentsFocusController? focusController;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final controller = focusController;
    if (controller == null) return child;
    return ListenableBuilder(
      listenable: controller,
      child: child,
      builder: (BuildContext context, Widget? child) {
        final active = controller.glowingCommentId == commentId;
        if (!active) return child!;
        final theme = Theme.of(context);
        final dark = theme.brightness == Brightness.dark;
        final color = theme.colorScheme.primaryContainer.withValues(
          alpha: dark ? 0.56 : 0.68,
        );
        return CustomPaint(
          painter: _CommentGlowPainter(
            opacity: controller.glowOpacity,
            color: color,
          ),
          child: child,
        );
      },
    );
  }
}

class _CommentGlowPainter extends CustomPainter {
  _CommentGlowPainter({required this.opacity, required this.color})
    : super(repaint: opacity);

  final ValueListenable<double> opacity;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final alpha = opacity.value.clamp(0.0, 1.0);
    if (alpha <= 0.001 || size.isEmpty) return;
    final rect = Rect.fromLTRB(-8, -4, size.width + 8, size.height - 8);
    if (rect.height <= 0) return;
    final paint = Paint()
      ..color = color.withValues(alpha: color.a * alpha)
      ..style = PaintingStyle.fill;
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(16)),
      paint,
    );
  }

  @override
  bool shouldRepaint(_CommentGlowPainter oldDelegate) =>
      oldDelegate.opacity != opacity || oldDelegate.color != color;
}
