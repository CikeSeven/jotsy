// 局域网同步的跨平台原生桥接与 TCP 套接字调优（docs/lan_sync.md §5.1、§5.2、§9）。
//
// 职责边界：
// - 输入：同步服务生命周期与传输状态（是否保持后台运行、Android 前台服务通知文案、
//   是否处于活跃传输中）、以及需要调优的 TCP [Socket]；
// - 输出：[systemEvents]（操作系统发来的网络变化 / 休眠唤醒事件）、Android 电池优化
//   状态查询与系统设置跳转结果；
// - 副作用：经 `com.jotsy.diary/lan_sync` 通道与各平台原生端通信（Android 前台服务
//   + WifiLock / WakeLock + 网络 / 唤醒监听；macOS App Nap 豁免 + NWPathMonitor +
//   didWake；Windows 防休眠 + IP 变化 + WM_POWERBROADCAST；Linux GNetworkMonitor +
//   logind PrepareForSleep）；为 TCP 套接字设置 `TCP_NODELAY` 与 `SO_KEEPALIVE`。
//
// 所有原生通道调用与底层套接字选项都做容错兜底：测试环境、缺失通道或受限系统上
// 静默降级，绝不向业务层抛错。
import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'lan_sync_network.dart';

/// 操作系统上报的网络或电源状态事件。
enum LanSyncSystemEvent {
  /// 网络接口、默认路由或 Wi-Fi 状态发生变化（切换 Wi-Fi、DHCP 续约、开关 VPN）。
  networkChanged,

  /// 设备从休眠 / 待机 / Doze 状态唤醒。
  systemWake,
}

/// Android 后台局域网同步前台服务的常驻通知文案（应用内语言可与系统不同，
/// 所以由 Dart 侧按当前语言构造并下发）。
@immutable
class LanSyncServiceNotice {
  const LanSyncServiceNotice({
    required this.channelName,
    required this.title,
    required this.text,
  });

  /// 通知渠道名称（系统通知设置里展示）。
  final String channelName;

  /// 常驻通知标题（如“局域网同步运行中”）。
  final String title;

  /// 常驻通知正文（如“后台保持在线，随时可同步”或“正在与「X」同步…”）。
  final String text;

  Map<String, Object> toArguments() => <String, Object>{
    'channelName': channelName,
    'title': title,
    'text': text,
  };

  @override
  bool operator ==(Object other) =>
      other is LanSyncServiceNotice &&
      other.channelName == channelName &&
      other.title == title &&
      other.text == text;

  @override
  int get hashCode => Object.hash(channelName, title, text);
}

/// 跨平台原生桥接：共享 `com.jotsy.diary/lan_sync` 通道，处理后台保活、
/// 活跃传输防休眠、Android 电池优化引导，以及原生反向推送的网络 / 唤醒事件。
class LanSyncPlatformBridge {
  LanSyncPlatformBridge({
    MethodChannel? channel,
    bool? enabled,
    bool? isAndroid,
  }) : _channel =
           channel ?? const MethodChannel(LanSyncNativeChannel.channelName),
       _enabled =
           enabled ??
           (!kIsWeb &&
               (Platform.isAndroid ||
                   Platform.isLinux ||
                   Platform.isWindows ||
                   Platform.isMacOS)),
       _isAndroid = isAndroid ?? (!kIsWeb && Platform.isAndroid);

  /// 进程级单例；测试可注入自定义实例到 `LanSyncServiceHooks`。
  static LanSyncPlatformBridge instance = LanSyncPlatformBridge();

  final MethodChannel _channel;
  final bool _enabled;
  final bool _isAndroid;
  final StreamController<LanSyncSystemEvent> _events =
      StreamController<LanSyncSystemEvent>.broadcast();
  final ValueNotifier<bool> _windowHidden = ValueNotifier<bool>(false);
  bool _handlerAttached = false;

  /// 原生端推送的网络变化 / 休眠唤醒事件流。首次读取时幂等挂载通道回调。
  Stream<LanSyncSystemEvent> get systemEvents {
    ensureAttached();
    return _events.stream;
  }

  /// 原生窗口是否因系统外壳遮蔽而不可见（例如 Windows 切换虚拟桌面触发
  /// `DWMWA_CLOAKED`；普通同桌面失焦为 false）。首次读取时幂等挂载通道回调。
  ValueListenable<bool> get windowHidden {
    ensureAttached();
    return _windowHidden;
  }

  /// 幂等挂载原生 → Dart 反向回调（未初始化绑定或测试环境下静默跳过）。
  void ensureAttached() {
    if (!_enabled || _handlerAttached) return;
    try {
      _channel.setMethodCallHandler(_handleNativeCall);
      _handlerAttached = true;
    } on Object {
      // 纯 Dart 单测未初始化 ServicesBinding 时静默跳过。
    }
  }

  Future<Object?> _handleNativeCall(MethodCall call) async {
    switch (call.method) {
      case 'onNetworkChanged':
        if (!_events.isClosed) {
          _events.add(LanSyncSystemEvent.networkChanged);
        }
      case 'onSystemWake':
        if (!_events.isClosed) {
          _events.add(LanSyncSystemEvent.systemWake);
        }
      case 'onWindowVisibilityChanged':
        final args = call.arguments;
        if (args is Map) {
          _windowHidden.value =
              args['hidden'] == true || args['cloaked'] == true;
        }
    }
    return null;
  }

  /// 开启或关闭后台同步原生保活：
  /// - Android：启动 / 停止 `connectedDevice` 类型前台服务（须在前台期间开启）；
  /// - macOS：开启 / 结束 `ProcessInfo.beginActivity`（禁止 App Nap 节流，
  ///   同时允许系统正常空闲休眠）；
  /// - Linux / Windows：进程本身不受后台冻结，原生侧返回成功即可。
  Future<bool> setBackgroundKeepAlive({
    required bool enabled,
    LanSyncServiceNotice? notice,
  }) async {
    if (!_enabled) return false;
    final args = <String, Object?>{
      'enabled': enabled,
      if (notice != null) ...notice.toArguments(),
    };
    return await _invoke<bool>('setBackgroundKeepAlive', args) ?? false;
  }

  /// 刷新 Android 前台服务通知文案（仅通知更新，不重启服务，后台也可安全调用）。
  Future<void> updateBackgroundNotice(LanSyncServiceNotice notice) async {
    if (!_isAndroid) return;
    await _invoke<void>('updateBackgroundNotice', notice.toArguments());
  }

  /// 标记当前是否正在进行同步传输：
  /// - Android：持有 / 释放低延迟 `WifiLock` 与带安全超时的部分 `WakeLock`；
  /// - macOS：持有 / 释放 `.idleSystemSleepDisabled` 防止传输途中系统休眠；
  /// - Windows：调用 `SetThreadExecutionState` 防止传输途中进入待机；
  /// - Linux：空操作。
  Future<void> setTransferActive(bool active) async {
    if (!_enabled) return;
    await _invoke<void>('setTransferActive', <String, Object>{
      'active': active,
    });
  }

  /// Android：是否已忽略电池优化（后台不被 Doze / 系统策略强行限制）。
  /// 非 Android 或无法查询时返回 null。
  Future<bool?> isIgnoringBatteryOptimizations() async {
    if (!_isAndroid) return null;
    return _invoke<bool>('isIgnoringBatteryOptimizations');
  }

  /// Android：引导用户为本应用关闭电池优化。
  Future<bool> requestIgnoreBatteryOptimizations() async {
    if (!_isAndroid) return false;
    return await _invoke<bool>('requestIgnoreBatteryOptimizations') ?? false;
  }

  /// Android：打开厂商自启动 / 后台运行权限页（回落到应用详情页）。
  Future<bool> openAutoStartSettings() async {
    if (!_isAndroid) return false;
    return await _invoke<bool>('openAutoStartSettings') ?? false;
  }

  Future<T?> _invoke<T>(String method, [Object? arguments]) async {
    if (!_enabled) return null;
    try {
      return await _channel.invokeMethod<T>(method, arguments);
    } on MissingPluginException {
      return null;
    } on PlatformException catch (error) {
      debugPrint('LanSyncPlatformBridge.$method failed: ${error.message}');
      return null;
    } on Object {
      // 未初始化 ServicesBinding 的纯 Dart 测试环境静默降级。
      return null;
    }
  }
}

/// 为局域网同步的 TCP 套接字启用低延迟与内核保活参数（全部容错，绝不抛错）。
///
/// - `TCP_NODELAY`：消除 Nagle + 延迟 ACK 造成的每轮 40–200ms 停顿，加速握手、
///   小控制帧与 `sync.ping` 心跳；
/// - `SO_KEEPALIVE` + 平台保活探测参数（Linux / Android 额外开启
///   `TCP_USER_TIMEOUT = 25s`）：Wi-Fi 静默断网形成半开连接时，由内核在约
///   25–30 秒内中断阻塞中的读写，而不是等系统默认的 15 分钟重传超时。
void configureLanSyncSocket(Socket socket) {
  try {
    socket.setOption(SocketOption.tcpNoDelay, true);
  } on Object {
    // 假套接字或不支持的平台静默跳过。
  }
  if (kIsWeb) return;
  if (Platform.isLinux || Platform.isAndroid) {
    // SOL_SOCKET = 1, SO_KEEPALIVE = 9
    _tryRawInt(socket, 1, 9, 1);
    // IPPROTO_TCP = 6: TCP_KEEPIDLE = 4, TCP_KEEPINTVL = 5, TCP_KEEPCNT = 6
    _tryRawInt(socket, 6, 4, 15);
    _tryRawInt(socket, 6, 5, 5);
    _tryRawInt(socket, 6, 6, 3);
    // TCP_USER_TIMEOUT = 18 (milliseconds)
    _tryRawInt(socket, 6, 18, 25000);
  } else if (Platform.isMacOS) {
    // SOL_SOCKET = 0xffff, SO_KEEPALIVE = 0x0008
    _tryRawInt(socket, 0xffff, 0x0008, 1);
    // IPPROTO_TCP = 6: TCP_KEEPALIVE = 0x10, TCP_KEEPINTVL = 0x101, TCP_KEEPCNT = 0x102
    _tryRawInt(socket, 6, 0x10, 15);
    _tryRawInt(socket, 6, 0x101, 5);
    _tryRawInt(socket, 6, 0x102, 3);
  } else if (Platform.isWindows) {
    // SOL_SOCKET = 0xffff, SO_KEEPALIVE = 0x0008
    _tryRawInt(socket, 0xffff, 0x0008, 1);
    // Win10 1709+: IPPROTO_TCP = 6, TCP_KEEPIDLE = 3, TCP_KEEPCNT = 16, TCP_KEEPINTVL = 17
    _tryRawInt(socket, 6, 3, 15);
    _tryRawInt(socket, 6, 17, 5);
    _tryRawInt(socket, 6, 16, 3);
  }
}

void _tryRawInt(Socket socket, int level, int option, int value) {
  try {
    socket.setRawOption(RawSocketOption.fromInt(level, option, value));
  } on Object {
    // 旧版系统不支持该选项时忽略。
  }
}
