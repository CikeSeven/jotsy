import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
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

class _CountingAssetBundle extends CachingAssetBundle {
  _CountingAssetBundle(this._delegate);

  final AssetBundle _delegate;
  final Map<String, int> loadCounts = <String, int>{};

  @override
  Future<ByteData> load(String key) {
    loadCounts[key] = (loadCounts[key] ?? 0) + 1;
    return _delegate.load(key);
  }
}

/// 照片日期格：上半部亮度采样三档压暗、白字描影、解码前占位、解码失败退回圆点与月外态。
void main() {
  late Directory tempDir;
  late String brightPath;
  late String midPath;
  late String darkPath;
  late String splitTopBrightBottomDarkPath;
  late String topBlackCenterWhitePath;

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

    // 200×200 顶部 y=0..38 纯黑、y=39..199 纯白：80×52dp 格（照片区 71×43dp）
    // 裁切后可见上半部为 y≈39–100（接近纯白，应压暗 34%），切到竖格后顶部黑条
    // 进入可见上半部（亮度落入中档 20%）。
    final aspectSensitive = img.Image(width: 200, height: 200);
    img.fill(aspectSensitive, color: img.ColorRgb8(255, 255, 255));
    img.fillRect(
      aspectSensitive,
      x1: 0,
      y1: 0,
      x2: 199,
      y2: 38,
      color: img.ColorRgb8(0, 0, 0),
    );
    topBlackCenterWhitePath = writePng(
      'top_black_center_white',
      aspectSensitive,
    );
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

    test(
      'computes upper-half crop from the actual photo tile aspect ratio',
      () {
        // 80×52dp 日期格扣除两侧各 4.5dp 留白后，照片区为 71×43dp；
        // 200×200 图片的可见上半部应落在原图 y≈39.4..100，而非 y=0..100。
        final wideCrop = CalendarPhotoLuminance.upperHalfCoverCrop(
          const Size(200, 200),
          targetAspect: 71 / 43,
        );
        expect(wideCrop.left, 0);
        expect(wideCrop.width, 200);
        expect(wideCrop.top, moreOrLessEquals(39.44, epsilon: 0.1));
        expect(wideCrop.bottom, moreOrLessEquals(100, epsilon: 0.1));
      },
    );

    test(
      'luminance cache invalidates and updates when crop aspect changes',
      () {
        CalendarPhotoLuminanceCache.put('/a.jpg', 0.9, targetAspect: 71 / 43);
        expect(
          CalendarPhotoLuminanceCache.get('/a.jpg', targetAspect: 71 / 43),
          0.9,
        );
        expect(
          CalendarPhotoLuminanceCache.get('/a.jpg', targetAspect: 39 / 51),
          isNull,
        );

        CalendarPhotoLuminanceCache.put('/a.jpg', 0.55, targetAspect: 39 / 51);
        expect(
          CalendarPhotoLuminanceCache.get('/a.jpg', targetAspect: 39 / 51),
          0.55,
        );
        expect(
          CalendarPhotoLuminanceCache.get('/a.jpg', targetAspect: 71 / 43),
          isNull,
        );
      },
    );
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
      Size cellSize = const Size(52, 60),
      AssetBundle? bundle,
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
      Widget app = MaterialApp(
        locale: const Locale('zh'),
        theme: expressiveTestTheme(brightness),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Center(
          child: SizedBox(
            width: cellSize.width,
            height: cellSize.height,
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
      );
      if (bundle != null) {
        app = DefaultAssetBundle(bundle: bundle, child: app);
      }
      await tester.pumpWidget(app);
    }

    Future<void> decodeAndSettle(
      WidgetTester tester, {
      String? path,
      double? targetAspect,
    }) async {
      for (var i = 0; i < 40; i++) {
        if (path != null &&
            CalendarPhotoLuminanceCache.get(path, targetAspect: targetAspect) !=
                null) {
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

    testWidgets(
      'resets decode state to placeholder when cell resize creates a new image '
      'stream',
      (tester) async {
        await pumpPhotoCell(
          tester,
          image: brightPath,
          cellSize: const Size(52, 60),
        );
        await decodeAndSettle(tester, path: brightPath, targetAspect: 43 / 51);
        expect(tester.widget<Text>(find.text('12')).style?.color, Colors.white);
        expect(blackVeilColors(tester), hasLength(1));

        // 仅加宽到 56dp（同一路径但目标解码宽度不同 -> 新图片流尚未解码）。
        await pumpPhotoCell(
          tester,
          image: brightPath,
          cellSize: const Size(56, 60),
        );

        final rawImage = tester.widget<RawImage>(find.byType(RawImage));
        expect(rawImage.image, isNull);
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

        // 新流解码完成后恢复白字、压暗层，并撤销占位底色。
        for (var i = 0; i < 40; i++) {
          if (tester.widget<RawImage>(find.byType(RawImage)).image != null &&
              blackVeilColors(tester).isNotEmpty) {
            break;
          }
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await tester.pump();
        }
        await tester.pumpAndSettle();

        expect(tester.widget<RawImage>(find.byType(RawImage)).image, isNotNull);
        expect(tester.widget<Text>(find.text('12')).style?.color, Colors.white);
        expect(blackVeilColors(tester), hasLength(1));
        expect(
          blackVeilColors(tester).single.a,
          moreOrLessEquals(0.34, epsilon: 0.01),
        );
      },
    );

    testWidgets(
      'samples luminance using the actual photo area aspect ratio and refreshes '
      'cache when aspect changes',
      (tester) async {
        // 80×52dp 格（照片区 71×43dp）：200×200 顶部黑条被裁掉，可见上半部接近纯白 -> 34%。
        await pumpPhotoCell(
          tester,
          image: topBlackCenterWhitePath,
          cellSize: const Size(80, 52),
        );
        await decodeAndSettle(
          tester,
          path: topBlackCenterWhitePath,
          targetAspect: 71 / 43,
        );
        expect(blackVeilColors(tester), hasLength(1));
        expect(
          blackVeilColors(tester).single.a,
          moreOrLessEquals(0.34, epsilon: 0.01),
        );

        // 切换到 48×60dp 竖格（照片区 39×51dp）：顶部黑条进入可见上半部 -> 20%，
        // 且同一路径缓存更新为新裁切比例下的亮度。
        await pumpPhotoCell(
          tester,
          image: topBlackCenterWhitePath,
          cellSize: const Size(48, 60),
        );
        await decodeAndSettle(
          tester,
          path: topBlackCenterWhitePath,
          targetAspect: 39 / 51,
        );
        expect(blackVeilColors(tester), hasLength(1));
        expect(
          blackVeilColors(tester).single.a,
          moreOrLessEquals(0.20, epsilon: 0.01),
        );
        expect(
          CalendarPhotoLuminanceCache.get(
            topBlackCenterWhitePath,
            targetAspect: 39 / 51,
          ),
          inInclusiveRange(0.4, 0.7),
        );
      },
    );

    testWidgets(
      're-samples luminance when crop aspect crosses buckets with the same '
      'clamped image stream',
      (tester) async {
        // 120×120 与 180×105 在默认 3x DPR 下缓存尺寸均夹在 256×256（流键不变），
        // 但裁切比例从 1.0 变为 1.78，应重新采样并从 20% 切到 34%。
        await pumpPhotoCell(
          tester,
          image: topBlackCenterWhitePath,
          cellSize: const Size(120, 120),
        );
        await decodeAndSettle(
          tester,
          path: topBlackCenterWhitePath,
          targetAspect: 111 / 111,
        );
        expect(
          blackVeilColors(tester).single.a,
          moreOrLessEquals(0.20, epsilon: 0.01),
        );

        await pumpPhotoCell(
          tester,
          image: topBlackCenterWhitePath,
          cellSize: const Size(180, 105),
        );
        await decodeAndSettle(
          tester,
          path: topBlackCenterWhitePath,
          targetAspect: 171 / 96,
        );
        expect(
          blackVeilColors(tester).single.a,
          moreOrLessEquals(0.34, epsilon: 0.01),
        );
      },
    );

    testWidgets(
      'photo fade-in loads the weather SVG asset only once across all frames',
      (tester) async {
        svg.cache.clear();
        final bundle = _CountingAssetBundle(rootBundle);
        const assetKey = 'assets/weather_icons/qweather/100.svg';

        await pumpPhotoCell(
          tester,
          image: darkPath,
          weather: '晴',
          bundle: bundle,
        );
        await decodeAndSettle(tester, path: darkPath, targetAspect: 43 / 51);

        expect(bundle.loadCounts[assetKey], 1);
      },
    );
  });
}
