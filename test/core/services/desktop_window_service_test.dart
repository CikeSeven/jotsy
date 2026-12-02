import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/services/app_platform.dart';
import 'package:node_diary/core/services/desktop_window_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final calls = <MethodCall>[];

  void setHandler(Future<Object?>? Function(MethodCall call)? handler) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(DesktopWindowService.channel, handler);
  }

  setUp(() {
    calls.clear();
    DesktopWindowService.debugReset();
    DesktopWindowService.debugIsDesktopHostOverride = true;
    setHandler((MethodCall call) async {
      calls.add(call);
      return null;
    });
  });

  tearDown(() {
    setHandler(null);
    DesktopWindowService.debugReset();
    debugDefaultTargetPlatformOverride = null;
  });

  test(
    'deduplicates fullscreen toggles on Windows, Linux, and macOS',
    () async {
      for (final platform in const <TargetPlatform>[
        TargetPlatform.windows,
        TargetPlatform.linux,
        TargetPlatform.macOS,
      ]) {
        DesktopWindowService.debugReset();
        DesktopWindowService.debugIsDesktopHostOverride = true;
        calls.clear();
        debugDefaultTargetPlatformOverride = platform;

        expect(AppPlatform.supportsDesktopFullScreen, isTrue);
        await DesktopWindowService.setFullScreen(true);
        await DesktopWindowService.setFullScreen(true);
        await DesktopWindowService.setFullScreen(false);
        await DesktopWindowService.setFullScreen(false);

        expect(calls.map((MethodCall c) => c.method), <String>[
          'setFullScreen',
          'setFullScreen',
        ]);
        expect(calls.map((MethodCall c) => c.arguments), <Object?>[
          <String, Object>{'enabled': true},
          <String, Object>{'enabled': false},
        ]);
        expect(DesktopWindowService.isFullScreen, isFalse);
      }
    },
  );

  test('ignores mobile platforms and non-desktop hosts', () async {
    for (final platform in const <TargetPlatform>[
      TargetPlatform.android,
      TargetPlatform.iOS,
    ]) {
      debugDefaultTargetPlatformOverride = platform;
      expect(AppPlatform.supportsDesktopFullScreen, isFalse);
      await DesktopWindowService.setFullScreen(true);
    }
    expect(calls, isEmpty);

    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    DesktopWindowService.debugIsDesktopHostOverride = false;
    await DesktopWindowService.setFullScreen(true);
    expect(calls, isEmpty);
    expect(DesktopWindowService.isFullScreen, isFalse);
  });

  test('swallows MissingPluginException cleanly', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    setHandler(null);

    await expectLater(DesktopWindowService.setFullScreen(true), completes);
    expect(DesktopWindowService.isFullScreen, isTrue);
  });

  test(
    'rolls back cached state on PlatformException unless superseded',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;

      var shouldFail = true;
      setHandler((MethodCall call) async {
        calls.add(call);
        if (shouldFail) {
          throw PlatformException(code: 'FAILED');
        }
        return null;
      });

      await DesktopWindowService.setFullScreen(true);
      expect(DesktopWindowService.isFullScreen, isFalse);

      // Retry succeeds once platform stops failing.
      shouldFail = false;
      await DesktopWindowService.setFullScreen(true);
      expect(DesktopWindowService.isFullScreen, isTrue);
      expect(calls, hasLength(2));

      // If an older failing exit finishes after a newer enter request, keep the
      // newer state intact.
      final firstCompleter = Completer<void>();
      setHandler((MethodCall call) async {
        calls.add(call);
        final enabled = (call.arguments as Map<Object?, Object?>)['enabled'];
        if (enabled == false) {
          await firstCompleter.future;
          throw PlatformException(code: 'LATE_FAIL');
        }
        return null;
      });

      final exitFuture = DesktopWindowService.setFullScreen(false);
      final reenterFuture = DesktopWindowService.setFullScreen(true);
      firstCompleter.complete();
      await Future.wait<void>(<Future<void>>[exitFuture, reenterFuture]);
      expect(DesktopWindowService.isFullScreen, isTrue);
    },
  );
}
