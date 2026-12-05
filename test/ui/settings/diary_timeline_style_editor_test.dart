import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/services/settings_service.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/diaries/models/diary_card_style/diary_card_style.dart';
import 'package:node_diary/ui/diaries/models/diary_card_style/diary_card_style_presets.dart';
import 'package:node_diary/ui/diaries/models/diary_card_style/diary_card_style_settings.dart';
import 'package:node_diary/ui/settings/pages/diary_card_style_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/expressive_test_theme.dart';

Future<(SettingsService, AppLocalizations)> _pumpTimelineEditor(
  WidgetTester tester, {
  Brightness brightness = Brightness.light,
  Size size = const Size(400, 860),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues(const <String, Object>{});
  final settings = (await tester.runAsync(SettingsService.create))!;
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        theme: expressiveTestTheme(brightness),
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (BuildContext context, Widget? child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: child!,
        ),
        home: DiaryCardStylePage(
          settingsService: settings,
          initialMode: DiaryCardMode.timeline,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  final l10n = AppLocalizations.of(tester.element(find.byType(Scaffold).first));
  return (settings, l10n);
}

DiaryCardStyleSettings _stored(SettingsService settings) =>
    DiaryCardStyleSettings.decode(settings.diaryCardStyleRaw);

Future<void> _openTab(WidgetTester tester, String label) async {
  final tab = find.widgetWithText(Tab, label);
  await tester.ensureVisible(tab);
  await tester.pumpAndSettle();
  await tester.tap(tab);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('switches between 7 timeline tabs and 9 list tabs cleanly', (
    WidgetTester tester,
  ) async {
    final (_, l10n) = await _pumpTimelineEditor(tester);

    // 时间线模式下应展示 7 个专属标签（含插入、交互）
    expect(find.widgetWithText(Tab, l10n.timelineStyleTabRail), findsOneWidget);
    expect(
      find.widgetWithText(Tab, l10n.timelineStyleTabInsert),
      findsOneWidget,
    );
    expect(
      find.widgetWithText(Tab, l10n.timelineStyleTabInteraction),
      findsOneWidget,
    );
    expect(find.text(l10n.timelineStyleBehaviorBadge), findsNWidgets(2));

    // 切回列表模式 -> 恢复 9 标签（出现封面标签，时间线专属标签消失）
    await tester.tap(find.text(l10n.autoT0146));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(Tab, l10n.timelineStyleTabRail), findsNothing);
    expect(
      find.widgetWithText(Tab, l10n.diaryCardStyleTabCover),
      findsOneWidget,
    );

    // 再次切回时间线模式
    await tester.tap(find.text(l10n.diaryLayoutTimeline));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(Tab, l10n.timelineStyleTabRail), findsOneWidget);
  });

  testWidgets(
    'editing behavior persists and preset switch never overwrites behavior or list style',
    (WidgetTester tester) async {
      final (settings, l10n) = await _pumpTimelineEditor(tester);

      // 预先修改列表 / 瀑布流为“极简”样式，确认后续全部时间线操作都不影响它。
      final listMinimal = DiaryCardPresets.styleOf(DiaryCardPresetId.minimal);
      await tester.runAsync(
        () => settings.setDiaryCardStyleRaw(
          DiaryCardStyleSettings(current: listMinimal).encode(),
        ),
      );
      await tester.pumpAndSettle();

      // 1. 进入“插入”标签关闭顶部写日记行
      await _openTab(tester, l10n.timelineStyleTabInsert);
      final composerSwitch = find.widgetWithText(
        SwitchListTile,
        l10n.timelineStyleComposer,
      );
      await tester.ensureVisible(composerSwitch);
      await tester.pumpAndSettle();
      await tester.tap(composerSwitch);
      await tester.pumpAndSettle();
      expect(_stored(settings).timelineBehavior.composer, isFalse);

      // 2. 回到“预设”标签切换为“杂志”预设：时间线外观变杂志，但行为与列表样式保持不变
      await _openTab(tester, l10n.timelineStyleTabPresets);
      final magazine = find.text(l10n.diaryCardStylePresetMagazine);
      await tester.ensureVisible(magazine);
      await tester.pumpAndSettle();
      await tester.tap(magazine);
      await tester.pumpAndSettle();

      final afterPreset = _stored(settings);
      expect(afterPreset.timelineStyle.material, TimelineCardMaterial.card);
      expect(afterPreset.timelineStyle.imgLayout, TimelineImageLayout.hero);
      expect(afterPreset.timelineBehavior.composer, isFalse);
      expect(afterPreset.current, listMinimal);

      // 3. 在外观标签开启时间线玻璃卡片：列表/瀑布流的 surface 仍保持实色不受影响
      await _openTab(tester, l10n.timelineStyleTabLook);
      final glassSwitch = find.widgetWithText(
        SwitchListTile,
        l10n.diaryCardStyleMaterialGlass,
      );
      await tester.ensureVisible(glassSwitch);
      await tester.pumpAndSettle();
      await tester.tap(glassSwitch);
      await tester.pumpAndSettle();

      final afterGlass = _stored(settings);
      expect(afterGlass.timelineStyle.glass, isTrue);
      expect(afterGlass.current.surface.isGlass, isFalse);
      expect(afterGlass.current, listMinimal);
    },
  );

  for (final brightness in Brightness.values) {
    testWidgets('all 7 timeline style tabs fit a 320dp screen in $brightness', (
      WidgetTester tester,
    ) async {
      final (_, l10n) = await _pumpTimelineEditor(
        tester,
        brightness: brightness,
        size: const Size(320, 740),
      );
      final labels = <String>[
        l10n.timelineStyleTabPresets,
        l10n.timelineStyleTabLook,
        l10n.timelineStyleTabRail,
        l10n.timelineStyleTabContent,
        l10n.timelineStyleTabComments,
        l10n.timelineStyleTabInsert,
        l10n.timelineStyleTabInteraction,
      ];
      for (final label in labels) {
        await _openTab(tester, label);
        expect(tester.takeException(), isNull);
      }
    });
  }
}
