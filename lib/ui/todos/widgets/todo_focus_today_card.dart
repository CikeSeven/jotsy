import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:intl/intl.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../app/theme/app_radii.dart';
import '../../../app/theme/app_spacing.dart';
import '../../../app/theme/expressive_motion.dart';
import '../../../app/theme/expressive_surfaces.dart';
import '../../../core/services/todo_reminders/todo_focus_format.dart';
import '../../app_surface/widgets/app_card_surface.dart';
import '../../settings/providers/app_features_provider.dart';
import '../../widgets/animated_rolling_text.dart';
import '../../widgets/container_transform/container_transform_source.dart';
import '../controllers/todo_focus_controller.dart';
import '../controllers/todo_focus_flow.dart';
import '../controllers/todo_navigation.dart';
import '../models/todo_focus_run.dart';
import '../models/todo_focus_settings.dart';
import '../providers/todo_providers.dart';
import 'todo_focus_shape_box.dart';
import 'todo_focus_today_parts.dart';
import 'todo_habit_motion.dart';

/// “今天”与“全部”视图里的专注卡（对齐设计稿《今天 · 打卡区》浅色与深色，并遵循
/// `todos.md:63`“待办页不走秒、从卡片容器展开进专注页”）：
///
/// - 没在计时：经典卡片表面，左 44dp 暖阳底秒表、中“今天专注”+ 22px Roboto Flex
///   逐位滚动时长、右 44dp 调节键与 56dp 四角饼干播放键（按下旋转缩放），底部一行
///   为 `24×8` 番茄进度豆与“今天几段 · 连续几天”；
/// - 计时中 / 暂停 / 休息 / 走完：经典模式下底色平滑补间到 `primaryContainer`、
///   字色换 `onPrimaryContainer`，顶部脉冲状态圆点 + 状态与关联项，中栏写预计结束
///   时刻（不走秒）与快捷暂停/继续 + 展开回到专注页按钮，底部为波浪进度条。
class TodoFocusTodayCard extends ConsumerWidget {
  const TodoFocusTodayCard({super.key});

  /// 容器展开的来源标签（整个应用只有一张）。
  static const Object transitionTag = 'todo_focus_today_card';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final enabled = ref.watch(
      appFeaturesProvider.select((features) => features.todoFocusEnabled),
    );
    if (!enabled) return const SizedBox.shrink();
    final idle = ref.watch(todoFocusProvider.select((s) => s.idle));
    final scheme = Theme.of(context).colorScheme;
    final glass = AppCardSurface.isGlass(context);
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.s, bottom: AppSpacing.xs),
      child: ContainerTransformSource(
        tag: transitionTag,
        borderRadius: AppRadii.card,
        // 卡片内容的 context 在来源之内，点按时才量得到这张卡片。
        child: glass
            ? const AppCardSurface(shadow: false, child: _Body())
            : AnimatedContainer(
                duration: ExpressiveMotion.duration(
                  context,
                  ExpressiveMotion.long,
                ),
                curve: ExpressiveMotion.habitEffectsCurve,
                decoration: BoxDecoration(
                  color: idle
                      ? ExpressiveSurfaces.cardColor(scheme)
                      : scheme.primaryContainer,
                  borderRadius: const BorderRadius.all(
                    Radius.circular(AppRadii.card),
                  ),
                  border: Border.all(
                    color: idle
                        ? ExpressiveSurfaces.cardBorderColor(scheme)
                        : scheme.primaryContainer,
                    width: 0.8,
                  ),
                ),
                child: const Material(
                  type: MaterialType.transparency,
                  borderRadius: BorderRadius.all(
                    Radius.circular(AppRadii.card),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: _Body(),
                ),
              ),
      ),
    );
  }
}

class _Body extends ConsumerWidget {
  const _Body();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final glass = AppCardSurface.isGlass(context);
    final state = ref.watch(todoFocusProvider);
    final settings = ref.watch(todoSettingsProvider.select((s) => s.focus));
    final today = ref.watch(todoFocusTodayProvider);
    final run = state.run;
    final idle = state.idle;

    void open() {
      unawaited(HapticFeedback.selectionClick());
      unawaited(
        openTodoFocusPage(
          context,
          origin: ContainerTransformSource.capture(context),
        ),
      );
    }

    void start() {
      unawaited(HapticFeedback.mediumImpact());
      unawaited(
        startTodoFocus(
          context,
          ref,
          null,
          origin: ContainerTransformSource.capture(context),
        ),
      );
    }

    Future<void> togglePause() async {
      unawaited(HapticFeedback.selectionClick());
      final notifier = ref.read(todoFocusProvider.notifier);
      if (run != null && run.paused) {
        await notifier.resume();
      } else {
        await notifier.pause();
      }
    }

    final switchDuration = ExpressiveMotion.duration(
      context,
      ExpressiveMotion.medium,
    );

    final Widget content;
    if (idle) {
      content = Column(
        key: const ValueKey<String>('idle'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Row(
            children: <Widget>[
              TodoFocusShapeBox(
                shape: TodoFocusShape.sunny,
                color: scheme.tertiaryContainer,
                size: 44,
                child: FaIcon(
                  FontAwesomeIcons.stopwatch,
                  size: 17,
                  color: scheme.onTertiaryContainer,
                ),
              ),
              const SizedBox(width: AppSpacing.m),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      l10n.todoFocusTodayCardTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelMedium?.copyWith(
                        fontSize: 12.5,
                        color: scheme.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    AnimatedRollingText(
                      TodoFocusFormat.durationSmart(l10n, today.seconds),
                      style: habitDigitsStyle(
                        theme.textTheme.headlineSmall,
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                        color: scheme.onSurface,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: l10n.todoFocusTodayCardSetup,
                onPressed: open,
                icon: FaIcon(
                  FontAwesomeIcons.sliders,
                  size: 17,
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(width: 2),
              TodoFocusTodayMainButton(
                idle: true,
                tooltip: l10n.todoFocusStart(settings.focusMinutes),
                onPressed: start,
              ),
            ],
          ),
          const SizedBox(height: 12),
          TodoFocusTodayFooter(
            done: state.completedInCycle.clamp(0, settings.longBreakEvery),
            every: settings.longBreakEvery,
            today: today,
          ),
        ],
      );
    } else {
      final fg = glass ? scheme.onSurface : scheme.onPrimaryContainer;
      final sub = fg.withValues(alpha: 0.82);
      final paused = run != null && run.paused;
      final status = _statusOf(l10n, state);
      final title = _titleOf(l10n, state);
      final endMeta = run == null || run.paused
          ? null
          : l10n.todoFocusEndsAt(
              DateFormat.Hm(l10n.localeName).format(run.endsAt),
            );
      final fraction = run == null
          ? 1.0
          : run.plannedSeconds <= 0
          ? 0.0
          : (run.elapsed(ref.read(todoNowProvider)()) / run.plannedSeconds)
                .clamp(0.0, 1.0);
      content = Column(
        key: const ValueKey<String>('active'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Row(
            children: <Widget>[
              HabitPulseDot(
                color: fg,
                size: 8,
                animate: run != null && !paused,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  status,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelLarge?.copyWith(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: fg,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: fg,
                      ),
                    ),
                    if (endMeta != null) ...<Widget>[
                      const SizedBox(height: 2),
                      Text(
                        endMeta,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: habitDigitsStyle(
                          theme.textTheme.bodySmall,
                          fontSize: 13,
                          color: sub,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (run != null) ...<Widget>[
                const SizedBox(width: 8),
                Tooltip(
                  message: paused ? l10n.todoFocusResume : l10n.todoFocusPause,
                  child: HabitPressable(
                    onTap: () => unawaited(togglePause()),
                    borderRadius: 24,
                    pressedRadius: 12,
                    backgroundColor: ExpressiveSurfaces.cardColor(scheme),
                    minHeight: 48,
                    minWidth: 48,
                    semanticLabel: paused
                        ? l10n.todoFocusResume
                        : l10n.todoFocusPause,
                    child: SizedBox.square(
                      dimension: 48,
                      child: Center(
                        child: FaIcon(
                          paused
                              ? FontAwesomeIcons.play
                              : FontAwesomeIcons.pause,
                          size: 16,
                          color: scheme.onPrimaryContainer,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
              const SizedBox(width: 8),
              Tooltip(
                message: l10n.todoFocusBackToPage,
                child: HabitPressable(
                  onTap: open,
                  borderRadius: 16,
                  pressedRadius: 12,
                  backgroundColor: scheme.primary,
                  minHeight: 48,
                  minWidth: 48,
                  semanticLabel: l10n.todoFocusBackToPage,
                  child: SizedBox.square(
                    dimension: 48,
                    child: Center(
                      child: FaIcon(
                        FontAwesomeIcons.upRightAndDownLeftFromCenter,
                        size: 15,
                        color: scheme.onPrimary,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          TodoFocusStaticWaveBar(
            fraction: fraction,
            activeColor: scheme.primary,
            trackColor: glass
                ? scheme.surfaceContainerHighest
                : ExpressiveSurfaces.cardColor(scheme),
          ),
        ],
      );
    }

    return InkWell(
      onTap: open,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 118),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
          child: AnimatedSwitcher(
            duration: switchDuration,
            switchInCurve: ExpressiveMotion.habitEffectsCurve,
            switchOutCurve: ExpressiveMotion.exit,
            child: content,
          ),
        ),
      ),
    );
  }

  static String _statusOf(AppLocalizations l10n, TodoFocusState state) =>
      switch (state.run) {
        null => l10n.todoFocusBannerEnded,
        final run when run.paused => l10n.todoFocusBannerPaused,
        final run when run.phase == TodoFocusPhase.longBreak =>
          l10n.todoFocusLongBreakRunning,
        final run when run.phase.isBreak => l10n.todoFocusShortBreakRunning,
        _ => l10n.todoFocusInProgress,
      };

  static String _titleOf(AppLocalizations l10n, TodoFocusState state) {
    final title = (state.run?.title ?? state.ended?.title ?? '').trim();
    return title.isEmpty ? l10n.todoFocusFreeSession : title;
  }
}
