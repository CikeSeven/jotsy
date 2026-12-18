import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/services/settings_service.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/calendar/models/calendar_display_options.dart';
import 'package:node_diary/ui/calendar/viewmodels/calendar_day_summary.dart';
import 'package:node_diary/ui/calendar/widgets/calendar_cell_head.dart';
import 'package:node_diary/ui/calendar/widgets/calendar_day_cell.dart';
import 'package:node_diary/ui/calendar/widgets/calendar_day_cell_parts.dart';
import 'package:node_diary/ui/calendar/widgets/calendar_month_grid.dart';
import 'package:node_diary/ui/widgets/qweather_icon.dart';
import 'package:table_calendar/table_calendar.dart';

import '../../../support/expressive_test_theme.dart';

/// 独立文件：加载内置真实字体 `HarmonyOSSansSC` 会写入全局字体缓存，与 Ahem
/// 方块测试隔离，专用于验证窄屏手机开启周数列与放大字号时两位数日期格的角标几何。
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
  late Directory tempDir;
  late String samplePhotoPath;
  var harmonyLoaded = false;

  Future<void> ensureHarmonyFont(WidgetTester tester) async {
    if (harmonyLoaded) {
      return;
    }
    await tester.runAsync(() async {
      final loader = FontLoader('HarmonyOSSansSC');
      for (final fileName in const <String>[
        'HarmonyOS_Sans_SC_Regular.ttf',
        'HarmonyOS_Sans_SC_Medium.ttf',
        'HarmonyOS_Sans_SC_Bold.ttf',
      ]) {
        final bytes = await File(
          'assets/fonts/harmonyos_sans_sc/$fileName',
        ).readAsBytes();
        loader.addFont(Future<ByteData>.value(ByteData.sublistView(bytes)));
      }
      await loader.load();
    });
    harmonyLoaded = true;
  }

  setUpAll(() {
    tempDir = Directory.systemTemp.createTempSync(
      'calendar_cell_head_real_font_test_',
    );
    final sample = img.Image(width: 24, height: 24);
    img.fill(sample, color: img.ColorRgb8(110, 130, 150));
    final file = File('${tempDir.path}/sample.png')
      ..writeAsBytesSync(img.encodePng(sample));
    samplePhotoPath = file.path;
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

  for (final screenWidth in const <double>[360, 340]) {
    testWidgets(
      'two-digit day 23 with weather and 9+ stays inside photo tile corners '
      'on a ${screenWidth.toInt()}dp screen with week numbers at 1.1x scale',
      (tester) async {
        await ensureHarmonyFont(tester);
        final day = DateTime(2026, 11, 23);
        final markers = <DiaryCalendarMarker>[
          for (var i = 0; i < 12; i++)
            DiaryCalendarMarker(
              diaryId: 'd-$i',
              createdAt: day.add(Duration(hours: 8 + i)),
              weather: i == 0 ? '多云' : null,
              weatherIconCode: i == 0 ? '101' : null,
            ),
        ];
        final summaries = CalendarDaySummary.groupByDay(
          markers,
          now: DateTime(2026, 11, 25),
          moodOptions: SettingsService.defaultMoodOptions,
        );
        final inlineImages = <String, String>{'d-0': samplePhotoPath};
        final theme = expressiveTestTheme(Brightness.light);
        final harmonyTheme = theme.copyWith(
          textTheme: theme.textTheme.apply(fontFamily: 'HarmonyOSSansSC'),
        );

        await tester.pumpWidget(
          MaterialApp(
            locale: const Locale('zh'),
            theme: harmonyTheme,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: MediaQuery.withClampedTextScaling(
              minScaleFactor: 1.1,
              maxScaleFactor: 1.1,
              child: Scaffold(
                body: Center(
                  child: SizedBox(
                    // 日历卡片外边距 8 + 内边距 4 = 每侧 12dp。
                    width: screenWidth - 24,
                    child: CalendarMonthGrid(
                      focusedDay: day,
                      selectedDay: DateTime(2026, 11, 1),
                      format: CalendarFormat.month,
                      options: const CalendarDisplayOptions(
                        cellStyle: CalendarCellStyle.photo,
                        showWeekNumbers: true,
                        showWeatherBadge: true,
                        showCountBadge: true,
                      ),
                      summaries: summaries,
                      inlineImages: inlineImages,
                      onDaySelected: (_, __) {},
                      onPageChanged: (_) {},
                      onFormatChanged: (_) {},
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

        for (var i = 0; i < 40; i++) {
          if (CalendarPhotoLuminanceCache.get(samplePhotoPath) != null) {
            break;
          }
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await tester.pump();
        }
        await tester.pumpAndSettle();

        final tileFinder = find.byType(CalendarCellPhotoTile);
        expect(tileFinder, findsOneWidget);
        final tileRect = tester.getRect(tileFinder);
        final tileShape = RRect.fromRectAndRadius(
          tileRect,
          const Radius.circular(CalendarDayCell.innerRadius),
        );
        final numberFinder = find.descendant(
          of: tileFinder,
          matching: find.text('23'),
        );
        final weatherFinder = find.descendant(
          of: tileFinder,
          matching: find.byType(QWeatherIcon),
        );
        final countFinder = find.descendant(
          of: tileFinder,
          matching: find.byType(CalendarCellCountMark),
        );
        final number = tester.getRect(numberFinder);
        final weather = tester.getRect(weatherFinder);
        final count = tester.getRect(countFinder);

        expect(
          find.descendant(of: countFinder, matching: find.text('9+')),
          findsOneWidget,
        );
        expect(_inside(tileShape, weather), isTrue);
        final countInk = Rect.fromLTRB(
          count.left,
          count.top + count.height * CalendarCellHead.trailingInkTop,
          count.right,
          count.bottom,
        );
        expect(_inside(tileShape, countInk), isTrue);
        expect(weather.left, greaterThanOrEqualTo(tileRect.left - 0.01));
        expect(count.right, lessThanOrEqualTo(tileRect.right + 0.01));
        expect(weather.overlaps(number), isFalse);
        expect(count.overlaps(number), isFalse);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
