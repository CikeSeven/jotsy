import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../app/theme/expressive_motion.dart';
import '../../widgets/long_image/long_image_cover_alignment.dart';
import '../../widgets/long_image/long_image_policy.dart';
import '../models/calendar_display_options.dart';
import '../viewmodels/calendar_day_summary.dart';
import 'calendar_cell_head.dart';

// 日期格（CalendarDayCell）的组成部件：底部指示物、角标与照片（内部排版
// 见 calendar_cell_layout.dart）。
// 只负责绘制，无副作用。

/// 日期格底部的指示物：圆点、心情 emoji 或标签色点；当天无日记时为 null。
///
/// [onFill] 为选中/今天填充格上的前景色：圆点改用它，标签色点外加一圈它的
/// 描边，避免与填充色撞色。
abstract final class CalendarCellIndicator {
  static Widget? resolve(
    ColorScheme colorScheme, {
    required CalendarDaySummary? summary,
    required CalendarDisplayOptions options,
    Color? onFill,
  }) {
    if (summary == null || !summary.hasEntries) {
      return null;
    }
    final dotColor = onFill ?? colorScheme.primary;
    switch (options.cellStyle) {
      case CalendarCellStyle.mood:
        final moods = options.moodAggregation == CalendarMoodAggregation.each
            ? summary.moods.take(CalendarDaySummary.maxMoods).toList()
            : <String>[?summary.averageMood];
        if (moods.isEmpty) {
          return CalendarCellDots(count: 1, color: dotColor);
        }
        final fontSize = moods.length > 1 ? 8.5 : 10.0;
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            for (final mood in moods)
              Text(
                mood,
                style: TextStyle(fontSize: fontSize, height: 1),
                textScaler: TextScaler.noScaling,
              ),
          ],
        );
      case CalendarCellStyle.tags:
        if (summary.tagColors.isEmpty) {
          return CalendarCellDots(
            count: 1,
            color: onFill ?? colorScheme.outline,
          );
        }
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            for (final color in summary.tagColors)
              Container(
                width: 6,
                height: 6,
                margin: const EdgeInsets.symmetric(horizontal: 1),
                decoration: BoxDecoration(
                  color: Color(color),
                  shape: BoxShape.circle,
                  // 选中/今天的填充色上标签色可能撞色，加一圈前景色描边。
                  border: onFill == null
                      ? null
                      : Border.all(color: onFill, width: 1),
                ),
              ),
          ],
        );
      case CalendarCellStyle.dot:
      case CalendarCellStyle.heat:
      case CalendarCellStyle.photo:
        return CalendarCellDots(
          count: summary.entryCount.clamp(1, 3),
          color: dotColor,
        );
    }
  }
}

/// 篇数上标：紧贴日期数字右上方的小号数字（“12³”），两篇及以上时显示。
///
/// 不加底色、不与日期重叠：压住数字一角的角标胶囊会遮挡日期本身；紧贴
/// 数字的上标靠位置就能看出属于哪一天，也不挡任何笔画。颜色由所在格子
/// 决定（普通格 primary，选中/今天/热力格取该格的前景色）。
class CalendarCellCountMark extends StatelessWidget {
  const CalendarCellCountMark({
    super.key,
    required this.count,
    required this.color,
  });

  final int count;
  final Color color;

  /// 需要标出的篇数；不显示时为 null。
  ///
  /// 圆点样式、“逐篇显示”的心情样式，以及照片样式里没有照片时退回的
  /// 圆点（[dotsShown]）都是一篇一个记号，3 篇以内篇数已经一目了然，不再
  /// 重复标数字；超过记号上限（3 个）时才标。
  static int? countFor({
    required CalendarDaySummary? summary,
    required CalendarDisplayOptions options,
    bool dotsShown = false,
  }) {
    final count = summary?.entryCount ?? 0;
    if (summary == null || !options.showCountBadge || count < 2) {
      return null;
    }
    final oneMarkPerEntry = switch (options.cellStyle) {
      _ when dotsShown => true,
      CalendarCellStyle.dot => true,
      CalendarCellStyle.mood =>
        options.moodAggregation == CalendarMoodAggregation.each &&
            summary.moods.length == count,
      _ => false,
    };
    if (oneMarkPerEntry && count <= CalendarDaySummary.maxMoods) {
      return null;
    }
    return count;
  }

  /// 按选项决定是否显示上标；不显示时为 null。
  static Widget? resolve({
    required CalendarDaySummary? summary,
    required CalendarDisplayOptions options,
    required Color color,
    bool dotsShown = false,
  }) {
    final count = countFor(
      summary: summary,
      options: options,
      dotsShown: dotsShown,
    );
    return count == null
        ? null
        : CalendarCellCountMark(count: count, color: color);
  }

  @override
  Widget build(BuildContext context) {
    return Text(
      count > 9 ? '9+' : '$count',
      textScaler: TextScaler.noScaling,
      style: TextStyle(
        fontSize: 9,
        height: 1,
        fontWeight: FontWeight.w800,
        color: color,
      ),
    );
  }
}

class CalendarCellDots extends StatelessWidget {
  const CalendarCellDots({super.key, required this.count, required this.color});

  final int count;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        for (var index = 0; index < count; index++)
          Container(
            width: 4.5,
            height: 4.5,
            margin: const EdgeInsets.symmetric(horizontal: 1),
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
      ],
    );
  }
}

/// 照片样式的日期格内容：底图铺满圆角卡片，顶部紧贴上沿铺一层半透明信息带
/// （[CalendarCellPhotoHeader]），外缘加 0.5dp 微边框让浅色/白底照片在亮色
/// 日历卡上也保持清晰轮廓。
///
/// 信息带与照片顶角齐平、统一经 [CalendarCellHead] 分槽排版（数字、农历与
/// 两侧角标各归其槽）：消除居中底块在字号变化或不同内容宽度下产生的顶部
/// 窄缝与上下跳动，同时让天气/锁/篇数等角标始终收在照片圆角之内，不溢出到
/// 格间留白，四字纪念日也只缩小小字自己而不连累日期数字。
class CalendarCellPhotoTile extends StatelessWidget {
  const CalendarCellPhotoTile({
    super.key,
    required this.image,
    required this.borderRadius,
    required this.selected,
    required this.duration,
    required this.number,
    this.subtitle,
    this.leadingBadge,
    this.trailingBadge,
  });

  final String image;
  final BorderRadius borderRadius;
  final bool selected;
  final Duration duration;
  final Widget number;
  final Widget? subtitle;
  final Widget? leadingBadge;
  final Widget? trailingBadge;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isLight = colorScheme.brightness == Brightness.light;
    return ClipRRect(
      borderRadius: borderRadius,
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          final tileHeight = constraints.maxHeight;
          // 信息带高度上限：正常字号下按内容自然定高，极端大字号下仍为下方
          // 留出可见的照片画面，不整格糊满。
          final maxHeaderHeight = tileHeight.isFinite
              ? tileHeight * (subtitle == null ? 0.52 : 0.68)
              : double.infinity;
          return Stack(
            fit: StackFit.expand,
            children: <Widget>[
              ColoredBox(
                color: colorScheme.surfaceContainerHighest,
                child: CalendarCellImage(source: image),
              ),
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: CalendarCellPhotoHeader(
                  number: number,
                  subtitle: subtitle,
                  leadingBadge: leadingBadge,
                  trailingBadge: trailingBadge,
                  radius: borderRadius.topLeft.x,
                  selected: selected,
                  duration: duration,
                  maxHeight: maxHeaderHeight,
                ),
              ),
              IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: borderRadius,
                    border: Border.all(
                      color: colorScheme.outlineVariant.withValues(
                        alpha: isLight ? 0.28 : 0.22,
                      ),
                      width: 0.5,
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// 照片格贴顶的半透明信息带：承载日期数字、农历小字与两侧角标。
///
/// 选中态平滑过渡到 `primary` 实色底（与外圈主色描边呼应）；未选中态取高
/// 不透明度 `surface`（明暗主题在纯黑/纯白照片上均满足 AA 以上对比度），
/// 底边保留 0.5dp 恒定微细线，防止选中切换时文字位移 0.5dp。
class CalendarCellPhotoHeader extends StatelessWidget {
  const CalendarCellPhotoHeader({
    super.key,
    required this.number,
    required this.radius,
    required this.selected,
    required this.duration,
    required this.maxHeight,
    this.subtitle,
    this.leadingBadge,
    this.trailingBadge,
  });

  static const double _topPadding = 3;
  static const double _bottomPaddingWithSubtitle = 2;
  static const double _bottomPaddingSingleLine = 3;
  static const double _dividerHeight = 0.5;

  final Widget number;
  final Widget? subtitle;
  final Widget? leadingBadge;
  final Widget? trailingBadge;
  final double radius;
  final bool selected;
  final Duration duration;
  final double maxHeight;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isLight = colorScheme.brightness == Brightness.light;
    final bottomPadding = subtitle == null
        ? _bottomPaddingSingleLine
        : _bottomPaddingWithSubtitle;
    final maxHeadHeight = maxHeight.isFinite
        ? math.max(
            0.0,
            maxHeight - _topPadding - bottomPadding - _dividerHeight,
          )
        : double.infinity;
    return AnimatedContainer(
      duration: duration,
      curve: ExpressiveMotion.effects,
      decoration: BoxDecoration(
        color: selected
            ? colorScheme.primary
            : colorScheme.surface.withValues(alpha: isLight ? 0.80 : 0.78),
        border: Border(
          bottom: BorderSide(
            color: selected
                ? Colors.transparent
                : colorScheme.outlineVariant.withValues(
                    alpha: isLight ? 0.22 : 0.18,
                  ),
            width: _dividerHeight,
          ),
        ),
      ),
      padding: EdgeInsets.only(top: _topPadding, bottom: bottomPadding),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeadHeight),
        child: CalendarCellHead(
          number: number,
          subtitle: subtitle,
          leadingBadge: leadingBadge,
          trailingBadge: trailingBadge,
          // 信息带贴顶铺满照片格，数字组上方距照片顶边 _topPadding，圆角与
          // 外层照片 ClipRRect 一致，角标由 CalendarCellHead 收在圆角之内。
          bounds: CalendarCellBounds(
            outset: EdgeInsets.only(top: _topPadding, bottom: bottomPadding),
            radius: radius,
          ),
        ),
      ),
    );
  }
}

/// 日期格照片：按格子实际像素宽度保持比例解码（与时间线缩略图的策略一致），
/// 长图顶部对齐；首次解码淡入。
class CalendarCellImage extends StatelessWidget {
  const CalendarCellImage({super.key, required this.source});

  final String source;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final dpr = MediaQuery.devicePixelRatioOf(context);
        final width = constraints.maxWidth.isFinite ? constraints.maxWidth : 48;
        final height = constraints.maxHeight.isFinite
            ? constraints.maxHeight
            : width;
        final cacheWidth = (width * dpr).round().clamp(32, 256);
        final cacheHeight = (height * dpr).round().clamp(32, 256);
        final uri = Uri.tryParse(source);
        final isRemote =
            uri != null && (uri.scheme == 'http' || uri.scheme == 'https');
        Widget error(BuildContext _, Object __, StackTrace? ___) =>
            const SizedBox.shrink();
        return CoverCroppedImage(
          image: boundedImageProvider(
            isRemote ? NetworkImage(source) : FileImage(File(source)),
            width: cacheWidth,
            height: cacheHeight,
            cover: true,
          ),
          errorBuilder: error,
        );
      },
    );
  }
}
