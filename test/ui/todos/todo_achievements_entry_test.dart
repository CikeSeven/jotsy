import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/core/services/app_service.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/settings/widgets/settings_card_group.dart';
import 'package:node_diary/ui/settings/widgets/settings_nav_tile.dart';
import 'package:node_diary/ui/settings/widgets/settings_option_tiles.dart';
import 'package:node_diary/ui/todos/models/todo_settings.dart';
import 'package:node_diary/ui/todos/pages/todo_achievements_page.dart';
import 'package:node_diary/ui/todos/pages/todo_settings_page.dart';
import 'package:node_diary/ui/todos/providers/todo_providers.dart';
import 'package:node_diary/ui/todos/providers/todo_reminder_providers.dart';
import 'package:node_diary/ui/widgets/expressive_menu/expressive_menu.dart';

import '../../support/fake_todo_notifications.dart';
import 'todo_achievements_harness.dart';
import 'todos_page_harness.dart';

void main() {
  final l10n = lookupAppLocalizations(const Locale('zh'));

  testWidgets('the more menu trophy opens the achievements page', (
    tester,
  ) async {
    await pumpTodosPage(
      tester,
      disableAnimations: true,
      prepare: (settings) => settings.setAppFeaturesRaw('{"todos":true}'),
    );
    try {
      await tester.tap(find.byTooltip(l10n.todoMore));
      await pumpAchievementTransition(tester);
      final item = find.widgetWithText(
        ExpressiveMenuItem,
        l10n.todoAchievementsTitle,
      );
      expect(item, findsOneWidget);
      expect(
        find.descendant(
          of: item,
          matching: find.byIcon(FontAwesomeIcons.trophy.data),
        ),
        findsOneWidget,
      );
      await tester.tap(item);
      await pumpAchievementTransition(tester);
      expect(find.byType(TodoAchievementsPage), findsOneWidget);
      expect(tester.takeException(), isNull);
    } finally {
      await unmountTodos(tester);
    }
  });

  testWidgets(
    'the achievements settings persist the popup toggle and open the page',
    (tester) async {
      await pumpTodoAchievementsApp(
        tester,
        home: const TodoSettingsPage(),
        overrides: [
          todoNotificationGatewayProvider.overrideWithValue(
            FakeTodoNotificationGateway(),
          ),
        ],
      );
      try {
        final container = ProviderScope.containerOf(
          tester.element(find.byType(TodoSettingsPage)),
        );
        final tile = find.widgetWithText(
          SettingsSwitchTile,
          l10n.todoMilestonePopupTitle,
        );
        await tester.scrollUntilVisible(tile, 300, maxScrolls: 12);
        final group = find.ancestor(
          of: tile,
          matching: find.byType(SettingsCardGroup),
        );
        expect(
          find.descendant(
            of: group,
            matching: find.text(l10n.todoAchievementsTitle),
          ),
          findsOneWidget,
        );
        final title = find.text(l10n.todoMilestonePopupTitle);
        await tester.ensureVisible(title);
        await pumpAchievementTransition(tester);
        expect(tester.widget<SettingsSwitchTile>(tile).value, isTrue);
        await tester.tap(title);
        await pumpAchievementTransition(tester);
        expect(tester.widget<SettingsSwitchTile>(tile).value, isFalse);
        expect(container.read(todoSettingsProvider).milestones.popup, isFalse);
        final service = await container.read(settingsServiceProvider.future);
        expect(
          TodoSettings.decode(service.todoSettingsRaw).milestones.popup,
          isFalse,
        );

        final nav = find.descendant(
          of: group,
          matching: find.widgetWithText(
            SettingsNavTile,
            l10n.todoMilestoneView,
          ),
        );
        await tester.ensureVisible(nav);
        await pumpAchievementTransition(tester);
        await tester.tap(nav);
        await pumpAchievementTransition(tester);
        expect(find.byType(TodoAchievementsPage), findsOneWidget);
        expect(tester.takeException(), isNull);
      } finally {
        await unmountTodos(tester);
      }
    },
  );
}
