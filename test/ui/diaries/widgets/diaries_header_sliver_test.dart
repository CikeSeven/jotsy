import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/ui/diaries/widgets/diaries_header_sliver.dart';
import 'package:node_diary/ui/home/models/home_bar_style/home_bar_presets.dart';
import 'package:node_diary/ui/home/models/home_bar_style/home_bar_resolved_style.dart';
import 'package:node_diary/ui/home/models/home_bar_style/home_bar_style.dart';
import 'package:node_diary/ui/home/widgets/home_bar/home_chrome_scope.dart';
import 'package:node_diary/ui/home/widgets/home_bar/home_top_bar_surface.dart';
import 'package:node_diary/ui/settings/providers/ios_liquid_glass_provider.dart';
import 'package:node_diary/ui/widgets/glass/glass_surface.dart';
import 'package:node_diary/ui/widgets/glass/ios_liquid_glass_surface.dart';

class _Probe extends StatefulWidget {
  const _Probe({required this.label});

  final String label;

  static int created = 0;

  @override
  State<_Probe> createState() => _ProbeState();
}

class _ProbeState extends State<_Probe> {
  @override
  void initState() {
    super.initState();
    _Probe.created++;
  }

  @override
  Widget build(BuildContext context) => Text(widget.label);
}

Widget _host(ScrollController controller, {required bool pinned}) {
  return MaterialApp(
    home: Scaffold(
      body: CustomScrollView(
        controller: controller,
        slivers: <Widget>[
          DiariesHeaderSliver(
            pinned: pinned,
            height: 68,
            backgroundColor: const Color(0xFFEEEEEE),
            child: SizedBox(
              height: 68,
              child: _Probe(label: pinned ? 'selecting' : 'normal'),
            ),
          ),
          const PinnedHeaderSliver(
            child: SizedBox(height: 40, child: Text('tags')),
          ),
          SliverList.builder(
            itemCount: 100,
            itemBuilder: (context, index) =>
                SizedBox(height: 60, child: Text('item $index')),
          ),
        ],
      ),
    ),
  );
}

double _tagsTop(WidgetTester tester) => tester.getTopLeft(find.text('tags')).dy;

const double _statusBar = 24;
const double _glassHeight = 68;

/// 与日记页玻璃顶栏相同的组合：玻璃预设的 [HomeChromeScope]、页面不让出
/// 状态栏、刊头并进状态栏高度、只画内容，整条顶栏的玻璃由最下面的标签栏
/// 画、往上铺到刊头之后。
Widget _glassHost(
  ScrollController controller, {
  required bool pinned,
  HomeBarStyle? style,
  HomeTopBarStackLink? link,
}) {
  final stackLink = link ?? HomeTopBarStackLink();
  return MaterialApp(
    home: Builder(
      builder: (context) => HomeChromeScope(
        style: HomeBarResolvedStyle.resolve(
          style ?? HomeBarPreset.glass.style,
          Theme.of(context).colorScheme,
        ),
        child: Scaffold(
          body: CustomScrollView(
            controller: controller,
            slivers: <Widget>[
              DiariesHeaderSliver(
                pinned: pinned,
                height: _glassHeight,
                glass: true,
                topInset: _statusBar,
                link: stackLink,
                backgroundColor: const Color(0xFFEEEEEE),
                child: const SizedBox(
                  height: _glassHeight,
                  child: Align(
                    alignment: Alignment.topLeft,
                    child: Text('masthead'),
                  ),
                ),
              ),
              PinnedHeaderSliver(
                child: HomeTopBarSurface(
                  solidColor: const Color(0xFFEEEEEE),
                  glassAbove: _statusBar + _glassHeight,
                  link: stackLink,
                  child: const SizedBox(height: 40, child: Text('tags')),
                ),
              ),
              SliverList.builder(
                itemCount: 100,
                itemBuilder: (context, index) =>
                    SizedBox(height: 60, child: Text('item $index')),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// 刊头这一片（只画内容）：它的范围就是刊头当时露出的范围。
Finder get _masthead => find
    .descendant(
      of: find.byType(DiariesHeaderSliver),
      matching: find.byType(HomeTopBarSurface),
    )
    .first;

Finder get _tagsGlass => find
    .ancestor(of: find.text('tags'), matching: find.byType(GlassSurface))
    .first;

Future<void> _dragBackWithFrames(WidgetTester tester) async {
  final gesture = await tester.startGesture(
    tester.getCenter(find.byType(CustomScrollView)),
  );
  for (var step = 0; step < 4; step++) {
    await gesture.moveBy(const Offset(0, 40));
    await tester.pump();
  }
  await gesture.up();
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => _Probe.created = 0);

  testWidgets('selection header slides in and out together with the tag bar', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(_host(controller, pinned: false));
    controller.jumpTo(600);
    await tester.pump();
    // 浮动顶栏已滚出，标签栏固定在最顶部。
    expect(_tagsTop(tester), 0);
    final itemTop = tester.getTopLeft(find.text('item 12')).dy;

    await tester.pumpWidget(_host(controller, pinned: true));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    // 顶栏从顶部滑下，标签栏随之同步下移，而不是瞬移一整个顶栏高度。
    expect(_tagsTop(tester), inExclusiveRange(0, 68));
    // 列表本身不随过渡移动。
    expect(tester.getTopLeft(find.text('item 12')).dy, itemTop);
    await tester.pumpAndSettle();
    expect(_tagsTop(tester), 68);

    await tester.pumpWidget(_host(controller, pinned: false));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    expect(_tagsTop(tester), inExclusiveRange(0, 68));
    await tester.pumpAndSettle();
    expect(_tagsTop(tester), 0);
    expect(tester.getTopLeft(find.text('item 12')).dy, itemTop);

    // 切换形态时顶栏内容整体迁移，内部状态（如交叉淡入）不重建。
    expect(_Probe.created, 1);
  });

  testWidgets('header already visible at the top switches without motion', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(_host(controller, pinned: false));
    expect(_tagsTop(tester), 68);

    await tester.pumpWidget(_host(controller, pinned: true));
    expect(_tagsTop(tester), 68);
    await tester.pumpWidget(_host(controller, pinned: false));
    expect(_tagsTop(tester), 68);
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('selection header appears at once under reduce motion', (
    tester,
  ) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(_host(controller, pinned: false));
    controller.jumpTo(600);
    await tester.pump();

    await tester.pumpWidget(_host(controller, pinned: true));
    expect(_tagsTop(tester), 68);
    await tester.pumpWidget(_host(controller, pinned: false));
    expect(_tagsTop(tester), 0);
  });

  group('glass top bars', () {
    testWidgets('iOS 刊头让出原生投影，收起时保护状态栏且不残留阴影', (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [iosLiquidGlassEnabledProvider.overrideWithValue(true)],
          child: _glassHost(controller, pinned: false),
        ),
      );

      Rect clipBounds() {
        final clip = tester.renderObject<RenderClipRect>(
          find
              .ancestor(
                of: find.text('masthead'),
                matching: find.byType(ClipRect),
              )
              .first,
        );
        return clip.clipper?.getClip(clip.size) ?? Offset.zero & clip.size;
      }

      const outset = IosTopBarGlassFrame.outset;
      expect(clipBounds().top, -outset);
      expect(clipBounds().bottom, _glassHeight + outset);
      expect(_tagsTop(tester), _statusBar + _glassHeight);

      controller.jumpTo(_glassHeight / 2);
      await tester.pump();
      expect(clipBounds().top, 0);
      expect(
        clipBounds().bottom,
        inExclusiveRange(_glassHeight / 2, _glassHeight / 2 + outset),
      );
      expect(_tagsTop(tester), _statusBar + _glassHeight / 2);

      controller.jumpTo(400);
      await tester.pump();
      expect(clipBounds().isEmpty, isTrue);
      expect(_tagsTop(tester), _statusBar);
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    testWidgets('the masthead covers the status bar and the tag bar follows', (
      tester,
    ) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(_glassHost(controller, pinned: false));
      final masthead = tester.getRect(_masthead);
      expect(masthead.top, 0);
      expect(masthead.height, _statusBar + _glassHeight);
      // 内容从状态栏线以下开始。
      expect(tester.getTopLeft(find.text('masthead')).dy, _statusBar);
      expect(_tagsTop(tester), _statusBar + _glassHeight);
    });

    testWidgets('scrolling down leaves the status strip and pins the tags', (
      tester,
    ) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(_glassHost(controller, pinned: false));
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -600));
      await tester.pumpAndSettle();
      // 刊头收起到只剩状态栏那一条，标签栏紧贴在它下面。
      expect(tester.getRect(_masthead).height, _statusBar);
      expect(tester.getRect(_masthead).top, 0);
      expect(_tagsTop(tester), _statusBar);
      // 收起的内容在状态栏线处被裁掉，不会清晰地压在状态栏上。
      final clip = tester.renderObject<RenderClipRect>(
        find
            .descendant(
              of: find.byType(DiariesHeaderSliver),
              matching: find.byType(ClipRect),
            )
            .first,
      );
      expect(clip.size.height, 0);

      // 上滑即现，与实色时的浮动顶栏一致。
      await _dragBackWithFrames(tester);
      expect(controller.offset, greaterThan(300));
      expect(tester.getRect(_masthead).height, _statusBar + _glassHeight);
      expect(_tagsTop(tester), _statusBar + _glassHeight);
    });

    testWidgets('selection mode keeps the whole masthead visible', (
      tester,
    ) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(_glassHost(controller, pinned: false));
      controller.jumpTo(600);
      await tester.pump();
      expect(_tagsTop(tester), _statusBar);

      await tester.pumpWidget(_glassHost(controller, pinned: true));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      // 露出过渡只作用于可收起的部分，状态栏那一条始终在。
      expect(
        _tagsTop(tester),
        inExclusiveRange(_statusBar, _statusBar + _glassHeight),
      );
      await tester.pumpAndSettle();
      expect(_tagsTop(tester), _statusBar + _glassHeight);
      controller.jumpTo(1200);
      await tester.pump();
      expect(_tagsTop(tester), _statusBar + _glassHeight);

      await tester.pumpWidget(_glassHost(controller, pinned: false));
      await tester.pumpAndSettle();
      expect(_tagsTop(tester), _statusBar);
    });

    testWidgets('the tags draw one sheet of glass for the whole bar', (
      tester,
    ) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(_glassHost(controller, pinned: false));
      // 刊头不画玻璃：两片各读一次背景时，后画的刊头会把标签糊进自己的
      // 下缘，接缝处看得出一道线。
      expect(
        find.descendant(
          of: find.byType(DiariesHeaderSliver),
          matching: find.byType(GlassSurface),
        ),
        findsNothing,
      );
      final filters = tester
          .renderObjectList<RenderBackdropFilter>(find.byType(BackdropFilter))
          .toList();
      expect(filters, hasLength(1));
      expect(filters.single.enabled, isTrue);
      // 渐变要在自己的图层里擦除：不共用背景读取。
      expect(filters.single.backdropKey, isNull);
      // 玻璃从屏幕顶端（状态栏那一条）一直铺到标签栏下缘之外。
      final glass = tester.getRect(find.byType(BackdropFilter));
      final tags = tester.getRect(_tagsGlass);
      expect(glass.top, lessThanOrEqualTo(0));
      expect(glass.bottom, tags.bottom);
      expect(tester.widget<GlassSurface>(_tagsGlass).bottomHairline, isNull);

      // 刊头收起到只剩状态栏那一条：玻璃仍铺到屏幕顶端。
      controller.jumpTo(400);
      await tester.pumpAndSettle();
      expect(tester.getRect(_masthead).height, _statusBar);
      expect(
        tester.getRect(find.byType(BackdropFilter)).top,
        lessThanOrEqualTo(0),
      );
    });

    testWidgets('with the hairline on, only the tags get a line', (
      tester,
    ) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _glassHost(
          controller,
          pinned: false,
          style: HomeBarPreset.glass.style.copyWith(topBarHairline: true),
        ),
      );
      expect(
        find.descendant(
          of: find.byType(DiariesHeaderSliver),
          matching: find.byType(GlassSurface),
        ),
        findsNothing,
      );
      expect(tester.widget<GlassSurface>(_tagsGlass).bottomHairline, isNotNull);
    });
  });
}
