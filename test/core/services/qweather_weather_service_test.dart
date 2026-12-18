import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/services/qweather_weather_service.dart';

void main() {
  late HttpServer server;
  var requestCount = 0;
  final requestedLanguages = <String?>[];
  const apiHost = 'test.re.qweatherapi.com';
  const service = QWeatherWeatherService(
    config: QWeatherConfig(apiKey: 'test-key', apiHost: apiHost),
  );
  var stallBody = false;
  late Map<String, Object?> now;
  var status = HttpStatus.ok;
  HttpOverrides? original;

  setUp(() async {
    QWeatherWeatherService.debugClearCache();
    requestCount = 0;
    original = HttpOverrides.current;
    stallBody = false;
    now = {'text': '晴', 'temp': '26', 'icon': '100'};
    status = HttpStatus.ok;
    requestedLanguages.clear();
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    HttpOverrides.global = _RedirectingHttpOverrides(
      host: apiHost,
      serverPort: server.port,
    );
    unawaited(
      server.forEach((request) async {
        requestCount += 1;
        requestedLanguages.add(request.uri.queryParameters['lang']);
        request.response.headers.contentType = ContentType.json;
        request.response.statusCode = status;
        if (stallBody) {
          request.response.write('{');
          await request.response.flush();
          return;
        }
        if (status == HttpStatus.badGateway) {
          request.response.write('sensitive-server-echo');
          await request.response.close();
          return;
        }
        if (status != HttpStatus.ok) {
          request.response.write(
            jsonEncode({
              'error': {'detail': 'sensitive-server-echo'},
            }),
          );
          await request.response.close();
          return;
        }
        request.response.write(
          jsonEncode(<String, Object?>{'code': '200', 'now': now}),
        );
        await request.response.close();
      }),
    );
  });

  tearDown(() async {
    QWeatherWeatherService.debugClearCache();
    HttpOverrides.global = original;
    await server.close(force: true);
  });

  test('无凭据、无效 Host 或非法坐标不会发出天气请求', () async {
    for (final config in const [
      QWeatherConfig(apiKey: ' ', apiHost: apiHost),
      QWeatherConfig(apiKey: 'test-key'),
      QWeatherConfig(
        apiKey: 'test-key',
        apiHost: 'test.qweatherapi.com.invalid',
      ),
    ]) {
      await expectLater(
        QWeatherWeatherService(
          config: config,
        ).fetchNow(latitude: 31, longitude: 121),
        throwsA(isA<QWeatherException>()),
      );
    }
    await expectLater(
      service.fetchNow(latitude: double.nan, longitude: 121),
      throwsA(isA<QWeatherException>()),
    );
    expect(requestCount, 0);
  });

  test('和风响应中的数字温度保留小数，无效可选图标不落入草稿', () async {
    now = {
      'text': ' 雨 ',
      'temp': -1.5,
      'icon': ['305'],
    };
    final result = await service.fetchNow(latitude: 31, longitude: 121);
    expect(result.displayText, '雨 -1.5℃');
    expect(result.iconCode, isNull);
  });

  test('异常天气数据不能回填或污染缓存，修复后可立即重试', () async {
    for (final invalid in <Map<String, Object?>>[
      {
        'text': ['晴'],
        'temp': 20,
      },
      {'text': '晴', 'temp': false},
      {'text': '晴', 'temp': 'NaN'},
      {'text': '晴', 'temp': 'Infinity'},
      {'text': '晴', 'temp': '25℃'},
    ]) {
      now = invalid;
      await expectLater(
        service.fetchNow(latitude: 31, longitude: 121),
        throwsA(
          isA<QWeatherException>().having(
            (e) => e.type,
            'type',
            QWeatherErrorType.parseError,
          ),
        ),
      );
    }
    now = {'text': '晴', 'temp': '26', 'icon': 100};
    final result = await service.fetchNow(latitude: 31, longitude: 121);
    expect(result.displayText, '晴 26℃');
    expect(result.iconCode, '100');
  });

  test('无法解析的和风响应不透传含原文的异常', () async {
    status = HttpStatus.badGateway;
    await expectLater(
      service.fetchNow(latitude: 31, longitude: 121),
      throwsA(isA<QWeatherException>().having((e) => e.cause, 'cause', isNull)),
    );
  });

  test('天气错误诊断不包含服务端回显，失败后允许重试', () async {
    status = HttpStatus.unauthorized;
    await expectLater(
      service.fetchNow(latitude: 31, longitude: 121),
      throwsA(
        isA<QWeatherException>()
            .having((e) => e.type, 'type', QWeatherErrorType.apiError)
            .having(
              (e) => e.message,
              'message',
              isNot(contains('sensitive-server-echo')),
            ),
      ),
    );
    status = HttpStatus.ok;
    expect(
      (await service.fetchNow(latitude: 31, longitude: 121)).displayText,
      '晴 26℃',
    );
    expect(requestCount, 2);
  });

  test('天气响应正文断流后释放等待，重试不会复用失败请求', () async {
    stallBody = true;
    await expectLater(
      service.fetchNow(latitude: 31, longitude: 121),
      throwsA(
        isA<QWeatherException>().having(
          (e) => e.type,
          'type',
          QWeatherErrorType.network,
        ),
      ),
    );
    stallBody = false;
    expect(
      (await service.fetchNow(latitude: 31, longitude: 121)).displayText,
      '晴 26℃',
    );
    expect(requestCount, 2);
  });

  test('短时间同坐标同语言复用天气缓存', () async {
    final first = await service.fetchNow(
      latitude: 31.2304,
      longitude: 121.4737,
      languageCode: 'zh-Hans',
    );
    final second = await service.fetchNow(
      latitude: 31.23041,
      longitude: 121.47369,
      languageCode: 'zh',
    );

    expect(first.displayText, '晴 26℃');
    expect(identical(first, second), isTrue);
    expect(requestCount, 1);
  });

  test('同一天气请求并发时复用 pending Future', () async {
    final results = await Future.wait(<Future<QWeatherNow>>[
      service.fetchNow(latitude: 31.2304, longitude: 121.4737),
      service.fetchNow(latitude: 31.2304, longitude: 121.4737),
    ]);

    expect(identical(results[0], results[1]), isTrue);
    expect(requestCount, 1);
  });

  test('天气描述语言跟随界面语言，和风不支持的语言用英文', () async {
    for (final code in <String>['zh-Hans', 'ja-JP', 'ru', 'fr']) {
      await service.fetchNow(
        latitude: 31.2304,
        longitude: 121.4737,
        languageCode: code,
      );
    }

    expect(requestedLanguages, <String>['zh', 'ja', 'ru', 'en']);
  });
}

class _RedirectingHttpOverrides extends HttpOverrides {
  _RedirectingHttpOverrides({required this.host, required this.serverPort});

  final String host;
  final int serverPort;

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    return _RedirectingHttpClient(
      delegate: super.createHttpClient(context),
      host: host,
      serverPort: serverPort,
    );
  }
}

class _RedirectingHttpClient implements HttpClient {
  _RedirectingHttpClient({
    required this.delegate,
    required this.host,
    required this.serverPort,
  });

  final HttpClient delegate;
  final String host;
  final int serverPort;

  @override
  Future<HttpClientRequest> getUrl(Uri url) {
    if (url.host == host) {
      return delegate.getUrl(
        url.replace(scheme: 'http', host: '127.0.0.1', port: serverPort),
      );
    }
    throw StateError('Unexpected external weather request');
  }

  @override
  void close({bool force = false}) => delegate.close(force: force);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
