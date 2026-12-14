import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:image/image.dart' as img;
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/services/settings_service.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/calendar/models/calendar_display_options.dart';
import 'package:node_diary/ui/calendar/viewmodels/calendar_day_summary.dart';
import 'package:node_diary/ui/calendar/viewmodels/calendar_lunar_day.dart';
import 'package:node_diary/ui/calendar/widgets/calendar_cell_head.dart';
import 'package:node_diary/ui/calendar/widgets/calendar_day_cell.dart';
import 'package:node_diary/ui/calendar/widgets/calendar_day_cell_parts.dart';
import 'package:node_diary/ui/calendar/widgets/calendar_mood_tile.dart';
import 'package:node_diary/ui/widgets/qweather_icon.dart';

import '../../../support/expressive_test_theme.dart';

/// 角标的外接框四角都在圆角矩形 [shape] 之内（容差 0.01dp）。
bool _inside(RRect shape, Rect box) {
  final tolerant = shape.inflate(0.01);
  return <Offset>[
    box.topLeft,
    box.topRight,
    box.bottomLeft,
    box.bottomRight,
  ].every(tolerant.contains);
}

void main() {
  const options = CalendarDisplayOptions(showWeatherBadge: true);

  CalendarDaySummary weatherSummary(DateTime day, {int entries = 1}) {
    return CalendarDaySummary.groupByDay(
      <DiaryCalendarMarker>[
        for (var i = 0; i < entries; i++)
          DiaryCalendarMarker(
            diaryId: 'cloudy-$i',
            createdAt: day.add(Duration(hours: 8 + i)),
            weather: i == 0 ? '多云' : null,
            weatherIconCode: i == 0 ? '101' : null,
          ),
      ],
      now: day.add(const Duration(hours: 20)),
      moodOptions: SettingsService.defaultMoodOptions,
    )[day]!;
  }

  Future<void> pumpCell(
    WidgetTester tester, {
    required DateTime day,
    required Size size,
    CalendarDisplayOptions cellOptions = options,
    CalendarDaySummary? summary,
    String? image,
    bool isSelected = true,
    bool lunar = true,
    String? anniversary,
    DayMood? dayMood,
    double? highlightMaxWidth,
    Brightness brightness = Brightness.light,
    double textScale = 1,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh'),
        theme: expressiveTestTheme(brightness),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: MediaQuery.withClampedTextScaling(
          minScaleFactor: textScale,
          maxScaleFactor: textScale,
          child: Center(
            child: SizedBox.fromSize(
              size: size,
              child: CalendarDayCell(
                day: day,
                options: cellOptions,
                isToday: false,
                isSelected: isSelected,
                isOutside: false,
                isWeekend: false,
                summary: summary,
                image: image,
                lunar: lunar ? CalendarLunarDay.of(day) : null,
                anniversary: anniversary,
                dayMood: dayMood,
                highlightMaxWidth: highlightMaxWidth,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  late Directory tempDir;
  late String samplePhotoPath;

  setUpAll(() {
    tempDir = Directory.systemTemp.createTempSync('calendar_cell_head_test_');
    final sample = img.Image(width: 24, height: 24);
    img.fill(sample, color: img.ColorRgb8(120, 140, 160));
    final file = File('${tempDir.path}/sample.png')
      ..writeAsBytesSync(img.encodePng(sample));
    samplePhotoPath = file.path;
  });

  tearDownAll(() {
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  setUp(CalendarPhotoLuminanceCache.clear);

  /// 填充形态的底色：外层 AnimatedContainer，14dp 圆角。
  RRect fillShape(WidgetTester tester) => RRect.fromRectAndRadius(
    tester.getRect(find.byType(AnimatedContainer).first),
    const Radius.circular(14),
  );

  group('CalendarCellHead in day cells', () {
    testWidgets('a weather badge on a narrow phone cell stays inside the '
        'rounded fill and beside the number', (tester) async {
      // 窄屏手机（约 360dp）显示农历时的一格：角标收在 14dp 圆角底色之内，
      // 紧贴数字左侧且不压住数字（#312）。
      final day = DateTime(2026, 11, 5);
      await pumpCell(
        tester,
        day: day,
        size: const Size(42.7, 60),
        summary: weatherSummary(day),
      );

      final badge = tester.getRect(find.byType(QWeatherIcon));
      final number = tester.getRect(find.text('5'));
      expect(_inside(fillShape(tester), badge), isTrue);
      // 紧贴数字左侧、不压住数字；Ahem 15sp 方块字形较宽时允许温和等比缩小。
      expect(
        badge.width,
        inInclusiveRange(9 * CalendarCellHead.minBadgeScale - 0.01, 9.01),
      );
      expect(
        badge.right,
        moreOrLessEquals(number.left - CalendarCellHead.badgeGap),
      );
      expect(badge.top, greaterThanOrEqualTo(number.top - 0.01));
      expect(badge.center.dy, lessThanOrEqualTo(number.center.dy + 0.01));
    });

    testWidgets('badges keep their place beside the number when the cell '
        'has room', (tester) async {
      final day = DateTime(2026, 11, 14);
      await pumpCell(
        tester,
        day: day,
        size: const Size(90, 84),
        summary: weatherSummary(day),
        highlightMaxWidth: 64,
      );

      final badge = tester.getRect(find.byType(QWeatherIcon));
      final number = tester.getRect(find.text('14'));
      expect(badge.size, const Size(9, 9));
      expect(
        badge.right,
        moreOrLessEquals(number.left - CalendarCellHead.badgeGap),
      );
      expect(
        badge.top,
        moreOrLessEquals(number.top - CalendarCellHead.leadingRise),
      );
    });

    testWidgets('a badge on a narrow mood tile stays inside the mood colour', (
      tester,
    ) async {
      // 心情格数字固定在格顶 8dp，纪念日心形收进 10.5dp 心情底色圆角之内。
      await pumpCell(
        tester,
        day: DateTime(2026, 11, 5),
        size: const Size(42.7, 60),
        lunar: false,
        anniversary: '纪念日',
        dayMood: DayMood.good,
      );

      final heart = tester.getRect(find.byType(FaIcon));
      final number = tester.getRect(find.text('5'));
      final tile = RRect.fromRectAndRadius(
        tester.getRect(find.byType(CalendarMoodTile)),
        const Radius.circular(CalendarDayCell.innerRadius),
      );
      expect(_inside(tile, heart), isTrue);
      expect(heart.right, lessThanOrEqualTo(number.left));
      expect(heart.overlaps(number), isFalse);
    });

    Future<void> waitForPhoto(WidgetTester tester, String path) async {
      for (var i = 0; i < 40; i++) {
        if (CalendarPhotoLuminanceCache.get(path) != null) {
          break;
        }
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump();
      }
      await tester.pumpAndSettle();
    }

    for (final brightness in Brightness.values) {
      testWidgets(
        'a narrow photo cell overlays head directly at 8dp with badges inside '
        '(${brightness.name})',
        (tester) async {
          // 360dp 手机开周数列时一格约 44.3×56dp：照片铺满整格，数字组直接叠在
          // 照片上（距外格顶 8dp），两侧角标全部收在 10.5dp 照片圆角之内。
          final day = DateTime(2026, 11, 5);
          const photoOptions = CalendarDisplayOptions(
            cellStyle: CalendarCellStyle.photo,
            showWeatherBadge: true,
            showCountBadge: true,
          );
          await pumpCell(
            tester,
            day: day,
            size: const Size(44.3, 56),
            cellOptions: photoOptions,
            summary: weatherSummary(day, entries: 8),
            image: samplePhotoPath,
            isSelected: false,
            brightness: brightness,
          );
          await waitForPhoto(tester, samplePhotoPath);

          final cellRect = tester.getRect(find.byType(CalendarDayCell));
          final tileRect = tester.getRect(find.byType(CalendarCellPhotoTile));
          final tileShape = RRect.fromRectAndRadius(
            tileRect,
            const Radius.circular(CalendarDayCell.innerRadius),
          );
          final weather = tester.getRect(find.byType(QWeatherIcon));
          final count = tester.getRect(find.byType(CalendarCellCountMark));
          final number = tester.getRect(find.text('5'));

          expect(number.top - cellRect.top, moreOrLessEquals(8, epsilon: 0.1));
          expect(_inside(tileShape, weather), isTrue);
          // 篇数上标字框顶部有 20% 留白，按实际墨迹矩形检查是否落在圆角内。
          final countInk = Rect.fromLTRB(
            count.left,
            count.top + count.height * CalendarCellHead.trailingInkTop,
            count.right,
            count.bottom,
          );
          expect(_inside(tileShape, countInk), isTrue);
          expect(weather.overlaps(number), isFalse);
          expect(count.overlaps(number), isFalse);

          // 选中态：照片仍全幅铺满、数字与篇数保持白色（字重切到 w700），
          // 外圈切到 2dp primary 描边。
          await pumpCell(
            tester,
            day: day,
            size: const Size(44.3, 56),
            cellOptions: photoOptions,
            summary: weatherSummary(day, entries: 8),
            image: samplePhotoPath,
            isSelected: true,
            brightness: brightness,
          );
          final colorScheme = Theme.of(
            tester.element(find.byType(CalendarDayCell)),
          ).colorScheme;
          final outer = tester.widget<AnimatedContainer>(
            find.byType(AnimatedContainer).first,
          );
          final outerBorder =
              (outer.decoration! as BoxDecoration).border! as Border;
          expect(outerBorder.top.color, colorScheme.primary);
          expect(
            tester.widget<Text>(find.text('5')).style?.color,
            Colors.white,
          );
          expect(
            tester.widget<Text>(find.text('5')).style?.fontWeight,
            FontWeight.w700,
          );
          expect(
            tester.widget<Text>(find.text('8')).style?.color,
            Colors.white,
          );
        },
      );
    }

    testWidgets('a four-character anniversary on a photo cell shrinks only the '
        'subtitle without moving or shrinking the day number', (tester) async {
      final day = DateTime(2026, 11, 20);
      const photoOptions = CalendarDisplayOptions(
        cellStyle: CalendarCellStyle.photo,
        showCountBadge: true,
      );
      await pumpCell(
        tester,
        day: day,
        size: const Size(44.3, 56),
        cellOptions: photoOptions,
        summary: weatherSummary(day, entries: 3),
        image: samplePhotoPath,
        isSelected: false,
      );
      await waitForPhoto(tester, samplePhotoPath);
      final normalNumber = tester.getRect(find.text('20'));

      await pumpCell(
        tester,
        day: day,
        size: const Size(44.3, 56),
        cellOptions: photoOptions,
        summary: weatherSummary(day, entries: 3),
        image: samplePhotoPath,
        anniversary: '奶奶生日',
        isSelected: false,
      );
      final anniversaryNumber = tester.getRect(find.text('20'));
      final tileRect = tester.getRect(find.byType(CalendarCellPhotoTile));
      final labelRect = tester.getRect(find.text('奶奶生日'));

      expect(
        anniversaryNumber.top,
        moreOrLessEquals(normalNumber.top, epsilon: 0.01),
      );
      expect(
        anniversaryNumber.height,
        moreOrLessEquals(normalNumber.height, epsilon: 0.01),
      );
      expect(labelRect.left, greaterThan(tileRect.left));
      expect(labelRect.right, lessThan(tileRect.right));
    });

    testWidgets('large standalone text on a photo cell stays bounded inside '
        'the tile without overflow', (tester) async {
      final day = DateTime(2026, 11, 27);
      await pumpCell(
        tester,
        day: day,
        size: const Size(44.3, 56),
        cellOptions: const CalendarDisplayOptions(
          cellStyle: CalendarCellStyle.photo,
          showWeatherBadge: true,
          showCountBadge: true,
        ),
        summary: weatherSummary(day, entries: 8),
        image: samplePhotoPath,
        isSelected: false,
        textScale: 2,
      );
      await waitForPhoto(tester, samplePhotoPath);

      final tileRect = tester.getRect(find.byType(CalendarCellPhotoTile));
      final headRect = tester.getRect(find.byType(CalendarCellHead));
      expect(headRect.bottom, lessThanOrEqualTo(tileRect.bottom));
      expect(tester.takeException(), isNull);
    });
  });

  group('CalendarCellHead.placeBadge', () {
    // 手机格子内容区里的安全区：填充底色比内容区大 2dp、14dp 圆角，再内缩 1dp。
    final safe = Rect.fromLTRB(-1, -1, 35.7, 51);
    const radius = 13.0;
    final safeShape = RRect.fromRectAndRadius(
      safe,
      const Radius.circular(radius),
    );

    Rect badgeRect(CalendarCellBadgePlacement placement, Size badge) =>
        placement.topLeft & badge * placement.scale;

    test('leaves a badge that already fits where it is', () {
      final number = Rect.fromLTWH(10, 20, 16, 15);
      final placement = CalendarCellHead.placeBadge(
        number: number,
        badge: const Size(9, 9),
        gap: 1.5,
        rise: 5,
        safe: safe,
        radius: radius,
        leading: true,
      );
      expect(placement.scale, 1);
      expect(placement.topLeft, const Offset(-0.5, 15));
    });

    test('moves a badge down out of the corner before shrinking it', () {
      final number = Rect.fromLTWH(10.35, 5.6, 14, 15.4);
      const badge = Size(9, 9);
      final placement = CalendarCellHead.placeBadge(
        number: number,
        badge: badge,
        gap: 1.5,
        rise: 5,
        safe: safe,
        radius: radius,
        leading: true,
      );
      final rect = badgeRect(placement, badge);
      expect(placement.scale, 1);
      expect(rect.top, greaterThan(number.top - 5));
      expect(rect.right, moreOrLessEquals(number.left - 1.5));
      expect(_inside(safeShape, rect), isTrue);
    });

    test('shrinks a badge towards the number when the cell is too narrow', () {
      // 数字很宽：原大的角标连左侧直边都越过了。
      final number = Rect.fromLTWH(8, 3, 18.7, 18.7);
      const badge = Size(9, 9);
      final placement = CalendarCellHead.placeBadge(
        number: number,
        badge: badge,
        gap: 1.5,
        rise: 5,
        safe: safe,
        radius: radius,
        leading: true,
      );
      final rect = badgeRect(placement, badge);
      expect(placement.scale, lessThan(1));
      expect(
        placement.scale,
        greaterThanOrEqualTo(CalendarCellHead.minBadgeScale),
      );
      expect(rect.right, moreOrLessEquals(number.left - 1.5));
      expect(_inside(safeShape, rect), isTrue);
      expect(rect.center.dy, lessThanOrEqualTo(number.center.dy + 0.01));
    });

    test('stops shrinking at the minimum scale when nothing fits', () {
      final number = Rect.fromLTWH(1, 0, 34, 18);
      final placement = CalendarCellHead.placeBadge(
        number: number,
        badge: const Size(9, 9),
        gap: 1.5,
        rise: 5,
        safe: safe,
        radius: radius,
        leading: true,
      );
      expect(placement.scale, CalendarCellHead.minBadgeScale);
    });

    test('keeps the count a superscript instead of dropping it beside the '
        'number', () {
      // 右上角挤：上标最多挪到数字字形顶部，再不够就缩小，不会挪到数字中部。
      final number = Rect.fromLTWH(6, 1.75, 21, 20);
      const badge = Size(5.6, 9);
      final placement = CalendarCellHead.placeBadge(
        number: number,
        badge: badge,
        gap: 1.5,
        rise: 2,
        safe: Rect.fromLTRB(-2, -2, 36.7, 52),
        radius: 14,
        leading: false,
      );
      final rect = badgeRect(placement, badge);
      expect(rect.left, moreOrLessEquals(number.right + 1.5));
      expect(
        rect.top,
        lessThanOrEqualTo(
          number.top + number.height * CalendarCellHead.trailingMaxDrop + 0.01,
        ),
      );
    });

    test('fits both weather and 9+ beside a two-digit number on a 360dp '
        'photo tile header', () {
      // 360dp 手机开周数列时照片内宽 35.3dp、圆角 10.5dp；真实中文字体下
      // 两位数日期约 14.5×13.2dp、天气 9×9dp、9+ 上标 10.5×9dp。
      const tileRect = Rect.fromLTWH(0, -3, 35.3, 47);
      final tileShape = RRect.fromLTRBR(
        0,
        -3,
        35.3,
        44,
        const Radius.circular(CalendarDayCell.innerRadius),
      );
      const number = Rect.fromLTWH((35.3 - 14.5) / 2, 0, 14.5, 13.2);
      const weatherSize = Size(9, 9);
      const countSize = Size(10.5, 9);

      final leading = CalendarCellHead.placeBadge(
        number: number,
        badge: weatherSize,
        gap: CalendarCellHead.badgeGap,
        rise: CalendarCellHead.leadingRise,
        safe: tileRect.deflate(CalendarCellHead.leadingSafeMargin),
        radius:
            CalendarDayCell.innerRadius - CalendarCellHead.leadingSafeMargin,
        leading: true,
      );
      final trailing = CalendarCellHead.placeBadge(
        number: number,
        badge: countSize,
        gap: CalendarCellHead.badgeGap,
        rise: CalendarCellHead.trailingRise,
        safe: tileRect,
        radius: CalendarDayCell.innerRadius,
        leading: false,
      );

      final weatherRect = badgeRect(leading, weatherSize);
      final countRect = badgeRect(trailing, countSize);
      final countInk = Rect.fromLTRB(
        countRect.left,
        countRect.top + countRect.height * CalendarCellHead.trailingInkTop,
        countRect.right,
        countRect.bottom,
      );
      expect(_inside(tileShape, weatherRect), isTrue);
      expect(_inside(tileShape, countInk), isTrue);
      expect(weatherRect.overlaps(number), isFalse);
      expect(countRect.overlaps(number), isFalse);
    });
  });
}
