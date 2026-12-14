import 'package:flutter/material.dart';

import '../viewmodels/calendar_lunar_day.dart';
import 'calendar_cell_head.dart';

/// 日期格内部排版：数字组顶对齐（距格子顶边 8dp），指示物贴格子底 7dp；
/// 角标挂在数字两侧而不是格子角上。
///
/// 圆点 / 心情 / 标签色样式的格子没有可见边框，角标若放在格子四角，会落在
/// 两个日期数字之间，看不出属于哪一天；紧贴数字左上、右上（各留 1.5dp
/// 间隙，不与数字重叠）归属才明确，也不遮挡日期。角标挂在数字框外侧，
/// 不改变数字的水平居中位置；格子窄、放不下时由 [CalendarCellHead] 收进格子
/// 的可见形状（[bounds]）之内。
///
/// 所有样式共用同一节奏：数字顶边固定距格子顶边 [numberTopFromCell]（8dp），
/// 农历小字紧贴数字下方 1dp，底部指示物放在距格子底边
/// [indicatorBottomFromCell]（7dp）的 [indicatorHeight]（10dp）居中带内；
/// 无论有无农历、有无指示物、填充或描边形态，同一行的日期数字都落在同一水平线上。
/// 这一组按格子宽度排版，过宽的小字只缩小自己；系统大字号下整组超出
/// 高度时再整体等比缩小，而不是溢出。
class CalendarCellLayout extends StatelessWidget {
  const CalendarCellLayout({
    super.key,
    required this.number,
    required this.bounds,
    this.topInset = 0,
    this.indicatorBottom = 3,
    this.indicator,
    this.leadingBadge,
    this.trailingBadge,
    this.subtitle,
    this.bottomReserve = 0,
  });

  /// 日期数字顶边相对外层日期格顶边的统一距离（设计稿 8dp）。
  static const double numberTopFromCell = 8;

  /// 底部指示物带底边相对外层日期格底边的统一距离（设计稿 7dp）。
  static const double indicatorBottomFromCell = 7;

  /// 底部指示物带高度（10dp，圆点、标签色点与 emoji 在其中垂直居中）。
  static const double indicatorHeight = 10;

  /// 指示物带与上方数字组之间的最小呼吸间隙。
  static const double indicatorGap = 1;

  final Widget number;

  /// 格子可见形状（填色底块、热力格或照片）相对本排版（整格内容区）的
  /// 位置，角标不会越出它。
  final CalendarCellBounds bounds;

  /// 数字组顶边相对本组件顶边的内缩（8dp 减去外层 padding / 描边 / 间隙）。
  final double topInset;

  /// 底部指示物带底边相对本组件底边的距离（7dp 减去外层 padding / 描边 / 间隙）。
  final double indicatorBottom;

  final Widget? indicator;

  /// 数字左上方：未解封胶囊的锁、休/班、心形、待办、打卡或天气（见
  /// CalendarCellLeadingBadge）。
  final Widget? leadingBadge;

  /// 数字右上方：篇数上标。
  final Widget? trailingBadge;

  /// 数字下方的农历小字。
  final Widget? subtitle;

  /// 为底部指示物预留的高度（含 [indicatorBottom] + [indicatorHeight] +
  /// [indicatorGap]）；系统大字号下保证数字组缩放在指示物上方、不碰撞。
  final double bottomReserve;

  @override
  Widget build(BuildContext context) {
    final indicator = this.indicator;
    return Stack(
      fit: StackFit.expand,
      clipBehavior: Clip.none,
      children: <Widget>[
        Positioned(
          left: 0,
          right: 0,
          top: topInset,
          bottom: bottomReserve,
          child: CalendarCellHead(
            number: number,
            subtitle: subtitle,
            leadingBadge: leadingBadge,
            trailingBadge: trailingBadge,
            // 头部相对本组件上下各缩进了 topInset / bottomReserve，可见形状随之
            // 相对头部向外延伸对应距离。
            bounds: bounds.insetBy(top: topInset, bottom: bottomReserve),
          ),
        ),
        if (indicator != null)
          Positioned(
            left: 0,
            right: 0,
            bottom: indicatorBottom,
            height: indicatorHeight,
            child: Center(child: indicator),
          ),
      ],
    );
  }
}

/// 日期数字下方的农历小字：节日、节气、农历月首或农历日。
///
/// 只占一行（9.5sp / 11dp 均分行高）；窄屏加周数列时格子内容宽度较窄，
/// “国庆节”“闰六月”“奶奶生日”等按宽度等比缩小，不换行、不截断。节日与节气
/// 加粗（w700），月首 w500 并取正文色，普通农历日 w400 弱化显示。
class CalendarCellLunarLabel extends StatelessWidget {
  const CalendarCellLunarLabel({
    super.key,
    required this.text,
    required this.color,
    this.fontWeight = FontWeight.w400,
    this.shadows,
  });

  final String text;
  final Color color;
  final FontWeight fontWeight;
  final List<Shadow>? shadows;

  /// 按类别取字重：节日 / 纪念日 / 节气 w700、农历月首 w500、普通农历日 w400。
  static FontWeight fontWeightFor(CalendarLunarKind kind) => switch (kind) {
    CalendarLunarKind.festival || CalendarLunarKind.term => FontWeight.w700,
    CalendarLunarKind.monthStart => FontWeight.w500,
    CalendarLunarKind.day => FontWeight.w400,
  };

  /// 普通格子上按类别取色：节日 tertiary、节气 primary、月首 onSurface、
  /// 农历日 onSurfaceVariant；选中、今天、热力等有填充色的格子统一用该格
  /// 前景色 [onFill]；相邻月份无填色时按各自基础色淡化到 45%。
  static Color colorFor(
    ColorScheme colorScheme,
    CalendarLunarKind kind, {
    Color? onFill,
    bool isOutside = false,
  }) {
    if (onFill != null) {
      return onFill;
    }
    final base = switch (kind) {
      CalendarLunarKind.festival => colorScheme.tertiary,
      CalendarLunarKind.term => colorScheme.primary,
      CalendarLunarKind.monthStart => colorScheme.onSurface,
      CalendarLunarKind.day => colorScheme.onSurfaceVariant,
    };
    return isOutside ? base.withValues(alpha: 0.45) : base;
  }

  static bool isEmphasized(CalendarLunarKind kind) =>
      kind == CalendarLunarKind.festival || kind == CalendarLunarKind.term;

  static const double _fontSize = 9.5;
  static const double _lineHeight = 11 / _fontSize;

  @override
  Widget build(BuildContext context) {
    // 左右留 2dp 呼吸边距，同时把行高固定为标准单行高（11dp）：四字纪念日
    // 按宽度等比缩小时既不紧贴格子左右边，也不会改变行高导致排版跳动。
    final boxHeight =
        MediaQuery.textScalerOf(context).scale(_fontSize) * _lineHeight;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: SizedBox(
        height: boxHeight,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            text,
            maxLines: 1,
            softWrap: false,
            style: TextStyle(
              fontSize: _fontSize,
              height: _lineHeight,
              leadingDistribution: TextLeadingDistribution.even,
              fontWeight: fontWeight,
              color: color,
              shadows: shadows,
            ),
          ),
        ),
      ),
    );
  }
}
