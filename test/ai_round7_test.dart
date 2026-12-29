import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wterm/app/ai_assistant.dart';
import 'package:wterm/app/ai_history.dart';
import 'package:wterm/app/background_terminal.dart';
import 'package:wterm/app/terminal_session.dart';
import 'package:wterm/features/ai_assistant_dialog.dart';

void main() {
  test('T09 default export JSON omits another host marker', () {
    final now = DateTime.fromMillisecondsSinceEpoch(1700000000000);
    final exported = encodeAiHistoryExport([
      AiConversation(
        id: 'c-a',
        title: 'A',
        createdAt: now,
        updatedAt: now,
        host: 'id:host-a',
        messages: const [
          AiConversationMessage(role: 'user', content: 'A-ONLY'),
        ],
      ),
    ]);
    expect(exported, contains('A-ONLY'));
    expect(exported, isNot(contains('B-ONLY')));
    expect(exported, isNot(contains('id:host-b')));
  });

  test('T10 201 messages keep the latest 200 and clip multibyte text', () {
    final now = DateTime.fromMillisecondsSinceEpoch(1700000000000);
    final conversation = AiConversation(
      id: 'c-long',
      title: 'long',
      createdAt: now,
      updatedAt: now,
      messages: [
        for (var i = 0; i < 201; i++)
          AiConversationMessage(role: 'user', content: 'm$i'),
      ],
    );
    final normalized = normalizeAiConversations([conversation]).single;
    expect(normalized.messages, hasLength(200));
    expect(normalized.messages.first.content, 'm1');
    expect(normalized.messages.last.content, 'm200');

    final emoji = '你' * 20;
    final huge = AiConversation(
      id: 'c-utf8',
      title: 'utf8',
      createdAt: now,
      updatedAt: now,
      messages: [
        AiConversationMessage(
          role: 'assistant',
          content: '$emoji${'x' * (aiHistoryMaxBytes)}',
        ),
      ],
    );
    final clipped = normalizeAiConversations([huge]).single.messages.single;
    expect(utf8.decode(utf8.encode(clipped.content)), clipped.content);
  });

  testWidgets('T03 fenced command suggestions do not auto execute', (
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
    var toolCalls = 0;
    final background = BackgroundTerminal(
      executor: (connectionId, command) async {
        toolCalls++;
        return 'ran';
      },
    );
    final session = TerminalSession.inMemory(
      host: 'a.example',
      username: 'root',
      hostId: 'a',
      onEnded: () {},
    );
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
                  reply: const AiReply('是否继续\n```bash\nuptime\n```', 'uptime'),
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
    await tester.pumpAndSettle();
    expect(find.textContaining('是否继续'), findsOneWidget);
    expect(find.text('uptime'), findsWidgets);
    expect(find.text('在当前终端执行'), findsOneWidget);
    expect(toolCalls, 0);
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('T17 long history keeps the latest message reachable', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({});
    tester.view.physicalSize = const Size(420, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final now = DateTime.now();
    final store = _MemoryAiHistory([
      AiConversation(
        id: 'c-long',
        title: '长对话',
        createdAt: now,
        updatedAt: now,
        host: 'id:a',
        messages: [
          for (var i = 0; i < 200; i++)
            AiConversationMessage(
              role: i.isEven ? 'user' : 'assistant',
              content: 'MSG-$i',
            ),
        ],
      ),
    ]);
    final session = TerminalSession.inMemory(
      host: 'a.example',
      username: 'root',
      hostId: 'a',
      onEnded: () {},
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 420,
            height: 720,
            child: AiAssistantPanel(session: session, historyStore: store),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('暂无对话'), findsNothing);
    await tester.scrollUntilVisible(
      find.text('MSG-199'),
      400,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('MSG-199'), findsOneWidget);
    expect(find.byType(ListView), findsWidgets);
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    await tester.pump(const Duration(seconds: 1));
  });
}

class _MemoryAiHistory implements AiHistoryStorage {
  List<AiConversation> items;
  _MemoryAiHistory(this.items);

  @override
  Future<List<AiConversation>> readConversations() async =>
      List.unmodifiable(items);

  @override
  Future<void> writeConversations(List<AiConversation> conversations) async {
    items = normalizeAiConversations(conversations);
  }
}

class _ScriptedAiService extends AiService {
  final AiReply reply;
  _ScriptedAiService({
    required super.settings,
    required super.history,
    required this.reply,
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
    onDelta?.call(reply.text);
    return reply;
  }
}
