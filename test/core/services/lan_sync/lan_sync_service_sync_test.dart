import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/material.dart' show ThemeMode;
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/services/app_features.dart';
import 'package:node_diary/core/services/editing_session_registry.dart';
import 'package:node_diary/core/services/lan_sync/lan_sync_handshake.dart';
import 'package:node_diary/core/services/lan_sync/lan_sync_service.dart';
import 'package:node_diary/core/services/lan_sync/lan_sync_session.dart';
import 'package:node_diary/core/services/lan_sync/sync/sync_apply.dart';
import 'package:node_diary/core/services/lan_sync/sync/sync_local_state.dart';
import 'package:node_diary/core/services/lan_sync/sync/sync_media.dart';
import 'package:node_diary/core/services/lan_sync/sync/sync_media_index.dart';
import 'package:node_diary/core/services/lan_sync/sync/sync_model.dart';
import 'package:node_diary/core/services/lan_sync/sync/sync_plan.dart';
import 'package:node_diary/core/services/settings_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'lan_sync_e2e_harness.dart';
import 'lan_sync_fake_timers.dart';
import 'lan_sync_session_harness.dart';

/// 两到三个真实服务在回环上同步（真实握手、信道、规划与写入）：首次同步与
/// 以哪边为准、分面合并与冲突副本、删除传播与删除保护、三台传递、只传缺的
/// 媒体、中途断线后重试、设置、编辑中、覆盖恢复。
void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late FakeTimers timers;
  final devices = <E2eDevice>[];

  Future<E2eDevice> device(String name, {SettingsService? settings}) async {
    final created = await E2eDevice.create(name, timers, settings: settings);
    devices.add(created);
    return created;
  }

  Future<(E2eDevice, E2eDevice)> pairedPair() async {
    final a = await device('alpha');
    final b = await device('beta');
    await pairDevices(a, b);
    return (a, b);
  }

  Future<LanSyncSessionResult> sync(E2eDevice from, E2eDevice to) async {
    final result = await from.service.syncNow(to.id);
    expect(result, isNotNull);
    return result!;
  }

  Future<void> expectConverged(E2eDevice x, E2eDevice y) async {
    expect(await x.data.canonical(), await y.data.canonical());
    final again = await sync(x, y);
    expect(again.failure, isNull);
    expect(again.received.isEmpty && again.sent.isEmpty, isTrue);
  }

  setUp(() {
    EditingSessionRegistry.instance.debugReset();
    timers = FakeTimers();
  });

  tearDown(() async {
    for (final d in devices.reversed) {
      await d.dispose();
    }
    devices.clear();
  });

  test('首次同步：以哪边为准（保留两份），记录首次同步', () async {
    final (a, b) = await pairedPair();
    await seedDiary(a.data.db, 'a1', title: 'A1');
    await seedDiary(b.data.db, 'b1', title: 'B1');
    await seedDiary(a.data.db, 'same', title: 'mine', updated: 1700000500);
    await seedDiary(b.data.db, 'same', title: 'theirs', updated: 1700000400);
    a.answerWith();
    final result = await sync(a, b);
    expect(result.failure, isNull);
    final asked = await a.event<LanSyncConfirmationRequested>();
    expect((asked.request as LanSyncSideChoiceRequest).conflicts, 1);
    expect(result.conflictCopies, hasLength(1));
    expect(result.conflictCopies.single.title, contains('(copy · beta)'));
    final ended = await a.event<LanSyncSessionEnded>();
    expect(ended.firstSync, isTrue);
    final history = a.peerState(b)!.history.single;
    expect(history.firstSync, isTrue);
    expect(history.conflictCopies, 1);
    expect(history.receivedDiaries, result.received.diaries);
    // 响应方的记账与发起方的 syncNow 返回没有先后：等它记下这一次。
    await waitUntil(() => b.peerState(a)!.history.isNotEmpty);
    expect(b.peerState(a)!.history, hasLength(1));
    expect(b.peerState(a)!.device.lastSyncAt, isNotNull);
    await expectConverged(a, b);
    expect(a.peerState(b)!.history.first.firstSync, isFalse);
  });

  test('两边改了不同的分面合并；同一篇都改了正文得到一份冲突副本', () async {
    final (a, b) = await pairedPair();
    await seedDiary(a.data.db, 'x', title: 'X');
    await seedDiary(a.data.db, 'y', title: 'Y');
    await sync(a, b);
    await a.data.db.customStatement(
      "UPDATE diaries SET is_pinned = 1 WHERE diary_id = 'x'",
    );
    await setTitle(b.data.db, 'x', 'X by B', updated: 1800000000);
    await sync(b, a);
    final x = await (a.data.db.select(
      a.data.db.diaries,
    )..where((t) => t.diaryId.equals('x'))).getSingle();
    expect(x.isPinned, isTrue);
    expect(x.title, 'X by B');

    await setTitle(a.data.db, 'y', 'Y from A', updated: 1800000100);
    await setTitle(b.data.db, 'y', 'Y from B', updated: 1800000200);
    final result = await sync(a, b);
    expect(result.conflictCopies, hasLength(1));
    // 败方是发起方本机：后缀写本机的设备名。
    expect(result.conflictCopies.single.title, 'Y from A (copy · alpha)');
    expect(await diaryIds(a.data), hasLength(3));
    await expectConverged(a, b);
  });

  test('清空回收站：删除传播；超过阈值时删除保护先问', () async {
    final (a, b) = await pairedPair();
    for (var i = 0; i < 26; i++) {
      await seedDiary(a.data.db, 'bulk-$i', title: 'bulk $i');
    }
    await sync(a, b);
    await b.data.db.hardDeleteDiary('bulk-0');
    var result = await sync(a, b);
    expect(result.received.deleted, 1);
    expect(await diaryIds(a.data), hasLength(25));

    for (var i = 1; i < 26; i++) {
      await b.data.db.hardDeleteDiary('bulk-$i');
    }
    a.answerWith();
    result = await sync(a, b);
    final asked = await a.event<LanSyncConfirmationRequested>(
      (e) => e.request is LanSyncDeletionGuardRequest,
    );
    final guard = asked.request as LanSyncDeletionGuardRequest;
    expect(guard.count, 25);
    expect(guard.onLocalSide, isTrue);
    expect(result.received.deleted, 25);
    expect(await diaryIds(a.data), isEmpty);
    await expectConverged(a, b);
  });

  test('三台设备：A 的改动经 B 传到 C，C 的改动再经 B 回到 A', () async {
    final a = await device('alpha');
    final b = await device('beta');
    final c = await device('gamma');
    await pairDevices(a, b);
    await pairDevices(b, c);
    await seedDiary(a.data.db, 'from-a', title: 'hello');
    await sync(a, b);
    await sync(b, c);
    expect(await diaryIds(c.data), {'from-a'});
    await setTitle(c.data.db, 'from-a', 'edited on C', updated: 1800000000);
    await sync(c, b);
    await sync(a, b);
    expect(await a.data.canonical(), await c.data.canonical());
    final row = await a.data.db.select(a.data.db.diaries).getSingle();
    expect(row.title, 'edited on C');
  });

  test('媒体：接收方已有同样内容的不传，之后只传新增的', () async {
    final (a, b) = await pairedPair();
    final p1 = await a.data.writeMedia('diary_images/m/p1.jpg', [1, 1, 1]);
    final p2 = await a.data.writeMedia('diary_images/m/p2.jpg', [2, 2, 2]);
    await b.data.writeMedia('diary_images/m/p2.jpg', [2, 2, 2]);
    await seedDiary(a.data.db, 'd1', content: docWithImage('one', p1));
    await seedDiary(a.data.db, 'd2', content: docWithImage('two', p2));
    var result = await sync(a, b);
    expect(result.transferredFiles, 1);
    expect(result.sent.mediaFiles, 1);
    final p3 = await a.data.writeMedia('diary_images/m/p3.jpg', [3, 3, 3]);
    await seedDiary(a.data.db, 'd3', content: docWithImage('three', p3));
    result = await sync(a, b);
    expect(result.transferredFiles, 1);
    expect(
      await File(b.data.mediaPath('diary_images/m/p3.jpg')).readAsBytes(),
      [3, 3, 3],
    );
    await expectConverged(a, b);
  });

  test('对方离线：按上次连上的地址照样同步', () async {
    final (a, b) = await pairedPair();
    await seedDiary(b.data.db, 'b1', title: 'B1');
    a.discovery.lose(b.id);
    expect(a.peerState(b)!.online, isFalse);
    final result = await sync(a, b);
    expect(result.failure, isNull);
    expect(await diaryIds(a.data), {'b1'});
  });

  test('连接被接下后立刻断开、对方一个字节都没发：按“连不上”结束', () async {
    final (a, b) = await pairedPair();
    final sink = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(sink.close);
    sink.listen((socket) => socket.destroy());
    a.redirectOutgoing = (sink.address.address, sink.port);
    final result = await sync(a, b);
    expect(result.failure, LanSyncFailure.unreachable);
  });

  test('传媒体时断线：两边都不写，暂存区清空，重试收敛', () async {
    final (a, b) = await pairedPair();
    final big = await a.data.writeMedia(
      'diary_images/m/big.bin',
      List<int>.generate(512 * 1024, (i) => Random(1).nextInt(256)),
    );
    await seedDiary(a.data.db, 'big', content: docWithImage('big', big));
    void kill() {
      if (a.peerState(b)?.session?.stage == LanSyncStage.transferring) {
        a.lastSocket?.destroy();
      }
    }

    a.service.state.addListener(kill);
    final result = await sync(a, b);
    a.service.state.removeListener(kill);
    expect(result.failure, LanSyncFailure.connectionLost);
    // 等响应方跑完 _finishSession（写完 history 并发出结束事件），只等 session == null 会与收尾记账竞态。
    await b.event<LanSyncSessionEnded>();
    expect(await diaryIds(b.data), isEmpty);
    expect(leftoverStaging(b.data), isEmpty);
    final retry = await sync(a, b);
    expect(retry.failure, isNull);
    await expectConverged(a, b);
  });

  test('响应方写入时断线：只有响应方写了，重试收敛', () async {
    final (a, b) = await pairedPair();
    await seedDiary(a.data.db, 'a1', title: 'A1');
    await seedDiary(b.data.db, 'b1', title: 'B1');
    void kill() {
      if (b.peerState(a)?.session?.stage == LanSyncStage.merging) {
        a.lastSocket?.destroy();
      }
    }

    b.service.state.addListener(kill);
    final result = await sync(a, b);
    expect(result.failure, LanSyncFailure.connectionLost);
    b.service.state.removeListener(kill);
    // 响应方在 session 置空后才写 history，必须等到结束事件后再断言 history 与发起重试。
    await b.event<LanSyncSessionEnded>();
    expect(await diaryIds(b.data), {'a1', 'b1'});
    expect(await diaryIds(a.data), {'a1'});
    expect(b.peerState(a)!.history.single.failure, isNotNull);
    await sync(a, b);
    await expectConverged(a, b);
  });

  test('设置：只有两边都开启“同步设置”才同步', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues(<String, Object>{});
    // 同一进程里两个 SettingsService 共用 SharedPreferences；themeMode 取自
    // 各自的通知器，可以在两边不同——用它验证设置是否参与。
    final settingsA = await SettingsService.create();
    final settingsB = await SettingsService.create();
    await settingsA.setThemeMode(ThemeMode.dark);
    expect(settingsB.themeModeNotifier.value, isNot(ThemeMode.dark));
    final a = await device('alpha', settings: settingsA);
    final b = await device('beta', settings: settingsB);
    await pairDevices(a, b);
    await a.service.setSyncSettings(true);
    var result = await sync(a, b);
    expect(result.settingsIncluded, isFalse);
    expect(
      settingsA.themeModeNotifier.value,
      isNot(settingsB.themeModeNotifier.value),
    );
    await b.service.setSyncSettings(true);
    result = await sync(a, b);
    expect(result.failure, isNull);
    expect(result.settingsIncluded, isTrue);
    expect(
      settingsA.themeModeNotifier.value,
      settingsB.themeModeNotifier.value,
    );
  });

  test('数据类功能开关不开“同步设置”也同步，而且只同步开启', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues(<String, Object>{});
    // 功能开关取自各自的通知器，两个 SettingsService 可以不同。
    final settingsA = await SettingsService.create();
    final settingsB = await SettingsService.create();
    await settingsA.setAppFeaturesRaw(
      AppFeatures.defaults.copyWith(comments: true, calendar: false).encode(),
    );
    final a = await device('alpha', settings: settingsA);
    final b = await device('beta', settings: settingsB);
    await pairDevices(a, b);
    var result = await sync(a, b);
    expect(result.failure, isNull);
    expect(result.settingsIncluded, isFalse);
    var featuresB = AppFeatures.decode(settingsB.appFeaturesRaw);
    expect(featuresB.comments, isTrue);
    expect(featuresB.calendar, isTrue, reason: '界面类开关随“同步设置”');

    // a 关掉留言：b 不跟着关，再同步也不来回改。
    await settingsA.setAppFeaturesRaw(
      AppFeatures.decode(
        settingsA.appFeaturesRaw,
      ).copyWith(comments: false).encode(),
    );
    result = await sync(a, b);
    expect(result.failure, isNull);
    expect(result.sent.isEmpty && result.received.isEmpty, isTrue);
    featuresB = AppFeatures.decode(settingsB.appFeaturesRaw);
    expect(featuresB.comments, isTrue);
    expect(AppFeatures.decode(settingsA.appFeaturesRaw).comments, isFalse);
    result = await sync(b, a);
    expect(result.sent.isEmpty && result.received.isEmpty, isTrue);
  });

  test('编辑中：响应方回 busy；本机编辑时手动同步不开始', () async {
    final (a, b) = await pairedPair();
    await seedDiary(a.data.db, 'a1', title: 'A1');
    b.editing = true;
    var result = await sync(a, b);
    expect(result.failure, LanSyncFailure.busy);
    expect(await diaryIds(b.data), isEmpty);
    expect(a.peerState(b)!.history.single.failure, LanSyncFailure.busy);
    b.editing = false;
    a.editing = true;
    result = await sync(a, b);
    expect(result.failure, LanSyncFailure.localEditing);
    expect(a.peerState(b)!.history, hasLength(1));
  });

  test('覆盖恢复之后：下一次同步走以哪边为准，成功后标记清除', () async {
    final (a, b) = await pairedPair();
    await seedDiary(a.data.db, 'x', title: 'X');
    await sync(a, b);
    await a.service.noteDataReplacedByRestore();
    expect(a.peerState(b)!.device.restoredPending, isTrue);
    await setTitle(a.data.db, 'x', 'restored', updated: 1800000000);
    await setTitle(b.data.db, 'x', 'edited on B', updated: 1800000100);
    a.answerWith(side: SyncSideChoice.preferLocal);
    final result = await sync(a, b);
    expect(result.failure, isNull);
    await a.event<LanSyncConfirmationRequested>(
      (e) => e.request is LanSyncSideChoiceRequest,
    );
    expect(result.conflictCopies, isEmpty);
    final row = await b.data.db.select(b.data.db.diaries).getSingle();
    expect(row.title, 'restored');
    expect(a.peerState(b)!.device.restoredPending, isFalse);
  });

  test('Happy Eyeballs 错峰并行连接：首选地址挂起时，次选地址快速胜出且迟到套接字被销毁', () async {
    final (a, b) = await pairedPair();
    await seedDiary(b.data.db, 'he-1', title: '并行连上');
    // 给 A 塞入主地址（黑洞）+ 备用地址（真实回环）。
    a.discovery.see(
      b.discovery.beacon!(),
      address: InternetAddress('192.0.2.1'),
      alternateAddresses: [InternetAddress.loopbackIPv4],
    );
    final primaryStall = Completer<Socket>();
    final attempted = <String>[];
    a.customConnect = (host, port, timeout) async {
      attempted.add(host);
      if (host == '192.0.2.1') return primaryStall.future;
      return Socket.connect(host, port, timeout: timeout);
    };

    final syncing = sync(a, b);
    // 等待首选发起，然后推进 300ms 错峰时间发起备用地址。
    await waitUntil(() => attempted.contains('192.0.2.1'));
    timers.advance(const Duration(milliseconds: 300));
    final result = await syncing;
    expect(result.failure, isNull);
    expect(attempted, ['192.0.2.1', '127.0.0.1']);
    expect(await diaryIds(a.data), {'he-1'});

    // 迟到的首选连接完成时必须被自动销毁，不泄漏套接字。
    final lateServer = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(lateServer.close);
    final latePeerClosed = Completer<void>();
    lateServer.listen((sock) {
      sock.listen(
        (_) {},
        onDone: () {
          if (!latePeerClosed.isCompleted) latePeerClosed.complete();
        },
      );
    });
    final lateClient = await Socket.connect(
      InternetAddress.loopbackIPv4,
      lateServer.port,
    );
    primaryStall.complete(lateClient);
    await latePeerClosed.future.timeout(const Duration(seconds: 3));
  });

  test('传输防休眠锁在会话起止时成对开关（含失败路径）', () async {
    final (a, b) = await pairedPair();
    a.transferLockCalls.clear();
    b.transferLockCalls.clear();
    final ok = await sync(a, b);
    expect(ok.failure, isNull);
    await waitUntil(() => b.transferLockCalls.length >= 2);
    expect(a.transferLockCalls, [true, false]);
    expect(b.transferLockCalls, [true, false]);

    a.transferLockCalls.clear();
    a.blockOutgoing = true;
    final failed = await sync(a, b);
    expect(failed.failure, LanSyncFailure.unreachable);
    expect(a.transferLockCalls, [true, false]);
  });

  test('服务端套接字意外关闭后自动重绑，之后同步照常成功', () async {
    final (a, b) = await pairedPair();
    final originalPort = b.port!;
    final originalBinds = b.binds;
    // 模拟系统切网 / 休眠导致监听套接字意外断开。
    await b.lastServerSocket!.close();
    await waitUntil(() => b.port == null);
    // 推进 serverRecoverDelay（1s）自动重绑。
    timers.advance(const Duration(seconds: 1));
    await waitUntil(() => b.port != null && b.binds > originalBinds);
    expect(b.port, isNotNull);
    // 用新信标通知 A 后同步成功。
    a.see(b);
    await seedDiary(b.data.db, 'rebound', title: '重绑成功');
    final result = await sync(a, b);
    expect(result.failure, isNull);
    expect(await diaryIds(a.data), {'rebound'});
    expect(originalPort, greaterThan(0));
  });

  test('并行连接验证目标身份：旧 IP 已分给另一台已配对设备时不误连，等待真目标胜出', () async {
    final a = await device('alpha');
    final b = await device('beta');
    final c = await device('gamma');
    await pairDevices(a, b);
    await pairDevices(a, c);
    await seedDiary(b.data.db, 'from-b', title: '真目标 B');
    await seedDiary(c.data.db, 'from-c', title: '干扰设备 C');

    // 模拟 B 的新地址（192.0.2.10）稍慢，而 B 的旧/备用地址（192.0.2.20）已分给 C。
    a.discovery.see(
      b.discovery.beacon!(),
      address: InternetAddress('192.0.2.10'),
      alternateAddresses: [InternetAddress('192.0.2.20')],
    );
    final releaseB = Completer<void>();
    a.customConnect = (host, port, timeout) async {
      if (host == '192.0.2.10') {
        await releaseB.future;
        return Socket.connect(
          InternetAddress.loopbackIPv4,
          b.port!,
          timeout: timeout,
        );
      }
      if (host == '192.0.2.20') {
        // 立刻连上另一台也已配对的设备 C。
        return Socket.connect(
          InternetAddress.loopbackIPv4,
          c.port!,
          timeout: timeout,
        );
      }
      throw const SocketException('unreachable');
    };

    final syncing = sync(a, b);
    // 推过 300ms 错峰：192.0.2.20 立刻连上 C 并在目标身份校验时被拒绝；
    // 随后放行真正的 B，A 必须与 B 完成同步且绝不碰到 C。
    timers.advance(const Duration(milliseconds: 300));
    await Future<void>.delayed(const Duration(milliseconds: 80));
    releaseB.complete();
    final result = await syncing;
    expect(result.failure, isNull);
    expect(await diaryIds(a.data), {'from-b'});
    expect(await diaryIds(c.data), {'from-c'});
    expect(a.peerState(b)!.device.lastHost, '192.0.2.10');
  });

  test('双网卡并发连向同一台目标设备：响应方等到 sync.hello 再占位，不会误拒为 busy', () async {
    final (a, b) = await pairedPair();
    await seedDiary(b.data.db, 'dual-nic', title: '双网卡同步');

    // 先建立一条已经完成握手、但尚未发送 sync.hello 的连接（模拟并行探测里
    // 响应端先握手完成但被发起方淘汰、断开包尚未到达的慢路径）。
    final idleSocket = await Socket.connect(
      InternetAddress.loopbackIPv4,
      b.port!,
    );
    final idleHandshake =
        await LanSyncHandshake(
          identity: a.service.identity,
          local: const LanSyncLocalInfo(
            name: 'alpha',
            platform: 'linux',
            formatVersion: kSyncFormatVersion,
          ),
        ).initiate(
          idleSocket,
          LanSyncSyncInitiation(
            isTrusted: (id, pk) => b.service.identity.deviceId == id,
          ),
        );
    addTearDown(() => idleHandshake.channel.close());
    // 等响应端完全进入 _serveSession 并开始等待 sync.hello。
    await Future<void>.delayed(const Duration(milliseconds: 40));

    // 另一条胜出的真实同步此时到达并发送 sync.hello：不能被未发 hello 的慢路径误拒为 busy。
    final result = await sync(a, b);
    expect(result.failure, isNull);
    expect(await diaryIds(a.data), {'dual-nic'});
    await idleHandshake.channel.close();
  });

  test('握手后尚未发 sync.hello 期间发生覆盖恢复：取消旧连接且后续同步带上最新 restoredPending', () async {
    final (a, b) = await pairedPair();
    await seedDiary(a.data.db, 'x', title: 'A');
    await sync(a, b);

    // A 建立一条已完成握手但未发 sync.hello 的连接。
    final socket = await Socket.connect(InternetAddress.loopbackIPv4, b.port!);
    final handshake =
        await LanSyncHandshake(
          identity: a.service.identity,
          local: const LanSyncLocalInfo(
            name: 'alpha',
            platform: 'linux',
            formatVersion: kSyncFormatVersion,
          ),
        ).initiate(
          socket,
          LanSyncSyncInitiation(
            isTrusted: (id, pk) => b.service.identity.deviceId == id,
          ),
        );
    addTearDown(() => handshake.channel.close());
    await Future<void>.delayed(const Duration(milliseconds: 40));

    // B 执行覆盖恢复：必须取消尚未占位的旧连接并把 restoredPending 置为 true。
    await b.service.noteDataReplacedByRestore();
    expect(b.peerState(a)!.device.restoredPending, isTrue);

    // 在旧连接上发送 sync.hello，无法以旧的 restoredPending=false 继续会话。
    await handshake.channel.close();

    // 之后两边各自修改并重新同步：B 必须向 A 发送最新的 restoredPending=true 触发“以哪边为准”确认。
    await setTitle(a.data.db, 'x', 'from A', updated: 1800000100);
    await setTitle(b.data.db, 'x', 'restored on B', updated: 1800000200);
    a.answerWith(side: SyncSideChoice.preferRemote);
    final result = await sync(a, b);
    expect(result.failure, isNull);
    await a.event<LanSyncConfirmationRequested>(
      (e) => e.request is LanSyncSideChoiceRequest,
    );
    final row = await a.data.db.select(a.data.db.diaries).getSingle();
    expect(row.title, 'restored on B');
  });

  test('关闭后台同步后退至后台：已握手但未发 sync.hello 的手动会话同样被拒绝且不写入', () async {
    final (a, b) = await pairedPair();
    await seedDiary(a.data.db, 'after-bg-off', title: '不应写入');
    await b.service.setBackgroundSync(false);

    // 先在前台完成握手但暂不发 sync.hello。
    final socket = await Socket.connect(InternetAddress.loopbackIPv4, b.port!);
    final handshake =
        await LanSyncHandshake(
          identity: a.service.identity,
          local: const LanSyncLocalInfo(
            name: 'alpha',
            platform: 'linux',
            formatVersion: kSyncFormatVersion,
          ),
        ).initiate(
          socket,
          LanSyncSyncInitiation(
            isTrusted: (id, pk) => b.service.identity.deviceId == id,
          ),
        );
    addTearDown(() => handshake.channel.close());
    await Future<void>.delayed(const Duration(milliseconds: 40));

    // B 退到后台（后台同步关闭）：服务端停止，且已建立的待占位连接不能继续同步。
    b.service.detachPage();
    b.service.setLifecycle(LanSyncAppLifecycle.background);
    await waitUntil(() => b.port == null);

    final session = LanSyncSession.initiator(
      channel: handshake.channel,
      context: LanSyncSessionContext(
        deviceId: a.id,
        state: SyncLocalState(database: a.data.db, stateDir: a.data.stateDir),
        applier: SyncApplier(
          database: a.data.db,
          dataRoot: a.data.dataRoot,
          state: SyncLocalState(database: a.data.db, stateDir: a.data.stateDir),
          media: SyncMediaLibrary(
            dataRoot: a.data.dataRoot,
            index: SyncMediaIndex(
              stateDir: a.data.stateDir,
              dataRoot: a.data.dataRoot,
            ),
          ),
        ),
        media: SyncMediaLibrary(
          dataRoot: a.data.dataRoot,
          index: SyncMediaIndex(
            stateDir: a.data.stateDir,
            dataRoot: a.data.dataRoot,
          ),
        ),
        mediaIndex: SyncMediaIndex(
          stateDir: a.data.stateDir,
          dataRoot: a.data.dataRoot,
        ),
        dataRoot: a.data.dataRoot,
        flushAll: () async {},
        isEditing: () => false,
      ),
      peer: LanSyncSessionPeer(deviceId: b.id),
      automatic: false,
      syncSettings: false,
      localLoserTitleSuffix: '',
      remoteLoserTitleSuffix: '',
      onConfirmation: (_) {},
    );
    final result = await session.run();
    expect(result.succeeded, isFalse);
    expect(await diaryIds(b.data), isEmpty);
  });
}
