// 从平台通道测试动作与菜单的双向协议。Widget 测试看不到 UIKit 展开的菜单，
// 只验证发给 UIKit 的菜单内容及回调效果；设备触摸与视觉验收单独进行。
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/core/services/app_service.dart';
import 'package:node_diary/core/services/ios_liquid_glass_platform.dart';
import 'package:node_diary/ui/diaries/widgets/diary_preview/diary_preview_top_bar.dart';
import 'package:node_diary/ui/widgets/app_modal/app_modal_bottom_sheet.dart';
import 'package:node_diary/ui/widgets/expressive_icon_swap.dart';
import 'package:node_diary/ui/widgets/expressive_menu/expressive_menu.dart';
import 'package:node_diary/ui/widgets/floating_top_bar/floating_action_island.dart';
import 'package:node_diary/ui/widgets/floating_top_bar/floating_island.dart';
import 'package:node_diary/ui/widgets/floating_top_bar/floating_top_bar_host.dart';

import '../../support/ios_liquid_glass_harness.dart';

final _ios = TargetPlatformVariant.only(TargetPlatform.iOS);

Widget _actions(List<String> log, {String entry = 'A', bool busy = false}) {
  return FloatingActionIsland.buttons(
    buttons: [
      FloatingIslandButton(
        id: 'save',
        tooltip: busy ? 'Saved' : 'Save',
        icon: ExpressiveIconSwap(
          switchKey: busy,
          child: FaIcon(
            busy ? FontAwesomeIcons.check : FontAwesomeIcons.floppyDisk,
            size: 16,
          ),
        ),
        onPressed: busy ? null : () => log.add('save:$entry'),
      ),
      FloatingIslandButton.menu(
        id: 'more',
        tooltip: 'More',
        icon: const FaIcon(FontAwesomeIcons.ellipsisVertical, size: 16),
        items: [
          const ExpressiveMenuItem(onPressed: null, child: Text('Unavailable')),
          ExpressiveSubmenuItem(
            menuChildren: [
              ExpressiveMenuItem(
                leadingIcon: const FaIcon(FontAwesomeIcons.bookmark, size: 16),
                selected: true,
                closeOnActivate: false,
                summary: const Text('Pinned'),
                onPressed: () => log.add('pin:$entry'),
                child: const Text('Pin'),
              ),
              const ExpressiveMenuItem(onPressed: null, child: Text('Locked')),
            ],
            child: const Text('Organize'),
          ),
          const ExpressiveMenuDivider(),
          ExpressiveMenuItem(
            destructive: true,
            onPressed: () => log.add('delete:$entry'),
            child: const Text('Delete'),
          ),
        ],
      ),
    ],
  );
}

List<Map> _menu(TestIosPlatformView group) =>
    (group.items.singleWhere((row) => row['id'] == 'more')['menu'] as List)
        .cast<Map>();

void main() {
  late GlassIslandHarness harness;
  setUp(() {
    harness = GlassIslandHarness()..install();
  });
  tearDown(IosLiquidGlassPlatform.debugReset);

  for (final brightness in Brightness.values) {
    testWidgets('更多与子菜单交由 UIKit，选择只经 onMenuAction 执行一次（${brightness.name}）', (
      tester,
    ) async {
      final log = <String>[];
      await pumpGlassIsland(tester, _actions(log), brightness: brightness);
      final group = harness.buttons.single;
      expect(group.items.last['enabled'], isTrue);
      expect(
        group.items.last['codePoint'],
        FontAwesomeIcons.ellipsisVertical.codePoint,
      );
      final menu = _menu(group);
      expect(menu.map((e) => e['kind']), [
        'action',
        'submenu',
        'divider',
        'action',
      ]);
      expect(menu.first['enabled'], isFalse);
      expect(menu[1]['label'], 'Organize');
      final children = (menu[1]['children'] as List).cast<Map>();
      expect(children.map((e) => e['label']), ['Pin', 'Locked']);
      final pin = children.first;
      expect(pin['summary'], 'Pinned');
      expect(pin['selected'], isTrue);
      expect(pin['closeOnActivate'], isFalse);
      expect(pin['codePoint'], FontAwesomeIcons.bookmark.codePoint);
      expect(
        pin['fontFamily'],
        endsWith(FontAwesomeIcons.bookmark.fontFamily!),
      );
      expect(pin['size'], 16);
      expect(children.last['enabled'], isFalse);
      final delete = menu.last;
      expect(delete['label'], 'Delete');
      expect(delete['destructive'], isTrue);
      expect(delete['closeOnActivate'], isTrue);
      expect(
        delete['id'],
        isA<String>().having((id) => id.isNotEmpty, '非空', isTrue),
      );
      expect(pin['id'], isNot(delete['id']));

      // 误发更多按钮本身、混淆按钮和菜单通道、禁用项都不能触发动作或叠弹 Flutter 菜单。
      await group.send('onAction', 'more');
      await group.send('onAction', delete['id']);
      for (final id in [
        'save',
        'missing',
        menu.first['id'],
        menu[1]['id'],
        menu[2]['id'],
        children.last['id'],
      ]) {
        await group.send('onMenuAction', id);
      }
      await tester.pumpAndSettle();
      expect(log, isEmpty);
      expect(find.byType(ExpressiveMenuButton), findsNothing);
      expect(find.byType(ExpressiveMenuAnchor), findsNothing);
      expect(find.byType(ExpressiveMenuItem), findsNothing);
      await group.send('onMenuAction', pin['id']);
      await tester.pumpAndSettle();
      expect(log, ['pin:A']);
      await group.send('onMenuAction', delete['id']);
      await tester.pumpAndSettle();
      expect(log, ['pin:A', 'delete:A']);
    }, variant: _ios);
  }

  testWidgets('同位置换篇后，旧菜单版本和已卸载视图都不能触发新旧动作', (tester) async {
    final log = <String>[];
    await pumpGlassIsland(tester, _actions(log));
    final group = harness.buttons.single;
    final old = _menu(group);
    final oldPin = old[1]['children'][0]['id'];
    await pumpGlassIsland(tester, _actions(log, entry: 'B'));
    expect(harness.buttons.single, same(group));
    final current = _menu(group);
    expect(current.last['label'], old.last['label']);
    expect(current.last['id'], isNot(old.last['id']));
    await group.send('onMenuAction', old.last['id']);
    await group.send('onMenuAction', oldPin);
    expect(log, isEmpty);
    await group.send('onMenuAction', current.last['id']);
    expect(log, ['delete:B']);
    await pumpGlassIsland(tester, const SizedBox.shrink());
    await group.send('onAction', 'save');
    await group.send('onMenuAction', current.last['id']);
    expect(log, ['delete:B']);
  }, variant: _ios);

  testWidgets('顶栏隐藏时丢弃迟到的按钮与菜单事件，恢复后原视图仍可交互', (tester) async {
    final log = <String>[];
    await pumpGlassIsland(
      tester,
      FloatingTopBarHost(
        hideOnScroll: true,
        trailing: _actions(log),
        child: const Center(child: Text('Body')),
      ),
    );
    final group = harness.buttons.single;
    final deleteId = _menu(group).last['id'];
    final saveEvent = group.actionEvent('save');
    for (final visible in [false, true]) {
      FloatingTopBarRevealNotification(
        revealed: visible,
      ).dispatch(tester.element(find.text('Body')));
      await tester.pumpAndSettle();
      expect(harness.buttons.single, same(group));
      expect(find.byType(UiKitView), visible ? findsOneWidget : findsNothing);
      expect(group.state['interactive'], visible);
      await group.send('onAction', saveEvent);
      await group.send('onMenuAction', deleteId);
      expect(log, isEmpty);
    }
    await group.send('onAction', 'save');
    await group.send('onMenuAction', _menu(group).last['id']);
    expect(log, ['save:A', 'delete:A']);
  }, variant: _ios);

  testWidgets('面板遮挡期间停止原生按压与菜单，关闭后原位恢复', (tester) async {
    final log = <String>[];
    await pumpGlassIsland(tester, _actions(log));
    final group = harness.buttons.single;
    final staleSave = group.actionEvent('save');
    final staleDelete = _menu(group).last['id'];
    final context = tester.element(find.byType(FloatingActionIsland));
    final sheet = showAppModalBottomSheet<void>(
      context: context,
      builder: (_) => const SizedBox(height: 180),
    );
    await tester.pumpAndSettle();
    expect(group.updates.single['interactive'], isFalse);
    await group.send('onAction', staleSave);
    await group.send('onMenuAction', staleDelete);
    expect(log, isEmpty);
    Navigator.of(context).pop();
    await tester.pumpAndSettle();
    await sheet;
    expect(harness.buttons.single, same(group));
    expect(group.updates.last, {'interactive': true});
    await group.send('onAction', staleSave);
    await group.send('onMenuAction', staleDelete);
    expect(log, isEmpty);
    await group.send('onAction', 'save');
    expect(log, ['save:A']);
  }, variant: _ios);

  testWidgets('图标、禁用与布局方向增量同步，按钮仅调用当前回调', (tester) async {
    final log = <String>[];
    Widget actions({bool busy = false, String entry = 'A', bool rtl = false}) =>
        Directionality(
          textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
          child: _actions(log, busy: busy, entry: entry),
        );
    await pumpGlassIsland(tester, actions());
    final group = harness.buttons.single;
    final oldSave = group.actionEvent('save');
    expect(
      group.items.first['codePoint'],
      FontAwesomeIcons.floppyDisk.codePoint,
    );
    await group.send('onAction', 'save');
    expect(log, ['save:A']);
    group.updates.clear();
    await pumpGlassIsland(tester, actions(busy: true));
    expect(group.updates.single.keys, ['items']);
    expect(group.items.first['enabled'], isFalse);
    expect(group.items.first['label'], 'Saved');
    expect(group.items.first['codePoint'], FontAwesomeIcons.check.codePoint);
    await group.send('onAction', 'save');
    await group.send('onAction', 'unknown');
    expect(log, ['save:A']);
    await pumpGlassIsland(
      tester,
      actions(entry: 'B', rtl: true),
      brightness: Brightness.dark,
    );
    expect(harness.buttons.single, same(group));
    expect(group.state['dark'], isTrue);
    expect(group.state['rtl'], isTrue);
    expect(group.items.first['enabled'], isTrue);
    await group.send('onAction', oldSave);
    expect(log, ['save:A']);
    await group.send('onAction', 'save');
    expect(log, ['save:A', 'save:B']);
  }, variant: _ios);

  testWidgets('自定义读屏名称的菜单项保留 Flutter 语义和原动作', (tester) async {
    final semantics = tester.ensureSemantics();
    var selected = 0;
    await pumpGlassIsland(
      tester,
      FloatingActionIsland.buttons(
        buttons: [
          FloatingIslandButton.menu(
            id: 'more',
            tooltip: 'More',
            icon: const FaIcon(FontAwesomeIcons.ellipsisVertical),
            items: [
              ExpressiveMenuItem(
                child: const Text('Short', semanticsLabel: 'Full action name'),
                onPressed: () => selected++,
              ),
            ],
          ),
        ],
      ),
    );
    expect(harness.buttons, isEmpty);
    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Full action name'), findsOneWidget);
    await tester.tap(find.text('Short'));
    expect(selected, 1);
    semantics.dispose();
  }, variant: _ios);

  testWidgets('关闭总开关恢复原有菜单和子菜单，再开启不接受旧通道点击', (tester) async {
    final log = <String>[];
    await pumpGlassIsland(tester, _actions(log));
    final original = harness.buttons.single;
    final settings = await ProviderScope.containerOf(
      tester.element(find.byType(FloatingActionIsland)),
      listen: false,
    ).read(settingsServiceProvider.future);
    await settings.setIosLiquidGlassEnabled(false);
    await tester.pumpAndSettle();
    expect(find.byType(UiKitView), findsNothing);
    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    expect(find.byType(ExpressiveMenuAnchor), findsOneWidget);
    await tester.tap(find.text('Organize'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pin'));
    await tester.pumpAndSettle();
    expect(log, ['pin:A']);
    expect(find.text('Pin'), findsOneWidget);
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    await settings.setIosLiquidGlassEnabled(true);
    await tester.pumpAndSettle();
    expect(harness.buttons, hasLength(2));
    await original.send('onMenuAction', _menu(original).last['id']);
    await harness.buttons.last.send('onAction', 'save');
    expect(log, ['pin:A', 'save:A']);
  }, variant: _ios);

  testWidgets('预览操作岛遇到带自定义尾部控件的条目时完整回退，不丢菜单动作', (tester) async {
    final log = <String>[];
    await pumpGlassIsland(
      tester,
      DiaryPreviewActionsIsland(
        actions: DiaryPreviewActions(
          onShare: () => log.add('share'),
          onEdit: () => log.add('edit'),
          moreItems: [
            ExpressiveMenuItem(
              trailingIcon: const Text('Ctrl+F'),
              onPressed: () => log.add('find'),
              child: const Text('Find'),
            ),
          ],
        ),
      ),
    );
    expect(harness.buttons, isEmpty);
    expect(find.byType(UiKitView), findsNothing);
    await tester.tap(find.byTooltip('Share'));
    await tester.tap(find.byType(ExpressiveMenuButton));
    await tester.pumpAndSettle();
    expect(find.text('Ctrl+F'), findsOneWidget);
    await tester.tap(find.text('Find'));
    await tester.pumpAndSettle();
    expect(log, ['share', 'find']);
  }, variant: _ios);

  testWidgets('高对比度时返回键、操作按钮和更多菜单均为 Flutter 控件', (tester) async {
    final log = <String>[];
    await pumpGlassIsland(
      tester,
      Row(
        children: [
          FloatingBackIsland(onPressed: () => log.add('back')),
          _actions(log),
        ],
      ),
      highContrast: true,
    );
    expect(harness.buttons, isEmpty);
    expect(harness.backgrounds, isEmpty);
    expect(find.byType(ExpressiveMenuButton), findsOneWidget);
    for (final tooltip in ['Back', 'Save']) {
      final button = find.byTooltip(tooltip);
      expect(
        tester.getSemantics(button),
        isSemantics(isButton: true, hasTapAction: true),
      );
      await tester.tap(button);
    }
    expect(log, ['back', 'save:A']);
  }, variant: _ios);
}
