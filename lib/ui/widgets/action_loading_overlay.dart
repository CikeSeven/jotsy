import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../app/theme/expressive_motion.dart';
import 'delayed_loading_gate.dart';
import 'expressive_loading_indicator.dart';
import 'expressive_progress_bar.dart';

/// 页面内耗时动作（预览页导出/分享、看图页保存/分享等）的全屏等待遮罩，
/// 淡入淡出均走 [ExpressiveMotion]。
///
/// 输入：[visible] 控制显隐，[label] 为可见文案（[semanticLabel] 未给时也作读屏
/// 标签）；[revealDelay] 大于 0 时画面延迟出现：点击拦截随 [visible] 立即生效，
/// 遮罩只在动作持续超过该时长后才淡入，几十毫秒就完成的本地操作不会闪一下。
/// 副作用：无；可见时拦截下层点击，隐藏时放行。调用方在动作结束时保留最后一条
/// 文案，让它随遮罩一起淡出。
///
/// 遮罩常驻树上以便淡入淡出，但透明度为 0 时 LoadingIndicatorM3E 内部的
/// repeat 控制器仍会逐帧 tick、形变 Timer 仍每约 650ms 触发一次重建与整屏
/// 光栅，阅读期间持续出帧耗电（预览页每篇都挂着一个）。因此隐藏且淡出结束
/// 后对指示器关掉 TickerMode，[ExpressiveLoadingIndicator] 随之卸下第三方
/// 指示器、Timer 一并取消（见 [_LoadingVeil]）。TickerMode 只包指示器本身：
/// 若包住 AnimatedOpacity，淡出动画自己的 ticker 也会被静音，遮罩会停在
/// 不透明状态。
class ActionLoadingOverlay extends StatelessWidget {
  const ActionLoadingOverlay({
    super.key,
    required this.visible,
    required this.label,
    this.detail,
    this.progress,
    this.progressKey,
    this.semanticLabel,
    this.revealDelay = Duration.zero,
  });

  final bool visible;
  final String label;

  /// 可选进度副文案（如 `1.4 GB / 4.0 GB` 或 `120 / 500 篇`）。
  final String? detail;

  /// 0–1 确定进度；非空时展示 M3E 确定进度条与百分比，为空时只展示加载指示器。
  final double? progress;

  /// 切换阶段时传入新的键，避免进度条从上一阶段的 100% 往回补间到 0%。
  final Object? progressKey;

  final String? semanticLabel;
  final Duration revealDelay;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      ignoring: !visible,
      child: revealDelay == Duration.zero
          ? _buildVeil(context, visible)
          : DelayedLoadingGate(
              loading: visible,
              delay: revealDelay,
              builder: _buildVeil,
            ),
    );
  }

  /// 遮罩画面；不透明度为 0 时仍会接住点击（ColoredBox 不透明命中），延迟显现
  /// 期间下层同样点不到。
  Widget _buildVeil(BuildContext context, bool shown) => _LoadingVeil(
    shown: shown,
    label: label,
    detail: detail,
    progress: progress,
    progressKey: progressKey,
    semanticLabel: semanticLabel ?? label,
  );
}

/// 遮罩的画面与指示器的启停。
///
/// 状态：[_ticking] 为 true 时指示器挂着在转。显示时立即为 true；隐藏后
/// 保持到淡出结束（[AnimatedOpacity.onEnd]）再置为 false，让指示器卸下。
/// 淡出时长为 0（减少动画）时 onEnd 会在本组件的 build 过程中同步回调，
/// 那时不能 setState，改到帧后再置。
class _LoadingVeil extends StatefulWidget {
  const _LoadingVeil({
    required this.shown,
    required this.label,
    required this.detail,
    required this.progress,
    required this.progressKey,
    required this.semanticLabel,
  });

  final bool shown;
  final String label;
  final String? detail;
  final double? progress;
  final Object? progressKey;
  final String semanticLabel;

  @override
  State<_LoadingVeil> createState() => _LoadingVeilState();
}

class _LoadingVeilState extends State<_LoadingVeil> {
  late bool _ticking = widget.shown;

  @override
  void didUpdateWidget(covariant _LoadingVeil oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.shown) {
      _ticking = true;
    }
  }

  void _handleFadeEnd() {
    if (widget.shown || !_ticking) {
      return;
    }
    // 通常在动画 tick 里回调，直接 setState，当帧的 build 就卸下指示器，
    // 不多出一帧；只有在 build / 布局阶段被同步回调时才推到帧后。
    final phase = SchedulerBinding.instance.schedulerPhase;
    if (phase != SchedulerPhase.persistentCallbacks &&
        phase != SchedulerPhase.postFrameCallbacks) {
      setState(() => _ticking = false);
      return;
    }
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (mounted && !widget.shown && _ticking) {
        setState(() => _ticking = false);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final detail = widget.detail;
    final hasDetail = detail != null && detail.isNotEmpty;
    final progress = widget.progress?.clamp(0.0, 1.0);
    // 多阶段任务（传入 progressKey）全程保持同一张进度卡片，避免在不确定阶段
    // （如拷贝文件缓存、密钥派生）与确定进度条之间反复切回无卡片样式而跳动。
    final showProgressCard =
        progress != null || hasDetail || widget.progressKey != null;

    return AnimatedOpacity(
      opacity: widget.shown ? 1 : 0,
      duration: ExpressiveMotion.duration(context, ExpressiveMotion.fast),
      curve: ExpressiveMotion.effects,
      onEnd: _handleFadeEnd,
      child: ColoredBox(
        color: colorScheme.surface.withValues(alpha: 0.72),
        child: Center(
          child: showProgressCard
              ? _buildProgressCard(
                  context,
                  colorScheme: colorScheme,
                  textTheme: textTheme,
                  detail: detail,
                  progress: progress,
                )
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    TickerMode(
                      enabled: _ticking,
                      child: ExpressiveLoadingIndicator(
                        size: 72,
                        semanticLabel: widget.semanticLabel,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      widget.label,
                      style: textTheme.bodyMedium?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }

  Widget _buildProgressCard(
    BuildContext context, {
    required ColorScheme colorScheme,
    required TextTheme textTheme,
    required String? detail,
    required double? progress,
  }) {
    final metaStyle = textTheme.bodySmall?.copyWith(
      color: colorScheme.onSurfaceVariant,
      fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
    );
    final percent = progress == null ? null : (progress * 100).round();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 300),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: colorScheme.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
              color: colorScheme.outlineVariant.withValues(alpha: 0.5),
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 22, 24, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                SizedBox.square(
                  dimension: 52,
                  child: TickerMode(
                    enabled: _ticking,
                    child: ExpressiveLoadingIndicator(
                      size: 52,
                      semanticLabel: widget.semanticLabel,
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  widget.label,
                  textAlign: TextAlign.center,
                  style: textTheme.titleSmall?.copyWith(
                    color: colorScheme.onSurface,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                // 仅在遮罩显现时为进度区展开/收起做高度过渡；隐藏态停用补间，避免
                // 淡出后残留不可见的尺寸动画帧。
                AnimatedSize(
                  duration: widget.shown
                      ? ExpressiveMotion.duration(
                          context,
                          ExpressiveMotion.medium,
                        )
                      : Duration.zero,
                  curve: ExpressiveMotion.effects,
                  alignment: Alignment.topCenter,
                  child: progress != null
                      ? Column(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            const SizedBox(height: 16),
                            Semantics(
                              value: '$percent%',
                              child: SizedBox(
                                width: double.infinity,
                                child: ExpressiveProgressBar(
                                  key: ValueKey<Object?>(widget.progressKey),
                                  value: progress,
                                ),
                              ),
                            ),
                            const SizedBox(height: 8),
                            Row(
                              children: <Widget>[
                                Expanded(
                                  child: Text(
                                    detail ?? '',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: metaStyle,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  '$percent%',
                                  style: metaStyle?.copyWith(
                                    color: colorScheme.onSurface,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        )
                      : (detail != null && detail.isNotEmpty)
                      ? Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(
                            detail,
                            textAlign: TextAlign.center,
                            style: metaStyle,
                          ),
                        )
                      : const SizedBox(width: double.infinity),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 在 [task] 执行期间盖一层 [ActionLoadingOverlay]，供没有自带遮罩的页面
/// （日记列表、设置子页）执行导出这类耗时动作。
///
/// 遮罩插在根 Overlay 上，覆盖底部导航；任务结束（含抛错）后先淡出再移除，
/// 不在一帧内消失。[revealDelay] 内完成的任务不会闪出遮罩，但点击拦截从
/// 一开始就生效，避免重复触发。
Future<T> runWithActionLoadingOverlay<T>(
  BuildContext context, {
  required String label,
  required Future<T> Function() task,
  Duration revealDelay = const Duration(milliseconds: 150),
}) async {
  final overlay = Overlay.of(context, rootOverlay: true);
  // 淡出时长在任务前解析：任务期间页面可能已经退出。
  final fade = ExpressiveMotion.duration(context, ExpressiveMotion.fast);
  final visible = ValueNotifier<bool>(true);
  final entry = OverlayEntry(
    builder: (BuildContext context) => ValueListenableBuilder<bool>(
      valueListenable: visible,
      builder: (BuildContext context, bool shown, _) => ActionLoadingOverlay(
        visible: shown,
        label: label,
        revealDelay: revealDelay,
      ),
    ),
  );
  overlay.insert(entry);
  // 先让遮罩所在的帧提交，再开始可能占用主线程的生成工作。
  await WidgetsBinding.instance.endOfFrame;
  try {
    return await task();
  } finally {
    visible.value = false;
    await Future<void>.delayed(fade);
    entry.remove();
    visible.dispose();
  }
}
