import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../core/services/home_widgets/home_widget_content.dart';
import '../../../l10n/app_localizations.dart';
import '../../ai/providers/ai_providers.dart';
import '../../settings/providers/app_features_provider.dart';
import '../../widgets/desktop_horizontal_scroll.dart';
import '../viewmodels/home_widget_native_config.dart';
import '../widgets/home_widget_kind_labels.dart';

/// 组件库里的「单键快捷」横向条带：点按立刻把对应动作固定为 1×1 单键小组件，
/// 长按进入单键快捷工作室微调样式或目标日记本。
class HomeWidgetQuickShortcutStrip extends ConsumerWidget {
  const HomeWidgetQuickShortcutStrip({
    super.key,
    required this.onPin,
    required this.onCustomize,
  });

  final ValueChanged<QuickCaptureAction> onPin;
  final ValueChanged<QuickCaptureAction> onCustomize;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final features = ref.watch(appFeaturesProvider);
    final aiAvailable = ref.watch(aiHubAvailableProvider);
    final actions = <QuickCaptureAction>[
      for (final action in QuickCaptureAction.values)
        if (quickCaptureActionAvailable(
          action,
          features,
          aiHubAvailable: aiAvailable,
        ))
          action,
    ];
    if (actions.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 10),
          child: Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              Text(
                l10n.homeWidgetsQuickShortcutsTitle,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                l10n.homeWidgetsQuickShortcutsHint,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        SizedBox(
          height: 108,
          child: DesktopHorizontalScroll(
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: actions.length,
              separatorBuilder: (_, _) => const SizedBox(width: 10),
              itemBuilder: (BuildContext context, int index) {
                final action = actions[index];
                return _ShortcutTile(
                  action: action,
                  onTap: () => onPin(action),
                  onLongPress: () => onCustomize(action),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

class _ShortcutTile extends StatelessWidget {
  const _ShortcutTile({
    required this.action,
    required this.onTap,
    required this.onLongPress,
  });

  final QuickCaptureAction action;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final (Color bg, Color fg) = _actionColors(scheme, action);
    final isCircle =
        action == QuickCaptureAction.calendar ||
        action == QuickCaptureAction.search ||
        action == QuickCaptureAction.ai;

    return Material(
      color: scheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: SizedBox(
          width: 84,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                Container(
                  width: 52,
                  height: 52,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: bg,
                    shape: isCircle ? BoxShape.circle : BoxShape.rectangle,
                    borderRadius: isCircle ? null : BorderRadius.circular(18),
                  ),
                  child: FaIcon(
                    quickCaptureActionIcon(action),
                    size: 18,
                    color: fg,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  quickCaptureActionName(l10n, action),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurface,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

(Color, Color) _actionColors(ColorScheme scheme, QuickCaptureAction action) =>
    switch (action) {
      QuickCaptureAction.write => (scheme.primary, scheme.onPrimary),
      QuickCaptureAction.camera ||
      QuickCaptureAction.focus ||
      QuickCaptureAction.ai => (
        scheme.tertiaryContainer,
        scheme.onTertiaryContainer,
      ),
      QuickCaptureAction.voice || QuickCaptureAction.mindMap => (
        scheme.secondaryContainer,
        scheme.onSecondaryContainer,
      ),
      QuickCaptureAction.browse || QuickCaptureAction.habit => (
        scheme.primaryContainer,
        scheme.onPrimaryContainer,
      ),
      QuickCaptureAction.todo ||
      QuickCaptureAction.calendar ||
      QuickCaptureAction.search => (
        scheme.surfaceContainerHighest,
        scheme.onSurface,
      ),
    };
