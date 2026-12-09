import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/mind_map/mind_map_document.dart';
import 'package:node_diary/core/database/mind_map/mind_map_ops.dart';
import 'package:node_diary/core/database/mind_map/mind_map_text.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/mind_maps/controllers/mind_map_editing_controller.dart';
import 'package:node_diary/ui/mind_maps/widgets/mind_map_outline_guides_painter.dart';
import 'package:node_diary/ui/mind_maps/widgets/mind_map_outline_row.dart';
import 'package:node_diary/ui/mind_maps/widgets/mind_map_outline_view.dart';

import '../../support/expressive_test_theme.dart';

/// 大纲视图层级竖线（#533）：二级及以下行在各祖先（一级起）行首标记中心
/// 下方绘制竖线，跨行无缝衔接、随可见子树收束、不遮挡行背景与选区。
void main() {
  MindMapDocument multiLevelTree() => MindMapOps.replaceRoot(
    MindMapDocument.blank(),
    mindMapNodeFromOutline(
      [
        'Root',
        '  Branch 1',
        '    Child 1A',
        '      Leaf 1A1',
        '      Leaf 1A2',
        '    Child 1B',
        '      Leaf 1B1',
        '  Branch 2',
        '    Child 2A',
        '  Branch 3',
      ].join('\n'),
    )!,
  );

  String idOf(MindMapDocument document, String text) => document.index.preorder
      .firstWhere((id) => document.index[id]!.text == text);

  Finder rowFinder(MindMapDocument document, String text) =>
      find.byKey(ValueKey<String>('outline-${idOf(document, text)}'));

  MindMapOutlineGuidesPainter? painterOf(
    WidgetTester tester,
    MindMapDocument document,
    String text,
  ) {
    final paint = tester.widget<CustomPaint>(
      find
          .descendant(
            of: rowFinder(document, text),
            matching: find.byType(CustomPaint),
          )
          .first,
    );
    return paint.painter as MindMapOutlineGuidesPainter?;
  }

  Future<void> pumpOutline(
    WidgetTester tester,
    MindMapEditingController controller, {
    Brightness brightness = Brightness.light,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: expressiveTestTheme(brightness),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: MindMapOutlineView(controller: controller)),
      ),
    );
    await tester.pumpAndSettle();
  }

  group('MindMapOutlineGuidesPainter geometry', () {
    test('skips depth 0 and depth 1 and emits 1..depth-1 columns for deeper '
        'rows with exact start/end flags', () {
      const size = Size(400, 44);
      const color = Color(0xFFCAC4D0);

      for (final shallow in <int>[0, 1]) {
        final painter = MindMapOutlineGuidesPainter(
          depth: shallow,
          previousDepth: 0,
          nextDepth: 2,
          color: color,
        );
        expect(painter.computeSegments(size), isEmpty);
      }

      // 模拟深层回跳：depth 5（单子节点）后面直接回到 depth 2。
      // level 1 延续，level 2/3 上接下收，level 4 起止均在本行。
      const deep = MindMapOutlineGuidesPainter(
        depth: 5,
        previousDepth: 4,
        nextDepth: 2,
        color: color,
      );
      final segments = deep.computeSegments(size);
      expect(segments.map((s) => s.level).toList(), <int>[1, 2, 3, 4]);

      expect(segments[0].starts, isFalse);
      expect(segments[0].ends, isFalse);
      expect(segments[0].top, closeTo(-0.5, 0.001));
      expect(segments[0].bottom, closeTo(44.5, 0.001));

      expect(segments[1].starts, isFalse);
      expect(segments[1].ends, isTrue);
      expect(segments[1].top, closeTo(-0.5, 0.001));
      expect(segments[1].bottom, closeTo(40, 0.001));

      expect(segments[2].starts, isFalse);
      expect(segments[2].ends, isTrue);

      expect(segments[3].starts, isTrue);
      expect(segments[3].ends, isTrue);
      expect(segments[3].top, closeTo(2, 0.001));
      expect(segments[3].bottom, closeTo(40, 0.001));
    });

    test('clips guides beyond narrow row width and skips degenerate heights '
        'or translucent seam overlap', () {
      // 窄容器中超出宽度的深层竖线不越界绘制。
      const narrow = MindMapOutlineGuidesPainter(
        depth: 6,
        previousDepth: 5,
        nextDepth: 6,
        color: Color(0xFFCAC4D0),
      );
      final visible = narrow.computeSegments(const Size(70, 40));
      // level 1 在 x=40，level 2 在 x=62，level 3 在 x=84 > 70。
      expect(visible.map((s) => s.level).toList(), <int>[1, 2]);

      // 高度小于起止留白之和时不生成倒置线段。
      expect(
        const MindMapOutlineGuidesPainter(
          depth: 2,
          previousDepth: 1,
          nextDepth: 0,
          color: Color(0xFFCAC4D0),
        ).computeSegments(const Size(200, 5)),
        isEmpty,
      );

      // 半透明颜色不重叠跨行接缝，避免接缝处叠色变深。
      final translucent = const MindMapOutlineGuidesPainter(
        depth: 3,
        previousDepth: 3,
        nextDepth: 3,
        color: Color(0x80CAC4D0),
      ).computeSegments(const Size(200, 40));
      expect(translucent.first.top, 0);
      expect(translucent.first.bottom, 40);
    });

    test(
      'shouldRepaint responds to depth, neighbor depths, and color changes',
      () {
        const base = MindMapOutlineGuidesPainter(
          depth: 3,
          previousDepth: 2,
          nextDepth: 3,
          color: Color(0xFFCAC4D0),
        );
        expect(base.shouldRepaint(base), isFalse);
        expect(
          base.shouldRepaint(
            const MindMapOutlineGuidesPainter(
              depth: 3,
              previousDepth: 2,
              nextDepth: 1,
              color: Color(0xFFCAC4D0),
            ),
          ),
          isTrue,
        );
        expect(
          base.shouldRepaint(
            const MindMapOutlineGuidesPainter(
              depth: 3,
              previousDepth: 2,
              nextDepth: 3,
              color: Color(0xFF49454F),
            ),
          ),
          isTrue,
        );
      },
    );
  });

  group('MindMapOutlineView guides integration', () {
    testWidgets('assigns guide painters only from depth 2 with exact alignment '
        'to ancestor leading icons and theme outlineVariant color', (
      tester,
    ) async {
      final controller = MindMapEditingController(multiLevelTree());
      addTearDown(controller.dispose);
      await pumpOutline(tester, controller);
      final doc = controller.document;

      // 中心主题与一级主题不画竖线。
      expect(painterOf(tester, doc, 'Root'), isNull);
      expect(painterOf(tester, doc, 'Branch 1'), isNull);
      expect(painterOf(tester, doc, 'Branch 2'), isNull);
      expect(painterOf(tester, doc, 'Branch 3'), isNull);

      // 二级与三级主题拿到正确的 neighbor 深度与主题 outlineVariant。
      final child1A = painterOf(tester, doc, 'Child 1A')!;
      expect(child1A.depth, 2);
      expect(child1A.previousDepth, 1);
      expect(child1A.nextDepth, 3);
      expect(child1A.indentStep, MindMapOutlineRow.indentStep);
      expect(
        child1A.leadingCenterOffset,
        MindMapOutlineRow.leadingCenterOffset,
      );
      expect(
        child1A.color,
        expressiveTestTheme(Brightness.light).colorScheme.outlineVariant,
      );

      final leaf1A1 = painterOf(tester, doc, 'Leaf 1A1')!;
      expect(leaf1A1.computeSegments(const Size(300, 44)), hasLength(2));
      expect(
        leaf1A1
            .computeSegments(const Size(300, 44))
            .map((s) => (s.starts, s.ends)),
        <(bool, bool)>[(false, false), (true, false)],
      );

      final leaf1A2 = painterOf(tester, doc, 'Leaf 1A2')!;
      expect(
        leaf1A2
            .computeSegments(const Size(300, 44))
            .map((s) => (s.starts, s.ends)),
        <(bool, bool)>[(false, false), (false, true)],
      );

      // Leaf 1B1 后是 Branch 2（depth 1）：level 1 延续至此收束，level 2 单行起止。
      final leaf1B1 = painterOf(tester, doc, 'Leaf 1B1')!;
      expect(
        leaf1B1
            .computeSegments(const Size(300, 44))
            .map((s) => (s.starts, s.ends)),
        <(bool, bool)>[(false, true), (true, true)],
      );

      // Child 2A 是 Branch 2 的唯一子级：level 1 单行起止。
      final child2A = painterOf(tester, doc, 'Child 2A')!;
      expect(
        child2A
            .computeSegments(const Size(300, 44))
            .map((s) => (s.starts, s.ends)),
        <(bool, bool)>[(true, true)],
      );

      // 竖线水平中心与对应一级祖先的折叠按钮中心完全对齐，且落在子行 Material 左侧。
      final branch1RowLeft = tester.getTopLeft(rowFinder(doc, 'Branch 1')).dx;
      final branch1ToggleCenter = tester
          .getCenter(
            find.descendant(
              of: rowFinder(doc, 'Branch 1'),
              matching: find.byType(IconButton),
            ),
          )
          .dx;
      expect(
        child1A.guideX(1),
        closeTo(branch1ToggleCenter - branch1RowLeft, 0.001),
      );
      final child1AMaterialLeft = tester
          .getTopLeft(
            find
                .descendant(
                  of: rowFinder(doc, 'Child 1A'),
                  matching: find.byType(Material),
                )
                .first,
          )
          .dx;
      expect(
        branch1RowLeft + child1A.guideX(1) + child1A.strokeWidth / 2,
        lessThan(child1AMaterialLeft),
      );
    });

    testWidgets('updates guide terminations dynamically when collapsing and '
        'expanding nodes, including in read-only mode', (tester) async {
      final controller = MindMapEditingController(
        multiLevelTree(),
        readOnly: true,
      );
      addTearDown(controller.dispose);
      await pumpOutline(tester, controller);
      final doc = controller.document;

      // 折叠前 Child 1B 后面是 Leaf 1B1（depth 3），所以 Child 1B 上 level 1 不收束。
      expect(painterOf(tester, doc, 'Child 1B')!.nextDepth, 3);

      // 只读模式下点 Child 1B 折叠其子级，Child 1B 成为 Branch 1 最后一个可见后代。
      await tester.tap(find.text('Child 1B'));
      await tester.pumpAndSettle();
      expect(find.text('Leaf 1B1'), findsNothing);
      final collapsedChild1B = painterOf(tester, doc, 'Child 1B')!;
      expect(collapsedChild1B.nextDepth, 1);
      expect(
        collapsedChild1B.computeSegments(const Size(300, 44)).single.ends,
        isTrue,
      );

      // 再展开后恢复衔接。
      await tester.tap(find.text('Child 1B'));
      await tester.pumpAndSettle();
      expect(find.text('Leaf 1B1'), findsOneWidget);
      expect(painterOf(tester, doc, 'Child 1B')!.nextDepth, 3);
    });

    testWidgets(
      'preserves TextField focus when indenting across depth 1 and 2',
      (tester) async {
        final controller = MindMapEditingController(multiLevelTree());
        addTearDown(controller.dispose);
        await pumpOutline(tester, controller);

        final branch2Id = idOf(controller.document, 'Branch 2');
        await tester.tap(find.text('Branch 2'));
        await tester.pump();
        await tester.pump();
        expect(controller.editingId, branch2Id);
        final editableBefore = tester.state<EditableTextState>(
          find.byType(EditableText),
        );
        expect(editableBefore.widget.focusNode.hasFocus, isTrue);

        // 将 Branch 2 从 depth 1 缩进到 depth 2（触发 painter 从 null 变为非空）。
        controller.commit(
          MindMapOps.indent(controller.document, branch2Id),
          select: branch2Id,
        );
        await tester.pump();
        expect(painterOf(tester, controller.document, 'Branch 2'), isNotNull);
        final editableAfter = tester.state<EditableTextState>(
          find.byType(EditableText),
        );
        expect(identical(editableBefore, editableAfter), isTrue);
        expect(editableAfter.widget.focusNode.hasFocus, isTrue);
      },
    );

    testWidgets('uses dark theme outlineVariant color in dark mode', (
      tester,
    ) async {
      final controller = MindMapEditingController(multiLevelTree());
      addTearDown(controller.dispose);
      await pumpOutline(tester, controller, brightness: Brightness.dark);

      final child = painterOf(tester, controller.document, 'Child 1A')!;
      expect(
        child.color,
        expressiveTestTheme(Brightness.dark).colorScheme.outlineVariant,
      );
    });
  });
}
