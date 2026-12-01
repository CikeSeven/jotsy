import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/ai/widgets/ai_activity_pill.dart';
import 'package:node_diary/ui/app_surface/models/app_glass_style.dart';
import 'package:node_diary/ui/app_surface/models/app_surface_enums.dart';
import 'package:node_diary/ui/app_surface/widgets/app_glass_scope.dart';
import 'package:node_diary/ui/diaries/widgets/diary_ai/diary_image_ai_overlay.dart';
import 'package:node_diary/ui/widgets/expressive_loading_indicator.dart';

import '../../support/expressive_test_theme.dart';

void main() {
  final l10n = lookupAppLocalizations(const Locale('en'));

  Widget wrap(
    Widget child, {
    Brightness brightness = Brightness.light,
    bool glass = false,
    bool disableAnimations = false,
  }) {
    final style = AppGlassStyle(
      mode: glass ? AppGlassMode.glass : AppGlassMode.classic,
    );
    return MaterialApp(
      theme: expressiveTestTheme(brightness),
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: disableAnimations),
        child: AppGlassScope(
          style: style,
          child: Scaffold(body: Center(child: child)),
        ),
      ),
    );
  }

  testWidgets('shows loading state, reveals elapsed timer after 3s, stops and '
      'cleans up cleanly', (tester) async {
    var stopped = 0;
    final activities = ValueNotifier<List<AiActivityItem>>(<AiActivityItem>[
      AiActivityItem(
        id: 'title',
        label: l10n.aiGeneratingTitle,
        startedAt: DateTime.now(),
        onStop: () => stopped++,
      ),
    ]);
    addTearDown(activities.dispose);

    await tester.pumpWidget(
      wrap(
        Stack(
          fit: StackFit.expand,
          children: <Widget>[AiActivityOverlay(activities: activities)],
        ),
      ),
    );
    await tester.pump();

    expect(find.text(l10n.aiGeneratingTitle), findsOneWidget);
    expect(find.byType(ExpressiveLoadingIndicator), findsOneWidget);
    // 3 秒内不显示计时。
    expect(find.text('0:02'), findsNothing);

    await tester.pump(const Duration(seconds: 3));
    expect(find.text('0:03'), findsOneWidget);

    await tester.tap(find.byTooltip(l10n.aiPanelStop));
    expect(stopped, 1);

    // 清空后平滑退场并完全卸下指示器与计时器（pumpAndSettle 可正常结束）。
    activities.value = const <AiActivityItem>[];
    await tester.pumpAndSettle();
    expect(find.text(l10n.aiGeneratingTitle), findsNothing);
    expect(find.byType(ExpressiveLoadingIndicator), findsNothing);
  });

  testWidgets('aggregates concurrent items and renders ready action state', (
    tester,
  ) async {
    var tapped = 0;
    var dismissed = 0;
    await tester.pumpWidget(
      wrap(
        AiActivityPill(
          items: <AiActivityItem>[
            AiActivityItem(id: 'a', label: l10n.aiGeneratingTitle),
            AiActivityItem(id: 'b', label: l10n.aiImageDescribing),
          ],
        ),
      ),
    );
    await tester.pump();
    expect(
      find.text(l10n.aiActivityMoreCount(l10n.aiGeneratingTitle, 1)),
      findsOneWidget,
    );

    await tester.pumpWidget(
      wrap(
        AiActivityPill(
          items: <AiActivityItem>[
            AiActivityItem(
              id: 'ready',
              label: l10n.aiSuggestReady,
              actionLabel: l10n.aiSuggestView,
              ready: true,
              onTap: () => tapped++,
              onStop: () => dismissed++,
            ),
          ],
        ),
        brightness: Brightness.dark,
        glass: true,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(l10n.aiSuggestReady), findsOneWidget);
    expect(find.text(l10n.aiSuggestView), findsOneWidget);
    expect(find.byType(ExpressiveLoadingIndicator), findsNothing);

    await tester.tap(find.text(l10n.aiSuggestView));
    expect(tapped, 1);
    await tester.tap(find.byTooltip(l10n.commonClose));
    expect(dismissed, 1);
  });

  testWidgets('respects disableAnimations and settles immediately', (
    tester,
  ) async {
    final activities = ValueNotifier<List<AiActivityItem>>(<AiActivityItem>[
      AiActivityItem(id: 'x', label: l10n.aiImageDescribing),
    ]);
    addTearDown(activities.dispose);

    await tester.pumpWidget(
      wrap(
        Stack(
          fit: StackFit.expand,
          children: <Widget>[AiActivityOverlay(activities: activities)],
        ),
        glass: true,
        disableAnimations: true,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(l10n.aiImageDescribing), findsOneWidget);

    activities.value = const <AiActivityItem>[];
    await tester.pumpAndSettle();
    expect(find.text(l10n.aiImageDescribing), findsNothing);
  });

  testWidgets(
    'DiaryImageAiOverlay shows full pill on wide images and compact circle on '
    'narrow or thumbnail images without overflow',
    (tester) async {
      await tester.pumpWidget(
        wrap(
          DiaryImageAiOverlay(
            borderRadius: BorderRadius.circular(16),
            child: const SizedBox(width: 280, height: 180),
          ),
        ),
      );
      await tester.pump();
      expect(find.text(l10n.aiImageDescribing), findsOneWidget);
      expect(find.byType(ExpressiveLoadingIndicator), findsOneWidget);

      await tester.pumpWidget(
        wrap(
          DiaryImageAiOverlay(
            borderRadius: BorderRadius.circular(12),
            compact: true,
            child: const SizedBox(width: 100, height: 100),
          ),
        ),
      );
      await tester.pump();
      expect(find.text(l10n.aiImageDescribing), findsNothing);
      expect(find.byType(ExpressiveLoadingIndicator), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
