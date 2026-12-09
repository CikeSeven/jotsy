import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:intl/intl.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../app/theme/app_spacing.dart';
import '../../../app/theme/expressive_motion.dart';
import '../../app_surface/widgets/app_glass_field.dart';
import '../../settings/providers/app_features_provider.dart';
import '../../widgets/container_transform/container_transform_source.dart';
import '../../widgets/list_item_presence.dart';
import '../controllers/todo_focus_controller.dart';
import '../controllers/todo_navigation.dart';

/// “今天”与“全部”以外视图顶上的专注胶囊（今天与全部视图由 `TodoFocusTodayCard` 显示状态）：
/// 在计时（或走完等下一步）时出现，写“专注中 · 15:30 结束”/“休息中 · …”/
/// “专注已暂停”/“时间到了”，点开从胶囊展开回到专注页。与专注卡一样**不走
/// 秒**：只写预计结束的时刻，它只在暂停、继续与加时时变，跟着状态重建即可，
/// 不另起计时器。没在计时或专注计时关着时收起（`medium`）。
class TodoFocusBanner extends ConsumerStatefulWidget {
  const TodoFocusBanner({super.key});

  /// 容器展开的来源标签。
  static const Object transitionTag = 'todo_focus_banner';

  @override
  ConsumerState<TodoFocusBanner> createState() => _TodoFocusBannerState();
}

class _TodoFocusBannerState extends ConsumerState<TodoFocusBanner> {
  /// 收起途中仍写最后一次的文字，不先变空。
  String _label = '';

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final enabled = ref.watch(
      appFeaturesProvider.select((features) => features.todoFocusEnabled),
    );
    final state = ref.watch(todoFocusProvider);
    final run = enabled ? state.run : null;
    final visible = enabled && !state.idle;
    final ended = visible && run == null;
    if (visible) {
      String endsAt() => l10n.todoFocusEndsAtCompact(
        DateFormat.Hm(l10n.localeName).format(run!.endsAt),
      );
      _label = switch (run) {
        null => l10n.todoFocusBannerEnded,
        final run when run.paused => l10n.todoFocusBannerPaused,
        final run when run.phase.isBreak => l10n.todoFocusBannerBreak(endsAt()),
        _ => l10n.todoFocusBannerRunning(endsAt()),
      };
    }

    final dotColor = run == null
        ? scheme.onPrimary
        : run.paused
        ? scheme.outline
        : run.phase.isBreak
        ? scheme.tertiary
        : scheme.primary;

    // 点按处的 context 在来源之内，才量得到这枚胶囊。
    Widget button(BuildContext inner) {
      void open() => unawaited(
        openTodoFocusPage(
          inner,
          origin: ContainerTransformSource.capture(inner),
        ),
      );
      final own = FilledButton.styleFrom(
        textStyle: theme.textTheme.labelLarge?.copyWith(
          fontWeight: FontWeight.w600,
          fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
        ),
      );
      return ended
          ? FilledButton.icon(
              style: own,
              onPressed: open,
              icon: const FaIcon(FontAwesomeIcons.bell, size: 13),
              label: Text(_label),
            )
          : FilledButton.tonalIcon(
              style: AppGlassField.tonalButtonStyle(context)?.merge(own) ?? own,
              onPressed: visible ? open : null,
              icon: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                      color: dotColor,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 7),
                  const FaIcon(FontAwesomeIcons.stopwatch, size: 13),
                ],
              ),
              label: Text(_label),
            );
    }

    return ListItemPresence(
      visible: visible,
      appearing: visible,
      duration: ExpressiveMotion.duration(context, ExpressiveMotion.medium),
      child: Padding(
        padding: const EdgeInsets.only(bottom: AppSpacing.s),
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: ContainerTransformSource(
            tag: TodoFocusBanner.transitionTag,
            // 胶囊：圆角为高度（40dp）的一半。
            borderRadius: 20,
            child: Builder(builder: button),
          ),
        ),
      ),
    );
  }
}
