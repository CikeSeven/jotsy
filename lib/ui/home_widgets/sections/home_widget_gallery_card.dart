import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../app/theme/app_radii.dart';
import '../../../app/theme/expressive_surfaces.dart';
import '../../../core/services/home_widgets/home_widget_kind.dart';
import '../../../core/services/home_widgets/home_widget_settings.dart';
import '../../../l10n/app_localizations.dart';
import '../models/home_widget_cell_size.dart';
import '../viewmodels/home_widget_native_config.dart';
import '../widgets/home_widget_kind_labels.dart';
import '../widgets/home_widget_native_context.dart';
import '../widgets/home_widget_preview.dart';

/// 组件库里的一张卡片：展示按默认配置画出来的真实小组件、名字、一句说明与可用尺寸。
///
/// - 默认纵排（[compact] 为 false）：上方 196dp 桌面块 + 下方信息区；
/// - 筛选 1×1 / 2×1 时的横排（[compact] 为 true）：左侧紧凑预览块 + 右侧名字与高亮尺寸标签。
class HomeWidgetGalleryCard extends ConsumerWidget {
  const HomeWidgetGalleryCard({
    super.key,
    required this.kind,
    required this.onTap,
    this.previewSize,
    this.highlightedSize,
    this.compact = false,
    this.showNewBadge = false,
  });

  final HomeWidgetKind kind;
  final VoidCallback onTap;

  /// 预览使用的尺寸；为空时取该种类的默认尺寸。
  final HomeWidgetCellSize? previewSize;

  /// 当前被尺寸筛选高亮的标签。
  final HomeWidgetCellSize? highlightedSize;

  /// 是否使用左右横排的紧凑布局（1×1 / 2×1 筛选视图）。
  final bool compact;

  /// 是否在标题旁显示“新”标签。
  final bool showNewBadge;

  static const double _deskHeight = 196;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final sizes = HomeWidgetCellSize.orderedSizesOf(kind);
    final activeSize = previewSize ?? HomeWidgetCellSize.defaultSizeOf(kind);
    final nativeConfig = homeWidgetNativeConfig(
      HomeWidgetInstance.defaultsFor(kind),
      watchHomeWidgetNativeContext(ref, l10n),
    );
    final preview = HomeWidgetPreview(
      kind: kind,
      nativeConfig: nativeConfig,
      size: activeSize,
      dark: theme.brightness == Brightness.dark,
    );

    return Material(
      color: ExpressiveSurfaces.cardColor(scheme),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadii.card),
        side: ExpressiveSurfaces.cardBorderSide(scheme),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: compact
              ? _CompactBody(
                  kind: kind,
                  preview: preview,
                  previewSize: activeSize,
                  sizes: sizes,
                  highlightedSize: highlightedSize,
                  showNewBadge: showNewBadge,
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Container(
                      height: _deskHeight,
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: scheme.surfaceContainerHigh,
                        borderRadius: BorderRadius.circular(AppRadii.card - 12),
                      ),
                      child: Center(
                        child: FittedBox(fit: BoxFit.scaleDown, child: preview),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(8, 14, 8, 6),
                      child: Row(
                        children: <Widget>[
                          Expanded(
                            child: _KindMetaColumn(
                              kind: kind,
                              sizes: sizes,
                              highlightedSize: highlightedSize,
                              showNewBadge: showNewBadge,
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
                  ],
                ),
        ),
      ),
    );
  }
}

class _CompactBody extends StatelessWidget {
  const _CompactBody({
    required this.kind,
    required this.preview,
    required this.previewSize,
    required this.sizes,
    required this.highlightedSize,
    required this.showNewBadge,
  });

  final HomeWidgetKind kind;
  final Widget preview;
  final HomeWidgetCellSize previewSize;
  final List<HomeWidgetCellSize> sizes;
  final HomeWidgetCellSize? highlightedSize;
  final bool showNewBadge;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isWideStrip = previewSize == HomeWidgetCellSize.s2x1;
    final tileWidth = isWideStrip ? 132.0 : 104.0;
    final tileHeight = isWideStrip ? 88.0 : 104.0;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: <Widget>[
        Container(
          width: tileWidth,
          height: tileHeight,
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(18),
          ),
          child: Center(
            child: FittedBox(fit: BoxFit.scaleDown, child: preview),
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: _KindMetaColumn(
            kind: kind,
            sizes: sizes,
            highlightedSize: highlightedSize,
            showNewBadge: showNewBadge,
          ),
        ),
      ],
    );
  }
}

class _KindMetaColumn extends StatelessWidget {
  const _KindMetaColumn({
    required this.kind,
    required this.sizes,
    required this.highlightedSize,
    required this.showNewBadge,
  });

  final HomeWidgetKind kind;
  final List<HomeWidgetCellSize> sizes;
  final HomeWidgetCellSize? highlightedSize;
  final bool showNewBadge;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Wrap(
          spacing: 6,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: <Widget>[
            Text(
              homeWidgetKindName(l10n, kind),
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            if (showNewBadge)
              DecoratedBox(
                decoration: BoxDecoration(
                  color: scheme.primaryContainer,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 2,
                  ),
                  child: Text(
                    l10n.homeWidgetsBadgeNew,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: scheme.onPrimaryContainer,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          homeWidgetKindDescription(l10n, kind),
          style: theme.textTheme.bodyMedium?.copyWith(
            color: scheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: <Widget>[
            for (final size in sizes)
              _SizeTag(size: size, highlighted: size == highlightedSize),
          ],
        ),
      ],
    );
  }
}

/// 尺寸小标签（格数，不翻译）。
class _SizeTag extends StatelessWidget {
  const _SizeTag({required this.size, required this.highlighted});

  final HomeWidgetCellSize size;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: highlighted
            ? scheme.primaryContainer
            : scheme.secondaryContainer.withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        child: Text(
          size.label,
          style: theme.textTheme.labelSmall?.copyWith(
            color: highlighted
                ? scheme.onPrimaryContainer
                : scheme.onSecondaryContainer,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}
