// 正文图片正在由 AI 描述时叠加在图片本体上的轻标识（DESIGN.md §5.29）。
//
// 位置居中以严格避开左上角“实况”胶囊、右下角“长图”胶囊与小图左下角
// 实况角标；小图或被调窄的图片（宽 < 148dp）自动改用紧凑圆形徽章，
// 防止文案溢出。整层不拦截触摸，点按图片仍可打开菜单执行“停止描述”。

import 'package:flutter/material.dart';

import '../../../../app/theme/expressive_surfaces.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../widgets/expressive_loading_indicator.dart';

class DiaryImageAiOverlay extends StatelessWidget {
  const DiaryImageAiOverlay({
    super.key,
    required this.child,
    required this.borderRadius,
    this.compact = false,
  });

  final Widget child;
  final BorderRadius borderRadius;
  final bool compact;

  static const double _compactWidthThreshold = 148;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final fill =
        (colors.brightness == Brightness.light
                ? colors.surfaceContainerLowest
                : colors.surfaceContainerHigh)
            .withValues(alpha: 0.90);
    return Stack(
      fit: StackFit.passthrough,
      children: <Widget>[
        child,
        Positioned.fill(
          child: IgnorePointer(
            child: ClipRRect(
              borderRadius: borderRadius,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: colors.scrim.withValues(alpha: 0.16),
                  borderRadius: borderRadius,
                  border: Border.all(
                    color: colors.primary.withValues(alpha: 0.72),
                    width: 1.5,
                  ),
                ),
                child: LayoutBuilder(
                  builder: (BuildContext context, BoxConstraints constraints) {
                    final narrow =
                        compact ||
                        constraints.maxWidth < _compactWidthThreshold ||
                        constraints.maxHeight < 64;
                    if (narrow) {
                      return Center(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: fill,
                            shape: BoxShape.circle,
                            border: Border.fromBorderSide(
                              ExpressiveSurfaces.cardBorderSide(colors),
                            ),
                          ),
                          child: SizedBox.square(
                            dimension: 36,
                            child: Center(
                              child: ExpressiveLoadingIndicator(
                                size: 20,
                                semanticLabel: l10n.aiImageDescribing,
                              ),
                            ),
                          ),
                        ),
                      );
                    }
                    return Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        child: DecoratedBox(
                          decoration: ShapeDecoration(
                            color: fill,
                            shape: StadiumBorder(
                              side: ExpressiveSurfaces.cardBorderSide(colors),
                            ),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 6,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                ExpressiveLoadingIndicator(
                                  size: 16,
                                  semanticLabel: l10n.aiImageDescribing,
                                ),
                                const SizedBox(width: 8),
                                Flexible(
                                  child: Text(
                                    l10n.aiImageDescribing,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.labelMedium
                                        ?.copyWith(
                                          fontWeight: FontWeight.w600,
                                          color: colors.onSurface,
                                        ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
