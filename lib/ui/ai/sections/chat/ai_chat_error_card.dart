// 对话页错误卡片与步数用完提示卡（见设计稿 08）：
//
// - [AiChatErrorCard]：低透明 `errorContainer` 18 圆角卡，含图标、简短加粗标题、
//   详细说明，底部左侧为高对比“重试”胶囊与可选“去设置”，右侧内联展开“查看详情”
//   技术报文；卡片下方在有其他可用模型时提供一键“改用某模型重试”快捷恢复行。
// - [AiStepsExhaustedCard]：18 圆角柔和卡片，带提示图标、说明与色调“继续”胶囊。

import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../../app/theme/expressive_motion.dart';
import '../../../../core/services/ai/ai_provider_config.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../app_surface/widgets/app_glass_field.dart';
import '../../../widgets/text_selection_menu/app_text_context_menu.dart';
import '../../pages/settings/ai_settings_page.dart';
import '../../viewmodels/ai_labels.dart';

class AiChatErrorCard extends StatefulWidget {
  const AiChatErrorCard({
    super.key,
    required this.error,
    this.onRetry,
    this.alternateModel,
    this.onRetryWithModel,
  });

  final Object error;
  final VoidCallback? onRetry;

  /// 配置了多个模型时推荐的备选模型（一键切换并重试）。
  final AiResolvedModel? alternateModel;
  final ValueChanged<AiResolvedModel>? onRetryWithModel;

  @override
  State<AiChatErrorCard> createState() => _AiChatErrorCardState();
}

class _AiChatErrorCardState extends State<AiChatErrorCard> {
  bool _showDetails = false;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isLight = theme.brightness == Brightness.light;
    final detail = aiErrorDetail(widget.error);
    final needsSettings = aiErrorNeedsSettings(widget.error);
    final retryBg = isLight
        ? colors.surfaceContainerLowest
        : colors.surfaceContainerHigh;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Material(
          color: colors.errorContainer.withValues(alpha: 0.48),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: BorderSide(
              color: colors.error.withValues(alpha: 0.28),
              width: 0.9,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: FaIcon(
                        FontAwesomeIcons.triangleExclamation,
                        size: 16,
                        color: colors.error,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            aiFailureTitle(l10n, widget.error),
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w700,
                              color: colors.onErrorContainer,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            aiErrorMessage(l10n, widget.error),
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontSize: 13,
                              height: 1.48,
                              color: colors.onErrorContainer.withValues(
                                alpha: 0.88,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 6,
                  children: <Widget>[
                    if (widget.onRetry != null || needsSettings)
                      Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 6,
                        runSpacing: 6,
                        children: <Widget>[
                          if (widget.onRetry != null)
                            FilledButton.icon(
                              style: FilledButton.styleFrom(
                                backgroundColor: retryBg,
                                foregroundColor: colors.onSurface,
                                elevation: 0,
                                visualDensity: VisualDensity.compact,
                                shape: const StadiumBorder(),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 8,
                                ),
                                textStyle: theme.textTheme.labelMedium
                                    ?.copyWith(fontWeight: FontWeight.w600),
                              ),
                              onPressed: widget.onRetry,
                              icon: const FaIcon(
                                FontAwesomeIcons.rotateRight,
                                size: 12,
                              ),
                              label: Text(l10n.commonRetry),
                            ),
                          if (needsSettings)
                            TextButton(
                              style: TextButton.styleFrom(
                                foregroundColor: colors.onErrorContainer,
                                visualDensity: VisualDensity.compact,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 6,
                                ),
                                textStyle: theme.textTheme.labelMedium
                                    ?.copyWith(fontWeight: FontWeight.w600),
                              ),
                              onPressed: () => Navigator.of(context).push<void>(
                                MaterialPageRoute<void>(
                                  builder: (BuildContext context) =>
                                      const AiSettingsPage(),
                                ),
                              ),
                              child: Text(l10n.aiErrorOpenSettings),
                            ),
                        ],
                      ),
                    if (detail != null)
                      TextButton.icon(
                        style: TextButton.styleFrom(
                          foregroundColor: colors.onErrorContainer.withValues(
                            alpha: 0.82,
                          ),
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 6,
                          ),
                          textStyle: theme.textTheme.labelMedium?.copyWith(
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        onPressed: () =>
                            setState(() => _showDetails = !_showDetails),
                        iconAlignment: IconAlignment.end,
                        icon: AnimatedRotation(
                          turns: _showDetails ? 0.5 : 0,
                          duration: ExpressiveMotion.duration(
                            context,
                            ExpressiveMotion.fast,
                          ),
                          child: const FaIcon(
                            FontAwesomeIcons.angleDown,
                            size: 11,
                          ),
                        ),
                        label: Text(l10n.aiErrorDetails),
                      ),
                  ],
                ),
                if (detail != null)
                  AnimatedSize(
                    duration: ExpressiveMotion.durationNonZero(
                      context,
                      ExpressiveMotion.medium,
                    ),
                    curve: ExpressiveMotion.effects,
                    alignment: Alignment.topLeft,
                    child: !_showDetails
                        ? const SizedBox(width: double.infinity)
                        : Container(
                            margin: const EdgeInsets.only(top: 10),
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: retryBg.withValues(alpha: 0.8),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: AppSelectionArea(
                              child: Text(
                                detail,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  fontFamily: 'monospace',
                                  fontSize: 12,
                                  height: 1.45,
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ),
                  ),
              ],
            ),
          ),
        ),
        if ((widget.alternateModel, widget.onRetryWithModel) case (
          final alt?,
          final retryWith?,
        ))
          Padding(
            padding: const EdgeInsets.only(top: 8, left: 4),
            child: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                Text(
                  l10n.aiChatRetryWithModelPrefix,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
                InkWell(
                  borderRadius: BorderRadius.circular(6),
                  onTap: () => retryWith(alt),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 2,
                      vertical: 2,
                    ),
                    child: Text(
                      l10n.aiChatRetryWithModelAction(alt.model.label),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// 智能体步数用完时的提示与“继续”动作卡（见设计稿 08）。
class AiStepsExhaustedCard extends StatelessWidget {
  const AiStepsExhaustedCard({
    super.key,
    required this.message,
    this.onContinue,
  });

  final String message;
  final VoidCallback? onContinue;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final glass = AppGlassField.of(context);
    return Material(
      color: glass?.fill ?? colors.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side:
            glass?.border ??
            BorderSide(
              color: colors.outlineVariant.withValues(alpha: 0.5),
              width: 0.8,
            ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 11, 12, 11),
        child: Row(
          children: <Widget>[
            FaIcon(
              FontAwesomeIcons.circleInfo,
              size: 15,
              color: colors.primary,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                message,
                style: theme.textTheme.bodySmall?.copyWith(
                  fontSize: 13,
                  height: 1.45,
                  color: colors.onSurfaceVariant,
                ),
              ),
            ),
            if (onContinue != null) ...<Widget>[
              const SizedBox(width: 10),
              FilledButton.tonal(
                style:
                    (AppGlassField.tonalButtonStyle(context) ??
                            FilledButton.styleFrom())
                        .copyWith(
                          visualDensity: VisualDensity.compact,
                          shape: const WidgetStatePropertyAll<OutlinedBorder>(
                            StadiumBorder(),
                          ),
                          padding: const WidgetStatePropertyAll<EdgeInsets>(
                            EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                          ),
                          textStyle: WidgetStatePropertyAll<TextStyle?>(
                            theme.textTheme.labelMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                onPressed: onContinue,
                child: Text(l10n.commonContinue),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
