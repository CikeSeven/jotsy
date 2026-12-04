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
import '../../../core/services/todo_reminders/todo_focus_format.dart';
import 'todo_focus_shape_box.dart';
import 'todo_focus_today_parts.dart';

/// “今天”视图里的专注卡：把专注从详情“更多”里拿到外面来。
///
/// - 没在计时：今天专注了多久（逐位滚动）、调节键与开始键；开始键按设置的
///   时长、不关联待办开始一段；调节键与点卡片打开专注页的准备状态（选时长、
///   关联待办或计时打卡）；
/// - 计时中 / 暂停 / 休息 / 走完：写此刻的状态、专注的是什么与预计结束的
///   时刻，**不在待办页走秒**（计时只在专注页里看），开始键原地形变成
///   “回到专注”；
/// - 底部一行是本组番茄的进度豆（满一组长休）与“今天几段 · 连续几天”。
///
/// 打开专注页都从这张卡片展开成整页（[ContainerTransformSource]，标签
/// [transitionTag]），返回时缩回来。专注计时关着时整块不占位。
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
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xs),
      child: ContainerTransformSource(
        tag: transitionTag,
        borderRadius: AppRadii.card,
        // 卡片内容的 context 在来源之内，点按时才量得到这张卡片。
        child: const AppCardSurface(shadow: false, child: _Body()),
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

    final (FaIconData badgeIcon, TodoFocusShape badgeShape) = switch (run) {
      null when idle => (FontAwesomeIcons.stopwatch, TodoFocusShape.sunny),
      null => (FontAwesomeIcons.solidBell, TodoFocusShape.burst),
      final run when run.paused => (
        FontAwesomeIcons.pause,
        TodoFocusShape.squircle,
      ),
      final run when run.phase.isBreak => (
        FontAwesomeIcons.mugHot,
        TodoFocusShape.flower,
      ),
      _ => (FontAwesomeIcons.stopwatch, TodoFocusShape.cookie9),
    };

    final Widget text = idle
        ? _Lines(
            key: const ValueKey<String>('idle'),
            label: l10n.todoFocusTodayCardTitle,
            labelColor: scheme.onSurfaceVariant,
            value: AnimatedRollingText(
              TodoFocusFormat.durationSmart(l10n, today.seconds),
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w700,
                fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
              ),
            ),
          )
        : _Lines(
            key: const ValueKey<String>('active'),
            label: _statusOf(l10n, state),
            labelColor: scheme.primary,
            value: Text(
              _titleOf(l10n, state),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            meta: run == null || run.paused
                ? null
                : l10n.todoFocusEndsAt(
                    DateFormat.Hm(l10n.localeName).format(run.endsAt),
                  ),
          );

    final switchDuration = ExpressiveMotion.duration(
      context,
      ExpressiveMotion.medium,
    );
    return InkWell(
      onTap: open,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.l,
          AppSpacing.m,
          AppSpacing.m,
          AppSpacing.m,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                TodoFocusShapeBox(
                  shape: badgeShape,
                  color: idle
                      ? scheme.tertiaryContainer
                      : scheme.primaryContainer,
                  size: 44,
                  child: AnimatedSwitcher(
                    duration: switchDuration,
                    switchInCurve: ExpressiveMotion.effects,
                    switchOutCurve: ExpressiveMotion.exit,
                    child: FaIcon(
                      badgeIcon,
                      key: ValueKey<FaIconData>(badgeIcon),
                      size: 17,
                      color: idle
                          ? scheme.onTertiaryContainer
                          : scheme.onPrimaryContainer,
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.m),
                Expanded(
                  child: AnimatedSwitcher(
                    duration: switchDuration,
                    switchInCurve: ExpressiveMotion.effects,
                    switchOutCurve: ExpressiveMotion.exit,
                    layoutBuilder: (Widget? current, List<Widget> previous) =>
                        Stack(
                          alignment: AlignmentDirectional.centerStart,
                          children: <Widget>[...previous, ?current],
                        ),
                    child: text,
                  ),
                ),
                if (idle)
                  IconButton(
                    tooltip: l10n.todoFocusTodayCardSetup,
                    onPressed: open,
                    icon: FaIcon(
                      FontAwesomeIcons.sliders,
                      size: 17,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                const SizedBox(width: AppSpacing.xs),
                TodoFocusTodayMainButton(
                  idle: idle,
                  tooltip: idle
                      ? l10n.todoFocusStart(settings.focusMinutes)
                      : l10n.todoFocusBackToPage,
                  onPressed: idle ? start : open,
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.s),
            TodoFocusTodayFooter(
              done: state.completedInCycle.clamp(0, settings.longBreakEvery),
              every: settings.longBreakEvery,
              today: today,
            ),
          ],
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

/// 卡片中间的两三行字：小标签、主值与一行说明。
class _Lines extends StatelessWidget {
  const _Lines({
    super.key,
    required this.label,
    required this.labelColor,
    required this.value,
    this.meta,
  });

  final String label;
  final Color labelColor;
  final Widget value;
  final String? meta;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.labelMedium?.copyWith(
            color: labelColor,
            fontWeight: FontWeight.w600,
          ),
        ),
        value,
        if (meta != null)
          Text(
            meta!,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
            ),
          ),
      ],
    );
  }
}
