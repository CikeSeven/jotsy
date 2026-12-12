import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../../app/theme/expressive_motion.dart';
import '../../../app_surface/widgets/app_glass_fab.dart';
import '../../../app_surface/widgets/app_glass_scope.dart';
import '../../../widgets/glass/glass_reveal.dart';
import '../../../widgets/snack_bar_clearance.dart';
import '../../../../l10n/app_localizations.dart';
import '../diary_editor/diary_sliver_page.dart';

/// 进度线与“回到顶部”读取的滚动来源：滚动时通知的 [listenable]，以及
/// 由它算出的阅读进度（0..1）、离顶端几屏与回到顶端的动作。预览页用
/// [DiaryReadingScrollSource.controller]（单个 [ScrollController]）；阅读式
/// 编辑页的正文是虚拟列表，由编辑页按可见项估算后传入（#539）。
@immutable
class DiaryReadingScrollSource {
  const DiaryReadingScrollSource({
    required this.listenable,
    required this.progress,
    required this.scrolledScreens,
    required this.scrollToTop,
  });

  /// 包一个预览页的 [ScrollController]（只读唯一的那个滚动位置；换页等
  /// 过渡里短暂挂着两个时先不更新）。
  factory DiaryReadingScrollSource.controller(ScrollController controller) {
    return DiaryReadingScrollSource(
      listenable: controller,
      progress: () {
        if (controller.positions.length != 1) return null;
        final position = controller.position;
        if (!position.hasContentDimensions) return null;
        final min = position.minScrollExtent;
        final span = position.maxScrollExtent - min;
        if (span <= 0) return 1;
        return ((position.pixels - min) / span).clamp(0.0, 1.0).toDouble();
      },
      scrolledScreens: () {
        if (controller.positions.length != 1) return null;
        final position = controller.position;
        if (!position.hasContentDimensions || position.viewportDimension <= 0) {
          return null;
        }
        return (position.pixels - position.minScrollExtent) /
            position.viewportDimension;
      },
      scrollToTop: (BuildContext context) =>
          scrollDiaryPreviewToTop(context, controller),
    );
  }

  /// 滚动时通知（进度线与按钮只随它局部重绘，正文不重建）。
  final Listenable listenable;

  /// 阅读进度 0..1；暂时读不出时为 null（进度线按 0 画，不可滚动时为满）。
  final double? Function() progress;

  /// 离顶端约几屏；暂时读不出时为 null（按钮保持上一次的显隐）。
  final double? Function() scrolledScreens;

  /// 回到顶端（减少动画时直接跳回）。
  final void Function(BuildContext context) scrollToTop;
}

/// 页面顶端的阅读进度细线：宽度 = 已滚动 / 可滚动总长（不可滚动时为满）。
///
/// 只监听滚动来源重绘这一条线，正文不随滚动重建。
class DiaryPreviewProgressLine extends StatelessWidget {
  DiaryPreviewProgressLine({super.key, required ScrollController controller})
    : source = DiaryReadingScrollSource.controller(controller);

  /// 读任意滚动来源（阅读式编辑页的虚拟列表，见 [DiaryReadingScrollSource]）。
  const DiaryPreviewProgressLine.source({super.key, required this.source});

  static const double thickness = 2.5;

  final DiaryReadingScrollSource source;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;
    return IgnorePointer(
      child: SizedBox(
        height: thickness,
        child: ListenableBuilder(
          listenable: source.listenable,
          builder: (BuildContext context, Widget? child) =>
              FractionallySizedBox(
                alignment: AlignmentDirectional.centerStart,
                widthFactor: source.progress() ?? 0,
                child: child,
              ),
          child: ColoredBox(color: color),
        ),
      ),
    );
  }
}

/// “回到顶部”按钮：滚过 1.5 屏后出现（`fast` 缩放 + 淡入），点按以
/// `standard` + `spatial` 滚回顶部，减少动画时直接跳回。
class DiaryPreviewBackToTop extends StatefulWidget {
  DiaryPreviewBackToTop({
    super.key,
    required ScrollController controller,
    this.suppressed,
  }) : source = DiaryReadingScrollSource.controller(controller);

  /// 读任意滚动来源（阅读式编辑页的虚拟列表，见 [DiaryReadingScrollSource]）。
  const DiaryPreviewBackToTop.source({
    super.key,
    required this.source,
    this.suppressed,
  });

  /// 滚过几屏后出现。
  static const double revealScreens = 1.5;

  final DiaryReadingScrollSource source;

  /// 为 true 时临时隐藏让位（例如标题目录浮动卡片打开期间，#406 §5）。
  final ValueListenable<bool>? suppressed;

  @override
  State<DiaryPreviewBackToTop> createState() => _DiaryPreviewBackToTopState();
}

class _DiaryPreviewBackToTopState extends State<DiaryPreviewBackToTop> {
  final ValueNotifier<bool> _visible = ValueNotifier<bool>(false);

  @override
  void initState() {
    super.initState();
    widget.source.listenable.addListener(_sync);
    widget.suppressed?.addListener(_sync);
  }

  @override
  void didUpdateWidget(DiaryPreviewBackToTop oldWidget) {
    super.didUpdateWidget(oldWidget);
    final listenableChanged =
        oldWidget.source.listenable != widget.source.listenable;
    if (listenableChanged) {
      oldWidget.source.listenable.removeListener(_sync);
      widget.source.listenable.addListener(_sync);
    }
    if (oldWidget.suppressed != widget.suppressed) {
      oldWidget.suppressed?.removeListener(_sync);
      widget.suppressed?.addListener(_sync);
    }
    if (listenableChanged || oldWidget.suppressed != widget.suppressed) {
      _sync();
    }
  }

  @override
  void dispose() {
    widget.source.listenable.removeListener(_sync);
    widget.suppressed?.removeListener(_sync);
    _visible.dispose();
    super.dispose();
  }

  /// 只在跨过阈值或让位状态变化时通知，滚动途中不逐帧重建按钮。
  void _sync() {
    if (widget.suppressed?.value ?? false) {
      _visible.value = false;
      return;
    }
    final screens = widget.source.scrolledScreens();
    if (screens == null) {
      return;
    }
    _visible.value = screens > DiaryPreviewBackToTop.revealScreens;
  }

  void _scrollToTop() => widget.source.scrollToTop(context);

  @override
  Widget build(BuildContext context) {
    final duration = ExpressiveMotion.duration(context, ExpressiveMotion.fast);
    final glass = AppGlass.of(context).isGlass(AppGlassComponent.controls);
    final button = FloatingActionButton.small(
      // 翻页器里每一页都有自己的按钮：不参与共享元素，避免同一路由里
      // 出现重复的 FAB Hero 标签。
      heroTag: null,
      tooltip: context.l10n.diaryPreviewBackToTop,
      onPressed: _scrollToTop,
      child: const FaIcon(FontAwesomeIcons.arrowUp, size: 16),
    );
    return ValueListenableBuilder<bool>(
      valueListenable: _visible,
      builder: (BuildContext context, bool visible, Widget? child) {
        final curve = visible
            ? ExpressiveMotion.effects
            : ExpressiveMotion.exit;
        return SnackBarClearanceArea(
          enabled: visible,
          child: IgnorePointer(
            ignoring: !visible,
            child: AnimatedScale(
              scale: visible ? 1 : 0.6,
              duration: duration,
              curve: ExpressiveMotion.spatial,
              // 玻璃按钮不能放进透明度层（模糊会采不到正文），显隐改由
              // GlassReveal 按同样的时长与曲线补间进度，玻璃表面自己淡入。
              child: glass
                  ? TweenAnimationBuilder<double>(
                      tween: Tween<double>(end: visible ? 1 : 0),
                      duration: duration,
                      curve: curve,
                      builder:
                          (BuildContext context, double value, Widget? child) =>
                              GlassReveal(progress: value, child: child!),
                      child: child,
                    )
                  : AnimatedOpacity(
                      opacity: visible ? 1 : 0,
                      duration: duration,
                      curve: curve,
                      child: child,
                    ),
            ),
          ),
        );
      },
      child: glass ? _glassButton(button) : button,
    );
  }

  /// 主色玻璃的小号按钮，浮在正文上，总是模糊。
  ///
  /// [AppGlassFab] 把按钮的点按区收成 40dp（否则玻璃会被补成 48dp、比看得见
  /// 的按钮大一圈），这里在外面补回 4dp 的点按边：占位与经典按钮的 48dp
  /// 相同、位置不变，点在边上同样回到顶部（不重复读屏，语义仍是按钮本身）。
  Widget _glassButton(Widget button) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: true,
      onTap: _scrollToTop,
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: AppGlassFab(child: button),
      ),
    );
  }
}

/// 预览回到顶部（“回到顶部”按钮与浮岛的标题胶囊共用）：减少动画时直接
/// 跳到顶端。控制器没挂在唯一一个滚动视图上时不动。
void scrollDiaryPreviewToTop(
  BuildContext context,
  ScrollController controller,
) {
  if (controller.positions.length != 1) {
    return;
  }
  final duration = ExpressiveMotion.duration(
    context,
    ExpressiveMotion.standard,
  );
  final bridge = diarySliverPageBridgeOf(controller);
  if (bridge != null &&
      bridge.isAttached &&
      (bridge.isAnchored ||
          (bridge.minMountedBlock ?? 0) >
              DiarySliverPageBridge.reanchorThresholdBlocks)) {
    unawaited(
      bridge.revealTop(duration: duration, curve: ExpressiveMotion.spatial),
    );
    return;
  }
  final target = controller.position.minScrollExtent;
  if (duration == Duration.zero) {
    controller.jumpTo(target);
    return;
  }
  controller.animateTo(
    target,
    duration: duration,
    curve: ExpressiveMotion.spatial,
  );
}
