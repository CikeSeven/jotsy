import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/services/app_features.dart';
import 'package:node_diary/core/services/app_service.dart';
import 'package:node_diary/core/services/day_start_settings.dart';
import 'package:node_diary/core/services/settings_service.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/settings/pages/day_start_settings_page.dart';
import 'package:node_diary/ui/settings/sections/settings_day_start_tile.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/expressive_test_theme.dart';

Future<SettingsService> _createSettings({
  DayStartSettings? dayStart,
  AppFeatures? features,
}) async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  final settings = await SettingsService.create();
  if (dayStart != null) {
    await settings.setDayStartSettingsRaw(dayStart.encode());
  }
  if (features != null) {
    await settings.setAppFeaturesRaw(features.encode());
  }
  return settings;
}

Widget _wrapPage({
  required SettingsService settings,
  required Widget child,
  ThemeMode themeMode = ThemeMode.light,
  Locale locale = const Locale('zh'),
}) {
  return ProviderScope(
    overrides: [settingsServiceProvider.overrideWith((ref) async => settings)],
    child: MaterialApp(
      locale: locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      theme: expressiveTestTheme(Brightness.light),
      darkTheme: expressiveTestTheme(Brightness.dark),
      themeMode: themeMode,
      home: child,
    ),
  );
}

void main() {
  testWidgets(
    'selecting cutoff hour reveals scope and display controls and updates preview',
    (WidgetTester tester) async {
      final settings = await _createSettings(
        features: const AppFeatures(todos: true),
      );
      await tester.pumpWidget(
        _wrapPage(settings: settings, child: const DayStartSettingsPage()),
      );
      await tester.pumpAndSettle();

      final l10n = lookupAppLocalizations(const Locale('zh'));
      // 默认 00:00 展示自然日说明。
      expect(find.text(l10n.settingsDayStartPreviewMidnight), findsOneWidget);

      // 点击 04:00 后立刻持久化并更新示例为 25:30。
      await tester.tap(find.text('04:00'));
      await tester.pumpAndSettle();

      expect(
        DayStartSettings.decode(settings.dayStartSettingsRaw),
        const DayStartSettings(hour: 4),
      );
      expect(find.textContaining('12月8日 · 25:30'), findsOneWidget);
      expect(find.text(l10n.settingsDayStartScopeDiaries), findsOneWidget);
      expect(find.text(l10n.settingsDayStartScopeTodos), findsOneWidget);

      // 切换为“次日 01:30”展示方式。
      await Scrollable.ensureVisible(
        tester.element(find.text(l10n.settingsDayStartTimeDisplayNextDay)),
        alignment: 0.5,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10n.settingsDayStartTimeDisplayNextDay));
      await tester.pumpAndSettle();

      expect(
        DayStartSettings.decode(settings.dayStartSettingsRaw).timeDisplay,
        DayStartTimeDisplay.nextDay,
      );
      await tester.drag(find.byType(ListView), const Offset(0, 400));
      await tester.pumpAndSettle();
      expect(find.textContaining('12月8日 · 次日 01:30'), findsOneWidget);

      // 切到 01:00 时示例改用 00:30 演示。
      await Scrollable.ensureVisible(
        tester.element(find.text('01:00')),
        alignment: 0.5,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('01:00'));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(ListView), const Offset(0, 400));
      await tester.pumpAndSettle();
      expect(find.textContaining('12月8日 · 次日 00:30'), findsOneWidget);

      // 关闭两个范围时预览给出未启用提示。
      final diariesSwitch = find.widgetWithText(
        SwitchListTile,
        l10n.settingsDayStartScopeDiaries,
      );
      final todosSwitch = find.widgetWithText(
        SwitchListTile,
        l10n.settingsDayStartScopeTodos,
      );
      await Scrollable.ensureVisible(
        tester.element(diariesSwitch),
        alignment: 0.5,
      );
      await tester.pumpAndSettle();
      await tester.tap(diariesSwitch);
      await tester.pumpAndSettle();
      await tester.tap(todosSwitch);
      await tester.pumpAndSettle();

      await tester.drag(find.byType(ListView), const Offset(0, 400));
      await tester.pumpAndSettle();
      expect(find.text(l10n.settingsDayStartScopeNoneActive), findsOneWidget);
      final afterOff = DayStartSettings.decode(settings.dayStartSettingsRaw);
      expect(afterOff.applyToDiaries, isFalse);
      expect(afterOff.applyToTodos, isFalse);

      // 切回 00:00 后恢复自然日预览。
      await tester.tap(find.text('00:00'));
      await tester.pumpAndSettle();
      expect(find.text(l10n.settingsDayStartPreviewMidnight), findsOneWidget);
      expect(DayStartSettings.decode(settings.dayStartSettingsRaw).hour, 0);
    },
  );

  testWidgets(
    'hides todos scope when todos feature is off and renders in dark mode',
    (WidgetTester tester) async {
      final settings = await _createSettings(
        dayStart: const DayStartSettings(hour: 4),
        features: const AppFeatures(todos: false),
      );
      await tester.pumpWidget(
        _wrapPage(
          settings: settings,
          themeMode: ThemeMode.dark,
          child: const DayStartSettingsPage(),
        ),
      );
      await tester.pumpAndSettle();

      final l10n = lookupAppLocalizations(const Locale('zh'));
      expect(find.text(l10n.settingsDayStartScopeDiaries), findsOneWidget);
      expect(find.text(l10n.settingsDayStartScopeTodos), findsNothing);
      // 关闭日记范围后仅剩待办（但待办功能已关闭），提示无生效范围。
      await tester.tap(
        find.widgetWithText(SwitchListTile, l10n.settingsDayStartScopeDiaries),
      );
      await tester.pumpAndSettle();
      expect(find.text(l10n.settingsDayStartScopeNoneActive), findsOneWidget);
      // 待办原存储值不被破坏。
      expect(
        DayStartSettings.decode(settings.dayStartSettingsRaw).applyToTodos,
        isTrue,
      );
    },
  );

  testWidgets('SettingsDayStartTile displays summary and opens settings page', (
    WidgetTester tester,
  ) async {
    final settings = await _createSettings(
      dayStart: const DayStartSettings(hour: 4),
      features: const AppFeatures(todos: true),
    );
    await tester.pumpWidget(
      _wrapPage(
        settings: settings,
        child: const Scaffold(body: SettingsDayStartTile()),
      ),
    );
    await tester.pumpAndSettle();

    final l10n = lookupAppLocalizations(const Locale('zh'));
    expect(find.text(l10n.settingsDayStartTitle), findsOneWidget);
    expect(find.textContaining('04:00'), findsOneWidget);

    await tester.tap(find.text(l10n.settingsDayStartTitle));
    await tester.pumpAndSettle();
    expect(find.byType(DayStartSettingsPage), findsOneWidget);
  });
}
