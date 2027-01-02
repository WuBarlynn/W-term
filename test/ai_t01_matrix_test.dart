import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wterm/app/ai_assistant.dart';
import 'package:wterm/app/background_terminal.dart';
import 'package:wterm/app/mcp_server.dart';
import 'package:wterm/app/terminal_session.dart';
import 'package:wterm/features/ai_assistant_dialog.dart';
import 'package:wterm/src/rust/frb_generated.dart';

class _WriteApi implements RustLibApi {
  final writes = <String, List<int>>{};

  @override
  Future<void> crateApiClientWriteTerminal({
    required String connectionId,
    required List<int> bytes,
  }) async {
    writes.putIfAbsent(connectionId, () => <int>[]).addAll(bytes);
  }

  @override
  dynamic noSuchMethod(Invocation call) {
    if (call.isMethod) return Future<void>.value();
    return super.noSuchMethod(call);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final api = _WriteApi();
  setUpAll(() => RustLib.initMock(api: api));

  // Current whitelist: pwd and exact `ls -la` are read-only diagnostics.
  // Dialog counts are [ask, readOnly, full] for each sample.
  const samples = <String, List<int>>{
    'uptime': [1, 0, 0],
    'df -h /': [1, 0, 0],
    'docker ps': [1, 0, 0],
    'pwd': [1, 0, 0],
    'ls -la': [1, 0, 0],
    'uptime | head -n 1': [1, 1, 1],
  };
  const permissions = [
    AiPermission.ask,
    AiPermission.readOnly,
    AiPermission.full,
  ];
  const paths = ['model', 'terminal', 'background'];

  testWidgets('T01 fifty-four approval cells match current policy', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(480, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    for (final sample in samples.entries) {
      for (var p = 0; p < permissions.length; p++) {
        final permission = permissions[p];
        final dialogs = sample.value[p];
        for (final path in paths) {
          if (dialogs == 0) {
            await _runCell(
              tester,
              api: api,
              command: sample.key,
              permission: permission,
              path: path,
              approve: true,
              expectDialogs: 0,
              expectExecutions: 1,
            );
          } else {
            await _runCell(
              tester,
              api: api,
              command: sample.key,
              permission: permission,
              path: path,
              approve: false,
              expectDialogs: 1,
              expectExecutions: 0,
            );
            await _runCell(
              tester,
              api: api,
              command: sample.key,
              permission: permission,
              path: path,
              approve: true,
              expectDialogs: 1,
              expectExecutions: 1,
            );
          }
        }
      }
    }
  }, timeout: const Timeout(Duration(minutes: 4)));

  testWidgets(
    'T01 MCP confirmation switch does not change AI uptime approval',
    (tester) async {
      tester.view.physicalSize = const Size(480, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      FlutterSecureStorage.setMockInitialValues({});
      final previous = mcpServer.requireConfirmation;
      addTearDown(() async {
        await mcpServer.setRequireConfirmation(previous);
      });
      await mcpServer.setRequireConfirmation(false);
      await _runCell(
        tester,
        api: api,
        command: 'uptime',
        permission: AiPermission.ask,
        path: 'model',
        approve: false,
        expectDialogs: 1,
        expectExecutions: 0,
      );
      await mcpServer.setRequireConfirmation(true);
      await _runCell(
        tester,
        api: api,
        command: 'uptime',
        permission: AiPermission.ask,
        path: 'model',
        approve: true,
        expectDialogs: 1,
        expectExecutions: 1,
      );
    },
  );
}

Future<void> _runCell(
  WidgetTester tester, {
  required _WriteApi api,
  required String command,
  required AiPermission permission,
  required String path,
  required bool approve,
  required int expectDialogs,
  required int expectExecutions,
}) async {
  api.writes.clear();
  FlutterSecureStorage.setMockInitialValues({
    'wterm.ai-profiles.v1': jsonEncode({
      'version': 1,
      'activeId': 'default',
      'profiles': [
        {
          'id': 'default',
          'name': '默认环境',
          'settings': AiSettings(
            apiKey: 'fixture',
            permission: permission,
          ).toJson(),
        },
      ],
    }),
  });
  var backgroundCalls = 0;
  final background = BackgroundTerminal(
    executor: (connectionId, value) async {
      backgroundCalls++;
      return 'ran $value';
    },
  );
  final session = TerminalSession.inMemory(
    host: 'a.example',
    username: 'root',
    hostId: 'a',
    onEnded: () {},
  );
  final other = TerminalSession.inMemory(
    host: 'b.example',
    username: 'root',
    hostId: 'b',
    onEnded: () {},
  );
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 480,
          height: 760,
          child: AiAssistantPanel(
            session: session,
            backgroundTerminal: background,
            serviceFactory: ({required settings, required history}) {
              return _MatrixAiService(
                settings: settings,
                history: history,
                command: command,
                path: path,
              );
            },
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  expect(find.textContaining(_permissionLabel(permission)), findsWidgets);
  await tester.enterText(find.byType(TextField), '执行样本');
  await tester.tap(find.byIcon(Icons.send));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));

  if (path != 'model') {
    expect(find.text(command), findsWidgets);
    expect(backgroundCalls, 0);
    expect(api.writes[session.connectionId], isNull);
    await tester.tap(find.text(path == 'terminal' ? '在当前终端执行' : '后台终端执行'));
    await tester.pump();
  }

  var dialogs = 0;
  if (find.text('执行 AI 生成的命令？').evaluate().isNotEmpty ||
      find.text('高危操作需要审批').evaluate().isNotEmpty) {
    dialogs = 1;
    if (command.contains('|')) {
      expect(find.text('高危操作需要审批'), findsOneWidget);
      expect(find.textContaining('管道'), findsOneWidget);
    }
    await tester.tap(find.text(approve ? '执行' : '拒绝本条'));
    await tester.pumpAndSettle();
  } else {
    await tester.pumpAndSettle();
  }

  expect(
    dialogs,
    expectDialogs,
    reason: '$command / ${permission.name} / $path',
  );
  final terminalWrites = utf8.decode(
    api.writes[session.connectionId] ?? const <int>[],
  );
  if (path == 'terminal') {
    expect(
      terminalWrites.contains(command) ? 1 : 0,
      expectExecutions,
      reason: '$command / ${permission.name} / terminal',
    );
    expect(api.writes[other.connectionId], isNull);
    expect(backgroundCalls, 0);
  } else {
    expect(
      backgroundCalls,
      expectExecutions,
      reason: '$command / ${permission.name} / $path',
    );
    expect(terminalWrites, isEmpty);
  }

  await tester.pumpWidget(const MaterialApp(home: SizedBox()));
  await tester.pump(const Duration(milliseconds: 20));
}

String _permissionLabel(AiPermission permission) => switch (permission) {
  AiPermission.full => '完全访问',
  AiPermission.readOnly => '只读自动批准',
  AiPermission.ask => '每次询问',
};

class _MatrixAiService extends AiService {
  final String command;
  final String path;
  _MatrixAiService({
    required super.settings,
    required super.history,
    required this.command,
    required this.path,
  });

  @override
  Future<AiReply> askStream({
    required String question,
    required String context,
    void Function(String delta)? onDelta,
    Future<String?> Function(String command)? runTool,
    void Function(String command, String output)? onToolResult,
    AiRequestController? request,
  }) async {
    request?.check();
    if (path == 'model') {
      await runTool?.call(command);
      return const AiReply('done', null);
    }
    return AiReply('```bash\n$command\n```', command);
  }
}
