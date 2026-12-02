import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/services/cloud_backup_models.dart';
import 'package:node_diary/core/services/cloud_backup_webdav.dart';
import 'package:node_diary/core/services/webdav_client.dart';
import 'package:node_diary/core/services/webdav_models.dart';

void main() {
  late Directory tempDir;
  late HttpServer server;
  late List<_RecordedRequest> requests;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('jotsy_webdav_test_');
    await Directory('${tempDir.path}/dav').create();
    requests = <_RecordedRequest>[];
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _serveWebDav(server, tempDir, requests);
  });

  tearDown(() async {
    await server.close(force: true);
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  WebDavConfig config({
    String? serverUrl,
    String remoteDirectory = '/jotsy/nested/',
  }) {
    return WebDavConfig(
      serverUrl:
          serverUrl ?? 'http://${server.address.host}:${server.port}/dav/',
      username: 'alice',
      password: 'secret',
      remoteDirectory: remoteDirectory,
    );
  }

  test(
    'sends Basic auth, strict headers and recursively creates directories',
    () async {
      final client = WebDavClient(config: config());
      addTearDown(client.close);

      await client.ensureDirectory(config().normalizedRemoteDirectory);

      final mkcols = requests
          .where((request) => request.method == 'MKCOL')
          .toList();
      expect(mkcols.map((r) => r.path), ['/dav/jotsy/', '/dav/jotsy/nested/']);
      expect(mkcols.every((r) => r.contentLength == 0), isTrue);
      final propfinds = requests
          .where((request) => request.method == 'PROPFIND')
          .toList();
      expect(
        propfinds.every(
          (r) =>
              (r.contentType ?? '').startsWith('application/xml') &&
              r.depth == '0',
        ),
        isTrue,
      );
      expect(
        requests.every(
          (request) =>
              request.authorization ==
              'Basic ${base64Encode(utf8.encode('alice:secret'))}',
        ),
        isTrue,
      );
    },
  );

  test(
    'uploads and downloads files with progress total without buffering',
    () async {
      final client = WebDavClient(config: config());
      addTearDown(client.close);
      final local = File('${tempDir.path}/local.zip');
      await local.writeAsString('backup-body');

      await client.ensureDirectory(config().normalizedRemoteDirectory);
      await client.putFile(
        remotePath: '/jotsy/nested/jotsy_backup_20260615_100000.zip',
        file: local,
      );
      final downloaded = File('${tempDir.path}/download.zip');
      int? reportedTotal;
      var reportedTransferred = 0;
      await client.downloadFile(
        remotePath: '/jotsy/nested/jotsy_backup_20260615_100000.zip',
        targetFile: downloaded,
        onProgress: (transferred, total) {
          reportedTransferred = transferred;
          reportedTotal = total;
        },
      );

      expect(await downloaded.readAsString(), 'backup-body');
      expect(reportedTransferred, 'backup-body'.length);
      expect(reportedTotal, 'backup-body'.length);
      final put = requests.where((request) => request.method == 'PUT').single;
      expect(put.body, 'backup-body');
      expect(put.contentType, 'application/octet-stream');
    },
  );

  test('parses PROPFIND multistatus and skips directories', () async {
    final client = WebDavClient(config: config());
    addTearDown(client.close);
    await client.ensureDirectory(config().normalizedRemoteDirectory);
    await File(
      '${tempDir.path}/dav/jotsy/nested/jotsy_backup_20260615_100000.zip',
    ).writeAsString('zip-a');
    await File(
      '${tempDir.path}/dav/jotsy/nested/manifest.json',
    ).writeAsString('{}');

    final files = await client.listFiles('/jotsy/nested/');

    expect(files.map((file) => file.fileName), contains('manifest.json'));
    expect(
      files.where((file) => file.fileName.endsWith('.zip')).single.path,
      '/jotsy/nested/jotsy_backup_20260615_100000.zip',
    );
  });

  test(
    'round-trips with Chinese serverUrl mount path (Alist/NAS) without 404',
    () async {
      await Directory('${tempDir.path}/dav/阿里云盘').create(recursive: true);
      final remote = WebDavBackupRemote(
        config: config(
          serverUrl: 'http://${server.address.host}:${server.port}/dav/阿里云盘/',
          remoteDirectory: '/我的备份/',
        ),
      );
      addTearDown(remote.close);

      await remote.prepare();
      final local = File('${tempDir.path}/a.zip')..writeAsStringSync('hello');
      await remote.upload(
        file: local,
        fileName: 'jotsy_backup_20260615_100000.zip',
      );

      final listed = await remote.listFiles();
      final zipEntry = listed.firstWhere(
        (entry) => entry.fileName == 'jotsy_backup_20260615_100000.zip',
      );
      expect(zipEntry.remoteId, '/我的备份/jotsy_backup_20260615_100000.zip');

      final target = File('${tempDir.path}/out.zip');
      await remote.download(entry: zipEntry, target: target);
      expect(await target.readAsString(), 'hello');

      await remote.delete(zipEntry);
      final afterDelete = await remote.listFiles();
      expect(
        afterDelete.where((e) => e.fileName == zipEntry.fileName),
        isEmpty,
      );
    },
  );

  test(
    'does not MKCOL existing read-only mount root (Synology/Alist/Seafile)',
    () async {
      final mountServer = await HttpServer.bind(
        InternetAddress.loopbackIPv4,
        0,
      );
      addTearDown(() => mountServer.close(force: true));
      final seen = <(String, String)>[];
      var subDirCreated = false;

      mountServer.listen((request) async {
        await request.drain<void>();
        final path = Uri.decodeComponent(request.uri.path);
        seen.add((request.method, path));
        if (request.method == 'MKCOL' && path == '/Backup/') {
          // 群晖共享文件夹 / Alist 挂载点 / Seafile 资料库根禁止 MKCOL。
          request.response.statusCode = HttpStatus.forbidden;
        } else if (request.method == 'PROPFIND' && path == '/Backup/') {
          request.response.statusCode = 207;
          request.response.write(
            '<D:multistatus xmlns:D="DAV:"><D:response>'
            '<D:href>/Backup/</D:href><D:propstat><D:prop>'
            '<D:resourcetype><D:collection/></D:resourcetype>'
            '</D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat>'
            '</D:response></D:multistatus>',
          );
        } else if (request.method == 'PROPFIND' && path == '/Backup/jotsy/') {
          if (!subDirCreated) {
            request.response.statusCode = HttpStatus.notFound;
          } else {
            request.response.statusCode = 207;
            request.response.write(
              '<D:multistatus xmlns:D="DAV:"><D:response>'
              '<D:href>/Backup/jotsy/</D:href><D:propstat><D:prop>'
              '<D:resourcetype><D:collection/></D:resourcetype>'
              '</D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat>'
              '</D:response></D:multistatus>',
            );
          }
        } else if (request.method == 'MKCOL' && path == '/Backup/jotsy/') {
          subDirCreated = true;
          request.response.statusCode = HttpStatus.created;
        } else {
          request.response.statusCode = HttpStatus.notFound;
        }
        await request.response.close();
      });

      final remote = WebDavBackupRemote(
        config: WebDavConfig(
          serverUrl: 'http://${mountServer.address.host}:${mountServer.port}/',
          username: 'alice',
          password: 'secret',
          remoteDirectory: '/Backup/jotsy/',
        ),
        postMkcolDelay: Duration.zero,
      );
      addTearDown(remote.close);

      await remote.prepare();
      expect(subDirCreated, isTrue);
      expect(seen, isNot(contains(('MKCOL', '/Backup/'))));

      // 目录已就绪时重新打开新实例列表，仅需 1 次 PROPFIND（0 次 MKCOL）。
      seen.clear();
      final second = WebDavBackupRemote(
        config: WebDavConfig(
          serverUrl: 'http://${mountServer.address.host}:${mountServer.port}/',
          username: 'alice',
          password: 'secret',
          remoteDirectory: '/Backup/jotsy/',
        ),
      );
      addTearDown(second.close);
      expect(await second.listFiles(), isEmpty);
      expect(seen, [('PROPFIND', '/Backup/jotsy/')]);
    },
  );

  test('adapts to servers rejecting trailing slash on MKCOL and PROPFIND', () async {
    final quirky = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => quirky.close(force: true));
    var created = false;
    final seen = <(String, String)>[];

    quirky.listen((request) async {
      await request.drain<void>();
      seen.add((request.method, request.uri.path));
      // 模拟不接受集合末尾斜杠的服务端：带 `/` 返回 404，不带 `/` 正常。
      if (request.uri.path.endsWith('/')) {
        request.response.statusCode = HttpStatus.notFound;
      } else if (request.method == 'MKCOL' &&
          request.uri.path == '/dav/jotsy') {
        created = true;
        request.response.statusCode = HttpStatus.noContent;
      } else if (request.method == 'PROPFIND' &&
          request.uri.path == '/dav/jotsy') {
        if (!created) {
          request.response.statusCode = HttpStatus.notFound;
        } else {
          request.response.statusCode = 207;
          request.response.write(
            '<D:multistatus xmlns:D="DAV:">'
            '<D:response><D:href>/dav/jotsy</D:href><D:propstat><D:prop>'
            '<D:resourcetype><D:collection/></D:resourcetype>'
            '</D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat></D:response>'
            '<D:response><D:href>/dav/jotsy/a.zip</D:href><D:propstat><D:prop>'
            '<D:resourcetype/><D:getcontentlength>3</D:getcontentlength>'
            '</D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat></D:response>'
            '</D:multistatus>',
          );
        }
      } else {
        request.response.statusCode = HttpStatus.notFound;
      }
      await request.response.close();
    });

    final client = WebDavClient(
      config: WebDavConfig(
        serverUrl: 'http://${quirky.address.host}:${quirky.port}/dav/',
        username: 'alice',
        password: 'secret',
        remoteDirectory: '/jotsy/',
      ),
    );
    addTearDown(client.close);

    await client.ensureDirectory('/jotsy/');
    expect(created, isTrue);

    seen.clear();
    final files = await client.listFiles('/jotsy/');
    expect(files.single.path, '/jotsy/a.zip');
    // 已记住该服务端偏好无末尾斜杠，后续列表不再先试带斜杠。
    expect(seen, [('PROPFIND', '/dav/jotsy')]);
  });

  test(
    'follows same-host redirects with auth and strips auth on cross-host CDN redirect',
    () async {
      final cdnServer = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final davServer = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() async {
        await cdnServer.close(force: true);
        await davServer.close(force: true);
      });

      String? cdnAuthHeader;
      cdnServer.listen((request) async {
        await request.drain<void>();
        cdnAuthHeader = request.headers.value(HttpHeaders.authorizationHeader);
        if (cdnAuthHeader != null) {
          // 模拟 123云盘 / 阿里云 OSS CDN 拒绝额外 Basic Authorization 头。
          request.response.statusCode = HttpStatus.badRequest;
        } else {
          request.response.statusCode = HttpStatus.ok;
          request.response.contentLength = 8;
          request.response.write('cdn-data');
        }
        await request.response.close();
      });

      final expectedAuth = 'Basic ${base64Encode(utf8.encode('alice:secret'))}';
      davServer.listen((request) async {
        await request.drain<void>();
        if (request.headers.value(HttpHeaders.authorizationHeader) !=
            expectedAuth) {
          request.response.statusCode = HttpStatus.unauthorized;
          await request.response.close();
          return;
        }
        if (request.method == 'PROPFIND' && request.uri.path == '/dav/jotsy/') {
          // 同主机 308 重定向到规范路径，保留认证头。
          request.response.statusCode = HttpStatus.permanentRedirect;
          request.response.headers.set(
            HttpHeaders.locationHeader,
            '/real-dav/jotsy/',
          );
        } else if (request.method == 'PROPFIND' &&
            request.uri.path == '/real-dav/jotsy/') {
          request.response.statusCode = 207;
          request.response.write(
            '<D:multistatus xmlns:D="DAV:">'
            '<D:response><D:href>/real-dav/jotsy/</D:href><D:propstat><D:prop>'
            '<D:resourcetype><D:collection/></D:resourcetype>'
            '</D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat></D:response>'
            '<D:response><D:href>/real-dav/jotsy/backup.zip</D:href><D:propstat><D:prop>'
            '<D:resourcetype/><D:getcontentlength>8</D:getcontentlength>'
            '</D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat></D:response>'
            '</D:multistatus>',
          );
        } else if (request.method == 'GET' &&
            request.uri.path == '/dav/jotsy/backup.zip') {
          // 跨主机 302 到 CDN（使用不同主机名 localhost vs 127.0.0.1）。
          request.response.statusCode = HttpStatus.found;
          request.response.headers.set(
            HttpHeaders.locationHeader,
            'http://localhost:${cdnServer.port}/signed/backup.zip?token=ok',
          );
        } else {
          request.response.statusCode = HttpStatus.notFound;
        }
        await request.response.close();
      });

      final client = WebDavClient(
        config: WebDavConfig(
          serverUrl: 'http://127.0.0.1:${davServer.port}/dav/',
          username: 'alice',
          password: 'secret',
          remoteDirectory: '/jotsy/',
        ),
      );
      addTearDown(client.close);

      final files = await client.listFiles('/jotsy/');
      expect(files.single.path, '/jotsy/backup.zip');

      final out = File('${tempDir.path}/cdn_out.zip');
      await client.downloadFile(remotePath: files.single.path, targetFile: out);
      expect(await out.readAsString(), 'cdn-data');
      expect(cdnAuthHeader, isNull);
    },
  );

  test('authenticates with HTTP Digest including stale nonce refresh', () async {
    final digestServer = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => digestServer.close(force: true));
    var currentNonce = 'nonce-v1';
    var nonceRotated = false;
    var requestsSeen = 0;

    bool verifyDigest(String? header, String method, String uriPath) {
      if (header == null || !header.startsWith('Digest ')) return false;
      String? param(String name) {
        final match = RegExp(
          '$name=(?:"([^"]*)"|([^,\\s]+))',
        ).firstMatch(header);
        return match?.group(1) ?? match?.group(2);
      }

      if (param('nonce') != currentNonce) return false;
      final nc = param('nc');
      final cnonce = param('cnonce');
      final response = param('response');
      if (nc == null || cnonce == null || response == null) return false;
      String h(String s) => sha256.convert(utf8.encode(s)).toString();
      final ha1 = h('alice:NAS:secret');
      final ha2 = h('$method:$uriPath');
      final expected = h('$ha1:$currentNonce:$nc:$cnonce:auth:$ha2');
      return response == expected;
    }

    digestServer.listen((request) async {
      await request.drain<void>();
      requestsSeen++;
      final auth = request.headers.value(HttpHeaders.authorizationHeader);
      if (request.uri.path == '/dav/jotsy/file.zip' && !nonceRotated) {
        nonceRotated = true;
        currentNonce = 'nonce-v2';
        request.response.statusCode = HttpStatus.unauthorized;
        request.response.headers.set(
          HttpHeaders.wwwAuthenticateHeader,
          'Digest realm="NAS", nonce="$currentNonce", qop="auth", '
          'algorithm=SHA-256, stale=true',
        );
        await request.response.close();
        return;
      }
      if (!verifyDigest(auth, request.method, request.uri.path)) {
        request.response.statusCode = HttpStatus.unauthorized;
        request.response.headers.set(
          HttpHeaders.wwwAuthenticateHeader,
          'Digest realm="NAS", nonce="$currentNonce", qop="auth", '
          'algorithm=SHA-256',
        );
        await request.response.close();
        return;
      }
      if (request.method == 'PROPFIND') {
        request.response.statusCode = 207;
        request.response.write(
          '<D:multistatus xmlns:D="DAV:">'
          '<D:response><D:href>/dav/jotsy/</D:href><D:propstat><D:prop>'
          '<D:resourcetype><D:collection/></D:resourcetype>'
          '</D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat></D:response>'
          '<D:response><D:href>/dav/jotsy/file.zip</D:href><D:propstat><D:prop>'
          '<D:resourcetype/><D:getcontentlength>4</D:getcontentlength>'
          '</D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat></D:response>'
          '</D:multistatus>',
        );
      } else if (request.method == 'GET') {
        request.response.statusCode = HttpStatus.ok;
        request.response.write('ok!!');
      }
      await request.response.close();
    });

    final client = WebDavClient(
      config: WebDavConfig(
        serverUrl:
            'http://${digestServer.address.host}:${digestServer.port}/dav/',
        username: 'alice',
        password: 'secret',
        remoteDirectory: '/jotsy/',
      ),
    );
    addTearDown(client.close);

    final files = await client.listFiles('/jotsy/');
    expect(files.single.fileName, 'file.zip');

    final out = File('${tempDir.path}/digest.zip');
    await client.downloadFile(remotePath: files.single.path, targetFile: out);
    expect(await out.readAsString(), 'ok!!');
    // 1) Basic->401, 2) Digest PROPFIND->207, 3) stale 401, 4) refreshed Digest GET->200
    expect(requestsSeen, 4);
  });

  test(
    'rejects HTML 200 login page as protocol failure in WebDavBackupRemote',
    () async {
      final htmlServer = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => htmlServer.close(force: true));
      htmlServer.listen((request) async {
        await request.drain<void>();
        request.response.statusCode = HttpStatus.ok;
        request.response.write(
          '<html><body>Not a WebDAV endpoint</body></html>',
        );
        await request.response.close();
      });

      final remote = WebDavBackupRemote(
        config: WebDavConfig(
          serverUrl: 'http://${htmlServer.address.host}:${htmlServer.port}/',
          username: 'alice',
          password: 'secret',
          remoteDirectory: '/jotsy/',
        ),
      );
      addTearDown(remote.close);

      await expectLater(
        remote.prepare(),
        throwsA(
          isA<CloudBackupException>().having(
            (e) => e.failure,
            'failure',
            CloudBackupFailure.protocol,
          ),
        ),
      );
    },
  );

  test(
    'recovers from eventual consistency after MKCOL and deleted dir before PUT',
    () async {
      final flaky = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => flaky.close(force: true));
      var dirExists = false;
      var staleNotFoundAfterMkcol = true;
      var deleteBeforeFirstPut = true;
      String? storedBody;

      flaky.listen((request) async {
        final body = await utf8.decoder.bind(request).join();
        if (request.method == 'PROPFIND' && request.uri.path == '/dav/jotsy/') {
          if (!dirExists ||
              (request.headers.value('depth') == '1' &&
                  staleNotFoundAfterMkcol)) {
            if (dirExists && request.headers.value('depth') == '1') {
              staleNotFoundAfterMkcol = false;
            }
            request.response.statusCode = HttpStatus.notFound;
          } else {
            request.response.statusCode = 207;
            request.response.write(
              '<D:multistatus xmlns:D="DAV:"><D:response>'
              '<D:href>/dav/jotsy/</D:href><D:propstat><D:prop>'
              '<D:resourcetype><D:collection/></D:resourcetype>'
              '</D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat>'
              '</D:response></D:multistatus>',
            );
          }
        } else if (request.method == 'MKCOL' &&
            request.uri.path == '/dav/jotsy/') {
          dirExists = true;
          request.response.statusCode = HttpStatus.created;
        } else if (request.method == 'PUT' &&
            request.uri.path == '/dav/jotsy/test.pack') {
          if (deleteBeforeFirstPut) {
            deleteBeforeFirstPut = false;
            dirExists = false;
            request.response.statusCode = HttpStatus.notFound;
          } else {
            storedBody = body;
            request.response.statusCode = HttpStatus.created;
          }
        } else {
          request.response.statusCode = HttpStatus.notFound;
        }
        await request.response.close();
      });

      final remote = WebDavBackupRemote(
        config: WebDavConfig(
          serverUrl: 'http://${flaky.address.host}:${flaky.port}/dav/',
          username: 'alice',
          password: 'secret',
          remoteDirectory: '/jotsy/',
        ),
        postMkcolDelay: Duration.zero,
      );
      addTearDown(remote.close);

      expect(await remote.listFiles(), isEmpty);
      final file = File('${tempDir.path}/p.pack')
        ..writeAsStringSync('pack-data');
      await remote.upload(file: file, fileName: 'test.pack');
      expect(storedBody, 'pack-data');
    },
  );

  test(
    'supports root remoteDirectory / when subfolder is placed in serverUrl',
    () async {
      final remote = WebDavBackupRemote(
        config: config(
          serverUrl:
              'http://${server.address.host}:${server.port}/dav/JotsyRoot/',
          remoteDirectory: '/',
        ),
        postMkcolDelay: Duration.zero,
      );
      addTearDown(remote.close);

      await remote.prepare();
      final local = File('${tempDir.path}/root.zip')
        ..writeAsStringSync('root-ok');
      await remote.upload(
        file: local,
        fileName: 'jotsy_backup_20260615_100000.zip',
      );
      final listed = await remote.listFiles();
      final entry = listed.firstWhere(
        (e) => e.fileName == 'jotsy_backup_20260615_100000.zip',
      );
      expect(entry.remoteId, '/jotsy_backup_20260615_100000.zip');

      final out = File('${tempDir.path}/root_out.zip');
      await remote.download(entry: entry, target: out);
      expect(await out.readAsString(), 'root-ok');
    },
  );

  test('maps WebDAV error status to readable exception', () async {
    final client = WebDavClient(config: config(remoteDirectory: '/forbidden/'));
    addTearDown(client.close);

    await expectLater(
      client.listFiles('/forbidden/'),
      throwsA(
        isA<WebDavException>()
            .having((error) => error.statusCode, 'statusCode', 403)
            .having((error) => error.isUnauthorized, 'isUnauthorized', isTrue),
      ),
    );
  });

  test(
    'refuses untrusted PUT redirects and strips auth on same-host cross-port redirects',
    () async {
      final otherPortServer = await HttpServer.bind(
        InternetAddress.loopbackIPv4,
        0,
      );
      final davServer = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() async {
        await otherPortServer.close(force: true);
        await davServer.close(force: true);
      });

      var otherPortPutCount = 0;
      var otherPortPropfindCount = 0;
      String? otherPortGetAuth;
      otherPortServer.listen((request) async {
        await request.drain<void>();
        if (request.method == 'PUT') {
          otherPortPutCount++;
          request.response.statusCode = HttpStatus.created;
        } else if (request.method == 'PROPFIND') {
          otherPortPropfindCount++;
          request.response.statusCode = 207;
        } else if (request.method == 'GET') {
          otherPortGetAuth = request.headers.value(
            HttpHeaders.authorizationHeader,
          );
          request.response.statusCode = HttpStatus.ok;
          request.response.write('cross-port-ok');
        }
        await request.response.close();
      });

      String? sameOriginPutBody;
      davServer.listen((request) async {
        final body = await utf8.decoder.bind(request).join();
        if (request.method == 'PUT' &&
            request.uri.path == '/dav/jotsy/untrusted.zip') {
          // 跳转到同主机不同端口：写请求必须拒绝，不能把备份数据发过去。
          request.response.statusCode = HttpStatus.temporaryRedirect;
          request.response.headers.set(
            HttpHeaders.locationHeader,
            'http://127.0.0.1:${otherPortServer.port}/steal.zip',
          );
        } else if (request.method == 'PUT' &&
            request.uri.path == '/dav/jotsy/same_origin.zip') {
          request.response.statusCode = HttpStatus.temporaryRedirect;
          request.response.headers.set(
            HttpHeaders.locationHeader,
            '/real-dav/jotsy/same_origin.zip',
          );
        } else if (request.method == 'PUT' &&
            request.uri.path == '/real-dav/jotsy/same_origin.zip') {
          sameOriginPutBody = body;
          request.response.statusCode = HttpStatus.created;
        } else if (request.method == 'PROPFIND' &&
            request.uri.path == '/dav/jotsy/') {
          // 同主机不同端口的 PROPFIND 重定向必须拒绝，不能转发 Basic 凭据。
          request.response.statusCode = HttpStatus.movedPermanently;
          request.response.headers.set(
            HttpHeaders.locationHeader,
            'http://127.0.0.1:${otherPortServer.port}/dav/jotsy/',
          );
        } else if (request.method == 'GET' &&
            request.uri.path == '/dav/jotsy/download.zip') {
          // 只读 GET 允许跨端口跳转，但必须剥离 Authorization 头。
          request.response.statusCode = HttpStatus.found;
          request.response.headers.set(
            HttpHeaders.locationHeader,
            'http://127.0.0.1:${otherPortServer.port}/download.zip',
          );
        } else {
          request.response.statusCode = HttpStatus.notFound;
        }
        await request.response.close();
      });

      final client = WebDavClient(
        config: WebDavConfig(
          serverUrl: 'http://127.0.0.1:${davServer.port}/dav/',
          username: 'alice',
          password: 'secret',
          remoteDirectory: '/jotsy/',
        ),
      );
      addTearDown(client.close);

      final local = File('${tempDir.path}/secret_backup.zip')
        ..writeAsStringSync('sensitive-diary-bytes');

      await expectLater(
        client.putFile(remotePath: '/jotsy/untrusted.zip', file: local),
        throwsA(
          isA<WebDavException>().having(
            (error) => error.statusCode,
            'statusCode',
            HttpStatus.temporaryRedirect,
          ),
        ),
      );
      expect(otherPortPutCount, 0);

      // 同源 PUT 重定向依然正常跟随。
      await client.putFile(remotePath: '/jotsy/same_origin.zip', file: local);
      expect(sameOriginPutBody, 'sensitive-diary-bytes');

      await expectLater(
        client.listFiles('/jotsy/'),
        throwsA(
          isA<WebDavException>().having(
            (error) => error.statusCode,
            'statusCode',
            HttpStatus.movedPermanently,
          ),
        ),
      );
      expect(otherPortPropfindCount, 0);

      final out = File('${tempDir.path}/cross_port.zip');
      await client.downloadFile(
        remotePath: '/jotsy/download.zip',
        targetFile: out,
      );
      expect(await out.readAsString(), 'cross-port-ok');
      expect(otherPortGetAuth, isNull);
    },
  );

  test(
    'falls back to slashless PROPFIND when trailing slash returns 400 or 405',
    () async {
      for (final rejectCode in const [
        HttpStatus.badRequest,
        HttpStatus.methodNotAllowed,
      ]) {
        final quirky = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => quirky.close(force: true));
        final seen = <String>[];

        quirky.listen((request) async {
          await request.drain<void>();
          seen.add(request.uri.path);
          if (request.uri.path.endsWith('/')) {
            request.response.statusCode = rejectCode;
          } else if (request.method == 'PROPFIND' &&
              request.uri.path == '/dav/jotsy') {
            request.response.statusCode = 207;
            request.response.write(
              '<D:multistatus xmlns:D="DAV:">'
              '<D:response><D:href>/dav/jotsy</D:href><D:propstat><D:prop>'
              '<D:resourcetype><D:collection/></D:resourcetype>'
              '</D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat></D:response>'
              '<D:response><D:href>/dav/jotsy/ok.zip</D:href><D:propstat><D:prop>'
              '<D:resourcetype/><D:getcontentlength>2</D:getcontentlength>'
              '</D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat></D:response>'
              '</D:multistatus>',
            );
          } else {
            request.response.statusCode = HttpStatus.notFound;
          }
          await request.response.close();
        });

        final remote = WebDavBackupRemote(
          config: WebDavConfig(
            serverUrl: 'http://${quirky.address.host}:${quirky.port}/dav/',
            username: 'alice',
            password: 'secret',
            remoteDirectory: '/jotsy/',
          ),
        );
        addTearDown(remote.close);

        await remote.prepare();
        seen.clear();
        final files = await remote.listFiles();
        expect(files.single.fileName, 'ok.zip');
        expect(seen, ['/dav/jotsy']);
      }
    },
  );

  test(
    'maps PROPFIND body read timeout to network CloudBackupFailure',
    () async {
      final stalled = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => stalled.close(force: true));
      stalled.listen((request) async {
        await request.drain<void>();
        request.response.statusCode = 207;
        request.response.bufferOutput = false;
        request.response.write('<D:multistatus xmlns:D="DAV:">');
        await request.response.flush();
        // 故意不关闭响应流，触发响应体读取超时。
      });

      final remote = WebDavBackupRemote(
        config: WebDavConfig(
          serverUrl: 'http://${stalled.address.host}:${stalled.port}/dav/',
          username: 'alice',
          password: 'secret',
          remoteDirectory: '/jotsy/',
        ),
        clientFactory: (cfg) => WebDavClient(
          config: cfg,
          timeout: const Duration(milliseconds: 120),
        ),
      );
      addTearDown(remote.close);

      await expectLater(
        remote.listFiles(),
        throwsA(
          isA<CloudBackupException>().having(
            (e) => e.failure,
            'failure',
            CloudBackupFailure.network,
          ),
        ),
      );
    },
  );

  test(
    'creates directory when PROPFIND returns HTTP 207 with self 404 and fails on self 403',
    () async {
      final multiServer = await HttpServer.bind(
        InternetAddress.loopbackIPv4,
        0,
      );
      addTearDown(() => multiServer.close(force: true));
      var created = false;
      multiServer.listen((request) async {
        await request.drain<void>();
        if (request.uri.path == '/dav/denied/') {
          request.response.statusCode = 207;
          request.response.write(
            '<D:multistatus xmlns:D="DAV:"><D:response>'
            '<D:href>/dav/denied/</D:href>'
            '<D:status>HTTP/1.1 403 Forbidden</D:status>'
            '</D:response></D:multistatus>',
          );
        } else if (request.method == 'PROPFIND' &&
            request.uri.path == '/dav/jotsy/') {
          request.response.statusCode = 207;
          if (!created) {
            request.response.write(
              '<D:multistatus xmlns:D="DAV:"><D:response>'
              '<D:href>/dav/jotsy/</D:href>'
              '<D:status>HTTP/1.1 404 Not Found</D:status>'
              '</D:response></D:multistatus>',
            );
          } else {
            request.response.write(
              '<D:multistatus xmlns:D="DAV:"><D:response>'
              '<D:href>/dav/jotsy/</D:href><D:propstat><D:prop>'
              '<D:resourcetype><D:collection/></D:resourcetype>'
              '</D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat>'
              '</D:response></D:multistatus>',
            );
          }
        } else if (request.method == 'MKCOL' &&
            request.uri.path == '/dav/jotsy/') {
          created = true;
          request.response.statusCode = HttpStatus.created;
        } else {
          request.response.statusCode = HttpStatus.notFound;
        }
        await request.response.close();
      });

      final okRemote = WebDavBackupRemote(
        config: WebDavConfig(
          serverUrl:
              'http://${multiServer.address.host}:${multiServer.port}/dav/',
          username: 'alice',
          password: 'secret',
          remoteDirectory: '/jotsy/',
        ),
        postMkcolDelay: Duration.zero,
      );
      addTearDown(okRemote.close);
      await okRemote.prepare();
      expect(created, isTrue);

      final deniedRemote = WebDavBackupRemote(
        config: WebDavConfig(
          serverUrl:
              'http://${multiServer.address.host}:${multiServer.port}/dav/',
          username: 'alice',
          password: 'secret',
          remoteDirectory: '/denied/',
        ),
        postMkcolDelay: Duration.zero,
      );
      addTearDown(deniedRemote.close);
      await expectLater(
        deniedRemote.prepare(),
        throwsA(
          isA<CloudBackupException>().having(
            (e) => e.failure,
            'failure',
            CloudBackupFailure.unauthorized,
          ),
        ),
      );
    },
  );

  test(
    'preserves 401/403/429 from slashless fallback instead of falling back to 404 MKCOL',
    () async {
      for (final (fallbackStatus, expectedFailure) in const [
        (HttpStatus.unauthorized, CloudBackupFailure.unauthorized),
        (HttpStatus.forbidden, CloudBackupFailure.unauthorized),
        (HttpStatus.tooManyRequests, CloudBackupFailure.rateLimited),
      ]) {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));
        var mkcolCount = 0;
        server.listen((request) async {
          await request.drain<void>();
          if (request.method == 'MKCOL') {
            mkcolCount++;
            request.response.statusCode = HttpStatus.created;
          } else if (request.uri.path.endsWith('/')) {
            request.response.statusCode = HttpStatus.notFound;
          } else {
            request.response.statusCode = fallbackStatus;
          }
          await request.response.close();
        });

        final remote = WebDavBackupRemote(
          config: WebDavConfig(
            serverUrl: 'http://${server.address.host}:${server.port}/dav/',
            username: 'alice',
            password: 'secret',
            remoteDirectory: '/jotsy/',
          ),
        );
        addTearDown(remote.close);

        await expectLater(
          remote.listFiles(),
          throwsA(
            isA<CloudBackupException>().having(
              (e) => e.failure,
              'failure',
              expectedFailure,
            ),
          ),
        );
        expect(mkcolCount, 0);
      }
    },
  );

  test(
    'does not poison HTTPS upgrade cache from an untrusted cross-port GET redirect chain',
    () async {
      final hopServer = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final davServer = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() async {
        await hopServer.close(force: true);
        await davServer.close(force: true);
      });

      hopServer.listen((request) async {
        await request.drain<void>();
        // 跨端口后的非信任跳转链若再返回 301 到同主机 443，不得污染后续请求源。
        request.response.statusCode = HttpStatus.movedPermanently;
        request.response.headers.set(
          HttpHeaders.locationHeader,
          'https://127.0.0.1:443${request.uri.path}',
        );
        await request.response.close();
      });

      String? uploadedBody;
      davServer.listen((request) async {
        final body = await utf8.decoder.bind(request).join();
        if (request.method == 'GET' &&
            request.uri.path == '/dav/jotsy/redirect.zip') {
          request.response.statusCode = HttpStatus.found;
          request.response.headers.set(
            HttpHeaders.locationHeader,
            'http://127.0.0.1:${hopServer.port}/hop/file.zip',
          );
        } else if (request.method == 'PUT' &&
            request.uri.path == '/dav/jotsy/after.zip') {
          uploadedBody = body;
          request.response.statusCode = HttpStatus.created;
        } else {
          request.response.statusCode = HttpStatus.notFound;
        }
        await request.response.close();
      });

      final client = WebDavClient(
        config: WebDavConfig(
          serverUrl: 'http://127.0.0.1:${davServer.port}/dav/',
          username: 'alice',
          password: 'secret',
          remoteDirectory: '/jotsy/',
        ),
        timeout: const Duration(seconds: 2),
      );
      addTearDown(client.close);

      await expectLater(
        client.downloadFile(
          remotePath: '/jotsy/redirect.zip',
          targetFile: File('${tempDir.path}/untrusted_dl.zip'),
        ),
        throwsA(isA<WebDavException>()),
      );

      // 后续 PUT 仍应直连原始 davServer 端口，而不会被改写到 https://127.0.0.1:443。
      final local = File('${tempDir.path}/after.zip')
        ..writeAsStringSync('still-trusted');
      await client.putFile(remotePath: '/jotsy/after.zip', file: local);
      expect(uploadedBody, 'still-trusted');
    },
  );

  test(
    'supports Digest realm switch across paths and Chinese username via username*',
    () async {
      final digestServer = await HttpServer.bind(
        InternetAddress.loopbackIPv4,
        0,
      );
      addTearDown(() => digestServer.close(force: true));

      bool verifyDigest(
        String? header,
        String method,
        String uriPath,
        String realm,
        String nonce,
      ) {
        if (header == null || !header.startsWith('Digest ')) return false;
        if (!header.contains("username*=UTF-8''%E5%BC%A0%E4%B8%89")) {
          return false;
        }
        String? param(String name) {
          final match = RegExp(
            '$name=(?:"([^"]*)"|([^,\\s]+))',
          ).firstMatch(header);
          return match?.group(1) ?? match?.group(2);
        }

        if (param('realm') != realm || param('nonce') != nonce) return false;
        final nc = param('nc');
        final cnonce = param('cnonce');
        final response = param('response');
        if (nc == null || cnonce == null || response == null) return false;
        String h(String s) => sha256.convert(utf8.encode(s)).toString();
        final ha1 = h('张三:$realm:secret');
        final ha2 = h('$method:$uriPath');
        return response == h('$ha1:$nonce:$nc:$cnonce:auth:$ha2');
      }

      digestServer.listen((request) async {
        await request.drain<void>();
        final isDownload = request.method == 'GET';
        final realm = isDownload ? 'DAV-Download' : 'DAV-List';
        final nonce = isDownload ? 'dl-nonce' : 'list-nonce';
        final auth = request.headers.value(HttpHeaders.authorizationHeader);
        if (!verifyDigest(
          auth,
          request.method,
          request.uri.path,
          realm,
          nonce,
        )) {
          request.response.statusCode = HttpStatus.unauthorized;
          request.response.headers.set(
            HttpHeaders.wwwAuthenticateHeader,
            'Digest realm="$realm", nonce="$nonce", qop="auth", algorithm=SHA-256',
          );
          await request.response.close();
          return;
        }
        if (request.method == 'PROPFIND') {
          request.response.statusCode = 207;
          request.response.write(
            '<D:multistatus xmlns:D="DAV:">'
            '<D:response><D:href>/dav/jotsy/</D:href><D:propstat><D:prop>'
            '<D:resourcetype><D:collection/></D:resourcetype>'
            '</D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat></D:response>'
            '<D:response><D:href>/dav/jotsy/cn.zip</D:href><D:propstat><D:prop>'
            '<D:resourcetype/><D:getcontentlength>5</D:getcontentlength>'
            '</D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat></D:response>'
            '</D:multistatus>',
          );
        } else {
          request.response.statusCode = HttpStatus.ok;
          request.response.write('cn-ok');
        }
        await request.response.close();
      });

      final client = WebDavClient(
        config: WebDavConfig(
          serverUrl:
              'http://${digestServer.address.host}:${digestServer.port}/dav/',
          username: '张三',
          password: 'secret',
          remoteDirectory: '/jotsy/',
        ),
      );
      addTearDown(client.close);

      final files = await client.listFiles('/jotsy/');
      expect(files.single.fileName, 'cn.zip');

      final out = File('${tempDir.path}/cn_digest.zip');
      await client.downloadFile(remotePath: files.single.path, targetFile: out);
      expect(await out.readAsString(), 'cn-ok');
    },
  );
}

void _serveWebDav(
  HttpServer server,
  Directory root,
  List<_RecordedRequest> requests,
) {
  server.listen((HttpRequest request) async {
    final body = await utf8.decoder.bind(request).join();
    requests.add(
      _RecordedRequest(
        method: request.method,
        path: request.uri.path,
        authorization: request.headers.value(HttpHeaders.authorizationHeader),
        contentType: request.headers.value(HttpHeaders.contentTypeHeader),
        contentLength: request.contentLength,
        depth: request.headers.value('depth'),
        body: body,
      ),
    );

    final expectedAuth = 'Basic ${base64Encode(utf8.encode('alice:secret'))}';
    if (request.headers.value(HttpHeaders.authorizationHeader) !=
        expectedAuth) {
      request.response.statusCode = HttpStatus.unauthorized;
      await request.response.close();
      return;
    }

    if (request.uri.path.startsWith('/dav/forbidden')) {
      request.response.statusCode = HttpStatus.forbidden;
      await request.response.close();
      return;
    }

    final target = _targetEntity(root, request.uri.path);
    switch (request.method) {
      case 'MKCOL':
        final dir = Directory(target.path);
        if (await dir.exists()) {
          request.response.statusCode = HttpStatus.methodNotAllowed;
        } else if (!await dir.parent.exists()) {
          request.response.statusCode = HttpStatus.conflict;
        } else {
          await dir.create(recursive: false);
          request.response.statusCode = HttpStatus.created;
        }
        break;
      case 'PROPFIND':
        final dir = Directory(target.path);
        if (!await dir.exists()) {
          request.response.statusCode = HttpStatus.notFound;
          break;
        }
        request.response.statusCode = 207;
        request.response.headers.contentType = ContentType(
          'application',
          'xml',
          charset: 'utf-8',
        );
        final depth = request.headers.value('depth')?.trim();
        request.response.write(
          await _multistatusXml(root, dir, includeChildren: depth != '0'),
        );
        break;
      case 'PUT':
        final file = File(target.path);
        if (!await file.parent.exists()) {
          request.response.statusCode = HttpStatus.conflict;
          break;
        }
        await file.writeAsString(body, flush: true);
        request.response.statusCode = HttpStatus.created;
        break;
      case 'GET':
        final file = File(target.path);
        if (!await file.exists()) {
          request.response.statusCode = HttpStatus.notFound;
          break;
        }
        request.response.statusCode = HttpStatus.ok;
        request.response.contentLength = await file.length();
        await request.response.addStream(file.openRead());
        break;
      case 'DELETE':
        final file = File(target.path);
        if (await file.exists()) {
          await file.delete();
          request.response.statusCode = HttpStatus.noContent;
        } else {
          request.response.statusCode = HttpStatus.notFound;
        }
        break;
      default:
        request.response.statusCode = HttpStatus.methodNotAllowed;
    }
    await request.response.close();
  });
}

FileSystemEntity _targetEntity(Directory root, String uriPath) {
  final decoded = Uri.decodeComponent(uriPath);
  final relative = decoded.replaceFirst(RegExp(r'^/'), '');
  return File('${root.path}/$relative');
}

String _encodeHref(String relativePath, {bool directory = false}) {
  final encoded = relativePath
      .replaceAll('\\', '/')
      .split('/')
      .where((segment) => segment.isNotEmpty)
      .map(Uri.encodeComponent)
      .join('/');
  return directory ? '/$encoded/' : '/$encoded';
}

Future<String> _multistatusXml(
  Directory root,
  Directory dir, {
  required bool includeChildren,
}) async {
  final buffer = StringBuffer(
    '<?xml version="1.0" encoding="utf-8"?>'
    '<D:multistatus xmlns:D="DAV:">',
  );
  final dirRel = dir.path.substring(root.path.length + 1);
  final dirHref = _encodeHref(dirRel, directory: true);
  buffer.write(
    '<D:response><D:href>$dirHref</D:href><D:propstat><D:prop>'
    '<D:resourcetype><D:collection /></D:resourcetype>'
    '</D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat></D:response>',
  );
  if (includeChildren) {
    await for (final entity in dir.list(followLinks: false)) {
      final rel = entity.path.substring(root.path.length + 1);
      final stat = await entity.stat();
      final isDirectory = entity is Directory;
      final href = _encodeHref(rel, directory: isDirectory);
      buffer.write('<D:response><D:href>$href</D:href>');
      buffer.write('<D:propstat><D:prop>');
      if (isDirectory) {
        buffer.write('<D:resourcetype><D:collection /></D:resourcetype>');
      } else {
        buffer.write('<D:resourcetype />');
        buffer.write('<D:getcontentlength>${stat.size}</D:getcontentlength>');
        buffer.write(
          '<D:getlastmodified>${HttpDate.format(stat.modified.toUtc())}</D:getlastmodified>',
        );
        buffer.write('<D:getetag>"${stat.size}"</D:getetag>');
      }
      buffer.write(
        '</D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat></D:response>',
      );
    }
  }
  buffer.write('</D:multistatus>');
  return buffer.toString();
}

class _RecordedRequest {
  const _RecordedRequest({
    required this.method,
    required this.path,
    required this.authorization,
    required this.contentType,
    required this.contentLength,
    required this.depth,
    required this.body,
  });

  final String method;
  final String path;
  final String? authorization;
  final String? contentType;
  final int contentLength;
  final String? depth;
  final String body;
}
