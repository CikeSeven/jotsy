// 单日与墙钟时刻共用入口。优先由 UIKit 整体呈现，通道不可用时沿用 Flutter
// 滚轮。这里不推算逻辑日、不写入，取消时连暂选值也不返回。
import 'package:flutter/cupertino.dart'
    show CupertinoDatePicker, CupertinoDatePickerMode;
import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../app/theme/app_breakpoints.dart';
import '../../app_surface/widgets/on_glass.dart';
import '../glass/ios_liquid_glass_surface.dart';
import '../keyboard_visibility.dart';
import 'app_modal_bottom_sheet.dart';
import 'ios_picker_sheet.dart';

Future<DateTime?> showAppDatePicker({
  required BuildContext context,
  required DateTime initialDate,
  required DateTime firstDate,
  required DateTime lastDate,
  String? helpText,
  String? cancelText,
  String? confirmText,
}) async {
  var date = DateUtils.dateOnly(initialDate);
  final first = DateUtils.dateOnly(firstDate);
  final last = DateUtils.dateOnly(lastDate);
  // Cupertino 年轮从公元 1 年起。更早的存量日期保留原选择器的边界处理。
  if (first.year >= 1 && IosLiquidGlassScope.enabledForOverlay(context)) {
    final caller = ModalRoute.of(context);
    final result = await _showWheel(
      context,
      title: helpText ?? context.l10n.autoT0177,
      cancelText: cancelText,
      confirmText: confirmText,
      initial: date,
      first: first,
      last: last,
    );
    if (result == null || !context.mounted || caller?.isCurrent == false) {
      return null;
    }
    date = DateUtils.dateOnly(result.value);
    if (!result.alternate) return date;
  }
  return showDatePicker(
    context: context,
    initialDate: date,
    firstDate: first,
    lastDate: last,
    locale: Localizations.localeOf(context),
    helpText: helpText,
    cancelText: cancelText,
    confirmText: confirmText,
  );
}

Future<TimeOfDay?> showAppTimePicker({
  required BuildContext context,
  required TimeOfDay initialTime,
  String? helpText,
  bool force24Hour = false,
}) async {
  var time = initialTime;
  final wheel = IosLiquidGlassScope.enabledForOverlay(context);
  if (wheel) {
    final caller = ModalRoute.of(context);
    final material = MaterialLocalizations.of(context);
    final result = await _showWheel(
      context,
      title: helpText ?? material.timePickerDialHelpText,
      // 滚轮只表达时分，不以“今天”为锚点，避免夏令时跳过某个小时。
      initial: DateTime.utc(2000, 1, 1, time.hour, time.minute),
      use24Hour: force24Hour || iosUses24Hours(context),
    );
    if (result == null || !context.mounted || caller?.isCurrent == false) {
      return null;
    }
    time = TimeOfDay.fromDateTime(result.value);
    if (!result.alternate) return time;
  }
  return showTimePicker(
    context: context,
    initialTime: time,
    initialEntryMode: wheel
        ? TimePickerEntryMode.input
        : TimePickerEntryMode.dial,
    helpText: helpText,
    builder: force24Hour
        ? (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
            child: child!,
          )
        : null,
  );
}

// 先退出面板再切换输入方式，避免两个弹层同时持有焦点或重复提交。
typedef _WheelResult = ({DateTime value, bool alternate});

Future<_WheelResult?> _showWheel(
  BuildContext context, {
  required String title,
  required DateTime initial,
  DateTime? first,
  DateTime? last,
  bool use24Hour = false,
  String? cancelText,
  String? confirmText,
}) {
  final date = first != null;
  // 只在当前路由里暂存，滚动过程中不逐帧刷新标题和平台视图。
  var pending = initial;
  final sheet = date
      ? iosDateSheet(
          context,
          initial: initial,
          first: first,
          last: last!,
          title: title,
          cancel: cancelText,
          confirm: confirmText,
        )
      : iosTimeSheet(
          context,
          initial: TimeOfDay.fromDateTime(initial),
          use24Hour: use24Hour,
          title: title,
        ).map((time) => DateTime.utc(2000, 1, 1, time.hour, time.minute));
  return showAppModalBottomSheet<_WheelResult>(
    context: context,
    iosSheet: sheet.map((value) => (value: value, alternate: false)),
    isScrollControlled: true,
    useSafeArea: true,
    useRootNavigator: true,
    showDragHandle: true,
    builder: (context) {
      final theme = Theme.of(context);
      final material = MaterialLocalizations.of(context);
      void close([_WheelResult? result]) {
        if (ModalRoute.isCurrentOf(context) == true) {
          Navigator.of(context).pop(result);
        }
      }

      return KeyboardInsetPadding(
        child: SafeArea(
          top: false,
          // 只限制前景列宽，不能给整张面板限宽，否则大屏手机两侧会露出遮罩。
          child: CenteredContent(
            maxWidth: AppContentWidth.prompt,
            child: SingleChildScrollView(
              padding: const EdgeInsets.only(bottom: 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsetsDirectional.only(
                      start: 24,
                      end: 16,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Semantics(
                            header: true,
                            child: Text(
                              title,
                              style: theme.textTheme.titleLarge,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: date
                              ? material.calendarModeButtonLabel
                              : material.inputTimeModeButtonLabel,
                          onPressed: () =>
                              close((value: pending, alternate: true)),
                          icon: FaIcon(
                            date
                                ? FontAwesomeIcons.calendarDays
                                : FontAwesomeIcons.keyboard,
                            size: 20,
                          ),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(
                    height: 216,
                    child: CupertinoDatePicker(
                      mode: date
                          ? CupertinoDatePickerMode.date
                          : CupertinoDatePickerMode.time,
                      initialDateTime: initial,
                      minimumDate: first,
                      maximumDate: last,
                      minimumYear: first?.year ?? 1,
                      maximumYear: last?.year,
                      use24hFormat: use24Hour,
                      showTimeSeparator: !date,
                      onDateTimeChanged: (value) => pending = value,
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                    child: Row(
                      children: [
                        Expanded(
                          child: TextButton(
                            style: TextButton.styleFrom(
                              minimumSize: const Size(0, 48),
                              foregroundColor:
                                  theme.colorScheme.onSurfaceVariant,
                              backgroundColor: OnGlass.wellColor(
                                theme.colorScheme,
                              ),
                            ),
                            onPressed: () => close(),
                            child: Text(
                              cancelText ?? context.l10n.commonCancel,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: FilledButton(
                            style: FilledButton.styleFrom(
                              minimumSize: const Size(0, 48),
                            ),
                            onPressed: () =>
                                close((value: pending, alternate: false)),
                            child: Text(
                              confirmText ?? context.l10n.commonConfirm,
                            ),
                          ),
                        ),
                      ],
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
