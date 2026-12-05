import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/services/lan_sync/lan_sync_auto_scheduler.dart';
import 'package:node_diary/core/services/lan_sync/lan_sync_service_config.dart';

import 'lan_sync_fake_timers.dart';

/// 自动同步调度（假时钟）：谁发起、双向重试、节流、数据变化去抖、编辑中
/// 等待、忙时重试、后台取消。
void main() {
  late FakeTimers timers;
  late List<String> started;
  late Set<String> online;
  late bool editing;
  late bool busy;
  late Set<String> eligible;

  LanSyncAutoScheduler scheduler(String localId) => LanSyncAutoScheduler(
    localDeviceId: localId,
    canSync: (peer) => eligible.contains(peer) && !editing,
    isBusy: () => busy,
    isEditing: () => editing,
    onlinePeers: () => online,
    start: started.add,
    clock: timers.now,
    timer: timers.create,
  );

  setUp(() {
    timers = FakeTimers();
    started = [];
    online = {'peer-b'};
    editing = false;
    busy = false;
    eligible = {'peer-b'};
  });

  test('deviceId 较小的一方在对方上线时立即发起', () {
    scheduler('peer-a').peerOnline('peer-b');
    expect(started, ['peer-b']);
  });

  test('较大的一方等对方发起；等到了就不再发起', () {
    eligible = {'peer-a'};
    online = {'peer-a'};
    final auto = scheduler('peer-z')..peerOnline('peer-a');
    expect(started, isEmpty);
    timers.advance(const Duration(seconds: 5));
    auto.sessionArrived('peer-a');
    timers.advance(const Duration(seconds: 10));
    expect(started, isEmpty);
  });

  test('较大的一方没等到对方（对方方向被拦）：10 秒后自己发起', () {
    eligible = {'peer-a'};
    final auto = scheduler('peer-z')..peerOnline('peer-a');
    timers.advance(const Duration(seconds: 9));
    expect(started, isEmpty);
    timers.advance(const Duration(seconds: 1));
    expect(started, ['peer-a']);
    expect(auto, isNotNull);
  });

  test('节流：同一台 60 秒内只同步一次，之后补上', () {
    final auto = scheduler('peer-a')..peerOnline('peer-b');
    expect(started, ['peer-b']);
    timers.advance(const Duration(seconds: 10));
    auto.resumed();
    expect(started, ['peer-b']);
    timers.advance(const Duration(seconds: 49));
    expect(started, ['peer-b']);
    timers.advance(const Duration(seconds: 1));
    expect(started, ['peer-b', 'peer-b']);
  });

  test('对方发起的自动同步也计入节流', () {
    final auto = scheduler('peer-a')
      ..autoSessionRan('peer-b', timers.now())
      ..peerOnline('peer-b');
    expect(started, isEmpty);
    timers.advance(const Duration(seconds: 60));
    expect(started, ['peer-b']);
    expect(auto, isNotNull);
  });

  test('较大的一方被节流后到点仍先等对方发起，不与对方同时发起', () {
    eligible = {'peer-a'};
    online = {'peer-a'};
    final auto = scheduler('peer-z')
      ..autoSessionRan('peer-a', timers.now())
      ..peerOnline('peer-a');
    timers.advance(const Duration(seconds: 60));
    expect(started, isEmpty);
    auto.sessionArrived('peer-a');
    timers.advance(const Duration(seconds: 10));
    expect(started, isEmpty);
  });

  test('数据变化：去抖 20 秒，期间再变化重新计时', () {
    final auto = scheduler('peer-a')..localDataChanged();
    timers.advance(const Duration(seconds: 15));
    auto.localDataChanged();
    timers.advance(const Duration(seconds: 15));
    expect(started, isEmpty);
    timers.advance(const Duration(seconds: 5));
    expect(started, ['peer-b']);
  });

  test('编辑中不同步：编辑结束后再去抖 20 秒', () {
    editing = true;
    final auto = scheduler('peer-a')..localDataChanged();
    timers.advance(const Duration(seconds: 30));
    expect(started, isEmpty);
    editing = false;
    auto.editingChanged();
    timers.advance(const Duration(seconds: 19));
    expect(started, isEmpty);
    timers.advance(const Duration(seconds: 1));
    expect(started, ['peer-b']);
  });

  test('正忙：隔一会儿再试一次', () {
    busy = true;
    final auto = scheduler('peer-a')..peerOnline('peer-b');
    expect(started, isEmpty);
    busy = false;
    timers.advance(const LanSyncAutoTimings().busyRetry);
    expect(started, ['peer-b']);
    expect(auto, isNotNull);
  });

  test('切到后台：取消全部待定的同步', () {
    eligible = {'peer-a'};
    final auto = scheduler('peer-z')
      ..peerOnline('peer-a')
      ..localDataChanged()
      ..pause();
    expect(timers.pendingCount, 0);
    timers.advance(const Duration(minutes: 5));
    expect(started, isEmpty);
    expect(auto, isNotNull);
  });

  test('不能同步的设备（开关关了、离线）不触发', () {
    eligible = {};
    scheduler('peer-a')
      ..peerOnline('peer-b')
      ..resumed();
    timers.advance(const Duration(minutes: 5));
    expect(started, isEmpty);
  });

  test('瞬态失败按指数退避自动重试且不消耗 60 秒成功冷却，达上限后停止', () {
    final auto = scheduler('peer-a')..peerOnline('peer-b');
    expect(started, ['peer-b']);

    // 第 1 次失败 → 15s 后重试
    auto.autoSessionFinished('peer-b', succeeded: false, retryable: true);
    timers.advance(const Duration(seconds: 14));
    expect(started, hasLength(1));
    timers.advance(const Duration(seconds: 1));
    expect(started, hasLength(2));

    // 第 2 次失败 → 30s 后重试
    auto.autoSessionFinished('peer-b', succeeded: false, retryable: true);
    timers.advance(const Duration(seconds: 29));
    expect(started, hasLength(2));
    timers.advance(const Duration(seconds: 1));
    expect(started, hasLength(3));

    // 第 3 次失败 → 60s 后重试
    auto.autoSessionFinished('peer-b', succeeded: false, retryable: true);
    timers.advance(const Duration(seconds: 59));
    expect(started, hasLength(3));
    timers.advance(const Duration(seconds: 1));
    expect(started, hasLength(4));

    // 第 4 次失败 → 120s 后重试
    auto.autoSessionFinished('peer-b', succeeded: false, retryable: true);
    timers.advance(const Duration(seconds: 119));
    expect(started, hasLength(4));
    timers.advance(const Duration(seconds: 1));
    expect(started, hasLength(5));

    // 超过最大重试次数（4 次）不再自动重试。
    auto.autoSessionFinished('peer-b', succeeded: false, retryable: true);
    timers.advance(const Duration(minutes: 10));
    expect(started, hasLength(5));

    // 网络恢复清零退避计数并立刻重新触发。
    auto.networkRecovered();
    expect(started, hasLength(6));
  });

  test('非瞬态失败不重试；未成功的对端来连保留待同步定时器，成功后取消', () {
    final auto = scheduler('peer-a')..peerOnline('peer-b');
    expect(started, hasLength(1));
    auto.autoSessionFinished('peer-b', succeeded: false, retryable: false);
    timers.advance(const Duration(minutes: 5));
    expect(started, hasLength(1));

    // 场景 1：排队等待 60s 节流期间，对方来连（例如因本机编辑被 busy 拒绝，仅触发
    // sessionArrived 而未成功），不能丢弃原本排队的节流同步。
    auto.peerOnline('peer-b');
    expect(started, hasLength(2));
    auto.autoSessionFinished('peer-b', succeeded: true, retryable: false);
    timers.advance(const Duration(seconds: 10));
    auto.localDataChanged();
    timers.advance(const Duration(seconds: 20)); // t=30s，还需等 30s 节流
    expect(started, hasLength(2));
    auto.sessionArrived('peer-b');
    timers.advance(const Duration(seconds: 30)); // 节流到期，仍会照常同步
    expect(started, hasLength(3));

    // 场景 2：瞬态失败排队 15s 重试；收到一次成功的对端自动同步后取消排队中的重试。
    auto.autoSessionFinished('peer-b', succeeded: false, retryable: true);
    timers.advance(const Duration(seconds: 5));
    auto.autoSessionRan('peer-b', timers.now());
    timers.advance(const Duration(minutes: 2));
    expect(started, hasLength(3));
  });

  test('长会话忙碌期间保留多台接力目标，空闲后依次续跑', () {
    online = {'peer-b', 'peer-c', 'peer-d'};
    eligible = {'peer-b', 'peer-c', 'peer-d'};
    final auto = scheduler('peer-a');
    // 模拟 B 正在向 C 传输大文件超过 busyRetry（10s）：D、B 都被推迟。
    busy = true;
    auto
      ..peerOnline('peer-c')
      ..peerOnline('peer-d');
    expect(started, isEmpty);
    // 超过 10s 的 busyRetry 后仍然正忙：不能把 peer-c / peer-d 丢弃。
    timers.advance(const Duration(seconds: 30));
    expect(started, isEmpty);

    // 当前会话结束回到空闲：自动发起第一台，进入忙碌后把其余留到下一次空闲。
    busy = false;
    var initiated = 0;
    final sequential = LanSyncAutoScheduler(
      localDeviceId: 'peer-a',
      canSync: (peer) => eligible.contains(peer) && !editing,
      isBusy: () => busy,
      isEditing: () => editing,
      onlinePeers: () => online,
      start: (peer) {
        started.add(peer);
        initiated++;
        busy = true;
      },
      clock: timers.now,
      timer: timers.create,
    );
    busy = true;
    sequential
      ..peerOnline('peer-c')
      ..peerOnline('peer-d');
    timers.advance(const Duration(seconds: 30));
    expect(started, isEmpty);

    busy = false;
    sequential.sessionIdle();
    expect(started, ['peer-c']);
    expect(initiated, 1);

    // 第一台传完回到空闲，自动续跑第二台。
    busy = false;
    sequential.sessionIdle();
    expect(started, ['peer-c', 'peer-d']);
    expect(initiated, 2);
  });

  test('编辑期间遇到瞬态失败或退避到期不丢弃重试，编辑结束后立即补试且仍遵守上限', () {
    final auto = scheduler('peer-a')..peerOnline('peer-b');
    expect(started, hasLength(1));

    // 场景 1：瞬态失败回调到达时本机正在编辑，退出编辑后立即续跑（不丢弃）。
    editing = true;
    auto.autoSessionFinished('peer-b', succeeded: false, retryable: true);
    timers.advance(const Duration(minutes: 2));
    expect(started, hasLength(1));
    editing = false;
    auto.editingChanged();
    expect(started, hasLength(2));

    // 场景 2：退避定时器排队后进入编辑，定时器在编辑期间到期，退出编辑后立刻续跑。
    auto.autoSessionFinished('peer-b', succeeded: false, retryable: true);
    editing = true;
    timers.advance(const Duration(seconds: 30));
    expect(started, hasLength(2));
    editing = false;
    auto.editingChanged();
    expect(started, hasLength(3));

    // 达到最大重试次数（4 次）后，即使在编辑期间也不再无限排队。
    auto.autoSessionFinished('peer-b', succeeded: false, retryable: true); // #3
    timers.advance(const Duration(seconds: 60));
    expect(started, hasLength(4));
    auto.autoSessionFinished('peer-b', succeeded: false, retryable: true); // #4
    timers.advance(const Duration(seconds: 120));
    expect(started, hasLength(5));
    editing = true;
    auto.autoSessionFinished('peer-b', succeeded: false, retryable: true); // 超限
    editing = false;
    auto.editingChanged();
    expect(started, hasLength(5));
  });

  test('多设备接力：excludePeerId 排除来源设备、触发其余在线设备', () {
    online = {'peer-b', 'peer-c'};
    eligible = {'peer-b', 'peer-c'};
    final auto = scheduler('peer-a')..localDataChanged(excludePeerId: 'peer-b');
    timers.advance(const Duration(seconds: 20));
    expect(started, ['peer-c']);

    // 去抖期内又收到来自另一台设备的接力 → 合并为不排除任何人。
    started.clear();
    timers.advance(const Duration(seconds: 60));
    auto
      ..localDataChanged(excludePeerId: 'peer-b')
      ..localDataChanged(excludePeerId: 'peer-c');
    timers.advance(const Duration(seconds: 20));
    expect(started, ['peer-b', 'peer-c']);
  });
}
