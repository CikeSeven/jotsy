import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/services/lan_sync/lan_sync_network.dart';
import 'package:node_diary/core/services/lan_sync/lan_sync_platform_bridge.dart';

import 'lan_sync_test_support.dart';

LanSyncInterfaceInfo _iface(String name, List<String> addresses) =>
    LanSyncInterfaceInfo(name, [for (final a in addresses) InternetAddress(a)]);

List<String> _rank(List<LanSyncInterfaceInfo> interfaces) => [
  for (final address in rankLanSyncAddresses(interfaces)) address.address,
];

/// 在默认测试信使上挂一个假通道，测试结束时摘掉。
void _mockChannel(
  MethodChannel channel,
  Future<Object?> Function(MethodCall call) handler,
) {
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(channel, handler);
  addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('rankLanSyncAddresses', () {
    test('只保留私有 IPv4', () {
      expect(
        _rank([
          _iface('wlan0', [
            '192.168.1.20',
            '8.8.8.8',
            '172.15.0.1',
            '172.16.0.1',
            '172.31.255.1',
            '172.32.0.1',
            '10.0.0.5',
            '169.254.3.4',
            '127.0.0.1',
          ]),
        ]),
        ['192.168.1.20', '172.16.0.1', '172.31.255.1', '10.0.0.5'],
      );
    });

    test('Wi-Fi / 以太网在前、VPN 在后、虚拟网桥与蜂窝排除', () {
      expect(
        _rank([
          _iface('tun0', ['10.8.0.2']),
          _iface('docker0', ['172.17.0.1']),
          _iface('br-1a2b3c', ['172.18.0.1']),
          _iface('veth12ab', ['172.19.0.1']),
          _iface('rmnet_data0', ['10.120.3.4']),
          _iface('usb0', ['192.168.42.129']),
          _iface('enp3s0', ['192.168.1.10']),
          _iface('wlan0', ['192.168.1.11']),
          _iface('ztabcdef', ['10.147.17.5']),
        ]),
        [
          '192.168.1.10',
          '192.168.1.11',
          '192.168.42.129',
          '10.8.0.2',
          '10.147.17.5',
        ],
      );
    });

    test('认得 Windows 的友好名，排除 Hyper-V 与 VMware 虚拟网卡', () {
      expect(
        _rank([
          _iface('vEthernet (WSL)', ['172.20.0.1']),
          _iface('VMware Network Adapter VMnet8', ['192.168.80.1']),
          _iface('以太网 2', ['192.168.0.8']),
          _iface('Wi-Fi', ['192.168.0.9']),
          _iface('OpenVPN TAP-Windows6', ['10.9.0.2']),
        ]),
        ['192.168.0.8', '192.168.0.9', '10.9.0.2'],
      );
    });

    test('重复地址只留第一次出现', () {
      expect(
        _rank([
          _iface('wlan0', ['192.168.1.11']),
          _iface('eth0', ['192.168.1.11']),
        ]),
        ['192.168.1.11'],
      );
    });

    test('IPv6 不算私有 IPv4', () {
      expect(isLanSyncPrivateIPv4(InternetAddress('fd00::1')), isFalse);
    });

    test('真实接口列表不抛错', () async {
      final addresses = await lanSyncLocalAddresses();
      expect(addresses.every(isLanSyncPrivateIPv4), isTrue);
    });
  });

  group('按网卡的子网广播', () {
    // 本机实测的 /proc/net/route：Wi-Fi /24、docker0 /16、Clash TUN /30。
    const procNetRoute =
        'Iface\tDestination\tGateway \tFlags\tRefCnt\tUse\tMetric\tMask'
        '\t\tMTU\tWindow\tIRTT\n'
        'wlp131s0f0\t00000000\t0564A8C0\t0003\t0\t0\t20600\t00000000'
        '\t0\t0\t0\n'
        'docker0\t000011AC\t00000000\t0001\t0\t0\t0\t0000FFFF\t0\t0\t0\n'
        'wlp131s0f0\t0064A8C0\t00000000\t0001\t0\t0\t600\t00FFFFFF'
        '\t0\t0\t0\n'
        'Meta\t000012C6\t00000000\t0001\t0\t0\t0\tFCFFFFFF\t0\t0\t0\n'
        'bad line\n';

    test('解析 /proc/net/route 的直连路由（跳过默认路由与坏行）', () {
      final routes = parseLanSyncProcNetRoute(procNetRoute);
      expect(
        [
          for (final route in routes)
            '${route.interface} ${route.network.toRadixString(16)}/'
                '${route.prefixLength}',
        ],
        ['docker0 ac110000/16', 'wlp131s0f0 c0a86400/24', 'Meta c6120000/30'],
      );
    });

    test('按路由的前缀算广播地址，没有路由时按 /24', () {
      final result = lanSyncBroadcastsOf(
        [
          _iface('wlp131s0f0', ['192.168.100.199']),
          _iface('eth1', ['10.1.2.3']),
        ],
        routes: [
          ...parseLanSyncProcNetRoute(procNetRoute),
          const LanSyncOnLinkRoute('eth1', 0x0A000000, 8),
          const LanSyncOnLinkRoute('eth1', 0x0A010000, 16),
        ],
      );
      expect(
        [for (final r in result) '${r.local.address} → ${r.broadcast.address}'],
        ['192.168.100.199 → 192.168.100.255', '10.1.2.3 → 10.1.255.255'],
      );
      expect(
        lanSyncBroadcastsOf([
          _iface('Wi-Fi', ['172.20.5.9']),
        ]).single.broadcast.address,
        '172.20.5.255',
      );
    });

    test('跳过 VPN、虚拟网桥、公网地址与 /31 以上的前缀', () {
      final result = lanSyncBroadcastsOf(
        [
          _iface('tun0', ['172.19.0.1']),
          _iface('docker0', ['172.17.0.1']),
          _iface('Meta', ['198.18.0.1']),
          _iface('tailscale0', ['100.126.80.17']),
          _iface('usb0', ['192.168.42.10']),
        ],
        routes: const [LanSyncOnLinkRoute('usb0', 0xC0A82A0A, 32)],
      );
      expect(result, isEmpty);
    });

    test('真实接口不抛错', () async {
      final result = await lanSyncInterfaceBroadcasts();
      expect(result.every((r) => isLanSyncPrivateIPv4(r.local)), isTrue);
    });
  });

  group('设备名', () {
    test('主机名去掉域后缀并截断', () {
      expect(
        cleanLanSyncHostname('Johns-MacBook-Pro.local'),
        'Johns-MacBook-Pro',
      );
      expect(cleanLanSyncHostname('  pc.corp.example  '), 'pc');
      expect(
        cleanLanSyncHostname('a' * 60).length,
        kLanSyncDeviceNameMaxLength,
      );
    });

    test('桌面取主机名，取不到时用平台名', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final channel = LanSyncNativeChannel(isAndroid: false);
      expect(
        await lanSyncDefaultDeviceName(
          channel: channel,
          hostname: () => 'desk.lan',
        ),
        'desk',
      );
      expect(
        await lanSyncDefaultDeviceName(channel: channel, hostname: () => ''),
        'Linux',
      );
      expect(
        await lanSyncDefaultDeviceName(
          channel: channel,
          hostname: () => throw const OSError('no host'),
        ),
        'Linux',
      );
    });

    test('Android 取原生设备名，取不到时用平台名', () async {
      const methodChannel = MethodChannel('test/lan_sync_name');
      String? nativeName = '  小米 14  ';
      _mockChannel(methodChannel, (call) async {
        return call.method == 'deviceName' ? nativeName : null;
      });
      final channel = LanSyncNativeChannel(
        channel: methodChannel,
        isAndroid: true,
      );
      expect(await lanSyncDefaultDeviceName(channel: channel), '小米 14');
      nativeName = null;
      expect(await lanSyncDefaultDeviceName(channel: channel), 'Android');
    });
  });

  group('LanSyncNativeChannel', () {
    test('非 Android 时不调用通道', () async {
      const methodChannel = MethodChannel('test/lan_sync_off');
      var calls = 0;
      _mockChannel(methodChannel, (call) async {
        calls++;
        return true;
      });
      final channel = LanSyncNativeChannel(
        channel: methodChannel,
        isAndroid: false,
      );
      expect(channel.isAvailable, isFalse);
      expect(await channel.acquireMulticastLock(), isFalse);
      await channel.releaseMulticastLock();
      expect(await channel.deviceName(), isNull);
      expect(await channel.noBackupDirectory(), isNull);
      expect(calls, 0);
    });

    test('宿主机上的默认实例是空操作', () async {
      // 测试在桌面宿主机上运行，运行时 Platform 不是 Android。
      final channel = LanSyncNativeChannel();
      expect(channel.isAvailable, isFalse);
      expect(await channel.acquireMulticastLock(), isFalse);
      expect(await channel.noBackupDirectory(), isNull);
    });

    test('Android 上通道缺失或原生报错当作不可用', () async {
      final missing = LanSyncNativeChannel(
        channel: const MethodChannel('test/lan_sync_missing'),
        isAndroid: true,
      );
      expect(await missing.acquireMulticastLock(), isFalse);
      await missing.releaseMulticastLock();
      expect(await missing.deviceName(), isNull);
      expect(await missing.noBackupDirectory(), isNull);

      const failing = MethodChannel('test/lan_sync_error');
      _mockChannel(failing, (call) async {
        throw PlatformException(code: 'boom');
      });
      final erroring = LanSyncNativeChannel(channel: failing, isAndroid: true);
      expect(await erroring.acquireMulticastLock(), isFalse);
      expect(await erroring.noBackupDirectory(), isNull);
    });

    test('Android 上返回原生结果', () async {
      const methodChannel = MethodChannel('test/lan_sync_on');
      final calls = <String>[];
      _mockChannel(methodChannel, (call) async {
        calls.add(call.method);
        return switch (call.method) {
          'acquireMulticastLock' => true,
          'noBackupDirectory' => '/data/user/0/com.jotsy.diary/no_backup',
          _ => null,
        };
      });
      final channel = LanSyncNativeChannel(
        channel: methodChannel,
        isAndroid: true,
      );
      expect(await channel.acquireMulticastLock(), isTrue);
      await channel.releaseMulticastLock();
      expect(
        await channel.noBackupDirectory(),
        '/data/user/0/com.jotsy.diary/no_backup',
      );
      expect(calls, [
        'acquireMulticastLock',
        'releaseMulticastLock',
        'noBackupDirectory',
      ]);
    });
  });

  group('LanSyncPlatformBridge 与套接字调优', () {
    test('转发保活、通知更新、传输锁、电池优化与自启动调用，并吞掉缺失/异常', () async {
      const methodChannel = MethodChannel('test/lan_sync_platform_bridge');
      final recorded = <(String, Object?)>[];
      _mockChannel(methodChannel, (call) async {
        recorded.add((call.method, call.arguments));
        return switch (call.method) {
          'setBackgroundKeepAlive' => true,
          'isIgnoringBatteryOptimizations' => false,
          'requestIgnoreBatteryOptimizations' => true,
          'openAutoStartSettings' => true,
          _ => null,
        };
      });
      final bridge = LanSyncPlatformBridge(
        channel: methodChannel,
        enabled: true,
        isAndroid: true,
      );
      const notice = LanSyncServiceNotice(
        channelName: '局域网同步',
        title: '后台同步运行中',
        text: '保持设备在线',
      );
      expect(
        await bridge.setBackgroundKeepAlive(enabled: true, notice: notice),
        isTrue,
      );
      await bridge.updateBackgroundNotice(notice);
      await bridge.setTransferActive(true);
      await bridge.setTransferActive(false);
      expect(await bridge.isIgnoringBatteryOptimizations(), isFalse);
      expect(await bridge.requestIgnoreBatteryOptimizations(), isTrue);
      expect(await bridge.openAutoStartSettings(), isTrue);

      expect(recorded.map((e) => e.$1).toList(), [
        'setBackgroundKeepAlive',
        'updateBackgroundNotice',
        'setTransferActive',
        'setTransferActive',
        'isIgnoringBatteryOptimizations',
        'requestIgnoreBatteryOptimizations',
        'openAutoStartSettings',
      ]);
      expect(recorded.first.$2, {
        'enabled': true,
        'channelName': '局域网同步',
        'title': '后台同步运行中',
        'text': '保持设备在线',
      });

      // 非 Android 平台不调用 Android 专属方法（通知更新、电池优化、自启动）。
      recorded.clear();
      final desktop = LanSyncPlatformBridge(
        channel: methodChannel,
        enabled: true,
        isAndroid: false,
      );
      await desktop.updateBackgroundNotice(notice);
      expect(await desktop.isIgnoringBatteryOptimizations(), isNull);
      expect(await desktop.requestIgnoreBatteryOptimizations(), isFalse);
      expect(await desktop.openAutoStartSettings(), isFalse);
      expect(recorded, isEmpty);

      // 未注册处理器的通道与报错通道均安全降级。
      final missing = LanSyncPlatformBridge(
        channel: const MethodChannel('test/lan_sync_bridge_missing'),
        enabled: true,
        isAndroid: true,
      );
      expect(await missing.setBackgroundKeepAlive(enabled: true), isFalse);
      await missing.updateBackgroundNotice(notice);
      await missing.setTransferActive(true);
      expect(await missing.isIgnoringBatteryOptimizations(), isNull);
      expect(await missing.requestIgnoreBatteryOptimizations(), isFalse);
      expect(await missing.openAutoStartSettings(), isFalse);
    });

    test('接收原生推送的 onNetworkChanged 与 onSystemWake 事件', () async {
      const methodChannel = MethodChannel('test/lan_sync_platform_events');
      final bridge = LanSyncPlatformBridge(channel: methodChannel);
      final received = <LanSyncSystemEvent>[];
      final sub = bridge.systemEvents.listen(received.add);
      addTearDown(sub.cancel);
      addTearDown(() => methodChannel.setMethodCallHandler(null));

      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      Future<void> push(String method) {
        final completer = Completer<void>();
        final encoded = const StandardMethodCodec().encodeMethodCall(
          MethodCall(method),
        );
        messenger.handlePlatformMessage(
          methodChannel.name,
          encoded,
          (_) => completer.complete(),
        );
        return completer.future;
      }

      await push('onNetworkChanged');
      await push('onSystemWake');
      await push('unknownEvent');
      await Future<void>.delayed(Duration.zero);

      expect(received, const [
        LanSyncSystemEvent.networkChanged,
        LanSyncSystemEvent.systemWake,
      ]);
    });

    test('接收原生推送的 onWindowVisibilityChanged 更新 windowHidden 状态', () async {
      const methodChannel = MethodChannel('test/lan_sync_window_visibility');
      final bridge = LanSyncPlatformBridge(channel: methodChannel);
      expect(bridge.windowHidden.value, isFalse);
      addTearDown(() => methodChannel.setMethodCallHandler(null));

      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      Future<void> push(Map<String, Object?> args) {
        final completer = Completer<void>();
        final encoded = const StandardMethodCodec().encodeMethodCall(
          MethodCall('onWindowVisibilityChanged', args),
        );
        messenger.handlePlatformMessage(
          methodChannel.name,
          encoded,
          (_) => completer.complete(),
        );
        return completer.future;
      }

      await push(const {'cloaked': true});
      expect(bridge.windowHidden.value, isTrue);
      await push(const {'cloaked': false});
      expect(bridge.windowHidden.value, isFalse);
    });

    test('已配对单播探测地址接受 Tailscale 100.64.0.0/10 与私网地址，拒绝公网与边界外地址', () {
      expect(isLanSyncSharedIPv4(InternetAddress('100.64.0.1')), isTrue);
      expect(isLanSyncSharedIPv4(InternetAddress('100.127.255.254')), isTrue);
      expect(isLanSyncSharedIPv4(InternetAddress('100.63.255.255')), isFalse);
      expect(isLanSyncSharedIPv4(InternetAddress('100.128.0.1')), isFalse);

      expect(isLanSyncPeerHintIPv4(InternetAddress('100.100.10.2')), isTrue);
      expect(isLanSyncPeerHintIPv4(InternetAddress('192.168.1.20')), isTrue);
      expect(isLanSyncPeerHintIPv4(InternetAddress('10.0.0.5')), isTrue);
      expect(isLanSyncPeerHintIPv4(InternetAddress('8.8.8.8')), isFalse);
      expect(isLanSyncPeerHintIPv4(InternetAddress('169.254.1.1')), isFalse);
      // 本机局域网广播过滤仍只接受 RFC 1918，不受单播探测扩展影响。
      expect(isLanSyncPrivateIPv4(InternetAddress('100.100.10.2')), isFalse);
    });

    test('configureLanSyncSocket 在真实回环套接字上安全应用选项不抛错', () async {
      final (client, server) = await loopbackPair();
      addTearDown(client.destroy);
      addTearDown(server.destroy);
      expect(() => configureLanSyncSocket(client), returnsNormally);
      expect(() => configureLanSyncSocket(server), returnsNormally);
    });
  });
}
