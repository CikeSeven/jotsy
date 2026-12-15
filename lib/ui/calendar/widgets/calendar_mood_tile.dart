import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../core/database/app_database.dart';
import 'calendar_cell_head.dart';
import 'day_mood_face.dart';

/// 记了心情的日期格内容：整格铺上心情的底色，日期数字与其他样式共用 15sp
/// 字号与距格子顶边 8dp 的统一基线，下方是一张无外圈的脸——整个格子就是
/// 这天的表情。
///
/// 输入：统一排版的日期数字 [number]、心情与配色（相邻月份由调用方传入淡化
/// 后的配色）、数字顶边相对本组件的内缩 [topInset]、数字两侧角标与可选农历
/// 小字；输出整块内容，高亮（选中 / 今天 / 范围）由外层 [CalendarDayCell]
/// 以描边画在外圈。无副作用。
///
/// 排版：数字组顶边落在本组件顶下 [topInset]（3.5dp，即距外层格子顶边 8dp）；
/// 脸放在数字下方 3dp（距外层格子顶边 29dp）、底留 2.5dp（距外层格子底边 7dp），
/// 最大 24dp 见方（52×60 格正好 24dp，52 高格为 16dp）。系统大字号下数字组
/// 超出上限时等比缩小，确保脸依然可见且不溢出。
class CalendarMoodTile extends StatelessWidget {
  const CalendarMoodTile({
    super.key,
    required this.number,
    required this.mood,
    required this.colors,
    required this.borderRadius,
    required this.topInset,
    this.leadingBadge,
    this.trailingBadge,
    this.subtitle,
  });

  /// 脸区最小预留高度（3dp 上间距 + 12dp 最小脸 + 2.5dp 下留白），保证
  /// 48dp 窄格与 2× 大字号下脸仍清晰可见。
  static const double _minFaceReserve = 17.5;
  static const double _maxFaceSize = 24;
  static const double _faceTopGap = 3;
  static const double _faceBottomInset = 2.5;

  final Widget number;
  final DayMood mood;
  final DayMoodColors colors;
  final BorderRadius borderRadius;

  /// 数字组顶边相对本组件顶边的内缩（描边形态下 3.5dp，对应外层格子顶边 8dp）。
  final double topInset;

  /// 数字左上方：锁 / 休班 / 纪念日心形 / 待办 / 打卡 / 天气，见
  /// CalendarCellLeadingBadge。
  final Widget? leadingBadge;

  /// 数字右上方：篇数上标，或写了一篇时的小圆点（见 [writtenDot]）。
  final Widget? trailingBadge;

  /// 数字下方的农历小字或纪念日名称；手机端为 null，宽窗口保留。
  final Widget? subtitle;

  /// 这天写了日记、但篇数上标不显示时的记号：心情格的底部是脸，放不下
  /// 普通格的圆点指示物，改为数字右上方一个小圆点，仍看得出这天写过。
  static Widget writtenDot(Color color) => Padding(
    padding: const EdgeInsets.only(top: 1),
    child: Container(
      width: 4,
      height: 4,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final subtitle = this.subtitle;
    return Semantics(
      label: dayMoodLabel(context.l10n, mood),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.tile,
          borderRadius: borderRadius,
        ),
        child: LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            final width = constraints.maxWidth;
            final height = constraints.maxHeight;
            final maxHeadHeight = height.isFinite
                ? math.max(0.0, height - topInset - _minFaceReserve)
                : double.infinity;
            return Column(
              children: <Widget>[
                SizedBox(height: topInset),
                ConstrainedBox(
                  // 宽度为格子宽：农历小字拿得到宽度上限，过长只缩小自己；
                  // 整组超出上限时等比缩小，为下方表情保留空间。
                  constraints: BoxConstraints(
                    maxWidth: width,
                    maxHeight: maxHeadHeight,
                  ),
                  child: CalendarCellHead(
                    number: number,
                    subtitle: subtitle,
                    leadingBadge: leadingBadge,
                    trailingBadge: trailingBadge,
                    bounds: CalendarCellBounds(
                      outset: EdgeInsets.only(top: topInset),
                      radius: borderRadius.topLeft.x,
                    ),
                  ),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(
                      4,
                      _faceTopGap,
                      4,
                      _faceBottomInset,
                    ),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          maxWidth: _maxFaceSize,
                          maxHeight: _maxFaceSize,
                        ),
                        child: AspectRatio(
                          aspectRatio: 1,
                          child: DayMoodFace(mood: mood, color: colors.onTile),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
