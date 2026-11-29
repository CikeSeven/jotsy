import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// 对话消息列表的滚动控制器：贴着底部时跟随新内容，用户一往上翻就放手；
/// 视口变矮（键盘升起、输入框变高）时让底边那一行留在原处。
///
/// 支持两种方向：
/// - `reverse: true`（AI 对话页默认，配合 `AiChatScrollView`）：`minScrollExtent`
///   （`0.0`）即最新消息所在底部，打开数千条消息也是 O(1)、流式更新零二次排版、
///   加载更早消息零跳动、键盘升降自然锚定底边。
/// - `reverse: false`（正向滚动列表）：`maxScrollExtent` 为底部，保留兼容。
///
/// 规则：
/// - 是否跟随（[following]）只由用户的滚动决定：手指或滚轮一往更早的消息方向
///   滑动就不再跟随，不等松手；每次滚动结束时停在离底部 [resumeDistance] 以内
///   就重新跟随，否则不跟随（拖滚动条等也按这条）。
/// - 按住、拖动与惯性滚动期间一律不改位置，列表不会从手指下跑开，也不和
///   惯性模拟抢位置。
/// - 每次滚动停下时把位置与是否跟随记进最近的 `PageStorage`；[restoreSaved]
///   时（从首页“回到对话”）新建的列表按记下的位置与跟随状态恢复，否则从底部开始。
/// - 是否跟随可监听（[followingListenable]）：不跟随时对话页浮出“回到底部”
///   按钮，点了经 [scrollToBottom] 平滑滚回并重新跟随。
class AiChatScrollController extends ScrollController {
  AiChatScrollController({this.reverse = false, super.debugLabel});

  /// 是否配合反向视口（`AxisDirection.up`，底部在 `minScrollExtent`）。
  final bool reverse;

  /// 滚动结束时离底部不超过这个距离就重新跟随。
  static const double resumeDistance = 48;

  bool _following = true;

  /// 是否贴着底部跟随新内容。
  bool get following => _following;

  final ValueNotifier<bool> _followingNotifier = ValueNotifier<bool>(true);

  /// [following] 的可监听版本，给“回到底部”按钮用：用户往上翻（不再跟随）
  /// 时按钮出现，回到底部后消失。
  ///
  /// 跟随状态可能在排版阶段改变（内容尺寸变化让滚动活动结束），那时不能
  /// 通知——监听方的 setState 会落在排版中——所以改到这一帧结束之后再通知；
  /// 其余时候立即通知。
  ValueListenable<bool> get followingListenable => _followingNotifier;

  /// “回到底部”的动画正在进行：结束时一律重新跟随并停到底，哪怕动画期间
  /// 内容又变长、落点离新的底部超过了 [resumeDistance]。
  bool _returning = false;

  void _setFollowing(bool value) {
    _following = value;
    if (_followingNotifier.value == value) return;
    final phase = SchedulerBinding.instance.schedulerPhase;
    if (phase == SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (!_disposed) _followingNotifier.value = _following;
      });
    } else {
      _followingNotifier.value = value;
    }
  }

  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    _followingNotifier.dispose();
    super.dispose();
  }

  double _bottomOf(ScrollPosition position) =>
      reverse ? position.minScrollExtent : position.maxScrollExtent;

  /// 平滑滚回底部并重新跟随（“回到底部”按钮）。[duration] 为零（减少
  /// 动画）时直接跳过去。
  void scrollToBottom({required Duration duration, required Curve curve}) {
    if (!hasClients ||
        !position.hasContentDimensions ||
        duration <= Duration.zero) {
      jumpToBottom();
      return;
    }
    _returning = true;
    _setFollowing(true);
    unawaited(
      position.animateTo(_bottomOf(position), duration: duration, curve: curve),
    );
  }

  /// 列表建好时按 `PageStorage` 里记下的位置恢复（回到对话），而不是从底部
  /// 开始。只影响之后新建的滚动位置。
  bool restoreSaved = false;

  /// 跟随状态在存储桶里的标识（滚动位置本身用列表的 `PageStorageKey`）。
  static const String _followingId = 'ai-chat-following';

  /// 回到底部并重新跟随（发送问题、打开对话时）。还没排版时只记下跟随，
  /// 首次排版就停在底部。
  void jumpToBottom() {
    _returning = false;
    _setFollowing(true);
    if (!hasClients) return;
    final position = this.position;
    if (position.hasContentDimensions) {
      position.jumpTo(_bottomOf(position));
    }
  }

  @override
  ScrollPosition createScrollPosition(
    ScrollPhysics physics,
    ScrollContext context,
    ScrollPosition? oldPosition,
  ) {
    return _AiChatScrollPosition(
      owner: this,
      physics: physics,
      context: context,
      initialPixels: initialScrollOffset,
      keepScrollOffset: keepScrollOffset,
      oldPosition: oldPosition,
      debugLabel: debugLabel,
    );
  }
}

class _AiChatScrollPosition extends ScrollPositionWithSingleContext {
  _AiChatScrollPosition({
    required this.owner,
    required super.physics,
    required super.context,
    super.initialPixels,
    super.keepScrollOffset,
    super.oldPosition,
    super.debugLabel,
  });

  final AiChatScrollController owner;

  /// 上次排版以来视口变矮了多少（变高为负），正向列表在 [applyContentDimensions]
  /// 里消化；反向列表底边本来就是原点 `0`，不需要补偿。
  double _viewportShrink = 0;

  /// 用户按着、拖着，或正在惯性滚动。
  bool get _moving {
    final activity = this.activity;
    return activity is HoldScrollActivity || (activity?.isScrolling ?? false);
  }

  @override
  bool applyViewportDimension(double viewportDimension) {
    if (!owner.reverse && hasViewportDimension) {
      _viewportShrink += this.viewportDimension - viewportDimension;
    }
    return super.applyViewportDimension(viewportDimension);
  }

  @override
  bool applyContentDimensions(double minScrollExtent, double maxScrollExtent) {
    final before = hasPixels ? pixels : null;
    final shrink = _viewportShrink;
    _viewportShrink = 0;
    // 先让默认逻辑（RangeMaintainingScrollPhysics 夹回范围）处理完，再按
    // 上面的规则改位置：反过来的话，默认逻辑会把我们改出的“超出旧范围”
    // 当成越界量保留下来。
    final settled = super.applyContentDimensions(
      minScrollExtent,
      maxScrollExtent,
    );
    if (before == null || _moving) return settled;
    final end = math.max(minScrollExtent, maxScrollExtent);
    final double target;
    if (owner.reverse) {
      if (!owner._following) return settled;
      target = minScrollExtent;
    } else if (owner._following) {
      target = end;
    } else if (shrink != 0) {
      target = (before + shrink).clamp(minScrollExtent, end);
    } else {
      return settled;
    }
    // 懒加载列表的总高是估算的，越靠近末尾越准；差得很小就不再改，免得
    // 估算的细微抖动让视口一轮轮重排。
    if ((target - pixels).abs() < 0.5) return settled;
    correctPixels(target);
    // 位置变了：返回 false 让视口按新位置重新排一遍。
    return false;
  }

  /// 回到对话时恢复离开前的位置与跟随状态；没记过（一直停在底部）就照常
  /// 从底部开始。不恢复时什么都不读。
  @override
  void restoreScrollOffset() {
    if (!owner.restoreSaved) return;
    final storage = PageStorage.maybeOf(context.storageContext);
    final following = storage?.readState(
      context.storageContext,
      identifier: AiChatScrollController._followingId,
    );
    if (following is! bool) return;
    owner._setFollowing(following);
    if (!following) super.restoreScrollOffset();
  }

  @override
  void saveScrollOffset() {
    super.saveScrollOffset();
    PageStorage.maybeOf(context.storageContext)?.writeState(
      context.storageContext,
      owner._following,
      identifier: AiChatScrollController._followingId,
    );
  }

  @override
  void updateUserScrollDirection(ScrollDirection value) {
    // 正向列表：forward 指向更早的消息（pixels 减小）；
    // 反向列表：reverse 指向更早的消息（pixels 增大）。手指一动就放手。
    final olderDirection = owner.reverse
        ? ScrollDirection.reverse
        : ScrollDirection.forward;
    if (value == olderDirection) {
      owner._returning = false;
      owner._setFollowing(false);
    }
    super.updateUserScrollDirection(value);
  }

  /// 手指按上来：打断“回到底部”的动画，之后照常按停下的位置决定是否跟随
  /// （否则动画被按停时也会被当成“回到了底部”，列表从手指下跑开）。
  @override
  ScrollHoldController hold(VoidCallback holdCancelCallback) {
    owner._returning = false;
    return super.hold(holdCancelCallback);
  }

  @override
  void didEndScroll() {
    // 先定下是否跟随再交给默认实现：它会顺带存下位置与跟随状态。
    if (owner._returning) {
      // “回到底部”的动画走完了：重新跟随。动画期间内容可能又变长，落点
      // 不在新的底部——等这次回调结束后再跳过去（这里正处在滚动活动
      // 切换的中途，不能直接改位置）。
      owner._returning = false;
      owner._setFollowing(true);
      final awayFromBottom = owner.reverse
          ? pixels > minScrollExtent
          : pixels < maxScrollExtent;
      if (hasContentDimensions && hasPixels && awayFromBottom) {
        scheduleMicrotask(() {
          if (!owner._disposed && owner._following) owner.jumpToBottom();
        });
      }
    } else if (hasContentDimensions && hasPixels) {
      final distance = owner.reverse
          ? pixels - minScrollExtent
          : maxScrollExtent - pixels;
      owner._setFollowing(distance <= AiChatScrollController.resumeDistance);
    }
    super.didEndScroll();
  }
}
