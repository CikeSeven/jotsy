import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/services/ai/ai_http.dart';

import 'ai_test_server.dart';

void main() {
  test(
    'sends large JSON payloads (>= 32 KiB string) encoded in background isolate',
    () async {
      final server = await AiTestServer.start();
      addTearDown(server.close);
      server.handler = (request, response) async {
        response.statusCode = HttpStatus.ok;
        response.headers.contentType = ContentType.json;
        response.write(jsonEncode(<String, Object?>{'ok': true}));
      };

      final largeBase64 = 'A' * (48 * 1024);
      final http = AiHttp();
      final response = await http.send(
        'POST',
        Uri.parse('${server.baseUrl}/v1/responses'),
        headers: const <String, String>{
          'Authorization': 'Bearer test-key',
          'X-Test-Header': 'large-payload',
        },
        jsonBody: <String, Object?>{
          'model': 'vision-test',
          'input': <Object?>[
            <String, Object?>{
              'type': 'input_image',
              'image_url': 'data:image/jpeg;base64,$largeBase64',
            },
          ],
        },
        firstByteTimeout: const Duration(seconds: 10),
      );
      addTearDown(response.close);

      expect(response.ok, isTrue);
      expect(await response.readJsonObject(), <String, Object?>{'ok': true});
      expect(server.requests, hasLength(1));
      expect(
        server.requests.single.headers.value('x-test-header'),
        'large-payload',
      );
      final received = server.requests.single.json;
      final input = received['input']! as List<Object?>;
      final part = (input.single! as Map).cast<String, Object?>();
      expect(part['image_url'], 'data:image/jpeg;base64,$largeBase64');
    },
  );
}
