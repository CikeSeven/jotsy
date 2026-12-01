// 个性化第 4 步 · 连接 AI 服务（仅开启 AI 助手时动态插入）。
//
// 两种视图：
// 1. 选择服务商：按国内 / 国际 / 本地 / 自定义分组列出 `aiProviderPresets`；
// 2. 配置服务商：填写自定义接口地址（仅自定义）与 API 密钥、外部打开获取密钥、
//    测试连接（调用真实 `AiService.listModels` 并展示读取到的模型数或错误原因）。

import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../core/services/ai/ai_provider_presets.dart';
import '../../../core/services/app_platform.dart';
import '../../../l10n/app_localizations.dart';
import '../../ai/sections/settings/ai_preset_sheet.dart';
import '../../ai/viewmodels/ai_labels.dart';
import '../../settings/widgets/external_link.dart';
import '../../widgets/expressive_button_group.dart';
import '../../widgets/expressive_loading_indicator.dart';
import '../../widgets/text_selection_menu/app_text_context_menu.dart';
import '../models/onboarding_state.dart';
import '../widgets/onboarding_common_widgets.dart';

/// 第 4 步 · 连接 AI 服务。
class OnboardingAiStep extends StatefulWidget {
  const OnboardingAiStep({
    super.key,
    required this.stepNumber,
    required this.group,
    required this.selectedPresetId,
    required this.url,
    required this.apiKey,
    required this.showKey,
    required this.status,
    required this.errorText,
    required this.loadedModelCount,
    required this.onGroupChanged,
    required this.onSelectPreset,
    required this.onChangePreset,
    required this.onUrlChanged,
    required this.onKeyChanged,
    required this.onToggleShowKey,
    required this.onTestConnection,
  });

  final int stepNumber;
  final AiPresetGroup group;
  final String? selectedPresetId;
  final String url;
  final String apiKey;
  final bool showKey;
  final OnboardingAiStatus status;
  final String errorText;
  final int loadedModelCount;
  final ValueChanged<AiPresetGroup> onGroupChanged;
  final ValueChanged<AiProviderPreset> onSelectPreset;
  final VoidCallback onChangePreset;
  final ValueChanged<String> onUrlChanged;
  final ValueChanged<String> onKeyChanged;
  final VoidCallback onToggleShowKey;
  final VoidCallback onTestConnection;

  @override
  State<OnboardingAiStep> createState() => _OnboardingAiStepState();
}

class _OnboardingAiStepState extends State<OnboardingAiStep> {
  late final TextEditingController _urlController = TextEditingController(
    text: widget.url,
  );
  late final TextEditingController _keyController = TextEditingController(
    text: widget.apiKey,
  );

  @override
  void didUpdateWidget(covariant OnboardingAiStep oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.url != _urlController.text) {
      _urlController.text = widget.url;
    }
    if (widget.apiKey != _keyController.text) {
      _keyController.text = widget.apiKey;
    }
  }

  @override
  void dispose() {
    _urlController.dispose();
    _keyController.dispose();
    super.dispose();
  }

  String _presetSubtitle(AppLocalizations l10n, AiProviderPreset preset) {
    if (preset.group == AiPresetGroup.local) return l10n.onboardingAiLocalSub;
    if (preset.group == AiPresetGroup.custom) return l10n.onboardingAiCustomSub;
    final uri = Uri.tryParse(preset.baseUrl);
    return uri?.host.isNotEmpty == true ? uri!.host : preset.baseUrl;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final selected = aiProviderPresetById(widget.selectedPresetId);

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 12, 24, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          OnboardingEyebrow(
            l10n.onboardingStepLabel(
              widget.stepNumber,
              l10n.settingsFeaturesAi,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            l10n.onboardingAiTitle,
            style: theme.textTheme.headlineMedium?.copyWith(
              fontSize: 28,
              height: 1.2,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            l10n.onboardingAiSubtitle,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontSize: 14.5,
              height: 1.55,
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 20),
          if (selected == null)
            _buildProviderPicker(context)
          else
            _buildProviderConfig(context, selected),
        ],
      ),
    );
  }

  Widget _buildProviderPicker(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final items = aiProviderPresets
        .where((AiProviderPreset p) => p.group == widget.group)
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        ExpressiveButtonGroup<AiPresetGroup>(
          minSegmentWidth: 72,
          segmentPadding: const EdgeInsets.symmetric(
            horizontal: 8,
            vertical: 10,
          ),
          selected: <AiPresetGroup>{widget.group},
          onSelectionChanged: (Set<AiPresetGroup> next) {
            final value = next.firstOrNull;
            if (value != null) widget.onGroupChanged(value);
          },
          segments: <ButtonSegment<AiPresetGroup>>[
            for (final g in AiPresetGroup.values)
              ButtonSegment<AiPresetGroup>(
                value: g,
                label: Text(aiPresetGroupLabel(l10n, g)),
              ),
          ],
        ),
        const SizedBox(height: 14),
        OnboardingCard(
          child: Column(
            children: <Widget>[
              for (var i = 0; i < items.length; i += 1) ...<Widget>[
                if (i > 0) const OnboardingRowDivider(),
                _PresetRow(
                  preset: items[i],
                  subtitle: _presetSubtitle(l10n, items[i]),
                  onTap: () => widget.onSelectPreset(items[i]),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        Text(
          l10n.onboardingAiPresetNote,
          style: theme.textTheme.bodySmall?.copyWith(
            height: 1.5,
            color: scheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }

  Widget _buildProviderConfig(BuildContext context, AiProviderPreset preset) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final label = aiPresetLabel(l10n, preset);
    final isCustom = preset.group == AiPresetGroup.custom;
    final isLocal = preset.group == AiPresetGroup.local;
    final editableUrl = isCustom || isLocal;
    final displayUrl = isCustom
        ? l10n.aiPresetGroupCustom
        : (isLocal && widget.url.trim().isNotEmpty
              ? widget.url.trim()
              : preset.baseUrl);
    final isTesting = widget.status == OnboardingAiStatus.testing;
    final testButtonLabel = switch (widget.status) {
      OnboardingAiStatus.testing => l10n.onboardingAiTesting,
      OnboardingAiStatus.ok => l10n.onboardingAiRetestAction,
      _ => l10n.onboardingAiTestAction,
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        OnboardingCard(
          padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
          child: Row(
            children: <Widget>[
              AiProviderMonogram(name: label, size: 46),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      displayUrl,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              TextButton(
                onPressed: isTesting ? null : widget.onChangePreset,
                child: Text(l10n.onboardingAiChangeProvider),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        OnboardingCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              if (editableUrl) ...<Widget>[
                Text(
                  l10n.aiProviderBaseUrl,
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _urlController,
                  keyboardType: TextInputType.url,
                  autocorrect: false,
                  contextMenuBuilder: appTextContextMenuBuilder,
                  onChanged: widget.onUrlChanged,
                  decoration: InputDecoration(
                    hintText: l10n.aiProviderBaseUrlHint,
                    filled: true,
                    fillColor: scheme.surfaceContainerLow,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
                const SizedBox(height: 14),
              ],
              Text(
                preset.needsKey
                    ? l10n.aiProviderApiKey
                    : l10n.aiProviderApiKeyOptional,
                style: theme.textTheme.labelMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _keyController,
                obscureText: !widget.showKey,
                autocorrect: false,
                enableSuggestions: false,
                contextMenuBuilder: appTextContextMenuBuilder,
                onChanged: widget.onKeyChanged,
                decoration: InputDecoration(
                  hintText: preset.needsKey
                      ? l10n.onboardingAiKeyHint
                      : l10n.onboardingAiKeyOptionalHint,
                  filled: true,
                  fillColor: scheme.surfaceContainerLow,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: BorderSide.none,
                  ),
                  suffixIcon: IconButton(
                    tooltip: widget.showKey
                        ? l10n.onboardingAiHideKey
                        : l10n.onboardingAiShowKey,
                    onPressed: widget.onToggleShowKey,
                    icon: FaIcon(
                      widget.showKey
                          ? FontAwesomeIcons.eyeSlash
                          : FontAwesomeIcons.eye,
                      size: 16,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: <Widget>[
                  Expanded(
                    child: Row(
                      children: <Widget>[
                        FaIcon(
                          FontAwesomeIcons.lock,
                          size: 12,
                          color: scheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            l10n.onboardingAiKeyLocalNote,
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontSize: 12,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (preset.keyUrl != null)
                    TextButton(
                      onPressed: () =>
                          openExternalLink(context, preset.keyUrl!),
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        minimumSize: const Size(0, 36),
                      ),
                      child: Text(l10n.aiProviderGetKey),
                    ),
                ],
              ),
              if (isLocal && AppPlatform.isMobile) ...<Widget>[
                const SizedBox(height: 8),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    l10n.aiProviderLocalHint,
                    style: theme.textTheme.bodySmall?.copyWith(
                      height: 1.5,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 14),
              OnboardingTonalButton(
                height: 48,
                label: testButtonLabel,
                leading: isTesting
                    ? const ExpressiveLoadingIndicator(size: 20)
                    : null,
                onPressed: isTesting ? null : widget.onTestConnection,
              ),
            ],
          ),
        ),
        if (widget.status == OnboardingAiStatus.ok) ...<Widget>[
          const SizedBox(height: 12),
          _StatusBanner(
            background: scheme.primaryContainer,
            foreground: scheme.onPrimaryContainer,
            icon: FontAwesomeIcons.circleCheck,
            title: l10n.onboardingAiConnectOkTitle,
            body: widget.loadedModelCount > 0
                ? l10n.onboardingAiConnectOkBody(widget.loadedModelCount)
                : l10n.onboardingAiConnectOkEmptyBody,
          ),
        ],
        if (widget.status == OnboardingAiStatus.fail) ...<Widget>[
          const SizedBox(height: 12),
          _StatusBanner(
            background: scheme.errorContainer,
            foreground: scheme.onErrorContainer,
            icon: FontAwesomeIcons.circleExclamation,
            title: l10n.onboardingAiConnectFailTitle,
            body: widget.errorText,
          ),
        ],
      ],
    );
  }
}

class _PresetRow extends StatelessWidget {
  const _PresetRow({
    required this.preset,
    required this.subtitle,
    required this.onTap,
  });

  final AiProviderPreset preset;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final name = aiPresetLabel(l10n, preset);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 14, 12),
        child: Row(
          children: <Widget>[
            AiProviderMonogram(name: name, size: 40),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            FaIcon(
              FontAwesomeIcons.angleRight,
              size: 16,
              color: scheme.onSurfaceVariant,
            ),
          ],
        ),
      ),
    );
  }
}

class _StatusBanner extends StatelessWidget {
  const _StatusBanner({
    required this.background,
    required this.foreground,
    required this.icon,
    required this.title,
    required this.body,
  });

  final Color background;
  final Color foreground;
  final FaIconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: FaIcon(icon, size: 17, color: foreground),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  title,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: foreground,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  body,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontSize: 13,
                    height: 1.5,
                    color: foreground,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
