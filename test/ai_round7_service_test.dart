import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:wterm/app/ai_assistant.dart';

void main() {
  test('T13 trailing slash and full path are joined only once', () async {
    for (final suffix in ['/v1/', '/v1/chat/completions']) {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      String? path;
      server.listen((request) async {
        path = request.uri.path;
        await request.drain<void>();
        request.response.headers.contentType = ContentType(
          'text',
          'event-stream',
          charset: 'utf-8',
        );
        request.response.write(
          'data: {"choices":[{"delta":{"content":"ok"}}]}\n\n',
        );
        request.response.write('data: [DONE]\n\n');
        await request.response.close();
      });
      final reply = await AiService(
        settings: AiSettings(
          baseUrl: 'http://127.0.0.1:${server.port}$suffix',
          apiKey: '',
        ),
      ).askStream(question: 'hi', context: '');
      expect(reply.text, 'ok');
      expect(path, '/v1/chat/completions');
    }
  });

  test('T13 remote endpoints reject an empty API key before outbound', () {
    expect(
      () => AiService(
        settings: const AiSettings(
          baseUrl: 'https://api.openai.com/v1',
          apiKey: '',
        ),
      ).askStream(question: 'hi', context: ''),
      throwsA(
        isA<StateError>().having(
          (error) => error.message,
          'message',
          contains('API Key'),
        ),
      ),
    );
  });

  test('T12 outbound question and context omit fixture secrets', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    Map<String, dynamic>? body;
    server.listen((request) async {
      body =
          jsonDecode(await utf8.decodeStream(request)) as Map<String, dynamic>;
      request.response.headers.contentType = ContentType(
        'text',
        'event-stream',
        charset: 'utf-8',
      );
      request.response.write(
        'data: {"choices":[{"delta":{"content":"ok"}}]}\n\n',
      );
      request.response.write('data: [DONE]\n\n');
      await request.response.close();
    });
    await AiService(
      settings: AiSettings(
        baseUrl: 'http://127.0.0.1:${server.port}/v1',
        apiKey: 'fixture',
      ),
      history: const [AiHistoryEntry('user', 'password=FIXTURE_ONLY_42')],
    ).askStream(
      question: 'password=FIXTURE_ONLY_42',
      context: 'token=FIXTURE_ONLY_42',
    );
    final encoded = jsonEncode(body);
    expect(encoded, isNot(contains('FIXTURE_ONLY_42')));
  });
}
