import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wterm/app/ai_approval.dart';
import 'package:wterm/app/ai_assistant.dart';
import 'package:wterm/app/ai_history.dart';
import 'package:wterm/app/background_terminal.dart';
import 'package:wterm/app/terminal_session.dart';
import 'package:wterm/features/ai_assistant_dialog.dart';

AiApprovalDecision _decide(String command, AiPermission permission) =>
    decideAiCommandApproval(
      command: command,
      permission: permission,
      source: 'test',
      configRevision: 1,
      connectionId: 'c1',
    );

void main() {
  test('T01 approval matrix matches current policy', () {
    const samples = <String, List<AiApprovalKind>>{
      'uptime': [
        AiApprovalKind.confirm,
        AiApprovalKind.allow,
        AiApprovalKind.allow,
      ],
      'df -h /': [
        AiApprovalKind.confirm,
        AiApprovalKind.allow,
        AiApprovalKind.allow,
      ],
      'docker ps': [
        AiApprovalKind.confirm,
        AiApprovalKind.allow,
        AiApprovalKind.allow,
      ],
      'pwd': [
        AiApprovalKind.confirm,
        AiApprovalKind.allow,
        AiApprovalKind.allow,
      ],
      'ls -la': [
        AiApprovalKind.confirm,
        AiApprovalKind.allow,
        AiApprovalKind.allow,
      ],
      'uptime | head -n 1': [
        AiApprovalKind.confirm,
        AiApprovalKind.confirm,
        AiApprovalKind.confirm,
      ],
    };
    const permissions = [
      AiPermission.ask,
      AiPermission.readOnly,
      AiPermission.full,
    ];
    for (final entry in samples.entries) {
      for (var i = 0; i < permissions.length; i++) {
        final decision = _decide(entry.key, permissions[i]);
        expect(
          decision.kind,
          entry.value[i],
          reason: '${entry.key} / ${permissions[i].name}',
        );
        if (entry.key.contains('|')) {
          expect(decision.reason, contains('管道'));
        }
      }
    }
  });

  test('T07 ad-hoc host keys include port and keep legacy port 22', () {
    expect(
      aiHostKeyFor(hostId: '', host: 'Example.COM', username: 'root', port: 22),
      'endpoint:root@example.com:22',
    );
    expect(
      aiHostKeyFor(
        hostId: '',
        host: 'example.com',
        username: 'root',
        port: 2222,
      ),
      'endpoint:root@example.com:2222',
    );
    expect(
      aiHostKeyMatches(
        stored: 'endpoint:root@example.com',
        current: 'endpoint:root@example.com:22',
        legacy: 'endpoint:root@example.com',
        port: 22,
      ),
      isTrue,
    );
    expect(
      aiHostKeyMatches(
        stored: 'endpoint:root@example.com',
        current: 'endpoint:root@example.com:2222',
        legacy: 'endpoint:root@example.com',
        port: 2222,
      ),
      isFalse,
    );
  });

  test('T13 empty API key is allowed only for loopback endpoints', () {
    expect(aiAllowsEmptyApiKey('http://127.0.0.1:11434/v1'), isTrue);
    expect(aiAllowsEmptyApiKey('http://localhost:11434/v1'), isTrue);
    expect(aiAllowsEmptyApiKey('https://api.openai.com/v1'), isFalse);
  });

  testWidgets('T05 stop while tool pending restores input immediately', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({
      'wterm.ai-profiles.v1': jsonEncode({
        'version': 1,
        'activeId': 'default',
        'profiles': [
          {
            'id': 'default',
            'name': '默认环境',
            'settings': const AiSettings(
              apiKey: 'fixture',
              permission: AiPermission.readOnly,
            ).toJson(),
          },
        ],
      }),
    });
    tester.view.physicalSize = const Size(420, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final hang = Completer<String>();
    var toolCalls = 0;
    final background = BackgroundTerminal(
      executor: (connectionId, command) {
        toolCalls++;
        return hang.future;
      },
    );
    final session = TerminalSession.inMemory(
      host: 'a.example',
      username: 'root',
      hostId: 'a',
      onEnded: () {},
    );
    final toolStarted = Completer<void>();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 420,
            height: 720,
            child: AiAssistantPanel(
              session: session,
              backgroundTerminal: background,
              serviceFactory: ({required settings, required history}) {
                return _ScriptedAiService(
                  settings: settings,
                  history: history,
                  onAsk: (runTool) async {
                    unawaited(runTool?.call('uptime'));
                    if (!toolStarted.isCompleted) toolStarted.complete();
                    await hang.future;
                    return const AiReply('should-not-land', null);
                  },
                );
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '查看状态');
    await tester.tap(find.byIcon(Icons.send));
    await tester.pump();
    await toolStarted.future;
    await tester.pump();
    expect(toolCalls, 1);
    expect(find.byIcon(Icons.stop), findsOneWidget);
    await tester.tap(find.byIcon(Icons.stop));
    await tester.pump();
    expect(find.byIcon(Icons.send), findsOneWidget);
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.enabled, isTrue);
    expect(find.textContaining('未知'), findsWidgets);
    hang.complete('late-output');
    await tester.pump();
    expect(find.textContaining('late-output'), findsNothing);
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('T07 switching panes keeps drafts per connection', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({});
    tester.view.physicalSize = const Size(420, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final a1 = TerminalSession.inMemory(
      host: 'a.example',
      username: 'root',
      hostId: 'host-a',
      onEnded: () {},
    );
    final b = TerminalSession.inMemory(
      host: 'b.example',
      username: 'root',
      hostId: 'host-b',
      onEnded: () {},
    );
    Widget panel(TerminalSession session) => MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 420,
          height: 720,
          child: AiAssistantPanel(session: session),
        ),
      ),
    );
    await tester.pumpWidget(panel(a1));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'A1-DRAFT');
    await tester.pump();
    await tester.pumpWidget(panel(b));
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      isEmpty,
    );
    await tester.enterText(find.byType(TextField), 'B-DRAFT');
    await tester.pump();
    await tester.pumpWidget(panel(a1));
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      'A1-DRAFT',
    );
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('T02 settings stay disabled until profiles finish loading', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({});
    tester.view.physicalSize = const Size(640, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final loaded = Completer<AiProfileSet>();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AiSettingsDialog(
            settings: const AiSettings(),
            loadProfiles: () => loaded.future,
          ),
        ),
      ),
    );
    await tester.pump();
    final save = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, '保存'),
    );
    expect(save.onPressed, isNull);
    loaded.complete(
      AiProfileSet(
        profiles: [
          AiProfile(
            id: 'one',
            name: '环境一',
            settings: const AiSettings(permission: AiPermission.readOnly),
          ),
        ],
        activeId: 'one',
      ),
    );
    await tester.pumpAndSettle();
    final saveReady = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, '保存'),
    );
    expect(saveReady.onPressed, isNotNull);
    expect(find.text('只读命令自动批准'), findsOneWidget);
  });
}

class _ScriptedAiService extends AiService {
  final Future<AiReply> Function(
    Future<String?> Function(String command)? runTool,
  )
  onAsk;
  _ScriptedAiService({
    required super.settings,
    required super.history,
    required this.onAsk,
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
    final reply = onAsk(runTool);
    if (request == null) return reply;
    return request.race(reply);
  }
}
