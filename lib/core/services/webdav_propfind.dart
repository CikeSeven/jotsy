import 'dart:io';

import 'package:xml/xml.dart';

import 'webdav_models.dart';

/// WebDAV `PROPFIND` 请求体与 RFC 4918 `<multistatus>` 响应解析。
///
/// 职责边界：
/// - 纯解析与路径归属计算，不发起网络请求；
/// - 严格校验 `<multistatus>` 根节点，拒绝把 HTML 登录页 / 代理错误页误判为空目录；
/// - 仅从 2xx `<propstat>` 读取属性，避免被 404 `<propstat>` 中的空元素遮蔽；
/// - 统一在“解码后路径段”上比对目录与直属子项，解决中文/空格/大小写/反向代理
///   路径改写/相对 href 导致的重复拼路径 404。

const String webDavPropfindDepth0Body =
    '<?xml version="1.0" encoding="utf-8"?>'
    '<D:propfind xmlns:D="DAV:">'
    '<D:prop><D:resourcetype/></D:prop>'
    '</D:propfind>';

const String webDavPropfindDepth1Body =
    '<?xml version="1.0" encoding="utf-8"?>'
    '<D:propfind xmlns:D="DAV:">'
    '<D:prop>'
    '<D:resourcetype/>'
    '<D:getcontentlength/>'
    '<D:getlastmodified/>'
    '<D:getetag/>'
    '</D:prop>'
    '</D:propfind>';

/// `PROPFIND Depth: 0` 对目录的探查结果。
enum WebDavDirectoryProbe { directory, file, notFound }

/// 解析 `PROPFIND Depth: 0` 的 XML 响应，判定路径是目录、同名文件还是不存在。
WebDavDirectoryProbe parseWebDavDirectoryProbe({
  required String rawXml,
  required Uri requestUri,
  required int statusCode,
}) {
  final document = _parseMultistatusDocument(rawXml, requestUri, statusCode);
  final rawResponses = _parseRawResponses(document, requestUri);
  if (rawResponses.isEmpty) {
    // 极简服务端在空目录上可能返回空的 <multistatus/>，按目录存在处理。
    return WebDavDirectoryProbe.directory;
  }

  final requestSegments = _decodedUriSegments(requestUri);
  _RawPropfindEntry? self = _findSelfEntry(rawResponses, requestSegments);
  if (self == null &&
      rawResponses.length == 1 &&
      !_isStrictDescendant(rawResponses.single.segments, requestSegments)) {
    self = rawResponses.single;
  }

  if (self != null) {
    final failureStatus = self.failureStatusCode;
    if (failureStatus == HttpStatus.notFound) {
      return WebDavDirectoryProbe.notFound;
    }
    if (failureStatus != null) {
      throw WebDavException(
        'WebDAV 目录探查失败',
        statusCode: failureStatus,
        uri: requestUri,
      );
    }
    if (self.isDirectory) {
      return WebDavDirectoryProbe.directory;
    }
    // 明确返回了非集合的文件特征且无子项：路径被同名文件占用。
    // 个别简陋服务端对空目录既省略末尾 `/` 又省略 <resourcetype> 与大小，
    // 缺少明确文件特征时按目录存在处理，避免误报 409。
    final hasChildren = rawResponses.any(
      (entry) => !identical(entry, self) && entry.isOk,
    );
    if (!hasChildren && self.hasExplicitFileSignal) {
      return WebDavDirectoryProbe.file;
    }
  }
  return WebDavDirectoryProbe.directory;
}

/// 解析 `PROPFIND Depth: 1` 的 XML 响应，返回 [remoteDirectory] 的直属条目。
///
/// 返回的 [WebDavRemoteFile.path] 始终规范化为相对于 `baseUri` 的逻辑路径
/// （`'$normalizedDirectory$fileName'`），彻底避免服务端 href 编码、大小写或
/// 反向代理前缀与 `baseUri` 不一致时后续 GET/DELETE 拼出双倍前缀 404。
List<WebDavRemoteFile> parseWebDavPropfindList({
  required String rawXml,
  required Uri requestUri,
  required String remoteDirectory,
  required int statusCode,
}) {
  final document = _parseMultistatusDocument(rawXml, requestUri, statusCode);
  final normalizedDir = WebDavConfig.normalizeRemoteDirectory(remoteDirectory);
  final remoteDirSegments = WebDavConfig.splitLogicalPathSegments(
    normalizedDir,
  );
  final requestSegments = _decodedUriSegments(requestUri);
  final rawResponses = _parseRawResponses(document, requestUri);

  if (rawResponses.isEmpty) {
    return const <WebDavRemoteFile>[];
  }

  // 先检查目录自身的状态：防止 HTTP 207 内对目录自身报 403/404 时被误当成空目录，
  // 跳过建目录或误报连接成功；同时排除明确属于直属/后代子项的响应，避免把目录里
  // 唯一失败的子项误判为目录自身失败。
  final rawSelf = _findSelfEntry(rawResponses, requestSegments);
  _RawPropfindEntry? proxySelf;
  if (rawSelf == null && rawResponses.length == 1) {
    final only = rawResponses.single;
    final looksLikeProxySelf =
        !_isStrictDescendant(only.segments, requestSegments) &&
        (remoteDirSegments.isNotEmpty
            ? _endsWithSegments(only.segments, remoteDirSegments)
            : only.isDirectory);
    if (looksLikeProxySelf) {
      proxySelf = only;
    }
  }
  final selfFailure =
      rawSelf?.failureStatusCode ?? proxySelf?.failureStatusCode;
  if (selfFailure != null) {
    throw WebDavException(
      'WebDAV 目录列表失败',
      statusCode: selfFailure,
      uri: requestUri,
    );
  }

  // 仅丢弃明确 404 的不存在子项；保留 403/423/5xx 等“存在但不可读”的子项。
  // 这样即便某份已提交的 .idx 在 PROPFIND 中返回 403，它仍会出现在清单里，
  // planIncrementalPrune 会按“读不出的链不动”原则跳过该链，不会误删其 .snap / .pack。
  final allEntries = rawResponses
      .where((entry) => entry.failureStatusCode != HttpStatus.notFound)
      .toList(growable: false);
  if (allEntries.isEmpty) {
    return const <WebDavRemoteFile>[];
  }

  final selfEntry = rawSelf != null && rawSelf.isOk ? rawSelf : null;
  if (selfEntry != null &&
      !selfEntry.isDirectory &&
      selfEntry.hasExplicitFileSignal &&
      allEntries.length == 1) {
    throw WebDavException(
      'WebDAV 远程路径指向文件而不是目录',
      statusCode: HttpStatus.conflict,
      uri: requestUri,
    );
  }

  final dirSegments = _resolveEffectiveDirectorySegments(
    allEntries,
    requestSegments: requestSegments,
    remoteDirSegments: remoteDirSegments,
    selfEntry: selfEntry,
  );

  final files = <WebDavRemoteFile>[];
  final seen = <String>{};
  for (final entry in allEntries) {
    if (_segmentsEqual(entry.segments, dirSegments, ignoreCase: false) ||
        (identical(entry, selfEntry))) {
      continue;
    }
    if (entry.segments.length != dirSegments.length + 1) {
      continue;
    }
    final exactPrefix = _hasPrefix(
      entry.segments,
      dirSegments,
      ignoreCase: false,
    );
    final ciPrefix =
        exactPrefix ||
        _hasPrefix(entry.segments, dirSegments, ignoreCase: true);
    if (!ciPrefix) {
      continue;
    }
    final fileName = entry.segments.last;
    if (fileName.isEmpty) {
      continue;
    }
    final dedupKey = '${entry.isDirectory ? 'd' : 'f'}:$fileName';
    if (!seen.add(dedupKey)) {
      continue;
    }
    final basePath = normalizedDir == '/'
        ? '/$fileName'
        : '$normalizedDir$fileName';
    files.add(
      WebDavRemoteFile(
        path: entry.isDirectory ? '$basePath/' : basePath,
        fileName: fileName,
        isDirectory: entry.isDirectory,
        size: entry.size,
        lastModified: entry.lastModified,
        etag: entry.etag,
      ),
    );
  }
  files.sort((a, b) => a.fileName.compareTo(b.fileName));
  return files;
}

XmlDocument _parseMultistatusDocument(
  String rawXml,
  Uri requestUri,
  int statusCode,
) {
  final cleaned = rawXml.startsWith('\uFEFF') ? rawXml.substring(1) : rawXml;
  final XmlDocument document;
  try {
    document = XmlDocument.parse(cleaned.trim());
  } on XmlException catch (error) {
    throw WebDavException(
      'WebDAV PROPFIND 响应格式错误: ${error.message}',
      statusCode: statusCode,
      uri: requestUri,
      isProtocolError: true,
    );
  }
  if (document.rootElement.localName.toLowerCase() != 'multistatus') {
    throw WebDavException(
      'WebDAV PROPFIND 响应不是有效的 multistatus 文档',
      statusCode: statusCode,
      uri: requestUri,
      isProtocolError: true,
    );
  }
  return document;
}

List<_RawPropfindEntry> _parseRawResponses(
  XmlDocument document,
  Uri requestUri,
) {
  final results = <_RawPropfindEntry>[];
  for (final response in _findElementsByLocalName(document, 'response')) {
    final href = _firstChildByLocalName(response, 'href')?.innerText.trim();
    if (href == null || href.isEmpty) {
      continue;
    }
    final parsedHref = _parseHref(href, requestUri);
    final directStatus = _parseStatusCode(
      _firstChildByLocalName(response, 'status')?.innerText,
    );

    var hasResourceType = false;
    var hasCollection = false;
    var hasOkPropstat = false;
    int? errorPropstatStatus;
    int? size;
    DateTime? lastModified;
    String? etag;

    final propstats = _childrenByLocalName(response, 'propstat').toList();
    for (final propstat in propstats) {
      final propStatus = _parseStatusCode(
        _firstChildByLocalName(propstat, 'status')?.innerText,
      );
      // 跳过 404/403 等失败的 propstat，避免里面的空元素覆盖有效属性。
      if (propStatus != null && (propStatus < 200 || propStatus >= 300)) {
        if (propStatus != HttpStatus.notFound) {
          errorPropstatStatus ??= propStatus;
        }
        continue;
      }
      hasOkPropstat = true;
      final prop = _firstChildByLocalName(propstat, 'prop');
      if (prop == null) continue;

      final resourceType = _firstChildByLocalName(prop, 'resourcetype');
      if (resourceType != null) {
        hasResourceType = true;
        if (_findElementsByLocalName(resourceType, 'collection').isNotEmpty) {
          hasCollection = true;
        }
      }
      final contentType = _firstChildByLocalName(
        prop,
        'getcontenttype',
      )?.innerText.trim().toLowerCase();
      if (contentType == 'httpd/unix-directory') {
        hasCollection = true;
      }
      size ??= _parseInt(
        _firstChildByLocalName(prop, 'getcontentlength')?.innerText,
      );
      lastModified ??= parseWebDavHttpDate(
        _firstChildByLocalName(prop, 'getlastmodified')?.innerText,
      );
      final rawEtag = _firstChildByLocalName(prop, 'getetag')?.innerText.trim();
      if (etag == null && rawEtag != null && rawEtag.isNotEmpty) {
        etag = rawEtag;
      }
    }

    results.add(
      _RawPropfindEntry(
        segments: parsedHref.segments,
        isDirectory: hasCollection || parsedHref.endsWithSlash,
        hasExplicitFileSignal:
            !hasCollection && (hasResourceType || size != null),
        directStatusCode: directStatus,
        errorPropstatStatusCode: hasOkPropstat ? null : errorPropstatStatus,
        size: size,
        lastModified: lastModified,
        etag: etag,
      ),
    );
  }
  return results;
}

_RawPropfindEntry? _findSelfEntry(
  List<_RawPropfindEntry> entries,
  List<String> requestSegments,
) {
  for (final entry in entries) {
    if (_segmentsEqual(entry.segments, requestSegments, ignoreCase: false)) {
      return entry;
    }
  }
  for (final entry in entries) {
    if (_segmentsEqual(entry.segments, requestSegments, ignoreCase: true)) {
      return entry;
    }
  }
  return null;
}

/// 推导出服务端 href 命名空间中代表当前目录的路径段。
///
/// 优先级：
/// 1. 与请求路径精确或大小写不敏感匹配的自节点；
/// 2. 服务端省略了自节点，但已有直属子项落在请求路径下：优先采用请求路径，避免
///    同目录里存在子目录及其后代时误把子目录当成根；
/// 3. 反向代理改写了前缀（无任何直属子项落在请求路径下）时，寻找作为其他条目
///    严格前缀的最短目录节点；
/// 4. 仅返回一个目录节点（空目录 + 反向代理）；
/// 5. 反向代理 + 省略自节点时检查所有条目的公共父路径后缀是否与 `remoteDirectory`
///    一致，否则回落到请求路径段。
List<String> _resolveEffectiveDirectorySegments(
  List<_RawPropfindEntry> entries, {
  required List<String> requestSegments,
  required List<String> remoteDirSegments,
  required _RawPropfindEntry? selfEntry,
}) {
  if (selfEntry != null) {
    return selfEntry.segments;
  }

  final hasRequestDirectChild = entries.any(
    (entry) =>
        entry.segments.length == requestSegments.length + 1 &&
        _hasPrefix(entry.segments, requestSegments, ignoreCase: true),
  );
  if (hasRequestDirectChild) {
    return requestSegments;
  }

  _RawPropfindEntry? shortestPrefixDir;
  for (final candidate in entries) {
    if (!candidate.isDirectory) continue;
    final isStrictPrefixOfAny = entries.any(
      (other) =>
          !identical(other, candidate) &&
          other.segments.length > candidate.segments.length &&
          _hasPrefix(other.segments, candidate.segments, ignoreCase: false),
    );
    if (isStrictPrefixOfAny) {
      if (shortestPrefixDir == null ||
          candidate.segments.length < shortestPrefixDir.segments.length) {
        shortestPrefixDir = candidate;
      }
    }
  }
  if (shortestPrefixDir != null) {
    return shortestPrefixDir.segments;
  }

  if (entries.length == 1 && entries.single.isDirectory) {
    return entries.single.segments;
  }

  // 反向代理改写路径且服务端未返回自节点时，核对所有条目是否共享同一父目录。
  final nonEmptyEntries = entries
      .where((entry) => entry.segments.isNotEmpty)
      .toList(growable: false);
  if (nonEmptyEntries.isNotEmpty) {
    final candidateParent = nonEmptyEntries.first.segments.sublist(
      0,
      nonEmptyEntries.first.segments.length - 1,
    );
    final allShareParent = nonEmptyEntries.every(
      (entry) =>
          entry.segments.length == candidateParent.length + 1 &&
          _hasPrefix(entry.segments, candidateParent, ignoreCase: false),
    );
    if (allShareParent &&
        _endsWithSegments(candidateParent, remoteDirSegments)) {
      return candidateParent;
    }
  }

  return requestSegments;
}

({List<String> segments, bool endsWithSlash}) _parseHref(
  String href,
  Uri requestUri,
) {
  final trimmed = href.trim();
  String rawPath;
  final schemeAuthority = RegExp(
    r'^https?://[^/?#]*',
    caseSensitive: false,
  ).firstMatch(trimmed);
  if (schemeAuthority != null) {
    rawPath = trimmed.substring(schemeAuthority.end);
    final queryIndex = rawPath.indexOf('?');
    if (queryIndex >= 0) {
      rawPath = rawPath.substring(0, queryIndex);
    }
    if (rawPath.isEmpty) {
      rawPath = '/';
    }
  } else {
    final queryIndex = trimmed.indexOf('?');
    final pathPart = queryIndex >= 0
        ? trimmed.substring(0, queryIndex)
        : trimmed;
    if (pathPart.startsWith('/')) {
      rawPath = pathPart;
    } else {
      // 相对 href（如 `backup.zip` 或 `./backup.zip`）：相对于当前目录路径解析。
      final base = requestUri.path.isEmpty
          ? '/'
          : (requestUri.path.endsWith('/')
                ? requestUri.path
                : '${requestUri.path}/');
      rawPath = '$base$pathPart';
    }
  }

  rawPath = rawPath.replaceAll('\\', '/');
  final endsWithSlash = rawPath.endsWith('/');

  final segments = <String>[];
  for (final rawSegment in rawPath.split('/')) {
    if (rawSegment.isEmpty) continue;
    final decoded = _safeDecodeSegment(rawSegment);
    if (decoded.isEmpty || decoded == '.') continue;
    if (decoded == '..') {
      if (segments.isNotEmpty) segments.removeLast();
      continue;
    }
    segments.add(decoded);
  }
  return (segments: segments, endsWithSlash: endsWithSlash);
}

List<String> _decodedUriSegments(Uri uri) {
  try {
    return uri.pathSegments
        .where(
          (segment) => segment.isNotEmpty && segment != '.' && segment != '..',
        )
        .toList(growable: false);
  } on FormatException {
    return _parseHref(uri.path, uri).segments;
  }
}

String _safeDecodeSegment(String segment) {
  if (!segment.contains('%')) {
    return segment;
  }
  try {
    return Uri.decodeComponent(segment);
  } catch (_) {
    return segment;
  }
}

bool _segmentsEqual(
  List<String> a,
  List<String> b, {
  required bool ignoreCase,
}) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (ignoreCase) {
      if (a[i].toLowerCase() != b[i].toLowerCase()) return false;
    } else if (a[i] != b[i]) {
      return false;
    }
  }
  return true;
}

bool _hasPrefix(
  List<String> segments,
  List<String> prefix, {
  required bool ignoreCase,
}) {
  if (segments.length < prefix.length) return false;
  for (var i = 0; i < prefix.length; i++) {
    if (ignoreCase) {
      if (segments[i].toLowerCase() != prefix[i].toLowerCase()) return false;
    } else if (segments[i] != prefix[i]) {
      return false;
    }
  }
  return true;
}

bool _isStrictDescendant(List<String> segments, List<String> parent) {
  return segments.length > parent.length &&
      _hasPrefix(segments, parent, ignoreCase: true);
}

bool _endsWithSegments(List<String> segments, List<String> suffix) {
  if (suffix.isEmpty) return true;
  if (segments.length < suffix.length) return false;
  final offset = segments.length - suffix.length;
  for (var i = 0; i < suffix.length; i++) {
    if (segments[offset + i].toLowerCase() != suffix[i].toLowerCase()) {
      return false;
    }
  }
  return true;
}

Iterable<XmlElement> _findElementsByLocalName(XmlNode node, String localName) {
  final target = localName.toLowerCase();
  return node.descendantElements.where(
    (element) => element.localName.toLowerCase() == target,
  );
}

Iterable<XmlElement> _childrenByLocalName(XmlElement parent, String localName) {
  final target = localName.toLowerCase();
  return parent.childElements.where(
    (element) => element.localName.toLowerCase() == target,
  );
}

XmlElement? _firstChildByLocalName(XmlElement parent, String localName) {
  final target = localName.toLowerCase();
  for (final child in parent.childElements) {
    if (child.localName.toLowerCase() == target) {
      return child;
    }
  }
  return null;
}

int? _parseStatusCode(String? raw) {
  final value = raw?.trim();
  if (value == null || value.isEmpty) return null;
  final match = RegExp(r'HTTP/\S+\s+(\d{3})\b').firstMatch(value);
  return match == null ? null : int.tryParse(match.group(1)!);
}

int? _parseInt(String? raw) {
  final value = raw?.trim();
  if (value == null || value.isEmpty) return null;
  return int.tryParse(value);
}

/// 解析 WebDAV `<getlastmodified>` 日期：支持 RFC 1123（GMT / UTC / +0000）
/// 与 ISO-8601。
DateTime? parseWebDavHttpDate(String? raw) {
  final value = raw?.trim();
  if (value == null || value.isEmpty) {
    return null;
  }
  try {
    return HttpDate.parse(value);
  } catch (_) {
    final normalizedGmt = value.replaceFirst(
      RegExp(r'\s+(UTC|[+-]00:?00)$', caseSensitive: false),
      ' GMT',
    );
    if (normalizedGmt != value) {
      try {
        return HttpDate.parse(normalizedGmt);
      } catch (_) {
        // 回落到 ISO-8601 解析。
      }
    }
    return DateTime.tryParse(value);
  }
}

class _RawPropfindEntry {
  const _RawPropfindEntry({
    required this.segments,
    required this.isDirectory,
    required this.hasExplicitFileSignal,
    this.directStatusCode,
    this.errorPropstatStatusCode,
    this.size,
    this.lastModified,
    this.etag,
  });

  final List<String> segments;
  final bool isDirectory;
  final bool hasExplicitFileSignal;
  final int? directStatusCode;
  final int? errorPropstatStatusCode;
  final int? size;
  final DateTime? lastModified;
  final String? etag;

  int? get failureStatusCode {
    final direct = directStatusCode;
    if (direct != null && (direct < 200 || direct >= 300)) {
      return direct;
    }
    return errorPropstatStatusCode;
  }

  bool get isOk => failureStatusCode == null;
}
