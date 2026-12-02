import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/services/cloud_backup_incremental_prune.dart';
import 'package:node_diary/core/services/cloud_backup_models.dart';
import 'package:node_diary/core/services/webdav_models.dart';
import 'package:node_diary/core/services/webdav_propfind.dart';

void main() {
  group('parseWebDavPropfindList', () {
    test('handles percent-encoded Chinese base path without doubling prefix', () {
      final requestUri = Uri.parse(
        'http://192.168.1.2:5244/dav/%E9%98%BF%E9%87%8C%E4%BA%91%E7%9B%98/jotsy/',
      );
      const xml = '''<?xml version="1.0" encoding="utf-8"?>
<D:multistatus xmlns:D="DAV:">
  <D:response>
    <D:href>/dav/%E9%98%BF%E9%87%8C%E4%BA%91%E7%9B%98/jotsy/</D:href>
    <D:propstat>
      <D:prop><D:resourcetype><D:collection/></D:resourcetype></D:prop>
      <D:status>HTTP/1.1 200 OK</D:status>
    </D:propstat>
  </D:response>
  <D:response>
    <D:href>/dav/%E9%98%BF%E9%87%8C%E4%BA%91%E7%9B%98/jotsy/jotsy_backup_20260615_100000.zip</D:href>
    <D:propstat>
      <D:prop>
        <D:resourcetype/>
        <D:getcontentlength>42</D:getcontentlength>
        <D:getlastmodified>Mon, 15 Jun 2026 10:00:00 UTC</D:getlastmodified>
        <D:getetag>"abc"</D:getetag>
      </D:prop>
      <D:status>HTTP/1.1 200 OK</D:status>
    </D:propstat>
  </D:response>
</D:multistatus>''';

      final files = parseWebDavPropfindList(
        rawXml: xml,
        requestUri: requestUri,
        remoteDirectory: '/jotsy/',
        statusCode: 207,
      );

      expect(files, hasLength(1));
      expect(files.single.fileName, 'jotsy_backup_20260615_100000.zip');
      expect(files.single.path, '/jotsy/jotsy_backup_20260615_100000.zip');
      expect(files.single.size, 42);
      expect(files.single.lastModified, DateTime.utc(2026, 6, 15, 10));
      expect(files.single.etag, '"abc"');
    });

    test(
      'handles reverse-proxy rewritten href prefix and filters grandchildren',
      () {
        final requestUri = Uri.parse(
          'https://home.example.com/alist-dav/jotsy/',
        );
        const xml = '''<?xml version="1.0" encoding="utf-8"?>
<d:multistatus xmlns:d="DAV:">
  <d:response>
    <d:href>http://127.0.0.1:5244/dav/jotsy/</d:href>
    <d:propstat>
      <d:prop><d:resourcetype><d:collection/></d:resourcetype></d:prop>
      <d:status>HTTP/1.1 200 OK</d:status>
    </d:propstat>
  </d:response>
  <d:response>
    <d:href>http://127.0.0.1:5244/dav/jotsy/direct.zip</d:href>
    <d:propstat>
      <d:prop><d:resourcetype/><d:getcontentlength>10</d:getcontentlength></d:prop>
      <d:status>HTTP/1.1 200 OK</d:status>
    </d:propstat>
  </d:response>
  <d:response>
    <d:href>http://127.0.0.1:5244/dav/jotsy/sub/nested.zip</d:href>
    <d:propstat>
      <d:prop><d:resourcetype/><d:getcontentlength>20</d:getcontentlength></d:prop>
      <d:status>HTTP/1.1 200 OK</d:status>
    </d:propstat>
  </d:response>
</d:multistatus>''';

        final files = parseWebDavPropfindList(
          rawXml: xml,
          requestUri: requestUri,
          remoteDirectory: '/jotsy/',
          statusCode: 207,
        );

        expect(files.map((f) => f.path), ['/jotsy/direct.zip']);
      },
    );

    test(
      'handles case mismatch, relative href, literal %20 and unencoded #',
      () {
        final requestUri = Uri.parse('https://app.koofr.net/dav/koofr/jotsy/');
        const xml = '''<?xml version="1.0" encoding="utf-8"?>
<D:multistatus xmlns:D="DAV:">
  <D:response>
    <D:href>/dav/Koofr/jotsy</D:href>
    <D:propstat>
      <D:prop><D:resourcetype><D:collection/></D:resourcetype></D:prop>
      <D:status>HTTP/1.1 200 OK</D:status>
    </D:propstat>
  </D:response>
  <D:response>
    <D:href>/dav/Koofr/jotsy/my%2520%231.zip</D:href>
    <D:propstat>
      <D:prop><D:getcontentlength/></D:prop>
      <D:status>HTTP/1.1 404 Not Found</D:status>
    </D:propstat>
    <D:propstat>
      <D:prop><D:resourcetype/><D:getcontentlength>99</D:getcontentlength></D:prop>
      <D:status>HTTP/1.1 200 OK</D:status>
    </D:propstat>
  </D:response>
  <D:response>
    <D:href>relative #2.zip</D:href>
    <D:propstat>
      <D:prop><D:resourcetype/><D:getcontentlength>5</D:getcontentlength></D:prop>
      <D:status>HTTP/1.1 200 OK</D:status>
    </D:propstat>
  </D:response>
</D:multistatus>''';

        final files = parseWebDavPropfindList(
          rawXml: xml,
          requestUri: requestUri,
          remoteDirectory: '/jotsy/',
          statusCode: 207,
        );

        expect(files, hasLength(2));
        expect(files[0].fileName, 'my%20#1.zip');
        expect(files[0].path, '/jotsy/my%20#1.zip');
        expect(files[0].size, 99);
        expect(files[1].fileName, 'relative #2.zip');
        expect(files[1].path, '/jotsy/relative #2.zip');
      },
    );

    test('supports root remoteDirectory /', () {
      final requestUri = Uri.parse('https://dav.jianguoyun.com/dav/Jotsy/');
      const xml = '''<?xml version="1.0" encoding="utf-8"?>
<D:multistatus xmlns:D="DAV:">
  <D:response>
    <D:href>/dav/Jotsy/</D:href>
    <D:propstat><D:prop><D:resourcetype><D:collection/></D:resourcetype></D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat>
  </D:response>
  <D:response>
    <D:href>/dav/Jotsy/backup.zip</D:href>
    <D:propstat><D:prop><D:resourcetype/><D:getcontentlength>12</D:getcontentlength></D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat>
  </D:response>
</D:multistatus>''';

      final files = parseWebDavPropfindList(
        rawXml: xml,
        requestUri: requestUri,
        remoteDirectory: '/',
        statusCode: 207,
      );

      expect(files.single.path, '/backup.zip');
      expect(files.single.fileName, 'backup.zip');
    });

    test(
      'rejects HTML 200 page as protocol error instead of empty directory',
      () {
        expect(
          () => parseWebDavPropfindList(
            rawXml: '<html><body>Login</body></html>',
            requestUri: Uri.parse('https://cloud.example.com/jotsy/'),
            remoteDirectory: '/jotsy/',
            statusCode: 200,
          ),
          throwsA(
            isA<WebDavException>().having(
              (error) => error.isProtocolError,
              'isProtocolError',
              isTrue,
            ),
          ),
        );
      },
    );

    test('rejects file path when listing a directory', () {
      const xml = '''<?xml version="1.0" encoding="utf-8"?>
<D:multistatus xmlns:D="DAV:">
  <D:response>
    <D:href>/dav/jotsy</D:href>
    <D:propstat>
      <D:prop><D:resourcetype/><D:getcontentlength>12</D:getcontentlength></D:prop>
      <D:status>HTTP/1.1 200 OK</D:status>
    </D:propstat>
  </D:response>
</D:multistatus>''';

      expect(
        () => parseWebDavPropfindList(
          rawXml: xml,
          requestUri: Uri.parse('https://dav.example.com/dav/jotsy/'),
          remoteDirectory: '/jotsy/',
          statusCode: 207,
        ),
        throwsA(
          isA<WebDavException>().having(
            (error) => error.isConflict,
            'isConflict',
            isTrue,
          ),
        ),
      );
    });
    test(
      'treats minimal empty directory response without resourcetype as empty',
      () {
        const xml = '''<?xml version="1.0" encoding="utf-8"?>
<D:multistatus xmlns:D="DAV:">
  <D:response>
    <D:href>/dav/jotsy</D:href>
    <D:propstat>
      <D:prop><D:getlastmodified>Mon, 15 Jun 2026 10:00:00 GMT</D:getlastmodified></D:prop>
      <D:status>HTTP/1.1 200 OK</D:status>
    </D:propstat>
  </D:response>
</D:multistatus>''';

        final files = parseWebDavPropfindList(
          rawXml: xml,
          requestUri: Uri.parse('https://dav.example.com/dav/jotsy/'),
          remoteDirectory: '/jotsy/',
          statusCode: 207,
        );
        expect(files, isEmpty);
        expect(
          parseWebDavDirectoryProbe(
            rawXml: xml,
            requestUri: Uri.parse('https://dav.example.com/dav/jotsy/'),
            statusCode: 207,
          ),
          WebDavDirectoryProbe.directory,
        );
      },
    );

    test(
      'propagates 403 and 404 on directory self response inside HTTP 207',
      () {
        for (final (statusLine, expectedCode) in const [
          ('HTTP/1.1 404 Not Found', 404),
          ('HTTP/1.1 403 Forbidden', 403),
        ]) {
          final xml =
              '''<?xml version="1.0" encoding="utf-8"?>
<D:multistatus xmlns:D="DAV:">
  <D:response>
    <D:href>/dav/jotsy/</D:href>
    <D:status>$statusLine</D:status>
  </D:response>
</D:multistatus>''';
          final uri = Uri.parse('https://dav.example.com/dav/jotsy/');

          expect(
            () => parseWebDavPropfindList(
              rawXml: xml,
              requestUri: uri,
              remoteDirectory: '/jotsy/',
              statusCode: 207,
            ),
            throwsA(
              isA<WebDavException>().having(
                (error) => error.statusCode,
                'statusCode',
                expectedCode,
              ),
            ),
          );

          if (expectedCode == 404) {
            expect(
              parseWebDavDirectoryProbe(
                rawXml: xml,
                requestUri: uri,
                statusCode: 207,
              ),
              WebDavDirectoryProbe.notFound,
            );
          } else {
            expect(
              () => parseWebDavDirectoryProbe(
                rawXml: xml,
                requestUri: uri,
                statusCode: 207,
              ),
              throwsA(
                isA<WebDavException>().having(
                  (error) => error.statusCode,
                  'statusCode',
                  403,
                ),
              ),
            );
          }
        }
      },
    );

    test(
      'prefers matched request directory over subdirectory when self is omitted',
      () {
        const xml = '''<?xml version="1.0" encoding="utf-8"?>
<D:multistatus xmlns:D="DAV:">
  <D:response>
    <D:href>/dav/jotsy/direct_backup.zip</D:href>
    <D:propstat>
      <D:prop><D:resourcetype/><D:getcontentlength>10</D:getcontentlength></D:prop>
      <D:status>HTTP/1.1 200 OK</D:status>
    </D:propstat>
  </D:response>
  <D:response>
    <D:href>/dav/jotsy/sub/</D:href>
    <D:propstat>
      <D:prop><D:resourcetype><D:collection/></D:resourcetype></D:prop>
      <D:status>HTTP/1.1 200 OK</D:status>
    </D:propstat>
  </D:response>
  <D:response>
    <D:href>/dav/jotsy/sub/grandchild.zip</D:href>
    <D:propstat>
      <D:prop><D:resourcetype/><D:getcontentlength>20</D:getcontentlength></D:prop>
      <D:status>HTTP/1.1 200 OK</D:status>
    </D:propstat>
  </D:response>
</D:multistatus>''';

        final files = parseWebDavPropfindList(
          rawXml: xml,
          requestUri: Uri.parse('https://dav.example.com/dav/jotsy/'),
          remoteDirectory: '/jotsy/',
          statusCode: 207,
        ).where((file) => !file.isDirectory).toList();

        expect(files.map((file) => file.path), ['/jotsy/direct_backup.zip']);
      },
    );

    test(
      'strips URI query parameters from href without breaking backup file names',
      () {
        const xml = '''<?xml version="1.0" encoding="utf-8"?>
<D:multistatus xmlns:D="DAV:">
  <D:response>
    <D:href>/dav/jotsy/?depth=1</D:href>
    <D:propstat>
      <D:prop><D:resourcetype><D:collection/></D:resourcetype></D:prop>
      <D:status>HTTP/1.1 200 OK</D:status>
    </D:propstat>
  </D:response>
  <D:response>
    <D:href>/dav/jotsy/jotsy_backup_20260615_100000.zip?version=1</D:href>
    <D:propstat>
      <D:prop><D:resourcetype/><D:getcontentlength>50</D:getcontentlength></D:prop>
      <D:status>HTTP/1.1 200 OK</D:status>
    </D:propstat>
  </D:response>
  <D:response>
    <D:href>https://dav.example.com/dav/jotsy/snap.idx?sig=xyz</D:href>
    <D:propstat>
      <D:prop><D:resourcetype/><D:getcontentlength>12</D:getcontentlength></D:prop>
      <D:status>HTTP/1.1 200 OK</D:status>
    </D:propstat>
  </D:response>
  <D:response>
    <D:href>rel.pack?token=abc</D:href>
    <D:propstat>
      <D:prop><D:resourcetype/><D:getcontentlength>8</D:getcontentlength></D:prop>
      <D:status>HTTP/1.1 200 OK</D:status>
    </D:propstat>
  </D:response>
</D:multistatus>''';

        final files = parseWebDavPropfindList(
          rawXml: xml,
          requestUri: Uri.parse('https://dav.example.com/dav/jotsy/'),
          remoteDirectory: '/jotsy/',
          statusCode: 207,
        );

        expect(files.map((file) => file.fileName), [
          'jotsy_backup_20260615_100000.zip',
          'rel.pack',
          'snap.idx',
        ]);
        expect(files.map((file) => file.path), [
          '/jotsy/jotsy_backup_20260615_100000.zip',
          '/jotsy/rel.pack',
          '/jotsy/snap.idx',
        ]);
      },
    );

    test(
      'retains 403 incremental .idx so pruning treats the chain as unreadable instead of orphan',
      () {
        const idxName =
            'jotsy_inc_20260101_000000000000Z_deadbeef_0123456789abcdef.idx';
        const snapName =
            'jotsy_inc_20260101_000000000000Z_deadbeef_0123456789abcdef.snap';
        const packName =
            'jotsy_pack_deadbeef_20260101000000Z_0123456789abcdef.pack';
        const xml =
            '''<?xml version="1.0" encoding="utf-8"?>
<D:multistatus xmlns:D="DAV:">
  <D:response>
    <D:href>/dav/jotsy/</D:href>
    <D:propstat>
      <D:prop><D:resourcetype><D:collection/></D:resourcetype></D:prop>
      <D:status>HTTP/1.1 200 OK</D:status>
    </D:propstat>
  </D:response>
  <D:response>
    <D:href>/dav/jotsy/$idxName</D:href>
    <D:status>HTTP/1.1 403 Forbidden</D:status>
  </D:response>
  <D:response>
    <D:href>/dav/jotsy/$snapName</D:href>
    <D:propstat>
      <D:prop>
        <D:resourcetype/>
        <D:getcontentlength>100</D:getcontentlength>
        <D:getlastmodified>Thu, 01 Jan 2026 00:00:00 GMT</D:getlastmodified>
      </D:prop>
      <D:status>HTTP/1.1 200 OK</D:status>
    </D:propstat>
  </D:response>
  <D:response>
    <D:href>/dav/jotsy/$packName</D:href>
    <D:propstat>
      <D:prop>
        <D:resourcetype/>
        <D:getcontentlength>200</D:getcontentlength>
        <D:getlastmodified>Thu, 01 Jan 2026 00:00:00 GMT</D:getlastmodified>
      </D:prop>
      <D:status>HTTP/1.1 200 OK</D:status>
    </D:propstat>
  </D:response>
</D:multistatus>''';

        final files = parseWebDavPropfindList(
          rawXml: xml,
          requestUri: Uri.parse('https://dav.example.com/dav/jotsy/'),
          remoteDirectory: '/jotsy/',
          statusCode: 207,
        );
        expect(files.map((f) => f.fileName), contains(idxName));

        final entries = [
          for (final file in files)
            CloudBackupEntry(
              fileName: file.fileName,
              remoteId: file.path,
              size: file.size,
              updatedAt: file.lastModified,
            ),
        ];
        final listing = IncrementalRemoteListing.of(entries);
        expect(listing.snapshots, hasLength(1));
        expect(listing.orphanSnapshots, isEmpty);

        // 读不出的链不动：即使超过 24 小时也不得删除其 .snap 或 .pack。
        final plan = planIncrementalPrune(
          listing: listing,
          keep: 10,
          retainedIndexes: const {},
          now: DateTime.utc(2026, 1, 5),
        );
        expect(plan.deletions, isEmpty);
      },
    );

    test(
      'does not misclassify a sole failed child entry as directory failure when self is omitted',
      () {
        const notFoundChildXml = '''<?xml version="1.0" encoding="utf-8"?>
<D:multistatus xmlns:D="DAV:">
  <D:response>
    <D:href>/dav/jotsy/vanished.zip</D:href>
    <D:status>HTTP/1.1 404 Not Found</D:status>
  </D:response>
</D:multistatus>''';
        final uri = Uri.parse('https://dav.example.com/dav/jotsy/');
        expect(
          parseWebDavPropfindList(
            rawXml: notFoundChildXml,
            requestUri: uri,
            remoteDirectory: '/jotsy/',
            statusCode: 207,
          ),
          isEmpty,
        );

        const forbiddenChildXml = '''<?xml version="1.0" encoding="utf-8"?>
<D:multistatus xmlns:D="DAV:">
  <D:response>
    <D:href>/dav/jotsy/locked.idx</D:href>
    <D:status>HTTP/1.1 403 Forbidden</D:status>
  </D:response>
</D:multistatus>''';
        final files = parseWebDavPropfindList(
          rawXml: forbiddenChildXml,
          requestUri: uri,
          remoteDirectory: '/jotsy/',
          statusCode: 207,
        );
        expect(files.single.fileName, 'locked.idx');

        // 反向代理改写前缀但确实属于目录自身的 403 仍必须抛 403。
        const proxySelfForbiddenXml = '''<?xml version="1.0" encoding="utf-8"?>
<D:multistatus xmlns:D="DAV:">
  <D:response>
    <D:href>/internal-dav/jotsy/</D:href>
    <D:status>HTTP/1.1 403 Forbidden</D:status>
  </D:response>
</D:multistatus>''';
        expect(
          () => parseWebDavPropfindList(
            rawXml: proxySelfForbiddenXml,
            requestUri: Uri.parse('https://dav.example.com/alist-dav/jotsy/'),
            remoteDirectory: '/jotsy/',
            statusCode: 207,
          ),
          throwsA(
            isA<WebDavException>().having(
              (error) => error.statusCode,
              'statusCode',
              403,
            ),
          ),
        );
      },
    );
  });

  group('parseWebDavHttpDate', () {
    test('parses GMT, UTC, +0000 and ISO-8601 timestamps', () {
      expect(
        parseWebDavHttpDate('Mon, 15 Jun 2026 10:00:00 GMT'),
        DateTime.utc(2026, 6, 15, 10),
      );
      expect(
        parseWebDavHttpDate('Mon, 15 Jun 2026 10:00:00 UTC'),
        DateTime.utc(2026, 6, 15, 10),
      );
      expect(
        parseWebDavHttpDate('Mon, 15 Jun 2026 10:00:00 +0000'),
        DateTime.utc(2026, 6, 15, 10),
      );
      expect(
        parseWebDavHttpDate('2026-06-15T10:00:00Z'),
        DateTime.utc(2026, 6, 15, 10),
      );
    });
  });
}
