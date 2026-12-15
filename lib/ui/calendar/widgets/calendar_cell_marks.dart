import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../widgets/qweather_icon.dart';
import '../models/calendar_display_options.dart';
import '../viewmodels/calendar_day_summary.dart';
import '../viewmodels/calendar_holiday_day.dart';
import '../viewmodels/calendar_lunar_day.dart';
import 'calendar_cell_layout.dart';
import 'calendar_photo_tile.dart';

/// 日期数字下方的小字：纪念日名称优先，其次是农历、节日与节气。
///
/// 纪念日是用户自己记下的日子，比历法上的节日更值得一眼看到；名称按节日
/// 配色（tertiary 加粗），过长时截断——320dp 窄屏的日期格只放得下四个字
/// 而不缩得过小，与“国庆节”“妈妈生日”同一字号；全名在选中那天的纪念日
/// 卡片里。不显示农历时没有小字行，纪念日改由数字左上的
/// 心形标出（见 [CalendarCellLeadingBadge]）。
abstract final class CalendarCellSubtitle {
  /// 名称最多占的宽度，以汉字宽为 1、拉丁字母等窄字符约 0.55 计。
  static const double maxTitleWidth = 4;

  static Widget? resolve(
    ColorScheme colorScheme, {
    required CalendarLunarDay? lunar,
    required String? anniversary,
    Color? onFill,
    bool isOutside = false,
    double photoProgress = 0,
  }) {
    if (lunar == null) {
      return null;
    }
    final kind = anniversary != null ? CalendarLunarKind.festival : lunar.kind;
    final text = anniversary != null
        ? shortTitle(anniversary)
        : lunar.cellLabel;
    final normalColor = CalendarCellLunarLabel.colorFor(
      colorScheme,
      kind,
      onFill: onFill,
      isOutside: isOutside,
    );
    final photoColor = Colors.white.withValues(alpha: isOutside ? 0.70 : 0.92);
    final color = photoProgress <= 0
        ? normalColor
        : Color.lerp(normalColor, photoColor, photoProgress)!;
    return CalendarCellLunarLabel(
      text: text,
      fontWeight: CalendarCellLunarLabel.fontWeightFor(kind),
      color: color,
      shadows: lerpCalendarPhotoShadows(
        kCalendarPhotoTextShadows,
        photoProgress,
      ),
    );
  }

  /// 放得下就写全名，否则截到最大宽度并以“…”结尾（“妈妈生日”写全，
  /// “结婚纪念日”写成“结婚纪…”）。
  static String shortTitle(String title) {
    final characters = title.trim().characters;
    double widthOf(String character) =>
        character.codeUnitAt(0) < 0x2E80 ? 0.55 : 1;
    final total = characters.fold<double>(0, (sum, c) => sum + widthOf(c));
    if (total <= maxTitleWidth) {
      return characters.toString();
    }
    final kept = StringBuffer();
    var width = 0.0;
    for (final character in characters) {
      width += widthOf(character);
      if (width > maxTitleWidth - 1) {
        break;
      }
      kept.write(character);
    }
    return '${kept.toString().trimRight()}…';
  }
}

/// 日期数字左上方的角标：一格只放一个，按重要程度取第一个。
///
/// 优先级：未解封胶囊的锁 > 休/班 > 纪念日心形 > 待办 > 打卡达成 > 天气。
/// 锁关系到内容是否可看，最先；休/班是这一天本身的属性，比“当天第一篇的
/// 天气”更该一眼看到；心形只在不显示农历时出现（显示农历时纪念日名称写在
/// 小字行）；待办是用户要做的事，排在天气之前；打卡达成是做到了的事，排在
/// 还没做的待办之后。
/// 角标与数字之间的间隙、槽位宽度以及窄格里的避让由 `CalendarCellHead`
/// 统一负责，这里只决定画什么和用什么颜色。
abstract final class CalendarCellLeadingBadge {
  static const double _slotHeight = 9;
  static const double _iconSize = 8;

  static Widget _centeredSlot(Widget child) => SizedBox(
    height: _slotHeight,
    child: Center(widthFactor: 1, child: child),
  );

  /// [onFill] 为选中/今天/热力/心情等有实色底的格子的前景色：彩色角标放在
  /// primary/tertiary 底上会撞色，统一改用前景色。[photoProgress] > 0 时按
  /// 照片淡入进度过渡到白色与 1.5dp 柔和投影（照片上一律白色）。
  static Widget? resolve(
    ColorScheme colorScheme, {
    required CalendarDisplayOptions options,
    required CalendarDaySummary? summary,
    required CalendarHolidayDay? holiday,
    required bool isOutside,
    bool anniversaryHeart = false,
    bool todoMark = false,
    bool habitMark = false,
    Color? onFill,
    double photoProgress = 0,
  }) {
    Color resolveColor(Color base) {
      final normal =
          onFill ?? (isOutside ? base.withValues(alpha: 0.45) : base);
      if (photoProgress <= 0) {
        return normal;
      }
      return Color.lerp(normal, Colors.white, photoProgress)!;
    }

    final shadows = lerpCalendarPhotoShadows(
      kCalendarPhotoIconShadows,
      photoProgress,
    );

    if (options.showCapsuleBadge && (summary?.hasLockedCapsule ?? false)) {
      return _centeredSlot(
        FaIcon(
          FontAwesomeIcons.lock,
          size: _iconSize,
          color: resolveColor(colorScheme.onSurfaceVariant),
          shadows: shadows,
        ),
      );
    }
    if (holiday != null) {
      return _centeredSlot(
        CalendarCellHolidayMark(
          isWork: holiday.isWork,
          color: resolveColor(
            holiday.isWork
                ? colorScheme.onSurfaceVariant
                : colorScheme.tertiary,
          ),
          shadows: shadows,
        ),
      );
    }
    if (anniversaryHeart) {
      return _centeredSlot(
        FaIcon(
          FontAwesomeIcons.solidHeart,
          size: _iconSize,
          color: resolveColor(colorScheme.tertiary),
          shadows: shadows,
        ),
      );
    }
    if (todoMark) {
      return _centeredSlot(
        FaIcon(
          FontAwesomeIcons.solidSquareCheck,
          size: _iconSize,
          color: resolveColor(colorScheme.primary),
          shadows: shadows,
        ),
      );
    }
    if (habitMark) {
      return _centeredSlot(
        FaIcon(
          FontAwesomeIcons.solidCircleCheck,
          size: _iconSize,
          color: resolveColor(colorScheme.primary),
          shadows: shadows,
        ),
      );
    }
    final weather = summary?.weather;
    if (summary != null && options.showWeatherBadge && weather != null) {
      return QWeatherIcon(
        iconCode: summary.weatherIconCode,
        weatherText: weather,
        size: _slotHeight,
        fallbackColor: resolveColor(colorScheme.onSurfaceVariant),
        shadows: shadows,
        semanticLabel: weather,
      );
    }
    return null;
  }
}

/// 法定节假日的“休”或调休上班的“班”。
///
/// 小号粗体单字，与锁、天气同挂在数字左上方（不放格子角上，见
/// [CalendarCellLayout]）。“休”用 tertiary，与节日小字同色系；“班”用
/// 弱化色——它提示的是“这天要上班”，不该比放假日更抢眼。字号不随系统
/// 字体缩放（与篇数上标一致），英文“Off/Work”放不下时在槽位内等比缩小。
class CalendarCellHolidayMark extends StatelessWidget {
  const CalendarCellHolidayMark({
    super.key,
    required this.isWork,
    required this.color,
    this.shadows,
  });

  final bool isWork;
  final Color color;
  final List<Shadow>? shadows;

  static Color colorFor(
    ColorScheme colorScheme, {
    required bool isWork,
    Color? onFill,
    bool isOutside = false,
  }) {
    if (onFill != null) {
      return onFill;
    }
    final base = isWork ? colorScheme.onSurfaceVariant : colorScheme.tertiary;
    return isOutside ? base.withValues(alpha: 0.45) : base;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(
        isWork ? l10n.calendarHolidayWorkMark : l10n.calendarHolidayRestMark,
        maxLines: 1,
        softWrap: false,
        textScaler: TextScaler.noScaling,
        style: TextStyle(
          fontSize: 8,
          height: 1,
          fontWeight: FontWeight.w700,
          color: color,
          shadows: shadows,
        ),
      ),
    );
  }
}
