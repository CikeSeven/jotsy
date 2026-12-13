// MCP 服务的本机配置（端口、令牌、网络与权限开关）及客户端配置文本生成。
//
// 职责边界：
// - 描述本地 Streamable HTTP MCP 服务的运行参数与工具权限；
// - 包含本机访问令牌（Bearer Token），只由 `McpConfigStore` 存在本机，不随备份
//   导出、不参与局域网同步；
// - 纯 Dart 模型与配置片段拼装，无 Flutter / IO 副作用。

import 'dart:convert';
import 'dart:math';

import 'package:meta/meta.dart';

/// 本地 MCP 服务配置。不可变；修改经 [copyWith] 得到新值后落盘。
@immutable
class McpConfig {
  const McpConfig({
    this.enabled = false,
    this.port = defaultPort,
    this.token = '',
    this.allowLan = false,
    this.allowWrites = false,
    this.allowDeletes = false,
    this.allowImages = true,
  });

  static const McpConfig defaults = McpConfig();

  /// 默认监听端口（避开常见开发端口与局域网同步端口）。
  static const int defaultPort = 38472;
  static const int minPort = 1024;
  static const int maxPort = 65535;

  /// Streamable HTTP 端点路径。
  static const String endpointPath = '/mcp';

  /// 令牌前缀，便于用户辨识来源。
  static const String tokenPrefix = 'jotsy_mcp_';

  /// 是否启动本地 MCP HTTP 服务（同时还受 `AppFeatures.mcp` 总开关控制）。
  final bool enabled;

  /// 监听端口（1024–65535）。
  final int port;

  /// 本机 Bearer Token（首次打开设置页或启动服务时自动生成）。
  final String token;

  /// 是否允许局域网设备访问（默认仅监听 `127.0.0.1`）。
  final bool allowLan;

  /// 是否向 MCP 客户端开放修改类工具（`AiToolEffect.write`）。默认关闭。
  final bool allowWrites;

  /// 是否向 MCP 客户端开放删除类工具（`AiToolEffect.destructive`）。默认关闭。
  final bool allowDeletes;

  /// 是否向 MCP 客户端开放看图工具（`view_images`）。默认开启。
  final bool allowImages;

  bool get hasToken => token.trim().isNotEmpty;

  /// 脱敏后的令牌展示文本，避免设置页直接暴露完整密钥。
  String get maskedToken {
    final value = token.trim();
    if (value.isEmpty) return '';
    if (value.length <= tokenPrefix.length + 6) {
      return '••••••••';
    }
    final tail = value.substring(value.length - 4);
    final head = value.startsWith(tokenPrefix)
        ? tokenPrefix
        : value.substring(0, 4);
    return '$head••••••••$tail';
  }

  /// 拼出完整的 MCP Streamable HTTP 端点 URL。
  String endpointUrl({String host = '127.0.0.1', int? portOverride}) {
    final effectivePort = portOverride ?? port;
    final formattedHost = host.contains(':') && !host.startsWith('[')
        ? '[$host]'
        : host;
    return 'http://$formattedHost:$effectivePort$endpointPath';
  }

  /// 生成标准 `mcpServers` JSON 配置（兼容 Cursor、Claude Desktop / Code、
  /// Windsurf、Cherry Studio、VS Code 等支持 Streamable HTTP 的客户端）。
  String standardClientJson({String host = '127.0.0.1', int? portOverride}) {
    final url = endpointUrl(host: host, portOverride: portOverride);
    final payload = <String, Object?>{
      'mcpServers': <String, Object?>{
        'jotsy': <String, Object?>{
          'type': 'http',
          'url': url,
          'headers': <String, String>{'Authorization': 'Bearer $token'},
        },
      },
    };
    return const JsonEncoder.withIndent('  ').convert(payload);
  }

  /// 生成 Claude Code 命令行一键添加指令。
  String claudeCodeCommand({String host = '127.0.0.1', int? portOverride}) {
    final url = endpointUrl(host: host, portOverride: portOverride);
    return 'claude mcp add --transport http jotsy $url '
        '--header "Authorization: Bearer $token"';
  }

  McpConfig copyWith({
    bool? enabled,
    int? port,
    String? token,
    bool? allowLan,
    bool? allowWrites,
    bool? allowDeletes,
    bool? allowImages,
  }) {
    return McpConfig(
      enabled: enabled ?? this.enabled,
      port: port ?? this.port,
      token: token ?? this.token,
      allowLan: allowLan ?? this.allowLan,
      allowWrites: allowWrites ?? this.allowWrites,
      allowDeletes: allowDeletes ?? this.allowDeletes,
      allowImages: allowImages ?? this.allowImages,
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'enabled': enabled,
    'port': port,
    'token': token,
    'allowLan': allowLan,
    'allowWrites': allowWrites,
    'allowDeletes': allowDeletes,
    'allowImages': allowImages,
  };

  String encode() => jsonEncode(toJson());

  /// 逐字段容错解码：缺字段或类型不对只回退该字段，不丢失其他已配选项。
  static McpConfig decode(String? raw) {
    if (raw == null || raw.trim().isEmpty) return defaults;
    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      return defaults;
    }
    if (decoded is! Map) return defaults;
    final map = decoded;

    bool readBool(String key, bool fallback) {
      final value = map[key];
      return value is bool ? value : fallback;
    }

    final rawPort = map['port'];
    final port = rawPort is int && isValidPort(rawPort) ? rawPort : defaultPort;
    final rawToken = map['token'];
    final token = rawToken is String ? rawToken.trim() : '';

    return McpConfig(
      enabled: readBool('enabled', defaults.enabled),
      port: port,
      token: token,
      allowLan: readBool('allowLan', defaults.allowLan),
      allowWrites: readBool('allowWrites', defaults.allowWrites),
      allowDeletes: readBool('allowDeletes', defaults.allowDeletes),
      allowImages: readBool('allowImages', defaults.allowImages),
    );
  }

  static bool isValidPort(int value) => value >= minPort && value <= maxPort;

  /// 生成 256-bit 加密级随机访问令牌（`jotsy_mcp_` 前缀 + base64url 无填充）。
  static String generateToken([Random? random]) {
    final rng = random ?? Random.secure();
    final bytes = List<int>.generate(32, (_) => rng.nextInt(256));
    final body = base64UrlEncode(bytes).replaceAll('=', '');
    return '$tokenPrefix$body';
  }

  @override
  bool operator ==(Object other) =>
      other is McpConfig &&
      other.enabled == enabled &&
      other.port == port &&
      other.token == token &&
      other.allowLan == allowLan &&
      other.allowWrites == allowWrites &&
      other.allowDeletes == allowDeletes &&
      other.allowImages == allowImages;

  @override
  int get hashCode => Object.hash(
    enabled,
    port,
    token,
    allowLan,
    allowWrites,
    allowDeletes,
    allowImages,
  );
}
