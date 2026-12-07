import 'package:flutter/material.dart';

import '../../../../core/database/app_database.dart';

/// 时间线日记卡片内的标签流式展示行。
///
/// 输入：完整标签列表 [tags]、最多展示数量 [maxTags] 与可选点击回调 [onTapTag]。
/// 输出：按内容自适应宽度横排并自动换行的彩色标签微胶囊，超出上限时在行尾追加 `+N`。
/// 副作用：无；[onTapTag] 非空时点按对应标签胶囊回调调用方（如打开标签搜索）。
class TimelineTagsRow extends StatelessWidget {
  const TimelineTagsRow({
    super.key,
    required this.tags,
    required this.maxTags,
    this.onTapTag,
  });

  final List<Tag> tags;
  final int maxTags;

  /// 点按标签回调；为 null（多选模式或预览态）时渲染不可点击的静态胶囊，
  /// 使点击事件直接穿透给外层卡片。
  final ValueChanged<Tag>? onTapTag;

  @override
  Widget build(BuildContext context) {
    final effectiveLimit = maxTags.clamp(0, tags.length);
    if (effectiveLimit == 0) {
      return const SizedBox.shrink();
    }

    final shown = tags.take(effectiveLimit);
    final rest = tags.length - effectiveLimit;

    // 胶囊不可在 Wrap 内使用带 alignment 且无定宽的 Container：内部 Align 会在
    // Wrap 给出的有界 maxWidth 下撑满整行，导致每个标签独占一行。
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: <Widget>[
        for (final tag in shown)
          _TimelineTagChip(
            tag: tag,
            onTap: onTapTag == null ? null : () => onTapTag!(tag),
          ),
        if (rest > 0) _TimelineTagOverflowChip(count: rest),
      ],
    );
  }
}

class _TimelineTagChip extends StatelessWidget {
  const _TimelineTagChip({required this.tag, this.onTap});

  final Tag tag;
  final VoidCallback? onTap;

  static final BorderRadius _radius = BorderRadius.circular(8);
  static const EdgeInsets _padding = EdgeInsets.symmetric(
    horizontal: 8,
    vertical: 3,
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isLight = theme.brightness == Brightness.light;
    final tagColor = Color(tag.color);
    final baseLabelStyle = theme.textTheme.labelSmall;

    // 与列表卡片 DiaryItemTagRow、预览页 DiaryPreviewChip 同源：彩色 # 前缀 +
    // 标签色轻底与细描边，名称用 onSurface 保证任意标签色在明暗主题下均清晰可读。
    final decoration = BoxDecoration(
      color: tagColor.withValues(alpha: isLight ? 0.09 : 0.16),
      borderRadius: _radius,
      border: Border.all(
        color: tagColor.withValues(alpha: isLight ? 0.22 : 0.32),
        width: 0.7,
      ),
    );
    final label = Text.rich(
      TextSpan(
        children: <InlineSpan>[
          TextSpan(
            text: '# ',
            style: baseLabelStyle?.copyWith(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              height: 1.2,
              color: tagColor,
            ),
          ),
          TextSpan(
            text: tag.name,
            style: baseLabelStyle?.copyWith(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              height: 1.2,
              color: colorScheme.onSurface,
            ),
          ),
        ],
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );

    final tap = onTap;
    if (tap == null) {
      return DecoratedBox(
        decoration: decoration,
        child: Padding(padding: _padding, child: label),
      );
    }

    // 透明 Material + Ink 画底色与描边，避免 Container 盖住水波纹，并按圆角裁切。
    return Material(
      type: MaterialType.transparency,
      child: Ink(
        decoration: decoration,
        child: InkWell(
          onTap: tap,
          borderRadius: _radius,
          splashColor: tagColor.withValues(alpha: 0.14),
          highlightColor: tagColor.withValues(alpha: 0.08),
          child: Padding(padding: _padding, child: label),
        ),
      ),
    );
  }
}

class _TimelineTagOverflowChip extends StatelessWidget {
  const _TimelineTagOverflowChip({required this.count});

  final int count;

  static final BorderRadius _radius = BorderRadius.circular(8);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.65),
        borderRadius: _radius,
        border: Border.all(
          color: colorScheme.outlineVariant.withValues(alpha: 0.3),
          width: 0.7,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        child: Text(
          '+$count',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.labelSmall?.copyWith(
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            height: 1.2,
            color: colorScheme.onSurfaceVariant,
            fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
          ),
        ),
      ),
    );
  }
}
