// 出站连接：与已配对设备同步、核对码配对、按地址连接、扫码配对
// （lan_sync_service.dart 的一部分）。
part of 'lan_sync_service.dart';

typedef _Connected = ({Socket socket, String host, int port});
typedef _SyncedHandshake = ({
  LanSyncHandshakeResult handshake,
  String host,
  int port,
});

extension _Outgoing on LanSyncService {
  bool get _outgoingBlocked =>
      !_started || _disposed || (!_supportsBackground && !_networkWanted);

  /// 作为发起方与 [peerId] 同步。不是已配对设备、或已有会话在进行时返回
  /// null（不产生效果）。[established] 是按地址连接时已经握手成功的连接。
  ///
  /// 流程：本机在编辑 → 手动同步以 localEditing 结束（不连接）、自动同步
  /// 静默跳过；否则占住会话位置 → 连接（在线地址优先，其次上次的地址）→
  /// 握手 → 会话。连接与握手阶段的取消经销毁套接字生效。
  ///
  /// 整个过程（含会话结束后的记账）登记为后台任务，[LanSyncService.dispose]
  /// 等它写完再返回；已在关闭时不登记、直接返回 null。
  Future<LanSyncSessionResult?> _syncWith(
    String peerId, {
    required bool automatic,
    LanSyncHandshakeResult? established,
  }) {
    if (_outgoingBlocked) {
      return Future<LanSyncSessionResult?>.value();
    }
    return _track(
      _runSyncWith(peerId, automatic: automatic, established: established),
    );
  }

  Future<LanSyncSessionResult?> _runSyncWith(
    String peerId, {
    required bool automatic,
    LanSyncHandshakeResult? established,
  }) async {
    final device = _store.peer(peerId);
    if (!_started || _disposed || device == null || _active != null) {
      return null;
    }
    final startedAt = _now();
    final firstSync = device.lastSyncAt == null;
    if (editing.isEditing()) {
      if (automatic) return null;
      final result = _failedResult(
        peerId,
        startedAt,
        LanSyncFailure.localEditing,
        automatic: false,
      );
      await _finishSession(result, firstSync: firstSync);
      return result;
    }
    final active = _active = _ActiveSession(
      peerId,
      role: LanSyncRole.initiator,
      automatic: automatic,
    );
    _refreshBackgroundNotice();
    unawaited(_setTransferLock(true));
    _publish();
    final LanSyncSessionResult result;
    try {
      result = await _runOutgoing(device, active, startedAt, established);
    } finally {
      _active = null;
      active.finish();
      unawaited(_setTransferLock(false));
      _refreshBackgroundNotice();
      _publish();
    }
    await _finishSession(result, firstSync: firstSync);
    if (!_disposed) _auto.sessionIdle();
    return result;
  }

  Future<LanSyncSessionResult> _runOutgoing(
    LanSyncPairedDevice device,
    _ActiveSession active,
    DateTime startedAt,
    LanSyncHandshakeResult? established,
  ) async {
    LanSyncSessionResult failed(LanSyncFailure failure) => _failedResult(
      device.deviceId,
      startedAt,
      active.cancelRequested ? LanSyncFailure.cancelled : failure,
      automatic: active.automatic,
    );
    var handshake = established;
    if (handshake == null) {
      final outcome = await _connectAndHandshakeTarget(device, active);
      if (outcome.handshake == null) {
        return failed(outcome.failure ?? LanSyncFailure.unreachable);
      }
      handshake = outcome.handshake!;
      if (active.cancelRequested) {
        handshake.channel.destroy();
        return failed(LanSyncFailure.cancelled);
      }
      await _store.updatePeer(
        device.deviceId,
        (d) => d.copyWith(
          lastHost: () => outcome.host,
          lastPort: () => outcome.port,
        ),
      );
    }
    await _notePeerHello(handshake.peer);
    _auto.sessionArrived(device.deviceId, incoming: false);
    final session = LanSyncSession.initiator(
      channel: handshake.channel,
      context: _sessionContext(),
      peer: LanSyncSessionPeer(
        deviceId: device.deviceId,
        firstSync: device.lastSyncAt == null,
        restoredPending: device.restoredPending,
      ),
      automatic: active.automatic,
      syncSettings: _syncSettings,
      localLoserTitleSuffix: conflictTitleSuffix(_deviceName),
      remoteLoserTitleSuffix: conflictTitleSuffix(
        device.alias ?? handshake.peer.name,
      ),
      onConfirmation: _onConfirmation,
      timeouts: timings.session,
    );
    active.attach(session, _publish);
    return session.run();
  }

  /// 连接候选：在线时信标的主地址与同设备备用网卡地址在前，其次上次连上的地址，
  /// 以及默认端口兜底（对方上次因端口冲突退到随机端口、重启后恢复默认端口时可直接连上）。
  List<(String, int)> _targetsOf(LanSyncPairedDevice device) {
    final presence = _presence[device.deviceId];
    final targets = <(String, int)>[];
    void addTarget(String host, int port) {
      final candidate = (host, port);
      if (!targets.contains(candidate)) targets.add(candidate);
    }

    if (presence != null) {
      for (final addr in presence.allAddresses) {
        addTarget(addr.address, presence.beacon.port);
      }
    }
    final host = device.lastHost;
    final port = device.lastPort;
    if (host != null && port != null) {
      addTarget(host, port);
      if (hooks.preferredPort > 0 && port != hooks.preferredPort) {
        addTarget(host, hooks.preferredPort);
      }
    }
    return targets;
  }

  /// 面向已配对目标设备 [device] 的错峰并行连接 + 目标身份验证握手：
  /// 只有完成握手且对端 deviceId 与公钥精确匹配 [device] 时才算胜出，避免
  /// 旧 IP 被 DHCP 分给另一台同样已配对的设备时提前胜出并错把会话记到目标名下。
  Future<
    ({
      LanSyncHandshakeResult? handshake,
      String? host,
      int? port,
      LanSyncFailure? failure,
    })
  >
  _connectAndHandshakeTarget(
    LanSyncPairedDevice device,
    _ActiveSession active,
  ) async {
    final targets = _targetsOf(device);
    if (targets.isEmpty || active.cancelRequested) {
      return (
        handshake: null,
        host: null,
        port: null,
        failure: LanSyncFailure.unreachable,
      );
    }
    bool isTargetTrusted(String id, List<int> publicKey) =>
        device.matches(id, publicKey);

    final winner = Completer<_SyncedHandshake?>();
    final sockets = <Socket>{};
    Timer? stagger;
    var nextIndex = 0;
    var inFlight = 0;
    LanSyncFailure? targetFailure;

    void abortAllSockets() {
      for (final socket in sockets.toList()) {
        socket.destroy();
      }
      sockets.clear();
    }

    active.abortConnect = () {
      stagger?.cancel();
      stagger = null;
      abortAllSockets();
      if (!winner.isCompleted) winner.complete(null);
    };

    void finish(_SyncedHandshake? result) {
      stagger?.cancel();
      stagger = null;
      if (!winner.isCompleted) {
        winner.complete(result);
        abortAllSockets();
      }
    }

    late void Function() launchNext;
    launchNext = () {
      stagger?.cancel();
      stagger = null;
      if (winner.isCompleted) return;
      if (active.cancelRequested) {
        finish(null);
        return;
      }
      if (nextIndex >= targets.length) {
        if (inFlight == 0) finish(null);
        return;
      }
      final (host, port) = targets[nextIndex++];
      inFlight++;
      if (nextIndex < targets.length) {
        stagger = hooks.timer(timings.connectStagger, launchNext);
      }

      Future<void> attempt() async {
        Socket? socket;
        try {
          socket = await hooks.connect(host, port, timings.connectTimeout);
          if (winner.isCompleted || active.cancelRequested) {
            socket.destroy();
            return;
          }
          hooks.configureSocket(socket);
          sockets.add(socket);
          final result = await _handshake().initiate(
            socket,
            LanSyncSyncInitiation(isTrusted: isTargetTrusted),
          );
          sockets.remove(socket);
          if (winner.isCompleted || active.cancelRequested) {
            result.channel.destroy();
            return;
          }
          finish((handshake: result, host: host, port: port));
        } on LanSyncHandshakeException catch (error) {
          if (socket != null) sockets.remove(socket);
          final wrongPeer =
              error.peer != null && error.peer!.deviceId != device.deviceId;
          if (!wrongPeer) {
            final mapped = _pairingFailure(error, active.cancelRequested);
            if (mapped != LanSyncFailure.unreachable) {
              targetFailure ??= mapped;
            }
          } else {
            debugPrint(
              'LAN sync $host:$port answered as ${error.peer!.deviceId}, '
              'expected ${device.deviceId}; continuing race.',
            );
          }
        } on Object catch (error) {
          if (socket != null) sockets.remove(socket);
          debugPrint('LAN sync connect $host:$port failed: $error');
        } finally {
          inFlight--;
          if (!winner.isCompleted) {
            if (active.cancelRequested) {
              finish(null);
            } else if (nextIndex < targets.length) {
              launchNext();
            } else if (inFlight == 0) {
              finish(null);
            }
          }
        }
      }

      unawaited(attempt());
    };

    launchNext();
    final matched = await winner.future;
    active.abortConnect = null;
    if (matched == null) {
      return (
        handshake: null,
        host: null,
        port: null,
        failure: targetFailure ?? LanSyncFailure.unreachable,
      );
    }
    return (
      handshake: matched.handshake,
      host: matched.host,
      port: matched.port,
      failure: null,
    );
  }

  /// 并发错峰探测候选地址（Happy Eyeballs）：首选地址立刻连接；若在
  /// [LanSyncServiceTimings.connectStagger] 内未连通（如防火墙静默丢包）
  /// 则并行发起下一个候选；当前候选快速失败时不等错峰直接起下一个；首个连上
  /// 的胜出并立刻销毁其余迟到连接。
  Future<_Connected?> _connectAny(
    List<(String, int)> targets,
    bool Function() cancelled,
  ) async {
    if (targets.isEmpty || cancelled()) return null;
    if (targets.length == 1) {
      final (host, port) = targets.first;
      try {
        final socket = await hooks.connect(host, port, timings.connectTimeout);
        if (cancelled()) {
          socket.destroy();
          return null;
        }
        hooks.configureSocket(socket);
        return (socket: socket, host: host, port: port);
      } on Object catch (error) {
        debugPrint('LAN sync connect $host:$port failed: $error');
        return null;
      }
    }
    final winner = Completer<_Connected?>();
    Timer? stagger;
    var nextIndex = 0;
    var inFlight = 0;

    void finish(_Connected? result) {
      stagger?.cancel();
      stagger = null;
      if (!winner.isCompleted) winner.complete(result);
    }

    late void Function() launchNext;
    launchNext = () {
      stagger?.cancel();
      stagger = null;
      if (winner.isCompleted) return;
      if (cancelled()) {
        finish(null);
        return;
      }
      if (nextIndex >= targets.length) {
        if (inFlight == 0) finish(null);
        return;
      }
      final (host, port) = targets[nextIndex++];
      inFlight++;
      if (nextIndex < targets.length) {
        stagger = hooks.timer(timings.connectStagger, launchNext);
      }
      hooks
          .connect(host, port, timings.connectTimeout)
          .then(
            (Socket socket) {
              inFlight--;
              if (winner.isCompleted || cancelled()) {
                socket.destroy();
                if (!winner.isCompleted) finish(null);
                return;
              }
              hooks.configureSocket(socket);
              finish((socket: socket, host: host, port: port));
            },
            onError: (Object error) {
              inFlight--;
              debugPrint('LAN sync connect $host:$port failed: $error');
              if (winner.isCompleted) return;
              if (cancelled()) {
                finish(null);
                return;
              }
              if (nextIndex < targets.length) {
                launchNext();
              } else if (inFlight == 0) {
                finish(null);
              }
            },
          );
    };

    launchNext();
    return winner.future;
  }

  /// 按地址连接：先当作已配对设备握手——对方认得本机且本机认得对方就直接
  /// 同步；任一方不认得（untrusted）就改走核对码配对；连不上或其他失败以
  /// 失败的配对告知界面。
  Future<void> _connectManual(String host, int port) {
    if (_outgoingBlocked) return Future<void>.value();
    return _track(_runConnectManual(host, port));
  }

  Future<void> _runConnectManual(String host, int port) async {
    final generation = _networkGeneration;
    bool cancelled() => _outgoingBlocked || generation != _networkGeneration;
    final connected = await _connectAny([(host, port)], cancelled);
    if (cancelled()) {
      connected?.socket.destroy();
      return;
    }
    if (connected == null) {
      _emitFailedPairing(host, LanSyncFailure.unreachable);
      return;
    }
    final LanSyncHandshakeResult result;
    // 握手期间归关闭管：关闭时断开它（与入站握手同一份集合）。
    _handshaking.add(connected.socket);
    try {
      result = await _handshake().initiate(
        connected.socket,
        LanSyncSyncInitiation(isTrusted: _isTrusted),
      );
    } on LanSyncHandshakeException catch (error) {
      if (cancelled()) return;
      if (error.reason == LanSyncHandshakeFailure.untrusted) {
        final peer = error.peer;
        _startOutgoingPairing(
          name: peer?.name ?? host,
          platform: peer?.platform ?? 'unknown',
          targets: [(host, port)],
          initiation: _sasInitiation,
        );
      } else {
        _emitFailedPairing(host, _pairingFailure(error, false));
      }
      return;
    } finally {
      _handshaking.remove(connected.socket);
    }
    final peerId = result.peer.deviceId;
    await _store.updatePeer(
      peerId,
      (d) => d.copyWith(lastHost: () => host, lastPort: () => port),
    );
    if (cancelled()) {
      result.channel.destroy();
      return;
    }
    final outcome = await _syncWith(
      peerId,
      automatic: false,
      established: result,
    );
    if (outcome == null) await result.channel.close();
  }

  LanSyncInitiation _sasInitiation(LanSyncPairing pairing) => LanSyncSasPairing(
    confirmSas: (code, peer) => pairing._awaitUser(code, peer.name),
  );

  /// 开始一次出站配对；同一时刻只能有一个配对，已有时以 busy 失败告知。
  LanSyncPairing _startOutgoingPairing({
    required String name,
    required String platform,
    required List<(String, int)> targets,
    required LanSyncInitiation Function(LanSyncPairing pairing) initiation,
  }) {
    if (_pairing != null || _outgoingBlocked) {
      return _emitFailedPairing(name, LanSyncFailure.busy, platform: platform);
    }
    final pairing = _pairing = LanSyncPairing._(
      incoming: false,
      peerName: name,
      platform: platform,
    );
    _emit(LanSyncPairingStarted(pairing));
    unawaited(
      _track(
        _runOutgoingPairing(pairing, targets, initiation(pairing)),
      ).whenComplete(() {
        if (identical(_pairing, pairing)) _pairing = null;
      }),
    );
    return pairing;
  }

  Future<void> _runOutgoingPairing(
    LanSyncPairing pairing,
    List<(String, int)> targets,
    LanSyncInitiation initiation,
  ) async {
    if (initiation is LanSyncQrPairing) {
      final outcome = await _connectAndHandshakeQr(
        pairing,
        targets,
        initiation,
      );
      final result = outcome.handshake;
      if (result == null || pairing._cancelled) {
        result?.channel.destroy();
        pairing._fail(
          pairing._cancelled
              ? LanSyncFailure.cancelled
              : outcome.failure ?? LanSyncFailure.unreachable,
        );
        return;
      }
      await _savePairedPeer(
        result.peer,
        host: outcome.host,
        port: outcome.port,
      );
      await result.channel.close();
      pairing._peerName = result.peer.name;
      pairing._succeed(result.peer.deviceId);
      return;
    }
    final connected = await _connectAny(targets, () => pairing._cancelled);
    if (connected == null || pairing._cancelled) {
      connected?.socket.destroy();
      pairing._fail(
        pairing._cancelled
            ? LanSyncFailure.cancelled
            : LanSyncFailure.unreachable,
      );
      return;
    }
    pairing._onCancel = connected.socket.destroy;
    try {
      final result = await _handshake().initiate(connected.socket, initiation);
      pairing._onCancel = null;
      await _savePairedPeer(
        result.peer,
        host: connected.host,
        port: connected.port,
      );
      await result.channel.close();
      pairing._peerName = result.peer.name;
      pairing._succeed(result.peer.deviceId);
    } on LanSyncHandshakeException catch (error) {
      pairing._fail(_pairingFailure(error, pairing._cancelled));
    }
  }

  /// 扫码配对的错峰并行连接与身份验证握手：
  /// 在选定目标前，候选连接须通过二维码中的指纹校验与对端 Ed25519 签名校验；
  /// 首个通过校验的目标经 `claimToken` 独占一次性令牌后，立即销毁其余连接并仅在
  /// 该连接上出示令牌，避免被其他 TCP 服务抢先胜出或并发重复核销令牌。
  Future<
    ({
      LanSyncHandshakeResult? handshake,
      String? host,
      int? port,
      LanSyncFailure? failure,
    })
  >
  _connectAndHandshakeQr(
    LanSyncPairing pairing,
    List<(String, int)> targets,
    LanSyncQrPairing qr,
  ) async {
    if (targets.isEmpty || pairing._cancelled) {
      return (
        handshake: null,
        host: null,
        port: null,
        failure: pairing._cancelled
            ? LanSyncFailure.cancelled
            : LanSyncFailure.unreachable,
      );
    }
    final winner = Completer<_SyncedHandshake?>();
    final sockets = <Socket>{};
    Timer? stagger;
    var nextIndex = 0;
    var inFlight = 0;
    var tokenClaimed = false;
    LanSyncFailure? verifiedFailure;
    LanSyncFailure? fallbackFailure;

    void abortSockets({Socket? keep}) {
      for (final socket in sockets.toList()) {
        if (identical(socket, keep)) continue;
        socket.destroy();
        sockets.remove(socket);
      }
    }

    void finish(_SyncedHandshake? result) {
      stagger?.cancel();
      stagger = null;
      if (!winner.isCompleted) {
        winner.complete(result);
        abortSockets();
      }
    }

    pairing._onCancel = () {
      stagger?.cancel();
      stagger = null;
      tokenClaimed = true;
      abortSockets();
      if (!winner.isCompleted) winner.complete(null);
    };

    late void Function() launchNext;
    launchNext = () {
      stagger?.cancel();
      stagger = null;
      if (winner.isCompleted || tokenClaimed) return;
      if (pairing._cancelled) {
        finish(null);
        return;
      }
      if (nextIndex >= targets.length) {
        if (inFlight == 0) finish(null);
        return;
      }
      final (host, port) = targets[nextIndex++];
      inFlight++;
      if (nextIndex < targets.length) {
        stagger = hooks.timer(timings.connectStagger, launchNext);
      }

      Future<void> attempt() async {
        Socket? socket;
        var claimedHere = false;
        try {
          socket = await hooks.connect(host, port, timings.connectTimeout);
          if (winner.isCompleted || tokenClaimed || pairing._cancelled) {
            socket.destroy();
            return;
          }
          hooks.configureSocket(socket);
          sockets.add(socket);
          final candidateSocket = socket;
          final result = await _handshake().initiate(
            candidateSocket,
            LanSyncQrPairing(
              fingerprint: qr.fingerprint,
              token: qr.token,
              claimToken: () {
                if (tokenClaimed || winner.isCompleted || pairing._cancelled) {
                  return false;
                }
                tokenClaimed = true;
                claimedHere = true;
                stagger?.cancel();
                stagger = null;
                abortSockets(keep: candidateSocket);
                return true;
              },
            ),
          );
          sockets.remove(candidateSocket);
          if (winner.isCompleted || pairing._cancelled) {
            result.channel.destroy();
            return;
          }
          finish((handshake: result, host: host, port: port));
        } on LanSyncHandshakeException catch (error) {
          if (socket != null) sockets.remove(socket);
          final mapped = _pairingFailure(error, pairing._cancelled);
          if (claimedHere) {
            verifiedFailure = mapped;
          } else if (!tokenClaimed && mapped != LanSyncFailure.unreachable) {
            final strong =
                mapped == LanSyncFailure.incompatibleVersion ||
                mapped == LanSyncFailure.untrusted ||
                mapped == LanSyncFailure.ticketExpired;
            if (strong || fallbackFailure == null) {
              fallbackFailure = mapped;
            }
          }
        } on Object catch (error) {
          if (socket != null) sockets.remove(socket);
          debugPrint('LAN sync QR connect $host:$port failed: $error');
        } finally {
          inFlight--;
          if (!winner.isCompleted) {
            if (pairing._cancelled || claimedHere) {
              finish(null);
            } else if (!tokenClaimed && nextIndex < targets.length) {
              launchNext();
            } else if (inFlight == 0) {
              finish(null);
            }
          }
        }
      }

      unawaited(attempt());
    };

    launchNext();
    final matched = await winner.future;
    pairing._onCancel = null;
    if (matched == null) {
      return (
        handshake: null,
        host: null,
        port: null,
        failure: pairing._cancelled
            ? LanSyncFailure.cancelled
            : verifiedFailure ?? fallbackFailure ?? LanSyncFailure.unreachable,
      );
    }
    return (
      handshake: matched.handshake,
      host: matched.host,
      port: matched.port,
      failure: null,
    );
  }

  /// 扫码：不是 Jotsy 的码返回 false、什么都不做；Jotsy 的码但版本不支持或
  /// 损坏，以失败的配对告知；否则按码上的地址逐个连接、扫码配对。
  bool _connectQr(String text) {
    final LanSyncQrPayload payload;
    try {
      payload = LanSyncQrPayload.decode(text.trim());
    } on LanSyncQrFormatException catch (error) {
      if (error.error == LanSyncQrError.notLanSync) return false;
      _emitFailedPairing(
        '',
        error.error == LanSyncQrError.unsupportedVersion
            ? LanSyncFailure.incompatibleVersion
            : LanSyncFailure.protocolError,
      );
      return true;
    }
    _startOutgoingPairing(
      name: payload.name,
      platform: 'unknown',
      targets: [for (final host in payload.hosts) (host, payload.port)],
      initiation: (_) => LanSyncQrPairing(
        fingerprint: payload.fingerprint,
        token: payload.token,
      ),
    );
    return true;
  }

  LanSyncPairing _emitFailedPairing(
    String name,
    LanSyncFailure failure, {
    String platform = 'unknown',
  }) {
    final pairing = LanSyncPairing._(
      incoming: false,
      peerName: name,
      platform: platform,
      initial: LanSyncPairingState(
        LanSyncPairingStatus.failed,
        failure: failure,
      ),
    );
    _emit(LanSyncPairingStarted(pairing));
    return pairing;
  }
}
