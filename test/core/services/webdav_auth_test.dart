import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/services/webdav_auth.dart';

class _FixedRandom implements Random {
  @override
  bool nextBool() => false;

  @override
  double nextDouble() => 0;

  @override
  int nextInt(int max) => 0xab % max;
}

void main() {
  group('WebDavDigestChallenge', () {
    test('parses combined Basic and Digest WWW-Authenticate headers', () {
      final challenge = WebDavDigestChallenge.tryParseHeaders(const [
        'Basic realm="NAS", Digest realm="WebDAV, \\"Home\\"", '
            'nonce="n123", qop="auth, auth-int", opaque="op9", '
            'algorithm=SHA-256, stale=TRUE',
      ]);

      expect(challenge, isNotNull);
      expect(challenge!.realm, 'WebDAV, "Home"');
      expect(challenge.nonce, 'n123');
      expect(challenge.qop, ['auth', 'auth-int']);
      expect(challenge.opaque, 'op9');
      expect(challenge.algorithm, 'SHA-256');
      expect(challenge.stale, isTrue);
      expect(challenge.isSupported, isTrue);
    });

    test('prefers first supported challenge across multiple header lines', () {
      final challenge = WebDavDigestChallenge.tryParseHeaders(const [
        'Digest realm="DAV", nonce="a", algorithm=SHA-512-256, qop="auth"',
        'Digest realm="DAV", nonce="b", algorithm=MD5, qop="auth"',
      ]);

      expect(challenge, isNotNull);
      expect(challenge!.algorithm, 'MD5');
      expect(challenge.nonce, 'b');
    });

    test('marks auth-int-only challenge as unsupported', () {
      final challenge = WebDavDigestChallenge.tryParseHeaders(const [
        'Digest realm="DAV", nonce="n1", qop="auth-int"',
      ]);

      expect(challenge, isNotNull);
      expect(challenge!.isSupported, isFalse);
    });
  });

  group('WebDavAuthenticator', () {
    test('defaults to UTF-8 Basic auth before any Digest challenge', () {
      final auth = WebDavAuthenticator(username: '张三', password: 'p:w');
      final header = auth.authorizationFor(
        method: 'PROPFIND',
        uri: Uri.parse('https://dav.example.com/dav/'),
      );

      expect(auth.usesDigest, isFalse);
      expect(header, 'Basic ${base64Encode(utf8.encode('张三:p:w'))}');
    });

    test(
      'computes RFC 7616 SHA-256 qop=auth Digest response and increments nc',
      () {
        final auth = WebDavAuthenticator(
          username: 'alice',
          password: 'secret',
          random: _FixedRandom(),
        );
        final accepted = auth.acceptChallenge(const [
          'Digest realm="DAV", nonce="nonce1", qop="auth", '
              'opaque="op1", algorithm=SHA-256',
        ], alreadyTriedDigest: false);
        expect(accepted, isTrue);
        expect(auth.usesDigest, isTrue);

        final uri = Uri.parse('https://dav.example.com/dav/jotsy/');
        final header1 = auth.authorizationFor(method: 'PROPFIND', uri: uri);
        final header2 = auth.authorizationFor(method: 'PROPFIND', uri: uri);

        String h(String s) => sha256.convert(utf8.encode(s)).toString();
        final ha1 = h('alice:DAV:secret');
        final ha2 = h('PROPFIND:/dav/jotsy/');
        const cnonce = 'abababababababab';
        final expected1 = h('$ha1:nonce1:00000001:$cnonce:auth:$ha2');
        final expected2 = h('$ha1:nonce1:00000002:$cnonce:auth:$ha2');

        expect(header1, contains('response="$expected1"'));
        expect(header1, contains('nc=00000001'));
        expect(header1, contains('opaque="op1"'));
        expect(header1, contains('algorithm=SHA-256'));
        expect(header2, contains('response="$expected2"'));
        expect(header2, contains('nc=00000002'));
      },
    );

    test('computes legacy RFC 2069 MD5 Digest without qop', () {
      final auth = WebDavAuthenticator(username: 'alice', password: 'secret');
      expect(
        auth.acceptChallenge(const [
          'Digest realm="DAV", nonce="legacy"',
        ], alreadyTriedDigest: false),
        isTrue,
      );

      final header = auth.authorizationFor(
        method: 'GET',
        uri: Uri.parse('https://dav.example.com/dav/file.zip'),
      );
      String h(String s) => md5.convert(utf8.encode(s)).toString();
      final expected = h(
        '${h('alice:DAV:secret')}:legacy:${h('GET:/dav/file.zip')}',
      );

      expect(header, contains('response="$expected"'));
      expect(header, isNot(contains('qop=')));
      expect(header, isNot(contains('nc=')));
      expect(header, isNot(contains('cnonce=')));
    });

    test('includes cnonce for MD5-sess and SHA-256-sess without qop', () {
      for (final (algo, hash) in <(String, String Function(String))>[
        ('MD5-sess', (s) => md5.convert(utf8.encode(s)).toString()),
        ('SHA-256-sess', (s) => sha256.convert(utf8.encode(s)).toString()),
      ]) {
        final auth = WebDavAuthenticator(
          username: 'alice',
          password: 'secret',
          random: _FixedRandom(),
        );
        expect(
          auth.acceptChallenge([
            'Digest realm="DAV", nonce="sess1", algorithm=$algo',
          ], alreadyTriedDigest: false),
          isTrue,
        );

        final header = auth.authorizationFor(
          method: 'PROPFIND',
          uri: Uri.parse('https://dav.example.com/dav/jotsy/'),
        );
        const cnonce = 'abababababababab';
        final ha1 = hash('${hash('alice:DAV:secret')}:sess1:$cnonce');
        final ha2 = hash('PROPFIND:/dav/jotsy/');
        final expected = hash('$ha1:sess1:$ha2');

        expect(header, contains('cnonce="$cnonce"'), reason: algo);
        expect(header, contains('response="$expected"'), reason: algo);
        expect(header, isNot(contains('qop=')), reason: algo);
        expect(header, isNot(contains('nc=')), reason: algo);
      }
    });

    test(
      'retries Digest on stale=true or realm switch, rejects same-realm failure',
      () {
        final auth = WebDavAuthenticator(username: 'alice', password: 'secret');
        expect(
          auth.acceptChallenge(const [
            'Digest realm="DAV-List", nonce="n0", qop="auth"',
          ], alreadyTriedDigest: false),
          isTrue,
        );
        // 同一 realm 且无 stale=true：凭据错误，不再重试。
        expect(
          auth.acceptChallenge(const [
            'Digest realm="DAV-List", nonce="n1", qop="auth"',
          ], alreadyTriedDigest: true),
          isFalse,
        );
        // 同一 realm 且 stale=true：nonce 过期，允许刷新重试。
        expect(
          auth.acceptChallenge(const [
            'Digest realm="DAV-List", nonce="n2", qop="auth", stale=true',
          ], alreadyTriedDigest: true),
          isTrue,
        );
        // 同源切换到不同 realm（例如列表与下载分属不同保护空间）：允许重新质询。
        expect(
          auth.acceptChallenge(const [
            'Digest realm="DAV-Download", nonce="n3", qop="auth"',
          ], alreadyTriedDigest: true),
          isTrue,
        );
      },
    );

    test(
      'uses RFC 7616 username* for non-ASCII username while hashing raw value',
      () {
        final auth = WebDavAuthenticator(
          username: '张三',
          password: 'secret',
          random: _FixedRandom(),
        );
        expect(
          auth.acceptChallenge(const [
            'Digest realm="DAV", nonce="n1", qop="auth", algorithm=SHA-256',
          ], alreadyTriedDigest: false),
          isTrue,
        );

        final header = auth.authorizationFor(
          method: 'PROPFIND',
          uri: Uri.parse('https://dav.example.com/dav/jotsy/'),
        );
        String h(String s) => sha256.convert(utf8.encode(s)).toString();
        const cnonce = 'abababababababab';
        final ha1 = h('张三:DAV:secret');
        final ha2 = h('PROPFIND:/dav/jotsy/');
        final expected = h('$ha1:n1:00000001:$cnonce:auth:$ha2');

        expect(header, contains("username*=UTF-8''%E5%BC%A0%E4%B8%89"));
        expect(header, isNot(contains('username="')));
        expect(header, contains('response="$expected"'));
        expect(
          header.codeUnits.every((code) => code >= 0x20 && code <= 0x7E),
          isTrue,
        );
      },
    );
  });
}
