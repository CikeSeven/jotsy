import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/app/app_lock_layer.dart';
import 'package:node_diary/core/services/app_service.dart';
import 'package:node_diary/core/services/app_update_service.dart';
import 'package:node_diary/core/services/settings_service.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/settings/controllers/app_update_auto_check.dart';
import 'package:node_diary/ui/settings/controllers/app_update_controller.dart';
import 'package:node_diary/ui/settings/pages/app_update_page.dart';
import 'package:node_diary/ui/settings/widgets/app_update_auto_check_host.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/fake_app_update_service.dart';

/// 与首页相同的接法：在页面树里挂载 [AppUpdateAutoCheckHost]。
class _Home extends StatelessWidget {
  const _Home({this.onOpenChild, this.onOpenUpdatePage});

  final VoidCallback? onOpenChild;
  final VoidCallback? onOpenUpdatePage;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: <Widget>[
          Column(
            children: <Widget>[
              const Text('home'),
              if (onOpenChild != null)
                TextButton(onPressed: onOpenChild, child: const Text('child')),
              if (onOpenUpdatePage != null)
                TextButton(
                  onPressed: onOpenUpdatePage,
                  child: const Text('open_update'),
                ),
            ],
          ),
          const AppUpdateAutoCheckHost(),
        ],
      ),
    );
  }
}

void main() {
  late FakeAppUpdateService service;
  late DateTime now;

  setUp(() {
    now = DateTime(2026, 10, 20, 9);
    service = FakeAppUpdateService()
      ..outcome = AppUpdateCheckOutcome(fakeRelease(), AppUpdateSource.direct);
  });

  Future<void> pumpHome(
    WidgetTester tester, {
    Map<String, Object> prefs = const <String, Object>{},
    ValueNotifier<bool>? locked,
    GlobalKey<NavigatorState>? navigatorKey,
  }) async {
    SharedPreferences.setMockInitialValues(prefs);
    final settings = (await tester.runAsync(SettingsService.create))!;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsServiceProvider.overrideWith((ref) async => settings),
          appUpdateServiceProvider.overrideWithValue(service),
          appUpdateClockProvider.overrideWithValue(() => now),
        ],
        child: MaterialApp(
          navigatorKey: navigatorKey,
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (BuildContext context, Widget? child) {
            if (locked == null) return child!;
            return ValueListenableBuilder<bool>(
              valueListenable: locked,
              builder: (BuildContext context, bool isLocked, Widget? body) =>
                  AppLockLayer(
                    locked: isLocked,
                    overlayBuilder: (_) => const Text('locked_overlay'),
                    child: body!,
                  ),
              child: child,
            );
          },
          home: Builder(
            builder: (BuildContext context) => _Home(
              onOpenChild: () => Navigator.of(context).push<void>(
                MaterialPageRoute<void>(
                  builder: (_) => Scaffold(
                    body: TextButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('close_child'),
                    ),
                  ),
                ),
              ),
              onOpenUpdatePage: () => Navigator.of(context).push<void>(
                MaterialPageRoute<void>(builder: (_) => const AppUpdatePage()),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// 按系统的顺序切到后台再回到前台（生命周期只允许相邻状态切换）。
  void background(WidgetTester tester) {
    for (final state in const <AppLifecycleState>[
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
  }

  void foreground(WidgetTester tester) {
    for (final state in const <AppLifecycleState>[
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
  }

  testWidgets(
    'checks on cold start even within interval, then honours interval on resume',
    (tester) async {
      await pumpHome(
        tester,
        prefs: <String, Object>{
          'app.update.preferences': AppUpdatePreferences(
            lastCheckedAt: now.subtract(const Duration(minutes: 5)),
          ).encode(),
        },
      );
      await tester.pump(const Duration(seconds: 1));
      expect(service.fetchCount, 0, reason: 'waits for the launch delay');

      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(service.fetchCount, 1);
      expect(find.text('立即更新'), findsOneWidget);
      await tester.tap(find.text('以后再说'));
      await tester.pumpAndSettle();

      // 不到 30 分钟回到前台：不请求。
      now = now.add(const Duration(minutes: 15));
      background(tester);
      foreground(tester);
      await tester.pump(AppUpdateAutoChecker.resumeDelay);
      await tester.pumpAndSettle();
      expect(service.fetchCount, 1);

      // 满 30 分钟回到前台：再检查，但同一版本不再弹出。
      now = now.add(const Duration(minutes: 20));
      background(tester);
      foreground(tester);
      await tester.pump(AppUpdateAutoChecker.resumeDelay);
      await tester.pumpAndSettle();
      expect(service.fetchCount, 2);
      expect(find.text('立即更新'), findsNothing);
    },
  );

  testWidgets('retries automatically when the initial silent check fails', (
    tester,
  ) async {
    service.outcome = null;
    await pumpHome(tester);

    await tester.pump(AppUpdateAutoChecker.launchDelay);
    await tester.pump();
    expect(service.fetchCount, 1);
    expect(find.text('立即更新'), findsNothing);

    // 网络恢复后，按首次退避延迟自动重试并弹出提示。
    service.outcome = AppUpdateCheckOutcome(
      fakeRelease(),
      AppUpdateSource.direct,
    );
    await tester.pump(AppUpdateAutoChecker.retryDelays.first);
    await tester.pumpAndSettle();
    expect(service.fetchCount, 2);
    expect(find.text('立即更新'), findsOneWidget);
  });

  testWidgets(
    'cancels in-flight silent check in background and rechecks on resume',
    (tester) async {
      service.fetchGate = Completer<void>();
      await pumpHome(tester);

      await tester.pump(AppUpdateAutoChecker.launchDelay);
      await tester.pump();
      expect(service.fetchCount, 1);

      // 请求挂起时切到后台：取消挂起连接，回前台后立刻补查。
      background(tester);
      await tester.pump();

      service.fetchGate = null;
      foreground(tester);
      await tester.pump(AppUpdateAutoChecker.resumeDelay);
      await tester.pumpAndSettle();
      expect(service.fetchCount, 2);
      expect(find.text('立即更新'), findsOneWidget);
    },
  );

  testWidgets(
    'defers the prompt while away from home and shows it upon returning',
    (tester) async {
      await pumpHome(tester);

      // 启动后立即进入二级页（例如看日记）。
      await tester.tap(find.text('child'));
      await tester.pumpAndSettle();

      // 后台自动检查完成，但因为不在首页不打断用户。
      await tester.pump(AppUpdateAutoChecker.launchDelay);
      await tester.pumpAndSettle();
      expect(service.fetchCount, 1);
      expect(find.text('立即更新'), findsNothing);

      // 返回首页后自动补弹提示面板，不会丢失。
      await tester.tap(find.text('close_child'));
      await tester.pumpAndSettle();
      expect(find.text('立即更新'), findsOneWidget);
    },
  );

  testWidgets(
    'does not re-prompt on return after viewing the update in AppUpdatePage',
    (tester) async {
      final navKey = GlobalKey<NavigatorState>();
      await pumpHome(tester, navigatorKey: navKey);

      await tester.tap(find.text('child'));
      await tester.pumpAndSettle();
      await tester.pump(AppUpdateAutoChecker.launchDelay);
      await tester.pumpAndSettle();
      expect(service.fetchCount, 1);

      // 在二级页期间用户自己进入了软件更新页并查看了该新版本。
      navKey.currentState!.push<void>(
        MaterialPageRoute<void>(builder: (_) => const AppUpdatePage()),
      );
      await tester.pumpAndSettle();
      expect(find.text('发现新版本 v0.6.1'), findsOneWidget);

      // 一路退回首页：不再重复弹出自动更新提示面板。
      navKey.currentState!.popUntil((route) => route.isFirst);
      await tester.pumpAndSettle();
      expect(find.text('立即更新'), findsNothing);
    },
  );

  testWidgets('waits for app lock to unlock before showing the update sheet', (
    tester,
  ) async {
    final locked = ValueNotifier<bool>(true);
    addTearDown(locked.dispose);
    await pumpHome(tester, locked: locked);

    await tester.pump(AppUpdateAutoChecker.launchDelay);
    await tester.pumpAndSettle();
    expect(service.fetchCount, 1);
    expect(find.text('立即更新'), findsNothing);

    locked.value = false;
    await tester.pumpAndSettle();
    expect(find.text('立即更新'), findsOneWidget);
  });

  testWidgets('does not check while the app is in the background', (
    tester,
  ) async {
    await pumpHome(tester);
    background(tester);
    await tester.pump(const Duration(seconds: 10));
    expect(service.fetchCount, 0);

    foreground(tester);
    await tester.pump(AppUpdateAutoChecker.resumeDelay);
    await tester.pumpAndSettle();
    expect(service.fetchCount, 1);
  });

  testWidgets('rechecks periodically while staying in the foreground', (
    tester,
  ) async {
    service.outcome = AppUpdateCheckOutcome(
      fakeRelease(version: '0.6.0+17'),
      AppUpdateSource.direct,
    );
    await pumpHome(tester);
    await tester.pump(AppUpdateAutoChecker.launchDelay);
    await tester.pumpAndSettle();
    expect(service.fetchCount, 1);
    expect(find.text('立即更新'), findsNothing);

    // 停留在前台超过间隔后，新版本发布会自动检出并弹出。
    service.outcome = AppUpdateCheckOutcome(
      fakeRelease(version: '0.6.1+18'),
      AppUpdateSource.direct,
    );
    now = now.add(AppUpdateAutoChecker.foregroundInterval);
    await tester.pump(AppUpdateAutoChecker.foregroundInterval);
    await tester.pumpAndSettle();
    expect(service.fetchCount, 2);
    expect(find.text('立即更新'), findsOneWidget);
  });

  testWidgets(
    'desktop prompts with a browser download that opens the package',
    (tester) async {
      final launched = <String>[];
      const channel = MethodChannel('plugins.flutter.io/url_launcher');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'launch') {
          launched.add((call.arguments as Map)['url'] as String);
        }
        return true;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      service
        ..supportsInAppInstall = false
        ..abis = const <String>[]
        ..outcome = AppUpdateCheckOutcome(
          fakeRelease(desktop: true),
          AppUpdateSource.direct,
        );

      await pumpHome(tester);
      await tester.pump(AppUpdateAutoChecker.launchDelay);
      await tester.pumpAndSettle();
      expect(service.fetchCount, 1);
      expect(find.text('立即更新'), findsNothing);
      await tester.tap(find.text('前往下载'));
      await tester.pumpAndSettle();

      expect(launched, <String>[
        'https://github.com/CikeSeven/jotsy/releases/download/v0.6.1/'
            'jotsy-v0.6.1-linux-x64.tar.gz',
      ]);
      // 不进入更新页。
      expect(find.text('home'), findsOneWidget);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.linux),
  );
}
