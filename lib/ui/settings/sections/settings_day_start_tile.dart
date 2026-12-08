// 设置首页“通用”组里的“新的一天开始时间”行：行尾展示当前分界整点，
// 仅启用了某一项范围时在副标题注明范围，点击进入 `DayStartSettingsPage`。

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../pages/day_start_settings_page.dart';
import '../providers/app_features_provider.dart';
import '../providers/day_start_settings_provider.dart';
import '../widgets/settings_nav_tile.dart';

class SettingsDayStartTile extends ConsumerWidget {
  const SettingsDayStartTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final dayStart = ref.watch(dayStartSettingsProvider);
    final todosEnabled = ref.watch(
      appFeaturesProvider.select((features) => features.todos),
    );

    final hour = dayStart.normalizedHour;
    final diariesActive = dayStart.isCustom && dayStart.applyToDiaries;
    final todosActive =
        dayStart.isCustom && todosEnabled && dayStart.applyToTodos;

    final String value;
    String? subtitle;
    if (!dayStart.isCustom || (!diariesActive && !todosActive)) {
      value = '00:00';
    } else {
      value = '${hour.toString().padLeft(2, '0')}:00';
      if (todosEnabled && diariesActive != todosActive) {
        subtitle = diariesActive
            ? l10n.settingsDayStartTileSubtitleDiariesOnly
            : l10n.settingsDayStartTileSubtitleTodosOnly;
      }
    }

    return SettingsNavTile(
      icon: FontAwesomeIcons.moon,
      title: l10n.settingsDayStartTitle,
      subtitle: subtitle,
      value: value,
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (BuildContext context) => const DayStartSettingsPage(),
        ),
      ),
    );
  }
}
