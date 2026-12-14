import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:image/image.dart' as img;
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/services/settings_service.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/calendar/models/calendar_display_options.dart';
import 'package:node_diary/ui/calendar/viewmodels/calendar_day_summary.dart';
import 'package:node_diary/ui/calendar/viewmodels/calendar_holiday_day.dart';
import 'package:node_diary/ui/calendar/viewmodels/calendar_lunar_day.dart';
import 'package:node_diary/ui/calendar/widgets/calendar_day_cell.dart';
import 'package:node_diary/ui/calendar/widgets/calendar_day_cell_parts.dart';
import 'package:node_diary/ui/widgets/qweather_icon.dart';

import '../../../support/expressive_test_theme.dart';

/// 照片日期格：上半部亮度采样三档压暗、白字描影、解码前占位、解码失败退回圆点与月外态。
void main() {
  late Directory tempDir;
  late String brightPath;
  late String midPath;
  late String darkPath;
  late String splitTopBrightBottomDarkPath;

  String writePng(String name, img.Image image) {
    final file = File('${tempDir.path}/$name.png')
      ..writeAsBytesSync(img.encodePng(image));
    return file.path;
  }

  setUpAll(() {
    tempDir = Directory.systemTemp.createTempSync('calendar_photo_tile_test_');
    final bright = img.Image(width: 24, height: 24);
    img.fill(bright, color: img.ColorRgb8(245, 248, 252));
    brightPath = writePng('bright', bright);

    final mid = img.Image(width: 24, height: 24);
    img.fill(mid, color: img.ColorRgb8(190, 190, 190));
    midPath = writePng('mid', mid);

    final dark = img.Image(width: 24, height: 24);
    img.fill(dark, color: img.ColorRgb8(32, 38, 52));
    darkPath = writePng('dark', dark);

    // 上半部纯白、下半部纯黑：验证压暗只按上半部平均亮度判定。
    final split = img.Image(width: 24, height: 24);
    img.fill(split, color: img.ColorRgb8(10, 10, 10));
    img.fillRect(
      split,
      x1: 0,
      y1: 0,
      x2: 23,
      y2: 11,
      color: img.ColorRgb8(255, 255, 255),
    );
    splitTopBrightBottomDarkPath = writePng('split', split);
  });

  tearDownAll(() {
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  setUp(() {
    CalendarPhotoLuminanceCache.clear();
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();
  });

  group('CalendarPhotoLuminance', () {
    test(
      'maps upper-half luminance tiers to exact light and dark veil alphas',
      () {
        expect(CalendarPhotoLuminance.veilAlpha(0.85, Brightness.light), 0.34);
        expect(CalendarPhotoLuminance.veilAlpha(0.85, Brightness.dark), 0.40);
        expect(CalendarPhotoLuminance.veilAlpha(0.7, Brightness.light), 0.20);
        expect(CalendarPhotoLuminance.veilAlpha(0.7, Brightness.dark), 0.26);
        expect(CalendarPhotoLuminance.veilAlpha(0.55, Brightness.light), 0.20);
        expect(CalendarPhotoLuminance.veilAlpha(0.55, Brightness.dark), 0.26);
        expect(CalendarPhotoLuminance.veilAlpha(0.4, Brightness.light), 0.20);
        expect(CalendarPhotoLuminance.veilAlpha(0.4, Brightness.dark), 0.26);
        expect(CalendarPhotoLuminance.veilAlpha(0.39, Brightness.light), 0.10);
        expect(CalendarPhotoLuminance.veilAlpha(0.39, Brightness.dark), 0.16);
        expect(CalendarPhotoLuminance.veilAlpha(0.0, Brightness.light), 0.10);
        expect(CalendarPhotoLuminance.veilAlpha(0.0, Brightness.dark), 0.16);
      },
    );

    test('computes relative luminance from premultiplied RGBA bytes', () {
      expect(
        CalendarPhotoLuminance.luminanceOfPremultipliedRgba(
          Uint8List.fromList(<int>[255, 255, 255, 255]),
        ),
        moreOrLessEquals(1.0),
      );
      expect(
        CalendarPhotoLuminance.luminanceOfPremultipliedRgba(
          Uint8List.fromList(<int>[0, 0, 0, 255]),
        ),
        moreOrLessEquals(0.0),
      );
      expect(
        CalendarPhotoLuminance.luminanceOfPremultipliedRgba(
          Uint8List.fromList(<int>[0, 0, 0, 0]),
        ),
        CalendarPhotoLuminance.defaultLuminance,
      );
    });

    test('crops upper half for landscape, portrait and long images', () {
      final landscape = CalendarPhotoLuminance.upperHalfCoverCrop(
        const Size(160, 90),
      );
      expect(landscape.top, 0);
      expect(landscape.height, 45);
      expect(landscape.left, greaterThan(0));

      final portrait = CalendarPhotoLuminance.upperHalfCoverCrop(
        const Size(90, 160),
      );
      expect(portrait.left, 0);
      expect(portrait.width, 90);
      expect(portrait.top, greaterThan(0));

      final longImg = CalendarPhotoLuminance.upperHalfCoverCrop(
        const Size(100, 400),
      );
      expect(longImg.top, 0);
      expect(longImg.left, 0);
      expect(longImg.width, 100);
      expect(longImg.height, lessThan(80));
    });
  });

  group('CalendarCellPhotoTile widget', () {
    final day = DateTime(2026, 12, 12);

    CalendarDaySummary summaryOf({int entries = 3, String? weather}) {
      return CalendarDaySummary.groupByDay(
        <DiaryCalendarMarker>[
          for (var i = 0; i < entries; i++)
            DiaryCalendarMarker(
              diaryId: 'p$i',
              createdAt: DateTime(2026, 12, 12, 8 + i),
              weather: i == 0 ? weather : null,
              weatherIconCode: i == 0 && weather != null ? '100' : null,
            ),
        ],
        now: DateTime(2026, 12, 14),
        moodOptions: SettingsService.defaultMoodOptions,
      )[day]!;
    }

    Future<void> pumpPhotoCell(
      WidgetTester tester, {
      required String image,
      Brightness brightness = Brightness.light,
      bool isSelected = false,
      bool isToday = false,
      bool isOutside = false,
      bool lunar = true,
      CalendarHolidayDay? holiday,
      String? anniversary,
      bool hasOpenTodo = false,
      bool habitReached = false,
      int entries = 3,
      String? weather,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh'),
          theme: expressiveTestTheme(brightness),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Center(
            child: SizedBox(
              width: 52,
              height: 60,
              child: CalendarDayCell(
                day: day,
                options: CalendarDisplayOptions(
                  cellStyle: CalendarCellStyle.photo,
                  showWeatherBadge: weather != null,
                ),
                isToday: isToday,
                isSelected: isSelected,
                isOutside: isOutside,
                isWeekend: false,
                summary: summaryOf(entries: entries, weather: weather),
                image: image,
                lunar: lunar ? CalendarLunarDay.of(day) : null,
                holiday: holiday,
                anniversary: anniversary,
                hasOpenTodo: hasOpenTodo,
                habitReached: habitReached,
              ),
            ),
          ),
        ),
      );
    }

    Future<void> decodeAndSettle(WidgetTester tester, {String? path}) async {
      for (var i = 0; i < 40; i++) {
        if (path != null && CalendarPhotoLuminanceCache.get(path) != null) {
          break;
        }
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump();
      }
      await tester.pumpAndSettle();
    }

    List<Color> blackVeilColors(WidgetTester tester) {
      return tester
          .widgetList<ColoredBox>(
            find.descendant(
              of: find.byType(CalendarCellPhotoTile),
              matching: find.byType(ColoredBox),
            ),
          )
          .map((box) => box.color)
          .where((c) => c.r == 0 && c.g == 0 && c.b == 0 && c.a > 0)
          .toList();
    }

    for (final brightness in Brightness.values) {
      testWidgets('applies 3-tier uniform black veil by upper-half luminance '
          '(${brightness.name})', (tester) async {
        final expected = brightness == Brightness.dark
            ? <(String, double)>[
                (brightPath, 0.40),
                (midPath, 0.26),
                (darkPath, 0.16),
                (splitTopBrightBottomDarkPath, 0.40),
              ]
            : <(String, double)>[
                (brightPath, 0.34),
                (midPath, 0.20),
                (darkPath, 0.10),
                (splitTopBrightBottomDarkPath, 0.34),
              ];

        for (final (path, expectedAlpha) in expected) {
          await pumpPhotoCell(tester, image: path, brightness: brightness);
          await decodeAndSettle(tester, path: path);

          final veils = blackVeilColors(tester);
          expect(veils, hasLength(1), reason: path);
          expect(
            veils.single.a,
            moreOrLessEquals(expectedAlpha, epsilon: 0.01),
            reason: path,
          );
          // 禁用渐变与 BackdropFilter。
          expect(find.byType(BackdropFilter), findsNothing);
          // 解码后白字 w600 + 双层描影，农历 92% 白，篇数白色。
          final number = tester.widget<Text>(find.text('12'));
          expect(number.style?.color, Colors.white);
          expect(number.style?.fontWeight, FontWeight.w600);
          expect(number.style?.shadows, kCalendarPhotoTextShadows);

          final lunarText = tester.widget<Text>(
            find.text(CalendarLunarDay.of(day).cellLabel),
          );
          expect(
            lunarText.style?.color?.a,
            moreOrLessEquals(0.92, epsilon: 0.01),
          );
          expect(lunarText.style?.shadows, kCalendarPhotoTextShadows);

          final countText = tester.widget<Text>(find.text('3'));
          expect(countText.style?.color, Colors.white);
          expect(countText.style?.shadows, kCalendarPhotoTextShadows);
        }
      });
    }

    testWidgets('shows surfaceContainerHighest and normal text before decode', (
      tester,
    ) async {
      await pumpPhotoCell(tester, image: brightPath);
      final colorScheme = Theme.of(
        tester.element(find.byType(CalendarDayCell)),
      ).colorScheme;
      final boxes = tester
          .widgetList<ColoredBox>(
            find.descendant(
              of: find.byType(CalendarCellPhotoTile),
              matching: find.byType(ColoredBox),
            ),
          )
          .map((b) => b.color)
          .toList();
      expect(boxes, contains(colorScheme.surfaceContainerHighest));
      expect(blackVeilColors(tester), isEmpty);

      final number = tester.widget<Text>(find.text('12'));
      expect(number.style?.color, colorScheme.onSurface);
      expect(number.style?.fontWeight, FontWeight.w500);
      expect(number.style?.shadows, isNull);
    });

    testWidgets('outside-month photo dims to 40% with 80% white number and '
        '70% white lunar', (tester) async {
      await pumpPhotoCell(tester, image: midPath, isOutside: true);
      await decodeAndSettle(tester, path: midPath);

      final opacity = tester.widget<Opacity>(
        find.descendant(
          of: find.byType(CalendarCellPhotoTile),
          matching: find.byType(Opacity),
        ),
      );
      expect(opacity.opacity, 0.4);

      final number = tester.widget<Text>(find.text('12'));
      expect(number.style?.color, Colors.white.withValues(alpha: 0.8));

      final lunarText = tester.widget<Text>(
        find.text(CalendarLunarDay.of(day).cellLabel),
      );
      expect(lunarText.style?.color, Colors.white.withValues(alpha: 0.7));
    });

    testWidgets('all leading badges on a decoded photo render white with '
        '1.5dp drop shadow', (tester) async {
      // 休 / 班
      for (final isWork in <bool>[false, true]) {
        await pumpPhotoCell(
          tester,
          image: darkPath,
          holiday: CalendarHolidayDay(name: '国庆节', isWork: isWork),
        );
        await decodeAndSettle(tester, path: darkPath);
        final mark = tester.widget<Text>(find.text(isWork ? '班' : '休'));
        expect(mark.style?.color, Colors.white);
        expect(mark.style?.shadows, kCalendarPhotoIconShadows);
      }

      // 纪念日心形（无农历）
      await pumpPhotoCell(
        tester,
        image: darkPath,
        lunar: false,
        anniversary: '纪念日',
      );
      await decodeAndSettle(tester, path: darkPath);
      final heart = tester.widget<FaIcon>(
        find.byWidgetPredicate(
          (w) => w is FaIcon && w.icon == FontAwesomeIcons.solidHeart.data,
        ),
      );
      expect(heart.color, Colors.white);
      expect(heart.shadows, kCalendarPhotoIconShadows);

      // 待办
      await pumpPhotoCell(tester, image: darkPath, hasOpenTodo: true);
      await decodeAndSettle(tester, path: darkPath);
      final todo = tester.widget<FaIcon>(
        find.byWidgetPredicate(
          (w) =>
              w is FaIcon && w.icon == FontAwesomeIcons.solidSquareCheck.data,
        ),
      );
      expect(todo.color, Colors.white);
      expect(todo.shadows, kCalendarPhotoIconShadows);

      // 打卡
      await pumpPhotoCell(tester, image: darkPath, habitReached: true);
      await decodeAndSettle(tester, path: darkPath);
      final habit = tester.widget<FaIcon>(
        find.byWidgetPredicate(
          (w) =>
              w is FaIcon && w.icon == FontAwesomeIcons.solidCircleCheck.data,
        ),
      );
      expect(habit.color, Colors.white);
      expect(habit.shadows, kCalendarPhotoIconShadows);

      // 天气
      await pumpPhotoCell(tester, image: darkPath, weather: '晴');
      await decodeAndSettle(tester, path: darkPath);
      final weatherIcon = tester.widget<QWeatherIcon>(
        find.byType(QWeatherIcon),
      );
      expect(weatherIcon.fallbackColor, Colors.white);
      expect(weatherIcon.shadows, kCalendarPhotoIconShadows);
    });

    testWidgets('decode failure falls back to dots without photo chrome', (
      tester,
    ) async {
      await pumpPhotoCell(
        tester,
        image: '${tempDir.path}/missing_file.png',
        entries: 2,
      );
      await decodeAndSettle(tester);

      expect(find.byType(CalendarCellDots), findsOneWidget);
      expect(find.byType(Image), findsNothing);
      // 退回圆点后 2 篇不重复标篇数。
      expect(find.byType(CalendarCellCountMark), findsNothing);
    });

    testWidgets('cached photo and luminance render ready on first frame', (
      tester,
    ) async {
      await pumpPhotoCell(tester, image: brightPath);
      await decodeAndSettle(tester, path: brightPath);
      expect(CalendarPhotoLuminanceCache.get(brightPath), greaterThan(0.7));

      // 卸载后以同一路径重新挂载：命中图片与亮度缓存，首帧直接呈成片不闪占位底。
      await tester.pumpWidget(const SizedBox.shrink());
      await pumpPhotoCell(tester, image: brightPath);

      final colorScheme = Theme.of(
        tester.element(find.byType(CalendarDayCell)),
      ).colorScheme;
      final boxes = tester
          .widgetList<ColoredBox>(
            find.descendant(
              of: find.byType(CalendarCellPhotoTile),
              matching: find.byType(ColoredBox),
            ),
          )
          .map((b) => b.color)
          .toList();
      expect(boxes, isNot(contains(colorScheme.surfaceContainerHighest)));
      expect(blackVeilColors(tester), hasLength(1));
      expect(
        blackVeilColors(tester).single.a,
        moreOrLessEquals(0.34, epsilon: 0.01),
      );
      expect(tester.widget<Text>(find.text('12')).style?.color, Colors.white);
    });
  });
}
