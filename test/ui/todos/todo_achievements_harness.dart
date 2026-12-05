import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/services/app_service.dart';
import 'package:node_diary/core/services/settings_service.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/todos/providers/todo_providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/expressive_test_theme.dart';

Future<AppDatabase> pumpTodoAchievementsApp(
  WidgetTester tester, {
  required Widget home,
  DateTime? now,
  Brightness brightness = Brightness.light,
  bool disableAnimations = true,
  bool focusEnabled = true,
  Future<void> Function(AppDatabase db)? seed,
  List<Override> overrides = const <Override>[],
}) async {
  tester.view.physicalSize = const Size(400, 860);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues(<String, Object>{});
  final settings = await SettingsService.create();
  await settings.setAppFeaturesRaw('{"todos":true,"todoFocus":$focusEnabled}');
  final db = AppDatabase.forTesting(NativeDatabase.memory());
  addTearDown(db.close);
  if (seed != null) await tester.runAsync(() => seed(db));

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        settingsServiceProvider.overrideWith((_) async => settings),
        if (now != null) todoNowProvider.overrideWithValue(() => now),
        ...overrides,
      ],
      child: MaterialApp(
        locale: const Locale('zh'),
        theme: expressiveTestTheme(brightness),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(disableAnimations: disableAnimations),
          child: child!,
        ),
        home: home,
      ),
    ),
  );
  return db;
}

Future<void> pumpUntilAchievementShows(
  WidgetTester tester,
  Finder target,
) async {
  await pumpUntilAchievementFrame(
    tester,
    () => target.evaluate().isNotEmpty,
    reason: '页面应显示 $target',
  );
  expect(target, findsOneWidget);
}

Future<void> pumpUntilAchievementFrame(
  WidgetTester tester,
  bool Function() ready, {
  required String reason,
}) async {
  // 让真实时钟下的 Drift 通知先送达，再用测试时钟绘制下一帧。
  for (var attempt = 0; attempt < 100 && !ready(); attempt++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await tester.pump();
  }
  expect(ready(), isTrue, reason: reason);
}

Future<void> pumpAchievementTransition(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
  await tester.pump();
}
