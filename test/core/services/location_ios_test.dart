import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:node_diary/core/services/app_service.dart';
import 'package:node_diary/core/services/location_resolver_service.dart';

import 'location_test_support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.jotsy.diary/location_geocoder');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const service = LocationResolverService();
  const fields = {
    'administrativeArea': '江苏省',
    'locality': ' 南京市 ',
    'subLocality': '鼓楼区',
    'thoroughfare': '中央路',
    'subThoroughfare': '1号',
    'name': '不使用完整地点名',
  };
  final calls = <MethodCall>[];
  late FakeLocationPlatform device;
  late GeolocatorPlatform original;
  late TargetPlatform? platform;
  late Future<Object?> Function() response;

  setUp(() {
    platform = debugDefaultTargetPlatformOverride;
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    original = GeolocatorPlatform.instance;
    device = FakeLocationPlatform();
    GeolocatorPlatform.instance = device;
    LocationResolverService.debugClearCache();
    calls.clear();
    response = () async => fields;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return response();
    });
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
    LocationResolverService.debugClearCache();
    GeolocatorPlatform.instance = original;
    debugDefaultTargetPlatformOverride = platform;
  });

  test('iOS 无高德配置也能前台授权，首个有效 WGS84 坐标交给系统并取消监听', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    device.permission = LocationPermission.denied;
    final stream = StreamController<Position>();
    addTearDown(stream.close);
    device.applePositions = () => stream.stream;
    stream.add(locationPosition(longitude: double.nan));
    stream.add(locationPosition(accuracy: -1));
    stream.add(locationPosition(timestamp: DateTime(2000)));
    stream.add(locationPosition());
    final resolver = await container.read(
      locationResolverServiceProvider.future,
    );
    expect(device.permissionRequests, 0);
    final result = await resolver!.resolveCurrentLocation();
    expect(device.permissionRequests, 1);
    expect(device.appleSettings.single.allowBackgroundLocationUpdates, isFalse);
    expect(device.appleSettings.single.accuracy, LocationAccuracy.high);
    expect(device.settings, isEmpty);
    expect(device.lastKnownProviders, isEmpty);
    expect(stream.hasListener, isFalse);
    expect(calls.single.method, 'reverseGeocode');
    expect(calls.single.arguments, {
      'latitude': 31.2304,
      'longitude': 121.4737,
    });
    expect(result.latitude, 31.2304);
    expect(result.longitude, 121.4737);
    expect(result.addressComponent, {
      'province': '江苏省',
      'city': '南京市',
      'district': '鼓楼区',
      'streetNumber': {'street': '中央路', 'number': '1号'},
    });
    expect(await resolver.resolveCurrentLocation(), same(result));
    expect(calls, hasLength(1));
  });

  test('iOS 调低精度后不复用精确缓存、不升级权限、不保留近似点门牌', () async {
    await service.resolveCurrentLocation();
    device.accuracyStatus = LocationAccuracyStatus.reduced;
    device.applePositions = () =>
        Stream.value(locationPosition(latitude: 32, accuracy: 4000));
    final approximate = await service.resolveCurrentLocation();
    expect(approximate.latitude, 32);
    expect(approximate.addressComponent['city'], '南京市');
    expect(approximate.addressComponent.containsKey('streetNumber'), isFalse);
    expect(device.appleSettings.last.accuracy, LocationAccuracy.reduced);
    expect(device.permissionRequests, 0);
    expect(calls, hasLength(2));
  });

  test('iOS 禁用定位或永久拒绝后即便命中缓存也不会返回旧位置', () async {
    await service.resolveCurrentLocation();
    device.serviceEnabled = false;
    await expectLater(
      service.resolveCurrentLocation(),
      throwsA(locationError(LocationResolveErrorType.serviceDisabled)),
    );
    device.serviceEnabled = true;
    device.permission = LocationPermission.deniedForever;
    await expectLater(
      service.resolveCurrentLocation(),
      throwsA(locationError(LocationResolveErrorType.permissionDeniedForever)),
    );
    expect(device.permissionRequests, 0);
    expect(calls, hasLength(1));
  });

  test('iOS 设备返回位置前切换精度，不发出旧精度的逆地理编码', () async {
    device.applePositions = () {
      device.accuracyStatus = LocationAccuracyStatus.reduced;
      return Stream.value(locationPosition());
    };
    await expectLater(
      service.resolveCurrentLocation(),
      throwsA(locationError(LocationResolveErrorType.unavailable)),
    );
    expect(calls, isEmpty);
  });

  test('iOS 逆地理编码期间撤权，结果不回填也不缓存', () async {
    response = () async {
      device.permission = LocationPermission.deniedForever;
      return fields;
    };
    await expectLater(
      service.resolveCurrentLocation(),
      throwsA(locationError(LocationResolveErrorType.permissionDeniedForever)),
    );
    device.permission = LocationPermission.whileInUse;
    response = () async => {'administrativeArea': '北京市', 'locality': ''};
    final result = await service.resolveCurrentLocation();
    expect(result.addressComponent['city'], '北京市');
    expect(calls, hasLength(2));
  });

  test('iOS 位置流无有效坐标时不走 Android 重试或解析地址', () async {
    device.applePositions = () =>
        Stream.value(locationPosition(longitude: 181));
    await expectLater(
      service.resolveCurrentLocation(),
      throwsA(locationError(LocationResolveErrorType.unavailable)),
    );
    expect(device.appleSettings, hasLength(1));
    expect(device.settings, isEmpty);
    expect(calls, isEmpty);
  });

  test('iOS 系统弹窗不打断定位，切后台会取消监听且返回后可重试', () async {
    final updates = StreamController<Position>();
    device.applePositions = () => updates.stream;
    final result = expectLater(
      service.resolveCurrentLocation(),
      throwsA(locationError(LocationResolveErrorType.unavailable)),
    );
    await Future<void>.delayed(Duration.zero);
    final transition =
        TestWidgetsFlutterBinding.instance.handleAppLifecycleStateChanged;
    transition(AppLifecycleState.inactive);
    await Future<void>.delayed(Duration.zero);
    expect(updates.hasListener, isTrue);
    transition(AppLifecycleState.hidden);
    transition(AppLifecycleState.inactive);
    transition(AppLifecycleState.resumed);
    await Future<void>.delayed(Duration.zero);
    expect(updates.hasListener, isFalse);
    await updates.close();
    await result;
    expect(calls, isEmpty);
    device.applePositions = null;
    expect((await service.resolveCurrentLocation()).latitude, 31.2304);
  });

  test('iOS 解析期间离开前台，即使回包时已恢复也不回填或缓存旧地址', () async {
    final delayed = Completer<Object?>();
    response = () => delayed.future;
    final result = expectLater(
      service.resolveCurrentLocation(),
      throwsA(locationError(LocationResolveErrorType.unavailable)),
    );
    await Future<void>.delayed(Duration.zero);
    expect(calls, hasLength(1));
    final transition =
        TestWidgetsFlutterBinding.instance.handleAppLifecycleStateChanged;
    transition(AppLifecycleState.inactive);
    transition(AppLifecycleState.hidden);
    transition(AppLifecycleState.inactive);
    transition(AppLifecycleState.resumed);
    delayed.complete(fields);
    await Future<void>.delayed(Duration.zero);
    await result;
    response = () async => {'locality': '新地点'};
    expect(
      (await service.resolveCurrentLocation()).addressComponent['city'],
      '新地点',
    );
    expect(calls, hasLength(2));
  });

  for (final (name, error, type) in [
    (
      '离线',
      PlatformException(code: 'network'),
      LocationResolveErrorType.networkError,
    ),
    (
      '无地址',
      PlatformException(code: 'no_address'),
      LocationResolveErrorType.parseError,
    ),
    ('系统通道缺失', MissingPluginException(), LocationResolveErrorType.unavailable),
  ]) {
    test('iOS $name 时明确失败，不缓存失败结果，恢复后可以重试', () async {
      response = () async => throw error;
      await expectLater(
        service.resolveCurrentLocation(),
        throwsA(locationError(type)),
      );
      response = () async => fields;
      expect(
        (await service.resolveCurrentLocation()).addressComponent['city'],
        '南京市',
      );
      expect(calls, hasLength(2));
    });
  }

  test('iOS 空白、字段类型异常或只有门牌的结果不能清空原地点', () async {
    response = () async => {
      'locality': ' ',
      'subLocality': 42,
      'thoroughfare': '道路',
    };
    await expectLater(
      service.resolveCurrentLocation(),
      throwsA(locationError(LocationResolveErrorType.parseError)),
    );
  });
}
