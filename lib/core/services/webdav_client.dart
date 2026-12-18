import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'app_diagnostics.dart';
import 'cloud_backup_http.dart';
import 'cloud_backup_models.dart';
import 'webdav_auth.dart';
import 'webdav_models.dart';
import 'webdav_propfind.dart';

/// 轻量 WebDAV 协议客户端（RFC 4918）。
///
/// 职责边界：
/// - 封装 WebDAV HTTP 方法、Basic/Digest 认证、3xx 重定向、目录探查与容错建目录、
///   流式上传下载及状态码映射；
/// - 认证细节在 [WebDavAuthenticator]，XML 解析与路径归属在 `webdav_propfind.dart`；
/// - 上传/下载只通过 stream 传输文件，避免大 ZIP 备份读入内存；
/// - 不处理数据库、ZIP 生成、UI 文案和本地设置持久化。
class WebDavClient {
  WebDavClient({
    required WebDavConfig config,
    HttpClient Function()? clientFactory,
    this._timeout = const Duration(seconds: 30),
    this._idleTimeout = const Duration(seconds: 120),
  }) : _config = config.validate(),
       _clientFactory = clientFactory ?? HttpClient.new,
       _auth = WebDavAuthenticator(
         username: config.normalizedUsername,
         password: config.password,
       );

  static const int _maxRedirects = 5;
  static const int _maxControlBodyBytes = CloudBackupHttp.maxBufferedBody;
  static const String _xmlContentType = 'application/xml; charset=utf-8';

  final WebDavConfig _config;
  final HttpClient Function() _clientFactory;
  final WebDavAuthenticator _auth;

  /// 建连/首响应等控制类请求的整体超时。
  final Duration _timeout;

  /// 大文件传输阶段的「无数据流动」空闲超时；按数据块间隔计时，
  /// 而非整包传输总耗时，避免慢网络下大备份被 [_timeout] 误杀。
  final Duration _idleTimeout;

  HttpClient? _httpClient;

  /// 某些非标 WebDAV 服务在集合路径带末尾 `/` 时直接返回 404/400/405/409；
  /// 一旦探测到无末尾 `/` 可用，本实例后续目录请求直接沿用，减少无效往返。
  bool _preferSlashlessDirectory = false;

  /// 同主机受限 HTTP→HTTPS 永久重定向（80→443、群晖 5005→5006）时，按原始
  /// `(fromHost, fromPort)` 绑定缓存升级目标，仅当跳转链全程受信任时写入，
  /// 让后续大文件流式 PUT 直接走 HTTPS，且绝不把其他端口的流量导向升级目标。
  ({String fromHost, int fromPort, String toHost, int toPort})?
  _httpsUpgradedOrigin;

  void close() {
    _httpClient?.close(force: true);
    _httpClient = null;
  }

  /// 确保 [remoteDirectory] 存在。
  ///
  /// 策略：先用 `PROPFIND Depth: 0` 探查目标目录；已存在直接返回（0 次 MKCOL，
  /// 省配额且不触发群晖共享文件夹 / Alist 挂载点 / Seafile 资料库根的 MKCOL 403）。
  /// 不存在时先向上探查到最深已存在祖先，再自顶向下只对缺失层级发送 `MKCOL`。
  Future<void> ensureDirectory(String remoteDirectory) async {
    final normalized = WebDavConfig.normalizeRemoteDirectory(remoteDirectory);
    final segments = WebDavConfig.splitLogicalPathSegments(normalized);

    final targetProbe = await _probeDirectory(normalized);
    if (targetProbe == WebDavDirectoryProbe.directory) {
      return;
    }
    if (targetProbe == WebDavDirectoryProbe.file) {
      throw WebDavException(
        'WebDAV 远程目录路径已被同名文件占用',
        statusCode: HttpStatus.conflict,
        uri: _directoryUri(normalized),
      );
    }

    if (segments.isEmpty) {
      if (_config.basePathSegments.isNotEmpty) {
        await _mkcolDirectory('/');
        return;
      }
      throw WebDavException(
        _messageForStatus(HttpStatus.notFound),
        statusCode: HttpStatus.notFound,
        uri: _directoryUri('/'),
      );
    }

    // 服务端不支持 PROPFIND Depth: 0 时，回落到逐级 MKCOL。
    if (targetProbe == null) {
      for (var i = 0; i < segments.length; i++) {
        await _mkcolDirectory('/${segments.sublist(0, i + 1).join('/')}/');
      }
      return;
    }

    // 自底向上用 PROPFIND 找出最深的已存在祖先，避免对已存在的共享文件夹/挂载点发 MKCOL。
    var firstMissingIndex = 0;
    for (var i = segments.length - 1; i >= 1; i--) {
      final ancestor = '/${segments.sublist(0, i).join('/')}/';
      try {
        final probe = await _probeDirectory(ancestor);
        if (probe == WebDavDirectoryProbe.directory) {
          firstMissingIndex = i;
          break;
        }
        if (probe == WebDavDirectoryProbe.file) {
          throw WebDavException(
            'WebDAV 远程目录的上级路径已被同名文件占用',
            statusCode: HttpStatus.conflict,
            uri: _directoryUri(ancestor),
          );
        }
        if (probe == null) {
          firstMissingIndex = 0;
          break;
        }
      } on WebDavException catch (error) {
        // 个别服务禁止对上层目录 PROPFIND（如 403），停止上探并直接在其下建子目录。
        if (error.statusCode == HttpStatus.forbidden) {
          firstMissingIndex = i;
          break;
        }
        rethrow;
      }
    }

    for (var i = firstMissingIndex; i < segments.length; i++) {
      final dir = '/${segments.sublist(0, i + 1).join('/')}/';
      await _mkcolDirectory(dir);
    }
  }

  Future<List<WebDavRemoteFile>> listFiles(String remoteDirectory) async {
    final normalized = WebDavConfig.normalizeRemoteDirectory(remoteDirectory);
    final result = await _sendPropfind(
      remoteDirectory: normalized,
      depth: '1',
      xmlBody: webDavPropfindDepth1Body,
    );
    return parseWebDavPropfindList(
      rawXml: result.body,
      requestUri: result.effectiveUri,
      remoteDirectory: normalized,
      statusCode: result.statusCode,
    ).where((file) => !file.isDirectory).toList(growable: false);
  }

  Future<void> putFile({
    required String remotePath,
    required File file,
    CloudBackupProgress? onProgress,
  }) async {
    if (!await file.exists()) {
      throw const FileSystemException('上传文件不存在');
    }
    var currentUri = _applyEffectiveOrigin(
      _config.resolveRemoteUri(remotePath),
    );
    final initialUri = currentUri;
    var sendAuth = true;
    var redirects = 0;
    var retriedDigest = false;

    while (true) {
      final length = await file.length();
      final trace = AppDiagnostics.active?.http(HttpService.webDav, 'PUT');
      try {
        final request = await _client
            .openUrl('PUT', currentUri)
            .timeout(_timeout);
        request.followRedirects = false;
        _applyBaseHeaders(
          request,
          method: 'PUT',
          uri: currentUri,
          sendAuth: sendAuth,
        );
        request.headers.set(
          HttpHeaders.contentTypeHeader,
          'application/octet-stream',
        );
        request.contentLength = length;
        // 传输阶段按数据块间隔判定空闲，慢网络下的大备份不会被建连超时误杀。
        await request.addStream(
          file
              .openRead()
              .timeout(_idleTimeout)
              .transform(countingTransformer(onProgress, total: length)),
        );
        final response = await request.close().timeout(_idleTimeout);
        trace?.finish(status: response.statusCode);

        if (response.statusCode == HttpStatus.unauthorized &&
            sendAuth &&
            !retriedDigest &&
            _auth.acceptChallenge(
              response.headers[HttpHeaders.wwwAuthenticateHeader],
              alreadyTriedDigest: _auth.usesDigest,
            )) {
          await response.drain<void>().timeout(_timeout);
          retriedDigest = true;
          continue;
        }

        final redirect = _redirectTarget(
          response,
          currentUri,
          initialUri: initialUri,
          method: 'PUT',
          redirects: redirects,
          chainTrusted: sendAuth,
        );
        if (redirect != null) {
          await response.drain<void>().timeout(_timeout);
          sendAuth = sendAuth && _shouldPreserveAuth(currentUri, redirect);
          currentUri = redirect;
          redirects++;
          retriedDigest = false;
          continue;
        }

        await _ensureStatus(response, currentUri, const <int>{
          HttpStatus.ok,
          HttpStatus.created,
          HttpStatus.noContent,
        });
        await response.drain<void>().timeout(_timeout);
        return;
      } on WebDavException catch (error) {
        trace?.finish(error: error);
        rethrow;
      } on FileSystemException catch (error) {
        trace?.finish(error: error);
        rethrow;
      } catch (error) {
        trace?.finish(error: error);
        throw WebDavException('WebDAV 上传失败: $error', uri: currentUri);
      }
    }
  }

  Future<void> putText({
    required String remotePath,
    required String text,
  }) async {
    final uri = _config.resolveRemoteUri(remotePath);
    await _sendAndDrain(
      method: 'PUT',
      uri: uri,
      headers: const <String, String>{
        HttpHeaders.contentTypeHeader: 'application/json; charset=utf-8',
      },
      body: utf8.encode(text),
      expectedStatuses: const <int>{
        HttpStatus.ok,
        HttpStatus.created,
        HttpStatus.noContent,
      },
    );
  }

  Future<String?> getTextOrNull(String remotePath) async {
    final uri = _config.resolveRemoteUri(remotePath);
    try {
      final result = await _sendAndReadText(
        method: 'GET',
        uri: uri,
        expectedStatuses: const <int>{HttpStatus.ok},
      );
      return result.body;
    } on WebDavException catch (error) {
      if (error.isNotFound) {
        return null;
      }
      rethrow;
    }
  }

  Future<void> downloadFile({
    required String remotePath,
    required File targetFile,
    CloudBackupProgress? onProgress,
  }) async {
    final uri = _config.resolveRemoteUri(remotePath);
    final executed = await _execute(method: 'GET', uri: uri);
    await _ensureStatus(executed.response, executed.effectiveUri, const <int>{
      HttpStatus.ok,
    });
    final total = executed.response.contentLength >= 0
        ? executed.response.contentLength
        : null;
    await targetFile.parent.create(recursive: true);
    final sink = targetFile.openWrite();
    try {
      // 同样按数据块间隔判定空闲，避免大备份下载被整体超时打断。
      await executed.response
          .timeout(_idleTimeout)
          .transform(countingTransformer(onProgress, total: total))
          .pipe(sink);
    } on FileSystemException {
      await sink.close().catchError((Object _) {});
      if (await targetFile.exists()) {
        await targetFile.delete();
      }
      rethrow;
    } catch (error) {
      await sink.close().catchError((Object _) {});
      if (await targetFile.exists()) {
        await targetFile.delete();
      }
      throw WebDavException('WebDAV 下载失败: $error', uri: executed.effectiveUri);
    }
  }

  Future<void> deleteFile(String remotePath) async {
    final uri = _config.resolveRemoteUri(remotePath);
    await _sendAndDrain(
      method: 'DELETE',
      uri: uri,
      expectedStatuses: const <int>{
        HttpStatus.ok,
        HttpStatus.accepted,
        HttpStatus.noContent,
        HttpStatus.notFound,
      },
    );
  }

  Future<WebDavDirectoryProbe?> _probeDirectory(String remoteDirectory) async {
    try {
      final result = await _sendPropfind(
        remoteDirectory: remoteDirectory,
        depth: '0',
        xmlBody: webDavPropfindDepth0Body,
      );
      return parseWebDavDirectoryProbe(
        rawXml: result.body,
        requestUri: result.effectiveUri,
        statusCode: result.statusCode,
      );
    } on WebDavException catch (error) {
      if (error.isNotFound) {
        return WebDavDirectoryProbe.notFound;
      }
      if (error.statusCode == HttpStatus.methodNotAllowed ||
          error.statusCode == HttpStatus.notImplemented ||
          error.statusCode == HttpStatus.badRequest) {
        return null;
      }
      rethrow;
    }
  }

  Future<_WebDavTextResult> _sendPropfind({
    required String remoteDirectory,
    required String depth,
    required String xmlBody,
  }) async {
    final primaryUri = _directoryUri(remoteDirectory);
    final bodyBytes = utf8.encode(xmlBody);
    final headers = <String, String>{
      'Depth': depth,
      HttpHeaders.contentTypeHeader: _xmlContentType,
    };
    try {
      return await _sendAndReadText(
        method: 'PROPFIND',
        uri: primaryUri,
        headers: headers,
        body: bodyBytes,
        expectedStatuses: const <int>{207, HttpStatus.ok},
      );
    } on WebDavException catch (error) {
      final retrySlashless =
          !_preferSlashlessDirectory &&
          _canTrySlashless(remoteDirectory) &&
          (error.isNotFound ||
              error.statusCode == HttpStatus.badRequest ||
              error.statusCode == HttpStatus.methodNotAllowed ||
              error.statusCode == HttpStatus.conflict);
      if (!retrySlashless) {
        rethrow;
      }
      final fallbackUri = _directoryUri(remoteDirectory, trailingSlash: false);
      try {
        final fallback = await _sendAndReadText(
          method: 'PROPFIND',
          uri: fallbackUri,
          headers: headers,
          body: bodyBytes,
          expectedStatuses: const <int>{207, HttpStatus.ok},
        );
        // 仅当无斜杠版本返回有效 multistatus 时才记住偏好，避免被非标 200 HTML 误导。
        parseWebDavDirectoryProbe(
          rawXml: fallback.body,
          requestUri: fallback.effectiveUri,
          statusCode: fallback.statusCode,
        );
        _preferSlashlessDirectory = true;
        return fallback;
      } on WebDavException catch (fallbackError) {
        if (_shouldPreferFallbackError(fallbackError)) {
          rethrow;
        }
        throw error;
      }
    }
  }

  Future<void> _mkcolDirectory(String remoteDirectory) async {
    const mkcolSuccessStatuses = <int>{
      HttpStatus.created,
      HttpStatus.ok,
      HttpStatus.noContent,
    };
    final primaryUri = _directoryUri(remoteDirectory);
    try {
      await _sendAndDrain(
        method: 'MKCOL',
        uri: primaryUri,
        expectedStatuses: mkcolSuccessStatuses,
      );
      return;
    } on WebDavException catch (primaryError) {
      final status = primaryError.statusCode;
      if (status == HttpStatus.methodNotAllowed ||
          status == HttpStatus.conflict ||
          status == HttpStatus.forbidden) {
        final confirmed = await _confirmDirectoryExists(remoteDirectory);
        if (confirmed) return;
      }

      final retrySlashless =
          !_preferSlashlessDirectory &&
          _canTrySlashless(remoteDirectory) &&
          (status == HttpStatus.badRequest ||
              status == HttpStatus.notFound ||
              status == HttpStatus.methodNotAllowed ||
              status == HttpStatus.conflict);
      if (!retrySlashless) {
        rethrow;
      }

      final fallbackUri = _directoryUri(remoteDirectory, trailingSlash: false);
      try {
        await _sendAndDrain(
          method: 'MKCOL',
          uri: fallbackUri,
          expectedStatuses: mkcolSuccessStatuses,
        );
        _preferSlashlessDirectory = true;
        return;
      } on WebDavException catch (fallbackError) {
        final fallbackStatus = fallbackError.statusCode;
        if (fallbackStatus == HttpStatus.methodNotAllowed ||
            fallbackStatus == HttpStatus.conflict ||
            fallbackStatus == HttpStatus.forbidden) {
          final confirmed = await _confirmDirectoryExists(remoteDirectory);
          if (confirmed) {
            _preferSlashlessDirectory = true;
            return;
          }
        }
        if (_shouldPreferFallbackError(fallbackError)) {
          rethrow;
        }
        throw primaryError;
      }
    }
  }

  /// 无斜杠回落若返回 401/403/429/507/5xx，说明无斜杠地址确实命中了正确路由
  /// 并在认证/权限/限流/配额阶段被拒，应保留该错误，而非继续按主请求的 404 处理。
  static bool _shouldPreferFallbackError(WebDavException fallbackError) {
    final code = fallbackError.statusCode;
    if (code == null) return false;
    return code == HttpStatus.unauthorized ||
        code == HttpStatus.forbidden ||
        code == HttpStatus.tooManyRequests ||
        code == 507 ||
        code >= 500;
  }

  Future<bool> _confirmDirectoryExists(String remoteDirectory) async {
    try {
      final probe = await _probeDirectory(remoteDirectory);
      if (probe == WebDavDirectoryProbe.directory) {
        return true;
      }
      if (probe == WebDavDirectoryProbe.file) {
        throw WebDavException(
          'WebDAV 远程目录路径已被同名文件占用',
          statusCode: HttpStatus.conflict,
          uri: _directoryUri(remoteDirectory),
        );
      }
      if (probe == null) {
        // 服务端不支持 PROPFIND Depth: 0 时，用 Depth: 1 列表再次核验目录是否已存在。
        await listFiles(remoteDirectory);
        return true;
      }
      return false;
    } on WebDavException catch (error) {
      if (error.isConflict) rethrow;
      return false;
    }
  }

  Uri _directoryUri(String remoteDirectory, {bool? trailingSlash}) {
    final normalized = WebDavConfig.normalizeRemoteDirectory(remoteDirectory);
    final useSlash = trailingSlash ?? !_preferSlashlessDirectory;
    return _config.resolveRemoteUri(normalized, directory: useSlash);
  }

  bool _canTrySlashless(String remoteDirectory) {
    final normalized = WebDavConfig.normalizeRemoteDirectory(remoteDirectory);
    if (normalized != '/') return true;
    return _config.basePathSegments.isNotEmpty;
  }

  Future<_WebDavTextResult> _sendAndReadText({
    required String method,
    required Uri uri,
    required Set<int> expectedStatuses,
    Map<String, String> headers = const <String, String>{},
    List<int>? body,
  }) async {
    final executed = await _execute(
      method: method,
      uri: uri,
      headers: headers,
      body: body,
    );
    await _ensureStatus(
      executed.response,
      executed.effectiveUri,
      expectedStatuses,
    );
    final text = await _readTextBody(executed.response, executed.effectiveUri);
    return _WebDavTextResult(
      statusCode: executed.response.statusCode,
      effectiveUri: executed.effectiveUri,
      body: text,
    );
  }

  Future<void> _sendAndDrain({
    required String method,
    required Uri uri,
    required Set<int> expectedStatuses,
    Map<String, String> headers = const <String, String>{},
    List<int>? body,
  }) async {
    final executed = await _execute(
      method: method,
      uri: uri,
      headers: headers,
      body: body,
    );
    await _ensureStatus(
      executed.response,
      executed.effectiveUri,
      expectedStatuses,
    );
    await _drainResponse(executed.response, executed.effectiveUri);
  }

  Future<_WebDavExecuted> _execute({
    required String method,
    required Uri uri,
    Map<String, String> headers = const <String, String>{},
    List<int>? body,
  }) async {
    var currentUri = _applyEffectiveOrigin(uri);
    final initialUri = currentUri;
    var sendAuth = true;
    var redirects = 0;
    var retriedDigest = false;

    while (true) {
      final trace = AppDiagnostics.active?.http(HttpService.webDav, method);
      try {
        final request = await _client
            .openUrl(method, currentUri)
            .timeout(_timeout);
        request.followRedirects = false;
        _applyBaseHeaders(
          request,
          method: method,
          uri: currentUri,
          sendAuth: sendAuth,
        );
        for (final entry in headers.entries) {
          request.headers.set(entry.key, entry.value);
        }
        if (body != null) {
          request.contentLength = body.length;
          request.add(body);
        } else if (method != 'GET' && method != 'HEAD') {
          // 显式 Content-Length: 0，避免 Nginx / kDrive / IIS / 123云盘 拒绝
          // 无体 MKCOL / DELETE 的 chunked 编码（411 / 400 / 415）。
          request.contentLength = 0;
        }
        final response = await request.close().timeout(_timeout);
        trace?.finish(status: response.statusCode);

        if (response.statusCode == HttpStatus.unauthorized &&
            sendAuth &&
            !retriedDigest &&
            _auth.acceptChallenge(
              response.headers[HttpHeaders.wwwAuthenticateHeader],
              alreadyTriedDigest: _auth.usesDigest,
            )) {
          await response.drain<void>().timeout(_timeout);
          retriedDigest = true;
          continue;
        }

        final redirect = _redirectTarget(
          response,
          currentUri,
          initialUri: initialUri,
          method: method,
          redirects: redirects,
          chainTrusted: sendAuth,
        );
        if (redirect != null) {
          await response.drain<void>().timeout(_timeout);
          sendAuth = sendAuth && _shouldPreserveAuth(currentUri, redirect);
          currentUri = redirect;
          redirects++;
          retriedDigest = false;
          continue;
        }

        return _WebDavExecuted(response: response, effectiveUri: currentUri);
      } on WebDavException catch (error) {
        trace?.finish(error: error);
        rethrow;
      } catch (error) {
        trace?.finish(error: error);
        throw WebDavException('WebDAV 请求失败: $error', uri: currentUri);
      }
    }
  }

  Future<String> _readTextBody(HttpClientResponse response, Uri uri) async {
    final bytes = <int>[];
    try {
      await for (final chunk in response.timeout(_timeout)) {
        bytes.addAll(chunk);
        if (bytes.length > _maxControlBodyBytes) {
          throw WebDavException(
            'WebDAV 控制响应体过大',
            statusCode: response.statusCode,
            uri: uri,
            isProtocolError: true,
          );
        }
      }
    } on WebDavException {
      rethrow;
    } catch (error) {
      throw WebDavException('WebDAV 读取响应失败: $error', uri: uri);
    }
    return utf8.decode(bytes, allowMalformed: true);
  }

  Future<void> _drainResponse(HttpClientResponse response, Uri uri) async {
    try {
      await response.drain<void>().timeout(_timeout);
    } catch (error) {
      throw WebDavException('WebDAV 读取响应失败: $error', uri: uri);
    }
  }

  Future<void> _ensureStatus(
    HttpClientResponse response,
    Uri uri,
    Set<int> expectedStatuses,
  ) async {
    if (expectedStatuses.contains(response.statusCode)) {
      return;
    }
    await response.drain<void>().timeout(_timeout).catchError((Object _) {});
    throw WebDavException(
      _messageForStatus(response.statusCode),
      statusCode: response.statusCode,
      uri: uri,
    );
  }

  HttpClient get _client {
    return _httpClient ??= (_clientFactory()
      ..connectionTimeout = _timeout
      ..idleTimeout = const Duration(seconds: 15));
  }

  void _applyBaseHeaders(
    HttpClientRequest request, {
    required String method,
    required Uri uri,
    required bool sendAuth,
  }) {
    request.headers.set(HttpHeaders.userAgentHeader, 'Jotsy WebDAV Sync');
    request.headers.set(HttpHeaders.acceptHeader, '*/*');
    if (sendAuth) {
      request.headers.set(
        HttpHeaders.authorizationHeader,
        _auth.authorizationFor(method: method, uri: uri),
      );
    }
  }

  Uri? _redirectTarget(
    HttpClientResponse response,
    Uri currentUri, {
    required Uri initialUri,
    required String method,
    required int redirects,
    required bool chainTrusted,
  }) {
    if (redirects >= _maxRedirects) return null;
    final code = response.statusCode;
    final isRedirect = switch (code) {
      HttpStatus.movedPermanently ||
      HttpStatus.found ||
      HttpStatus.temporaryRedirect ||
      HttpStatus.permanentRedirect => true,
      HttpStatus.seeOther => method == 'GET' || method == 'HEAD',
      _ => false,
    };
    if (!isRedirect) return null;
    final location = response.headers.value(HttpHeaders.locationHeader)?.trim();
    if (location == null || location.isEmpty) return null;
    final target = currentUri.resolve(location);
    if (target.scheme != 'http' && target.scheme != 'https') return null;

    final trusted =
        chainTrusted && _isTrustedRedirectTarget(currentUri, target);
    // 跨源、跨未知端口或 HTTPS→HTTP 降级只允许只读下载（如 123云盘 / Alist 302 /
    // pCloud / Yandex / Mail.ru 跳转签名 CDN）；写请求与目录操作禁止向不受信任
    // 目标重发备份内容或凭据。
    if (!_isReadOnlyMethod(method) && !trusted) {
      return null;
    }

    if (chainTrusted &&
        _isSameOrigin(initialUri, currentUri) &&
        (code == HttpStatus.movedPermanently ||
            code == HttpStatus.permanentRedirect) &&
        _isTrustedHttpsUpgrade(currentUri, target) &&
        currentUri.path == target.path) {
      _httpsUpgradedOrigin = (
        fromHost: currentUri.host,
        fromPort: _effectivePort(currentUri),
        toHost: target.host,
        toPort: _effectivePort(target),
      );
    }
    return target;
  }

  Uri _applyEffectiveOrigin(Uri uri) {
    final upgraded = _httpsUpgradedOrigin;
    if (upgraded == null ||
        uri.scheme.toLowerCase() != 'http' ||
        uri.host.toLowerCase() != upgraded.fromHost.toLowerCase() ||
        _effectivePort(uri) != upgraded.fromPort) {
      return uri;
    }
    return uri.replace(
      scheme: 'https',
      host: upgraded.toHost,
      port: upgraded.toPort,
    );
  }

  static bool _isReadOnlyMethod(String method) =>
      method == 'GET' || method == 'HEAD';

  static int _effectivePort(Uri uri) =>
      uri.hasPort ? uri.port : (uri.scheme.toLowerCase() == 'https' ? 443 : 80);

  static bool _isSameOrigin(Uri from, Uri to) {
    return from.scheme.toLowerCase() == to.scheme.toLowerCase() &&
        from.host.toLowerCase() == to.host.toLowerCase() &&
        _effectivePort(from) == _effectivePort(to);
  }

  /// 受限的同主机 HTTP→HTTPS 升级例外：标准 80→443，以及群晖 DSM WebDAV
  /// 固定的 5005→5006。其他同主机跨端口跳转一律视为不同源，防止凭据跨服务泄露。
  static bool _isTrustedHttpsUpgrade(Uri from, Uri to) {
    if (from.scheme.toLowerCase() != 'http' ||
        to.scheme.toLowerCase() != 'https' ||
        from.host.toLowerCase() != to.host.toLowerCase()) {
      return false;
    }
    final fromPort = _effectivePort(from);
    final toPort = _effectivePort(to);
    return (fromPort == 80 && toPort == 443) ||
        (fromPort == 5005 && toPort == 5006);
  }

  static bool _isTrustedRedirectTarget(Uri from, Uri to) =>
      _isSameOrigin(from, to) || _isTrustedHttpsUpgrade(from, to);

  /// 仅在同源（协议、主机、有效端口一致）或受限 HTTP→HTTPS 升级时保留认证头：
  /// 123云盘 / Alist 302 模式 / pCloud / Yandex / Mail.ru 跨主机或同主机跨端口
  /// 跳转一律剥离 Authorization，既防凭据泄露，也避免 OSS/S3 CDN 以 400/403 拒绝。
  static bool _shouldPreserveAuth(Uri from, Uri to) =>
      _isTrustedRedirectTarget(from, to);

  String _messageForStatus(int statusCode) {
    return switch (statusCode) {
      HttpStatus.unauthorized => 'WebDAV 认证失败，请检查用户名和密码/Token',
      HttpStatus.forbidden => 'WebDAV 无权限访问该目录',
      HttpStatus.notFound => 'WebDAV 路径不存在',
      HttpStatus.conflict => 'WebDAV 路径冲突或上级目录不存在',
      HttpStatus.requestEntityTooLarge => 'WebDAV 文件大小超出服务端限制',
      HttpStatus.tooManyRequests => 'WebDAV 请求过于频繁，请稍后再试',
      507 => 'WebDAV 服务器存储空间不足',
      _ => 'WebDAV 服务器返回异常状态',
    };
  }
}

class _WebDavExecuted {
  const _WebDavExecuted({required this.response, required this.effectiveUri});

  final HttpClientResponse response;
  final Uri effectiveUri;
}

class _WebDavTextResult {
  const _WebDavTextResult({
    required this.statusCode,
    required this.effectiveUri,
    required this.body,
  });

  final int statusCode;
  final Uri effectiveUri;
  final String body;
}
