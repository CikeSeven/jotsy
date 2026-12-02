import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

/// WebDAV HTTP 认证（Basic + Digest，RFC 7617 / RFC 2617 / RFC 7616）。
///
/// 职责边界：
/// - 默认走 Basic 认证（0 额外往返）；遇到 401 且服务端返回 `Digest` 质询
///   （如部分 Apache / 威联通 / 群晖 / 路由器 / Seafile / InfiniCLOUD 配置）
///   时自动切换为 Digest 并缓存质询供后续请求复用；
/// - 纯 Dart 计算，不发起网络请求、不落盘凭据。
class WebDavAuthenticator {
  WebDavAuthenticator({
    required this.username,
    required this.password,
    Random? random,
  }) : _random = random ?? Random.secure();

  final String username;
  final String password;
  final Random _random;

  WebDavDigestChallenge? _digest;
  int _nonceCount = 0;

  bool get usesDigest => _digest != null;

  String get basicHeader {
    final token = base64Encode(utf8.encode('$username:$password'));
    return 'Basic $token';
  }

  /// 为本次 HTTP 请求生成 `Authorization` 请求头值。
  String authorizationFor({required String method, required Uri uri}) {
    final challenge = _digest;
    if (challenge == null) {
      return basicHeader;
    }
    final header = _buildDigestHeader(challenge, method: method, uri: uri);
    return header ?? basicHeader;
  }

  /// 收到 `401 Unauthorized` 时尝试接受服务端的 Digest 质询。
  ///
  /// 返回 true 表示已切换到（或刷新了）有效的 Digest 质询，调用方应重试一次；
  /// [alreadyTriedDigest] 为 true 时，仅当服务端明确返回 `stale=true`（nonce 过期）
  /// 或切换到新的保护空间（`realm` 变化，例如列表与下载路径使用不同 realm）才重试，
  /// 避免同一质询下凭据错误陷入死循环。
  bool acceptChallenge(
    Iterable<String>? wwwAuthenticateHeaders, {
    required bool alreadyTriedDigest,
  }) {
    final challenge = WebDavDigestChallenge.tryParseHeaders(
      wwwAuthenticateHeaders,
    );
    if (challenge == null || !challenge.isSupported) {
      return false;
    }
    final current = _digest;
    final realmChanged = current != null && current.realm != challenge.realm;
    if (alreadyTriedDigest && !challenge.stale && !realmChanged) {
      return false;
    }
    _digest = challenge;
    _nonceCount = 0;
    return true;
  }

  String? _buildDigestHeader(
    WebDavDigestChallenge challenge, {
    required String method,
    required Uri uri,
  }) {
    final hash = _hashForAlgorithm(challenge.algorithm);
    if (hash == null) {
      return null;
    }
    final useQopAuth = challenge.qop.any(
      (item) => item.toLowerCase() == 'auth',
    );
    if (challenge.qop.isNotEmpty && !useQopAuth) {
      // 仅支持 auth-int 时需要把整个流式请求体读入内存做摘要，拒绝降级为不支持。
      return null;
    }

    final digestUri = _digestUri(uri);
    final isSession = challenge.algorithm.toUpperCase().endsWith('-SESS');
    final needsCnonce = useQopAuth || isSession;
    final cnonce = needsCnonce ? _randomHex(8) : null;

    var ha1 = hash('$username:${challenge.realm}:$password');
    if (isSession) {
      ha1 = hash('$ha1:${challenge.nonce}:$cnonce');
    }
    final ha2 = hash('$method:$digestUri');

    final String responseDigest;
    String? ncHex;
    if (useQopAuth) {
      _nonceCount++;
      ncHex = _nonceCount.toRadixString(16).padLeft(8, '0');
      responseDigest = hash('$ha1:${challenge.nonce}:$ncHex:$cnonce:auth:$ha2');
    } else {
      responseDigest = hash('$ha1:${challenge.nonce}:$ha2');
    }

    final parts = <String>[
      _formatUsernameParam(username),
      'realm="${_escapeQuoted(challenge.realm)}"',
      'nonce="${_escapeQuoted(challenge.nonce)}"',
      'uri="${_escapeQuoted(digestUri)}"',
      'response="$responseDigest"',
      if (challenge.rawAlgorithm != null) 'algorithm=${challenge.rawAlgorithm}',
      if (challenge.opaque != null)
        'opaque="${_escapeQuoted(challenge.opaque!)}"',
      if (useQopAuth) ...<String>['qop=auth', 'nc=$ncHex'],
      if (cnonce != null) 'cnonce="$cnonce"',
    ];
    return 'Digest ${parts.join(', ')}';
  }

  /// 按 RFC 7616 §3.4 格式化用户名参数：纯可打印 ASCII 用 `username="..."`，
  /// 含中文等非 ASCII 字符时改用 `username*=UTF-8''...`（RFC 5987），避免
  /// `dart:io` 设置 HTTP 请求头时抛出 `FormatException`；摘要计算仍用原始用户名。
  static String _formatUsernameParam(String username) {
    final isPrintableAscii = username.codeUnits.every(
      (code) => code >= 0x20 && code <= 0x7E,
    );
    if (isPrintableAscii) {
      return 'username="${_escapeQuoted(username)}"';
    }
    return "username*=UTF-8''${_encodeRfc5987(username)}";
  }

  static String _encodeRfc5987(String value) {
    final bytes = utf8.encode(value);
    final buffer = StringBuffer();
    for (final byte in bytes) {
      if (_isRfc5987AttrChar(byte)) {
        buffer.writeCharCode(byte);
      } else {
        buffer
          ..write('%')
          ..write(byte.toRadixString(16).toUpperCase().padLeft(2, '0'));
      }
    }
    return buffer.toString();
  }

  static bool _isRfc5987AttrChar(int byte) {
    if ((byte >= 0x30 && byte <= 0x39) ||
        (byte >= 0x41 && byte <= 0x5A) ||
        (byte >= 0x61 && byte <= 0x7A)) {
      return true;
    }
    return switch (byte) {
      0x21 || // !
      0x23 || // #
      0x24 || // $
      0x26 || // &
      0x2B || // +
      0x2D || // -
      0x2E || // .
      0x5E || // ^
      0x5F || // _
      0x60 || // `
      0x7C || // |
      0x7E => true, // ~
      _ => false,
    };
  }

  String _randomHex(int bytes) => List<String>.generate(
    bytes,
    (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();

  static String _digestUri(Uri uri) {
    final path = uri.path.isEmpty ? '/' : uri.path;
    return uri.hasQuery ? '$path?${uri.query}' : path;
  }

  static String _escapeQuoted(String value) =>
      value.replaceAll('\\', '\\\\').replaceAll('"', '\\"');

  static String Function(String input)? _hashForAlgorithm(String algorithm) {
    return switch (algorithm.toUpperCase()) {
      'MD5' ||
      'MD5-SESS' => (input) => md5.convert(utf8.encode(input)).toString(),
      'SHA-256' || 'SHA-256-SESS' =>
        (input) => sha256.convert(utf8.encode(input)).toString(),
      _ => null,
    };
  }
}

/// 解析后的 HTTP Digest 认证质询。
class WebDavDigestChallenge {
  const WebDavDigestChallenge({
    required this.realm,
    required this.nonce,
    this.qop = const <String>[],
    this.opaque,
    this.rawAlgorithm,
    this.stale = false,
  });

  final String realm;
  final String nonce;
  final List<String> qop;
  final String? opaque;
  final String? rawAlgorithm;
  final bool stale;

  String get algorithm => (rawAlgorithm ?? 'MD5').trim().toUpperCase();

  bool get isSupported {
    final algoOk = switch (algorithm) {
      'MD5' || 'MD5-SESS' || 'SHA-256' || 'SHA-256-SESS' => true,
      _ => false,
    };
    if (!algoOk) return false;
    return qop.isEmpty || qop.any((item) => item.toLowerCase() == 'auth');
  }

  /// 从一组 `WWW-Authenticate` 头中解析出首个支持的 Digest 质询。
  ///
  /// 兼容：多行 `WWW-Authenticate` 头、单行多质询（如 `Basic ..., Digest ...`）、
  /// 以及服务端同时给出 `SHA-256` 与 `MD5` 质询的情况。
  static WebDavDigestChallenge? tryParseHeaders(Iterable<String>? headers) {
    if (headers == null) return null;
    WebDavDigestChallenge? fallback;
    for (final header in headers) {
      for (final challenge in _parseHeader(header)) {
        if (challenge.isSupported) return challenge;
        fallback ??= challenge;
      }
    }
    return fallback;
  }

  static List<WebDavDigestChallenge> _parseHeader(String header) {
    final results = <WebDavDigestChallenge>[];
    String? currentScheme;
    Map<String, String>? digestParams;

    void flushDigest() {
      final params = digestParams;
      digestParams = null;
      if (params == null) return;
      final realm = params['realm'];
      final nonce = params['nonce'];
      if (realm == null || nonce == null || nonce.isEmpty) return;
      final rawQop = params['qop'] ?? '';
      final qop = rawQop
          .split(',')
          .map((item) => item.trim())
          .where((item) => item.isNotEmpty)
          .toList(growable: false);
      results.add(
        WebDavDigestChallenge(
          realm: realm,
          nonce: nonce,
          qop: qop,
          opaque: params['opaque'],
          rawAlgorithm: params['algorithm'],
          stale: params['stale']?.toLowerCase() == 'true',
        ),
      );
    }

    var index = 0;
    final length = header.length;

    void skipSeparators() {
      while (index < length) {
        final code = header.codeUnitAt(index);
        if (code == 0x20 || code == 0x09 || code == 0x2C) {
          index++;
        } else {
          break;
        }
      }
    }

    void skipSpaces() {
      while (index < length) {
        final code = header.codeUnitAt(index);
        if (code == 0x20 || code == 0x09) {
          index++;
        } else {
          break;
        }
      }
    }

    String readToken() {
      final start = index;
      while (index < length) {
        final code = header.codeUnitAt(index);
        if (code == 0x20 ||
            code == 0x09 ||
            code == 0x2C ||
            code == 0x3D ||
            code == 0x22) {
          break;
        }
        index++;
      }
      return header.substring(start, index);
    }

    String readQuoted() {
      // 跳过开头的双引号。
      index++;
      final buffer = StringBuffer();
      while (index < length) {
        final ch = header[index++];
        if (ch == '\\' && index < length) {
          buffer.write(header[index++]);
          continue;
        }
        if (ch == '"') break;
        buffer.write(ch);
      }
      return buffer.toString();
    }

    while (index < length) {
      skipSeparators();
      if (index >= length) break;
      final token = readToken();
      if (token.isEmpty) {
        index++;
        continue;
      }
      skipSpaces();
      if (index < length && header.codeUnitAt(index) == 0x3D) {
        // key=value 参数。
        index++;
        skipSpaces();
        final String value;
        if (index < length && header.codeUnitAt(index) == 0x22) {
          value = readQuoted();
        } else {
          value = readToken();
        }
        if (currentScheme == 'digest') {
          digestParams ??= <String, String>{};
          digestParams![token.toLowerCase()] = value;
        }
      } else {
        // 新的认证方案名（Basic / Digest / Bearer ...）。
        if (currentScheme == 'digest') {
          flushDigest();
        }
        currentScheme = token.toLowerCase();
        if (currentScheme == 'digest') {
          digestParams = <String, String>{};
        }
      }
    }
    if (currentScheme == 'digest') {
      flushDigest();
    }
    return results;
  }
}
