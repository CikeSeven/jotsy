// 通过同一颗胶囊的实例通道测试按钮、菜单与过期事件；不可表达时实际点击
// Flutter 原控件，确认没有为了保留玻璃而丢掉业务操作。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/core/services/ios_liquid_glass_platform.dart';
import 'package:node_diary/ui/widgets/app_top_bar.dart';
import 'package:node_diary/ui/widgets/expressive_menu/expressive_menu.dart';
import 'package:node_diary/ui/widgets/form_width.dart';

import '../../support/ios_liquid_glass_harness.dart';

final _ios = TargetPlatformVariant.only(TargetPlatform.iOS);

Widget _edit(VoidCallback? onPressed) => IconButton(
  tooltip: 'Edit',
  icon: const FaIcon(FontAwesomeIcons.penToSquare, size: 16),
  onPressed: onPressed,
);

Widget _more(VoidCallback onDelete, {bool enabled = true, Widget? trailing}) =>
    ExpressiveMenuButton(
      tooltip: 'More',
      enabled: enabled,
      icon: const FaIcon(FontAwesomeIcons.ellipsisVertical, size: 18),
      items: [
        const ExpressiveMenuItem(onPressed: null, child: Text('Locked')),
        ExpressiveMenuItem(
          leadingIcon: const FaIcon(FontAwesomeIcons.trashCan),
          trailingIcon: trailing,
          destructive: true,
          onPressed: onDelete,
          child: const Text('Delete'),
        ),
      ],
    );

Future<void> _pump(
  WidgetTester tester,
  List<Widget> actions, {
  Widget? leading,
}) => pumpGlassIsland(
  tester,
  Scaffold(
    appBar: AppTopBar(leading: leading, actions: actions),
  ),
);

void main() {
  late GlassIslandHarness harness;
  setUp(() => harness = GlassIslandHarness()..install());
  tearDown(IosLiquidGlassPlatform.debugReset);

  for (final direction in TextDirection.values) {
    testWidgets('402pt 模板顶栏两端各留 16pt，主题与显式尾距只补差（$direction）', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(402, 800);
      addTearDown(tester.view.reset);
      final rtl = direction == TextDirection.rtl;
      Future<void> check({
        EdgeInsetsGeometry? padding,
        double? gap,
        double expectedEnd = 16,
      }) async {
        await pumpGlassIsland(
          tester,
          Directionality(
            textDirection: direction,
            child: AppBarTheme(
              data: AppBarThemeData(actionsPadding: padding),
              child: Scaffold(
                appBar: AppTopBar(
                  contentMaxWidth: FormWidth.maxWidth,
                  leading: IconButton(
                    tooltip: 'Back',
                    icon: const FaIcon(FontAwesomeIcons.angleLeft, size: 18),
                    onPressed: () {},
                  ),
                  title: const Text('Templates'),
                  actions: [
                    for (final glyph in [
                      FontAwesomeIcons.paste,
                      FontAwesomeIcons.plus,
                    ])
                      IconButton(
                        tooltip: 'Action',
                        icon: FaIcon(glyph, size: 16),
                        onPressed: () {},
                      ),
                    if (gap != null) SizedBox(width: gap),
                  ],
                ),
              ),
            ),
          ),
        );
        final views = find.byType(UiKitView);
        expect(views, findsNWidgets(2));
        expect(
          tester.widget<AppBar>(find.byType(AppBar)).clipBehavior,
          Clip.none,
        );
        final back = topBarGlassRect(tester, topBarGlassGroup(leading: true));
        final group = topBarGlassRect(tester, topBarGlassGroup(leading: false));
        final title = tester.getRect(find.text('Templates'));
        expect(back.size, const Size.square(48));
        expect(group.size, const Size(96, 48));
        expect(rtl ? 402 - back.right : back.left, 16);
        expect(rtl ? group.left : 402 - group.right, expectedEnd);
        expect(
          title.left,
          greaterThanOrEqualTo(rtl ? group.right : back.right),
        );
        expect(title.right, lessThanOrEqualTo(rtl ? back.left : group.left));
      }

      await check();
      await check(gap: 8);
      await check(gap: 16);
      await check(gap: 20, expectedEnd: 20);
      await check(padding: const EdgeInsetsDirectional.only(end: 6), gap: 4);
      await check(
        padding: const EdgeInsetsDirectional.only(end: 12),
        gap: 8,
        expectedEnd: 20,
      );
      await check(
        padding: const EdgeInsets.only(left: 22, right: 2),
        expectedEnd: rtl ? 22 : 16,
      );
      expect(harness.buttons, hasLength(2));
    }, variant: _ios);
  }

  testWidgets('窄屏长标题不挤压取消键和单按钮，两端从安全区内缘留距', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    addTearDown(tester.view.reset);
    const safe = EdgeInsets.only(left: 24, right: 12);
    final text = 'Long title ' * 10;
    await pumpGlassIsland(
      tester,
      MediaQuery(
        data: const MediaQueryData(padding: safe, viewPadding: safe),
        child: Scaffold(
          appBar: AppTopBar(
            leading: IconButton(
              tooltip: 'Cancel',
              icon: const FaIcon(FontAwesomeIcons.xmark, size: 18),
              onPressed: () {},
            ),
            title: Text(text),
            actions: [_edit(() {})],
          ),
        ),
      ),
    );
    final views = find.byType(UiKitView);
    expect(views, findsNWidgets(2));
    final cancel = topBarGlassRect(tester, topBarGlassGroup(leading: true));
    final edit = topBarGlassRect(tester, topBarGlassGroup(leading: false));
    final title = tester.getRect(find.text(text));
    expect(cancel.size, const Size.square(48));
    expect(edit.size, const Size.square(48));
    expect(cancel.left - safe.left, greaterThanOrEqualTo(16));
    expect(320 - safe.right - edit.right, greaterThanOrEqualTo(16));
    expect(title.width, greaterThan(0));
    expect(title.left, greaterThanOrEqualTo(cancel.right));
    expect(title.right, lessThanOrEqualTo(edit.left));
  }, variant: _ios);

  testWidgets('单按钮增为多按钮仍用同一视图，保留顺序、色值和禁用态，移除后旧 ID 失效', (tester) async {
    final log = <String>[];
    const color = Color(0xffb13256);
    final add = IconButton(
      tooltip: 'Add',
      onPressed: () => log.add('add'),
      color: color,
      iconSize: 19,
      icon: const FaIcon(FontAwesomeIcons.plus),
    );
    await _pump(tester, [add]);
    final view = harness.buttons.single;
    final item = view.items.single;
    expect(item['codePoint'], FontAwesomeIcons.plus.codePoint);
    expect(item['color'], color.toARGB32());
    expect(item['size'], 19);
    expect(
      topBarGlassRect(tester, find.byType(UiKitView)).size,
      const Size.square(48),
    );
    await _pump(tester, [_edit(null), add]);
    expect(harness.buttons.single, same(view));
    expect(view.items.map((row) => row['label']), ['Edit', 'Add']);
    expect(view.items.first['enabled'], isFalse);
    await view.send('onAction', view.items.first['id']);
    await view.send('onAction', item['id']);
    await _pump(tester, [_edit(() => log.add('edit'))]);
    await view.send('onAction', item['id']);
    await view.send('onAction', view.items.single['id']);
    expect(log, ['add', 'edit']);
  }, variant: _ios);

  testWidgets('更多复用 UIKit 菜单，停用、换版和混用通道时不执行旧操作', (tester) async {
    final log = <String>[];
    Future<void> pump(String entry, {bool enabled = true}) => _pump(tester, [
      _edit(() => log.add('edit')),
      _more(() => log.add(entry), enabled: enabled),
      const SizedBox(width: 4),
    ]);
    await pump('A');
    final view = harness.buttons.single;
    expect(find.byType(ExpressiveMenuButton), findsNothing);
    expect(find.byType(IconButton), findsNothing);
    expect(view.items.map((item) => item['label']), ['Edit', 'More']);
    final more = view.items.last;
    expect(more['codePoint'], FontAwesomeIcons.ellipsisVertical.codePoint);
    final rows = (more['menu'] as List).cast<Map>();
    final deleteId = rows.last['id'];
    expect(rows.first['enabled'], isFalse);
    expect(rows.last['destructive'], isTrue);
    await view.send('onAction', more['id']);
    await view.send('onAction', deleteId);
    await view.send('onMenuAction', rows.first['id']);
    await view.send('onMenuAction', deleteId);
    expect(log, ['A']);
    await pump('B', enabled: false);
    expect(view.items.last['enabled'], isFalse);
    await view.send('onMenuAction', deleteId);
    await pump('C');
    await view.send('onMenuAction', deleteId);
    final current = (view.items.last['menu'] as List).last as Map;
    await view.send('onMenuAction', current['id']);
    expect(log, ['A', 'C']);
  }, variant: _ios);

  testWidgets('自定义菜单整组回退，保留原按钮、尾部控件与独立的原生返回', (tester) async {
    final log = <String>[];
    await _pump(
      tester,
      [
        _edit(() => log.add('edit')),
        _more(() => log.add('delete'), trailing: const Text('Del')),
      ],
      leading: IconButton(
        tooltip: 'Back',
        icon: const FaIcon(FontAwesomeIcons.angleLeft, size: 18),
        onPressed: () => log.add('back'),
      ),
    );
    expect(harness.buttons.single.state['back'], isTrue);
    expect(harness.backgrounds, isEmpty);
    // 菜单编码失败发生在 IosGlassButtons 内，不能把原生补距留给 Flutter。
    expect(
      tester.getRect(find.byType(ExpressiveMenuButton)).right,
      tester.getRect(find.byType(AppBar)).right,
    );
    await tester.tap(find.byTooltip('Edit'));
    await tester.tap(find.byType(ExpressiveMenuButton));
    await tester.pumpAndSettle();
    expect(find.text('Del'), findsOneWidget);
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(log, ['edit', 'delete']);
  }, variant: _ios);

  testWidgets('重复图标、长按、选择态和文字按钮均保留 Flutter 原控件', (tester) async {
    final log = <String>[];
    final edit = _edit(() => log.add('first'));
    await _pump(tester, [edit, _edit(() => log.add('second'))]);
    await tester.tap(find.byTooltip('Edit').last);
    await _pump(tester, [
      edit,
      TextButton(onPressed: () => log.add('save'), child: const Text('Save')),
    ]);
    await tester.tap(find.text('Save'));
    await _pump(
      tester,
      [
        IconButton(
          tooltip: 'Pin',
          isSelected: true,
          icon: const FaIcon(FontAwesomeIcons.thumbtack),
          onPressed: () => log.add('pin'),
        ),
      ],
      leading: IconButton(
        tooltip: 'Back',
        icon: const FaIcon(FontAwesomeIcons.angleLeft, size: 18),
        onPressed: () => log.add('back'),
        onLongPress: () => log.add('long'),
      ),
    );
    await tester.tap(find.byTooltip('Pin'));
    await tester.longPress(find.byTooltip('Back'));
    expect(harness.buttons, isEmpty);
    expect(tester.widget<AppBar>(find.byType(AppBar)).clipBehavior, isNull);
    expect(log, ['second', 'save', 'pin', 'long']);
  }, variant: _ios);
}
