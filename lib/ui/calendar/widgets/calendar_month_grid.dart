import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:table_calendar/table_calendar.dart';

import '../../../app/theme/expressive_motion.dart';
import '../../../core/database/app_database.dart';
import '../../../utils/date_picker_range.dart';
import '../../anniversaries/viewmodels/anniversary_calendar_index.dart';
import '../../todos/viewmodels/todo_calendar_index.dart';
import '../../todos/viewmodels/todo_habit_calendar.dart';
import '../../widgets/day_boundary_scope.dart';
import '../../widgets/width_layout_builder.dart';
import '../models/calendar_display_options.dart';
import '../models/calendar_range_selection.dart';
import '../viewmodels/calendar_day_summary.dart';
import '../viewmodels/calendar_holiday_day.dart';
import '../viewmodels/calendar_lunar_day.dart';
import 'calendar_day_cell.dart';
import 'calendar_weekday_bar.dart';

/// 日历网格（月/周）：TableCalendar 的配置与日期格装配。
///
/// 输入：焦点日期、选中日期、网格格式、显示选项、逐日汇总与照片样式的
/// 正文首图；输出网格，交互经回调交给页面控制器。无副作用。
///
/// 每个日期格整格由 `prioritizedBuilder` 绘制（[CalendarDayCell]），不使用
/// table_calendar 自带的 eventLoader/markers：热力、照片等样式要画满格子
/// 底色，默认“文字 + 底部圆点”的结构容纳不下。泛型参数沿用
/// [DiaryCalendarMarker] 仅为保持组件类型稳定，网格本身不读事件。
class CalendarMonthGrid extends StatefulWidget {
  const CalendarMonthGrid({
    super.key,
    required this.focusedDay,
    required this.selectedDay,
    required this.format,
    required this.options,
    required this.summaries,
    required this.inlineImages,
    required this.onDaySelected,
    required this.onPageChanged,
    required this.onFormatChanged,
    this.onDayLongPressed,
    this.range,
    this.anniversaryIndex,
    this.todoIndex,
    this.habitIndex,
    this.dayMoods = const <DateTime, DayMood>{},
    this.scaleRowsWithWidth = false,
  });

  static final DateTime firstDay = DatePickerRange.firstDate;
  static final DateTime lastDay = DatePickerRange.lastDate;

  /// 标准行高上限：table_calendar 默认 52；显示农历时数字下方多一行小字，
  /// 加高到 60，数字、农历与底部指示物三层互不挤压。
  static const double rowHeight = 52;
  static const double lunarRowHeight = 60;

  /// 手机端（紧凑宽度）的行高：扣掉周数列后按单格实际宽度维持稳定宽高比，
  /// 避免 360dp 窄屏或开启周数列时格子被拉成瘦长条；较宽手机（约 393dp 及
  /// 以上）自然落在 [rowHeight] / [lunarRowHeight]。
  static const double compactRowAspect = 1.08;
  static const double compactRowMin = 48;
  static const double compactLunarRowAspect = 1.25;
  static const double compactLunarRowMin = 56;

  /// 日历网格是高密度的 7 列固定排版，对系统与应用字号缩放设温和范围：
  /// 保留适度可读性，同时避免大字号把周数列、日期格与照片顶带撑变形。
  static const double minGridTextScale = 0.9;
  static const double maxGridTextScale = 1.1;

  /// 宽窗口的行高：格宽 × [wideRowAspect]，夹在 [wideRowMin]–[wideRowMax]
  /// 之间；显示农历时多 [wideLunarExtra] 给小字行。
  static const double wideRowAspect = 0.6;
  static const double wideRowMin = 56;
  static const double wideRowMax = 76;
  static const double wideLunarExtra = 8;

  /// 宽窗口下日期格高亮（选中填色、今天描边等）的最大宽度：与手机上的
  /// 格子比例相当，居中在变宽的格子里，不会铺成一大块。
  static const double wideHighlightMaxWidth = 64;

  /// 手机端的行高：[daysWidth] 为 7 列日期格共享的宽度（已扣掉周数列）。
  static double compactRowHeight(double daysWidth, {required bool lunar}) {
    final cellWidth = daysWidth / DateTime.daysPerWeek;
    if (lunar) {
      return (cellWidth * compactLunarRowAspect)
          .clamp(compactLunarRowMin, lunarRowHeight)
          .roundToDouble();
    }
    return (cellWidth * compactRowAspect)
        .clamp(compactRowMin, rowHeight)
        .roundToDouble();
  }

  /// 宽窗口的行高：网格宽 [gridWidth] 平分 7 列后按上述规则换算。
  static double wideRowHeight(double gridWidth, {required bool lunar}) {
    final cellWidth = gridWidth / DateTime.daysPerWeek;
    final base = (cellWidth * wideRowAspect).clamp(wideRowMin, wideRowMax);
    return lunar ? base + wideLunarExtra : base;
  }

  final DateTime focusedDay;
  final DateTime selectedDay;
  final CalendarFormat format;
  final CalendarDisplayOptions options;
  final Map<DateTime, CalendarDaySummary> summaries;
  final Map<String, String> inlineImages;
  final void Function(DateTime selectedDay, DateTime focusedDay) onDaySelected;
  final ValueChanged<DateTime> onPageChanged;
  final ValueChanged<CalendarFormat> onFormatChanged;

  /// 长按日期（快捷操作面板）；table_calendar 的手势不经过 InkWell，没有
  /// 系统长按反馈，由回调方负责。
  final ValueChanged<DateTime>? onDayLongPressed;

  /// 正在选择的日期范围；不为 null 时日期格只按范围首尾高亮，选中日不再
  /// 单独高亮（点按总是落在首尾之一）。范围点按逻辑由控制器处理，不使用
  /// table_calendar 的 rangeSelectionMode：整格由 [CalendarDayCell] 绘制。
  final CalendarRangeSelection? range;

  /// 纪念日按日索引；不显示纪念日时为 null。心情/标签筛选与范围选择都不
  /// 影响纪念日——它们是日期本身的属性，不是日记。
  final AnniversaryCalendarIndex? anniversaryIndex;

  /// 待办按日索引；不显示待办时为 null。与纪念日一样不受筛选与范围选择
  /// 影响。
  final TodoCalendarIndex? todoIndex;

  /// 打卡达成的按日索引；不显示待办时为 null（打卡是待办的一种）。
  final TodoHabitCalendarIndex? habitIndex;

  /// 这天的心情（按本地零点日期）；不显示时为空。与纪念日一样是日期本身的
  /// 属性，不受心情/标签筛选与范围选择影响。
  final Map<DateTime, DayMood> dayMoods;

  /// 宽窗口：行高按网格宽度经 [wideRowHeight] 加高。格宽在宽窗口里可到
  /// 80–100，固定 52 的行高会让格子成为横向扁条；窄屏为 false，与改版前
  /// 完全一致。
  final bool scaleRowsWithWidth;

  @override
  State<CalendarMonthGrid> createState() => _CalendarMonthGridState();

  Widget _buildCalendar(BuildContext context, {double? gridWidth}) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final textTheme = theme.textTheme;
    final today = DiaryDayBoundaryScope.of(context).dayOf(DateTime.now());
    final photoStyle = options.cellStyle == CalendarCellStyle.photo;
    final lunar = showsLunar(options.lunarMode, l10n.localeName);
    final holidays = showsHolidays(options.holidayMode, l10n.localeName);
    final materialL10n = MaterialLocalizations.of(context);
    final startingDayOfWeek = resolveStartingDayOfWeek(
      options.weekStart,
      materialL10n,
    );
    final firstWeekday = firstWeekdayOf(options.weekStart, materialL10n);
    final weekNumberStyle = textTheme.labelSmall!.copyWith(
      color: colorScheme.onSurfaceVariant.withValues(alpha: 0.7),
    );
    // 星期栏画在 TableCalendar 之外（固定不随翻月滑动，并带分隔线），显示周数时
    // 两侧共享同一列宽，保证 7 列星期与下方日期格逐像素对齐。
    final weekNumberWidth = options.showWeekNumbers
        ? _measureWeekNumberWidth(context, weekNumberStyle)
        : 0.0;
    final daysWidth = gridWidth == null
        ? null
        : math.max(0.0, gridWidth - weekNumberWidth);
    final resolvedRowHeight = scaleRowsWithWidth && gridWidth != null
        ? wideRowHeight(gridWidth, lunar: lunar)
        : daysWidth != null
        ? compactRowHeight(daysWidth, lunar: lunar)
        : (lunar ? lunarRowHeight : rowHeight);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        CalendarWeekdayBar(
          firstWeekday: firstWeekday,
          highlightWeekends: options.highlightWeekends,
          leadingSpace: weekNumberWidth,
          highlightMaxWidth: scaleRowsWithWidth
              ? wideHighlightMaxWidth + 4
              : null,
        ),
        TableCalendar<DiaryCalendarMarker>(
          locale: l10n.localeName,
          firstDay: firstDay,
          lastDay: lastDay,
          focusedDay: focusedDay,
          currentDay: today,
          calendarFormat: format,
          startingDayOfWeek: startingDayOfWeek,
          sixWeekMonthsEnforced: options.fixedSixWeeks,
          rowHeight: resolvedRowHeight,
          weekNumbersVisible: options.showWeekNumbers,
          selectedDayPredicate: (DateTime day) => isSameDay(day, selectedDay),
          headerVisible: false,
          daysOfWeekVisible: false,
          availableGestures: AvailableGestures.all,
          availableCalendarFormats: <CalendarFormat, String>{
            CalendarFormat.month: l10n.autoT0178,
            CalendarFormat.week: l10n.autoT0179,
          },
          onFormatChanged: onFormatChanged,
          onDaySelected: onDaySelected,
          onPageChanged: onPageChanged,
          onDayLongPressed: onDayLongPressed == null
              ? null
              : (DateTime day, DateTime focusedDay) => onDayLongPressed!(day),
          // 翻页与月/周切换动画统一走 Expressive token；减少动画时直接跳转。
          pageAnimationEnabled: !ExpressiveMotion.reduceMotion(context),
          pageAnimationDuration: ExpressiveMotion.medium,
          pageAnimationCurve: ExpressiveMotion.effects,
          // table_calendar 用 AnimatedSize 过渡月/周高度，减少动画时不能传 0。
          formatAnimationDuration: ExpressiveMotion.durationNonZero(
            context,
            ExpressiveMotion.medium,
          ),
          formatAnimationCurve: ExpressiveMotion.effects,
          calendarStyle: CalendarStyle(weekNumberTextStyle: weekNumberStyle),
          calendarBuilders: CalendarBuilders<DiaryCalendarMarker>(
            weekNumberBuilder: (BuildContext context, int weekNumber) {
              return SizedBox(
                width: weekNumberWidth,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Center(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text('$weekNumber', style: weekNumberStyle),
                    ),
                  ),
                ),
              );
            },
            prioritizedBuilder:
                (BuildContext context, DateTime day, DateTime focusedDay) {
                  final dayKey = DateUtils.dateOnly(day);
                  final summary = summaries[dayKey];
                  final range = this.range;
                  final rangeRole =
                      range?.roleOf(day) ?? CalendarRangeRole.none;
                  return CalendarDayCell(
                    day: day,
                    options: options,
                    isToday: dayKey == today,
                    isSelected: range == null
                        ? isSameDay(day, selectedDay)
                        : rangeRole == CalendarRangeRole.endpoint,
                    inRange: rangeRole == CalendarRangeRole.inside,
                    isOutside: day.month != focusedDay.month,
                    isWeekend:
                        day.weekday == DateTime.saturday ||
                        day.weekday == DateTime.sunday,
                    summary: summary,
                    image: photoStyle
                        ? summary?.representativeImage(inlineImages)
                        : null,
                    lunar: lunar ? CalendarLunarDay.of(day) : null,
                    holiday: holidays ? CalendarHolidayDay.of(day) : null,
                    anniversary: anniversaryIndex?.titleOn(day),
                    hasOpenTodo: todoIndex?.hasOpenOn(day) ?? false,
                    habitReached: habitIndex?.hasReachedOn(day) ?? false,
                    dayMood: dayMoods[dayKey],
                    highlightMaxWidth: scaleRowsWithWidth
                        ? wideHighlightMaxWidth
                        : null,
                  );
                },
          ),
        ),
      ],
    );
  }

  /// 按当前字体与缩放量出两位数周数（最大 53）的列宽，外加左右各 4dp 留白。
  static double _measureWeekNumberWidth(BuildContext context, TextStyle style) {
    final painter = TextPainter(
      text: TextSpan(text: '53', style: style),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final width = painter.width.ceilToDouble() + 8;
    painter.dispose();
    return width;
  }

  /// 是否显示农历：跟随语言时只在中文下显示。农历、节气名称来自换算库，
  /// 只有中文；英文界面需要时可在面板里手动打开。
  static bool showsLunar(CalendarLunarMode mode, String localeName) {
    return switch (mode) {
      CalendarLunarMode.always => true,
      CalendarLunarMode.never => false,
      CalendarLunarMode.locale => localeName.startsWith('zh'),
    };
  }

  /// 是否标出法定节假日：与农历同一套规则。放假安排只适用于中国大陆，
  /// 假日名也只有中文，跟随语言时英文界面不显示。
  static bool showsHolidays(CalendarLunarMode mode, String localeName) =>
      showsLunar(mode, localeName);

  /// 每周第一天对应的 [DateTime.weekday]（年视图与月视图保持同一起始日）。
  static int firstWeekdayOf(
    CalendarWeekStart weekStart,
    MaterialLocalizations localizations,
  ) {
    return switch (resolveStartingDayOfWeek(weekStart, localizations)) {
      StartingDayOfWeek.monday => DateTime.monday,
      StartingDayOfWeek.tuesday => DateTime.tuesday,
      StartingDayOfWeek.wednesday => DateTime.wednesday,
      StartingDayOfWeek.thursday => DateTime.thursday,
      StartingDayOfWeek.friday => DateTime.friday,
      StartingDayOfWeek.saturday => DateTime.saturday,
      StartingDayOfWeek.sunday => DateTime.sunday,
    };
  }

  /// 一周起始日：跟随语言时取 MaterialLocalizations 的语言区域数据（中文
  /// 周一、英文周日），旧版日历未设置该参数，所有语言都从周日开始。
  static StartingDayOfWeek resolveStartingDayOfWeek(
    CalendarWeekStart weekStart,
    MaterialLocalizations localizations,
  ) {
    return switch (weekStart) {
      CalendarWeekStart.monday => StartingDayOfWeek.monday,
      CalendarWeekStart.sunday => StartingDayOfWeek.sunday,
      CalendarWeekStart.locale => switch (localizations.firstDayOfWeekIndex) {
        0 => StartingDayOfWeek.sunday,
        1 => StartingDayOfWeek.monday,
        2 => StartingDayOfWeek.tuesday,
        3 => StartingDayOfWeek.wednesday,
        4 => StartingDayOfWeek.thursday,
        5 => StartingDayOfWeek.friday,
        _ => StartingDayOfWeek.saturday,
      },
    };
  }
}

class _CalendarMonthGridState extends State<CalendarMonthGrid> {
  /// Home 的 tab_calendar 是 PageStorageKey；若沿用路由的 bucket，
  /// TableCalendar 的页码会与外层列表的像素偏移共用同一个存储位置。
  /// 从年视图回到月视图时，0 会被当作第一页（1900 年），旧页码则会覆盖
  /// 新选的月份。这里截断祖先 key 的查找，让每次挂载都以 focusedDay 定位。
  final _pageStorageBucket = PageStorageBucket();

  @override
  Widget build(BuildContext context) {
    return PageStorage(
      bucket: _pageStorageBucket,
      child: MediaQuery.withClampedTextScaling(
        minScaleFactor: CalendarMonthGrid.minGridTextScale,
        maxScaleFactor: CalendarMonthGrid.maxGridTextScale,
        child: WidthLayoutBuilder(
          builder: (BuildContext context, double maxWidth) {
            if (!maxWidth.isFinite) {
              return widget._buildCalendar(context);
            }
            // 网格宽度取整：table_calendar 的 PageView 在小数宽度下翻页会
            // 触发 SliverFillViewport 的精度断言（debug 构建），桌面与部分
            // 手机的逻辑宽度常带小数（如 1183.2、334.4）。余下不到 1 的
            // 宽度分在两侧。
            final gridWidth = maxWidth.floorToDouble();
            return Center(
              child: SizedBox(
                width: gridWidth,
                child: widget._buildCalendar(context, gridWidth: gridWidth),
              ),
            );
          },
        ),
      ),
    );
  }
}
