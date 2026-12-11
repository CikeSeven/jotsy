import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../models/mind_map_markers.dart';
import '../models/mind_map_themes.dart';
import '../viewmodels/mind_map_palette.dart';

/// 大纲行里的附属部件：贴纸、备注小字预览与标签胶囊。
///
/// 与 `MindMapOutlineRow` 分离，避免单行文件承载过多视觉细节；标签与备注
/// 均与大纲主体文字左侧对齐并落在层级竖线之内，不遮挡外层引导线。

/// 大纲行里的一个贴纸（小号）。
class MindMapOutlineMarker extends StatelessWidget {
  const MindMapOutlineMarker({super.key, required this.marker});

  final MindMapMarker marker;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final palette = MindMapPalette.of(
      MindMapThemeSpec.of(MindMapThemeId.follow),
      scheme,
    );
    return switch (marker.look) {
      MindMapNumberLook(:final number, :final color) => CircleAvatar(
        radius: 9,
        backgroundColor: palette.marker(color).accent,
        child: Text(
          '$number',
          style: TextStyle(
            color: palette.marker(color).onAccent,
            fontSize: 10.5,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
      MindMapProgressLook(:final percent) => Text(
        '$percent%',
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: palette.marker(MindMapMarkerColor.blue).accent,
          fontWeight: FontWeight.w700,
        ),
      ),
      MindMapGlyphLook(:final icon, :final color) => FaIcon(
        icon,
        size: 15,
        color: palette.marker(color).accent,
      ),
      MindMapEmojiLook(:final emoji) => Text(
        emoji,
        style: const TextStyle(fontSize: 15, height: 1.1),
      ),
    };
  }
}

/// 大纲行文字下方的备注预览：次级灰色小字（最多 3 行省略），点按打开备注
/// 面板（只读时只看），取代原先与链接易混淆的行尾图标。
class MindMapOutlineNotePreview extends StatelessWidget {
  const MindMapOutlineNotePreview({
    super.key,
    required this.note,
    required this.fontFamily,
    required this.fontFamilyFallback,
    required this.onTap,
  });

  final String note;
  final String? fontFamily;
  final List<String>? fontFamilyFallback;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final style = (theme.textTheme.bodySmall ?? const TextStyle()).copyWith(
      color: scheme.onSurfaceVariant,
      fontFamily: fontFamily,
      fontFamilyFallback: fontFamilyFallback,
      height: 1.4,
    );
    final child = Padding(
      padding: const EdgeInsets.only(top: 2, bottom: 4),
      child: Text(
        note,
        maxLines: 3,
        overflow: TextOverflow.ellipsis,
        style: style,
      ),
    );
    if (onTap == null) return child;
    return InkWell(
      borderRadius: BorderRadius.circular(6),
      onTap: onTap,
      child: child,
    );
  }
}

/// 大纲行文字下方的标签胶囊列表（配色与画布一致）。
class MindMapOutlineLabels extends StatelessWidget {
  const MindMapOutlineLabels({
    super.key,
    required this.labels,
    required this.branchColor,
    required this.onTap,
  });

  final List<String> labels;
  final Color branchColor;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final visible = <String>[
      for (final raw in labels)
        if (raw.trim().isNotEmpty) raw.trim(),
    ];
    if (visible.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final fill = branchColor.withValues(alpha: 0.14);
    final labelStyle = (theme.textTheme.labelSmall ?? const TextStyle())
        .copyWith(color: scheme.onSurface, fontWeight: FontWeight.w500);
    final chips = Wrap(
      spacing: 6,
      runSpacing: 4,
      children: <Widget>[
        for (final label in visible)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: fill,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(label, style: labelStyle),
          ),
      ],
    );
    final padded = Padding(
      padding: const EdgeInsets.only(top: 2, bottom: 4),
      child: chips,
    );
    if (onTap == null) return padded;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: padded,
    );
  }
}
