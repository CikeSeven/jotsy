import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/app/theme/expressive_surfaces.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/settings/pages/settings_page.dart';
import 'package:node_diary/ui/widgets/app_top_bar.dart';

import '../../support/expressive_test_theme.dart';

void main() {
  group('Theme surfaces and overlay style tests', () {
    test(
      'BottomSheet uses lighter semantic barrier and lifted dark surface',
      () {
        final lightTheme = expressiveTestTheme(Brightness.light);
        final darkTheme = expressiveTestTheme(Brightness.dark);
        final lightColors = lightTheme.colorScheme;
        final darkColors = darkTheme.colorScheme;

        expect(
          lightTheme.bottomSheetTheme.modalBarrierColor,
          lightColors.scrim.withValues(alpha: 0.32),
        );
        expect(
          darkTheme.bottomSheetTheme.modalBarrierColor,
          darkColors.scrim.withValues(alpha: 0.24),
        );
        expect(
          darkTheme.bottomSheetTheme.modalBarrierColor!.a,
          lessThan(lightTheme.bottomSheetTheme.modalBarrierColor!.a),
        );
        expect(
          darkTheme.bottomSheetTheme.modalBarrierColor!.a,
          lessThan(Colors.black54.a),
        );

        // 暗色面板抬升至 surfaceContainer：高于背景与普通卡片，仍低于内部高亮凹槽。
        expect(
          darkTheme.bottomSheetTheme.backgroundColor,
          darkColors.surfaceContainer,
        );
        expect(
          darkTheme.bottomSheetTheme.modalBackgroundColor,
          darkColors.surfaceContainer,
        );
        expect(
          darkTheme.bottomSheetTheme.backgroundColor,
          isNot(ExpressiveSurfaces.cardColor(darkColors)),
        );
        expect(
          darkTheme.bottomSheetTheme.backgroundColor,
          isNot(darkColors.surfaceContainerHigh),
        );

        // 暗色翻页舞台底色保持柔和深灰层次，不压成死黑。
        final darkStage = ExpressiveSurfaces.tabStage(darkColors);
        expect(
          darkStage,
          Color.alphaBlend(
            darkColors.scrim.withValues(alpha: 0.24),
            darkColors.surface,
          ),
        );
      },
    );

    test('Expressive theme sets transparent status bar and adaptive icons', () {
      final lightTheme = expressiveTestTheme(Brightness.light);
      final darkTheme = expressiveTestTheme(Brightness.dark);

      expect(
        lightTheme.appBarTheme.backgroundColor,
        lightTheme.colorScheme.surface,
      );
      expect(
        darkTheme.appBarTheme.backgroundColor,
        darkTheme.colorScheme.surface,
      );

      final lightOverlay = lightTheme.appBarTheme.systemOverlayStyle;
      expect(lightOverlay, isNotNull);
      expect(lightOverlay!.statusBarColor, Colors.transparent);
      expect(lightOverlay.statusBarIconBrightness, Brightness.dark);

      final darkOverlay = darkTheme.appBarTheme.systemOverlayStyle;
      expect(darkOverlay, isNotNull);
      expect(darkOverlay!.statusBarColor, Colors.transparent);
      expect(darkOverlay.statusBarIconBrightness, Brightness.light);
    });

    testWidgets(
      'AppTopBar uses transparent status bar overlay matching theme brightness',
      (WidgetTester tester) async {
        final lightTheme = expressiveTestTheme(
          Brightness.light,
          seedColor: Colors.pink,
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: lightTheme,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const Scaffold(
              appBar: AppTopBar(title: Text('Test Title')),
              body: SizedBox.shrink(),
            ),
          ),
        );

        final appBarWidget = tester.widget<AppBar>(find.byType(AppBar));
        expect(appBarWidget.backgroundColor, lightTheme.colorScheme.surface);
        expect(
          appBarWidget.systemOverlayStyle?.statusBarColor,
          Colors.transparent,
        );
        expect(
          appBarWidget.systemOverlayStyle?.statusBarIconBrightness,
          Brightness.dark,
        );
      },
    );

    testWidgets(
      'SettingsPage resolves dynamic surface color from ambient theme',
      (WidgetTester tester) async {
        final pinkTheme = expressiveTestTheme(
          Brightness.light,
          seedColor: Colors.pink,
        );

        // 设置页的“关于”入口读取全局更新状态，与应用里一样放在 ProviderScope 下。
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              theme: pinkTheme,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: const Scaffold(body: SettingsPage()),
            ),
          ),
        );

        // 设置 Tab 的页面底色取当前主题的 surface（没有设背景时）。
        final coloredBoxes = tester.widgetList<ColoredBox>(
          find.descendant(
            of: find.byType(SettingsPage),
            matching: find.byType(ColoredBox),
          ),
        );
        expect(
          coloredBoxes.any((box) => box.color == pinkTheme.colorScheme.surface),
          isTrue,
        );
      },
    );
  });
}
