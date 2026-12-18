import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/services/editing_session_registry.dart';
import 'package:node_diary/core/services/lan_sync/lan_sync_crypto.dart';
import 'package:node_diary/core/services/lan_sync/lan_sync_service.dart';
import 'package:node_diary/core/services/lan_sync/sync/sync_model.dart';

import 'lan_sync_e2e_harness.dart';
import 'lan_sync_fake_timers.dart';
import 'lan_sync_session_harness.dart';

/// 前台自动同步（真实服务 + 假时钟）：设备上线时 deviceId 较小的一方发起、
/// 60 秒节流、单向被拦时较大的一方 10 秒后自己发起、数据变化去抖、需要确认
/// 时标记并经“查看”转为手动同步。
void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late FakeTimers timers;
  late E2eDevice small;
  late E2eDevice large;

  setUp(() async {
    EditingSessionRegistry.instance.debugReset();
    timers = FakeTimers();
    final a = await E2eDevice.create('alpha', timers);
    final b = await E2eDevice.create('beta', timers);
    await pairDevices(a, b);
    final aSmaller = a.id.compareTo(b.id) < 0;
    small = aSmaller ? a : b;
    large = aSmaller ? b : a;
    await small.service.setAutoSync(true);
    await large.service.setAutoSync(true);
  });

  tearDown(() async {
    await small.dispose();
    await large.dispose();
  });

  /// [device] 的在线表里 [other] 先下线再上线（触发“设备上线”）。
  void comesOnline(E2eDevice device, E2eDevice other) {
    device.discovery.lose(other.id);
    device.see(other);
  }

  Future<LanSyncSessionEnded> nthSession(E2eDevice device, int n) async {
    await waitUntil(() => device.endedSessions.length >= n);
    return device.endedSessions[n - 1];
  }

  test('对方上线：较小的一方发起；写入了变化有提示；60 秒内不再同步', () async {
    await seedDiary(large.data.db, 'from-large', title: 'hi');
    comesOnline(small, large);
    final first = await nthSession(small, 1);
    expect(first.result.automatic, isTrue);
    expect(first.result.role, LanSyncRole.initiator);
    expect(first.result.failure, isNull);
    final notice = await small.event<LanSyncAutoSyncApplied>();
    expect(notice.diaries, 1);
    expect(small.peerState(large)!.history.single.automatic, isTrue);
    await nthSession(large, 1);
    expect(large.events.whereType<LanSyncAutoSyncApplied>(), isEmpty);

    comesOnline(small, large);
    timers.advance(const Duration(seconds: 30));
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(small.endedSessions, hasLength(1));
    timers.advance(const Duration(seconds: 30));
    final second = await nthSession(small, 2);
    expect(second.result.failure, isNull);
    expect(second.result.received.isEmpty, isTrue);
    expect(small.events.whereType<LanSyncAutoSyncApplied>(), hasLength(1));
  });

  test('不可被发现的一方只听不发：仍看到对方在线，10 秒后自己发起自动同步', () async {
    await large.service.setDiscoverable(false);
    await waitUntil(() => !large.discovery.advertise);
    expect(large.discovery.running, isTrue);
    // 较小的一方看不到它（没有信标），不会发起。
    comesOnline(small, large);
    expect(small.peerState(large)!.online, isFalse);
    // 它照样收到对方的信标：对方显示在线，“设备上线”照样触发。
    comesOnline(large, small);
    expect(large.peerState(small)!.online, isTrue);
    timers.advance(const Duration(seconds: 10));
    final auto = await nthSession(large, 1);
    expect(auto.result.role, LanSyncRole.initiator);
    expect(auto.result.automatic, isTrue);
    expect(auto.result.failure, isNull);
    // 两台各自结束会话、各自记账，谁先发出“会话结束”没有先后：等它自己的。
    final responded = await nthSession(small, 1);
    expect(responded.result.role, LanSyncRole.responder);
  });

  test('较小一方的方向被拦：较大的一方等 10 秒后自己发起', () async {
    small.blockOutgoing = true;
    comesOnline(large, small);
    comesOnline(small, large);
    final blocked = await nthSession(small, 1);
    expect(blocked.result.failure, LanSyncFailure.unreachable);
    expect(small.peerState(large)!.history, isEmpty, reason: '自动失败不记');
    expect(large.endedSessions, isEmpty);
    timers.advance(const Duration(seconds: 10));
    final retried = await nthSession(large, 1);
    expect(retried.result.role, LanSyncRole.initiator);
    expect(retried.result.automatic, isTrue);
    expect(retried.result.failure, isNull);
  });

  test('本机数据变化：去抖 20 秒后自动同步，对方收到提示', () async {
    await small.service.syncNow(large.id);
    await waitUntil(() => large.endedSessions.isNotEmpty);
    final before = timers.pendingCount;
    await seedDiary(small.data.db, 'new', title: 'new');
    await waitUntil(() => timers.pendingCount > before);
    timers.advance(const Duration(seconds: 19));
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(small.endedSessions, hasLength(1));
    timers.advance(const Duration(seconds: 1));
    final auto = await nthSession(small, 2);
    expect(auto.result.automatic, isTrue);
    final notice = await large.event<LanSyncAutoSyncApplied>();
    expect(notice.diaries, 1);
    expect(await diaryIds(large.data), {'new'});
  });

  test('自动同步需要确认：两边标记“需要确认”，查看后转为手动同步', () async {
    await seedDiary(small.data.db, 'same', title: 'mine');
    await seedDiary(large.data.db, 'same', title: 'theirs');
    comesOnline(small, large);
    await small.event<LanSyncAttentionNeeded>();
    await large.event<LanSyncAttentionNeeded>();
    expect(small.peerState(large)!.needsAttention, isTrue);
    expect(large.peerState(small)!.needsAttention, isTrue);
    expect(await diaryIds(large.data), {'same'});

    small.answerWith();
    small.service.reviewPendingConfirmation(large.id);
    final manual = await small.event<LanSyncSessionEnded>(
      (e) => !e.result.automatic,
    );
    expect(manual.result.failure, isNull);
    expect(manual.result.conflictCopies, hasLength(1));
    expect(small.peerState(large)!.needsAttention, isFalse);
    await waitUntil(() => !large.peerState(small)!.needsAttention);
  });

  test('新增 AI 回顾与读后回应会触发自动同步并同步到对方', () async {
    await small.service.syncNow(large.id);
    await waitUntil(() => large.endedSessions.isNotEmpty);
    final diaryId = await small.data.db.createDiary(
      title: '需要回应的日记',
      contentDocJson: '[{"insert":"今天记录一件小事\\n"}]',
      contentText: '今天记录一件小事',
      metadataJson: '{}',
    );
    // 先把新建日记的自动同步走完并越过 60 秒节流期，再单独验证 ai_results 写入。
    await waitUntil(() => timers.pendingCount > 0);
    timers.advance(const Duration(seconds: 20));
    await nthSession(small, 2);
    await nthSession(large, 2);
    timers.advance(const Duration(seconds: 60));

    final before = timers.pendingCount;
    final recapId = await small.data.db.addAiResult(
      kind: AiResultKind.recap,
      title: '2026-11-23 – 2026-11-29',
      content: '本周回顾正文',
      periodStart: DateTime.utc(2026, 11, 23),
      periodEnd: DateTime.utc(2026, 11, 30),
      scopeJson: '{"preset":"thisWeek"}',
      metaJson: '{"model":"gpt-5"}',
      now: DateTime.utc(2026, 11, 29, 20),
    );
    final replyId = await small.data.db.addAiResult(
      kind: AiResultKind.reply,
      diaryId: diaryId,
      content: '单篇读后回应',
      personaId: 'warm',
      metaJson: '{"personaName":"温暖","model":"gpt-5"}',
      now: DateTime.utc(2026, 11, 29, 21),
    );
    await waitUntil(() => timers.pendingCount > before);
    timers.advance(const Duration(seconds: 20));
    final auto = await nthSession(small, 3);
    expect(auto.result.automatic, isTrue);
    expect(auto.result.failure, isNull);
    await nthSession(large, 3);

    final remoteResults = await large.data.db
        .select(large.data.db.aiResults)
        .get();
    final byId = <String, AiResultRow>{
      for (final row in remoteResults) row.resultId: row,
    };
    expect(byId.keys, unorderedEquals(<String>[recapId, replyId]));
    expect(byId[recapId]!.kind, AiResultKind.recap);
    expect(byId[recapId]!.content, '本周回顾正文');
    expect(byId[replyId]!.kind, AiResultKind.reply);
    expect(byId[replyId]!.diaryId, diaryId);
    expect(byId[replyId]!.content, '单篇读后回应');
  });

  test('新增与删除草稿会触发自动同步并同步到对方', () async {
    await small.service.syncNow(large.id);
    await waitUntil(() => large.endedSessions.isNotEmpty);

    // 新增草稿触发 20 秒去抖自动同步。
    final beforeCreate = timers.pendingCount;
    final draftId = await small.data.db.saveDiaryDraft(
      title: '手机草稿',
      contentText: '写了一半',
      payload: '{"title":"手机草稿","contentText":"写了一半","contentDocJson":"{}"}',
      now: DateTime.utc(2026, 12, 4, 10),
    );
    await waitUntil(() => timers.pendingCount > beforeCreate);
    timers.advance(const Duration(seconds: 20));
    final autoAdd = await nthSession(small, 2);
    expect(autoAdd.result.automatic, isTrue);
    expect(autoAdd.result.failure, isNull);
    await nthSession(large, 2);
    expect((await large.data.db.getDiaryDraft(draftId))?.title, '手机草稿');

    // 过 60 秒节流期后删除草稿，再次触发 20 秒去抖自动同步并删掉对方草稿。
    timers.advance(const Duration(seconds: 60));
    final beforeDelete = timers.pendingCount;
    await small.data.db.deleteDiaryDrafts(<String>[draftId]);
    await waitUntil(() => timers.pendingCount > beforeDelete);
    timers.advance(const Duration(seconds: 20));
    final autoDel = await nthSession(small, 3);
    expect(autoDel.result.automatic, isTrue);
    expect(autoDel.result.failure, isNull);
    await nthSession(large, 3);
    expect(await large.data.db.getDiaryDraft(draftId), isNull);
  });

  test('双端离线修改同一草稿：手动同步生成草稿冲突副本并经会话传回双方', () async {
    final draftId = await small.data.db.saveDiaryDraft(
      title: '共享草稿',
      contentText: '初版',
      payload: '{"title":"共享草稿","contentText":"初版","contentDocJson":"{}"}',
      now: DateTime.utc(2026, 12, 4, 10),
    );
    await small.service.syncNow(large.id);
    await nthSession(small, 1);
    await nthSession(large, 1);

    await small.data.db.saveDiaryDraft(
      draftId: draftId,
      title: '共享草稿',
      contentText: '手机改过',
      payload: '{"title":"共享草稿","contentText":"手机改过","contentDocJson":"{}"}',
      now: DateTime.utc(2026, 12, 4, 11),
    );
    await large.data.db.saveDiaryDraft(
      draftId: draftId,
      title: '共享草稿',
      contentText: '电脑改过',
      payload: '{"title":"共享草稿","contentText":"电脑改过","contentDocJson":"{}"}',
      now: DateTime.utc(2026, 12, 4, 12),
    );
    await small.service.syncNow(large.id);
    final conflictSmall = await nthSession(small, 2);
    final conflictLarge = await nthSession(large, 2);
    expect(conflictSmall.result.failure, isNull);
    expect(conflictLarge.result.failure, isNull);
    expect(conflictSmall.result.conflictCopies, hasLength(1));
    expect(conflictSmall.result.conflictCopies.single.entity, SyncEntity.draft);
    expect(conflictLarge.result.conflictCopies, hasLength(1));
    expect(conflictLarge.result.conflictCopies.single.entity, SyncEntity.draft);
  });

  test('开启后台同步时退至后台仍保持在线并自动同步，关闭后后台停止', () async {
    await small.service.syncNow(large.id);
    await nthSession(small, 1);
    await nthSession(large, 1);

    // 模拟桌面窗口最小化 / 切换工作区（hidden → background）。
    small.service.detachPage();
    large.service.detachPage();
    small.service.setLifecycle(LanSyncAppLifecycle.background);
    large.service.setLifecycle(LanSyncAppLifecycle.background);
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(small.port, isNotNull);
    expect(large.port, isNotNull);

    final before = timers.pendingCount;
    await seedDiary(small.data.db, 'bg-entry', title: '后台写日记');
    await waitUntil(() => timers.pendingCount > before);
    timers.advance(const Duration(seconds: 20));
    final auto = await nthSession(small, 2);
    expect(auto.result.automatic, isTrue);
    expect(auto.result.failure, isNull);
    await nthSession(large, 2);
    expect(await diaryIds(large.data), {'bg-entry'});

    // 关闭后台同步后退到后台立刻停网，不再同步。
    await large.service.setBackgroundSync(false);
    await waitUntil(() => large.port == null && !large.discovery.running);
  });

  test('自动同步遇到瞬态断网失败：不消耗 60 秒冷却，15 秒后指数退避自动重试成功', () async {
    await seedDiary(large.data.db, 'retry-diary', title: '稍后连上');
    small.blockOutgoing = true;
    comesOnline(small, large);
    final first = await nthSession(small, 1);
    expect(first.result.automatic, isTrue);
    expect(first.result.failure, LanSyncFailure.unreachable);

    // 恢复网络，等待 15 秒退避重试（远小于 60 秒成功冷却）。
    small.blockOutgoing = false;
    timers.advance(const Duration(seconds: 15));
    final second = await nthSession(small, 2);
    expect(second.result.automatic, isTrue);
    expect(second.result.failure, isNull);
    expect(await diaryIds(small.data), {'retry-diary'});
  });

  test('三台设备自动接力：A 同步到 B 后，B 自动接力同步到在线的 C', () async {
    final c = await E2eDevice.create('gamma', timers);
    addTearDown(c.dispose);
    await pairDevices(large, c);
    await c.service.setAutoSync(true);
    // 先把 A-B 与 B-C 同步对齐一次，清除首次同步状态。
    await small.service.syncNow(large.id);
    await nthSession(small, 1);
    await nthSession(large, 1);
    await large.service.syncNow(c.id);
    await nthSession(large, 2);
    await nthSession(c, 1);

    await seedDiary(small.data.db, 'relay-1', title: '从 A 经 B 到 C');
    // 手动把 A 同步到 B（写入 1 篇日记），B 收到变化后应自动触发接力给 C（排除 A）。
    final before = timers.pendingCount;
    final res = await small.service.syncNow(large.id);
    expect(res!.failure, isNull);
    await nthSession(large, 3);
    await waitUntil(() => timers.pendingCount > before);

    // 推过 20s 去抖 + 10s（若 B 的 deviceId 大于 C，需等 mutualRetry）。
    timers.advance(const Duration(seconds: 20));
    timers.advance(const Duration(seconds: 10));
    await waitUntil(() => c.endedSessions.length >= 2);
    expect(await diaryIds(c.data), {'relay-1'});
  });

  test('系统网络切换与休眠唤醒事件：防抖后刷新发现并重新触发自动同步', () async {
    await seedDiary(large.data.db, 'after-wake', title: '唤醒同步');
    // 连续推送多个系统事件，应防抖合并成一次刷新。
    small.systemEvents.add(LanSyncSystemEvent.networkChanged);
    small.systemEvents.add(LanSyncSystemEvent.systemWake);
    await Future<void>.delayed(Duration.zero);
    expect(small.discovery.refreshNetworkCalls, 0);
    timers.advance(const Duration(milliseconds: 800));
    await waitUntil(() => small.discovery.refreshNetworkCalls == 1);
    final auto = await nthSession(small, 1);
    expect(auto.result.automatic, isTrue);
    expect(auto.result.failure, isNull);
    expect(await diaryIds(small.data), {'after-wake'});
  });

  test('新增专注记录与打卡记录会触发自动同步并同步到对方', () async {
    // 先准备一个打卡待办并同步到双方，再清掉建表产生的去抖计时器。
    await small.service.setAutoSync(false);
    final habitId = await small.data.db.createTodoHabit(
      TodoHabitInput(
        title: '喝水',
        habit: TodoHabit(kind: TodoHabitKind.check, goal: 1),
      ),
    );
    await small.service.syncNow(large.id);
    await nthSession(small, 1);
    await nthSession(large, 1);
    timers.advance(const Duration(seconds: 20));
    await small.service.setAutoSync(true);

    // 1. 新增专注记录触发自动同步。
    final beforeFocus = timers.pendingCount;
    final focusId = await small.data.db.addTodoFocusSession(
      TodoFocusInput(
        todoId: null,
        startedAt: DateTime.utc(2026, 12, 4, 9),
        endedAt: DateTime.utc(2026, 12, 4, 9, 25),
        plannedSeconds: 1500,
        focusedSeconds: 1500,
        outcome: TodoFocusOutcome.completed,
      ),
    );
    expect(focusId, isNotNull);
    await waitUntil(() => timers.pendingCount > beforeFocus);
    timers.advance(const Duration(seconds: 20));
    await nthSession(small, 2);
    await nthSession(large, 2);
    final remoteFocus = await large.data.db
        .select(large.data.db.todoFocusSessions)
        .get();
    expect(remoteFocus.map((r) => r.sessionId), [focusId]);

    // 2. 过 60 秒节流期后仅新增一条打卡记录（todoCheckins），验证触发自动同步。
    timers.advance(const Duration(seconds: 60));
    final beforeCheckin = timers.pendingCount;
    final checkinId = await small.data.db.addTodoCheckin(
      TodoCheckinInput(todoId: habitId, day: DateTime.utc(2026, 12, 4)),
    );
    expect(checkinId, isNotNull);
    await waitUntil(() => timers.pendingCount > beforeCheckin);
    timers.advance(const Duration(seconds: 20));
    await nthSession(small, 3);
    await nthSession(large, 3);
    final remoteCheckins = await large.data.db
        .select(large.data.db.todoCheckins)
        .get();
    expect(remoteCheckins.map((r) => r.checkinId), [checkinId]);
  });

  test('出站握手成功后对端持续 busy：保留重试计数按 15s→30s→60s→120s 退避并达 4 次上限停止', () async {
    large.editing = true;
    comesOnline(small, large);
    // 初次尝试：握手成功但响应方返回 busy。
    expect((await nthSession(small, 1)).result.failure, LanSyncFailure.busy);

    // 第 1 次退避（15s）
    timers.advance(const Duration(seconds: 14));
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(small.endedSessions, hasLength(1));
    timers.advance(const Duration(seconds: 1));
    expect((await nthSession(small, 2)).result.failure, LanSyncFailure.busy);

    // 第 2 次退避（30s）
    timers.advance(const Duration(seconds: 29));
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(small.endedSessions, hasLength(2));
    timers.advance(const Duration(seconds: 1));
    expect((await nthSession(small, 3)).result.failure, LanSyncFailure.busy);

    // 第 3 次退避（60s）
    timers.advance(const Duration(seconds: 59));
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(small.endedSessions, hasLength(3));
    timers.advance(const Duration(seconds: 1));
    expect((await nthSession(small, 4)).result.failure, LanSyncFailure.busy);

    // 第 4 次退避（120s）
    timers.advance(const Duration(seconds: 119));
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(small.endedSessions, hasLength(4));
    timers.advance(const Duration(seconds: 1));
    expect((await nthSession(small, 5)).result.failure, LanSyncFailure.busy);

    // 达到上限后不再重试。
    timers.advance(const Duration(minutes: 10));
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(small.endedSessions, hasLength(5));
  });

  test('UDP 发现停在 stopped 状态时，网络恢复事件仍触发 refreshNetwork 重绑', () async {
    await small.discovery.stop();
    expect(small.discovery.running, isFalse);
    expect(small.port, isNotNull);

    small.systemEvents.add(LanSyncSystemEvent.networkChanged);
    await Future<void>.delayed(Duration.zero);
    timers.advance(const Duration(milliseconds: 800));
    await waitUntil(() => small.discovery.refreshNetworkCalls == 1);
  });

  test('三台设备接力：响应方提交本地写入后在收尾阶段断线（会话失败），仍自动接力给第三台设备', () async {
    final c = await E2eDevice.create('gamma', timers);
    addTearDown(c.dispose);
    await pairDevices(large, c);
    await c.service.setAutoSync(true);
    // 先把 A-B 与 B-C 同步对齐一次，清除首次同步状态。
    await small.service.syncNow(large.id);
    await nthSession(small, 1);
    await nthSession(large, 1);
    await large.service.syncNow(c.id);
    await nthSession(large, 2);
    await nthSession(c, 1);

    await seedDiary(small.data.db, 'relay-after-fail', title: '提交后收尾断线');
    // 在 B（large）本地事务提交完成时立刻让 A 取消，使 B 在提交后、收到 sync.finish 前失败。
    final sub = large.data.db.tableUpdates().listen((_) {
      small.service.cancelSync(large.id);
    });
    addTearDown(sub.cancel);

    final before = timers.pendingCount;
    await small.service.syncNow(large.id);
    final bOutcome = (await nthSession(large, 3)).result;
    await sub.cancel();
    expect(bOutcome.received.diaries, 1);
    expect(bOutcome.succeeded, isFalse);
    expect(await diaryIds(large.data), {'relay-after-fail'});

    // 即使 B 与 A 的会话在收尾阶段失败，B 已提交了 1 篇日记，仍须接力给在线的 C。
    await waitUntil(() => timers.pendingCount > before);
    timers.advance(const Duration(seconds: 60));
    timers.advance(const Duration(seconds: 20));
    timers.advance(const Duration(seconds: 10));
    await waitUntil(() => c.endedSessions.length >= 2);
    expect(await diaryIds(c.data), {'relay-after-fail'});
  });
}
