import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/services/amap_config_channel.dart';
import 'package:node_diary/core/services/app_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.jotsy.diary/config');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final methods = <String>[];
  late ProviderContainer container;
  late Map<String, Object?> config;
  late TargetPlatform? platform;

  setUp(() {
    platform = debugDefaultTargetPlatformOverride;
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    container = ProviderContainer();
    methods.clear();
    config = {
      'getQWeatherApiKey': 'test-key',
      'getQWeatherApiHost': ' test.re.qweatherapi.com ',
      'getQWeatherCredentialId': 'test',
    };
    messenger.setMockMethodCallHandler(channel, (call) async {
      methods.add(call.method);
      return config[call.method];
    });
  });

  tearDown(() {
    container.dispose();
    messenger.setMockMethodCallHandler(channel, null);
    debugDefaultTargetPlatformOverride = platform;
  });

  test('iOS 定位不读取高德或和风配置，首次装配天气才访问三个既有方法', () async {
    expect(await AMapConfigChannel.getAmapWebApiKey(), isNull);
    expect(
      await container.read(locationResolverServiceProvider.future),
      isNotNull,
    );
    expect(methods, isEmpty);
    final service = await container.read(weatherServiceProvider.future);
    expect(service?.config.isValid, isTrue);
    expect(await container.read(weatherServiceProvider.future), same(service));
    expect(methods, unorderedEquals(config.keys));
  });

  for (final (name, field, value) in [
    ('缺失', 'getQWeatherApiKey', null),
    ('空白', 'getQWeatherApiKey', '  '),
    ('未展开的 plist 变量', 'getQWeatherApiKey', r'$(QWEATHER_API_KEY)'),
    ('类型不符', 'getQWeatherApiKey', 1),
    ('只有凭据 ID 无明确地址', 'getQWeatherApiHost', null),
    ('非和风地址', 'getQWeatherApiHost', 'qweatherapi.com.invalid'),
    ('带用户信息', 'getQWeatherApiHost', 'user@demo.qweatherapi.com'),
  ]) {
    test('iOS 天气配置$name 时返回 null，不影响定位服务', () async {
      config[field] = value;
      expect(await container.read(weatherServiceProvider.future), isNull);
      expect(
        await container.read(locationResolverServiceProvider.future),
        isNotNull,
      );
    });
  }

  test('iOS 未注册配置通道时天气为 null', () async {
    messenger.setMockMethodCallHandler(channel, null);
    expect(await container.read(weatherServiceProvider.future), isNull);
  });

  test('Android 无高德配置时只禁用定位，保留既有天气配置兼容性', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    config.remove('getQWeatherApiHost');
    expect(
      await container.read(locationResolverServiceProvider.future),
      isNull,
    );
    expect(await container.read(weatherServiceProvider.future), isNotNull);
    expect(methods, contains('getAmapWebApiKey'));
  });

  test('桌面不读两类配置也不提供查询服务', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    expect(
      await container.read(locationResolverServiceProvider.future),
      isNull,
    );
    expect(await container.read(weatherServiceProvider.future), isNull);
    expect(methods, isEmpty);
  });
}
