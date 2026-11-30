// 设置 → AI 助手 → 记忆 → 记忆选项（[AiMemoryOptionsPage]）。
//
// 全部记忆细粒度选项按语义分两组：使用与写入、整理与进阶（含 D3 后台自动整理、
// 统计规律发现、敏感主题与常驻快照字数上限）。所有开关即时写入 `AiMemoryOptions`。

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../l10n/app_localizations.dart';
import '../../../settings/widgets/settings_card_group.dart';
import '../../../settings/widgets/settings_option_tiles.dart';
import '../../models/ai_memory_options.dart';
import '../../providers/ai_providers.dart';
import '../../widgets/ai_page_scaffold.dart';

class AiMemoryOptionsPage extends ConsumerStatefulWidget {
  const AiMemoryOptionsPage({super.key});

  @override
  ConsumerState<AiMemoryOptionsPage> createState() =>
      _AiMemoryOptionsPageState();
}

class _AiMemoryOptionsPageState extends ConsumerState<AiMemoryOptionsPage> {
  double? _draggingBudget;

  void _update(AiMemoryOptions Function(AiMemoryOptions current) change) {
    updateAiPreferences(ref, (p) => p.copyWith(memory: change(p.memory)));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final opts = ref.watch(aiPreferencesProvider).memory;
    final choices = AiMemoryOptions.snapshotBudgetChoices;
    final index = choices
        .indexOf(opts.snapshotBudget)
        .clamp(0, choices.length - 1);

    return AiPageScaffold(
      title: l10n.aiMemoryOptionsTitle,
      children: <Widget>[
        SettingsCardGroup(
          children: <Widget>[
            SettingsSwitchTile(
              title: l10n.aiMemoryOptUseInChat,
              subtitle: l10n.aiMemoryOptUseInChatSub,
              value: opts.useInChat,
              onChanged: (bool v) => _update((o) => o.copyWith(useInChat: v)),
            ),
            SettingsSwitchTile(
              title: l10n.aiMemoryOptUseInFeatures,
              subtitle: l10n.aiMemoryOptUseInFeaturesSub,
              value: opts.useInFeatures,
              onChanged: (bool v) =>
                  _update((o) => o.copyWith(useInFeatures: v)),
            ),
            SettingsSwitchTile(
              title: l10n.aiMemoryOptAllowAiWrites,
              subtitle: l10n.aiMemoryOptAllowAiWritesSub,
              value: opts.allowAiWrites,
              onChanged: (bool v) =>
                  _update((o) => o.copyWith(allowAiWrites: v)),
            ),
            SettingsSwitchTile(
              title: l10n.aiMemoryOptAutoConfirm,
              subtitle: l10n.aiMemoryOptAutoConfirmSub,
              value: opts.autoConfirmInferred,
              onChanged: (bool v) =>
                  _update((o) => o.copyWith(autoConfirmInferred: v)),
            ),
          ],
        ),
        const SizedBox(height: 16),
        SettingsCardGroup(
          children: <Widget>[
            SettingsSwitchTile(
              title: l10n.aiMemoryOptLearnDiaries,
              subtitle: l10n.aiMemoryOptLearnDiariesSub,
              value: opts.learnFromDiaries,
              onChanged: (bool v) =>
                  _update((o) => o.copyWith(learnFromDiaries: v)),
            ),
            SettingsSwitchTile(
              title: l10n.aiMemoryOptAutoConsolidate,
              subtitle: l10n.aiMemoryOptAutoConsolidateSub,
              value: opts.autoConsolidate,
              onChanged: (bool v) =>
                  _update((o) => o.copyWith(autoConsolidate: v)),
            ),
            SettingsSwitchTile(
              title: l10n.aiMemoryOptPatterns,
              subtitle: l10n.aiMemoryOptPatternsSub,
              value: opts.patterns,
              onChanged: (bool v) => _update((o) => o.copyWith(patterns: v)),
            ),
            SettingsSwitchTile(
              title: l10n.aiMemoryOptSensitive,
              subtitle: l10n.aiMemoryOptSensitiveSub,
              value: opts.sensitiveTopics,
              onChanged: (bool v) =>
                  _update((o) => o.copyWith(sensitiveTopics: v)),
            ),
            SettingsSliderTile(
              title: l10n.aiMemoryOptSnapshotBudget,
              subtitle: l10n.aiMemoryOptSnapshotBudgetSub,
              value: _draggingBudget ?? index.toDouble(),
              min: 0,
              max: (choices.length - 1).toDouble(),
              divisions: choices.length - 1,
              valueLabel: (double v) => l10n.aiMemoryWords(
                choices[v.round().clamp(0, choices.length - 1)],
              ),
              onChanged: (double v) => setState(() => _draggingBudget = v),
              onChangeEnd: (double v) {
                setState(() => _draggingBudget = null);
                _update(
                  (o) => o.copyWith(
                    snapshotBudget:
                        choices[v.round().clamp(0, choices.length - 1)],
                  ),
                );
              },
            ),
          ],
        ),
      ],
    );
  }
}
