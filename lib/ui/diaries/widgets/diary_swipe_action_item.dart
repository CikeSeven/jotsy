import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../app/theme/expressive_motion.dart';
import '../../widgets/directional_drag_recognizer.dart';
import 'diary_swipe_action_background.dart';
import 'swipe_action_spec.dart';

export 'swipe_action_spec.dart';

/// 列表卡片的滑动动作：卡片跟手平移，下面露出与卡片同圆角的动作背景
/// （[DiarySwipeActionBackground]）。两个方向均可选：
/// - 行尾动作（可选，经 [endAction] 或直接传 [icon] / [actionColor] /
///   [actionIconColor] / [onSwiped]；如日记归档 / 取消归档、草稿删除、待办
///   左滑操作）：卡片从行尾往行首滑开（LTR 为左滑），背景与图标在行尾一侧；
/// - 行首动作（可选的 [startAction]，如待办右滑操作）：卡片从行首往行尾滑开
///   （LTR 为右滑），背景与图标在行首一侧。某侧未配置时往该方向拖不响应，
///   也不构建该侧背景。
///
/// 两侧完全镜像：同一个阈值、只认松手位置、同样的纵向漂移判定、武装反馈、
/// 滑出收起或不收起弹回（[SwipeActionSpec.collapseOnSwipe]）。两侧都有动作
/// 时，同一次拖动可以越过原位换到另一侧，背景随之换成那一侧的动作，松手只按
/// 最终位置判定。方向跟随 [Directionality]：RTL 时整体镜像（行首在右侧，
/// 行首动作变成左滑）。
///
/// 输入：[enabled] 为 false（选择模式）或两侧都无动作时不响应拖动，进入 /
/// 退出选择模式不会重建卡片子树；[SwipeActionSpec.collapseOnSwipe] 为 true
/// 的动作在卡片滑出并收起后回调（宿主须在这一帧把条目移出列表或换 key 复位），
/// 为 false 时松手即回调、卡片弹回原位。
/// 副作用：拖动进入可触发状态的瞬间发出一次轻触觉（换侧后在新一侧再震一次）。
///
/// 为什么不用 `Dismissible`：
/// - 只要松手时横向速度够快，它不管拖了多远都会触发；滚动列表时起手略偏
///   横向、被卡片接住的一甩就会误归档。这里只认位置：松手时必须已越过阈值
///   ——背景已切到动作色并震过一次，看得见、感觉得到才生效；
/// - 被卡片接住的其实常是一次滚动：手指总位移以纵向为主（超过
///   [maxDriftRatio]）时不进入可触发状态，越过阈值后再明显纵向偏移会退回；
/// - 它的背景按卡片外接矩形裁切，卡片圆角处露出页面底色（见背景组件注释）。
///
/// 起手竞争照旧：横向超过触摸溢出距离即由卡片接住，不另加大或要求更陡的
/// 角度——日记页与待办页在首页的左右翻页 PageView 里，卡片晚接手，横向手势
/// 就会被 PageView 接走变成切换 Tab，并不能让给列表的纵向滚动。
/// [releaseStartDrags] / [releaseEndDrags] 为 true 且对应一侧没有动作时，
/// 朝该方向的拖动卡片不接，留给外层（例如首页日记列表右滑拉出日记本卡组、
/// 待办列表某侧设为无操作时留给首页 PageView 切页）。
///
/// 状态：idle（可拖动；松手后回弹也在这一态，可以再次按住接着拖）→
/// leaving（越过阈值松手，卡片朝生效一侧滑出，不再响应手势）→ collapsing
/// （卡片移出树，生效一侧的背景随条目高度压扁）→ 回调生效一侧的动作。
/// 减少动画时滑出与收起瞬间完成。
class DiarySwipeActionItem extends StatefulWidget {
  const DiarySwipeActionItem({
    super.key,
    required this.diaryId,
    required this.enabled,
    this.icon,
    this.actionColor,
    this.actionIconColor,
    required this.borderRadius,
    this.onSwiped,
    this.endAction,
    this.startAction,
    this.releaseStartDrags = false,
    this.releaseEndDrags = false,
    this.collapseOnSwipe = true,
    required this.child,
  }) : assert(
         endAction == null ||
             (icon == null &&
                 actionColor == null &&
                 actionIconColor == null &&
                 onSwiped == null),
         'Pass either endAction or icon/actionColor/actionIconColor/onSwiped, not both.',
       ),
       assert(
         (icon == null &&
                 actionColor == null &&
                 actionIconColor == null &&
                 onSwiped == null) ||
             (icon != null &&
                 actionColor != null &&
                 actionIconColor != null &&
                 onSwiped != null),
         'icon, actionColor, actionIconColor, and onSwiped must be provided together.',
       );

  /// 触发阈值（卡片滑开占条目宽度的比例）。背景的“淡入区间”与武装态都以它
  /// 为准，松手时必须越过它才生效。
  static const double threshold = 0.4;

  /// 手指总位移里“纵向 / 动作方向的横向”的上限（约 35°）：超过即视为在
  /// 滚动，不进入可触发状态。
  static const double maxDriftRatio = 0.7;

  /// 越过阈值时图标的放大倍数。
  static const double armedIconScale = 1.2;

  /// 滑开后露出的行尾动作背景表面，供回归测试定位。
  static const Key backgroundKey = ValueKey<String>('diary_swipe_background');

  /// 行首动作（[startAction]）的背景表面，供回归测试定位。
  static const Key startBackgroundKey = ValueKey<String>(
    'diary_swipe_start_background',
  );

  final String diaryId;
  final bool enabled;

  /// 行尾动作（LTR 左滑）的快捷参数，等价于传 [endAction]。
  final FaIconData? icon;
  final Color? actionColor;
  final Color? actionIconColor;
  final double borderRadius;
  final VoidCallback? onSwiped;

  /// 行尾动作（LTR 左滑），为 null 且未传 [icon] 等参数时往这个方向拖不响应。
  final SwipeActionSpec? endAction;

  /// 行首动作（LTR 右滑），为 null 时往这个方向拖不响应。
  final SwipeActionSpec? startAction;

  /// 没有 [startAction] 时，朝行首动作方向起手的拖动不接手、让给外层；
  /// 默认 false（卡片照旧接住，停在原位）。
  final bool releaseStartDrags;

  /// 没有行尾动作时，朝行尾动作方向起手的拖动不接手、让给外层；
  /// 默认 false（卡片照旧接住，停在原位）。
  final bool releaseEndDrags;

  /// 使用快捷行尾参数时，生效后条目是否滑出并收起（默认是）。
  final bool collapseOnSwipe;
  final Widget child;

  /// 解析后的行尾动作（优先 [endAction]，其次快捷参数）。
  SwipeActionSpec? get resolvedEndAction {
    if (endAction != null) return endAction;
    final icon = this.icon;
    final actionColor = this.actionColor;
    final actionIconColor = this.actionIconColor;
    final onSwiped = this.onSwiped;
    if (icon == null ||
        actionColor == null ||
        actionIconColor == null ||
        onSwiped == null) {
      return null;
    }
    return SwipeActionSpec(
      icon: icon,
      actionColor: actionColor,
      actionIconColor: actionIconColor,
      onSwiped: onSwiped,
      collapseOnSwipe: collapseOnSwipe,
    );
  }

  @override
  State<DiarySwipeActionItem> createState() => _DiarySwipeActionItemState();
}

enum _SwipePhase { idle, leaving, collapsing }

class _DiarySwipeActionItemState extends State<DiarySwipeActionItem>
    with TickerProviderStateMixin {
  /// 卡片滑开的比例（-1~1，占条目宽度）：正值朝行首滑开（行尾动作），负值
  /// 朝行尾滑开（行首动作，只在有 [DiarySwipeActionItem.startAction] 时出现）。
  /// 拖动时直接赋值跟手，松手后补间。下界是 -1，初值必须显式给 0。
  late final AnimationController _slide = AnimationController(
    vsync: this,
    lowerBound: -1,
    value: 0,
  );

  /// 两侧背景各自看到的滑开比例（0~1）：卡片在另一侧时为 0，那一侧的背景
  /// 不画。没有行首动作时 [_slide] 不会为负，[_endSlide] 与它逐值相同。
  late final Animation<double> _endSlide = _slide.drive(
    Animatable<double>.fromCallback((double value) => math.max(value, 0.0)),
  );
  late final Animation<double> _startSlide = _slide.drive(
    Animatable<double>.fromCallback((double value) => math.max(-value, 0.0)),
  );

  /// 滑出后条目收起的进度（0~1）。
  late final AnimationController _collapse = AnimationController(vsync: this);

  /// 武装态过渡：背景/图标颜色走 effects，图标“弹一下”走 spatial。
  late final AnimationController _armController = AnimationController(
    vsync: this,
  );
  late final CurvedAnimation _armColor = CurvedAnimation(
    parent: _armController,
    curve: ExpressiveMotion.effects,
    reverseCurve: ExpressiveMotion.exit,
  );
  late final CurvedAnimation _armPop = CurvedAnimation(
    parent: _armController,
    curve: ExpressiveMotion.spatial,
    reverseCurve: ExpressiveMotion.exit,
  );

  _SwipePhase _phase = _SwipePhase.idle;
  bool _dragging = false;
  bool _armed = false;

  /// 武装过渡（[_armController]）当前属于哪一侧：1 行尾动作、-1 行首动作，
  /// 与 [_slide] 的符号一致。两侧共用一个武装控制器，同一时刻只有一侧可能
  /// 武装；拖过原位换侧时直接归零——旧的一侧此时已被卡片完全盖住，归零看
  /// 不出来，不归零的话旧一侧正在回退的动作色会在新一侧阈值以前闪一下。
  double _armSide = 1;

  /// 按下的位置：判断手指总位移是横向还是纵向为主（含被识别为拖动之前的
  /// 那一小段）。
  Offset? _downPosition;

  /// 收起前条目的尺寸：收起时卡片已移出树，底板按它压扁。
  Size? _collapseFrom;

  /// 滑出与收起途中记下的生效动作（及其方向：true 行首、false 行尾）。
  /// 途中宿主撤掉了该侧动作，背景与回调仍用这一份走完。
  SwipeActionSpec? _leavingAction;
  bool? _leavingIsStart;

  /// 行尾动作时卡片滑开的方向：从行尾往行首（LTR 向左为 -1，RTL 向右为 1）。
  /// 行首动作的方向是它的相反数。
  double get _actionSign =>
      Directionality.of(context) == TextDirection.ltr ? -1 : 1;

  SwipeActionSpec? get _endAction => widget.resolvedEndAction;
  SwipeActionSpec? get _startAction => widget.startAction;

  bool get _interactive =>
      widget.enabled &&
      _phase == _SwipePhase.idle &&
      (_endAction != null || _startAction != null);

  @override
  void didUpdateWidget(covariant DiarySwipeActionItem oldWidget) {
    super.didUpdateWidget(oldWidget);
    final wasInteractive =
        oldWidget.enabled &&
        (oldWidget.resolvedEndAction != null || oldWidget.startAction != null);
    final isInteractive =
        widget.enabled && (_endAction != null || _startAction != null);
    if (widget.diaryId != oldWidget.diaryId) {
      // 宿主按 id 给条目 key，正常不会换 id；万一复用，回到静止态。
      _dragging = false;
      _downPosition = null;
      _phase = _SwipePhase.idle;
      _collapseFrom = null;
      _leavingAction = null;
      _leavingIsStart = null;
      _slide.value = 0;
      _collapse.value = 0;
      _armed = false;
      _armController.value = 0;
    } else if (!isInteractive && wasInteractive && _phase == _SwipePhase.idle) {
      // 拖动中进入选择模式或两侧动作全撤：识别器随之移除、收不到松手，这里把卡片放回去。
      _dragging = false;
      _downPosition = null;
      _settle();
    } else if (_phase == _SwipePhase.idle &&
        ((_startAction == null &&
                oldWidget.startAction != null &&
                _slide.value < 0) ||
            (_endAction == null &&
                oldWidget.resolvedEndAction != null &&
                _slide.value > 0))) {
      // 卡片停在某一侧时宿主撤掉了那一侧的动作：同样放回原位，这次拖动不再
      // 跟手（_dragging 已清，后续更新与松手都被忽略）。这样生效时停在的那
      // 一侧一定拿得到对应的动作（见 _commit）。
      _dragging = false;
      _downPosition = null;
      _settle();
    }
  }

  @override
  void dispose() {
    _armPop.dispose();
    _armColor.dispose();
    _armController.dispose();
    _collapse.dispose();
    _slide.dispose();
    super.dispose();
  }

  void _setArmed(bool armed) {
    if (armed == _armed) {
      return;
    }
    _armed = armed;
    // 在回调里解析时长：减少动画时颜色与缩放直接落位。
    _armController.duration = ExpressiveMotion.duration(
      context,
      ExpressiveMotion.medium,
    );
    if (armed) {
      _armController.forward();
      // 只在“进入可触发状态”时震动；拖回阈值以下不再震，避免来回拖动时连震。
      unawaited(HapticFeedback.lightImpact());
    } else {
      _armController.reverse();
    }
  }

  void _handleDragDown(DragDownDetails details) {
    _downPosition = details.globalPosition;
  }

  void _handleDragStart(DragStartDetails details) {
    _downPosition ??= details.globalPosition;
    _dragging = true;
    // 回弹途中又被按住：停在当前位置，从这里接着拖。
    _slide.stop();
  }

  void _handleDragUpdate(DragUpdateDetails details) {
    final width = context.size?.width ?? 0;
    if (!_dragging || width <= 0) {
      return;
    }
    final sign = _actionSign;
    // 没配置动作的那一侧夹到 0：往回拖到原位为止，不越过另一侧；两侧都有
    // 动作时，越过原位即换到另一侧继续跟手。
    final lower = _startAction == null ? 0.0 : -1.0;
    final upper = _endAction == null ? 0.0 : 1.0;
    final slide = (_slide.value + details.delta.dx * sign / width).clamp(
      lower,
      upper,
    );
    _slide.value = slide;
    // 正好停在原位（0）时仍算上一侧：没有可武装的距离，不影响结果。
    final side = slide > 0 ? 1.0 : (slide < 0 ? -1.0 : _armSide);
    if (side != _armSide) {
      _armSide = side;
      _armed = false;
      _armController.value = 0;
    }
    final origin = _downPosition ?? details.globalPosition;
    final moved = details.globalPosition - origin;
    // 手指总位移在当前一侧动作方向上的分量：中途换过侧时，按下点到当前位置
    // 的净位移同样只算朝这一侧的部分。
    final along = (moved.dx * sign * side).clamp(0.0, double.infinity);
    final drifted = moved.dy.abs() > along * DiarySwipeActionItem.maxDriftRatio;
    _setArmed(slide.abs() >= DiarySwipeActionItem.threshold && !drifted);
  }

  void _handleDragEnd(DragEndDetails details) {
    if (!_dragging) {
      return;
    }
    _dragging = false;
    _downPosition = null;
    // 不看松手速度：只有已经武装（越过阈值且以横向为主）才生效。
    if (_armed) {
      _commit();
    } else {
      _settle();
    }
  }

  void _handleDragCancel() {
    _downPosition = null;
    if (_dragging) {
      _dragging = false;
      _settle();
    }
  }

  /// 未生效：卡片回到原位，背景退回弱化态。
  void _settle() {
    _setArmed(false);
    if (_slide.value == 0) {
      return;
    }
    _slide.animateBack(
      0,
      duration: ExpressiveMotion.duration(context, ExpressiveMotion.fast),
      curve: ExpressiveMotion.effects,
    );
  }

  /// 生效：卡片滑出 → 条目收起 → 回调生效一侧的动作。动画被打断（页面销毁）
  /// 时 TickerFuture 不会完成，后续步骤与回调都不会执行。动作不收起
  /// （[SwipeActionSpec.collapseOnSwipe] 为 false）时立即回调、卡片弹回。
  void _commit() {
    // 武装时已越过阈值，符号即生效的一侧。卡片只在有对应动作时才会停在该侧
    // （宿主撤掉动作时 didUpdateWidget 已把卡片放回、清掉武装），所以这里
    // 一定拿得到生效那一侧的动作。
    final isStart = _slide.value < 0;
    final action = isStart ? _startAction! : _endAction!;
    if (!action.collapseOnSwipe) {
      _setArmed(false);
      action.onSwiped();
      _slide.animateBack(
        0,
        duration: ExpressiveMotion.duration(context, ExpressiveMotion.medium),
        curve: ExpressiveMotion.spatial,
      );
      return;
    }
    setState(() {
      _phase = _SwipePhase.leaving;
      _leavingIsStart = isStart;
      _leavingAction = action;
    });
    _slide
        .animateTo(
          isStart ? -1 : 1,
          duration: ExpressiveMotion.duration(context, ExpressiveMotion.fast),
          curve: ExpressiveMotion.effects,
        )
        .then((_) {
          if (!mounted) {
            return;
          }
          setState(() {
            _phase = _SwipePhase.collapsing;
            _collapseFrom = context.size;
          });
          _collapse.duration = ExpressiveMotion.duration(
            context,
            ExpressiveMotion.medium,
          );
          _collapse.forward().then((_) {
            if (!mounted) {
              return;
            }
            // 优先取宿主最新的回调，途中撤掉了才用生效时记下的那份。
            final latest = isStart ? _startAction : _endAction;
            (latest ?? action).onSwiped();
          });
        });
  }

  @override
  Widget build(BuildContext context) {
    final sign = _actionSign;
    final endAction =
        _endAction ?? (_leavingIsStart == false ? _leavingAction : null);
    final background = endAction == null
        ? null
        : DiarySwipeActionBackground(
            surfaceKey: DiarySwipeActionItem.backgroundKey,
            slide: _endSlide,
            collapse: _collapse,
            armColor: _armColor,
            armPop: _armPop,
            actionSign: sign,
            threshold: DiarySwipeActionItem.threshold,
            armedIconScale: DiarySwipeActionItem.armedIconScale,
            icon: endAction.icon,
            actionColor: endAction.actionColor,
            actionIconColor: endAction.actionIconColor,
            borderRadius: widget.borderRadius,
          );
    // 行首动作的背景：卡片朝行尾滑开时露在行首一侧，图标靠行首。没有行首
    // 动作时不建这一层，子树与只有行尾动作时相同。
    final startAction =
        _startAction ?? (_leavingIsStart == true ? _leavingAction : null);
    final startBackground = startAction == null
        ? null
        : DiarySwipeActionBackground(
            surfaceKey: DiarySwipeActionItem.startBackgroundKey,
            slide: _startSlide,
            collapse: _collapse,
            armColor: _armColor,
            armPop: _armPop,
            actionSign: -sign,
            threshold: DiarySwipeActionItem.threshold,
            armedIconScale: DiarySwipeActionItem.armedIconScale,
            icon: startAction.icon,
            actionColor: startAction.actionColor,
            actionIconColor: startAction.actionIconColor,
            borderRadius: widget.borderRadius,
          );
    final collapseFrom = _collapseFrom;
    final Widget content;
    if (_phase == _SwipePhase.collapsing && collapseFrom != null) {
      // 卡片已滑出视野，移出树；底板保持圆角随高度压扁（不像矩形裁切那样
      // 把下沿圆角切成直角）。
      content = AnimatedBuilder(
        animation: _collapse,
        builder: (BuildContext context, Widget? child) => SizedBox(
          width: collapseFrom.width,
          height:
              collapseFrom.height *
              (1 - ExpressiveMotion.effects.transform(_collapse.value)),
          child: child,
        ),
        // 生效那一侧的背景必然已建（有 _leavingAction 兜底）。
        child: _leavingIsStart == true ? startBackground : background,
      );
    } else {
      // passthrough：卡片收到的约束原样交下去（瀑布流的紧约束不被放松）；
      // Clip.none：卡片投影画在条目外侧，不能被裁。背景层均是 Positioned，
      // 卡片是 AnimatedBuilder，增删任一侧背景时卡片子树不会重挂。
      content = Stack(
        fit: StackFit.passthrough,
        clipBehavior: Clip.none,
        children: <Widget>[
          if (background != null) Positioned.fill(child: background),
          if (startBackground != null) Positioned.fill(child: startBackground),
          AnimatedBuilder(
            animation: _slide,
            builder: (BuildContext context, Widget? child) =>
                FractionalTranslation(
                  translation: Offset(sign * _slide.value, 0),
                  child: child,
                ),
            child: widget.child,
          ),
        ],
      );
    }
    final gestureSettings = MediaQuery.maybeGestureSettingsOf(context);
    return RawGestureDetector(
      behavior: HitTestBehavior.opaque,
      gestures: <Type, GestureRecognizerFactory>{
        if (_interactive)
          DirectionalHorizontalDragGestureRecognizer:
              GestureRecognizerFactoryWithHandlers<
                DirectionalHorizontalDragGestureRecognizer
              >(
                () => DirectionalHorizontalDragGestureRecognizer(
                  debugOwner: this,
                  acceptsDirection: _acceptsDirection,
                ),
                (DirectionalHorizontalDragGestureRecognizer instance) {
                  instance
                    ..acceptsDirection = _acceptsDirection
                    ..gestureSettings = gestureSettings
                    ..onDown = _handleDragDown
                    ..onStart = _handleDragStart
                    ..onUpdate = _handleDragUpdate
                    ..onEnd = _handleDragEnd
                    ..onCancel = _handleDragCancel;
                },
              ),
      },
      child: content,
    );
  }

  /// 起手方向是否由卡片接住：开了 [DiarySwipeActionItem.releaseStartDrags] 且
  /// 没有行首动作时，朝行首动作方向（与 [_actionSign] 相反）的拖动不接；
  /// 开了 [DiarySwipeActionItem.releaseEndDrags] 且没有行尾动作时，朝行尾
  /// 动作方向（与 [_actionSign] 相同）的拖动不接。
  bool _acceptsDirection(double sign) {
    if (widget.releaseStartDrags &&
        _startAction == null &&
        sign == -_actionSign) {
      return false;
    }
    if (widget.releaseEndDrags && _endAction == null && sign == _actionSign) {
      return false;
    }
    return true;
  }
}
