import 'package:flutter/material.dart';

import '../../../app/theme/app_fonts.dart';
import '../../app_surface/widgets/app_card_surface.dart';

/// 成就页的一张卡：经典卡片外壳（24 圆角、无投影），可带标题与右侧一句
/// 小字。
class TodoAchievementCard extends StatelessWidget {
  const TodoAchievementCard({
    super.key,
    this.title,
    this.trailing,
    this.padding = const EdgeInsets.all(16),
    required this.child,
  });

  final String? title;
  final String? trailing;
  final EdgeInsetsGeometry padding;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final title = this.title;
    final trailing = this.trailing;
    return AppCardSurface(
      shadow: false,
      padding: padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (title != null) ...<Widget>[
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: <Widget>[
                Text(
                  title,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: trailing == null
                      ? const SizedBox.shrink()
                      : Text(
                          trailing,
                          textAlign: TextAlign.end,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                ),
              ],
            ),
            const SizedBox(height: 12),
          ],
          child,
        ],
      ),
    );
  }
}

/// 成就页的大数字：随包内置的 Roboto Flex 数字（与专注页同一套），等宽。
TextStyle? todoAchievementDigits(TextStyle? base) => base?.copyWith(
  fontFamily: kFocusDigitsFontFamily,
  fontFamilyFallback: const <String>[kAppBundledFontFamily],
  fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
);
