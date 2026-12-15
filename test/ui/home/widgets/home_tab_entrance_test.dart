import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/ui/home/widgets/home_tab_entrance.dart';

import '../../../support/expressive_test_theme.dart';

void main() {
  Widget buildEntrance({
    required Brightness brightness,
    required int generation,
    bool disableAnimations = false,
  }) {
    final theme = expressiveTestTheme(brightness);
    return MediaQuery(
      data: MediaQueryData(disableAnimations: disableAnimations),
      child: MaterialApp(
        theme: theme,
        home: HomeTabEntrance(
          generation: generation,
          direction: 1,
          color: theme.colorScheme.surface,
          child: const SizedBox.expand(),
        ),
      ),
    );
  }

  FadeTransition coverTransition(WidgetTester tester) =>
      tester.widget<FadeTransition>(
        find
            .descendant(
              of: find.byType(HomeTabEntrance),
              matching: find.byType(FadeTransition),
            )
            .last,
      );

  testWidgets(
    'dark mode tab switch uses a light veil instead of blacking out',
    (WidgetTester tester) async {
      await tester.pumpWidget(
        buildEntrance(brightness: Brightness.dark, generation: 0),
      );
      expect(coverTransition(tester).opacity.value, 0);

      await tester.pumpWidget(
        buildEntrance(brightness: Brightness.dark, generation: 1),
      );
      // 起步当帧也不再用 1.0 全不透明深色遮盖整个屏幕。
      expect(
        coverTransition(tester).opacity.value,
        closeTo(HomeTabEntrance.darkCoverOpacity, 1e-6),
      );
      expect(coverTransition(tester).opacity.value, lessThan(0.25));

      await tester.pump(const Duration(milliseconds: 60));
      expect(
        coverTransition(tester).opacity.value,
        inExclusiveRange(0, HomeTabEntrance.darkCoverOpacity),
      );

      await tester.pumpAndSettle();
      expect(coverTransition(tester).opacity.value, 0);
    },
  );

  testWidgets(
    'light mode tab switch uses lightCoverOpacity and adapts on toggle',
    (WidgetTester tester) async {
      await tester.pumpWidget(
        buildEntrance(brightness: Brightness.light, generation: 0),
      );
      await tester.pumpWidget(
        buildEntrance(brightness: Brightness.light, generation: 1),
      );
      expect(
        coverTransition(tester).opacity.value,
        closeTo(HomeTabEntrance.lightCoverOpacity, 1e-6),
      );
      await tester.pumpAndSettle();

      // 运行期切到暗色模式落定后再次切页，立即改用更轻的暗色上限。
      await tester.pumpWidget(
        buildEntrance(brightness: Brightness.dark, generation: 1),
      );
      await tester.pumpAndSettle();
      await tester.pumpWidget(
        buildEntrance(brightness: Brightness.dark, generation: 2),
      );
      expect(
        coverTransition(tester).opacity.value,
        closeTo(HomeTabEntrance.darkCoverOpacity, 1e-6),
      );
      await tester.pumpAndSettle();
    },
  );

  testWidgets('reduce motion keeps the cover transparent on tab switch', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      buildEntrance(
        brightness: Brightness.dark,
        generation: 0,
        disableAnimations: true,
      ),
    );
    await tester.pumpWidget(
      buildEntrance(
        brightness: Brightness.dark,
        generation: 1,
        disableAnimations: true,
      ),
    );
    expect(coverTransition(tester).opacity.value, 0);
  });
}
