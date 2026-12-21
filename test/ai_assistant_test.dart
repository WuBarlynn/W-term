import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:wterm/app/ai_assistant.dart';

void main() {
  lifecycleTests();
  test('extracts one fenced command and ignores prose', () {
    expect(extractAiCommand('需要查看负载。\n```bash\nuptime\n```'), 'uptime');
    expect(extractAiCommand('没有命令'), isNull);
    expect(extractAiCommand('```\n\n```'), isNull);
  });

  test('read-only classifier refuses redirection and chaining', () {
    expect(isReadOnlyCommand('uptime'), isTrue);
    expect(isReadOnlyCommand('df -h /'), isTrue);
    expect(isReadOnlyCommand('docker ps'), isTrue);
    expect(isReadOnlyCommand('docker ps -a'), isTrue);
    expect(isReadOnlyCommand('ps aux'), isTrue);
    expect(isReadOnlyCommand('systemctl status nginx'), isTrue);
    expect(isReadOnlyCommand('rm -rf /'), isFalse);
    expect(isReadOnlyCommand('cat /etc/passwd'), isFalse);
    expect(isReadOnlyCommand('journalctl -u nginx'), isFalse);
    expect(isReadOnlyCommand('cat /etc/passwd > /tmp/x'), isFalse);
    expect(isReadOnlyCommand('uptime && reboot'), isFalse);
    expect(isReadOnlyCommand('uptime\nreboot'), isFalse);
    expect(isReadOnlyCommand('echo \$(whoami)'), isFalse);
    expect(isReadOnlyCommand('systemctl status nginx; reboot'), isFalse);
    expect(isReadOnlyCommand('docker run alpine'), isFalse);
  });

  test('AI context redacts recognizable credentials', () {
    final masked = redactAiSensitive(
      'password=hunter2\n'
      'Authorization: Bearer ghp_abcdefghijklmnopqrstuvwxyz0123456789\n'
      '-----BEGIN OPENSSH PRIVATE KEY-----\nsecret-key-body\n'
      '-----END OPENSSH PRIVATE KEY-----',
    );
    expect(masked, isNot(contains('hunter2')));
    expect(masked, isNot(contains('ghp_')));
    expect(masked, isNot(contains('secret-key-body')));
    expect(masked, contains('[已遮蔽]'));
    expect(redactAiSensitive('uptime'), 'uptime');
  });

  test('stream accumulator merges content and tool-call fragments', () {
    final accumulator = AiStreamAccumulator();
    accumulator.addEvent({
      'choices': [
        {
          'delta': {'content': '检查中'},
        },
      ],
    });
    accumulator.addEvent({
      'choices': [
        {
          'delta': {'content': '…'},
        },
      ],
    });
    accumulator.addEvent({
      'choices': [
        {
          'delta': {
            'tool_calls': [
              {
                'index': 0,
                'id': 'call-1',
                'function': {'name': 'run_command', 'arguments': '{"comm'},
              },
            ],
          },
        },
      ],
    });
    accumulator.addEvent({
      'choices': [
        {
          'delta': {
            'tool_calls': [
              {
                'index': 0,
                'function': {'arguments': 'and":"uptime"}'},
              },
            ],
          },
        },
      ],
    });
    expect(accumulator.text, '检查中…');
    expect(accumulator.toolCalls.single.id, 'call-1');
    expect(accumulator.toolCalls.single.name, 'run_command');
    expect(
      accumulator.toolCalls.single.arguments.toString(),
      '{"command":"uptime"}',
    );
  });

  test('stream accumulator accepts a non-streaming message payload', () {
    final accumulator = AiStreamAccumulator();
    accumulator.addEvent({
      'choices': [
        {
          'message': {
            'content': '完成',
            'tool_calls': [
              {
                'id': 'call-2',
                'function': {
                  'name': 'run_command',
                  'arguments': '{"command":"df -h"}',
                },
              },
            ],
          },
        },
      ],
    });
    expect(accumulator.text, '完成');
    expect(
      accumulator.toolCalls.single.arguments.toString(),
      '{"command":"df -h"}',
    );
    expect(accumulator.toolCalls.single.toJson()['type'], 'function');
  });

  test('AI provider presets cover common OpenAI-compatible services', () {
    expect(aiProviderPresets, isNotEmpty);
    expect(
      aiProviderPresets.map((p) => p.id).toSet().length,
      aiProviderPresets.length,
    );
    final ids = aiProviderPresets.map((p) => p.id).toSet();
    expect(
      ids,
      containsAll(['openai', 'deepseek', 'qwen', 'moonshot', 'ollama']),
    );
    for (final preset in aiProviderPresets) {
      expect(Uri.tryParse(preset.baseUrl)?.isScheme('http'), isNotNull);
      expect(preset.defaultModel, isNotEmpty);
    }
  });

  test('high-risk commands always require approval', () {
    expect(isHighRiskCommand('rm -rf /tmp/x'), isTrue);
    expect(isHighRiskCommand('docker restart web'), isTrue);
    expect(isHighRiskCommand('sudo systemctl stop nginx'), isTrue);
    expect(isHighRiskCommand('uptime'), isFalse);
    expect(isHighRiskCommand('docker ps'), isFalse);
    expect(aiCommandNeedsApproval('uptime', AiPermission.full), isFalse);
    expect(aiCommandNeedsApproval('rm -rf /', AiPermission.full), isTrue);
    expect(
      aiCommandNeedsApproval('echo hi > /tmp/a', AiPermission.full),
      isTrue,
    );
    expect(aiCommandNeedsApproval('uptime', AiPermission.readOnly), isFalse);
    expect(
      aiCommandNeedsApproval('cat /etc/passwd', AiPermission.readOnly),
      isTrue,
    );
    expect(aiCommandNeedsApproval('uptime', AiPermission.ask), isTrue);
  });

  test('AI terminal context can include the entire scrollback', () {
    final lines = [for (var i = 0; i < 300; i++) 'line $i'];
    final all = buildAiTerminalContext(lines);
    expect(all, contains('line 0'));
    expect(all, contains('line 299'));
    final recent = buildAiTerminalContext(lines, contextLines: 5);
    expect(recent, isNot(contains('line 0')));
    expect(recent, contains('line 299'));
  });

  test('AI settings round-trip permission and bounds', () {
    final settings = const AiSettings(
      baseUrl: 'https://example.com/v1',
      model: 'test-model',
      apiKey: 'secret',
      contextLines: 42,
      timeoutSeconds: 30,
      permission: AiPermission.readOnly,
    );
    final restored = AiSettings.fromJson(settings.toJson());
    expect(restored.baseUrl, 'https://example.com/v1');
    expect(restored.contextLines, 42);
    expect(restored.timeoutSeconds, 30);
    expect(restored.permission, AiPermission.readOnly);
    expect(restored.apiKey, 'secret');
  });
}

void lifecycleTests() {
  AiService service(int port, {int idle = 5, Duration? total}) => AiService(
    settings: AiSettings(
      baseUrl: 'http://127.0.0.1:$port/v1',
      apiKey: 'fixture',
      timeoutSeconds: idle,
    ),
    totalTimeout: total ?? const Duration(seconds: 10),
  );

  test('cancelling closes the response stream and stops deltas', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      await request.drain<void>();
      request.response.bufferOutput = false;
      request.response.headers.contentType = ContentType(
        'text',
        'event-stream',
        charset: 'utf-8',
      );
      request.response.write(
        'data: {"choices":[{"delta":{"content":"部分"}}]}\n\n',
      );
      await request.response.flush();
      await request.response.done.catchError((Object _) {});
    });
    final controller = AiRequestController();
    var deltas = 0;
    await expectLater(
      service(server.port).askStream(
        question: '状态？',
        context: 'uptime',
        request: controller,
        onDelta: (delta) {
          deltas++;
          controller.cancel();
        },
      ),
      throwsA(isA<AiRequestCancelled>()),
    );
    expect(deltas, 1);
  });

  test('idle streams time out with a readable error', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      await request.drain<void>();
      request.response.bufferOutput = false;
      request.response.headers.contentType = ContentType(
        'text',
        'event-stream',
        charset: 'utf-8',
      );
      request.response.write(
        'data: {"choices":[{"delta":{"content":"开始"}}]}\n\n',
      );
      await request.response.flush();
      await request.response.done.catchError((Object _) {});
    });
    await expectLater(
      service(
        server.port,
        idle: 1,
      ).askStream(question: '状态？', context: 'uptime'),
      throwsA(
        isA<StateError>().having(
          (error) => error.message,
          'message',
          contains('超时'),
        ),
      ),
    );
  });

  test('oversized answers stop before the UI buffers them', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      await request.drain<void>();
      request.response.bufferOutput = false;
      request.response.headers.contentType = ContentType(
        'text',
        'event-stream',
        charset: 'utf-8',
      );
      final payload = 'x' * (600 * 1024);
      request.response.write(
        'data: {"choices":[{"delta":{"content":"$payload"}}]}\n\n',
      );
      await request.response.flush();
      await request.response.done.catchError((Object _) {});
    });
    await expectLater(
      service(server.port).askStream(question: '生成大段内容', context: ''),
      throwsA(
        isA<StateError>().having(
          (error) => error.message,
          'message',
          contains('大小上限'),
        ),
      ),
    );
  });

  test('the overall deadline covers a stream that never ends', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      await request.drain<void>();
      request.response.bufferOutput = false;
      request.response.headers.contentType = ContentType(
        'text',
        'event-stream',
        charset: 'utf-8',
      );
      try {
        while (true) {
          request.response.write(
            'data: {"choices":[{"delta":{"content":"."}}]}\n\n',
          );
          await request.response.flush();
          await Future<void>.delayed(const Duration(milliseconds: 40));
        }
      } catch (_) {
        // The client cancelled the request.
      }
    });
    await expectLater(
      service(
        server.port,
        total: const Duration(milliseconds: 300),
      ).askStream(question: '持续输出', context: ''),
      throwsA(
        isA<StateError>().having(
          (error) => error.message,
          'message',
          contains('总时限'),
        ),
      ),
    );
  });

  test('cancelling after a tool result prevents the next tool call', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      await request.drain<void>();
      request.response.bufferOutput = false;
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
    final controller = AiRequestController();
    var calls = 0;
    await expectLater(
      service(server.port).askStream(
        question: '状态？',
        context: '',
        request: controller,
        runTool: (command) async {
          calls++;
          controller.cancel();
          return 'ok';
        },
      ),
      throwsA(isA<AiRequestCancelled>()),
    );
    expect(calls, 1);
  });
}
