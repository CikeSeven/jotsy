import 'package:flutter/widgets.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

/// 列表卡片某一个方向上的滑动动作（行首动作 `DiarySwipeActionItem.startAction`
/// 或行尾动作 `DiarySwipeActionItem.endAction`）：滑开时背景上的图标与配色，
/// 以及松手生效后的回调与收起方式。
///
/// 只是不可变的描述，不持有状态：宿主每次构建都可以新建一份。组件在卡片
/// 滑出途中会记住生效时的那一份，宿主中途撤掉这个动作也能把滑出与收起
/// 走完、照常回调。
@immutable
class SwipeActionSpec {
  const SwipeActionSpec({
    required this.icon,
    required this.actionColor,
    required this.actionIconColor,
    required this.onSwiped,
    this.collapseOnSwipe = true,
  });

  /// 背景上的图标：未到阈值时随滑开距离淡入放大，越过阈值弹一下。
  final FaIconData icon;

  /// 越过阈值后的背景色（未到阈值时为弱化的 `surfaceContainerHighest`）。
  final Color actionColor;

  /// 越过阈值后的图标颜色（未到阈值时为 `onSurfaceVariant`）。
  final Color actionIconColor;

  /// 生效后的回调：[collapseOnSwipe] 为 true 时在卡片滑出并收起后调用（宿主
  /// 须在这一帧把条目移出列表或换 key 复位）；为 false 时松手即调用、卡片
  /// 弹回原位。
  final VoidCallback onSwiped;

  /// 生效后条目是否滑出并收起（默认是）。为 false 时适用于不移走条目的动作
  /// （如改期、移到清单、更改优先级），松手即回调、卡片弹回原位保持可拖。
  final bool collapseOnSwipe;
}
