import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/calendar/models/calendar_display_options.dart';
import 'package:node_diary/ui/calendar/providers/calendar_display_options_provider.dart';
import 'package:node_diary/ui/explore/models/gallery_time_selection.dart';
import 'package:node_diary/ui/explore/widgets/gallery_time_range_cells.dart';
import 'package:node_diary/ui/explore/widgets/gallery_time_range_picker.dart';
import 'package:node_diary/ui/settings/providers/day_start_settings_provider.dart';

import '../../../support/expressive_test_theme.dart';

void main() {
  for (final textScale in const <double>[1.25, 2.0]) {
    testWidgets(
      'GalleryDayCell with lunar enabled does not overflow at ${textScale}x '
      'text scale',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            locale: const Locale('zh'),
            theme: expressiveTestTheme(Brightness.light),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: MediaQuery.withClampedTextScaling(
              minScaleFactor: textScale,
              maxScaleFactor: textScale,
              child: Scaffold(
                body: Center(
                  child: SizedBox(
                    width: 36,
                    child: GalleryDayCell(
                      day: DateTime(2026, 10, 1),
                      mark: GalleryDayMark.dark,
                      isToday: true,
                      showLunar: true,
                      showHolidays: true,
                      onTap: () {},
                      onLongPress: () {},
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final brightness in Brightness.values) {
    testWidgets(
      'GalleryTimeRangePicker with lunar enabled renders cleanly at 1.25x '
      'text scale (${brightness.name})',
      (tester) async {
        final handle = GalleryTimePickerBackHandle();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              calendarDisplayOptionsProvider.overrideWith(
                (_) => Stream<CalendarDisplayOptions>.value(
                  const CalendarDisplayOptions(
                    lunarMode: CalendarLunarMode.always,
                    holidayMode: CalendarLunarMode.always,
                  ),
                ),
              ),
              diaryNowProvider.overrideWithValue(() => DateTime(2026, 10, 1)),
            ],
            child: MaterialApp(
              locale: const Locale('zh'),
              theme: expressiveTestTheme(brightness),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: MediaQuery.withClampedTextScaling(
                minScaleFactor: 1.25,
                maxScaleFactor: 1.25,
                child: Scaffold(
                  body: Center(
                    child: GalleryTimeRangePicker(
                      initialRange: null,
                      onApply: (_) {},
                      onClear: () {},
                      backHandle: handle,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(GalleryDayCell), findsWidgets);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
