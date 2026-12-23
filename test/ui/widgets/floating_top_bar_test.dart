import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/app_surface/models/app_glass_style.dart';
import 'package:node_diary/ui/app_surface/models/app_surface_enums.dart';
import 'package:node_diary/ui/app_surface/widgets/app_glass_scope.dart';
import 'package:node_diary/ui/widgets/floating_top_bar/floating_action_island.dart';
import 'package:node_diary/ui/widgets/floating_top_bar/floating_island.dart';
import 'package:node_diary/ui/widgets/floating_top_bar/floating_top_bar.dart';
import 'package:node_diary/ui/widgets/floating_top_bar/floating_top_bar_host.dart';
import 'package:node_diary/ui/widgets/glass/glass_surface.dart';

import '../../support/expressive_test_theme.dart';

const double _statusBar = 24;
const Color _paper = Color(0xFFFFF8E1);
final GlobalKey _anchor = GlobalKey();

/// 一页长内容：顶端留出状态栏、页头 300 高（锚点在页头末尾），下面是长正文。
Widget _page({
  Brightness brightness = Brightness.light,
  AppGlassStyle style = const AppGlassStyle(),
  bool hideOnScroll = true,
  String? title = '雨后的小巷',
  GlobalKey? anchor,
  double? contentMaxWidth,
  Size size = const Size(400, 800),
  VoidCallback? onTitleTap,
  Widget? trailing,
  bool reduceMotion = false,
  bool highContrast = false,
}) {
  return MaterialApp(
    theme: expressiveTestTheme(brightness),
    locale: const Locale('zh'),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: MediaQuery(
      data: MediaQueryData(
        size: size,
        padding: const EdgeInsets.only(top: _statusBar),
        viewPadding: const EdgeInsets.only(top: _statusBar),
        disableAnimations: reduceMotion,
        highContrast: highContrast,
      ),
      child: AppGlassScope(
        style: style,
        child: Scaffold(
          backgroundColor: _paper,
          body: FloatingTopBarHost(
            hideOnScroll: hideOnScroll,
            statusBarColor: _paper,
            title: title,
            titleAnchor: anchor,
            onTitleTap: onTitleTap,
            contentMaxWidth: contentMaxWidth,
            leading: const FloatingBackIsland(),
            trailing:
                trailing ??
                FloatingActionIsland(
                  children: <Widget>[
                    IconButton(onPressed: () {}, icon: const Icon(Icons.share)),
                  ],
                ),
            child: ListView(
              padding: const EdgeInsets.only(top: _statusBar),
              children: <Widget>[
                SizedBox(height: 300, child: SizedBox(key: anchor)),
                const SizedBox(height: 3000),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

Finder get _back => find.byType(FloatingBackIsland);

Finder get _stripGlass => find.descendant(
  of: find.byType(FloatingTopBarStatusStrip),
  matching: find.byType(GlassSurface),
);

/// 岛里的玻璃（不含状态栏底条）。
Finder get _islandGlass => find.descendant(
  of: find.byType(FloatingTopBar),
  matching: find.byType(GlassSurface),
);

void main() {
  testWidgets('岛在状态栏下方 4，高 48，状态栏下方一共占 56', (WidgetTester tester) async {
    await tester.pumpWidget(_page());
    final rect = tester.getRect(_back);
    expect(rect.top, _statusBar + FloatingTopBar.islandGap);
    expect(rect.height, FloatingIsland.height);
    expect(rect.left, 12);
    expect(FloatingTopBar.extent, 56);
  });

  testWidgets('经典材质的岛是实色胶囊，没有玻璃', (WidgetTester tester) async {
    await tester.pumpWidget(_page());
    expect(_islandGlass, findsNothing);
    final material = tester.widget<Material>(
      find.descendant(of: _back, matching: find.byType(Material)).first,
    );
    expect(material.shape, isA<StadiumBorder>());
  });

  testWidgets('状态栏底条全段半透明渐隐并收在浮岛中下部，浮岛画在它之上', (WidgetTester tester) async {
    await tester.pumpWidget(_page());
    final strip = tester.widget<GlassSurface>(_stripGlass);
    // 经典：纸色 75% 起自最顶端平滑渐隐、不模糊，无上半截不透明实体。
    expect(
      strip.fill,
      _paper.withValues(alpha: FloatingTopBarStatusStrip.classicOpacity),
    );
    expect(strip.blur, isFalse);
    expect(strip.fadeToBottom, isTrue);
    expect(strip.fadeFraction, 1);
    final band = tester.getRect(_stripGlass);
    expect(band.top, 0);
    expect(band.height, _statusBar + FloatingTopBarStatusStrip.fadeExtent);
    // 底边上移至浮岛中下部（位于岛顶与岛底之间）。
    final backRect = tester.getRect(_back);
    expect(band.bottom, greaterThan(backRect.top));
    expect(band.bottom, lessThan(backRect.bottom));
    // 叠放次序：内容 → 渐隐带 → 浮岛。
    final stack = tester.widget<Stack>(
      find
          .descendant(
            of: find.byType(FloatingTopBarHost),
            matching: find.byType(Stack),
          )
          .first,
    );
    final layers = stack.children
        .whereType<Positioned>()
        .map((Positioned layer) => layer.child.runtimeType)
        .toList();
    expect(layers, <Type>[FloatingTopBarStatusStrip, FloatingTopBar]);
  });

  testWidgets('高对比度时经典与玻璃底条都只垫状态栏、不渐隐且保持不透明', (WidgetTester tester) async {
    await tester.pumpWidget(_page(highContrast: true));
    final classicStrip = tester.widget<GlassSurface>(_stripGlass);
    expect(tester.getRect(_stripGlass).height, _statusBar);
    expect(classicStrip.fadeToBottom, isFalse);
    expect(classicStrip.fill, _paper);

    await tester.pumpWidget(
      _page(
        style: const AppGlassStyle(mode: AppGlassMode.glass),
        highContrast: true,
      ),
    );
    await tester.pumpAndSettle();
    final glassStrip = tester.widget<GlassSurface>(_stripGlass);
    expect(tester.getRect(_stripGlass).height, _statusBar);
    expect(glassStrip.fadeToBottom, isFalse);
    expect(glassStrip.fill, isNot(_paper));
    expect(glassStrip.fill.a, 1);
  });

  testWidgets('顶栏为玻璃时渐隐带跟随玻璃不透明度全段渐隐且不模糊，岛是模糊的玻璃', (WidgetTester tester) async {
    await tester.pumpWidget(
      _page(
        style: const AppGlassStyle(mode: AppGlassMode.glass, tintOpacity: 0.6),
      ),
    );
    // 返回岛、动作岛、标题胶囊、状态栏底条。
    expect(find.byType(GlassSurface), findsNWidgets(4));
    final strip = tester.widget<GlassSurface>(_stripGlass);
    // 全段保持透明（含状态栏），跟随玻璃不透明度设置，不模糊。
    expect(strip.blur, isFalse);
    expect(strip.fill.a, closeTo(0.6, 1e-6));
    expect(strip.fadeToBottom, isTrue);
    expect(strip.fadeFraction, 1);
    expect(
      tester.getRect(_stripGlass).height,
      _statusBar + FloatingTopBarStatusStrip.fadeExtent,
    );
    // 渐隐带不模糊，岛照常是半透明、模糊的玻璃（同一区域只有这一层）。
    for (final island in tester.widgetList<GlassSurface>(_islandGlass)) {
      expect(island.blur, isTrue);
      expect(island.fill.a, lessThan(1));
      expect(island.shadowColor, isNotNull);
    }
  });

  testWidgets('状态栏样式按页面主题给出', (WidgetTester tester) async {
    await tester.pumpWidget(_page());
    final region = tester.widget<AnnotatedRegion<SystemUiOverlayStyle>>(
      find.descendant(
        of: find.byType(FloatingTopBarStatusStrip),
        matching: find.byType(AnnotatedRegion<SystemUiOverlayStyle>),
      ),
    );
    expect(region.value.statusBarIconBrightness, Brightness.dark);
  });

  testWidgets('暗色主题下状态栏图标为浅色且经典与玻璃渐隐带保持半透明全段渐隐', (WidgetTester tester) async {
    await tester.pumpWidget(_page(brightness: Brightness.dark));
    final region = tester.widget<AnnotatedRegion<SystemUiOverlayStyle>>(
      find.descendant(
        of: find.byType(FloatingTopBarStatusStrip),
        matching: find.byType(AnnotatedRegion<SystemUiOverlayStyle>),
      ),
    );
    expect(region.value.statusBarIconBrightness, Brightness.light);
    final classicStrip = tester.widget<GlassSurface>(_stripGlass);
    expect(
      classicStrip.fill.a,
      closeTo(FloatingTopBarStatusStrip.classicOpacity, 1e-6),
    );
    expect(classicStrip.fadeFraction, 1);

    await tester.pumpWidget(
      _page(
        brightness: Brightness.dark,
        style: const AppGlassStyle(mode: AppGlassMode.glass),
      ),
    );
    await tester.pumpAndSettle();
    final glassStrip = tester.widget<GlassSurface>(_stripGlass);
    expect(glassStrip.blur, isFalse);
    expect(
      glassStrip.fill.a,
      closeTo(AppGlassStyle.defaults.tintOpacity, 1e-6),
    );
    expect(glassStrip.fadeFraction, 1);
    expect(
      tester.getRect(_stripGlass).height,
      _statusBar + FloatingTopBarStatusStrip.fadeExtent,
    );
  });

  testWidgets('轻微下滑不收起浮岛，滑过隐藏阈值才收起，往回轻滚超过浮出阈值即浮出', (WidgetTester tester) async {
    await tester.pumpWidget(_page());
    final restTop = tester.getRect(_back).top;
    double scrollPixels() =>
        tester.state<ScrollableState>(find.byType(Scrollable)).position.pixels;

    // 往下滚 50（< 72）：确实滚动了但未过阈值，顶栏保持显示。
    await tester.drag(find.byType(ListView), const Offset(0, -50));
    await tester.pumpAndSettle();
    expect(scrollPixels(), greaterThan(0));
    expect(scrollPixels(), lessThan(FloatingTopBarHost.hideScrollThreshold));
    expect(tester.getRect(_back).top, restTop);

    // 再继续往下滚 80，累计超过 72：顶栏收起。
    await tester.drag(find.byType(ListView), const Offset(0, -80));
    await tester.pumpAndSettle();
    expect(scrollPixels(), greaterThan(FloatingTopBarHost.hideScrollThreshold));
    expect(tester.getRect(_back).bottom, lessThanOrEqualTo(0));

    // 往回轻滚 16（< 24）：确实往回滚了但未过浮出阈值，顶栏保持收起。
    final hiddenPixels = scrollPixels();
    await tester.drag(find.byType(ListView), const Offset(0, 16));
    await tester.pumpAndSettle();
    expect(scrollPixels(), lessThan(hiddenPixels));
    expect(
      hiddenPixels - scrollPixels(),
      lessThan(FloatingTopBarHost.revealScrollThreshold),
    );
    expect(tester.getRect(_back).bottom, lessThanOrEqualTo(0));

    // 再往回滚 16，累计 32 > 24：顶栏浮出。
    await tester.drag(find.byType(ListView), const Offset(0, 16));
    await tester.pumpAndSettle();
    expect(
      hiddenPixels - scrollPixels(),
      greaterThan(FloatingTopBarHost.revealScrollThreshold),
    );
    expect(tester.getRect(_back).top, restTop);
  });

  testWidgets('往下滚收起浮岛，往回滚浮出', (WidgetTester tester) async {
    await tester.pumpWidget(_page());
    final restTop = tester.getRect(_back).top;

    // 岛显示时遮挡到岛那一行下缘。
    expect(
      FloatingTopBarCover.coveredBottomOf(
        tester.element(find.byType(ListView)),
      ),
      _statusBar + FloatingTopBar.extent,
    );

    await tester.drag(find.byType(ListView), const Offset(0, -400));
    await tester.pumpAndSettle();
    expect(tester.getRect(_back).bottom, lessThanOrEqualTo(0));
    expect(
      tester.hitTestOnBinding(tester.getCenter(find.byType(ListView))),
      isNotNull,
    );
    // 岛收起后遮挡保留到渐隐带下缘，光标避让与查找跳转照样让开它。
    expect(
      FloatingTopBarCover.coveredBottomOf(
        tester.element(find.byType(ListView)),
      ),
      _statusBar + FloatingTopBarStatusStrip.fadeExtent,
    );

    await tester.drag(find.byType(ListView), const Offset(0, 100));
    await tester.pumpAndSettle();
    expect(tester.getRect(_back).top, restTop);
  });

  testWidgets('关掉随滚动隐藏时浮岛一直在', (WidgetTester tester) async {
    await tester.pumpWidget(_page(hideOnScroll: false));
    final restTop = tester.getRect(_back).top;
    await tester.drag(find.byType(ListView), const Offset(0, -400));
    await tester.pumpAndSettle();
    expect(tester.getRect(_back).top, restTop);
  });

  testWidgets('标题胶囊在页头滚进浮岛那一行后才浮出，点按回调', (WidgetTester tester) async {
    var tapped = 0;
    await tester.pumpWidget(
      _page(hideOnScroll: false, anchor: _anchor, onTitleTap: () => tapped++),
    );
    FloatingTitleChip chip() =>
        tester.widget<FloatingTitleChip>(find.byType(FloatingTitleChip));
    expect(chip().visible, isFalse);

    // 页头末尾在 24 + 300 处，滚 200 后仍在浮岛下方。
    await tester.drag(find.byType(ListView), const Offset(0, -200));
    await tester.pumpAndSettle();
    expect(chip().visible, isFalse);

    await tester.drag(find.byType(ListView), const Offset(0, -100));
    await tester.pumpAndSettle();
    expect(chip().visible, isTrue);
    await tester.tap(find.text('雨后的小巷'));
    expect(tapped, 1);
  });

  testWidgets('锚点在临界线附近小幅回摆时标题不反复拆装，滚回页头正常隐藏', (tester) async {
    await tester.pumpWidget(_page(hideOnScroll: false, anchor: _anchor));
    final scroll = tester.state<ScrollableState>(find.byType(Scrollable));
    final threshold = 300 - FloatingTopBar.extent;
    Future<void> moveTo(double offset) async {
      scroll.position.jumpTo(threshold + offset);
      await tester.pumpAndSettle();
    }

    await moveTo(1);
    final title = find.text('雨后的小巷');
    final element = tester.element(title);
    for (final offset in [-0.5, 0.5, -1.5]) {
      await moveTo(offset);
      expect(tester.element(title), same(element));
    }
    await moveTo(-10);
    expect(title, findsNothing);
  });

  testWidgets('没有锚点时标题胶囊一直显示', (WidgetTester tester) async {
    await tester.pumpWidget(_page(title: '3 / 20'));
    expect(
      tester.widget<FloatingTitleChip>(find.byType(FloatingTitleChip)).visible,
      isTrue,
    );
  });

  testWidgets('宽窗口时岛与居中的正文列对齐', (WidgetTester tester) async {
    tester.view
      ..physicalSize = const Size(1200, 800)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _page(size: const Size(1200, 800), contentMaxWidth: 720),
    );
    // 正文列从 (1200 − 720) / 2 = 240 开始，岛比它再往外 4。
    expect(tester.getRect(_back).left, 236);
  });

  testWidgets('动作胶囊里的一格出现时横向展开，收起后不挂载', (WidgetTester tester) async {
    Widget island({required bool editing}) => FloatingActionIsland(
      children: <Widget>[
        FloatingIslandSlot(
          visible: !editing,
          child: IconButton(
            tooltip: 'share',
            onPressed: () {},
            icon: const Icon(Icons.share),
          ),
        ),
        FloatingIslandSlot(
          visible: editing,
          child: IconButton(
            tooltip: '完成',
            onPressed: () {},
            icon: const Icon(Icons.check),
          ),
        ),
        IconButton(
          tooltip: 'more',
          onPressed: () {},
          icon: const Icon(Icons.more_vert),
        ),
      ],
    );
    await tester.pumpWidget(_page(trailing: island(editing: false)));
    final finder = find.byType(FloatingActionIsland);
    expect(tester.getSize(finder).width, 96);
    expect(find.byTooltip('完成'), findsNothing);
    final moreRightBefore = tester.getRect(find.byTooltip('more')).right;

    await tester.pumpWidget(_page(trailing: island(editing: true)));
    await tester.pump(const Duration(milliseconds: 60));
    // 分享在收起、完成在展开：途中两格都在。
    expect(find.byTooltip('share'), findsOneWidget);
    expect(find.byTooltip('完成'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.byTooltip('share'), findsNothing);
    expect(find.byTooltip('完成'), findsOneWidget);
    expect(tester.getSize(finder).width, 96);
    // “更多”始终固定在最右侧，位置不变。
    expect(tester.getRect(find.byTooltip('more')).right, moreRightBefore);
    expect(
      tester.getRect(find.byTooltip('完成')).center.dx,
      lessThan(tester.getRect(find.byTooltip('more')).center.dx),
    );
  });

  testWidgets('减少动画时一格直接出现', (WidgetTester tester) async {
    Widget island({required bool visible}) => FloatingActionIsland(
      children: <Widget>[
        FloatingIslandSlot(
          visible: visible,
          child: IconButton(
            tooltip: '完成',
            onPressed: () {},
            icon: const Icon(Icons.check),
          ),
        ),
      ],
    );
    await tester.pumpWidget(
      _page(trailing: island(visible: false), reduceMotion: true),
    );
    await tester.pumpWidget(
      _page(trailing: island(visible: true), reduceMotion: true),
    );
    await tester.pump();
    expect(find.byTooltip('完成'), findsOneWidget);
    // 已停在完全展开：不再套淡入用的 Opacity。
    expect(
      find.ancestor(
        of: find.byTooltip('完成'),
        matching: find.descendant(
          of: find.byType(FloatingIslandSlot),
          matching: find.byType(Opacity),
        ),
      ),
      findsNothing,
    );
  });
}
