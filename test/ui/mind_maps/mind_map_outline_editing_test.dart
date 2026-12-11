import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/core/database/mind_map/mind_map_document.dart';
import 'package:node_diary/core/database/mind_map/mind_map_ops.dart';
import 'package:node_diary/core/database/mind_map/mind_map_text.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/mind_maps/controllers/mind_map_editing_controller.dart';
import 'package:node_diary/ui/mind_maps/widgets/mind_map_outline_parts.dart';
import 'package:node_diary/ui/mind_maps/widgets/mind_map_outline_view.dart';
import 'package:node_diary/ui/mind_maps/widgets/mind_map_workspace.dart';

import '../../support/expressive_test_theme.dart';

/// 大纲节点点击精准落光标、备注小字预览与标签胶囊（#543）。
void main() {
  MindMapDocument sampleTree() => MindMapOps.replaceRoot(
    MindMapDocument.blank(),
    mindMapNodeFromOutline('Plan\n  ABCDEFGHIJKLMNOP\n  EmptyChild')!,
  );

  String idOf(MindMapDocument doc, String text) =>
      doc.index.preorder.firstWhere((id) => doc.index[id]!.text == text);

  Future<void> pumpOutline(
    WidgetTester tester,
    MindMapEditingController controller, {
    void Function(String id, String part)? onNodePart,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: expressiveTestTheme(Brightness.light),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: MindMapOutlineView(
              controller: controller,
              onNodePart: onNodePart,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('tapping an outline topic places the caret near the tapped '
      'character instead of always jumping to the end', (tester) async {
    final controller = MindMapEditingController(sampleTree());
    addTearDown(controller.dispose);
    await pumpOutline(tester, controller);

    final id = idOf(controller.document, 'ABCDEFGHIJKLMNOP');
    final textFinder = find.text('ABCDEFGHIJKLMNOP');
    final rect = tester.getRect(textFinder);

    // 点在文字偏左（靠近开头）：光标落在前半段，不再跳到末尾 16。
    await tester.tapAt(Offset(rect.left + 12, rect.center.dy));
    await tester.pump();
    await tester.pump();
    expect(controller.editingId, id);
    final nearStart = controller.textSession.current!.selection.baseOffset;
    expect(nearStart, greaterThanOrEqualTo(0));
    expect(nearStart, lessThan(6));

    // 退出编辑后再点在文字偏右空白处：光标落在行尾。
    controller.stopEditing();
    await tester.pump();
    await tester.tapAt(Offset(rect.right - 2, rect.center.dy));
    await tester.pump();
    await tester.pump();
    expect(controller.editingId, id);
    final nearEnd = controller.textSession.current!.selection.baseOffset;
    expect(nearEnd, greaterThan(nearStart));

    // 通过控制器非点击进入编辑（如快捷键 / 菜单）：默认仍在行尾。
    controller.stopEditing();
    await tester.pump();
    controller.startEditing(id);
    await tester.pump();
    await tester.pump();
    expect(controller.textSession.current!.selection.baseOffset, 16);
  });

  testWidgets('tapping an empty outline topic places caret at offset 0', (
    tester,
  ) async {
    var doc = sampleTree();
    final emptyId = idOf(doc, 'EmptyChild');
    doc = MindMapOps.setText(doc, emptyId, '');
    final controller = MindMapEditingController(doc);
    addTearDown(controller.dispose);
    await pumpOutline(tester, controller);

    await tester.tap(find.byKey(ValueKey<String>('outline-$emptyId')));
    await tester.pump();
    await tester.pump();
    expect(controller.editingId, emptyId);
    expect(controller.textSession.current!.selection.baseOffset, 0);
  });

  testWidgets('outline row previews note below text without trailing note icon '
      'and renders label chips', (tester) async {
    var doc = sampleTree();
    final id = idOf(doc, 'ABCDEFGHIJKLMNOP');
    doc = MindMapOps.updateNode(
      doc,
      id,
      (n) => n.copyWith(
        note: 'First note line\nSecond note line',
        labels: const <String>['work', 'urgent'],
      ),
    );
    final controller = MindMapEditingController(doc);
    addTearDown(controller.dispose);
    final tapped = <(String, String)>[];
    await pumpOutline(
      tester,
      controller,
      onNodePart: (nodeId, part) => tapped.add((nodeId, part)),
    );

    // 备注以小字预览在下方展示，不再在行尾显示备注图标。
    expect(find.byType(MindMapOutlineNotePreview), findsOneWidget);
    expect(find.text('First note line\nSecond note line'), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (w) => w is FaIcon && w.icon == FontAwesomeIcons.solidNoteSticky.data,
      ),
      findsNothing,
    );

    // 标签胶囊在大纲行下方正常展示。
    expect(find.byType(MindMapOutlineLabels), findsOneWidget);
    expect(find.text('work'), findsOneWidget);
    expect(find.text('urgent'), findsOneWidget);

    await tester.tap(find.text('First note line\nSecond note line'));
    await tester.pump();
    await tester.tap(find.text('work'));
    await tester.pump();
    expect(tapped, <(String, String)>[(id, 'note'), (id, 'labels')]);
  });

  testWidgets(
    'workspace opens label sheet when tapping label chip in outline',
    (tester) async {
      var doc = sampleTree();
      final id = idOf(doc, 'ABCDEFGHIJKLMNOP');
      doc = MindMapOps.updateNode(
        doc,
        id,
        (n) => n.copyWith(labels: const <String>['idea']),
      );
      final controller = MindMapEditingController(doc)..outlineView = true;
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: expressiveTestTheme(Brightness.light),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(body: MindMapWorkspace(controller: controller)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('idea'));
      await tester.pumpAndSettle();
      expect(find.byType(InputChip), findsOneWidget);
    },
  );

  testWidgets('outline editing accessory bar toggles task without dismissing '
      'editing and restores editing + caret after closing note sheet', (
    tester,
  ) async {
    final controller = MindMapEditingController(sampleTree())
      ..outlineView = true;
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: expressiveTestTheme(Brightness.light),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: MindMapWorkspace(controller: controller)),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final id = idOf(controller.document, 'ABCDEFGHIJKLMNOP');
    controller.startEditing(id, caretOffset: 4);
    await tester.pump();
    await tester.pump();
    expect(controller.textSession.current!.selection.baseOffset, 4);

    // 直接在编辑态切换待办：不断开编辑、光标不变。
    await tester.tap(find.byTooltip('Checkbox'));
    await tester.pump();
    expect(controller.document.index[id]!.isTask, isTrue);
    expect(controller.editingId, id);
    expect(controller.textSession.current!.selection.baseOffset, 4);

    // 直接在编辑态打开备注面板写备注，关掉面板后自动恢复编辑与原光标 4。
    await tester.tap(find.byTooltip('Note'));
    await tester.pumpAndSettle();
    final noteField = find.byType(TextField).last;
    await tester.enterText(noteField, 'Quick note');
    await tester.pump();
    Navigator.of(tester.element(noteField)).pop();
    await tester.pumpAndSettle();
    expect(controller.document.index[id]!.note, 'Quick note');
    expect(controller.editingId, id);
    expect(controller.textSession.current!.selection.baseOffset, 4);
  });

  testWidgets(
    'desktop editing format bar exposes quick insert actions while editing',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final controller = MindMapEditingController(sampleTree())
        ..outlineView = true;
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: expressiveTestTheme(Brightness.light),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(body: MindMapWorkspace(controller: controller)),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final id = idOf(controller.document, 'ABCDEFGHIJKLMNOP');
      controller.startEditing(id, caretOffset: 2);
      await tester.pump();
      await tester.pump();

      await tester.tap(find.byTooltip('Checkbox'));
      await tester.pump();
      expect(controller.document.index[id]!.isTask, isTrue);
      expect(controller.editingId, id);
      debugDefaultTargetPlatformOverride = null;
    },
  );
}
