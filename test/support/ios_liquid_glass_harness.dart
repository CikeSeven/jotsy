// 模拟引擎的平台视图创建及实例通道：从实际编码的首帧参数开始，按增量合并
// updateState；测试经同一实例的入站通道模拟 UIKit 回调，不直接调用业务闭包。
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/services/ios_liquid_glass_platform.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/app_surface/models/app_glass_style.dart';
import 'package:node_diary/ui/app_surface/widgets/app_glass_scope.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'expressive_test_theme.dart';

const glassIslandType = 'jotsy/ios_liquid_glass_island';
const glassButtonsType = 'jotsy/ios_liquid_glass_buttons';

Finder topBarGlassGroup({required bool leading}) => find.byWidgetPredicate((
  widget,
) {
  if (widget is! UiKitView || widget.viewType != glassButtonsType) return false;
  final items = (widget.creationParams! as Map)['items'] as List;
  final firstId = (items.first as Map)['id'];
  return leading == (firstId == 'back' || firstId == 'cancel');
});

/// 区分 UIKit 的合成矩形与真正可见的胶囊，外沿留白不能算进布局和点击区域。
Rect topBarGlassRect(WidgetTester tester, Finder native) {
  final params = tester.widget<UiKitView>(native).creationParams! as Map;
  final outset = params['topBarOutset'] as double;
  expect(outset, greaterThan(0));
  return tester.getRect(native).deflate(outset);
}

class TestIosPlatformView {
  TestIosPlatformView(this.messenger, Map arguments)
    : channel = MethodChannel("${arguments['viewType']}_${arguments['id']}") {
    initial =
        (const StandardMessageCodec().decodeMessage(
                  ByteData.sublistView(arguments['params'] as Uint8List),
                )
                as Map)
            .cast<String, Object?>();
    state = Map.of(initial);
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'updateState');
      final patch = (call.arguments as Map).cast<String, Object?>();
      updates.add(patch);
      state.addAll(patch);
      return null;
    });
  }

  final TestDefaultBinaryMessenger messenger;
  final MethodChannel channel;
  late final Map<String, Object?> initial;
  late final Map<String, Object?> state;
  final updates = <Map<String, Object?>>[];

  List<Map> get items => (state['items'] as List).cast<Map>();
  bool get isToolbar => state['toolbar'] == true;
  Map item(String id) => items.singleWhere((item) => item['id'] == id);

  Map<String, Object?> actionEvent(String id) => {
    'id': id,
    'activation': [
      for (final item in items)
        if (item['id'] == id) item['activation'],
    ].firstOrNull,
  };

  Future<void> send(String method, [Object? arguments]) async {
    if (method == 'onAction' && arguments is String && !isToolbar) {
      arguments = actionEvent(arguments);
    }
    await messenger.handlePlatformMessage(
      channel.name,
      const StandardMethodCodec().encodeMethodCall(
        MethodCall(method, arguments),
      ),
      null,
    );
  }
}

class GlassIslandHarness {
  final backgrounds = <Map<String, Object?>>[];
  final buttons = <TestIosPlatformView>[];

  void install() {
    SharedPreferences.setMockInitialValues({});
    IosLiquidGlassPlatform.debugAvailableOverride = true;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform_views, (
      call,
    ) async {
      if (call.method == 'create') {
        final args = call.arguments as Map;
        final type = args['viewType'];
        expect(type, anyOf(glassIslandType, glassButtonsType));
        final view = TestIosPlatformView(messenger, args);
        if (type == glassButtonsType) {
          buttons.add(view);
        } else {
          backgrounds.add(view.initial);
        }
      }
      return null;
    });
  }
}

Future<void> pumpGlassIsland(
  WidgetTester tester,
  Widget child, {
  Brightness brightness = Brightness.light,
  AppGlassStyle style = AppGlassStyle.defaults,
  bool highContrast = false,
  bool withScope = true,
}) async {
  final app = MaterialApp(
    theme: expressiveTestTheme(brightness),
    locale: const Locale('en'),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: MediaQuery(
      data: MediaQueryData(highContrast: highContrast),
      child: AppGlassScope(
        style: style,
        child: Scaffold(body: Center(child: child)),
      ),
    ),
  );
  await tester.pumpWidget(withScope ? ProviderScope(child: app) : app);
  await tester.pumpAndSettle();
}
