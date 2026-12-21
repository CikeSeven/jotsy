// 发现、在线表、本机地址、二维码与自动同步的接线，以及状态快照的拼装
// （lan_sync_service.dart 的一部分）。
part of 'lan_sync_service.dart';

extension _Discovery on LanSyncService {
  /// 后台保活是否激活：处于后台、用户开启“后台同步”且至少有一台已配对设备。
  /// 从没配对过的用户即使开启该选项也绝不碰网络或启动后台保活服务。
  bool get _backgroundActive =>
      _supportsBackground &&
      _lifecycle == LanSyncAppLifecycle.background &&
      _store.prefs.backgroundSync &&
      _store.data.value.peers.isNotEmpty;

  /// 是否需要开启原生后台保活（Android 前台服务 / macOS App Nap 豁免）：
  /// 只要有已配对设备且开启“后台同步”（且未分离）即在前台期间就位，避免
  /// Android 12+ 退到后台后再启动前台服务被系统拒绝。
  bool get _keepAliveWanted =>
      _supportsBackground &&
      !_disposed &&
      _lifecycle != LanSyncAppLifecycle.detached &&
      _store.prefs.backgroundSync &&
      _store.data.value.peers.isNotEmpty;

  /// 当前是否允许自动同步与接受对方发起的自动同步（前台，或已激活后台保活）。
  bool get _syncActive =>
      _lifecycle == LanSyncAppLifecycle.foreground || _backgroundActive;

  /// 服务端与发现该不该运行（docs §9）：
  /// - 前台：同步页打开或至少有一台已配对设备；
  /// - 后台：开启“后台同步”且至少有一台已配对设备；
  /// - 分离（应用退出）：一律停止。
  bool get _networkWanted =>
      _lifecycle != LanSyncAppLifecycle.detached &&
      ((_lifecycle == LanSyncAppLifecycle.foreground &&
              (_attachments > 0 || _store.data.value.peers.isNotEmpty)) ||
          _backgroundActive);

  /// 按 [_networkWanted] 起停服务端、发现与原生后台保活。串行执行：页面进出、
  /// 配对变化、前后台切换可能接连发生，而绑定是异步的，交错执行可能起两个
  /// 服务端或停掉刚起来的那个。每一步都按执行那一刻的状态判断。
  void _updateNetwork() {
    if (!_started || _disposed) return;
    if (!_supportsBackground && !_networkWanted) {
      _networkGeneration++;
      _cancelConnections();
    }
    _networkOp = _networkOp.then((_) => _applyNetwork()).catchError((
      Object error,
      StackTrace stack,
    ) {
      debugPrint('LAN sync network update failed: $error\n$stack');
    });
  }

  Future<void> _applyNetwork() async {
    if (_disposed) return;
    if (_networkWanted) {
      await _startServer();
    } else {
      await _stopServer();
      // 服务端停了，二维码上的端口已连不上（二维码只在同步页上显示）。
      _revokeQrTicket();
    }
    _updateDiscovery();
    await _syncBackgroundKeepAlive();
    _publish();
  }

  /// 发现跟随服务端：需要网络且服务端已起来时运行，同步页打开时 2 秒一拍，
  /// 前台自动模式 5 秒一拍，后台保活模式 6 秒一拍。“可被发现”关闭时只听不发
  /// （[LanSyncDiscovery.advertise]）：照常收信标、维护在线表，已配对设备
  /// 照样显示在线、上线照样触发自动同步，只是别人看不到本机——对方若是先发起
  /// 的一方，10 秒的双向重试让本机发起。
  void _updateDiscovery() {
    if (!_supportsDiscovery || !_started || _disposed) return;
    if (!_networkWanted || _server == null) {
      final discovery = _discovery;
      if (discovery != null) {
        unawaited(discovery.stop());
      }
      return;
    }
    final discovery = _discovery ??= _createDiscovery();
    discovery.advertise = _store.prefs.discoverable;
    _syncDiscoveryPeerHints(discovery);
    final interval = _attachments > 0
        ? timings.pageBeaconInterval
        : _lifecycle == LanSyncAppLifecycle.foreground
        ? timings.autoBeaconInterval
        : timings.backgroundBeaconInterval;
    unawaited(discovery.start(beacon: _beacon, interval: interval));
  }

  /// 把所有已配对设备的最近地址同步给发现层作为单播探测目标。
  void _syncDiscoveryPeerHints(LanSyncDiscovery discovery) {
    final hosts = <String>[
      for (final peer in _store.data.value.peers)
        if (peer.lastHost case final host?) host,
    ];
    discovery.setPeerHints(hosts);
  }

  LanSyncDiscovery _createDiscovery() {
    final discovery = hooks.discovery();
    discovery.peers.addListener(_onPresence);
    discovery.status.addListener(_publish);
    return discovery;
  }

  /// 每拍重新取：改名、端口变化下一拍就生效。
  LanSyncBeacon _beacon() => LanSyncBeacon(
    deviceId: _identity.deviceId,
    name: _deviceName,
    platform: hooks.platformId(),
    port: _server?.port ?? _port ?? kLanSyncPreferredPort,
    fingerprint: _identity.shortFingerprint,
    formatVersion: kSyncFormatVersion,
  );

  /// 在线表变化：新出现的已配对设备触发自动同步。
  void _onPresence() {
    final next = _discovery?.peers.value ?? const <String, LanSyncPresence>{};
    final before = _presence;
    _presence = next;
    for (final id in next.keys) {
      if (!before.containsKey(id) && _store.peer(id) != null) {
        _auto.peerOnline(id);
      }
    }
    _publish();
  }

  /// 本机地址：启动、回到前台、打开同步页时读，同步页打开期间定时再读
  /// （换了 Wi-Fi 时二维码与英雄卡跟着变）。读失败保留旧值。
  Future<void> _refreshAddresses() async {
    if (!_supportsDiscovery && (_disposed || !_networkWanted)) return;
    try {
      _addresses = List<String>.unmodifiable(await hooks.localAddresses());
    } on Object catch (error) {
      debugPrint('LAN sync local addresses unavailable: $error');
    }
  }

  /// 签发一张二维码（2 分钟一次性令牌），到期自动换发；被扫用掉时由
  /// `_consumeQrToken` 立即换发。只在前台且同步页打开、有局域网地址且服务端
  /// 运行时签发，否则为 null。
  LanSyncIssuedQr? _issueQrTicket() {
    _cancelQrTimer();
    final port = _server?.port;
    final hosts = _addresses.take(LanSyncQrPayload.maxHosts).toList();
    if (!_started ||
        _disposed ||
        _lifecycle != LanSyncAppLifecycle.foreground ||
        _attachments == 0 ||
        port == null ||
        hosts.isEmpty) {
      _token = null;
      _qr.value = null;
      return null;
    }
    final token = LanSyncQrToken.generate(now: _now());
    final String payload;
    try {
      payload = LanSyncQrPayload(
        hosts: hosts,
        port: port,
        deviceId: _identity.deviceId,
        fingerprint: _identity.fingerprint,
        token: token.value,
        name: _deviceName,
      ).encode();
    } on ArgumentError catch (error) {
      debugPrint('LAN sync QR payload rejected: $error');
      _token = null;
      _qr.value = null;
      return null;
    }
    _token = token;
    final issued = LanSyncIssuedQr(
      payload: payload,
      issuedAt: token.createdAt,
      expiresAt: token.expiresAt,
    );
    _qr.value = issued;
    _qrTimer = hooks.timer(LanSyncQrToken.validity, () {
      if (identical(_token, token)) _issueQrTicket();
    });
    return issued;
  }

  void _revokeQrTicket() {
    _cancelQrTimer();
    _token = null;
    _qr.value = null;
  }

  void _cancelQrTimer() {
    _qrTimer?.cancel();
    _qrTimer = null;
  }

  LanSyncAutoScheduler _createScheduler() => LanSyncAutoScheduler(
    localDeviceId: _identity.deviceId,
    canSync: _canAutoSync,
    isBusy: () => _active != null,
    isEditing: editing.isEditing,
    onlinePeers: () => [
      for (final id in _presence.keys)
        if (_store.peer(id) != null) id,
    ],
    start: (peerId) => unawaited(_syncWith(peerId, automatic: true)),
    timings: timings.auto,
    clock: hooks.clock,
    timer: hooks.timer,
  );

  /// 能否与 [peerId] 自动同步：前台或后台保活激活、全局与单设备开关、在线、
  /// 没有待处理的“需要确认”（那要用户手动处理）、不在编辑。
  bool _canAutoSync(String peerId) {
    final device = _store.peer(peerId);
    return !_disposed &&
        _syncActive &&
        _store.prefs.autoSync &&
        device != null &&
        device.autoSync &&
        !device.needsAttention &&
        _presence.containsKey(peerId) &&
        !editing.isEditing();
  }

  /// 同步范围内的表变了。会话期间（任一方向）的变化一律当作同步自己的写入
  /// 忽略：否则每次同步写完都会在去抖之后再触发一轮空同步。代价是会话
  /// 进行中用户的改动要等下一次触发才同步（会话通常只有几秒）。
  void _onTablesChanged(Set<TableUpdate> _) {
    if (_active != null) return;
    _auto.localDataChanged();
  }

  /// 由店、在线表、会话进度与页面引用计数重新拼出状态快照。
  void _publish() {
    if (!_started || _disposed) return;
    final data = _store.data.value;
    final sessions = _store.sessions.value;
    final status = _discovery?.status.value;
    final running = status?.running ?? false;
    _state.value = LanSyncEngineState(
      local: LanSyncLocalDevice(
        deviceId: _identity.deviceId,
        name: _deviceName,
        platform: hooks.platformId(),
        addresses: _addresses,
        port: _server?.port,
        discoverable: _supportsDiscovery && data.prefs.discoverable,
        discoveryListening: !running || status!.listening,
      ),
      peers: [
        for (final device in data.peers)
          _peerState(device, [
            for (final record in sessions)
              if (record.peerId == device.deviceId) record,
          ]),
      ],
      nearby: _attachments == 0
          ? const <LanSyncNearbyDevice>[]
          : [
              for (final presence in _presence.values)
                if (data.peer(presence.beacon.deviceId) == null)
                  LanSyncNearbyDevice(
                    deviceId: presence.beacon.deviceId,
                    name: presence.beacon.name,
                    platform: presence.beacon.platform,
                    address: presence.address.address,
                  ),
            ],
      autoSync: _supportsDiscovery && data.prefs.autoSync,
      backgroundSync: _supportsBackground && data.prefs.backgroundSync,
      syncSettings: data.prefs.syncSettings,
      searching: _attachments > 0 && running,
    );
  }

  LanSyncPeerState _peerState(
    LanSyncPairedDevice device,
    List<LanSyncSessionRecord> history,
  ) {
    final presence = _presence[device.deviceId];
    final active = _active;
    final mine = active != null && active.peerId == device.deviceId;
    return LanSyncPeerState(
      device: device,
      online: presence != null,
      address: presence?.address.address ?? device.lastHost,
      session: mine && active.visible ? active.progress.value : null,
      awaitingConfirmation:
          mine && (active.session?.pendingConfirmation?.isPending ?? false),
      history: history,
    );
  }
}
