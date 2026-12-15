import 'dart:io';

import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/app/theme/expressive_motion.dart';
import 'package:node_diary/app/theme/theme.dart';
import 'package:node_diary/ui/app_surface/models/app_glass_style.dart';
import 'package:node_diary/ui/app_surface/models/app_surface_enums.dart';
import 'package:node_diary/ui/app_surface/widgets/app_glass_scope.dart';
import 'package:node_diary/ui/app_surface/widgets/app_page_backdrop.dart';
import 'package:node_diary/ui/widgets/app_top_bar.dart';
import 'package:node_diary/ui/widgets/glass/glass_surface.dart';

/// 侧滑返回不预览上一页：手势过程中当前页不缩小、上一页不露出，松手才返回。
///
/// 系统级预览由 AndroidManifest 关闭（源码检查），页面级预览由主题的 Android
/// 转场关闭（经 `flutter/backgesture` 通道模拟系统送来的侧滑进度验证）。
void main() {
  ThemeData appTheme() => MaterialTheme(
    Typography.material2021().black,
  ).theme(ColorScheme.fromSeed(seedColor: Colors.blue));

  test('Android activity opts out of predictive back callbacks', () {
    final manifest = File(
      'android/app/src/main/AndroidManifest.xml',
    ).readAsStringSync();

    expect(manifest, contains('android:enableOnBackInvokedCallback="false"'));
    expect(
      manifest,
      isNot(contains('android:enableOnBackInvokedCallback="true"')),
    );
  });

  test('MainActivity no longer forwards back gesture progress', () {
    final mainActivity = File(
      'android/app/src/main/kotlin/com/jotsy/diary/MainActivity.kt',
    ).readAsStringSync();

    expect(mainActivity, isNot(contains('OnBackAnimationCallback')));
    expect(mainActivity, isNot(contains('startBackGesture')));
    expect(mainActivity, isNot(contains('updateBackGestureProgress')));
    // 启动页品牌图形的入口参数仍要带给 Dart。
    expect(mainActivity, contains('override fun getDartEntrypointArgs()'));
    expect(mainActivity, contains('launchEntrypointArgs()'));
  });

  // #196：第一个路由上返回只退到桌面（与主屏键相同），不结束 Activity：
  // 引擎、Dart 状态与首页所在的日记本都留着。回调须在 super.onCreate 之前
  // 注册，排在 FlutterFragment 的回调之下，只接 SystemNavigator.pop 的转发。
  test('root back sends the task to the background instead of finishing', () {
    final mainActivity = File(
      'android/app/src/main/kotlin/com/jotsy/diary/MainActivity.kt',
    ).readAsStringSync();

    expect(mainActivity, contains('moveTaskToBack(true)'));
    expect(mainActivity, contains('isTaskRoot'));
    final register = mainActivity.indexOf(
      'onBackPressedDispatcher.addCallback(leaveToHomeScreen)',
    );
    final superOnCreate = mainActivity.indexOf(
      'super.onCreate(savedInstanceState)',
    );
    expect(register, greaterThan(0));
    expect(register, lessThan(superOnCreate));

    // Dart 不自己“退出应用”：根路由的返回一律交给上面的原生回调。
    for (final file in Directory('lib').listSync(recursive: true)) {
      if (file is! File || !file.path.endsWith('.dart')) continue;
      final source = file.readAsStringSync();
      expect(
        source.contains('SystemNavigator.pop'),
        isFalse,
        reason: '${file.path} calls SystemNavigator.pop',
      );
    }
  });

  test('Android and desktop page transitions use the non-flashing builder', () {
    final builders = appTheme().pageTransitionsTheme.builders;
    final androidBuilder = builders[TargetPlatform.android];

    expect(androidBuilder, isA<NoPredictiveBackPageTransitionsBuilder>());
    expect(androidBuilder, isNot(isA<PredictiveBackPageTransitionsBuilder>()));
    expect(androidBuilder, isNot(isA<FadeForwardsPageTransitionsBuilder>()));
    // 与框架默认转场一样没有委托转场，自定义路由上推入页面时下层不跟着动。
    expect(androidBuilder!.delegatedTransition, isNull);
    expect(androidBuilder.transitionDuration, ExpressiveMotion.standard);
    expect(androidBuilder.reverseTransitionDuration, ExpressiveMotion.medium);

    // 桌面端同样复用无黑闪转场，iOS / macOS 保留原生 Cupertino 转场。
    expect(
      builders[TargetPlatform.linux],
      isA<NoPredictiveBackPageTransitionsBuilder>(),
    );
    expect(
      builders[TargetPlatform.windows],
      isA<NoPredictiveBackPageTransitionsBuilder>(),
    );
    expect(
      builders[TargetPlatform.iOS],
      isA<CupertinoPageTransitionsBuilder>(),
    );
    expect(
      builders[TargetPlatform.macOS],
      isA<CupertinoPageTransitionsBuilder>(),
    );
  });

  testWidgets(
    'dark mode push and pop keep the underlying page opaque without black flash',
    (tester) async {
      final darkTheme = buildSeededAppTheme(Colors.blue, Brightness.dark);
      await _pumpNavigationPair(tester, darkTheme);

      await tester.tap(find.text('first'));
      await tester.pump();

      // 进场途中多个关键时间点：上下两页均不包透明度层，且彼此严密覆盖整屏，
      // 不会出现旧页先归零、新页未淡入而整屏闪黑的空档。
      for (final step in const <Duration>[
        Duration(milliseconds: 40),
        Duration(milliseconds: 80),
        Duration(milliseconds: 80),
      ]) {
        await tester.pump(step);
        expect(_hasOpacityAncestor(find.byKey(_firstPageKey)), isFalse);
        expect(_hasOpacityAncestor(find.byKey(_secondPageKey)), isFalse);
        expect(_effectiveOpacityOf(tester, find.byKey(_firstPageKey)), 1.0);
        expect(_effectiveOpacityOf(tester, find.byKey(_secondPageKey)), 1.0);
        expect(
          tester.getRect(find.byKey(_secondPageKey)).left,
          lessThanOrEqualTo(tester.getRect(find.byKey(_firstPageKey)).right),
        );
      }
      await tester.pumpAndSettle();
      // 转场外壳不向页面祖先树注入 DecoratedBox / ColoredBox，避免干扰页面自身查找。
      expect(
        find.ancestor(
          of: find.byKey(_secondPageKey),
          matching: find.byType(DecoratedBox),
        ),
        findsNothing,
      );
      expect(
        find.ancestor(
          of: find.byKey(_secondPageKey),
          matching: find.byType(ColoredBox),
        ),
        findsNothing,
      );

      // 返回途中：第一页与第二页同样全程保持完全不透明且无缝衔接。
      Navigator.of(tester.element(find.byKey(_secondPageKey))).pop();
      await tester.pump();
      for (final step in const <Duration>[
        Duration(milliseconds: 50),
        Duration(milliseconds: 70),
        Duration(milliseconds: 70),
      ]) {
        await tester.pump(step);
        expect(_hasOpacityAncestor(find.byKey(_firstPageKey)), isFalse);
        expect(_hasOpacityAncestor(find.byKey(_secondPageKey)), isFalse);
        expect(_effectiveOpacityOf(tester, find.byKey(_firstPageKey)), 1.0);
        expect(
          tester.getRect(find.byKey(_secondPageKey)).left,
          lessThanOrEqualTo(tester.getRect(find.byKey(_firstPageKey)).right),
        );
      }
      await tester.pumpAndSettle();
      expect(find.byKey(_firstPageKey), findsOneWidget);
      expect(find.byKey(_secondPageKey), findsNothing);
      expect(
        find.ancestor(
          of: find.byKey(_firstPageKey),
          matching: find.byType(DecoratedBox),
        ),
        findsNothing,
      );
      expect(
        find.ancestor(
          of: find.byKey(_firstPageKey),
          matching: find.byType(ColoredBox),
        ),
        findsNothing,
      );
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets(
    'glass top bar has no FadeTransition or Opacity ancestor during enter and exit',
    (tester) async {
      final darkTheme = buildSeededAppTheme(Colors.blue, Brightness.dark);
      await tester.pumpWidget(
        MaterialApp(
          theme: darkTheme,
          builder: (BuildContext context, Widget? child) => AppGlassScope(
            style: const AppGlassStyle(mode: AppGlassMode.glass),
            child: child!,
          ),
          home: Builder(
            builder: (BuildContext context) => AppPageBackdropScope(
              backdrop: _imageBackdrop(darkTheme.colorScheme),
              child: Scaffold(
                key: _firstPageKey,
                appBar: const AppTopBar(title: Text('First')),
                body: Center(
                  child: TextButton(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => AppPageBackdropScope(
                          backdrop: _imageBackdrop(darkTheme.colorScheme),
                          child: const Scaffold(
                            key: _secondPageKey,
                            appBar: AppTopBar(
                              key: _secondGlassTopBarKey,
                              title: Text('Second'),
                            ),
                            body: Center(child: Text('second')),
                          ),
                        ),
                      ),
                    ),
                    child: const Text('open-glass-page'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('open-glass-page'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));

      final topBarGlass = find.descendant(
        of: find.byKey(_secondGlassTopBarKey),
        matching: find.byType(GlassSurface),
      );
      expect(topBarGlass, findsOneWidget);
      final enterFilter = tester.widget<BackdropFilter>(
        find.descendant(of: topBarGlass, matching: find.byType(BackdropFilter)),
      );
      expect(enterFilter.enabled, isTrue);
      // 进场 60ms 时玻璃顶栏不得被包进 FadeTransition 或 Opacity（AGENTS.md §6）。
      expect(_hasOpacityAncestor(topBarGlass), isFalse);

      await tester.pumpAndSettle();

      // 退场 60ms 时玻璃顶栏同样不得处于任何透明度祖先之下。
      Navigator.of(tester.element(find.byKey(_secondPageKey))).pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));

      final exitFilter = tester.widget<BackdropFilter>(
        find.descendant(of: topBarGlass, matching: find.byType(BackdropFilter)),
      );
      expect(exitFilter.enabled, isTrue);
      expect(_hasOpacityAncestor(topBarGlass), isFalse);

      await tester.pumpAndSettle();
      expect(find.byKey(_secondPageKey), findsNothing);
    },
    variant: TargetPlatformVariant(const <TargetPlatform>{
      TargetPlatform.android,
      TargetPlatform.linux,
    }),
  );

  testWidgets(
    'interrupting a dark mode push mid-transition settles cleanly without flash',
    (tester) async {
      final darkTheme = buildSeededAppTheme(Colors.blue, Brightness.dark);
      await _pumpNavigationPair(tester, darkTheme);

      await tester.tap(find.text('first'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 90));
      expect(_effectiveOpacityOf(tester, find.byKey(_firstPageKey)), 1.0);

      Navigator.of(tester.element(find.byKey(_secondPageKey))).pop();
      await tester.pump(const Duration(milliseconds: 50));
      expect(_effectiveOpacityOf(tester, find.byKey(_firstPageKey)), 1.0);

      await tester.pumpAndSettle();
      expect(find.byKey(_firstPageKey), findsOneWidget);
      expect(find.byKey(_secondPageKey), findsNothing);
      expect(tester.takeException(), isNull);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets('RTL page transition mirrors horizontal slide direction', (
    tester,
  ) async {
    final darkTheme = buildSeededAppTheme(Colors.blue, Brightness.dark);
    await _pumpNavigationPair(
      tester,
      darkTheme,
      textDirection: TextDirection.rtl,
    );

    await tester.tap(find.text('first'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));

    // RTL 下新页从左侧（负 x）滑向 0，旧页向右（正 x）轻退。
    expect(tester.getTopLeft(find.byKey(_secondPageKey)).dx, lessThan(0));
    expect(tester.getTopLeft(find.byKey(_firstPageKey)).dx, greaterThan(0));

    await tester.pumpAndSettle();
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets(
    'back gesture does not preview the previous page and pops on commit',
    (tester) async {
      await _pumpSecondPage(tester, appTheme());

      await _sendBackGesture(tester, 'startBackGesture', progress: 0);
      await _sendBackGesture(
        tester,
        'updateBackGestureProgress',
        progress: 0.5,
      );
      await tester.pumpAndSettle();

      expect(find.text('first'), findsNothing);
      expect(tester.getRect(find.byKey(_secondPageKey)), _screenRect(tester));

      await _sendBackGesture(tester, 'commitBackGesture');
      await tester.pumpAndSettle();

      expect(find.text('first'), findsOneWidget);
      expect(find.text('second'), findsNothing);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets('canceled back gesture stays on the current page', (
    tester,
  ) async {
    await _pumpSecondPage(tester, appTheme());

    await _sendBackGesture(tester, 'startBackGesture', progress: 0);
    await _sendBackGesture(tester, 'updateBackGestureProgress', progress: 0.5);
    await _sendBackGesture(tester, 'cancelBackGesture');
    await tester.pumpAndSettle();

    expect(find.text('second'), findsOneWidget);
    expect(find.text('first'), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  // 对照：框架默认转场在同样的手势下会露出上一页，证明上面的检查确实有效。
  testWidgets('framework default transition would preview the previous page', (
    tester,
  ) async {
    await _pumpSecondPage(tester, ThemeData());

    await _sendBackGesture(tester, 'startBackGesture', progress: 0);
    await _sendBackGesture(tester, 'updateBackGestureProgress', progress: 0.5);
    await tester.pumpAndSettle();

    expect(find.text('first'), findsOneWidget);
    expect(
      tester.getRect(find.byKey(_secondPageKey)),
      isNot(_screenRect(tester)),
    );

    await _sendBackGesture(tester, 'cancelBackGesture');
    await tester.pumpAndSettle();
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));
}

const Key _firstPageKey = ValueKey<String>('first-page');
const Key _secondPageKey = ValueKey<String>('second-page');
const Key _secondGlassTopBarKey = ValueKey<String>('second-glass-top-bar');

Rect _screenRect(WidgetTester tester) =>
    Offset.zero & tester.view.physicalSize / tester.view.devicePixelRatio;

/// 模拟带图片背景的页面上下文，触发 [AppTopBar] 玻璃顶栏启用 `BackdropFilter`。
AppPageBackdrop _imageBackdrop(ColorScheme scheme) => AppPageBackdrop(
  area: AppBackgroundArea.settings,
  hasBackground: true,
  hasImage: true,
  pageColor: Colors.transparent,
  solidBarColor: scheme.surface,
  estimatedColor: scheme.surface,
);

/// [target] 的祖先里是否存在透明度层（`Opacity` 或 `FadeTransition`）。
bool _hasOpacityAncestor(Finder target) =>
    find
        .ancestor(of: target, matching: find.byType(Opacity))
        .evaluate()
        .isNotEmpty ||
    find
        .ancestor(of: target, matching: find.byType(FadeTransition))
        .evaluate()
        .isNotEmpty;

/// 汇总 [target] 所有祖先 [FadeTransition] 的叠乘不透明度。
double _effectiveOpacityOf(WidgetTester tester, Finder target) {
  final transitions = tester.widgetList<FadeTransition>(
    find.ancestor(of: target, matching: find.byType(FadeTransition)),
  );
  var opacity = 1.0;
  for (final transition in transitions) {
    opacity *= transition.opacity.value;
  }
  return opacity;
}

Future<void> _pumpNavigationPair(
  WidgetTester tester,
  ThemeData theme, {
  TextDirection textDirection = TextDirection.ltr,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: theme,
      builder: (BuildContext context, Widget? child) =>
          Directionality(textDirection: textDirection, child: child!),
      home: Builder(
        builder: (context) => Scaffold(
          key: _firstPageKey,
          body: Center(
            child: TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const Scaffold(
                    key: _secondPageKey,
                    body: Center(child: Text('second')),
                  ),
                ),
              ),
              child: const Text('first'),
            ),
          ),
        ),
      ),
    ),
  );
}

/// 打开首页后用普通 MaterialPageRoute 推入第二页，停在第二页上。
Future<void> _pumpSecondPage(WidgetTester tester, ThemeData theme) async {
  await _pumpNavigationPair(tester, theme);
  await tester.tap(find.text('first'));
  await tester.pumpAndSettle();
  expect(find.text('second'), findsOneWidget);
  expect(find.text('first'), findsNothing);
}

/// 模拟系统经 `flutter/backgesture` 送来的侧滑返回事件（从左缘滑入）。
///
/// 开始事件带触点 `touchOffset`，进度事件带 `x` / `y`，与引擎的
/// BackGestureChannel 一致；提交与取消不带参数。
Future<void> _sendBackGesture(
  WidgetTester tester,
  String method, {
  double? progress,
}) async {
  final Map<String, Object>? arguments = switch (progress) {
    null => null,
    final value when method == 'startBackGesture' => <String, Object>{
      'touchOffset': <double>[5.0, 300.0],
      'progress': value,
      'swipeEdge': 0,
    },
    final value => <String, Object>{
      'x': 100.0,
      'y': 300.0,
      'progress': value,
      'swipeEdge': 0,
    },
  };
  final message = const StandardMethodCodec().encodeMethodCall(
    MethodCall(method, arguments),
  );
  await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
    'flutter/backgesture',
    message,
    (_) {},
  );
  await tester.pump();
}
