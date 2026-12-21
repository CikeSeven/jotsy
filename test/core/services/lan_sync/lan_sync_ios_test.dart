import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/services/lan_sync/lan_sync_service.dart';

import 'lan_sync_e2e_harness.dart';
import 'lan_sync_fake_timers.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late E2eDevice phone;
  late FakeTimers timers;

  setUp(() async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    timers = FakeTimers();
    phone = await E2eDevice.create(
      'phone',
      timers,
      attach: false,
      autoSync: true,
    );
    addTearDown(phone.dispose);
  });

  Future<E2eDevice> openBoth() async {
    phone.service.attachPage();
    await waitUntil(() => phone.port != null);
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final other = await E2eDevice.create('other', timers);
    addTearDown(other.dispose);
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    return other;
  }

  test('未配对且未进页面不取地址、不监听、不出站，离页关闭监听并撤码', () async {
    final service = phone.service;
    var attempts = 0;
    phone.customConnect = (_, _, _) async {
      attempts++;
      throw const SocketException('denied');
    };
    await service.connectManual('127.0.0.1', 24562);
    expect(phone.addressReads, 0);
    expect(phone.binds, 0);
    expect(attempts, 0);
    service.attachPage();
    await waitUntil(() => phone.port != null);
    expect(service.issueQrTicket(), isNotNull);
    await service.connectManual('127.0.0.1', 24562);
    final failed = (await phone.event<LanSyncPairingStarted>()).pairing;
    expect((await failed.finished).failure, LanSyncFailure.unreachable);
    expect(attempts, 1);
    service.detachPage();
    await waitUntil(() => phone.port == null);
    expect(service.qrTicket.value, isNull);
    expect(phone.discoveryCreations, 0);
    expect(phone.keepAliveCalls, isEmpty);
  });

  test('手动输入地址走核对码，配对后可在前台用上次地址同步，后台不保活', () async {
    final other = await openBoth();
    final service = phone.service;
    await service.connectManual('127.0.0.1', other.port!);
    final outgoing = (await phone.event<LanSyncPairingStarted>()).pairing;
    final incoming = (await other.event<LanSyncPairingStarted>()).pairing;
    await waitForPairing(outgoing, LanSyncPairingStatus.awaitingUser);
    expect(incoming.state.value.code, outgoing.state.value.code);
    await outgoing.respond(true);
    await incoming.respond(true);
    expect((await outgoing.finished).status, LanSyncPairingStatus.succeeded);
    expect((await incoming.finished).status, LanSyncPairingStatus.succeeded);
    service.detachPage();
    await service.setBackgroundSync(true);
    await service.setDiscoverable(true);
    expect(service.state.value.local.discoverable, isFalse);
    expect(service.state.value.backgroundSync, isFalse);
    expect(service.state.value.autoSync, isFalse);
    expect(phone.peerState(other)!.device.lastPort, other.port);
    expect((await service.syncNow(other.id))!.failure, isNull);
    service.setForeground(false);
    await waitUntil(() => phone.port == null);
    expect(await service.syncNow(other.id), isNull);
    service.setForeground(true);
    await waitUntil(() => phone.port != null);
    expect((await service.syncNow(other.id))!.failure, isNull);
    expect(phone.keepAliveCalls, isEmpty);
    expect(phone.discoveryCreations, 0);
  });

  test('展示码供 Android 配对，退后台立即作废，恢复后无发现', () async {
    final other = await openBoth();
    final service = phone.service;
    final stale = service.issueQrTicket()!;
    service.setForeground(false);
    expect(service.qrTicket.value, isNull);
    await waitUntil(() => phone.port == null);
    service.setForeground(true);
    await waitUntil(() => phone.port != null);
    final ticket = service.issueQrTicket()!;
    expect(ticket.payload, isNot(stale.payload));
    expect(other.service.connectQr(ticket.payload), isTrue);
    final pairing = (await other.event<LanSyncPairingStarted>()).pairing;
    expect((await pairing.finished).status, LanSyncPairingStatus.succeeded);
    await waitUntil(() => phone.peerState(other) != null);
    expect(phone.discoveryCreations, 0);
  });

  test('等待核对码确认时退后台取消配对，不保存设备', () async {
    final other = await openBoth();
    await phone.service.connectManual('127.0.0.1', other.port!);
    final outgoing = (await phone.event<LanSyncPairingStarted>()).pairing;
    await waitForPairing(outgoing, LanSyncPairingStatus.awaitingUser);
    phone.service.setForeground(false);
    expect((await outgoing.finished).failure, LanSyncFailure.cancelled);
    await waitUntil(() => phone.port == null);
    expect(phone.service.state.value.peers, isEmpty);
    expect(other.service.state.value.peers, isEmpty);
  });

  test('快速退后台再返回时丢弃旧连接结果，不弹迟到的配对面板', () async {
    final other = await openBoth();
    final pending = Completer<Socket>();
    phone.customConnect = (_, _, _) => pending.future;
    final work = phone.service.connectManual('127.0.0.1', other.port!);
    phone.service.setForeground(false);
    phone.service.setForeground(true);
    pending.completeError(const SocketException('denied'));
    await work;
    expect(phone.events.whereType<LanSyncPairingStarted>(), isEmpty);
  });
}
