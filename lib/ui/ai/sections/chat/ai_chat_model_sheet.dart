// “模型与思考”底部面板（重设计版，见设计稿 05）：
//
// - 顶栏标题 + 说明副标题（“只对这段对话生效，新对话会沿用最近的选择。”）；
// - 思考强度：五段 `ExpressiveButtonGroup`（自动 / 关 / 低 / 中 / 高）+ 灯泡说明行；
// - 模型列表：按服务商分组，每组带 20dp 首字母圆标与名称，每行展示模型名、默认徽章、
//   能力标签（工具 / 不支持工具、看图、思考）与圆环单选指示器，选中行 `primaryContainer` 轻底；
// - 固定底栏：左侧“管理服务商”（跳转 `AiProvidersPage`）、右侧“完成”主色胶囊按钮。

import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../../core/services/ai/ai_models.dart';
import '../../../../core/services/ai/ai_provider_config.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../widgets/app_modal/app_modal_bottom_sheet.dart';
import '../../../widgets/expressive_button_group.dart';
import '../../models/ai_conversation_options.dart';
import '../../pages/settings/ai_providers_page.dart';
import '../../viewmodels/ai_labels.dart';
import '../settings/ai_preset_sheet.dart';

/// 面板里思考强度的一档（自动没有对应的 [AiThinkingLevel]）。
enum _Level { auto, off, low, medium, high }

_Level _levelOf(AiThinkingLevel? level) => switch (level) {
  null => _Level.auto,
  AiThinkingLevel.off => _Level.off,
  AiThinkingLevel.low => _Level.low,
  AiThinkingLevel.medium => _Level.medium,
  AiThinkingLevel.high => _Level.high,
};

AiThinkingLevel? _thinkingOf(_Level level) => switch (level) {
  _Level.auto => null,
  _Level.off => AiThinkingLevel.off,
  _Level.low => AiThinkingLevel.low,
  _Level.medium => AiThinkingLevel.medium,
  _Level.high => AiThinkingLevel.high,
};

Future<void> showAiChatModelSheet(
  BuildContext context, {
  required List<AiResolvedModel> models,
  required AiResolvedModel? defaultModel,
  required AiConversationOptions options,
  required ValueChanged<AiConversationOptions> onChanged,
  VoidCallback? onManageProviders,
}) {
  return showAppModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    constraints: const BoxConstraints(maxWidth: 640),
    builder: (BuildContext sheetContext) => _ModelSheet(
      models: models,
      defaultModel: defaultModel,
      initial: options,
      onChanged: onChanged,
      onManageProviders: onManageProviders,
    ),
  );
}

class _ModelSheet extends StatefulWidget {
  const _ModelSheet({
    required this.models,
    required this.defaultModel,
    required this.initial,
    required this.onChanged,
    this.onManageProviders,
  });

  final List<AiResolvedModel> models;
  final AiResolvedModel? defaultModel;
  final AiConversationOptions initial;
  final ValueChanged<AiConversationOptions> onChanged;
  final VoidCallback? onManageProviders;

  @override
  State<_ModelSheet> createState() => _ModelSheetState();
}

class _ModelSheetState extends State<_ModelSheet> {
  late AiConversationOptions _options = widget.initial;

  void _apply(AiConversationOptions value) {
    setState(() => _options = value);
    widget.onChanged(value);
  }

  List<(AiProviderConfig, List<AiResolvedModel>)> _groupByProvider() {
    final map = <String, (AiProviderConfig, List<AiResolvedModel>)>{};
    for (final model in widget.models) {
      final entry = map.putIfAbsent(
        model.provider.id,
        () => (model.provider, <AiResolvedModel>[]),
      );
      entry.$2.add(model);
    }
    return map.values.toList(growable: false);
  }

  void _openProviders(BuildContext context) {
    final navigator = Navigator.of(context);
    navigator.pop();
    if (widget.onManageProviders case final callback?) {
      callback();
      return;
    }
    navigator.push<void>(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => const AiProvidersPage(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final current = _options.model;
    AiResolvedModel? effective = widget.defaultModel;
    for (final model in widget.models) {
      if (model.ref == current) effective = model;
    }
    final canThink = effective?.model.reasoning ?? true;
    final level = _levelOf(_options.thinking);
    final hint = !canThink
        ? l10n.aiThinkingDisabled
        : switch (level) {
            _Level.auto => l10n.aiThinkingAutoHint,
            _Level.off => l10n.aiThinkingOffHint,
            _Level.low => l10n.aiThinkingLowHint,
            _Level.medium => l10n.aiThinkingMediumHint,
            _Level.high => l10n.aiThinkingHighHint,
          };
    final sectionStyle = theme.textTheme.labelLarge?.copyWith(
      fontSize: 13,
      fontWeight: FontWeight.w600,
      color: colors.onSurfaceVariant,
    );
    final groups = _groupByProvider();

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.85,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  l10n.aiChatModelSheetTitle,
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  l10n.aiChatModelSheetSubtitle,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontSize: 13,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(24, 4, 24, 12),
              children: <Widget>[
                Text(l10n.aiChatThinking, style: sectionStyle),
                const SizedBox(height: 10),
                ExpressiveButtonGroup<_Level>(
                  minSegmentWidth: 52,
                  segments: <ButtonSegment<_Level>>[
                    for (final value in _Level.values)
                      ButtonSegment<_Level>(
                        value: value,
                        label: Text(
                          aiThinkingLevelLabel(l10n, _thinkingOf(value)),
                          maxLines: 1,
                        ),
                        enabled: canThink,
                      ),
                  ],
                  selected: <_Level>{level},
                  onSelectionChanged: canThink
                      ? (Set<_Level> picked) => _apply(
                          _options.withThinking(_thinkingOf(picked.single)),
                        )
                      : null,
                ),
                const SizedBox(height: 10),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: FaIcon(
                        FontAwesomeIcons.lightbulb,
                        size: 12,
                        color: colors.primary,
                      ),
                    ),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        hint,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                          height: 1.4,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                Text(l10n.aiChatModel, style: sectionStyle),
                const SizedBox(height: 10),
                for (final (provider, providerModels) in groups) ...<Widget>[
                  Padding(
                    padding: const EdgeInsets.only(top: 6, bottom: 6),
                    child: Row(
                      children: <Widget>[
                        AiProviderMonogram(name: provider.name, size: 20),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            provider.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelMedium?.copyWith(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  for (final model in providerModels)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: _ModelRow(
                        model: model,
                        isDefault: model.ref == widget.defaultModel?.ref,
                        selected: effective?.ref == model.ref,
                        onTap: () {
                          final nextRef = model.ref == widget.defaultModel?.ref
                              ? null
                              : model.ref;
                          _apply(_options.withModel(nextRef));
                        },
                      ),
                    ),
                ],
              ],
            ),
          ),
          Divider(
            height: 1,
            color: colors.outlineVariant.withValues(alpha: 0.45),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 20, 12),
              child: Row(
                children: <Widget>[
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      foregroundColor: colors.onSurfaceVariant,
                      textStyle: theme.textTheme.labelLarge?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    onPressed: () => _openProviders(context),
                    icon: const FaIcon(FontAwesomeIcons.sliders, size: 13),
                    label: Text(l10n.aiChatManageProviders),
                  ),
                  const Spacer(),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      shape: const StadiumBorder(),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 22,
                        vertical: 10,
                      ),
                      textStyle: theme.textTheme.labelLarge?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    onPressed: () => Navigator.of(context).pop(),
                    child: Text(l10n.aiChatSheetDone),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ModelRow extends StatelessWidget {
  const _ModelRow({
    required this.model,
    required this.isDefault,
    required this.selected,
    required this.onTap,
  });

  final AiResolvedModel model;
  final bool isDefault;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final config = model.model;
    return Material(
      color: selected
          ? colors.primaryContainer.withValues(alpha: 0.38)
          : colors.surfaceContainerLow,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Flexible(
                            child: Text(
                              config.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodyLarge?.copyWith(
                                fontSize: 15,
                                fontWeight: selected
                                    ? FontWeight.w700
                                    : FontWeight.w600,
                              ),
                            ),
                          ),
                          if (isDefault) ...<Widget>[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: colors.primaryContainer,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                l10n.aiModelDefaultBadge,
                                style: theme.textTheme.labelSmall?.copyWith(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: colors.onPrimaryContainer,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 5),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: <Widget>[
                          _CapChip(
                            label: config.tools
                                ? l10n.aiModelTools
                                : l10n.aiModelNoToolsBadge,
                            muted: !config.tools,
                          ),
                          if (config.supportsVision)
                            _CapChip(label: l10n.aiModelVision),
                          if (config.reasoning)
                            _CapChip(label: l10n.aiModelReasoning),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                _RadioCircle(selected: selected),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CapChip extends StatelessWidget {
  const _CapChip({required this.label, this.muted = false});

  final String label;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: muted
            ? colors.surfaceContainerHighest.withValues(alpha: 0.5)
            : colors.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: theme.textTheme.labelSmall?.copyWith(
          fontSize: 11,
          color: muted
              ? colors.onSurfaceVariant.withValues(alpha: 0.65)
              : colors.onSurfaceVariant,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }
}

class _RadioCircle extends StatelessWidget {
  const _RadioCircle({required this.selected});

  final bool selected;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      width: 20,
      height: 20,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: selected ? colors.primary : colors.outline,
          width: selected ? 2 : 1.5,
        ),
      ),
      child: selected
          ? Center(
              child: Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  color: colors.primary,
                  shape: BoxShape.circle,
                ),
              ),
            )
          : null,
    );
  }
}
