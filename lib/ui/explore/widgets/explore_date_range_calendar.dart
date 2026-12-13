import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:intl/intl.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../app/theme/expressive_motion.dart';

/// 探索页日期范围对话框里的日历选区视图：按月展示 6×7 固定网格并支持点击
/// 年月标题切到 12 年快选页。
///
/// 交互规则与 Material 日期范围选择器一致：
/// - 尚未选起点或已选完整区间时，点按某天开始新区间（该天为起点、终点清空）；
/// - 仅有起点时，点按早于起点的日期会重设起点，点按同日或更晚日期则完成区间。
class ExploreDateRangeCalendar extends StatefulWidget {
  const ExploreDateRangeCalendar({
    super.key,
    required this.startDate,
    required this.endDate,
    required this.firstDate,
    required this.lastDate,
    required this.currentDate,
    required this.firstWeekday,
    required this.onRangeChanged,
  });

  final DateTime? startDate;
  final DateTime? endDate;
  final DateTime firstDate;
  final DateTime lastDate;
  final DateTime currentDate;
  final int firstWeekday;
  final void Function(DateTime? start, DateTime? end) onRangeChanged;

  @override
  State<ExploreDateRangeCalendar> createState() =>
      _ExploreDateRangeCalendarState();
}

class _ExploreDateRangeCalendarState extends State<ExploreDateRangeCalendar> {
  static const int _yearsPerPage = 12;

  late DateTime _displayedMonth = _clampMonth(
    widget.startDate ?? widget.currentDate,
  );
  bool _pickingYear = false;
  late int _yearPageStart = _yearPageStartFor(_displayedMonth.year);

  @override
  void didUpdateWidget(covariant ExploreDateRangeCalendar oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 外部（如手动输入模式切回日历）改了起止日期时，把视图切到新起点所在月。
    if (widget.startDate != null && widget.startDate != oldWidget.startDate) {
      _displayedMonth = _clampMonth(widget.startDate!);
      _yearPageStart = _yearPageStartFor(_displayedMonth.year);
    }
  }

  DateTime _clampMonth(DateTime date) {
    final firstMonth = DateTime(widget.firstDate.year, widget.firstDate.month);
    final lastMonth = DateTime(widget.lastDate.year, widget.lastDate.month);
    final month = DateTime(date.year, date.month);
    if (month.isBefore(firstMonth)) return firstMonth;
    if (month.isAfter(lastMonth)) return lastMonth;
    return month;
  }

  int _yearPageStartFor(int year) {
    final minYear = widget.firstDate.year;
    final maxStart = (widget.lastDate.year - _yearsPerPage + 1).clamp(
      minYear,
      widget.lastDate.year,
    );
    return (year - 4).clamp(minYear, maxStart);
  }

  bool get _canPrevMonth => _displayedMonth.isAfter(
    DateTime(widget.firstDate.year, widget.firstDate.month),
  );

  bool get _canNextMonth => _displayedMonth.isBefore(
    DateTime(widget.lastDate.year, widget.lastDate.month),
  );

  bool get _canPrevYearPage => _yearPageStart > widget.firstDate.year;

  bool get _canNextYearPage =>
      _yearPageStart + _yearsPerPage - 1 < widget.lastDate.year;

  void _stepMonth(int delta) {
    setState(() {
      _displayedMonth = _clampMonth(
        DateTime(_displayedMonth.year, _displayedMonth.month + delta),
      );
    });
  }

  void _stepYearPage(int delta) {
    final minYear = widget.firstDate.year;
    final maxStart = (widget.lastDate.year - _yearsPerPage + 1).clamp(
      minYear,
      widget.lastDate.year,
    );
    setState(() {
      _yearPageStart = (_yearPageStart + delta * _yearsPerPage).clamp(
        minYear,
        maxStart,
      );
    });
  }

  void _toggleYearPicker() {
    setState(() {
      _pickingYear = !_pickingYear;
      if (_pickingYear) {
        _yearPageStart = _yearPageStartFor(_displayedMonth.year);
      }
    });
  }

  void _selectYear(int year) {
    setState(() {
      _displayedMonth = _clampMonth(DateTime(year, _displayedMonth.month));
      _pickingYear = false;
    });
  }

  void _tapDay(DateTime day) {
    final start = widget.startDate;
    final end = widget.endDate;
    if (start == null || end != null || day.isBefore(start)) {
      widget.onRangeChanged(day, null);
    } else {
      widget.onRangeChanged(start, day);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final materialL10n = MaterialLocalizations.of(context);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final monthLabel = DateFormat.yMMMM(
      l10n.localeName,
    ).format(_displayedMonth);
    final yearRangeEnd = (_yearPageStart + _yearsPerPage - 1).clamp(
      widget.firstDate.year,
      widget.lastDate.year,
    );
    final headerLabel = _pickingYear
        ? '$_yearPageStart – $yearRangeEnd'
        : monthLabel;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Row(
          children: <Widget>[
            TextButton(
              key: const ValueKey<String>('explore_date_range_year_toggle'),
              onPressed: _toggleYearPicker,
              style: TextButton.styleFrom(
                foregroundColor: colors.onSurface,
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                textStyle: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(headerLabel),
                  const SizedBox(width: 6),
                  FaIcon(
                    _pickingYear
                        ? FontAwesomeIcons.caretUp
                        : FontAwesomeIcons.caretDown,
                    size: 12,
                    color: colors.onSurfaceVariant,
                  ),
                ],
              ),
            ),
            const Spacer(),
            IconButton(
              tooltip: materialL10n.previousMonthTooltip,
              visualDensity: VisualDensity.compact,
              onPressed: _pickingYear
                  ? (_canPrevYearPage ? () => _stepYearPage(-1) : null)
                  : (_canPrevMonth ? () => _stepMonth(-1) : null),
              icon: const FaIcon(FontAwesomeIcons.angleLeft, size: 15),
            ),
            IconButton(
              tooltip: materialL10n.nextMonthTooltip,
              visualDensity: VisualDensity.compact,
              onPressed: _pickingYear
                  ? (_canNextYearPage ? () => _stepYearPage(1) : null)
                  : (_canNextMonth ? () => _stepMonth(1) : null),
              icon: const FaIcon(FontAwesomeIcons.angleRight, size: 15),
            ),
          ],
        ),
        const SizedBox(height: 6),
        AnimatedSwitcher(
          duration: ExpressiveMotion.duration(context, ExpressiveMotion.fast),
          switchInCurve: ExpressiveMotion.effects,
          switchOutCurve: ExpressiveMotion.exit,
          child: _pickingYear
              ? _buildYearGrid(context)
              : _buildMonthGrid(context, materialL10n),
        ),
      ],
    );
  }

  Widget _buildYearGrid(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final years = <int>[
      for (var i = 0; i < _yearsPerPage; i++)
        if (_yearPageStart + i <= widget.lastDate.year) _yearPageStart + i,
    ];
    return SizedBox(
      key: ValueKey<int>(_yearPageStart),
      height: 268,
      child: GridView.count(
        crossAxisCount: 3,
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
        childAspectRatio: 2.1,
        physics: const NeverScrollableScrollPhysics(),
        children: <Widget>[
          for (final year in years)
            _YearCell(
              year: year,
              selected: year == _displayedMonth.year,
              isCurrentYear: year == widget.currentDate.year,
              colors: colors,
              theme: theme,
              onTap: () => _selectYear(year),
            ),
        ],
      ),
    );
  }

  Widget _buildMonthGrid(
    BuildContext context,
    MaterialLocalizations materialL10n,
  ) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final narrowWeekdays = materialL10n.narrowWeekdays;
    final firstOfMonth = DateTime(_displayedMonth.year, _displayedMonth.month);
    final daysInMonth = DateTime(
      _displayedMonth.year,
      _displayedMonth.month + 1,
      0,
    ).day;
    final leading = (firstOfMonth.weekday - widget.firstWeekday + 7) % 7;

    return SizedBox(
      key: ValueKey<DateTime>(_displayedMonth),
      height: 268,
      child: Column(
        children: <Widget>[
          SizedBox(
            height: 28,
            child: Row(
              children: <Widget>[
                for (var i = 0; i < 7; i++)
                  Expanded(
                    child: Center(
                      child: Text(
                        // narrowWeekdays 从周日（下标 0）开始。
                        narrowWeekdays[(widget.firstWeekday + i) % 7],
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: colors.onSurfaceVariant,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          for (var week = 0; week < 6; week++)
            SizedBox(
              height: 40,
              child: Row(
                children: <Widget>[
                  for (var col = 0; col < 7; col++)
                    Expanded(
                      child: _buildDayCell(
                        context,
                        dayNumber: week * 7 + col - leading + 1,
                        daysInMonth: daysInMonth,
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildDayCell(
    BuildContext context, {
    required int dayNumber,
    required int daysInMonth,
  }) {
    if (dayNumber < 1 || dayNumber > daysInMonth) {
      return const SizedBox.shrink();
    }
    final day = DateTime(
      _displayedMonth.year,
      _displayedMonth.month,
      dayNumber,
    );
    final enabled =
        !day.isBefore(widget.firstDate) && !day.isAfter(widget.lastDate);
    final start = widget.startDate;
    final end = widget.endDate;
    final isStart = start != null && day == start;
    final isEnd = end != null && day == end;
    final hasSpan = start != null && end != null && start != end;
    final inRange = hasSpan && day.isAfter(start) && day.isBefore(end);
    final isToday = day == widget.currentDate;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final rangeBg = colors.primaryContainer.withValues(
      alpha: colors.brightness == Brightness.dark ? 0.55 : 0.75,
    );

    Widget? band;
    if (inRange) {
      band = ColoredBox(color: rangeBg);
    } else if (hasSpan && isStart) {
      band = Align(
        alignment: AlignmentDirectional.centerEnd,
        child: FractionallySizedBox(
          widthFactor: 0.5,
          heightFactor: 1,
          child: ColoredBox(color: rangeBg),
        ),
      );
    } else if (hasSpan && isEnd) {
      band = Align(
        alignment: AlignmentDirectional.centerStart,
        child: FractionallySizedBox(
          widthFactor: 0.5,
          heightFactor: 1,
          child: ColoredBox(color: rangeBg),
        ),
      );
    }

    final isEndpoint = isStart || isEnd;
    final textColor = !enabled
        ? colors.onSurface.withValues(alpha: 0.32)
        : isEndpoint
        ? colors.onPrimary
        : inRange
        ? colors.onPrimaryContainer
        : isToday
        ? colors.primary
        : colors.onSurface;

    return Stack(
      alignment: Alignment.center,
      children: <Widget>[
        if (band != null) Positioned.fill(top: 3, bottom: 3, child: band),
        Material(
          color: isEndpoint ? colors.primary : Colors.transparent,
          shape: CircleBorder(
            side: !isEndpoint && isToday
                ? BorderSide(color: colors.primary, width: 1.2)
                : BorderSide.none,
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: enabled ? () => _tapDay(day) : null,
            child: SizedBox(
              width: 34,
              height: 34,
              child: Center(
                child: Text(
                  '$dayNumber',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: textColor,
                    fontWeight: isEndpoint || isToday
                        ? FontWeight.w700
                        : FontWeight.w500,
                    fontFeatures: const <FontFeature>[
                      FontFeature.tabularFigures(),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _YearCell extends StatelessWidget {
  const _YearCell({
    required this.year,
    required this.selected,
    required this.isCurrentYear,
    required this.colors,
    required this.theme,
    required this.onTap,
  });

  final int year;
  final bool selected;
  final bool isCurrentYear;
  final ColorScheme colors;
  final ThemeData theme;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? colors.primary : Colors.transparent,
      shape: StadiumBorder(
        side: !selected && isCurrentYear
            ? BorderSide(color: colors.primary, width: 1.2)
            : BorderSide.none,
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Center(
          child: Text(
            '$year',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: selected
                  ? colors.onPrimary
                  : isCurrentYear
                  ? colors.primary
                  : colors.onSurface,
              fontWeight: selected || isCurrentYear
                  ? FontWeight.w700
                  : FontWeight.w500,
              fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
            ),
          ),
        ),
      ),
    );
  }
}
