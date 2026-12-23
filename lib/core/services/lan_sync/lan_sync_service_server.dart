// 服务端：监听 TCP、按策略响应握手（信任 = 已配对设备表；核对码只在同步页
// 打开时接受；扫码令牌 = 当前二维码），之后接配对或响应方会话（docs §5.2）。
part of 'lan_sync_service.dart';

/// 同时进行中的入站握手上限：超过的连接直接断开（防止局域网里有人刷连接）。
const int _kMaxIncomingHandshakes = 4;

/// 一条入站连接上可能出现的配对（核对码在策略回调里才知道）。
class _IncomingPairing {
  LanSyncPairing? pairing;
}

extension _Server on LanSyncService {
  /// 依次试首选端口、上次用过的端口、随机端口；都失败时服务端不起来（端口为
  /// null，信标不发），只打印日志。绑定期间不再需要网络（切到后台、关闭、
  /// 最后一个页面离开）时立即关掉。
  Future<void> _startServer() async {
    if (_server != null || _disposed) return;
    ServerSocket? bound;
    for (final port in <int>{hooks.preferredPort, ?_port, 0}) {
      if (_disposed || !_networkWanted) return;
      try {
        bound = await hooks.bindServer(port);
        break;
      } on Object catch (error) {
        debugPrint('LAN sync server bind $port failed: $error');
      }
    }
    if (bound == null) return;
    final server = bound;
    if (_disposed || !_networkWanted || _server != null) {
      await server.close();
      return;
    }
    _server = server;
    _port = server.port;
    _serverRecoverTimer?.cancel();
    _serverRecoverTimer = null;
    _serverSubscription = server.listen(
      _accept,
      onError: (Object error) => debugPrint('LAN sync server error: $error'),
      onDone: () => _onServerClosed(server),
    );
  }

  /// 监听套接字被系统意外关闭（网络栈重置、休眠恢复等）时自动重绑。
  void _onServerClosed(ServerSocket closed) {
    if (_disposed || !identical(_server, closed)) return;
    debugPrint('LAN sync server closed unexpectedly, scheduling rebind.');
    _server = null;
    _serverSubscription = null;
    _publish();
    if (!_networkWanted) return;
    _serverRecoverTimer?.cancel();
    _serverRecoverTimer = hooks.timer(timings.serverRecoverDelay, () {
      _serverRecoverTimer = null;
      if (!_disposed && _networkWanted && _server == null) {
        _updateNetwork();
      }
    });
  }

  Future<void> _stopServer() async {
    _serverRecoverTimer?.cancel();
    _serverRecoverTimer = null;
    for (final session in _rejecting.toList()) {
      session.cancel();
    }
    final server = _server;
    _server = null;
    await _serverSubscription?.cancel();
    _serverSubscription = null;
    await server?.close();
  }

  void _accept(Socket socket) {
    if (_disposed ||
        !_networkWanted ||
        _handshakesInFlight >= _kMaxIncomingHandshakes) {
      socket.destroy();
      return;
    }
    hooks.configureSocket(socket);
    _handshakesInFlight++;
    // 登记为后台任务：握手之后的配对存档、响应方会话与它结束后的记账都在
    // 里面，[LanSyncService.dispose] 等它写完。
    unawaited(
      _track(_handleIncoming(socket)).whenComplete(() => _handshakesInFlight--),
    );
  }

  Future<void> _handleIncoming(Socket socket) async {
    final slot = _IncomingPairing();
    String? remoteHost;
    try {
      remoteHost = socket.remoteAddress.address;
    } on Object {
      remoteHost = null;
    }
    try {
      final LanSyncHandshakeResult result;
      _handshaking.add(socket);
      try {
        result = await _handshake().respond(
          socket,
          LanSyncResponderPolicy(
            isTrusted: _isTrusted,
            confirmSas: (code, peer) => _confirmIncomingSas(code, peer, slot),
            consumeQrToken: _consumeQrToken,
          ),
        );
      } finally {
        _handshaking.remove(socket);
      }
      if (result.paired) {
        await _completeIncomingPairing(result, remoteHost, slot);
      } else {
        await _serveSession(result, remoteHost);
      }
    } on LanSyncHandshakeException catch (error) {
      final pairing = slot.pairing;
      pairing?._fail(_pairingFailure(error, pairing._cancelled));
    } on Object catch (error, stack) {
      debugPrint('LAN sync incoming connection failed: $error\n$stack');
      slot.pairing?._fail(LanSyncFailure.unknown);
    } finally {
      if (slot.pairing != null && identical(_pairing, slot.pairing)) {
        _pairing = null;
      }
    }
  }

  /// 传入的核对码配对：只在同步页打开（且没有别的配对）时交给用户，否则
  /// 直接拒绝——没有人在场核对数字，留着只会等到超时（规格 §5.2）。
  ///
  /// 正在关闭时同样拒绝：握手可能在关闭断开套接字之前就读到了对方的消息，
  /// 之后才走到这里；关闭已经应答过当时的 `_pairing`，这时再登记一个配对
  /// 只会让界面闪出一个马上失败的核对码面板。
  Future<bool> _confirmIncomingSas(
    String code,
    LanSyncPeerHello peer,
    _IncomingPairing slot,
  ) {
    if (_disposed ||
        _attachments == 0 ||
        _lifecycle != LanSyncAppLifecycle.foreground ||
        _pairing != null) {
      return Future<bool>.value(false);
    }
    final pairing = LanSyncPairing._(
      incoming: true,
      peerName: peer.name,
      platform: peer.platform,
    );
    slot.pairing = pairing;
    _pairing = pairing;
    final decision = pairing._awaitUser(code, peer.name);
    _emit(LanSyncPairingStarted(pairing));
    return decision;
  }

  /// 核销扫码令牌（同步完成检查与作废）；只在同步页打开且位于前台时接受，
  /// 用掉即换发新的一张。
  bool _consumeQrToken(String token) {
    if (_disposed ||
        _lifecycle != LanSyncAppLifecycle.foreground ||
        _attachments == 0) {
      return false;
    }
    final current = _token;
    if (current == null || !current.consume(token, now: _now())) return false;
    _issueQrTicket();
    return true;
  }

  Future<void> _completeIncomingPairing(
    LanSyncHandshakeResult result,
    String? remoteHost,
    _IncomingPairing slot,
  ) async {
    final peer = result.peer;
    await _savePairedPeer(
      peer,
      host: remoteHost,
      port: _presence[peer.deviceId]?.beacon.port,
    );
    await result.channel.close();
    final pairing = slot.pairing;
    if (pairing != null) {
      pairing._succeed(peer.deviceId);
      return;
    }
    // 扫码配对：令牌在握手里核销，配对到这里才算成立，直接以成功告知界面。
    _emit(
      LanSyncPairingStarted(
        LanSyncPairing._(
          incoming: true,
          peerName: peer.name,
          platform: peer.platform,
          initial: LanSyncPairingState(
            LanSyncPairingStatus.succeeded,
            peerId: peer.deviceId,
          ),
        ),
      ),
    );
  }

  /// 已配对设备发来的同步：握手完成后先不占 `_active`，直到真正收到发起方的
  /// `sync.hello` 再在 `claimOnHello` 里同步检查并原子占位（正有会话或正在编辑
  /// 时回 `busy`，不接受自动同步时回 `declined`）。这样发起方多网卡并行探测淘汰
  /// 的连接在被销毁前不会抢占 `_active` 而误拒胜出的那条连接。
  ///
  /// 收到 hello 后（含以 busy / declined 拒绝的）按这条连接更新对方的地址：
  /// 握手已认证对方身份，拒绝发生在 hello 之后、对方的服务端口已经拿到。
  Future<void> _serveSession(
    LanSyncHandshakeResult result,
    String? remoteHost,
  ) async {
    final peerId = result.peer.deviceId;
    final device = _store.peer(peerId);
    // 握手刚好在关闭期间完成：关闭已经取消过 `_active`，这里再占位就会有一个
    // 没人取消的会话，关闭得等它跑完。
    if (device == null || _disposed || !_networkWanted || !_syncActive) {
      await result.channel.close();
      return;
    }
    _ActiveSession? claimed;
    late final LanSyncSession session;
    session = LanSyncSession.responder(
      channel: result.channel,
      context: _sessionContext(),
      peer: LanSyncSessionPeer(
        deviceId: peerId,
        restoredPending: device.restoredPending,
      ),
      syncSettings: _syncSettings,
      acceptAutomatic: true,
      readRestoredPending: () =>
          _store.peer(peerId)?.restoredPending ?? device.restoredPending,
      claimOnHello: (LanSyncSessionHello hello) {
        final currentDevice = _store.peer(peerId);
        // 后台同步已关闭、本机不在允许联网的生命周期，或正在覆盖恢复重置同步状态时，
        // 无论对方发起的是手动还是自动同步，一律拒绝占位。
        if (_disposed ||
            !_networkWanted ||
            !_syncActive ||
            _restoresInFlight > 0 ||
            currentDevice == null) {
          return LanSyncRejectReason.busy;
        }
        _auto.sessionArrived(peerId, incoming: true);
        // 忙不忙的判断与占位之间不能有 await：否则一次出站同步可能插进来，两个
        // 会话并发使用同一个 SyncLocalState。
        if (_active != null || editing.isEditing()) {
          return LanSyncRejectReason.busy;
        }
        final prefs = _store.prefs;
        final acceptAutomatic =
            _supportsDiscovery &&
            _syncActive &&
            prefs.autoSync &&
            currentDevice.autoSync &&
            !currentDevice.needsAttention;
        if (hello.automatic && !acceptAutomatic) {
          return LanSyncRejectReason.declined;
        }
        final active = _active = _ActiveSession(
          peerId,
          role: LanSyncRole.responder,
          automatic: hello.automatic,
        );
        claimed = active;
        _rejecting.remove(session);
        active.attach(session, _publish);
        _refreshBackgroundNotice();
        unawaited(_setTransferLock(true));
        _publish();
        return null;
      },
      timeouts: timings.session,
    );
    Future<void> noteAddress() => _notePeerAddress(
      peerId,
      host: remoteHost,
      port: session.peerServerPort ?? _presence[peerId]?.beacon.port,
    );
    _rejecting.add(session);
    final LanSyncSessionResult outcome;
    try {
      outcome = await session.run();
    } finally {
      _rejecting.remove(session);
      final active = claimed;
      if (active != null) {
        if (identical(_active, active)) {
          _active = null;
        }
        active.finish();
        unawaited(_setTransferLock(false));
        _refreshBackgroundNotice();
        _publish();
      }
    }
    if (session.helloReceived) {
      await noteAddress();
    }
    if (claimed == null) return;
    await _notePeerHello(result.peer);
    await _finishSession(
      outcome,
      firstSync: (_store.peer(peerId)?.lastSyncAt ?? device.lastSyncAt) == null,
    );
    if (!_disposed) _auto.sessionIdle();
  }
}

/// 握手失败 → 配对 / 同步失败原因。[cancelledLocally] 为本机用户已放弃
/// （之后的任何失败都按取消处理）。
LanSyncFailure _pairingFailure(
  LanSyncHandshakeException error,
  bool cancelledLocally,
) {
  if (cancelledLocally) return LanSyncFailure.cancelled;
  return switch (error.reason) {
    LanSyncHandshakeFailure.versionMismatch =>
      LanSyncFailure.incompatibleVersion,
    LanSyncHandshakeFailure.untrusted ||
    LanSyncHandshakeFailure.badSignature ||
    LanSyncHandshakeFailure.commitmentMismatch ||
    LanSyncHandshakeFailure.fingerprintMismatch => LanSyncFailure.untrusted,
    LanSyncHandshakeFailure.sasRejected =>
      error.byPeer ? LanSyncFailure.declined : LanSyncFailure.cancelled,
    LanSyncHandshakeFailure.timeout => LanSyncFailure.timedOut,
    LanSyncHandshakeFailure.tokenRejected => LanSyncFailure.ticketExpired,
    LanSyncHandshakeFailure.protocolError => LanSyncFailure.protocolError,
    LanSyncHandshakeFailure.connectionClosed =>
      error.nothingReceived
          ? LanSyncFailure.unreachable
          : LanSyncFailure.connectionLost,
  };
}
