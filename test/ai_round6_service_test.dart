import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:wterm/app/ai_assistant.dart';

void main() {
  test('T08 follow-up POST ends with the current question', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final bodies = <Map<String, dynamic>>[];
    server.listen((request) async {
      bodies.add(
        jsonDecode(await utf8.decodeStream(request)) as Map<String, dynamic>,
      );
      request.response.headers.contentType = ContentType(
        'text',
        'event-stream',
        charset: 'utf-8',
      );
      request.response.write(
        'data: {"choices":[{"delta":{"content":"A2"}}]}\n\n',
      );
      request.response.write('data: [DONE]\n\n');
      await request.response.close();
    });
    final reply = await AiService(
      settings: AiSettings(
        baseUrl: 'http://127.0.0.1:${server.port}/v1',
        apiKey: 'fixture',
      ),
      history: const [
        AiHistoryEntry('user', 'Q1'),
        AiHistoryEntry('assistant', 'A1'),
      ],
    ).askStream(question: 'Q2', context: 'term');
    expect(reply.text, 'A2');
    final messages = bodies.single['messages'] as List<dynamic>;
    expect(messages.map((item) => item['role']).toList(), [
      'system',
      'user',
      'assistant',
      'user',
    ]);
    expect('${messages.last['content']}', contains('Q2'));
    expect(
      messages.where((item) => '${item['content']}'.contains('Q2')),
      hasLength(1),
    );
  });

  test('T14 SSE error events are not treated as a finished answer', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      await request.drain<void>();
      request.response.headers.contentType = ContentType(
        'text',
        'event-stream',
        charset: 'utf-8',
      );
      request.response.write(
        'data: {"error":{"message":"upstream failed"}}\n\n',
      );
      await request.response.close();
    });
    await expectLater(
      AiService(
        settings: AiSettings(
          baseUrl: 'http://127.0.0.1:${server.port}/v1',
          apiKey: 'fixture',
        ),
      ).askStream(question: 'hi', context: ''),
      throwsA(
        isA<StateError>().having(
          (error) => error.message,
          'message',
          contains('错误事件'),
        ),
      ),
    );
  });

  test('T15 duplicate tool ids execute at most once', () async {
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
      if (httpCalls == 1) {
        request.response.write(
          'data: {"choices":[{"delta":{"tool_calls":['
          '{"index":0,"id":"call-1","function":{"name":"run_command","arguments":"{\\"command\\":\\"uptime\\"}"}},'
          '{"index":1,"id":"call-1","function":{"name":"run_command","arguments":"{\\"command\\":\\"whoami\\"}"}}'
          ']}}]}\n\n',
        );
      } else {
        request.response.write(
          'data: {"choices":[{"delta":{"content":"done"}}]}\n\n',
        );
      }
      request.response.write('data: [DONE]\n\n');
      await request.response.close();
    });
    final commands = <String>[];
    final reply =
        await AiService(
          settings: AiSettings(
            baseUrl: 'http://127.0.0.1:${server.port}/v1',
            apiKey: 'fixture',
          ),
        ).askStream(
          question: '状态？',
          context: '',
          runTool: (command) async {
            commands.add(command);
            return 'ok';
          },
        );
    expect(commands, ['uptime']);
    expect(reply.text, 'done');
  });

  test(
    'T15 empty ids, unknown tools and invalid arguments do not execute',
    () async {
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
        if (httpCalls == 1) {
          request.response.write(
            'data: {"choices":[{"delta":{"tool_calls":['
            '{"index":0,"id":"","function":{"name":"run_command","arguments":"{\\"command\\":\\"uptime\\"}"}},'
            '{"index":1,"id":"call-unknown","function":{"name":"not_a_tool","arguments":"{\\"command\\":\\"uptime\\"}"}},'
            '{"index":2,"id":"call-bad","function":{"name":"run_command","arguments":"{}"}}'
            ']}}]}\n\n',
          );
        } else {
          request.response.write(
            'data: {"choices":[{"delta":{"content":"skipped"}}]}\n\n',
          );
        }
        request.response.write('data: [DONE]\n\n');
        await request.response.close();
      });
      final commands = <String>[];
      try {
        await AiService(
          settings: AiSettings(
            baseUrl: 'http://127.0.0.1:${server.port}/v1',
            apiKey: 'fixture',
          ),
        ).askStream(
          question: '状态？',
          context: '',
          runTool: (command) async {
            commands.add(command);
            return 'ok';
          },
        );
      } catch (_) {
        // Incomplete or illegal tool frames must not execute.
      }
      expect(commands, isEmpty);
    },
  );
}
