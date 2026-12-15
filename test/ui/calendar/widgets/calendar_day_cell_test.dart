import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/app/theme/app_color_scheme.dart';
import 'package:node_diary/app/theme/expressive_surfaces.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/services/settings_service.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/calendar/models/calendar_display_options.dart';
import 'package:node_diary/ui/calendar/viewmodels/calendar_day_summary.dart';
import 'package:node_diary/ui/calendar/viewmodels/calendar_lunar_day.dart';
import 'package:node_diary/ui/calendar/widgets/calendar_cell_head.dart';
import 'package:node_diary/ui/calendar/widgets/calendar_day_cell.dart';
import 'package:node_diary/ui/calendar/widgets/calendar_day_cell_parts.dart';
import 'package:node_diary/ui/calendar/widgets/day_mood_face.dart';

void main() {
  const moods = SettingsService.defaultMoodOptions;
  final day = DateTime(2026, 3, 12);

  CalendarDaySummary summaryOf(List<DiaryCalendarMarker> markers) {
    return CalendarDaySummary.groupByDay(
      markers,
      now: DateTime(2026, 3, 15),
      moodOptions: moods,
    )[day]!;
  }

  DiaryCalendarMarker entry(int hour, {String? mood, int chars = 0}) {
    return DiaryCalendarMarker(
      diaryId: 'd$hour',
      createdAt: DateTime(2026, 3, 12, hour),
      moodEmoji: mood,
      wordCount: chars,
    );
  }

  Future<void> pumpCell(
    WidgetTester tester, {
    required CalendarDisplayOptions options,
    CalendarDaySummary? summary,
    bool isSelected = false,
    bool isToday = false,
    bool isWeekend = false,
    bool inRange = false,
    String? image,
    Brightness brightness = Brightness.light,
  }) {
    return tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(
          useMaterial3: true,
          colorSchemeSeed: const Color(0xFF1E6586),
          brightness: brightness,
        ),
        home: Center(
          child: SizedBox(
            width: 40,
            height: 52,
            child: CalendarDayCell(
              day: day,
              options: options,
              isToday: isToday,
              isSelected: isSelected,
              isOutside: false,
              isWeekend: isWeekend,
              inRange: inRange,
              summary: summary,
              image: image,
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('mood style shows the average or every entry', (tester) async {
    final summary = summaryOf(<DiaryCalendarMarker>[
      entry(8, mood: moods[0]),
      entry(9, mood: moods[9]),
    ]);

    await pumpCell(
      tester,
      options: const CalendarDisplayOptions(),
      summary: summary,
    );
    expect(find.text(moods[5]), findsOneWidget);
    expect(find.text(moods[0]), findsNothing);

    await pumpCell(
      tester,
      options: const CalendarDisplayOptions(
        moodAggregation: CalendarMoodAggregation.each,
      ),
      summary: summary,
    );
    expect(find.text(moods[0]), findsOneWidget);
    expect(find.text(moods[9]), findsOneWidget);
  });

  testWidgets('count badge follows its switch', (tester) async {
    final summary = summaryOf(<DiaryCalendarMarker>[entry(8), entry(9)]);

    await pumpCell(
      tester,
      options: const CalendarDisplayOptions(cellStyle: CalendarCellStyle.tags),
      summary: summary,
    );
    expect(find.text('2'), findsOneWidget);

    await pumpCell(
      tester,
      options: const CalendarDisplayOptions(
        cellStyle: CalendarCellStyle.tags,
        showCountBadge: false,
      ),
      summary: summary,
    );
    expect(find.text('2'), findsNothing);
  });

  testWidgets('one mark per entry makes the count badge redundant', (
    tester,
  ) async {
    const dots = CalendarDisplayOptions(cellStyle: CalendarCellStyle.dot);
    await pumpCell(
      tester,
      options: dots,
      summary: summaryOf(<DiaryCalendarMarker>[entry(8), entry(9)]),
    );
    expect(find.byType(CalendarCellCountMark), findsNothing);

    // 超过 3 个记号的上限时仍要标出篇数。
    await pumpCell(
      tester,
      options: dots,
      summary: summaryOf(<DiaryCalendarMarker>[
        for (var hour = 8; hour < 12; hour++) entry(hour),
      ]),
    );
    expect(find.text('4'), findsOneWidget);

    await pumpCell(
      tester,
      options: const CalendarDisplayOptions(
        moodAggregation: CalendarMoodAggregation.each,
      ),
      summary: summaryOf(<DiaryCalendarMarker>[
        entry(8, mood: moods[1]),
        entry(9, mood: moods[8]),
      ]),
    );
    expect(find.byType(CalendarCellCountMark), findsNothing);

    // 照片样式没有照片时退回圆点，同样不重复标篇数。
    await pumpCell(
      tester,
      options: const CalendarDisplayOptions(cellStyle: CalendarCellStyle.photo),
      summary: summaryOf(<DiaryCalendarMarker>[entry(8), entry(9)]),
    );
    expect(find.byType(CalendarCellCountMark), findsNothing);
  });

  testWidgets('the count sits beside its day number without covering it', (
    tester,
  ) async {
    await pumpCell(
      tester,
      options: const CalendarDisplayOptions(cellStyle: CalendarCellStyle.tags),
      summary: summaryOf(<DiaryCalendarMarker>[entry(8), entry(9)]),
    );

    final number = tester.getRect(find.text('12'));
    final mark = tester.getRect(find.byType(CalendarCellCountMark));
    // 上标：在数字右侧紧贴、保持在数字字形顶部区域，且不遮挡数字。
    expect(mark.overlaps(number), isFalse);
    expect(mark.left - number.right, inInclusiveRange(0, 3));
    expect(
      mark.top,
      lessThanOrEqualTo(
        number.top + number.height * CalendarCellHead.trailingMaxDrop + 0.01,
      ),
    );
  });

  testWidgets('weekend shading tints weekend cells and numbers distinctly', (
    tester,
  ) async {
    Color? outerFill() {
      final outer = tester.widget<AnimatedContainer>(
        find.byType(AnimatedContainer).first,
      );
      return (outer.decoration! as BoxDecoration).color;
    }

    Color? numberColor() => tester.widget<Text>(find.text('12')).style?.color;

    await pumpCell(
      tester,
      options: const CalendarDisplayOptions(highlightWeekends: true),
      isWeekend: true,
    );
    final colorScheme = Theme.of(
      tester.element(find.byType(CalendarDayCell)),
    ).colorScheme;
    expect(outerFill(), CalendarDayCell.weekendColor(colorScheme));
    expect(numberColor(), CalendarDayCell.weekendForeground(colorScheme));

    await pumpCell(
      tester,
      options: const CalendarDisplayOptions(),
      isWeekend: true,
    );
    expect(outerFill()!.a, 0);
    expect(numberColor(), colorScheme.onSurface);

    // 范围中间铺 primary 浅底，数字回到 onSurface，不误套周末文字色。
    await pumpCell(
      tester,
      options: const CalendarDisplayOptions(highlightWeekends: true),
      isWeekend: true,
      inRange: true,
    );
    await tester.pumpAndSettle();
    expect(outerFill(), CalendarDayCell.rangeColor(colorScheme));
    expect(numberColor(), colorScheme.onSurface);

    // 选中仍以 primary 填充为准。
    await pumpCell(
      tester,
      options: const CalendarDisplayOptions(highlightWeekends: true),
      isWeekend: true,
      isSelected: true,
    );
    await tester.pumpAndSettle();
    expect(outerFill(), colorScheme.primary);
    expect(numberColor(), colorScheme.onPrimary);
  });

  testWidgets('heat cells keep their data color and foreground on weekends', (
    tester,
  ) async {
    const options = CalendarDisplayOptions(
      cellStyle: CalendarCellStyle.heat,
      highlightWeekends: true,
    );
    List<Color?> fills() => tester
        .widgetList<AnimatedContainer>(find.byType(AnimatedContainer))
        .map((container) => (container.decoration as BoxDecoration?)?.color)
        .toList();

    await pumpCell(tester, options: options, isWeekend: true);
    final colorScheme = Theme.of(
      tester.element(find.byType(CalendarDayCell)),
    ).colorScheme;
    expect(fills(), contains(CalendarDayCell.weekendColor(colorScheme)));
    expect(
      tester.widget<Text>(find.text('12')).style?.color,
      CalendarDayCell.weekendForeground(colorScheme),
    );

    await pumpCell(
      tester,
      options: options,
      isWeekend: true,
      summary: summaryOf(<DiaryCalendarMarker>[entry(8)]),
    );
    expect(fills(), contains(CalendarDayCell.heatColorFor(colorScheme, 1)));
    expect(fills(), isNot(contains(CalendarDayCell.weekendColor(colorScheme))));
    expect(
      tester.widget<Text>(find.text('12')).style?.color,
      anyOf(colorScheme.onPrimary, colorScheme.onSurface),
    );
  });

  test('weekend shading stays clearly distinct from heat level 1 across '
      'all theme families and brightness modes', () {
    const seeds = <Color>[
      Color(0xFF1E6586),
      Color(0xFFE53935),
      Color(0xFFEC407A),
      Color(0xFFFB8C00),
      Color(0xFFFBC02D),
      Color(0xFF43A047),
      Color(0xFF00ACC1),
      Color(0xFF1565C0),
      Color(0xFF8E24AA),
      Color(0xFF6D4C41),
      Color(0xFF757575),
      Color(kMonochromeThemeSeedValue),
    ];

    (double, double, double) toLab(Color c) {
      double linearize(double v) => v <= 0.04045
          ? v / 12.92
          : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
      final r = linearize(c.r);
      final g = linearize(c.g);
      final b = linearize(c.b);
      final x = (r * 0.4124564 + g * 0.3575761 + b * 0.1804375) / 0.95047;
      final y = (r * 0.2126729 + g * 0.7151522 + b * 0.0721750) / 1.00000;
      final z = (r * 0.0193339 + g * 0.1191920 + b * 0.9503041) / 1.08883;
      double f(double t) =>
          t > 0.008856 ? math.pow(t, 1 / 3).toDouble() : 7.787 * t + 16 / 116;
      final fx = f(x);
      final fy = f(y);
      final fz = f(z);
      return (116 * fy - 16, 500 * (fx - fy), 200 * (fy - fz));
    }

    double deltaE(Color a, Color b) {
      final (l1, a1, b1) = toLab(a);
      final (l2, a2, b2) = toLab(b);
      return math.sqrt(
        (l1 - l2) * (l1 - l2) + (a1 - a2) * (a1 - a2) + (b1 - b2) * (b1 - b2),
      );
    }

    double contrastRatio(Color a, Color b) {
      final l1 = a.computeLuminance();
      final l2 = b.computeLuminance();
      return (math.max(l1, l2) + 0.05) / (math.min(l1, l2) + 0.05);
    }

    for (final brightness in Brightness.values) {
      for (final seed in seeds) {
        final scheme = appColorSchemeFromSeed(seed, brightness);
        final card = ExpressiveSurfaces.cardColor(scheme);
        final weekend = Color.alphaBlend(
          CalendarDayCell.weekendColor(scheme),
          card,
        );
        final heat1 = Color.alphaBlend(
          CalendarDayCell.heatColorFor(scheme, 1),
          card,
        );
        final reason =
            '${brightness.name} seed=${seed.toARGB32().toRadixString(16)}';
        expect(
          deltaE(weekend, heat1),
          greaterThanOrEqualTo(10.0),
          reason: reason,
        );
        expect(
          contrastRatio(weekend, CalendarDayCell.weekendForeground(scheme)),
          greaterThanOrEqualTo(4.5),
          reason: reason,
        );
      }
    }
  });

  testWidgets('a sealed capsule shows only the lock', (tester) async {
    final summary = summaryOf(<DiaryCalendarMarker>[
      DiaryCalendarMarker(
        diaryId: 'capsule',
        createdAt: DateTime(2026, 3, 12, 8),
        moodEmoji: moods[9],
        capsuleUnlockAt: DateTime(2026, 3, 30),
      ),
    ]);

    await pumpCell(
      tester,
      options: const CalendarDisplayOptions(),
      summary: summary,
    );

    expect(find.byIcon(FontAwesomeIcons.lock.data), findsOneWidget);
    expect(find.text(moods[9]), findsNothing);
  });

  for (final brightness in Brightness.values) {
    testWidgets('heat cells tint by level with readable numbers '
        '(${brightness.name})', (tester) async {
      final summary = summaryOf(<DiaryCalendarMarker>[entry(8, chars: 900)]);

      await pumpCell(
        tester,
        options: const CalendarDisplayOptions(
          cellStyle: CalendarCellStyle.heat,
          heatBasis: CalendarHeatBasis.words,
        ),
        summary: summary,
        brightness: brightness,
      );

      final colorScheme = Theme.of(
        tester.element(find.byType(CalendarDayCell)),
      ).colorScheme;
      final expected = CalendarDayCell.heatColorFor(colorScheme, 3);
      final tinted = tester
          .widgetList<AnimatedContainer>(find.byType(AnimatedContainer))
          .map((container) => (container.decoration as BoxDecoration?)?.color)
          .contains(expected);
      expect(tinted, isTrue);

      final number = tester.widget<Text>(find.text('12'));
      expect(
        number.style?.color,
        anyOf(colorScheme.onPrimary, colorScheme.onSurface),
      );
    });
  }

  testWidgets('photo style falls back to dots when the day has no photo', (
    tester,
  ) async {
    final summary = summaryOf(<DiaryCalendarMarker>[entry(8)]);
    const options = CalendarDisplayOptions(cellStyle: CalendarCellStyle.photo);

    await pumpCell(tester, options: options, summary: summary);
    expect(find.byType(Image), findsNothing);

    await pumpCell(
      tester,
      options: options,
      summary: summary,
      image: '/does/not/exist.jpg',
    );
    expect(find.byType(Image), findsOneWidget);
    expect(find.text('12'), findsOneWidget);
  });

  testWidgets('selection keeps the same rounded shape in every style', (
    tester,
  ) async {
    for (final style in CalendarCellStyle.values) {
      await pumpCell(
        tester,
        options: CalendarDisplayOptions(cellStyle: style),
        summary: summaryOf(<DiaryCalendarMarker>[entry(8)]),
        isSelected: true,
      );
      await tester.pumpAndSettle();
      final outer = tester.widget<AnimatedContainer>(
        find.byType(AnimatedContainer).first,
      );
      final decoration = outer.decoration! as BoxDecoration;
      expect(
        decoration.borderRadius,
        BorderRadius.circular(14),
        reason: '$style',
      );
      expect(decoration.shape, BoxShape.rectangle, reason: '$style');
    }
  });

  testWidgets('every style aligns its 15sp tabular number at 8dp from top', (
    tester,
  ) async {
    final lunar = CalendarLunarDay.of(day);
    final summary = summaryOf(<DiaryCalendarMarker>[
      entry(8, mood: moods[7], chars: 900),
      entry(9, mood: moods[7], chars: 900),
    ]);

    Future<Rect> measureNumberTop({
      required CalendarDisplayOptions options,
      CalendarDaySummary? daySummary,
      DayMood? dayMood,
      String? image,
      bool isSelected = false,
      bool isToday = false,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: ThemeData(
            useMaterial3: true,
            colorSchemeSeed: const Color(0xFF1E6586),
          ),
          home: Center(
            child: SizedBox(
              width: 52,
              height: 60,
              child: CalendarDayCell(
                day: day,
                options: options,
                isToday: isToday,
                isSelected: isSelected,
                isOutside: false,
                isWeekend: false,
                summary: daySummary,
                image: image,
                lunar: lunar,
                dayMood: dayMood,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final cellRect = tester.getRect(find.byType(CalendarDayCell));
      final numberWidget = tester.widget<Text>(find.text('12'));
      expect(numberWidget.style?.fontSize, 15);
      expect(numberWidget.style?.height, 1.2);
      expect(
        numberWidget.style?.fontFeatures,
        contains(const FontFeature.tabularFigures()),
      );
      expect(
        numberWidget.style?.fontWeight,
        isSelected || isToday ? FontWeight.w700 : FontWeight.w500,
      );
      final numberRect = tester.getRect(find.text('12'));
      expect(numberRect.top - cellRect.top, moreOrLessEquals(8, epsilon: 0.01));
      return numberRect;
    }

    await measureNumberTop(
      options: const CalendarDisplayOptions(cellStyle: CalendarCellStyle.dot),
      daySummary: summary,
    );
    await measureNumberTop(
      options: const CalendarDisplayOptions(cellStyle: CalendarCellStyle.mood),
      daySummary: summary,
    );
    await measureNumberTop(
      options: const CalendarDisplayOptions(cellStyle: CalendarCellStyle.tags),
      daySummary: summary,
    );
    await measureNumberTop(
      options: const CalendarDisplayOptions(cellStyle: CalendarCellStyle.heat),
      daySummary: summary,
    );
    await measureNumberTop(
      options: const CalendarDisplayOptions(cellStyle: CalendarCellStyle.photo),
      daySummary: summary,
      image: '/does/not/exist.jpg',
    );
    await measureNumberTop(
      options: const CalendarDisplayOptions(cellStyle: CalendarCellStyle.dot),
      dayMood: DayMood.great,
    );
    await measureNumberTop(
      options: const CalendarDisplayOptions(cellStyle: CalendarCellStyle.dot),
    );
    await measureNumberTop(
      options: const CalendarDisplayOptions(cellStyle: CalendarCellStyle.dot),
      isToday: true,
    );
    await measureNumberTop(
      options: const CalendarDisplayOptions(cellStyle: CalendarCellStyle.dot),
      isSelected: true,
    );
  });

  testWidgets('lunar subtitle uses 9.5sp typography, weights and colors', (
    tester,
  ) async {
    Future<(Text, ColorScheme, Rect, Rect)> pumpLunar(
      DateTime target, {
      bool isOutside = false,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(
            useMaterial3: true,
            colorSchemeSeed: const Color(0xFF1E6586),
          ),
          home: Center(
            child: SizedBox(
              width: 52,
              height: 60,
              child: CalendarDayCell(
                day: target,
                options: const CalendarDisplayOptions(
                  cellStyle: CalendarCellStyle.dot,
                ),
                isToday: false,
                isSelected: false,
                isOutside: isOutside,
                isWeekend: false,
                lunar: CalendarLunarDay.of(target),
              ),
            ),
          ),
        ),
      );
      final lunar = CalendarLunarDay.of(target);
      final cellRect = tester.getRect(find.byType(CalendarDayCell));
      final labelRect = tester.getRect(find.text(lunar.cellLabel));
      final text = tester.widget<Text>(find.text(lunar.cellLabel));
      final scheme = Theme.of(
        tester.element(find.byType(CalendarDayCell)),
      ).colorScheme;
      return (text, scheme, cellRect, labelRect);
    }

    // 2026-12-07 大雪（节气）：primary + w700，位于数字（8+18）下方 1dp = 27dp。
    final (term, scheme, cellRect, termRect) = await pumpLunar(
      DateTime(2026, 12, 7),
    );
    expect(term.style?.fontSize, 9.5);
    expect(term.style?.color, scheme.primary);
    expect(term.style?.fontWeight, FontWeight.w700);
    expect(termRect.top - cellRect.top, moreOrLessEquals(27, epsilon: 0.1));

    // 2026-12-09 十一月（农历月首）：onSurface + w500。
    final (monthStart, _, _, _) = await pumpLunar(DateTime(2026, 12, 9));
    expect(monthStart.style?.color, scheme.onSurface);
    expect(monthStart.style?.fontWeight, FontWeight.w500);

    // 2027-01-01 元旦（月外节日）：tertiary 45% + w700。
    final (outFest, _, _, _) = await pumpLunar(
      DateTime(2027, 1, 1),
      isOutside: true,
    );
    expect(outFest.style?.color, scheme.tertiary.withValues(alpha: 0.45));
    expect(outFest.style?.fontWeight, FontWeight.w700);
  });

  testWidgets('bottom indicator sits 7dp above cell bottom and mood face '
      'starts at 29dp from top', (tester) async {
    final summary = summaryOf(<DiaryCalendarMarker>[entry(8), entry(9)]);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(
          useMaterial3: true,
          colorSchemeSeed: const Color(0xFF1E6586),
        ),
        home: Center(
          child: SizedBox(
            width: 52,
            height: 60,
            child: CalendarDayCell(
              day: day,
              options: const CalendarDisplayOptions(
                cellStyle: CalendarCellStyle.dot,
              ),
              isToday: false,
              isSelected: false,
              isOutside: true,
              isWeekend: false,
              summary: summary,
              lunar: CalendarLunarDay.of(day),
            ),
          ),
        ),
      ),
    );
    final cellRect = tester.getRect(find.byType(CalendarDayCell));
    final dotsWidget = tester.widget<CalendarCellDots>(
      find.byType(CalendarCellDots),
    );
    final colorScheme = Theme.of(
      tester.element(find.byType(CalendarDayCell)),
    ).colorScheme;
    expect(dotsWidget.color, colorScheme.primary.withValues(alpha: 0.45));
    final dotsRect = tester.getRect(find.byType(CalendarCellDots));
    // 10dp 指示物带贴底 7dp -> 中线距格底 12dp。
    expect(
      cellRect.bottom - dotsRect.center.dy,
      moreOrLessEquals(12, epsilon: 0.1),
    );

    // 心情格：60 高下脸为 24×24，顶边在格顶下 29dp；52 高下脸为 16×16。
    for (final (cellHeight, expectedFace) in <(double, double)>[
      (60, 24),
      (52, 16),
    ]) {
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: ThemeData(
            useMaterial3: true,
            colorSchemeSeed: const Color(0xFF1E6586),
          ),
          home: Center(
            child: SizedBox(
              width: 52,
              height: cellHeight,
              child: CalendarDayCell(
                day: day,
                options: const CalendarDisplayOptions(
                  cellStyle: CalendarCellStyle.dot,
                ),
                isToday: false,
                isSelected: false,
                isOutside: false,
                isWeekend: false,
                dayMood: DayMood.great,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final moodCell = tester.getRect(find.byType(CalendarDayCell));
      final faceRect = tester.getRect(find.byType(DayMoodFace));
      expect(faceRect.width, moreOrLessEquals(expectedFace, epsilon: 0.1));
      expect(faceRect.height, moreOrLessEquals(expectedFace, epsilon: 0.1));
      expect(faceRect.top - moodCell.top, moreOrLessEquals(29, epsilon: 0.1));
      expect(
        moodCell.bottom - faceRect.bottom,
        moreOrLessEquals(7, epsilon: 0.1),
      );
    }
  });
}
