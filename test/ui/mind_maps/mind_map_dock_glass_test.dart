import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/mind_map/mind_map_document.dart';
import 'package:node_diary/core/services/ios_liquid_glass_platform.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/mind_maps/controllers/mind_map_editing_controller.dart';
import 'package:node_diary/ui/mind_maps/sections/mind_map_node_sheets.dart';
import 'package:node_diary/ui/mind_maps/widgets/mind_map_dock.dart';

import '../../support/ios_liquid_glass_harness.dart';

void main() {
  final ios = TargetPlatformVariant.only(TargetPlatform.iOS);
  final dock = find.byType(MindMapDock);
  final native = find.descendant(of: dock, matching: find.byType(UiKitView));
  late GlassIslandHarness harness;
  late MindMapEditingController controller;

  setUp(() {
    harness = GlassIslandHarness()..install();
    controller = MindMapEditingController(MindMapDocument.blank());
  });
  tearDown(() {
    controller.dispose();
    IosLiquidGlassPlatform.debugReset();
  });

  Widget buildDock() => Builder(
    builder: (context) => MindMapDock(
      controller: controller,
      onOpenStyle: () {},
      onFit: () {},
      onInsert: (id) => showMindMapInsertSheet(context, controller, id),
      onNodeStyle: (_) {},
      onCopy: () {},
      onCut: () {},
      onPaste: () {},
    ),
  );

  for (final brightness in Brightness.values) {
    testWidgets('${brightness.name} 下导图工具坞切换工具时复用 18dp 原生外壳，插入面板可操作', (
      tester,
    ) async {
      await pumpGlassIsland(tester, buildDock(), brightness: brightness);
      final l10n = tester.element(dock).l10n;
      expect(tester.widget<UiKitView>(native).viewType, glassIslandType);
      expect(tester.getRect(native), tester.getRect(dock));

      await tester.tap(find.byTooltip(l10n.mindMapAddTopic));
      await tester.pumpAndSettle();
      expect(tester.getRect(native), tester.getRect(dock));
      expect(harness.backgrounds, [
        {'dark': brightness == Brightness.dark, 'cornerRadius': 18.0},
      ]);
      expect(harness.buttons, isEmpty);

      await tester.tap(find.byTooltip(l10n.mindMapInsert));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10n.mindMapTask));
      await tester.pumpAndSettle();
      expect(controller.document.root.children.single.isTask, isTrue);
    }, variant: ios);
  }

  testWidgets('高对比度下导图工具坞回退 Flutter，仍可添加主题', (tester) async {
    await pumpGlassIsland(tester, buildDock(), highContrast: true);
    final l10n = tester.element(dock).l10n;
    await tester.tap(find.byTooltip(l10n.mindMapAddTopic));
    await tester.pumpAndSettle();
    expect(find.byTooltip(l10n.mindMapInsert), findsOneWidget);
    expect(native, findsNothing);
    expect(harness.backgrounds, isEmpty);
    expect(harness.buttons, isEmpty);
  }, variant: ios);
}
