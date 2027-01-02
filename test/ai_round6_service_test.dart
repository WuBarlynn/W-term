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

  test('T08 tool follow-up POST appends matching tool results', () async {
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
      if (bodies.length == 1) {
        request.response.write(
          'data: {"choices":[{"delta":{"tool_calls":['
          '{"index":0,"id":"call-9","function":{"name":"run_command","arguments":"{\\"command\\":\\"uptime\\"}"}}'
          ']}}]}\n\n',
        );
      } else {
        request.response.write(
          'data: {"choices":[{"delta":{"content":"负载正常"}}]}\n\n',
        );
      }
      request.response.write('data: [DONE]\n\n');
      await request.response.close();
    });
    final reply =
        await AiService(
          settings: AiSettings(
            baseUrl: 'http://127.0.0.1:${server.port}/v1',
            apiKey: 'fixture',
          ),
          history: const [
            AiHistoryEntry('user', 'Q1'),
            AiHistoryEntry('assistant', 'A1'),
          ],
        ).askStream(
          question: 'Q2',
          context: '',
          runTool: (command) async => 'load 0.2',
        );
    expect(reply.text, '负载正常');
    expect(bodies, hasLength(2));
    final second = (bodies[1]['messages'] as List)
        .map((item) => Map<String, dynamic>.from(item as Map))
        .toList();
    expect(
      second.any(
        (item) =>
            item['role'] == 'assistant' &&
            item['tool_calls'] is List &&
            (item['tool_calls'] as List).isNotEmpty,
      ),
      isTrue,
    );
    final tool = second.singleWhere((item) => item['role'] == 'tool');
    expect(tool['tool_call_id'], 'call-9');
    expect(tool['content'], 'load 0.2');
  });

  test('T14 JSON SSE Chinese and finish without DONE stay intact', () async {
    Future<String> askWith(
      Future<void> Function(HttpRequest request) respond, {
      bool stream = true,
    }) async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen(respond);
      final reply = await AiService(
        settings: AiSettings(
          baseUrl: 'http://127.0.0.1:${server.port}/v1',
          apiKey: 'fixture',
          streamEnabled: stream,
        ),
      ).askStream(question: 'hi', context: '');
      return reply.text;
    }

    expect(
      await askWith((request) async {
        await request.drain<void>();
        request.response.headers.contentType = ContentType.json;
        request.response.write(
          jsonEncode({
            'choices': [
              {
                'message': {'role': 'assistant', 'content': '整段 JSON'},
              },
            ],
          }),
        );
        await request.response.close();
      }, stream: false),
      '整段 JSON',
    );

    expect(
      await askWith((request) async {
        await request.drain<void>();
        request.response.headers.contentType = ContentType(
          'text',
          'event-stream',
          charset: 'utf-8',
        );
        request.response.write(
          'data: {"choices":[{"delta":{"content":"你"}}]}\n\n',
        );
        request.response.write(
          'data: {"choices":[{"delta":{"content":"好"}}]}\n\n',
        );
        request.response.write('data: [DONE]\n\n');
        await request.response.close();
      }),
      '你好',
    );

    expect(
      await askWith((request) async {
        await request.drain<void>();
        request.response.headers.contentType = ContentType(
          'text',
          'event-stream',
          charset: 'utf-8',
        );
        request.response.write(
          'data: {"choices":[{"delta":{"content":"无 DONE"},"finish_reason":"stop"}]}\n\n',
        );
        await request.response.close();
      }),
      '无 DONE',
    );
  });

  test('T15 two tool calls in one round execute in order once', () async {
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
          '{"index":0,"id":"call-a","function":{"name":"run_command","arguments":"{\\"command\\":\\"uptime\\"}"}},'
          '{"index":1,"id":"call-b","function":{"name":"run_command","arguments":"{\\"command\\":\\"whoami\\"}"}}'
          ']}}]}\n\n',
        );
      } else {
        request.response.write(
          'data: {"choices":[{"delta":{"content":"顺序完成"}}]}\n\n',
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
    expect(commands, ['uptime', 'whoami']);
    expect(reply.text, '顺序完成');
  });
}
