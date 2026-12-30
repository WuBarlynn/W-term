import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:wterm/app/ai_assistant.dart';

void main() {
  test('T05 cancel unblocks a tool that never returns', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    var httpCalls = 0;
    server.listen((request) async {
      httpCalls++;
      await request.drain<void>();
      request.response.headers.contentType = ContentType(
        'text',
        'event-stream',
        charset: 'utf-8',
      );
      request.response.write(
        'data: {"choices":[{"delta":{"tool_calls":['
        '{"index":0,"id":"call-1","function":{"name":"run_command","arguments":"{\\"command\\":\\"uptime\\"}"}},'
        '{"index":1,"id":"call-2","function":{"name":"run_command","arguments":"{\\"command\\":\\"whoami\\"}"}}'
        ']}}]}\n\n',
      );
      request.response.write('data: [DONE]\n\n');
      await request.response.close();
    });
    final started = Completer<void>();
    final hang = Completer<String>();
    var toolCalls = 0;
    final controller = AiRequestController();
    final pending =
        AiService(
          settings: AiSettings(
            baseUrl: 'http://127.0.0.1:${server.port}/v1',
            apiKey: 'fixture',
          ),
        ).askStream(
          question: '状态？',
          context: '',
          request: controller,
          runTool: (command) {
            toolCalls++;
            if (!started.isCompleted) started.complete();
            return hang.future;
          },
        );
    await started.future;
    expect(toolCalls, 1);
    expect(httpCalls, 1);
    controller.cancel();
    await expectLater(pending, throwsA(isA<AiRequestCancelled>()));
    hang.complete('late');
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(toolCalls, 1);
    expect(httpCalls, 1);
  });

  test('T13 local endpoints may omit API key and skip Authorization', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    HttpHeaders? headers;
    server.listen((request) async {
      headers = request.headers;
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
    expect(aiAllowsEmptyApiKey('http://127.0.0.1:11434/v1'), isTrue);
    expect(aiAllowsEmptyApiKey('https://api.openai.com/v1'), isFalse);
    final reply = await AiService(
      settings: AiSettings(
        baseUrl: 'http://127.0.0.1:${server.port}/v1',
        apiKey: '',
      ),
    ).askStream(question: 'hi', context: '');
    expect(reply.text, 'ok');
    expect(headers?.value('authorization'), isNull);
  });

  test('T13 probe uses the same auth rules and omits tools', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    Map<String, dynamic>? body;
    HttpHeaders? headers;
    server.listen((request) async {
      headers = request.headers;
      body =
          jsonDecode(await utf8.decodeStream(request)) as Map<String, dynamic>;
      request.response.headers.contentType = ContentType.json;
      request.response.write(
        jsonEncode({
          'choices': [
            {
              'message': {'role': 'assistant', 'content': 'pong'},
            },
          ],
        }),
      );
      await request.response.close();
    });
    await AiService(
      settings: AiSettings(
        baseUrl: 'http://127.0.0.1:${server.port}/v1',
        apiKey: '',
      ),
    ).probe();
    expect(headers?.value('authorization'), isNull);
    expect(body?['tools'], isNull);
    expect(body?['stream'], isFalse);
    expect(body?['messages'], [
      {'role': 'user', 'content': 'ping'},
    ]);
  });
}
