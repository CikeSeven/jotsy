// 只模拟平台通道，命中测试走 Flutter 渲染树；实际写入通过编辑器文档验证，
// 而不是把 UIKit 的选中态当成执行命令的证据。
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderUiKitView;
import 'package:flutter_test/flutter_test.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/core/database/diary_blocks/diary_blocks_schema.dart';
import 'package:node_diary/core/services/ios_liquid_glass_platform.dart';
import 'package:node_diary/ui/diaries/widgets/diary_color_panel/diary_color_panel.dart';
import 'package:node_diary/ui/diaries/widgets/diary_floating_toolbar_surface.dart';
import 'package:node_diary/ui/diaries/widgets/diary_mobile_toolbar.dart';
import 'package:node_diary/ui/diaries/widgets/diary_toolbar_more_panel.dart';

import '../../../support/diary_color_panel_harness.dart';
import '../../../support/ios_liquid_glass_harness.dart';

final _ios = TargetPlatformVariant.only(TargetPlatform.iOS);
final _surface = find.byType(DiaryFloatingToolbarSurface);
final _native = find.byType(UiKitView);

bool _hitsUIKit(WidgetTester tester, Offset point) => tester
    .hitTestOnBinding(point)
    .path
    .any((entry) => entry.target is RenderUiKitView);

Future<void> _press(
  WidgetTester tester,
  TestIosPlatformView row,
  String id,
) async {
  await row.send('onAction', id);
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadColorPanelFonts);
  late GlassIslandHarness harness;
  setUp(() {
    harness = GlassIslandHarness()..install();
  });
  tearDown(IosLiquidGlassPlatform.debugReset);

  for (final brightness in Brightness.values) {
    testWidgets(
      '${brightness.name} 下整卡只有一个 UIKit 视图，命中底行，更多与颜色面板由 Flutter 响应',
      (tester) async {
        final panel = await pumpColorPanel(
          tester,
          brightness: brightness,
          order: kDefaultDiaryToolbarOrder,
          wrapToolbar: withDiaryToolbarPresence,
        );
        final pushes = panel.routes.pushes;
        final collapsed = tester.getRect(_surface);
        expect(collapsed.size, const Size(336, 44));
        expect(tester.getRect(_native), collapsed);
        final view = tester.element(_native);
        expect(tester.widget<UiKitView>(_native).viewType, glassButtonsType);
        expect(
          find.descendant(of: _surface, matching: find.byType(BackdropFilter)),
          findsNothing,
        );
        expect(find.byTooltip(colorPanelMoreTooltip), findsNothing);
        expect(find.byTooltip('加粗'), findsNothing);
        expect(
          find.semantics.byPredicate((node) => node.platformViewId != null),
          findsOne,
        );
        final row = harness.buttons.single;
        expect(row.initial['barHeight'], isA<double>());
        expect(row.initial, {
          'toolbar': true,
          'interactive': true,
          'back': false,
          'dark': brightness == Brightness.dark,
          'rtl': false,
          'barHeight': 44.0,
          'items': row.items,
        });
        expect(row.items.map((item) => item['id']), [
          'undo',
          'redo',
          'recording',
          'bold',
          'italic',
          'underline',
          'more',
        ]);
        final colors = Theme.of(tester.element(_surface)).colorScheme;
        final bold = row.item('bold');
        expect(bold['label'], '加粗');
        expect(bold['codePoint'], FontAwesomeIcons.bold.codePoint);
        expect(bold['fontFamily'], FontAwesomeIcons.bold.fontFamily);
        expect(bold['size'], 14.0);
        expect(bold['color'], colors.onSurface.toARGB32());
        expect(bold['selectedColor'], colors.primaryContainer.toARGB32());
        expect(bold['selected'], isFalse);
        expect(row.item('more')['label'], colorPanelMoreTooltip);
        expect(row.item('more').containsKey('menu'), isFalse);
        for (final (index, item) in row.items.indexed) {
          final x = 8 + (index + 0.5) * 320 / 7;
          expect(item['centerX'], closeTo(x, 0.001));
          expect(item['extent'], 40.0);
          expect(
            _hitsUIKit(tester, collapsed.centerLeft + Offset(x, 0)),
            item['enabled'],
            reason: item['id'] as String,
          );
        }
        expect(
          _hitsUIKit(tester, collapsed.topLeft + const Offset(1, 1)),
          isFalse,
        );
        final morePoint =
            collapsed.centerLeft +
            Offset(row.item('more')['centerX'] as double, 0);
        expect(_hitsUIKit(tester, morePoint), isTrue);
        panel.editorFocus.requestFocus();
        await tester.pump();
        void checkCard({required bool expanded}) {
          final rect = tester.getRect(_surface);
          expect(tester.element(_native), same(view));
          expect(tester.getRect(_native), rect);
          expect(rect.bottomCenter, collapsed.bottomCenter);
          expect(rect.width, collapsed.width);
          expect(panel.extents.last, rect.height - collapsed.height);
          expect(
            rect.height,
            expanded ? greaterThan(collapsed.height) : equals(collapsed.height),
          );
          expect(row.item('more')['selected'], expanded);
          expect(
            row.item('more')['label'],
            expanded ? colorPanelHideMoreTooltip : colorPanelMoreTooltip,
          );
          expect(_hitsUIKit(tester, morePoint), isTrue);
          expect(panel.editorFocus.hasFocus, isTrue);
          expect(panel.routes.pushes, pushes);
        }

        await _press(tester, row, 'more');
        checkCard(expanded: true);
        expect(find.byType(DiaryToolbarMorePanel), findsOneWidget);
        final color = find.byTooltip(colorPanelTextTool);
        expect(_hitsUIKit(tester, tester.getCenter(color)), isFalse);
        await tester.tap(color);
        await tester.pumpAndSettle();
        checkCard(expanded: true);
        expect(find.byType(DiaryColorPanel), findsOneWidget);
        expect(
          _hitsUIKit(tester, tester.getCenter(find.byTooltip('红'))),
          isFalse,
        );
        await _press(tester, row, 'more');
        checkCard(expanded: false);
        expect(find.byType(DiaryColorPanel), findsNothing);
        expect(harness.buttons.single, same(row));
        expect(harness.backgrounds, isEmpty);
      },
      variant: _ios,
    );
  }

  testWidgets('只执行当前可用的工具一次，选区格式和增量状态一致，卸载后忽略旧事件', (tester) async {
    final panel = await pumpColorPanel(
      tester,
      order: kDefaultDiaryToolbarOrder,
      wrapToolbar: withDiaryToolbarPresence,
    );
    final row = harness.buttons.single;
    expect(row.item('redo')['enabled'], isFalse);
    expect(row.item('recording')['enabled'], isFalse);
    final selection = panel.controller.selection;
    for (final id in [
      null,
      3,
      'unknown',
      'text_color',
      'redo',
      'recording',
      'strike_through',
    ]) {
      await row.send('onAction', id);
    }
    await row.send('onMenuAction', 'more');
    await tester.pumpAndSettle();
    expect(find.byType(DiaryToolbarPanelFrame), findsNothing);
    expect(colorPanelAttributesAt(panel.controller, 0), isNull);
    expect(panel.controller.selection, selection);
    await _press(tester, row, 'bold');
    expect(colorPanelAttributesAt(panel.controller, 0), {'bold': true});
    expect(row.item('bold')['selected'], isTrue);
    expect(row.item('undo')['enabled'], isTrue);
    expect(row.updates.last.keys, ['items']);
    await _press(tester, row, 'bold');
    expect(colorPanelAttributesAt(panel.controller, 0), isNull);
    expect(row.item('bold')['selected'], isFalse);
    expect(harness.buttons.single, same(row));
    await tester.pumpWidget(const SizedBox.shrink());
    await _press(tester, row, 'bold');
    expect(colorPanelAttributesAt(panel.controller, 0), isNull);
    expect(tester.takeException(), isNull);
  }, variant: _ios);

  testWidgets('自定义排序、隐藏与大小变化更新原行，紧凑排布不保留旧动作', (tester) async {
    const order = [
      DiaryToolbarItem.italic,
      DiaryToolbarItem.bold,
      DiaryToolbarItem.textColor,
    ];
    final panel = await pumpColorPanel(
      tester,
      order: order,
      wrapToolbar: withDiaryToolbarPresence,
    );
    final row = harness.buttons.single;
    expect(row.items.take(3).map((item) => item['id']), [
      'italic',
      'bold',
      'text_color',
    ]);
    await pumpColorPanel(
      tester,
      reuse: panel,
      order: order,
      wrapToolbar: withDiaryToolbarPresence,
      size: DiaryToolbarSize.large,
      hiddenItems: DiaryToolbarItem.values.toSet()
        ..removeAll([DiaryToolbarItem.italic, DiaryToolbarItem.textColor]),
    );
    expect(harness.buttons.single, same(row));
    expect(row.state['barHeight'], closeTo(52.8, 0.001));
    expect(row.items.map((item) => item['id']), ['italic', 'text_color']);
    expect(row.items.map((item) => item['centerX']), [143.0, 193.0]);
    expect(row.item('italic')['extent'], 48.0);
    expect(row.item('italic')['size'], closeTo(16.8, 0.001));
    expect(_hitsUIKit(tester, tester.getCenter(_native)), isFalse);
    await _press(tester, row, 'more');
    await _press(tester, row, 'bold');
    expect(colorPanelAttributesAt(panel.controller, 0), isNull);
    expect(find.byType(DiaryToolbarPanelFrame), findsNothing);
    await _press(tester, row, 'text_color');
    expect(row.item('text_color')['selected'], isTrue);
    await tester.tap(find.byTooltip('红'));
    await tester.pumpAndSettle();
    expect(colorPanelAttributesAt(panel.controller, 0), {'color': '#FFE5484D'});
    expect(row.item('text_color')['dotColor'], 0xffe5484d);
  }, variant: _ios);

  testWidgets('原生撤销重做各执行一步，耗尽后在下一帧前拒绝旧事件', (tester) async {
    final panel = await pumpColorPanel(
      tester,
      order: kDefaultDiaryToolbarOrder,
      wrapToolbar: withDiaryToolbarPresence,
    );
    final row = harness.buttons.single;
    String text() =>
        panel.controller.document.root.children.single.delta!.toPlainText();

    expect(text(), 'hello');
    expect(row.item('undo')['enabled'], isTrue);
    expect(row.item('redo')['enabled'], isFalse);
    await row.send('onAction', 'undo');
    expect(text(), isEmpty);
    await row.send('onAction', 'undo');
    await tester.pumpAndSettle();
    expect(text(), isEmpty);
    expect(row.item('undo')['enabled'], isFalse);
    expect(row.item('redo')['enabled'], isTrue);
    await row.send('onAction', 'redo');
    expect(text(), 'hello');
    await row.send('onAction', 'redo');
    await tester.pumpAndSettle();
    expect(text(), 'hello');
    expect(row.item('undo')['enabled'], isTrue);
    expect(row.item('redo')['enabled'], isFalse);
  }, variant: _ios);

  testWidgets('收进更多的录音正在使用时同步提示点和读屏值，展开后移除', (tester) async {
    final panel = await pumpColorPanel(
      tester,
      order: [
        for (final item in kDefaultDiaryToolbarOrder)
          if (item != DiaryToolbarItem.recording) item,
        DiaryToolbarItem.recording,
      ],
      recordingOpen: true,
      wrapToolbar: withDiaryToolbarPresence,
    );
    final row = harness.buttons.single;
    final more = row.item('more');
    expect(
      more['dotColor'],
      Theme.of(tester.element(_surface)).colorScheme.primary.toARGB32(),
    );
    expect(more['value'], isNotEmpty);
    await _press(tester, row, 'more');
    expect(row.item('more')['selected'], isTrue);
    expect(row.item('more')['dotColor'], isNull);
    expect(row.item('more')['value'], isNull);
    expect(panel.extents.last, greaterThan(0));
  }, variant: _ios);

  testWidgets('原生缩进双键占两列，增减首行缩进后同步切换可用状态和触摸区域', (tester) async {
    final panel = await pumpColorPanel(
      tester,
      order: const [DiaryToolbarItem.indent],
      wrapToolbar: withDiaryToolbarPresence,
    );
    final row = harness.buttons.single;
    expect(row.items.take(2).map((item) => item['id']), ['indent', 'outdent']);
    expect(row.item('indent')['label'], '增加缩进');
    expect(row.item('outdent')['label'], '减少缩进');
    expect(row.item('indent')['codePoint'], FontAwesomeIcons.indent.codePoint);
    expect(
      row.item('outdent')['codePoint'],
      FontAwesomeIcons.outdent.codePoint,
    );
    final center = tester.getRect(_native).centerLeft;
    void checkIndent(bool indented) {
      final attrs = panel.controller.state.getNodeAtPath([0])!.attributes;
      expect(attrs[kDiaryParagraphIndentKey], indented ? isTrue : isNull);
      for (final (id, dx, enabled) in [
        ('indent', -22, !indented),
        ('outdent', 22, indented),
      ]) {
        final x = 8 + 320 / 7 + dx;
        expect(row.item(id)['centerX'], closeTo(x, 0.001));
        expect(row.item(id)['enabled'], enabled);
        expect(_hitsUIKit(tester, center + Offset(x, 0)), enabled);
      }
    }

    checkIndent(false);
    await _press(tester, row, 'outdent');
    checkIndent(false);
    await _press(tester, row, 'indent');
    checkIndent(true);
    await _press(tester, row, 'outdent');
    checkIndent(false);
    expect(harness.buttons.single, same(row));
  }, variant: _ios);
}
