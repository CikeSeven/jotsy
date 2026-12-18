import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderUiKitView;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/app/node_diary_app.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/services/app_service.dart';
import 'package:node_diary/core/services/ios_liquid_glass_platform.dart';
import 'package:node_diary/core/services/onboarding_preferences.dart';
import 'package:node_diary/core/services/settings_service.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/diaries/pages/diaries_page.dart';
import 'package:node_diary/ui/diaries/pages/edit_diary_page.dart';
import 'package:node_diary/ui/diaries/widgets/diary_find_bar/diary_find_bar.dart';
import 'package:node_diary/ui/diaries/widgets/diary_floating_toolbar.dart';
import 'package:node_diary/ui/diaries/widgets/diary_toolbar_more_panel.dart';
import 'package:node_diary/ui/explore/pages/explore_page.dart';
import 'package:node_diary/ui/diaries/widgets/diary_floating_toolbar_surface.dart';
import 'package:node_diary/ui/home/models/home_bar_style/home_bar_behavior.dart';
import 'package:node_diary/ui/home/models/home_bar_style/home_bar_settings.dart';
import 'package:node_diary/ui/home/models/home_bar_style/home_bar_style.dart';
import 'package:node_diary/ui/home/models/home_tab.dart';
import 'package:node_diary/ui/home/pages/home_page.dart';
import 'package:node_diary/ui/home/widgets/home_bar/home_bottom_bar.dart';
import 'package:node_diary/ui/home/widgets/home_bar/home_floating_bar.dart';
import 'package:node_diary/ui/home/widgets/home_bar/home_nav_rail.dart';
import 'package:node_diary/ui/home/widgets/home_bar/home_top_bar_surface.dart';
import 'package:node_diary/ui/home/widgets/home_bar/ios_native_home_bottom_bar.dart';
import 'package:node_diary/ui/home/widgets/home_hint_visibility_scope.dart';
import 'package:node_diary/ui/todos/providers/todo_reminder_providers.dart';
import 'package:node_diary/ui/widgets/glass/glass_surface.dart';
import 'package:node_diary/ui/widgets/snack_bar_clearance.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../support/ios_liquid_glass_harness.dart';

const _viewType = 'com.jotsy.diary/ios_native_tab_bar';
const _fabViewType = 'com.jotsy.diary/ios_native_create_fab';
const _blurViewType = 'com.jotsy.diary/ios_top_bar_blur';
const _useUIKitBlur = bool.fromEnvironment('JOTSY_IOS_NATIVE_TOP_BAR_BLUR');
const _height = 860.0;
const _inset = 24.0;
final _native = find.byWidgetPredicate(
  (widget) => widget is UiKitView && widget.viewType == _viewType,
);
final _nativeFab = find.byWidgetPredicate(
  (widget) => widget is UiKitView && widget.viewType == _fabViewType,
);
final _topBlur = find.byWidgetPredicate(
  (widget) => widget is UiKitView && widget.viewType == _blurViewType,
);
final _topGlass = find.descendant(
  of: find.byType(HomeTopBarSurface),
  matching: find.byType(GlassSurface),
);
final _flutterTopBlur = find.descendant(
  of: _topGlass,
  matching: find.byType(BackdropFilter),
);
final _iosTopBackdrop = _useUIKitBlur ? _topBlur : _flutterTopBlur;
final _diaryList = find
    .descendant(of: find.byType(DiariesPage), matching: find.byType(Scrollable))
    .first;

void main() {
  for (final platform in [
    TargetPlatform.android,
    TargetPlatform.macOS,
    TargetPlatform.linux,
    TargetPlatform.windows,
    TargetPlatform.iOS,
  ]) {
    _testHome('uses the Flutter bar without iOS 26 support', (tester) async {
      final bridge = _NativeBridge(tester);
      await _pumpHome(tester, available: platform != TargetPlatform.iOS);
      expect(find.byType(HomeFloatingBar), findsOneWidget);
      expect(_native, findsNothing);
      expect(bridge.creations, 0);
      final nativeBlur = _useUIKitBlur && platform == TargetPlatform.iOS;
      expect(_topBlur, nativeBlur ? findsOneWidget : findsNothing);
      expect(_flutterTopBlur, nativeBlur ? findsNothing : findsOneWidget);
      expect(_nativeFab, findsNothing);
      expect(find.byType(FloatingActionButton), findsOneWidget);
    }, platform: platform);
  }

  for (final optedOut in [false, true]) {
    _testHome(
      'late native capability updates the mounted bar without ignoring opt-out ($optedOut)',
      (tester) async {
        const channel = MethodChannel('com.jotsy.diary/ios_liquid_glass');
        final reply = Completer<bool>();
        final calls = <String>[];
        final bridge = _NativeBridge(tester);
        bridge.messenger.setMockMethodCallHandler(channel, (call) {
          calls.add(call.method);
          // 补查也没拿到有效结果时，首次调用迟到的回复仍应生效。
          if (calls.length > 1) return Future<Object?>.value();
          return reply.future;
        });
        addTearDown(IosLiquidGlassPlatform.debugReset);
        final startup = IosLiquidGlassPlatform.initialize();
        await tester.pump(const Duration(milliseconds: 201));
        await startup;
        await tester.pump(const Duration(milliseconds: 301));
        expect(calls, ['isAvailable', 'isAvailable']);
        await _pumpHome(tester, available: null, optedOut: optedOut);
        expect(find.byType(HomeFloatingBar), findsOneWidget);
        expect(_native, findsNothing);
        final blur = tester.element(_iosTopBackdrop);

        reply.complete(true);
        await tester.pumpAndSettle();
        expect(IosLiquidGlassPlatform.isAvailable, isTrue);
        expect(tester.element(_iosTopBackdrop), same(blur));
        expect(bridge.creations, optedOut ? 0 : 1);
        expect(_native, optedOut ? findsNothing : findsOneWidget);
        expect(_nativeFab, optedOut ? findsNothing : findsOneWidget);
        expect(
          find.byType(HomeFloatingBar),
          optedOut ? findsOneWidget : findsNothing,
        );
      },
    );
  }

  for (final inline in [false, true]) {
    _testHome(
      'opting out switches the bottom controls but keeps the top backdrop (inline: $inline)',
      (tester) async {
        final bridge = _NativeBridge(tester);
        final settings = await _pumpHome(
          tester,
          inline: inline,
          optedOut: true,
        );
        final original = settings.homeBarStyleRaw;
        final diaryBlur = tester.element(_iosTopBackdrop);
        expect(bridge.creations, 0);
        expect(_nativeFab, findsNothing);
        final create = find.byType(
          inline ? HomeInlineCreateButton : FloatingActionButton,
        );
        expect(create, findsOneWidget);
        final bar = find.byType(HomeFloatingBar);
        final height = tester.widget<HomeFloatingBar>(bar).style.barHeight;
        final shell = find
            .ancestor(of: bar, matching: find.byType(SnackBarClearanceHost))
            .first;
        expect(
          tester.widget<SnackBarClearanceHost>(shell).bottomBarExtent,
          height + _inset + 4,
        );

        await settings.setIosLiquidGlassEnabled(true);
        await tester.pumpAndSettle();
        expect(tester.element(_iosTopBackdrop), same(diaryBlur));
        expect(bridge.creations, 1);
        expect(bar, findsNothing);
        expect(_nativeFab, inline ? findsNothing : findsOneWidget);
        expect(bridge.action?['visible'], inline ? isTrue : isNull);
        await bridge.tapTab(1, 'todos');
        await tester.pumpAndSettle();
        final todoBlur = tester.element(_iosTopBackdrop);
        await settings.setIosLiquidGlassEnabled(false);
        await tester.pumpAndSettle();
        expect(tester.element(_iosTopBackdrop), same(todoBlur));
        expect(_native, findsNothing);
        expect(_nativeFab, findsNothing);
        expect(tester.widget<HomeFloatingBar>(bar).selectedIndex, 1);
        expect(create, findsOneWidget);
        expect(
          tester.widget<SnackBarClearanceHost>(shell).bottomBarExtent,
          height + _inset + 4,
        );
        expect(settings.homeBarStyleRaw, original);
      },
    );
  }

  _testHome('探索滚动时标题下方才渐隐，安全区和明暗变化不重建自定义圆钮', (tester) async {
    final bridge = _NativeBridge(tester);
    final settings = await _pumpHome(tester, diaryCount: 3);
    await bridge.tapTab(3, 'explore');
    await tester.pumpAndSettle();
    final explore = find.byType(ExplorePage);
    final glass = find.descendant(of: explore, matching: _topGlass);
    final button = find.descendant(
      of: glass,
      matching: find.byWidgetPredicate(
        (widget) => widget is UiKitView && widget.viewType == glassButtonsType,
      ),
    );
    final original = tester.element(button);
    final scroll = find
        .descendant(of: explore, matching: find.byType(Scrollable))
        .first;
    for (final inset in [62.0, 0.0]) {
      final padding = FakeViewPadding(top: inset, bottom: _inset);
      tester.view.viewPadding = padding;
      tester.view.padding = padding;
      if (inset == 0) await settings.setThemeMode(ThemeMode.dark);
      await tester.pumpAndSettle();
      final surface = tester.widget<GlassSurface>(glass);
      final bounds = tester.getRect(glass);
      expect(surface.fadeToBottom, isTrue);
      expect(bounds.height * surface.fadeFraction, closeTo(20, 0.01));
      expect(surface.clipForeground, isFalse);
      final rect = topBarGlassRect(tester, button);
      expect(rect.size, const Size.square(48));
      expect(tester.getRect(button).bottom, greaterThan(bounds.bottom));
      final position = tester.state<ScrollableState>(scroll).position;
      final start = position.pixels;
      await tester.drag(scroll, Offset(0, inset == 0 ? 140 : -260));
      await tester.pumpAndSettle();
      expect(position.pixels, isNot(start));
      expect(tester.getRect(glass), bounds);
      expect(topBarGlassRect(tester, button), rect);
      expect(tester.element(button), same(original));
    }
    expect(
      bridge.buttonGroups.where(
        (group) => group.items.any((item) => item['id'] == 'exploreCustomize'),
      ),
      hasLength(1),
    );
  });

  _testHome(
    'the iOS top blur follows the masthead and theme without intercepting taps',
    (tester) async {
      final bridge = _NativeBridge(tester);
      final settings = await _pumpHome(
        tester,
        available: false,
        diaryCount: 16,
      );
      final top = find.ancestor(
        of: _iosTopBackdrop,
        matching: find.byType(HomeTopBarSurface),
      );
      final surface = tester.widget<GlassSurface>(_topGlass);
      expect(surface.fadeToBottom, isTrue);
      expect(surface.fill.a, closeTo(0.5, 0.001));
      expect(_topBlur, _useUIKitBlur ? findsOneWidget : findsNothing);
      expect(_flutterTopBlur, _useUIKitBlur ? findsNothing : findsOneWidget);
      final blur = _useUIKitBlur ? bridge.blur : null;
      if (blur != null) {
        expect(blur.initial, {
          'brightness': 'light',
          'fill': surface.fill.toARGB32(),
          'fadeFraction': 0.5,
        });
      } else {
        expect(tester.widget<BackdropFilter>(_flutterTopBlur).enabled, isTrue);
      }
      expect(
        tester
            .hitTestOnBinding(tester.getCenter(_iosTopBackdrop))
            .path
            .any((entry) => entry.target is RenderUiKitView),
        isFalse,
      );
      final expanded = tester.getBottomLeft(_iosTopBackdrop).dy;
      // Flutter 向上多铺一截并裁切，UIKit 则将视图压到可见高度。
      final topEdge = _useUIKitBlur ? closeTo(0, 0.01) : lessThanOrEqualTo(0);
      expect(tester.getTopLeft(_iosTopBackdrop).dy, topEdge);
      await tester.drag(_diaryList, const Offset(0, -300));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(_iosTopBackdrop).dy, topEdge);
      expect(tester.getBottomLeft(_iosTopBackdrop).dy, lessThan(expanded));
      expect(
        tester.getBottomLeft(_iosTopBackdrop).dy,
        closeTo(tester.getBottomLeft(top).dy, 0.01),
      );
      if (blur != null) {
        expect(bridge.blur, same(blur));
        expect(blur.updates, isEmpty);
      }

      await settings.setThemeMode(ThemeMode.dark);
      await tester.pumpAndSettle();
      final dark = tester.widget<GlassSurface>(_topGlass);
      expect(dark.fill, isNot(surface.fill));
      expect(dark.fadeToBottom, isTrue);
      if (blur != null) {
        expect(bridge.blur, same(blur));
        expect(blur.state['brightness'], 'dark');
        expect(blur.state['fill'], dark.fill.toARGB32());
      } else {
        expect(_topBlur, findsNothing);
        expect(tester.widget<BackdropFilter>(_flutterTopBlur).enabled, isTrue);
      }
    },
  );

  _testHome(
    'iOS respects the saved tint, hairline and high contrast fallback',
    (tester) async {
      _NativeBridge(tester);
      final settings = await _pumpHome(tester, available: false);
      await settings.setHomeBarStyleRaw(
        const HomeBarSettings(
          current: HomeBarStyle(
            tint: HomeBarTint.theme,
            tintOpacity: 0.8,
            topBarHairline: true,
          ),
        ).encode(),
      );
      await tester.pumpAndSettle();
      expect(_topBlur, findsNothing);
      final surface = tester.widget<GlassSurface>(_topGlass);
      final style = tester
          .widget<HomeFloatingBar>(find.byType(HomeFloatingBar))
          .style;
      expect(style.tinted, isTrue);
      expect(style.tint.a, closeTo(0.8, 0.001));
      expect(style.topBarHairline, isTrue);
      expect(surface.fill, style.tint);
      expect(surface.fadeToBottom, isFalse);
      expect(surface.bottomHairline, style.hairlineColor);
      expect(surface.shadowColor, isNull);
      expect(tester.widget<BackdropFilter>(_flutterTopBlur).enabled, isTrue);

      await settings.setHomeBarStyleRaw(null);
      await tester.pumpAndSettle();
      expect(_iosTopBackdrop, findsOneWidget);
      final defaults = tester
          .widget<HomeFloatingBar>(find.byType(HomeFloatingBar))
          .style;
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(highContrast: true);
      await tester.pumpAndSettle();
      expect(_topBlur, findsNothing);
      final fallback = tester.widget<GlassSurface>(_topGlass);
      expect(fallback.blur, isFalse);
      expect(fallback.fill, defaults.solidFill);
      expect(fallback.fadeToBottom, isFalse);
    },
  );

  _testHome('iOS switches to the rail at 600dp and retains the selected tab', (
    tester,
  ) async {
    final bridge = _NativeBridge(tester);
    await _pumpHome(tester);
    await bridge.tapTab(1, 'todos');
    await tester.pumpAndSettle();
    expect(bridge.state['selectedIndex'], 1);

    tester.view.physicalSize = const Size(600, _height);
    await tester.pumpAndSettle();
    expect(find.byType(HomeNavRail), findsOneWidget);
    expect(_iosTopBackdrop, findsOneWidget);
    expect(_native, findsNothing);
    expect(_nativeFab, findsNothing);

    tester.view.physicalSize = const Size(599, _height);
    await tester.pumpAndSettle();
    expect(_native, findsOneWidget);
    expect(bridge.initial['selectedIndex'], 1);
    expect(bridge.creations, 2);
  });

  _testHome(
    'native selection round trips and reselecting diaries scrolls to top',
    (tester) async {
      final bridge = _NativeBridge(tester);
      final settings = await _pumpHome(tester, diaryCount: 18);
      final context = tester.element(_native);
      final theme = Theme.of(context);
      expect(bridge.ids, [
        'diaries',
        'todos',
        'calendar',
        'explore',
        'settings',
      ]);
      expect(bridge.initial['selectedIndex'], 0);
      expect(bridge.initial['brightness'], 'light');
      expect(
        bridge.initial['accentColor'],
        theme.colorScheme.primary.toARGB32(),
      );
      expect((bridge.initial['items'] as List).first, {
        'id': 'diaries',
        'label': context.l10n.navDiaries,
        'sfSymbol': 'list.bullet.rectangle.fill',
      });
      expect(bridge.initial['inlineAction'], isNull);
      expect(bridge.initial['alternateLayout'], isNull);
      expect(bridge.updates, isEmpty);
      expect(
        find.ancestor(of: _native, matching: find.byType(Opacity)),
        findsNothing,
      );
      expect(
        find.ancestor(of: _native, matching: find.byType(FadeTransition)),
        findsNothing,
      );

      await tester.drag(_diaryList, const Offset(0, -380));
      await tester.pumpAndSettle();
      final position = tester.state<ScrollableState>(_diaryList).position;
      expect(position.pixels, greaterThan(0));
      await bridge.tapTab(0, 'diaries');
      await tester.pumpAndSettle();
      expect(position.pixels, 0);
      expect(bridge.updates, isEmpty);

      await bridge.tapTab(1, 'todos');
      await tester.pumpAndSettle();
      expect(bridge.updates.last, {'selectedIndex': 1});

      await settings.setThemeMode(ThemeMode.dark);
      await tester.pumpAndSettle();
      expect(bridge.state['brightness'], 'dark');
      expect(
        bridge.state['accentColor'],
        Theme.of(tester.element(_native)).colorScheme.primary.toARGB32(),
      );
      expect(bridge.creations, 1);
    },
  );

  _testHome(
    'native plus taps create and long presses open the todo view picker',
    (tester) async {
      final bridge = _NativeBridge(tester);
      await _pumpHome(tester, inline: true, seedTodo: true);
      final l10n = tester.element(find.byType(HomePage)).l10n;
      expect(_nativeFab, findsNothing);
      expect(bridge.action, containsPair('label', l10n.commonNew));
      expect(bridge.action, containsPair('hasLongPress', false));
      expect(bridge.action!['visibleTabIds'], ['diaries', 'todos']);

      await bridge.tapTab(1, 'todos');
      await tester.pumpAndSettle();
      expect(bridge.action, containsPair('label', l10n.todoNew));
      expect(
        bridge.action,
        containsPair('longPressHint', l10n.todoViewSheetTitle),
      );
      expect(bridge.action, containsPair('interactive', true));

      await bridge.send('onInlineCreateTap');
      await tester.pumpAndSettle();
      final quickAdd = find.text(l10n.todoQuickAddHint);
      expect(quickAdd, findsOneWidget);
      Navigator.of(tester.element(quickAdd)).pop();
      await tester.pumpAndSettle();

      await bridge.send('onInlineCreateLongPress');
      await tester.pumpAndSettle();
      final viewSheet = find.text(l10n.todoViewSheetTitle);
      expect(viewSheet, findsOneWidget);
      Navigator.of(tester.element(viewSheet)).pop();
      await tester.pumpAndSettle();

      final geometry = (bridge.state['layout']! as List).cast<double>();
      await tester.longPress(find.text('Pick me'));
      await tester.pumpAndSettle();
      expect(find.text(l10n.todoSelectedCount(1)), findsOneWidget);
      expect(bridge.action, containsPair('visible', false));
      expect(bridge.action!['visibleTabIds'], ['diaries']);
      final expanded = (bridge.state['layout']! as List).cast<double>();
      expect(expanded[2], greaterThan(geometry[2]));
      expect(expanded[4], geometry[4]);
      await bridge.send('onInlineCreateTap');
      await bridge.send('onInlineCreateLongPress');
      await tester.pumpAndSettle();
      expect(quickAdd, findsNothing);
      expect(viewSheet, findsNothing);
    },
  );

  for (final mode in [ThemeMode.light, ThemeMode.dark]) {
    _testHome(
      'the $mode todo sheet covers the held native plus down to the screen edge',
      (tester) async {
        final bridge = _NativeBridge(tester);
        final settings = await _pumpHome(tester, inline: true);
        await settings.setThemeMode(mode);
        await bridge.tapTab(1, 'todos');
        await tester.pumpAndSettle();
        final l10n = tester.element(_native).l10n;
        final layout = (bridge.state['layout']! as List).cast<double>();
        final frame = tester.getRect(_native);
        final plus = Rect.fromLTWH(
          frame.left + layout[4],
          frame.top + layout[1],
          layout[3],
          layout[3],
        );
        expect(plus.bottom, _height - _inset - 4);
        expect(frame.bottom, _height);
        // 额外绘制空间不能吃掉安全区内的手势。
        expect(
          tester
              .hitTestOnBinding(plus.bottomCenter + const Offset(0, 8))
              .path
              .any((entry) => entry.target is RenderUiKitView),
          isFalse,
        );

        final press = await tester.startGesture(plus.center);
        await bridge.send('onInlineCreateLongPress');
        await tester.pumpAndSettle();
        expect(find.text(l10n.todoViewSheetTitle), findsOneWidget);
        expect(tester.getRect(find.byType(BottomSheet)).bottom, _height);
        expect(tester.getRect(_native), frame);
        expect(bridge.state['layout'], layout);
        expect(bridge.action!['interactive'], isFalse);
        await press.up();
        await bridge.send('onInlineCreateTap');
        await tester.pumpAndSettle();
        expect(find.text(l10n.todoQuickAddHint), findsNothing);
        Navigator.of(tester.element(find.text(l10n.todoViewSheetTitle))).pop();
        await tester.pumpAndSettle();
        expect(bridge.action!['interactive'], isTrue);
        expect(bridge.creations, 1);
      },
    );
  }

  _testHome(
    'narrow inline layout expands and centers the tab as the action hides',
    (tester) async {
      final bridge = _NativeBridge(tester);
      await _pumpHome(tester, inline: true);
      tester.view.physicalSize = const Size(320, _height);
      await tester.pumpAndSettle();
      expect(bridge.ids, hasLength(5));

      final geometry = (bridge.state['layout']! as List).cast<double>();
      final preloaded = bridge.state['alternateLayout'];
      final (left, top, width, height, actionLeft) = (
        geometry[0],
        geometry[1],
        geometry[2],
        geometry[3],
        geometry[4],
      );
      expect(width / 5, greaterThanOrEqualTo(40));
      expect(actionLeft, greaterThan(left + width));
      expect(actionLeft + height, lessThan(320));

      bool hitsNative(double x) => tester
          .hitTestOnBinding(
            tester.getTopLeft(_native) + Offset(x, top + height / 2),
          )
          .path
          .any((entry) => entry.target is RenderUiKitView);
      final inlineGapCenter = (left + width + actionLeft) / 2;
      expect(hitsNative(actionLeft + height / 2), isTrue);
      expect(hitsNative(inlineGapCenter), isFalse);
      bridge.updates.clear();

      await bridge.tapTab(2, 'calendar');
      await tester.pump();
      expect(hitsNative(inlineGapCenter), isFalse);
      await tester.pumpAndSettle();
      expect(bridge.action, containsPair('visible', false));
      final expanded = (bridge.state['layout']! as List).cast<double>();
      expect(expanded, preloaded);
      expect(bridge.state['alternateLayout'], geometry);
      expect(expanded[2], greaterThan(width));
      expect(expanded[0] + expanded[2] / 2, 160);
      expect(expanded[4], actionLeft);
      expect(hitsNative(inlineGapCenter), isTrue);
      expect(
        bridge.updates,
        contains(
          allOf(
            containsPair('selectedIndex', 2),
            containsPair('layout', expanded),
          ),
        ),
      );

      await bridge.tapTab(1, 'todos');
      await tester.pumpAndSettle();
      expect(bridge.action, containsPair('visible', true));
      expect(hitsNative(actionLeft + height / 2), isTrue);
      expect(hitsNative(inlineGapCenter), isFalse);
      expect(bridge.state['layout'], geometry);
      expect(bridge.creations, 1);
    },
  );

  _testHome(
    'retargeting the native bar mid-transition restores the inline action once',
    (tester) async {
      final bridge = _NativeBridge(tester);
      await _pumpHome(tester, inline: true);
      final inline = bridge.state['layout'];
      final centered = bridge.state['alternateLayout'];
      await bridge.tapTab(4, 'settings');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 70));
      expect(bridge.state['layout'], centered);
      await bridge.tapTab(1, 'todos');
      await tester.pump();
      expect(bridge.action!['interactive'], isFalse);
      await tester.pumpAndSettle();
      expect(bridge.state['selectedIndex'], 1);
      expect(bridge.state['layout'], inline);
      expect(bridge.action!['interactive'], isTrue);
      expect(
        bridge.updates.where((patch) => patch.containsKey('layout')),
        hasLength(2),
      );
      expect(bridge.creations, 1);
    },
  );

  _testHome('reduced motion applies the expanded hit area immediately', (
    tester,
  ) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final bridge = _NativeBridge(tester);
    await _pumpHome(tester, inline: true);
    expect(bridge.initial['reduceMotion'], isTrue);
    final layout = (bridge.state['layout']! as List).cast<double>();
    final gap =
        tester.getTopLeft(_native) +
        Offset(
          (layout[0] + layout[2] + layout[4]) / 2,
          layout[1] + layout[3] / 2,
        );
    bool hitsBar() => tester
        .hitTestOnBinding(gap)
        .path
        .any((entry) => entry.target is RenderUiKitView);
    expect(hitsBar(), isFalse);
    await bridge.tapTab(2, 'calendar');
    await tester.pump();
    expect(hitsBar(), isTrue);
    expect(bridge.state['layout'], bridge.initial['alternateLayout']);
  });

  _testHome(
    'native selection follows the configured home tab across reordering',
    (tester) async {
      final bridge = _NativeBridge(tester);
      final settings = await _pumpHome(
        tester,
        behavior: const HomeBarBehavior(
          initialTab: HomeTab.calendar,
          tabOrder: [
            HomeTab.todos,
            HomeTab.calendar,
            HomeTab.diaries,
            HomeTab.explore,
            HomeTab.settings,
          ],
        ),
      );
      expect(bridge.ids, [
        'todos',
        'calendar',
        'diaries',
        'explore',
        'settings',
      ]);
      expect(bridge.state['selectedIndex'], 1);
      expect(bridge.fab.state['interactive'], isFalse);
      expect(tester.getTopLeft(_nativeFab).dy, greaterThanOrEqualTo(_height));

      await settings.setHomeBarStyleRaw(
        const HomeBarSettings(
          behavior: HomeBarBehavior(initialTab: HomeTab.calendar),
        ).encode(),
      );
      await tester.pumpAndSettle();
      expect(bridge.ids, [
        'diaries',
        'todos',
        'calendar',
        'explore',
        'settings',
      ]);
      expect(bridge.state['selectedIndex'], 2);
      expect(bridge.creations, 1);
      // 排序前发出的点击不能误选现在占据同一位置的日记页。
      await bridge.tapTab(0, 'todos');
      await tester.pumpAndSettle();
      expect(bridge.state['selectedIndex'], 2);
      await bridge.tapTab(0, 'diaries');
      await tester.pumpAndSettle();
      expect(bridge.state['selectedIndex'], 0);
      expect(bridge.fab.state['interactive'], isTrue);
    },
  );

  _testHome(
    'feature and settings changes update native items or remove the last tab bar',
    (tester) async {
      final bridge = _NativeBridge(tester);
      final settings = await _pumpHome(tester, inline: true);
      await bridge.tapTab(1, 'todos');
      await tester.pumpAndSettle();

      await settings.setAppFeaturesRaw(
        '{"todos":false,"calendar":false,"explore":false}',
      );
      await tester.pumpAndSettle();
      expect(bridge.ids, ['diaries', 'settings']);
      expect(bridge.action!['visibleTabIds'], ['diaries']);
      expect(bridge.state['selectedIndex'], 0);
      await bridge.tapTab(1, 'todos'); // 来自被删除 Tab 的旧事件。
      await tester.pumpAndSettle();
      expect(bridge.state['selectedIndex'], 0);

      await settings.setAppFeaturesRaw(
        '{"todos":true,"calendar":false,"explore":false}',
      );
      await tester.pumpAndSettle();
      expect(bridge.ids, ['diaries', 'todos', 'settings']);
      expect(bridge.creations, 1);

      await settings.setAppFeaturesRaw(
        '{"todos":false,"calendar":false,"explore":false}',
      );
      await settings.setHomeBarStyleRaw(
        const HomeBarSettings(
          behavior: HomeBarBehavior(
            settingsPlacement: HomeBarSettingsPlacement.moreMenu,
          ),
        ).encode(),
      );
      await tester.pumpAndSettle();
      expect(_native, findsNothing);
      expect(find.byType(HomeBottomBar), findsNothing);
      expect(_nativeFab, findsOneWidget);
      expect(find.byType(FloatingActionButton), findsNothing);
      expect(tester.getBottomRight(_nativeFab).dy, _height - _inset - 10);
      await settings.setIosLiquidGlassEnabled(false);
      await tester.pumpAndSettle();
      expect(_nativeFab, findsNothing);
      expect(find.byType(FloatingActionButton), findsOneWidget);
      expect(find.byType(HomeBottomBar), findsNothing);
    },
  );

  _testHome(
    'the default native FAB creates diaries and todos and opens todo views',
    (tester) async {
      final bridge = _NativeBridge(tester);
      final settings = await _pumpHome(tester, seedTodo: true);
      final context = tester.element(_nativeFab);
      final l10n = context.l10n;
      final fab = bridge.fab;
      expect(find.byType(FloatingActionButton), findsNothing);
      expect(fab.state['label'], l10n.commonNew);
      expect(fab.state['interactive'], true);
      expect(fab.state['longPressHint'], isNull);
      expect(fab.state['brightness'], 'light');
      expect(
        fab.state['accentColor'],
        Theme.of(context).colorScheme.primary.toARGB32(),
      );

      await fab.send('onCreateTap');
      for (var i = 0; i < 20; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)),
        );
        await tester.pump(const Duration(milliseconds: 50));
        if (find.byType(EditDiaryPage).evaluate().isNotEmpty) break;
      }
      final editor = find.byType(EditDiaryPage);
      expect(editor, findsOneWidget);
      await tester.pumpAndSettle();
      final islands = find.descendant(
        of: editor,
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is UiKitView && widget.viewType == glassButtonsType,
        ),
      );
      expect(islands, findsNWidgets(2));
      // 首页的原生排序菜单也已挂载，编辑器仍只能创建返回、操作两组。
      final homeMenu = bridge.buttonGroups.singleWhere(
        (group) => group.items.any((item) => item['id'] == 'diaryViewOptions'),
      );
      final editorGroups = bridge.buttonGroups.where(
        (group) => group != homeMenu,
      );
      expect(editorGroups, hasLength(2));
      final back = editorGroups.singleWhere((v) => v.state['back'] == true);
      final actions = editorGroups.singleWhere(
        (v) => !v.isToolbar && v.state['back'] == false,
      );
      expect(back.items.single['label'], l10n.commonBack);
      expect(actions.items.map((item) => item['label']), [
        l10n.diaryEditorSourceMode,
        l10n.autoT0136,
        l10n.diaryEditorMoreActions,
      ]);
      expect(fab.state['interactive'], false);
      // 模拟键盘已经弹起：顶栏两岛与底行复用同一种平台视图，但事件不能串台。
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pumpAndSettle();
      final row = bridge.buttonGroups.singleWhere((view) => view.isToolbar);
      expect(islands, findsNWidgets(3));
      expect(row.item('more')['enabled'], isTrue);
      // 键盘改变可能重建顶栏，必须从最新菜单读取带版本的动作 ID。
      final menu = (actions.items.last['menu'] as List).cast<Map>();
      final findAction = menu.singleWhere(
        (item) => item['label'] == l10n.diaryFindReplace,
      );
      expect(findAction['enabled'], isTrue);
      await actions.send('onMenuAction', findAction['id']);
      await tester.pump();
      expect(find.byType(DiaryFindBar), findsOneWidget);
      await row.send('onAction', 'more');
      await tester.pump(const Duration(milliseconds: 40));
      expect(find.byType(DiaryToolbarMorePanel), findsNothing);
      await tester.pumpAndSettle();
      expect(find.byType(DiaryFindBar), findsOneWidget);
      final findCard = find.ancestor(
        of: find.byType(DiaryFindBar),
        matching: find.byType(DiaryFloatingToolbarSurface),
      );
      final findBackground = find.descendant(
        of: findCard,
        matching: find.byType(UiKitView),
      );
      expect(
        tester.widget<UiKitView>(findBackground).viewType,
        glassIslandType,
      );
      expect(tester.getRect(findBackground), tester.getRect(findCard));
      expect(islands, findsNWidgets(2));
      expect(find.byType(DiaryFloatingToolbar), findsNothing);
      await row.send('onAction', 'more');
      await tester.pumpAndSettle();
      expect(find.byType(DiaryFindBar), findsOneWidget);
      expect(find.byType(DiaryToolbarMorePanel), findsNothing);
      tester.view.viewInsets = FakeViewPadding.zero;
      await tester.pumpAndSettle();
      // 走编辑页的退出流程：第一次返回只能关闭查找，第二次才离开页面。
      await back.send('onAction', 'back');
      await tester.pumpAndSettle();
      expect(find.byType(DiaryFindBar), findsNothing);
      expect(editor, findsOneWidget);
      await back.send('onAction', 'back');
      await tester.pumpAndSettle();
      expect(editor, findsNothing);
      expect(fab.state['interactive'], true);

      await bridge.tapTab(1, 'todos');
      await tester.pumpAndSettle();
      expect(fab.state['label'], l10n.todoNew);
      expect(fab.state['longPressHint'], l10n.todoViewSheetTitle);

      await settings.setThemeMode(ThemeMode.dark);
      await tester.pumpAndSettle();
      expect(fab.state['brightness'], 'dark');
      expect(
        fab.state['accentColor'],
        Theme.of(tester.element(_nativeFab)).colorScheme.primary.toARGB32(),
      );
      expect(bridge.fab, same(fab));

      await fab.send('onCreateTap');
      await tester.pumpAndSettle();
      final quickAdd = find.text(l10n.todoQuickAddHint);
      expect(quickAdd, findsOneWidget);
      Navigator.of(tester.element(quickAdd)).pop();
      await tester.pumpAndSettle();

      await fab.send('onCreateLongPress');
      await tester.pumpAndSettle();
      final viewSheet = find.text(l10n.todoViewSheetTitle);
      expect(viewSheet, findsOneWidget);
      Navigator.of(tester.element(viewSheet)).pop();
      await tester.pumpAndSettle();

      await tester.longPress(find.text('Pick me'));
      await tester.pumpAndSettle();
      expect(find.text(l10n.todoSelectedCount(1)), findsOneWidget);
      expect(fab.state['interactive'], false);
      expect(tester.getTopLeft(_nativeFab).dy, greaterThanOrEqualTo(_height));
      await fab.send('onCreateTap');
      await fab.send('onCreateLongPress');
      await tester.pumpAndSettle();
      expect(quickAdd, findsNothing);
      expect(viewSheet, findsNothing);
    },
  );

  _testHome(
    'the native slot aligns FAB and SnackBar and slides offscreen on scroll',
    (tester) async {
      final bridge = _NativeBridge(tester);
      await _pumpHome(
        tester,
        diaryCount: 18,
        behavior: const HomeBarBehavior(hideOnScroll: true),
      );
      final bottomBar = tester.widget<HomeBottomBar>(
        find.byType(HomeBottomBar),
      );
      final slot = HomeBottomBar.floatingSlotExtent(
        tester.element(find.byType(HomeBottomBar)),
        bottomBar.style,
      );
      final restingTop = tester.getTopLeft(_native).dy;
      expect(slot, IosNativeHomeBottomBar.viewHeight + _inset + 4);
      expect(restingTop, _height - slot);
      expect(bridge.action, isNull);
      bool hitsNative(Offset point) => tester
          .hitTestOnBinding(point)
          .path
          .any((entry) => entry.target is RenderUiKitView);
      expect(hitsNative(Offset(200, restingTop + 1)), isFalse);
      expect(hitsNative(Offset(2, restingTop + slot / 2)), isFalse);
      expect(hitsNative(Offset(200, restingTop + slot / 2)), isTrue);
      expect(
        tester
            .widget<SnackBarClearanceHost>(
              find
                  .ancestor(
                    of: _native,
                    matching: find.byType(SnackBarClearanceHost),
                  )
                  .first,
            )
            .bottomBarExtent,
        slot,
      );

      final restingFab = tester.getRect(_nativeFab);
      expect(restingFab.bottom, restingTop - 10);
      expect(hitsNative(restingFab.center), isTrue);
      expect(hitsNative(restingFab.topLeft + const Offset(1, 1)), isFalse);
      for (final type in [Opacity, AnimatedOpacity, FadeTransition]) {
        expect(
          find.ancestor(of: _nativeFab, matching: find.byType(type)),
          findsNothing,
        );
      }

      unawaited(
        HomeHintVisibilityScope.showTrackedSnackBar(
          context: tester.element(find.byType(DiariesPage)),
          snackBar: const SnackBar(
            content: Text('Clearance'),
            duration: Duration(seconds: 1),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester.getBottomLeft(find.byType(SnackBar)).dy,
        lessThanOrEqualTo(restingTop),
      );
      expect(
        tester.getBottomRight(_nativeFab).dy,
        lessThan(tester.getTopLeft(find.byType(SnackBar)).dy),
      );
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      // 提示条退场完成后，首页控制器再防抖一次才让 FAB 回落。
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(tester.getRect(_nativeFab), restingFab);

      await tester.drag(_diaryList, const Offset(0, -300));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(_native).dy, greaterThanOrEqualTo(_height));
      expect(tester.getTopLeft(_nativeFab).dy, greaterThanOrEqualTo(_height));
      expect(bridge.fab.state['interactive'], false);
      await bridge.tapTab(1, 'todos');
      await tester.pumpAndSettle();
      expect(bridge.state['selectedIndex'], 0);

      await tester.drag(_diaryList, const Offset(0, 100));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(_native).dy, restingTop);
      expect(tester.getRect(_nativeFab), restingFab);
      expect(bridge.fab.state['interactive'], true);
      expect(bridge.creations, 1);
    },
  );
}

void _testHome(
  String name,
  WidgetTesterCallback body, {
  TargetPlatform platform = TargetPlatform.iOS,
}) {
  testWidgets(name, (tester) async {
    try {
      await body(tester);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(Duration.zero);
    }
  }, variant: TargetPlatformVariant.only(platform));
}

Future<SettingsService> _pumpHome(
  WidgetTester tester, {
  bool? available = true,
  bool optedOut = false,
  bool inline = false,
  HomeBarBehavior behavior = HomeBarBehavior.defaults,
  bool seedTodo = false,
  int diaryCount = 0,
}) async {
  IosLiquidGlassPlatform.debugAvailableOverride = available;
  addTearDown(() {
    IosLiquidGlassPlatform.debugAvailableOverride = null;
  });
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(400, _height);
  tester.view.viewPadding = const FakeViewPadding(bottom: _inset);
  tester.view.padding = const FakeViewPadding(bottom: _inset);
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({
    if (optedOut) 'app.settings.ios_liquid_glass': '{"enabled":false}',
    SettingsService.onboardingKey: OnboardingPreferences.completedCurrent
        .encode(),
    'app.settings.app_features': '{"todos":true}',
    'app.settings.theme_mode': 'light',
    'app.settings.home_bar_style': ?HomeBarSettings(
      current: HomeBarStyle(
        fabPlacement: inline
            ? HomeBarFabPlacement.inline
            : HomeBarFabPlacement.above,
      ),
      behavior: behavior,
    ).encode(),
  });
  final database = AppDatabase.forTesting(NativeDatabase.memory());
  addTearDown(database.close);
  final settings = await SettingsService.create();
  await tester.runAsync(() async {
    if (seedTodo) {
      await database.createTodo(
        TodoInput(title: 'Pick me', dueDate: DateTime.now()),
      );
    }
    for (var i = 0; i < diaryCount; i++) {
      await database.createDiary(
        title: 'Diary $i',
        contentDocJson: '[{"insert":"content $i\\n"}]',
        contentText: 'content $i',
        metadataJson: '{}',
      );
    }
  });
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(database),
        settingsServiceProvider.overrideWith((ref) async => settings),
        todoNotificationGatewayProvider.overrideWithValue(null),
      ],
      child: const NodeDiaryApp(),
    ),
  );
  await tester.pump(const Duration(milliseconds: 1500));
  await tester.pumpAndSettle();
  return settings;
}

class _NativeBridge {
  _NativeBridge(WidgetTester tester)
    : messenger = tester.binding.defaultBinaryMessenger {
    messenger.setMockMethodCallHandler(SystemChannels.platform_views, (
      call,
    ) async {
      if (call.method == 'create') {
        final arguments = call.arguments as Map;
        final type = arguments['viewType'];
        if (type == glassIslandType) return null;
        if (type == glassButtonsType) {
          buttonGroups.add(TestIosPlatformView(messenger, arguments));
          return null;
        }
        expect(type, anyOf(_viewType, _fabViewType, _blurViewType));
        final view = TestIosPlatformView(messenger, arguments);
        if (type == _blurViewType) {
          blur = view;
        } else if (type == _fabViewType) {
          fab = view;
        } else {
          creations++;
          bar = view;
        }
      }
      return null;
    });
  }

  final TestDefaultBinaryMessenger messenger;
  final buttonGroups = <TestIosPlatformView>[];
  late TestIosPlatformView bar;
  late TestIosPlatformView fab;
  late TestIosPlatformView blur;
  Map<String, Object?> get initial => bar.initial;
  Map<String, Object?> get state => bar.state;
  List<Map<String, Object?>> get updates => bar.updates;
  int creations = 0;

  List<Object?> get ids => [
    for (final row in state['items'] as List) row['id'],
  ];
  Map? get action => state['inlineAction'] as Map?;

  Future<void> tapTab(int index, String id) =>
      send('onTabTapped', {'index': index, 'id': id});

  Future<void> send(String method, [Object? arguments]) =>
      bar.send(method, arguments);
}
