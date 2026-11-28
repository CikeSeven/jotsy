import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/home_widgets/home_widget_content.dart';
import '../../../l10n/app_localizations.dart';
import '../../settings/providers/app_features_provider.dart';
import '../../settings/widgets/settings_card_group.dart';
import '../../settings/widgets/settings_option_tiles.dart';
import 'home_widget_almanac_mode_group.dart';
import 'home_widget_privacy_note.dart';

/// 今日速览的内容选项：农历与节气、各便当格开关（受功能开关门控）。
class HomeWidgetGlanceOptions extends ConsumerWidget {
  const HomeWidgetGlanceOptions({
    super.key,
    required this.content,
    required this.onChanged,
  });

  final GlanceContent content;
  final ValueChanged<GlanceContent> onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final features = ref.watch(appFeaturesProvider);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: <Widget>[
        SettingsCardGroup(
          children: <Widget>[
            SettingsChoiceTile(
              title: l10n.homeWidgetTodayLunar,
              child: HomeWidgetAlmanacModeGroup(
                value: content.lunar,
                onChanged: (HomeWidgetAlmanacMode mode) =>
                    onChanged(content.copyWith(lunar: mode)),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        SettingsCardGroup(
          children: <Widget>[
            if (features.explore)
              SettingsSwitchTile(
                title: l10n.homeWidgetGlanceShowStreak,
                value: content.showStreak,
                onChanged: (bool value) =>
                    onChanged(content.copyWith(showStreak: value)),
              ),
            if (features.todos)
              SettingsSwitchTile(
                title: l10n.homeWidgetTodayShowTodos,
                value: content.showTodos,
                onChanged: (bool value) =>
                    onChanged(content.copyWith(showTodos: value)),
              ),
            SettingsSwitchTile(
              title: l10n.homeWidgetTodayMood,
              value: content.showMood,
              onChanged: (bool value) =>
                  onChanged(content.copyWith(showMood: value)),
            ),
            if (features.anniversariesEnabled)
              SettingsSwitchTile(
                title: l10n.homeWidgetGlanceShowAnniversary,
                value: content.showAnniversary,
                onChanged: (bool value) =>
                    onChanged(content.copyWith(showAnniversary: value)),
              ),
            SettingsSwitchTile(
              title: l10n.homeWidgetGlanceShowOnThisDay,
              value: content.showOnThisDay,
              onChanged: (bool value) =>
                  onChanged(content.copyWith(showOnThisDay: value)),
            ),
          ],
        ),
        if (content.showOnThisDay) const HomeWidgetPrivacyNote(),
      ],
    );
  }
}
