import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/diaries/providers/diary_preview_style_provider.dart';
import 'package:node_diary/ui/lan_sync/controllers/lan_sync_pairing_auth_gate.dart';
import 'package:node_diary/ui/lan_sync/models/lan_sync_platform.dart';
import 'package:node_diary/ui/lan_sync/models/lan_sync_session_view.dart';
import 'package:node_diary/ui/lan_sync/models/lan_sync_view_state.dart';
import 'package:node_diary/ui/lan_sync/pages/lan_sync_page.dart';
import 'package:node_diary/ui/lan_sync/providers/lan_sync_providers.dart';

import '../../support/expressive_test_theme.dart';
import '../../support/fake_lan_sync_controller.dart';

/// 测试里固定的“现在”。
final DateTime lanSyncTestNow = DateTime(2026, 10, 29, 12);

const LanSyncLocalDeviceView lanSyncTestLocal = LanSyncLocalDeviceView(
  name: 'Pixel 9',
  platform: LanSyncPlatform.android,
  addresses: <String>['192.168.1.23'],
  port: 24562,
);

LanSyncPeerView lanSyncTestPeer({
  String id = 'peer-1',
  String name = 'ThinkPad',
  bool online = true,
  bool lastAddressKnown = false,
  DateTime? lastSyncAt,
  bool needsAttention = false,
  LanSyncSessionView? session,
  String? alias,
  bool autoSync = true,
  List<LanSyncHistoryEntryView> history = const <LanSyncHistoryEntryView>[],
}) {
  return LanSyncPeerView(
    deviceId: id,
    name: name,
    platform: LanSyncPlatform.linux,
    pairedAt: DateTime(2026, 10, 1),
    online: online,
    address: online || lastAddressKnown ? '192.168.1.40' : null,
    lastAddressKnown: lastAddressKnown,
    lastSyncAt: lastSyncAt,
    needsAttention: needsAttention,
    session: session,
    alias: alias,
    autoSync: autoSync,
    history: history,
  );
}

const LanSyncNearbyView lanSyncTestNearby = LanSyncNearbyView(
  deviceId: 'near-1',
  name: 'Office PC',
  platform: LanSyncPlatform.windows,
  address: '192.168.1.50',
);

/// 不需要验证身份的验证门（平台按不支持处理）。
final LanSyncPairingAuthGate lanSyncNoAuthGate = LanSyncPairingAuthGate(
  isAvailable: () async => false,
  verify: (_, _) async => false,
  loadAppLockEnabled: () async => false,
  loadNotebooks: () async => const [],
  canLockOnThisDevice: () async => false,
);

/// 挂上同步页。[reduceMotion] 默认开：雷达与“正在寻找…”不循环，
/// pumpAndSettle 可以收尾；测雷达播放的用例单独关掉。[openDiary] 替换打开
/// 日记的入口（默认经 `openDiaryPage`，会打开真实数据库），测冲突副本的用例
/// 传入记录调用的桩。
Future<void> pumpLanSyncPage(
  WidgetTester tester,
  FakeLanSyncController controller, {
  Brightness brightness = Brightness.light,
  double width = 390,
  double height = 844,
  bool reduceMotion = true,
  bool settle = true,
  LanSyncPairingAuthGate? authGate,
  LanSyncOpenDiary? openDiary,
  LanSyncOpenDraft? openDraft,
}) async {
  tester.view.physicalSize = Size(width, height);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        lanSyncControllerProvider.overrideWithValue(controller),
        lanSyncPairingAuthGateProvider.overrideWithValue(
          authGate ?? lanSyncNoAuthGate,
        ),
        appThemeSeedColorProvider.overrideWithValue(const Color(0xff1e6586)),
        if (openDiary != null)
          lanSyncOpenDiaryProvider.overrideWithValue(openDiary),
        if (openDraft != null)
          lanSyncOpenDraftProvider.overrideWithValue(openDraft),
      ],
      child: MaterialApp(
        theme: expressiveTestTheme(brightness),
        locale: const Locale('zh'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (BuildContext context, Widget? child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(disableAnimations: reduceMotion),
          child: child!,
        ),
        home: LanSyncPage(clock: () => lanSyncTestNow),
      ),
    ),
  );
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
  }
}
