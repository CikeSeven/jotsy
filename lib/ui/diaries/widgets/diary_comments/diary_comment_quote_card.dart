import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../../core/database/app_database.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../app_surface/widgets/app_glass_field.dart';

/// 留言时间线中的「引用原文」卡片：位于时间戳之下、留言正文之上。
///
/// 视觉设计：半透明柔和表面 + 左侧 3dp 主色竖条 + 轻盈引号与最多 3 行摘录 +
/// 尾部圆润回跳指示标；当原正文被删改而无法重定位（[anchored] 为 false）时，
/// 竖条与标签降为次要灰阶并显示「原文已变动」，仍完整保留当时摘录。
class DiaryCommentQuoteCard extends StatelessWidget {
  const DiaryCommentQuoteCard({
    super.key,
    required this.quote,
    required this.anchored,
    this.onTap,
  });

  final DiaryCommentQuote quote;

  /// 引用原文此刻在日记正文中是否仍能定位到。
  final bool anchored;

  /// 点按回跳原文（或失效提示）；设置页预览等只读场景可为 null。
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final glassField = AppGlassField.of(context);

    final fill =
        glassField?.fill ??
        scheme.surfaceContainerHigh.withValues(alpha: dark ? 0.56 : 0.72);
    final borderSide =
        glassField?.border ??
        BorderSide(
          color: anchored
              ? scheme.primary.withValues(alpha: dark ? 0.24 : 0.18)
              : scheme.outlineVariant.withValues(alpha: dark ? 0.24 : 0.36),
          width: 0.8,
        );
    final accentColor = anchored
        ? scheme.primary
        : scheme.outlineVariant.withValues(alpha: 0.85);
    final interactive = onTap != null;

    final inner = Padding(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Container(
              width: 3,
              decoration: BoxDecoration(
                color: accentColor,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Padding(
                        padding: const EdgeInsets.only(top: 3),
                        child: FaIcon(
                          FontAwesomeIcons.quoteLeft,
                          size: 10,
                          color: accentColor.withValues(alpha: 0.78),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          quote.text,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: anchored
                                ? scheme.onSurfaceVariant
                                : scheme.onSurfaceVariant.withValues(
                                    alpha: 0.76,
                                  ),
                            height: 1.48,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (!anchored) ...<Widget>[
                    const SizedBox(height: 4),
                    Text(
                      l10n.diaryCommentQuoteMissingShort,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: scheme.onSurfaceVariant.withValues(alpha: 0.7),
                        fontSize: 11,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (anchored && interactive) ...<Widget>[
              const SizedBox(width: 8),
              Center(
                child: Tooltip(
                  message: l10n.diaryCommentQuoteJumpHint,
                  child: Container(
                    width: 24,
                    height: 24,
                    decoration: BoxDecoration(
                      color: scheme.primaryContainer.withValues(
                        alpha: dark ? 0.68 : 0.88,
                      ),
                      shape: BoxShape.circle,
                    ),
                    child: Center(
                      child: FaIcon(
                        FontAwesomeIcons.arrowTurnUp,
                        size: 10,
                        color: scheme.onPrimaryContainer,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );

    final card = DecoratedBox(
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(12),
        border: Border.fromBorderSide(borderSide),
      ),
      child: interactive
          ? Material(
              type: MaterialType.transparency,
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: onTap,
                child: inner,
              ),
            )
          : inner,
    );

    return Semantics(
      button: interactive,
      label: anchored ? l10n.diaryCommentQuoteJumpHint : quote.text,
      child: card,
    );
  }
}

/// 写留言 / 编辑留言面板顶部的「引用原文」预览条，支持一键移除引用转为普通留言。
class DiaryCommentQuoteComposerBanner extends StatelessWidget {
  const DiaryCommentQuoteComposerBanner({
    super.key,
    required this.quote,
    required this.onRemove,
  });

  final DiaryCommentQuote quote;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final glassField = AppGlassField.of(context);

    final fill =
        glassField?.fill ??
        scheme.surfaceContainerHigh.withValues(alpha: dark ? 0.62 : 0.80);
    final borderSide =
        glassField?.border ??
        BorderSide(
          color: scheme.primary.withValues(alpha: dark ? 0.30 : 0.22),
          width: 0.8,
        );

    return DecoratedBox(
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(14),
        border: Border.fromBorderSide(borderSide),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Container(
                width: 3,
                decoration: BoxDecoration(
                  color: scheme.primary,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: FaIcon(
                        FontAwesomeIcons.quoteLeft,
                        size: 11,
                        color: scheme.primary.withValues(alpha: 0.82),
                      ),
                    ),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        quote.text,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                          height: 1.48,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Align(
                alignment: Alignment.topCenter,
                child: IconButton(
                  tooltip: l10n.diaryCommentQuoteRemove,
                  visualDensity: VisualDensity.compact,
                  constraints: const BoxConstraints(
                    minWidth: 32,
                    minHeight: 32,
                  ),
                  padding: const EdgeInsets.all(6),
                  onPressed: onRemove,
                  icon: FaIcon(
                    FontAwesomeIcons.xmark,
                    size: 13,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
