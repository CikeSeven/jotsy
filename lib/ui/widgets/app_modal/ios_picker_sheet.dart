// UIDatePicker 及可嵌入单选面板的同一份配置。通道边界只接受合法年月日或时分，
// 不能让 DateTime 构造器把越界的 2 月 30 日等值自动滚入下个月。
import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import 'ios_system_modal.dart';

List<int> _day(DateTime day) => [day.year, day.month, day.day];

bool iosUses24Hours(BuildContext context) {
  final format = MaterialLocalizations.of(context).timeOfDayFormat(
    alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
  );
  return hourFormat(of: format) != HourFormat.h;
}

IosSheet<DateTime> iosDateSheet(
  BuildContext context, {
  required DateTime initial,
  required DateTime first,
  required DateTime last,
  String? title,
  String? cancel,
  String? confirm,
}) {
  const glyph = FontAwesomeIcons.calendarDays;
  return IosSheet(
    {
      'kind': 'date',
      'title': title ?? context.l10n.autoT0177,
      'cancel': cancel ?? context.l10n.commonCancel,
      'confirm': confirm ?? context.l10n.commonConfirm,
      'locale': Localizations.localeOf(context).toLanguageTag(),
      'initial': _day(initial),
      'first': _day(first),
      'last': _day(last),
      'alternate': MaterialLocalizations.of(context).calendarModeButtonLabel,
      'codePoint': glyph.codePoint,
      'fontFamily': glyph.fontFamily!,
    },
    (raw) {
      if (raw case [int y, int m, int d]) {
        if (y < first.year ||
            y > last.year ||
            m < 1 ||
            m > 12 ||
            d < 1 ||
            d > 31) {
          return null;
        }
        final day = DateTime(y, m, d);
        if (day.year == y &&
            day.month == m &&
            day.day == d &&
            !day.isBefore(first) &&
            !day.isAfter(last)) {
          return day;
        }
      }
      return null;
    },
  );
}

IosSheet<TimeOfDay> iosTimeSheet(
  BuildContext context, {
  required TimeOfDay initial,
  required bool use24Hour,
  String? title,
}) {
  const glyph = FontAwesomeIcons.keyboard;
  final material = MaterialLocalizations.of(context);
  return IosSheet(
    {
      'kind': 'time',
      'title': title ?? material.timePickerDialHelpText,
      'cancel': context.l10n.commonCancel,
      'confirm': context.l10n.commonConfirm,
      'locale': Localizations.localeOf(context).toLanguageTag(),
      'initial': [initial.hour, initial.minute],
      'use24Hour': use24Hour,
      'hourLabel': material.timePickerHourLabel,
      'minuteLabel': material.timePickerMinuteLabel,
      'alternate': material.inputTimeModeButtonLabel,
      'codePoint': glyph.codePoint,
      'fontFamily': glyph.fontFamily!,
    },
    (raw) {
      if (raw case [int h, int m] when h >= 0 && h < 24 && m >= 0 && m < 60) {
        return TimeOfDay(hour: h, minute: m);
      }
      return null;
    },
  );
}
