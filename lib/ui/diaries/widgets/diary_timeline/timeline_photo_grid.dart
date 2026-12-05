import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../../core/services/image_dimensions.dart';
import '../../../widgets/desktop_horizontal_scroll.dart';
import '../../../widgets/image_viewer_page.dart';
import '../../../widgets/long_image/long_image_policy.dart';
import '../../models/diary_card_style/diary_card_style.dart';
import '../diary_card/diary_card_cover.dart';

/// 时间线卡片中的图片展示区：九宫格 / 首图大图 / 横向滑动 / 隐藏。
///
/// 严格对齐设计稿《媒体》与《样式编辑器》：
/// - 单图自适应 `3:4..4:3`，最大占卡片宽度 66%、高度 260dp，长图叠“长图”角标；
/// - 2 图两列，3 图三列，4 图 2×2 占 70% 宽，5–9 图三列；外圆角 14、内圆角 4、
///   格距 3dp；超出 `imgMax` 时最后一格叠 42% 遮罩与 `+N`；
/// - 首图大图固定 16:10，多图时右下角叠“共 N 张”；
/// - 横向滑动 72×72 方格，桌面套 `DesktopHorizontalScroll`；
/// - 所有图片经 `DiaryCardCoverImage`（`boundedImageProvider` + `CoverCroppedImage`
///   + `expressiveImageFrameBuilder`），点按经 `openImageViewer` 打开看图页。
class TimelinePhotoGrid extends StatelessWidget {
  const TimelinePhotoGrid({
    super.key,
    required this.images,
    required this.layout,
    required this.maxImages,
    this.diaryId,
    this.interactive = true,
  });

  static const double _outerRadius = 14;
  static const double _innerRadius = 4;
  static const double _gap = 3;

  final List<String> images;
  final TimelineImageLayout layout;
  final int maxImages;
  final String? diaryId;
  final bool interactive;

  void _open(BuildContext context, int index) {
    if (!interactive) return;
    openImageViewer(
      context,
      items: <ImageViewerItem>[
        for (final src in images)
          ImageViewerItem(source: src, diaryId: diaryId),
      ],
      initialIndex: index,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (images.isEmpty || layout == TimelineImageLayout.none) {
      return const SizedBox.shrink();
    }
    return switch (layout) {
      TimelineImageLayout.none => const SizedBox.shrink(),
      TimelineImageLayout.hero => _buildHero(context),
      TimelineImageLayout.strip => _buildStrip(context),
      TimelineImageLayout.grid => _buildGrid(context),
    };
  }

  Widget _buildHero(BuildContext context) {
    final l10n = context.l10n;
    final colorScheme = Theme.of(context).colorScheme;
    return GestureDetector(
      onTap: interactive ? () => _open(context, 0) : null,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(_outerRadius),
        child: AspectRatio(
          aspectRatio: 16 / 10,
          child: Stack(
            fit: StackFit.expand,
            children: <Widget>[
              DiaryCardCoverImage(source: images.first, height: 220, radius: 0),
              if (images.length > 1)
                PositionedDirectional(
                  end: 8,
                  bottom: 8,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: colorScheme.scrim.withValues(alpha: 0.56),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      l10n.timelinePhotoCountBadge(images.length),
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: colorScheme.onInverseSurface,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStrip(BuildContext context) {
    return SizedBox(
      height: 74,
      child: DesktopHorizontalScroll(
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: images.length,
          separatorBuilder: (BuildContext _, int _) => const SizedBox(width: 6),
          itemBuilder: (BuildContext context, int index) {
            return GestureDetector(
              onTap: interactive ? () => _open(context, index) : null,
              child: DiaryCardCoverImage(
                source: images[index],
                width: 74,
                height: 74,
                radius: 10,
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildGrid(BuildContext context) {
    final limit = maxImages.clamp(1, 9);
    final visible = images.take(limit).toList(growable: false);
    final overflow = images.length - visible.length;

    if (visible.length == 1 && overflow == 0) {
      return _SinglePhotoTile(
        source: visible.first,
        onTap: interactive ? () => _open(context, 0) : null,
      );
    }

    final int columns;
    final double widthFactor;
    if (visible.length == 2) {
      columns = 2;
      widthFactor = 1.0;
    } else if (visible.length == 4) {
      columns = 2;
      widthFactor = 0.72;
    } else {
      columns = 3;
      widthFactor = 1.0;
    }

    final rows = (visible.length / columns).ceil();
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: FractionallySizedBox(
        widthFactor: widthFactor,
        child: Column(
          children: <Widget>[
            for (var r = 0; r < rows; r += 1) ...<Widget>[
              if (r > 0) const SizedBox(height: _gap),
              Row(
                children: <Widget>[
                  for (var c = 0; c < columns; c += 1) ...<Widget>[
                    if (c > 0) const SizedBox(width: _gap),
                    Expanded(
                      child: () {
                        final idx = r * columns + c;
                        if (idx >= visible.length) {
                          return const SizedBox.shrink();
                        }
                        final isLastCell = idx == visible.length - 1;
                        return _GridPhotoCell(
                          source: visible[idx],
                          borderRadius: _cellRadius(
                            row: r,
                            col: c,
                            rows: rows,
                            columns: columns,
                          ),
                          overflowCount: isLastCell ? overflow : 0,
                          onTap: interactive ? () => _open(context, idx) : null,
                        );
                      }(),
                    ),
                  ],
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  BorderRadius _cellRadius({
    required int row,
    required int col,
    required int rows,
    required int columns,
  }) {
    final top = row == 0;
    final bottom = row == rows - 1;
    final left = col == 0;
    final right = col == columns - 1;
    return BorderRadius.only(
      topLeft: Radius.circular(top && left ? _outerRadius : _innerRadius),
      topRight: Radius.circular(top && right ? _outerRadius : _innerRadius),
      bottomLeft: Radius.circular(bottom && left ? _outerRadius : _innerRadius),
      bottomRight: Radius.circular(
        bottom && right ? _outerRadius : _innerRadius,
      ),
    );
  }
}

class _GridPhotoCell extends StatelessWidget {
  const _GridPhotoCell({
    required this.source,
    required this.borderRadius,
    required this.overflowCount,
    this.onTap,
  });

  final String source;
  final BorderRadius borderRadius;
  final int overflowCount;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return GestureDetector(
      onTap: onTap,
      child: ClipRRect(
        borderRadius: borderRadius,
        child: AspectRatio(
          aspectRatio: 1,
          child: Stack(
            fit: StackFit.expand,
            children: <Widget>[
              DiaryCardCoverImage(source: source, height: 140, radius: 0),
              if (overflowCount > 0)
                Container(
                  color: colorScheme.scrim.withValues(alpha: 0.42),
                  alignment: Alignment.center,
                  child: Text(
                    '+$overflowCount',
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: colorScheme.onInverseSurface,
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

class _SinglePhotoTile extends StatefulWidget {
  const _SinglePhotoTile({required this.source, this.onTap});

  final String source;
  final VoidCallback? onTap;

  @override
  State<_SinglePhotoTile> createState() => _SinglePhotoTileState();
}

class _SinglePhotoTileState extends State<_SinglePhotoTile> {
  Size? _size;

  @override
  void initState() {
    super.initState();
    _resolveSize();
  }

  @override
  void didUpdateWidget(_SinglePhotoTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.source != widget.source) {
      _size = null;
      _resolveSize();
    }
  }

  void _resolveSize() {
    final cached = ImageDimensions.peek(widget.source);
    if (cached != null) {
      _size = cached;
      return;
    }
    if (ImageDimensions.isResolved(widget.source)) return;
    unawaited(
      ImageDimensions.resolve(widget.source).then((Size? value) {
        if (mounted && value != null) {
          setState(() => _size = value);
        }
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final size = _size;
    final isLong = size != null && isLongImageSize(size);
    final rawRatio = (size != null && size.height > 0)
        ? size.width / size.height
        : 4 / 3;
    final aspect = rawRatio.clamp(0.75, 4 / 3);
    final colorScheme = Theme.of(context).colorScheme;

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final maxW = constraints.maxWidth.isFinite
            ? constraints.maxWidth * 0.66
            : 220.0;
        final w = math.min(maxW, 260.0 * aspect);
        final h = math.min(260.0, w / aspect);
        return Align(
          alignment: AlignmentDirectional.centerStart,
          child: GestureDetector(
            onTap: widget.onTap,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: SizedBox(
                width: w,
                height: h,
                child: Stack(
                  fit: StackFit.expand,
                  children: <Widget>[
                    DiaryCardCoverImage(
                      source: widget.source,
                      width: w,
                      height: h,
                      radius: 0,
                    ),
                    if (isLong)
                      PositionedDirectional(
                        end: 8,
                        bottom: 8,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2.5,
                          ),
                          decoration: BoxDecoration(
                            color: colorScheme.scrim.withValues(alpha: 0.56),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            context.l10n.timelineLongImageBadge,
                            style: Theme.of(context).textTheme.labelSmall
                                ?.copyWith(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w600,
                                  color: colorScheme.onInverseSurface,
                                ),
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
    );
  }
}
