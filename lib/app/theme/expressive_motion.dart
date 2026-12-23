import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

/// Expressive 的空间运动与颜色过渡分开处理：只有位移/缩放允许弹簧过冲，
/// 颜色、圆角与透明度使用不越界的 effects 曲线。所有新增动效尊重系统减弱动画。
/// 弹簧有两种：固定时长的曲线 [spatial]（配 [duration]，给隐式动画组件用）
/// 与按物理模拟推进的真弹簧（[springSpatial] 等，经 [springTo]，可带速度
/// 改目标）。
///
/// 时长分档（对齐 M3 duration token，UI 层不再手写毫秒数）：
/// - [fast]：微交互，图标/颜色切换、小元素显隐、遮罩淡入淡出；
/// - [medium]：内容切换，列表项进出、区块交叉淡入、面板吸附、翻页；
/// - [standard]：空间过渡，页面级转场、较大位移/形变、FAB 显隐；
/// - [long]：强调型/仪式感动画，如时间胶囊封存。
abstract final class ExpressiveMotion {
  static const fast = Duration(milliseconds: 180);
  static const medium = Duration(milliseconds: 250);
  static const standard = Duration(milliseconds: 350);
  static const long = Duration(milliseconds: 500);

  /// 一段动效做完、下一段开始前停的一拍（不是过渡时长）：让人看清结果再
  /// 继续，如待办勾选的对勾与删除线画完之后、这一行收起之前。经 [duration]
  /// 解析，减少动画时为 0。
  static const beat = Duration(milliseconds: 150);

  /// 循环动画的周期（不是一次过渡的时长）：减少动画时这些循环一律不启动，
  /// 也不经 [duration] 解析。
  /// - [pulseLoop]：雷达波纹一圈（局域网同步英雄卡，三圈各差三分之一周期）；
  /// - [flowLoop]：连线跑道上的圆点走完一程；
  /// - [scanLoop]：扫码页扫描线往返一次；
  /// - [focusWaveLoop]：专注计时器波形弧的相位流动周期；
  /// - [focusOrbitLoop]：专注计时器有机底盘缓慢旋转一圈的周期；
  /// - [focusBreathLoop]：专注休息态呼吸引导一周期（吸 4s、呼 6s）；
  /// - [focusPausePulseLoop]：专注暂停态数字明暗呼吸周期；
  /// - [focusAmbientLoop]：专注页背景浮游形状慢转周期。
  static const pulseLoop = Duration(milliseconds: 3600);
  static const flowLoop = Duration(milliseconds: 1800);
  static const scanLoop = Duration(milliseconds: 2400);
  static const focusWaveLoop = Duration(milliseconds: 4200);
  static const focusOrbitLoop = Duration(milliseconds: 48000);
  static const focusBreathLoop = Duration(milliseconds: 10000);
  static const focusPausePulseLoop = Duration(milliseconds: 2600);
  static const focusAmbientLoop = Duration(milliseconds: 160000);

  /// AI 对话页动效时长 token（集中定义，避免 UI 层散写毫秒数）：
  /// - [aiSendRise]：发送后用户气泡由输入框上浮落位；
  /// - [aiDotLoop] / [aiDotStagger]：过程卡三颗呼吸圆点周期与错峰；
  /// - [aiCaretLoop] / [aiCaretSlowLoop] / [aiStallPause]：流式光标闪烁周期，
  ///   停顿超过 [aiStallPause] 后切为慢呼吸。
  static const aiSendRise = Duration(milliseconds: 220);
  static const aiDotLoop = Duration(milliseconds: 1200);
  static const aiDotStagger = Duration(milliseconds: 150);
  static const aiCaretLoop = Duration(milliseconds: 1000);
  static const aiCaretSlowLoop = Duration(milliseconds: 1800);
  static const aiStallPause = Duration(milliseconds: 1500);

  /// 专注页专属过渡与仪式时长 token（集中定义，避免 UI 层散写毫秒数）。
  static const focusColor = Duration(milliseconds: 560);
  static const focusHoldStop = Duration(milliseconds: 700);
  static const focusHoldHintThreshold = Duration(milliseconds: 260);
  static const focusFloatTag = Duration(milliseconds: 900);
  static const focusStrokeDraw = Duration(milliseconds: 520);
  static const focusStrokeDelay = Duration(milliseconds: 260);
  static const focusBadgeDelay = Duration(milliseconds: 120);
  static const focusStepStrike = Duration(milliseconds: 360);
  static const focusStepCheck = Duration(milliseconds: 260);
  static const focusStaggerStep = Duration(milliseconds: 55);
  static const focusStaggerBase = Duration(milliseconds: 160);
  static const focusDigitStagger = Duration(milliseconds: 32);
  static const focusAutoAdvance = Duration(milliseconds: 5000);
  static const focusZenCalmDelay = Duration(milliseconds: 3000);
  static const focusShapePreview = Duration(milliseconds: 1500);
  static const focusResetArm = Duration(milliseconds: 3000);
  static const focusAmbiencePreview = Duration(milliseconds: 5000);

  /// 每日打卡与成就动效 token（与设计稿《关键动效分镜》逐项对应）：
  /// - [habitStagger]：卡片 / 详情各块错峰入场间隔（40ms）；
  /// - [habitBurst]：详情页达成目标时放出的冲击环时长（800ms）；
  /// - [habitPulseLoop]：计时打卡进行中状态点呼吸周期（1200ms）；
  /// - [habitWaveFlowLoop]：进度环波纹相位流动周期；
  /// - [achieveHeroSpinLoop]：成就大卡右上角装饰饼干慢转周期（60s）；
  /// - [milestoneRingBurst]：里程碑弹窗冲击环时长（1100ms）；
  /// - [habitPressCurve]：按钮 / 胶囊按压形变回弹曲线 `(.42, 1.67, .21, .9)`；
  /// - [habitSpatialCurve]：空间入场与滚动曲线 `(.38, 1.21, .22, 1)`；
  /// - [habitEffectsCurve]：颜色与透明度过渡曲线 `(.34, .8, .34, 1)`；
  /// - [habitSpringProgress]：进度环补间弹簧（刚度 190 / 阻尼比 0.74）；
  /// - [habitSpringMorph]：完成态饼干形弹出弹簧（刚度 320 / 阻尼比 0.48）。
  static const habitStagger = Duration(milliseconds: 40);
  static const habitBurst = Duration(milliseconds: 800);
  static const habitPulseLoop = Duration(milliseconds: 1200);
  static const habitWaveFlowLoop = Duration(milliseconds: 2400);
  static const achieveHeroSpinLoop = Duration(milliseconds: 60000);
  static const milestoneRingBurst = Duration(milliseconds: 1100);
  static const habitPressCurve = Cubic(0.42, 1.67, 0.21, 0.9);
  static const habitSpatialCurve = Cubic(0.38, 1.21, 0.22, 1.0);
  static const habitEffectsCurve = Cubic(0.34, 0.8, 0.34, 1.0);
  static final SpringDescription habitSpringProgress =
      SpringDescription.withDampingRatio(mass: 1, stiffness: 190, ratio: 0.74);
  static final SpringDescription habitSpringMorph =
      SpringDescription.withDampingRatio(mass: 1, stiffness: 320, ratio: 0.48);

  /// 首次启动欢迎页动效时长 token（集中定义，避免 UI 层散写毫秒数）：
  /// - [onboardingSplashTimeline]：开场品牌图形拼接 + 标题浮现的完整编排时长；
  /// - [onboardingSplashAutoAdvance]：开场动画结束后自动切到欢迎页前的停顿；
  /// - [onboardingBrandTransfer]：品牌图形从开场居中滑缩至欢迎页左上角；
  /// - [onboardingStepTransition]：协议页与个性化步骤之间的水平切换；
  /// - [onboardingBlobEntrance]：协议盾牌与完成页太阳徽章的弹出时长；
  /// - [onboardingShake]：未勾选协议直接点继续时同意行的轻摇反馈；
  /// - [onboardingConfetti]：完成页彩纸迸发与落定；
  /// - [onboardingStaggerStep]：欢迎页亮点与完成页内容的错峰间隔。
  static const onboardingSplashTimeline = Duration(milliseconds: 2800);
  static const onboardingSplashAutoAdvance = Duration(milliseconds: 600);
  static const onboardingBrandTransfer = Duration(milliseconds: 680);
  static const onboardingStepTransition = Duration(milliseconds: 420);
  static const onboardingBlobEntrance = Duration(milliseconds: 700);
  static const onboardingShake = Duration(milliseconds: 440);
  static const onboardingConfetti = Duration(milliseconds: 1200);
  static const onboardingStaggerStep = Duration(milliseconds: 65);

  /// 弹出菜单（移植自 NexioSchedule 的 ListPopup / LiquidGlassDropdownMenu），
  /// 与原实现逐值一致；面板的长大与二级菜单的展开是弹簧，见
  /// `ExpressiveMenuMotion`。
  /// - [menuMorphExit] / [menuMorphExitCurve]：收起时锚点迁回触发控件的时长
  ///   与曲线，它跑完即移除浮层；
  /// - [menuHighlightIn] / [menuHighlightOut]：行高亮胶囊的淡入淡出
  ///   （[menuHighlightCurve]），淡出覆盖一路滑到边界项的弹簧行程。
  static const menuMorphExit = Duration(milliseconds: 340);
  static const menuMorphExitCurve = Cubic(0, 0, 0, 1);
  static const menuHighlightIn = Duration(milliseconds: 90);
  static const menuHighlightOut = Duration(milliseconds: 220);

  /// Compose `tween` 的默认曲线 FastOutSlowIn。
  static const menuHighlightCurve = Curves.fastOutSlowIn;

  /// 日记标题目录（#406）动效时长与弹簧 token：
  /// - 细条进场：[tocTickEntrance]（420ms spatial）、逐根错峰 [tocTickStagger]；
  /// - 细条显隐：[tocRailFadeOut]（打开卡片时 120ms）、[tocRailFadeIn]（收回时 260ms）；
  /// - 卡片开合：展开弹簧 [tocCardOpenSpring]（~440ms，同弹出菜单）、透明度
  ///   [tocCardAlphaIn] / [tocCardAlphaOut]（延后 [tocCardAlphaOutDelay]），
  ///   收回复用 [menuMorphExit] / [menuMorphExitCurve]；
  /// - 行文字错峰：[tocRowStaggerBase] + i × [tocRowStaggerStep]，位移 [tocRowSlideIn]
  ///   与淡入 [tocRowFadeIn]，收回时 [tocRowFadeOut] / [tocRowSlideOut]；
  /// - 落点微光：[tocGlowIn] 亮起 → [tocGlowHold] 停留 → [tocGlowOut] 淡出；
  /// - 交互节奏：宽窗口悬停延迟 [tocHoverOpenDelay] / [tocHoverCloseDelay]、
  ///   编辑页标题刷新防抖 [tocEditDebounce]、轻点与滑选的判定上限 [tocQuickTapMax]。
  static const tocTickEntrance = Duration(milliseconds: 420);
  static const tocTickStagger = Duration(milliseconds: 24);
  static const tocRailFadeOut = Duration(milliseconds: 120);
  static const tocRailFadeIn = Duration(milliseconds: 260);
  static const tocCardAlphaIn = Duration(milliseconds: 140);
  static const tocCardAlphaOut = Duration(milliseconds: 200);
  static const tocCardAlphaOutDelay = Duration(milliseconds: 60);
  static const tocRowStaggerBase = Duration(milliseconds: 70);
  static const tocRowStaggerStep = Duration(milliseconds: 16);
  static const tocRowFadeIn = Duration(milliseconds: 220);
  static const tocRowSlideIn = Duration(milliseconds: 320);
  static const tocRowFadeOut = Duration(milliseconds: 140);
  static const tocRowSlideOut = Duration(milliseconds: 180);
  static const tocSidebarFadeOut = Duration(milliseconds: 200);
  static const tocGlowIn = Duration(milliseconds: 160);
  static const tocGlowHold = Duration(milliseconds: 420);
  static const tocGlowOut = Duration(milliseconds: 900);
  static const tocHoverOpenDelay = Duration(milliseconds: 80);
  static const tocHoverCloseDelay = Duration(milliseconds: 180);
  static const tocEditDebounce = Duration(milliseconds: 300);
  static const tocQuickTapMax = Duration(milliseconds: 320);
  static final SpringDescription tocCardOpenSpring =
      SpringDescription.withDampingRatio(mass: 1, stiffness: 220, ratio: 0.77);
  static final SpringDescription tocHighlightSpring =
      SpringDescription.withDampingRatio(mass: 1, stiffness: 700, ratio: 0.85);

  /// 时间线布局动效 token（对应设计稿《动效》与《跳到…》）：
  /// - [timelineHaloLoop]：最新一篇心情节点的呼吸光晕周期（2.4s）；
  /// - [timelineSelectStagger]：多选波浪入场相邻节点错峰间隔（20ms）；
  /// - [timelineAnchorGlow]：跳到目标日期后锚点两次柔光提示总时长（1.6s）；
  /// - [timelineAnchorBump]：锚点到达落点的轻弹时长（450ms）；
  /// - [timelineRailGrow] / [timelineNodePop] / [timelineNodePopDelay]：切入
  ///   时间线时轨道生长与节点弹出；
  /// - [timelineRowStagger] / [timelineCardSlideIn]：卡片逐行错峰滑入；
  /// - [timelineReturnTicketTimeout]：跳转后“回到原处”返回票自动收起等待；
  /// - [timelineNodePopCurve] / [timelineOdometerCurve] / [timelineExpandCurve]：
  ///   节点弹出、吸顶日期滚轮翻动与原地展开弹簧曲线。
  static const timelineHaloLoop = Duration(milliseconds: 2400);
  static const timelineSelectStagger = Duration(milliseconds: 20);
  static const timelineAnchorGlow = Duration(milliseconds: 1600);
  static const timelineAnchorBump = Duration(milliseconds: 450);
  static const timelineRailGrow = long;
  static const timelineNodePop = long;
  static const timelineNodePopDelay = Duration(milliseconds: 180);
  static const timelineRowStagger = Duration(milliseconds: 30);
  static const timelineCardSlideIn = medium;
  static const timelineReturnTicketTimeout = Duration(milliseconds: 8000);
  static const timelineNodePopCurve = Cubic(0.34, 1.56, 0.64, 1.0);
  static const timelineOdometerCurve = Cubic(0.34, 1.4, 0.64, 1.0);
  static const timelineExpandCurve = Cubic(0.34, 1.2, 0.64, 1.0);

  /// 容器展开（列表卡片 ↔ 整页，见 `ContainerTransformPageRoute`）：
  /// - [containerOpen]：展开（M3 long1，450ms）；
  /// - [containerClose]：收回卡片（M3 medium4，400ms），返回比进入略快；
  /// - [containerSpring]：位置、尺寸、圆角共用的空间曲线，仿手机系统打开
  ///   应用——一按就走、速度平滑地升起又回落、慢慢落稳、不回弹。收回时同
  ///   一条曲线作用在“离开整页的进度”上，同样是立刻离开、轻轻落进卡片。
  ///
  /// 为什么不用 M3 emphasized：它前 ~40ms 几乎不动，随后速度峰值冲到平均
  /// 速度的约 10 倍、100ms 左右就走完八成，剩下的时间只挪最后 2%；挂在进度
  /// 上的交叉淡化也被压进 70ms 左右——看起来是“顿一下、甩一下、闪一下”。
  /// 临界阻尼弹簧的峰值只有平均速度的约 3.3 倍，同样的时长里交叉淡化也拉
  /// 长了约一半。
  static const containerOpen = Duration(milliseconds: 450);
  static const containerClose = Duration(milliseconds: 400);
  static const containerSpring = _CriticallyDampedSpringCurve(9);

  /// 新建日记的收回（`MorphPageRoute` 落进列表里的新卡片）：
  /// - [morphLand]：整页收向新卡片的时长；
  /// - [morphLandCurve]：欠阻尼弹簧从静止起步、第一次到达终点的那一段
  ///   （归一化到时长里）。与 [containerSpring] 一样一按就走、平滑加速，但
  ///   不在终点前减速到零，而是带着约平均速度四成的余速“落”进目标——余下
  ///   的回弹交给落点自己（[morphLandBounce]），整页不在终点前后来回晃；
  /// - [morphLandBounce]：落点接住整页后的回弹弹簧（按压感：先被压小一点、
  ///   越过原尺寸一点再落稳），由 [springTo] 的 `kick` 带入初速度。
  static const morphLand = Duration(milliseconds: 380);
  static const morphLandCurve = _SpringArrivalCurve(0.65);
  static final SpringDescription morphLandBounce =
      SpringDescription.withDampingRatio(mass: 1, stiffness: 700, ratio: 0.55);

  /// 新建日记收回到小控件（草稿箱角标、新建按钮，见 `MorphAnchor`）：
  /// - [morphLandAnchor]：比收向卡片短；
  /// - [morphLandAnchorCurve]：同一族曲线、阻尼更小：到终点时仍有平均速度
  ///   约八成的余速（收向卡片只剩四成）。
  /// - [morphLandAnchorBounce]：控件接住整页的回弹，比 [morphLandBounce]
  ///   更硬、更弹。
  ///
  /// 为什么与收向卡片分开：落点只有几十像素时，阻尼 0.65 的曲线后半程一路
  /// 减速，最后两成进度（容器已经只比控件大一两倍）要走 110ms 左右，看起来
  /// 是一小块颜色慢慢挪进按钮；换成这一组后只要约 65ms，带着速度“啪”地
  /// 落进控件，由控件压一下、弹回来接住。卡片落点大、还要与列表让位同步，
  /// 照旧平稳落下。
  static const morphLandAnchor = Duration(milliseconds: 320);
  static const morphLandAnchorCurve = _SpringArrivalCurve(0.45);
  static final SpringDescription morphLandAnchorBounce =
      SpringDescription.withDampingRatio(mass: 1, stiffness: 900, ratio: 0.5);

  /// 让回弹弹簧 [spring]（默认 [morphLandBounce]）从静止的 1 出发、最多被
  /// 压小 [squash]（0–1）所需的初速度（每秒，负值）。欠阻尼振子从平衡位置
  /// 以速度 v 出发，第一次峰值为
  /// `v / ω · e^(−ζ/√(1−ζ²) · atan(√(1−ζ²)/ζ))`，反解出 v。
  static double morphLandKick(double squash, {SpringDescription? spring}) {
    spring ??= morphLandBounce;
    final omega = math.sqrt(spring.stiffness / spring.mass);
    final zeta =
        spring.damping / (2 * math.sqrt(spring.stiffness * spring.mass));
    final beta = math.sqrt(1 - zeta * zeta);
    final peak = math.exp(-zeta / beta * math.atan(beta / zeta)) / omega;
    return -squash / peak;
  }

  /// 进场与状态变化：减速收尾，不越界。
  static const effects = Curves.easeOutCubic;

  /// 退场：加速离开，与 [effects] 对称，用于 AnimatedSwitcher.switchOutCurve 等。
  static const exit = Curves.easeInCubic;
  static const spatial = _ExpressiveSpringCurve();

  /// 面板接近落点后才轻微伸展；提前回弹会被还在上行的位移抵消。
  static const sheetLanding = Interval(0.55, 1, curve: spatial);

  /// 真弹簧（按物理模拟推进，而不是 [spatial] 那样固定时长的曲线）：只用于
  /// 位移、尺寸与缩放。中途改目标时带着当前速度接着走，不会像补间那样从
  /// 零速重新起步——连点、滚动中途反向时动作才连贯。参数对齐 M3 Expressive
  /// 的 spatial 弹簧（阻尼比 / 刚度），经 [springTo] 驱动。
  /// - [springSpatial]：默认档，过冲约 2%，较大位移（底栏显隐、槽位展开）；
  /// - [springSpatialFast]：快而弹，过冲约 10%，小元素的按压回弹与图标弹出；
  /// - [springIndicator]：选中指示器在导航项之间滑动。偏软、过冲约 2.5%：
  ///   起步不猛、落点轻轻越过再收回，配合途中按速度的拉伸，看起来是一滴
  ///   滑过去的水而不是一块弹过去的板。
  /// - [springPage]：首页翻页（点按底栏切页与松手吸附到页）。响应速度与
  ///   [springIndicator] 相近，两者同时落位；阻尼比高，过冲不到千分之二
  ///   （一整屏也不到 1 像素）——整页内容晃动会显得廉价，弹性留给指示器。
  static final SpringDescription springSpatial =
      SpringDescription.withDampingRatio(mass: 1, stiffness: 380, ratio: 0.8);
  static final SpringDescription springSpatialFast =
      SpringDescription.withDampingRatio(mass: 1, stiffness: 800, ratio: 0.6);
  static final SpringDescription springIndicator =
      SpringDescription.withDampingRatio(mass: 1, stiffness: 320, ratio: 0.76);
  static final SpringDescription springPage =
      SpringDescription.withDampingRatio(mass: 1, stiffness: 340, ratio: 0.9);

  /// 让无界控制器 [controller] 以弹簧 [spring] 从当前值、当前速度奔向
  /// [target]。
  ///
  /// [controller] 必须由 `AnimationController.unbounded` 创建（弹簧会越过
  /// 目标再回落，有界控制器会把过冲截掉）。减少动画时直接到位、不启动模拟；
  /// 已经停在目标上时同样什么都不做，免得白跑一帧。[tolerance] 是判定“停稳”
  /// 的距离与速度阈值，按被驱动的量纲给（像素量用默认值即可）。
  ///
  /// [kick] 是叠加在当前速度上的初速度（单位 / 秒，与被驱动的量同量纲）：
  /// 给一个朝目标方向的初速度，弹簧会多越过终点一截再落回——图标选中时
  /// “弹一下”用它，不必另起一段动画。有 [kick] 时即使已停在目标上也会
  /// 启动。
  static void springTo(
    BuildContext context,
    AnimationController controller,
    double target, {
    SpringDescription? spring,
    Tolerance tolerance = Tolerance.defaultTolerance,
    double kick = 0,
  }) {
    if (reduceMotion(context)) {
      controller.value = target;
      return;
    }
    if (kick == 0 && !controller.isAnimating && controller.value == target) {
      return;
    }
    controller.animateWith(
      SpringSimulation(
        spring ?? springSpatial,
        controller.value,
        target,
        (controller.isAnimating ? controller.velocity : 0) + kick,
        tolerance: tolerance,
        // 停稳时落在目标值上，而不是差着容差以内的一点：静止后的位置与
        // 尺寸才是整值，不留亚像素的偏差。
        snapToEnd: true,
      ),
    );
  }

  /// 系统是否开启了“减少动态效果”。
  static bool reduceMotion(BuildContext context) =>
      MediaQuery.disableAnimationsOf(context);

  static Duration duration(BuildContext context, [Duration value = standard]) =>
      reduceMotion(context) ? Duration.zero : value;

  /// 近似瞬时（1ms），只用于不接受 0 时长的 API，见 [durationNonZero]。
  static const nearInstant = Duration(milliseconds: 1);

  /// 与 [duration] 相同，但减少动画时返回 [nearInstant] 而不是 0。
  ///
  /// 用于不能接受 0 时长的 API：`AnimatedSize` 时长为 0 时，子树尺寸一变就会在
  /// 自己的 performLayout 里同步 forward 并通知监听者，从而重新标脏自身（debug 下
  /// 触发 “mutated in its own performLayout” 断言）。1ms 在视觉上与 0 等价。
  static Duration durationNonZero(
    BuildContext context, [
    Duration value = standard,
  ]) => reduceMotion(context) ? nearInstant : value;
}

class _ExpressiveSpringCurve extends Curve {
  const _ExpressiveSpringCurve();

  static final _spring = SpringSimulation(
    const SpringDescription(mass: 1, stiffness: 500, damping: 30),
    0,
    1,
    0,
  );

  @override
  double transformInternal(double t) => _spring.x(t * 0.6);
}

/// 临界阻尼弹簧从静止出发、奔向 1 的位移，压进固定时长（见
/// [ExpressiveMotion.containerSpring]）。
///
/// 位移为 `x(u) = 1 − (1 + u)·e^(−u)`（`u = ωt`）：起点速度为 0 但加速度
/// 最大，第一帧就动起来；速度在 `u = 1` 处达到峰值后平滑回落，没有尖峰，
/// 也永远不越过终点。
///
/// 为什么是固定时长的曲线而不是真弹簧（[ExpressiveMotion.springTo]）：转场
/// 的总时长要可控（时长 token 决定），路由的闸门模拟也是按时长计时的。
///
/// 为什么刻意不回弹：路由控制器的进度被夹在 0–1，欠阻尼弹簧的过冲会被截
/// 成一段平台，整页在终点前后来回切换“容器 / 停稳”两种绘制；整页晃动本
/// 身也显得廉价。
class _CriticallyDampedSpringCurve extends Curve {
  const _CriticallyDampedSpringCurve(this.settle);

  /// 时长走完时弹簧走过的 `ωt`。越大越靠前（起步越猛、落稳段越长）。取 9
  /// 时终点处离 1 只差约 0.12%，归一化补上这点差额后，停下那一刻的速度只
  /// 剩平均速度的约 1%，看不出到位的顿挫。
  final double settle;

  static double _raw(double u) => 1 - (1 + u) * math.exp(-u);

  @override
  double transformInternal(double t) => _raw(settle * t) / _raw(settle);
}

/// 欠阻尼弹簧从静止出发、第一次到达 1 的那一段，压进固定时长（见
/// [ExpressiveMotion.morphLandCurve]）。
///
/// 位移为 `x(τ) = 1 − e^(−ζτ)·(cos βτ + ζ/β·sin βτ)`（`τ = ωt`、
/// `β = √(1−ζ²)`），第一次到达 1 时 `βτ = π − atan(β/ζ)`。起点速度为 0、
/// 加速度最大（一按就走），之后平滑加速，到终点时仍有余速：ζ = 0.65 时
/// 约为平均速度的 43%。到达之前从不越过终点，路由进度不必截断。
class _SpringArrivalCurve extends Curve {
  const _SpringArrivalCurve(this.ratio);

  /// 阻尼比（0–1）：越小到达时越快、越“甩”。
  final double ratio;

  double get _beta => math.sqrt(1 - ratio * ratio);

  double get _arrival => (math.pi - math.atan(_beta / ratio)) / _beta;

  double _x(double tau) {
    final beta = _beta;
    return 1 -
        math.exp(-ratio * tau) *
            (math.cos(beta * tau) + ratio / beta * math.sin(beta * tau));
  }

  @override
  double transformInternal(double t) => _x(t * _arrival) / _x(_arrival);
}
