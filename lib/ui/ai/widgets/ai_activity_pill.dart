// 全应用通用的 AI 活动胶囊（DESIGN.md §5.29）：用于非流式或可能滚出视野的
// AI 任务（生成标题、描述图片、发布页自动推荐、回顾页整理记忆等）。
//
// 输入：当前活动项列表 [items]（空时平滑退场并彻底卸载指示器与计时器）。
// 输出：悬浮在页面顶部的紧凑胶囊：
// - 生成中：ExpressiveLoadingIndicator + 状态文案 +（超过 3 秒后淡入的）
//   等宽计时 + 右侧停止按钮；
// - 已就绪：星光图标 + primaryContainer 柔和强调底 + 状态文案 + 查看 + 关闭。
// 副作用：生成中计时器在任务结束或卸载时立即释放；玻璃材质严格走
// `AppGlassSurface` + `GlassRevealTransition`，禁止套在 `Opacity` 里。

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../app/theme/app_effects.dart';
import '../../../app/theme/expressive_motion.dart';
import '../../../app/theme/expressive_surfaces.dart';
import '../../../l10n/app_localizations.dart';
import '../../app_surface/widgets/app_glass_scope.dart';
import '../../app_surface/widgets/app_glass_surface.dart';
import '../../widgets/expressive_loading_indicator.dart';
import '../../widgets/glass/glass_reveal.dart';

/// 单条 AI 活动胶囊项。
@immutable
class AiActivityItem {
  const AiActivityItem({
    required this.id,
    required this.label,
    this.startedAt,
    this.onStop,
    this.onTap,
    this.actionLabel,
    this.ready = false,
  });

  final String id;
  final String label;

  /// 开始时刻；非空且处于生成中时，运行满 3 秒后淡入等宽耗时。
  final DateTime? startedAt;

  /// 生成中为“停止”，已就绪为“关闭”。
  final VoidCallback? onStop;

  /// 点按胶囊本体（例如跳回正在描述的图片，或打开已就绪的建议面板）。
  final VoidCallback? onTap;

  /// 已就绪时的短动作文字（如“查看”）。
  final String? actionLabel;

  /// false = 正在生成；true = 已就绪待查看。
  final bool ready;
}

/// 挂在页面 `Stack` 顶部的 AI 活动胶囊宿主：仅订阅 [activities]，变动时不
/// 触碰页面其余子树。
class AiActivityOverlay extends StatelessWidget {
  const AiActivityOverlay({
    super.key,
    required this.activities,
    this.topOffset = 8,
  });

  final ValueNotifier<List<AiActivityItem>> activities;
  final double topOffset;

  @override
  Widget build(BuildContext context) {
    return Positioned(
      top: topOffset,
      left: 16,
      right: 16,
      child: ValueListenableBuilder<List<AiActivityItem>>(
        valueListenable: activities,
        builder: (BuildContext context, List<AiActivityItem> items, _) =>
            AiActivityPill(items: items),
      ),
    );
  }
}

/// AI 活动胶囊本体：空时经动画退场并卸下内部指示器与定时器，不产生空转帧。
class AiActivityPill extends StatefulWidget {
  const AiActivityPill({super.key, required this.items});

  final List<AiActivityItem> items;

  @override
  State<AiActivityPill> createState() => _AiActivityPillState();
}

class _AiActivityPillState extends State<AiActivityPill>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    value: widget.items.isNotEmpty ? 1 : 0,
  )..addStatusListener(_onStatus);

  List<AiActivityItem> _rendered = const <AiActivityItem>[];

  @override
  void initState() {
    super.initState();
    _rendered = widget.items;
  }

  @override
  void didUpdateWidget(covariant AiActivityPill oldWidget) {
    super.didUpdateWidget(oldWidget);
    final active = widget.items.isNotEmpty;
    if (active) {
      _rendered = widget.items;
      _animateTo(1);
    } else if (_rendered.isNotEmpty) {
      _animateTo(0);
    }
  }

  void _animateTo(double target) {
    final duration = ExpressiveMotion.duration(
      context,
      target > 0 ? ExpressiveMotion.medium : ExpressiveMotion.fast,
    );
    if (duration == Duration.zero) {
      _controller.value = target;
      if (target == 0 && mounted) {
        setState(() => _rendered = const <AiActivityItem>[]);
      }
      return;
    }
    if (target > 0) {
      _controller.animateTo(
        target,
        duration: duration,
        curve: ExpressiveMotion.effects,
      );
    } else {
      // animateTo(0) 结束时触发 completed 而非 dismissed；退场须用 animateBack
      // 才会按反向结束并触发 dismissed 卸载指示器与计时器。
      _controller.animateBack(
        0,
        duration: duration,
        curve: ExpressiveMotion.exit,
      );
    }
  }

  void _onStatus(AnimationStatus status) {
    if ((status == AnimationStatus.dismissed || _controller.value == 0) &&
        widget.items.isEmpty &&
        _rendered.isNotEmpty &&
        mounted) {
      setState(() => _rendered = const <AiActivityItem>[]);
    }
  }

  @override
  void dispose() {
    _controller
      ..removeStatusListener(_onStatus)
      ..dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_rendered.isEmpty) return const SizedBox.shrink();
    final active = widget.items.isNotEmpty;
    final primary = _rendered.first;
    final extra = _rendered.length - 1;
    final l10n = context.l10n;
    final label = extra > 0
        ? l10n.aiActivityMoreCount(primary.label, extra)
        : primary.label;
    final reduce = ExpressiveMotion.reduceMotion(context);
    final glass = AppGlass.of(context).isGlass(AppGlassComponent.controls);
    final surface = _PillSurface(
      item: primary,
      label: label,
      active: active,
      glass: glass,
    );
    final Widget revealed = glass
        ? GlassRevealTransition(progress: _controller, child: surface)
        : FadeTransition(opacity: _controller, child: surface);
    final Widget animated = reduce
        ? revealed
        : SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, -0.24),
              end: Offset.zero,
            ).animate(_controller),
            child: revealed,
          );
    return Align(
      alignment: Alignment.topCenter,
      child: IgnorePointer(ignoring: !active, child: animated),
    );
  }
}

class _PillSurface extends StatelessWidget {
  const _PillSurface({
    required this.item,
    required this.label,
    required this.active,
    required this.glass,
  });

  final AiActivityItem item;
  final String label;
  final bool active;
  final bool glass;

  static const BorderRadius _radius = BorderRadius.all(Radius.circular(999));

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isReady = item.ready;
    final fg = isReady ? colors.onPrimaryContainer : colors.onSurface;
    final subtle = isReady
        ? colors.onPrimaryContainer.withValues(alpha: 0.78)
        : colors.onSurfaceVariant;
    final content = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 38, maxWidth: 360),
      child: InkWell(
        borderRadius: _radius,
        onTap: item.onTap,
        child: Padding(
          padding: EdgeInsetsDirectional.fromSTEB(
            12,
            6,
            item.onStop != null ? 4 : 12,
            6,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (isReady)
                FaIcon(
                  FontAwesomeIcons.wandMagicSparkles,
                  size: 13,
                  color: colors.primary,
                )
              else
                TickerMode(
                  enabled: active,
                  child: ExpressiveLoadingIndicator(
                    size: 16,
                    semanticLabel: label,
                  ),
                ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: fg,
                  ),
                ),
              ),
              if (!isReady && item.startedAt != null)
                _AiElapsedText(
                  startedAt: item.startedAt!,
                  active: active,
                  color: subtle,
                ),
              if (isReady && item.actionLabel != null) ...<Widget>[
                const SizedBox(width: 8),
                Text(
                  item.actionLabel!,
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: colors.primary,
                  ),
                ),
              ],
              if (item.onStop != null) ...<Widget>[
                const SizedBox(width: 2),
                _PillStopButton(
                  tooltip: isReady ? l10n.commonClose : l10n.aiPanelStop,
                  icon: isReady
                      ? FontAwesomeIcons.xmark
                      : FontAwesomeIcons.stop,
                  iconSize: isReady ? 12 : 10,
                  color: subtle,
                  onPressed: item.onStop!,
                ),
              ],
            ],
          ),
        ),
      ),
    );

    if (glass) {
      final child = isReady
          ? DecoratedBox(
              decoration: BoxDecoration(
                color: colors.primaryContainer.withValues(alpha: 0.42),
                borderRadius: _radius,
              ),
              child: Material(
                type: MaterialType.transparency,
                shape: const StadiumBorder(),
                clipBehavior: Clip.antiAlias,
                child: content,
              ),
            )
          : Material(
              type: MaterialType.transparency,
              shape: const StadiumBorder(),
              clipBehavior: Clip.antiAlias,
              child: content,
            );
      return AppGlassSurface(
        component: AppGlassComponent.controls,
        borderRadius: _radius,
        blur: AppGlassBlur.always,
        shadow: true,
        child: child,
      );
    }

    final fill = isReady
        ? colors.primaryContainer
        : colors.brightness == Brightness.light
        ? colors.surfaceContainerLowest
        : colors.surfaceContainerHigh;
    final border = isReady
        ? BorderSide(color: colors.primary.withValues(alpha: 0.28), width: 0.8)
        : ExpressiveSurfaces.cardBorderSide(colors);
    return DecoratedBox(
      decoration: ShapeDecoration(
        shape: const StadiumBorder(),
        shadows: AppEffects.softShadow(colors),
      ),
      child: Material(
        color: fill,
        shape: StadiumBorder(side: border),
        clipBehavior: Clip.antiAlias,
        child: content,
      ),
    );
  }
}

class _PillStopButton extends StatelessWidget {
  const _PillStopButton({
    required this.tooltip,
    required this.icon,
    required this.iconSize,
    required this.color,
    required this.onPressed,
  });

  final String tooltip;
  final FaIconData icon;
  final double iconSize;
  final Color color;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkResponse(
        onTap: onPressed,
        radius: 16,
        child: SizedBox.square(
          dimension: 28,
          child: Center(
            child: FaIcon(icon, size: iconSize, color: color),
          ),
        ),
      ),
    );
  }
}

/// 超过 3 秒后平滑显现的等宽计时（`0:04`），任务停止或隐藏时立刻停表。
class _AiElapsedText extends StatefulWidget {
  const _AiElapsedText({
    required this.startedAt,
    required this.active,
    required this.color,
  });

  final DateTime startedAt;
  final bool active;
  final Color color;

  @override
  State<_AiElapsedText> createState() => _AiElapsedTextState();
}

class _AiElapsedTextState extends State<_AiElapsedText> {
  static const int _revealSeconds = 3;

  Timer? _timer;
  int _ticks = 0;
  int _seconds = 0;

  @override
  void initState() {
    super.initState();
    _syncTimer();
  }

  @override
  void didUpdateWidget(covariant _AiElapsedText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.startedAt != widget.startedAt ||
        oldWidget.active != widget.active) {
      _ticks = 0;
      _syncTimer();
    }
  }

  void _syncTimer() {
    _timer?.cancel();
    _timer = null;
    _seconds = _elapsed();
    if (!widget.active) return;
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      _ticks++;
      final next = _elapsed();
      if (next != _seconds) setState(() => _seconds = next);
    });
  }

  int _elapsed() {
    final wall = DateTime.now().difference(widget.startedAt).inSeconds;
    final safeWall = wall < 0 ? 0 : wall;
    return safeWall > _ticks ? safeWall : _ticks;
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  String _format(int totalSeconds) {
    final mins = totalSeconds ~/ 60;
    final secs = (totalSeconds % 60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }

  @override
  Widget build(BuildContext context) {
    final visible = _seconds >= _revealSeconds;
    return AnimatedSize(
      duration: ExpressiveMotion.durationNonZero(
        context,
        ExpressiveMotion.fast,
      ),
      curve: ExpressiveMotion.effects,
      alignment: AlignmentDirectional.centerStart,
      child: visible
          ? Padding(
              padding: const EdgeInsetsDirectional.only(start: 6),
              child: Text(
                _format(_seconds),
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: widget.color,
                  fontFeatures: const <FontFeature>[
                    FontFeature.tabularFigures(),
                  ],
                ),
              ),
            )
          : const SizedBox.shrink(),
    );
  }
}
