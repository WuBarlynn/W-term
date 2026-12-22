import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wterm/app/mcp_server.dart';
import 'package:wterm/features/mcp_background_dialog.dart';

class _FakeBridge implements McpWorkspaceBridge {
  final List<String> calls = [];
  @override
  Future<Map<String, Object?>> mcpAppInfo() async => {
    'version': 'test',
    'platform': 'macos',
    'windowId': 'main',
  };
  @override
  Future<List<Map<String, Object?>>> mcpListWindows() async => [
    {'id': 'main', 'title': 'W Term', 'active': true},
  ];
  @override
  Future<List<Map<String, Object?>>> mcpListHosts() async => [
    {'id': 'h1', 'name': 'Prod', 'host': 'example.test', 'username': 'ops'},
  ];
  @override
  Future<Map<String, Object?>?> mcpGetHost(String hostId) async =>
      hostId == 'h1'
      ? {'id': 'h1', 'name': 'Prod', 'host': 'example.test', 'username': 'ops'}
      : null;
  @override
  Future<List<Map<String, Object?>>> mcpListSessions() async => [
    {'id': 's-active', 'title': '当前终端', 'active': true, 'background': false},
  ];
  @override
  Future<Map<String, Object?>> mcpActiveContext() async => {
    'windowId': 'main',
    'activeSession': {'id': 's-active'},
  };
  @override
  Future<Map<String, Object?>> mcpOpenTerminal({
    required String hostId,
    required bool background,
    String? title,
    required String client,
  }) async {
    calls.add('open:$hostId:$background:$client:${title ?? ''}');
    return {
      'id': 's-bg',
      'title': title ?? 'Prod',
      'host': 'example.test',
      'background': background,
      'mcpClient': client,
      'connected': true,
    };
  }

  @override
  Future<Map<String, Object?>> mcpReadTerminal({
    String? sessionId,
    required int tail,
    required bool visibleOnly,
    required bool redact,
  }) async {
    calls.add('read:${sessionId ?? 'active'}:$tail:$visibleOnly:$redact');
    return {
      'id': sessionId ?? 's-active',
      'background': sessionId == 's-bg',
      'text': 'line-$tail',
    };
  }

  @override
  Future<Map<String, Object?>> mcpSendTerminal({
    required String sessionId,
    required String text,
    required bool enter,
    required String client,
  }) async {
    calls.add('send:$sessionId:$text:$enter:$client');
    return {'id': sessionId, 'sent': true};
  }

  @override
  Future<Map<String, Object?>> mcpRunCommand({
    String? sessionId,
    required String command,
    required String client,
  }) async {
    calls.add('run:${sessionId ?? 'active'}:$command:$client');
    return {'output': 'ok'};
  }

  @override
  Future<List<Map<String, Object?>>> mcpListBackgroundTerminals({
    required int tail,
  }) async => [
    {
      'id': 's-bg',
      'title': '后台 AI',
      'preview': 'tail-$tail',
      'background': true,
    },
  ];
  @override
  Future<Map<String, Object?>> mcpFocusTerminal(String sessionId) async {
    calls.add('focus:$sessionId');
    return {'id': sessionId, 'foreground': true, 'focused': true};
  }

  @override
  Future<Map<String, Object?>> mcpCloseTerminal(
    String sessionId, {
    required String client,
  }) async {
    calls.add('close:$sessionId:$client');
    return {'sessionId': sessionId, 'closed': true};
  }

  @override
  Future<Map<String, Object?>> mcpListFiles({
    required String sessionId,
    required String path,
  }) async => {
    'sessionId': sessionId,
    'path': path,
    'entries': [
      {'name': 'etc', 'isDirectory': true},
    ],
  };
  @override
  Future<Map<String, Object?>> mcpReadFile({
    required String sessionId,
    required String path,
    required int maxBytes,
  }) async => {'sessionId': sessionId, 'path': path, 'text': 'file-content'};
  @override
  Future<List<Map<String, Object?>>> mcpListSnippets() async => [
    {'id': 'sn', 'name': 'Uptime', 'command': 'uptime'},
  ];
  @override
  Future<List<Map<String, Object?>>> mcpListProcesses({
    String? sessionId,
  }) async => [
    {'pid': 1, 'command': 'init', 'cpuPercent': 0.1},
  ];
  @override
  Future<List<Map<String, Object?>>> mcpListDockerContainers({
    String? sessionId,
  }) async => [
    {'name': 'web', 'status': 'Up'},
  ];
  @override
  Future<Map<String, Object?>> mcpGetMetrics({String? sessionId}) async => {
    'memoryUsedPercent': 42.5,
  };
  @override
  Future<Map<String, Object?>> mcpSyncStatus() async => {
    'configured': true,
    'pending': false,
  };
}

void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({
      'wterm.mcp.token.v1': 'test-token-123456789012345678901234',
    });
  });

  test(
    'MCP dispatch exposes terminal, background and resource tools',
    () async {
      final bridge = _FakeBridge();
      final server = McpServer(preferredPort: 0);
      addTearDown(() => server.detach(bridge));
      await server.attach(bridge);
      expect(server.running, isTrue);
      expect(server.port, greaterThan(0));
      expect(
        server.toolNames,
        containsAll([
          'open_terminal',
          'read_terminal',
          'list_background_terminals',
          'bring_terminal_to_front',
          'close_terminal',
          'send_terminal',
          'run_command',
        ]),
      );

      final init = await server.dispatch({
        'jsonrpc': '2.0',
        'id': 1,
        'method': 'initialize',
        'params': {
          'protocolVersion': '2025-03-26',
          'clientInfo': {'name': 'External AI'},
        },
      });
      expect((init!['result'] as Map)['protocolVersion'], '2025-03-26');

      final tools = await server.dispatch({
        'jsonrpc': '2.0',
        'id': 2,
        'method': 'tools/list',
      });
      final names = [
        for (final raw in ((tools!['result'] as Map)['tools'] as List))
          (raw as Map)['name'],
      ];
      expect(names, contains('open_terminal'));
      expect(names, contains('get_active_context'));
      expect(names, contains('sync_status'));

      final opened = await server.dispatch({
        'jsonrpc': '2.0',
        'id': 3,
        'method': 'tools/call',
        'params': {
          'name': 'open_terminal',
          'arguments': {'hostId': 'h1', 'title': 'AI 后台'},
        },
      });
      expect((opened!['result'] as Map)['isError'], isNot(isTrue));
      expect(bridge.calls.last, 'open:h1:true:External AI:AI 后台');

      final read = await server.dispatch({
        'jsonrpc': '2.0',
        'id': 4,
        'method': 'tools/call',
        'params': {
          'name': 'read_terminal',
          'arguments': {'sessionId': 's-bg', 'tail': 12},
        },
      });
      expect(
        (((read!['result'] as Map)['content'] as List)[0] as Map)['text'],
        'line-12',
      );
      expect(bridge.calls.last, 'read:s-bg:12:false:true');

      final focus = await server.dispatch({
        'jsonrpc': '2.0',
        'id': 5,
        'method': 'tools/call',
        'params': {
          'name': 'bring_terminal_to_front',
          'arguments': {'sessionId': 's-bg'},
        },
      });
      expect((focus!['result'] as Map)['isError'], isNot(isTrue));
      expect(bridge.calls.last, 'focus:s-bg');

      final resource = await server.dispatch({
        'jsonrpc': '2.0',
        'id': 6,
        'method': 'resources/read',
        'params': {'uri': 'wterm://sessions/s-bg/terminal?tail=7'},
      });
      expect(
        (((resource!['result'] as Map)['contents'] as List)[0] as Map)['text'],
        'line-7',
      );
      expect(bridge.calls.last, 'read:s-bg:7:false:true');

      final active = await server.dispatch({
        'jsonrpc': '2.0',
        'id': 7,
        'method': 'resources/read',
        'params': {'uri': 'wterm://windows/main/active-terminal?tail=5'},
      });
      expect(
        (((active!['result'] as Map)['contents'] as List)[0] as Map)['text'],
        'line-5',
      );
      expect(bridge.calls.last, 'read:active:5:false:true');
    },
  );

  test('MCP HTTP endpoint requires token and serves JSON-RPC', () async {
    final previousOverrides = HttpOverrides.current;
    HttpOverrides.global = null;
    addTearDown(() => HttpOverrides.global = previousOverrides);
    final bridge = _FakeBridge();
    final server = McpServer(preferredPort: 0);
    addTearDown(() => server.detach(bridge));
    await server.attach(bridge);
    final client = HttpClient();
    addTearDown(() => client.close(force: true));
    final uri = Uri.parse(server.streamableEndpoint);

    final unauth = await client.postUrl(uri);
    unauth.write(jsonEncode({'jsonrpc': '2.0', 'id': 1, 'method': 'ping'}));
    final unauthResponse = await unauth.close();
    expect(unauthResponse.statusCode, HttpStatus.unauthorized);
    await unauthResponse.drain<void>();

    final request = await client.postUrl(uri);
    request.headers.set(
      HttpHeaders.authorizationHeader,
      'Bearer ${server.token}',
    );
    request.headers.contentType = ContentType.json;
    request.write(jsonEncode({'jsonrpc': '2.0', 'id': 2, 'method': 'ping'}));
    final response = await request.close();
    expect(response.statusCode, HttpStatus.ok);
    final body = jsonDecode(await utf8.decoder.bind(response).join());
    expect(body['id'], 2);
    expect(body['result'], isA<Map>());
  });

  testWidgets('MCP background dialog lists terminals, opens and closes live', (
    tester,
  ) async {
    final entries = <McpBackgroundTerminalView>[
      const McpBackgroundTerminalView(
        id: 's-bg',
        title: 'AI 后台终端',
        client: 'Claude',
        host: 'example.test',
        username: 'ops',
        preview: '\$ uptime',
        connected: true,
        foreground: false,
        active: false,
      ),
    ];
    String? opened;
    String? closed;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => McpBackgroundDialog(
                  entries: () => entries,
                  onOpen: (id) async => opened = id,
                  onClose: (id) async => closed = id,
                ),
              ),
              child: const Text('open-bg'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open-bg'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byKey(const ValueKey('mcp-background-dialog')), findsOneWidget);
    expect(find.text('AI 后台终端'), findsOneWidget);
    expect(find.textContaining('Claude · ops@example.test'), findsOneWidget);
    expect(find.textContaining('\$ uptime'), findsOneWidget);

    entries.add(
      const McpBackgroundTerminalView(
        id: 's-bg-2',
        title: '第二个终端',
        client: 'Cursor',
        host: 'db.test',
        username: 'dba',
        preview: 'show databases;',
        connected: false,
        foreground: false,
        active: false,
      ),
    );
    await tester.pump(const Duration(milliseconds: 800));
    expect(find.text('第二个终端'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('mcp-bg-open-s-bg')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(opened, 's-bg');
    expect(find.byKey(const ValueKey('mcp-background-dialog')), findsNothing);

    await tester.tap(find.text('open-bg'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.byKey(const ValueKey('mcp-bg-close-s-bg')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('关闭会话'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(closed, 's-bg');
    await tester.tap(find.text('关闭').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}
