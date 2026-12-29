import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wterm/app/ai_assistant.dart';
import 'package:wterm/app/ai_history.dart';
import 'package:wterm/app/background_terminal.dart';
import 'package:wterm/app/terminal_session.dart';
import 'package:wterm/features/ai_assistant_dialog.dart';

void main() {
  testWidgets('T03 two read-only tools run without an approval dialog', (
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
    final ran = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 420,
            height: 720,
            child: AiAssistantPanel(
              session: TerminalSession.inMemory(
                host: 'a.example',
                username: 'root',
                hostId: 'a',
                onEnded: () {},
              ),
              backgroundTerminal: BackgroundTerminal(
                executor: (connectionId, command) async {
                  ran.add(command);
                  return 'ran $command';
                },
              ),
              serviceFactory: ({required settings, required history}) {
                return _TwoToolAiService(settings: settings, history: history);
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
    expect(find.text('执行 AI 生成的命令？'), findsNothing);
    expect(ran, ['uptime', 'whoami']);
    expect(find.textContaining('两项诊断完成'), findsOneWidget);
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    await tester.pump(const Duration(milliseconds: 20));
  });

  testWidgets('T03 rejecting a command does not reopen the same approval', (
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
              permission: AiPermission.ask,
            ).toJson(),
          },
        ],
      }),
    });
    tester.view.physicalSize = const Size(420, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var toolCalls = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 420,
            height: 720,
            child: AiAssistantPanel(
              session: TerminalSession.inMemory(
                host: 'a.example',
                username: 'root',
                hostId: 'a',
                onEnded: () {},
              ),
              backgroundTerminal: BackgroundTerminal(
                executor: (connectionId, command) async {
                  toolCalls++;
                  return 'ran';
                },
              ),
              serviceFactory: ({required settings, required history}) {
                return _RepeatToolAiService(
                  settings: settings,
                  history: history,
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
    expect(find.text('执行 AI 生成的命令？'), findsOneWidget);
    await tester.tap(find.text('拒绝本条'));
    await tester.pumpAndSettle();
    expect(find.text('执行 AI 生成的命令？'), findsNothing);
    expect(toolCalls, 0);
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    await tester.pump(const Duration(milliseconds: 20));
  });

  testWidgets('T04 reopened history keeps the stop mark without a fake reply', (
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
            'settings': const AiSettings(apiKey: 'fixture').toJson(),
          },
        ],
      }),
    });
    tester.view.physicalSize = const Size(420, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final store = _MemoryAiHistory([]);
    final hang = Completer<AiReply>();
    Widget panel() => MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 420,
          height: 720,
          child: AiAssistantPanel(
            session: TerminalSession.inMemory(
              host: 'a.example',
              username: 'root',
              hostId: 'a',
              onEnded: () {},
            ),
            historyStore: store,
            serviceFactory: ({required settings, required history}) {
              return _HangAiService(
                settings: settings,
                history: history,
                hang: hang,
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpWidget(panel());
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '先停再看历史');
    await tester.tap(find.byIcon(Icons.send));
    await tester.pump();
    await tester.tap(find.byIcon(Icons.stop));
    await tester.pumpAndSettle();
    hang.complete(const AiReply('fake-success', null));
    await tester.pump();
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    await tester.pump();
    await tester.pumpWidget(panel());
    await tester.pumpAndSettle();
    expect(find.textContaining('已停止'), findsWidgets);
    expect(find.textContaining('fake-success'), findsNothing);
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    await tester.pump(const Duration(milliseconds: 20));
  });

  testWidgets('T05 stop then a second question ignores the late first tool', (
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
    final toolHang = Completer<String>();
    final r2Hang = Completer<AiReply>();
    final toolStarted = Completer<void>();
    var toolCalls = 0;
    var asks = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 420,
            height: 720,
            child: AiAssistantPanel(
              session: TerminalSession.inMemory(
                host: 'a.example',
                username: 'root',
                hostId: 'a',
                onEnded: () {},
              ),
              backgroundTerminal: BackgroundTerminal(
                executor: (connectionId, command) {
                  toolCalls++;
                  if (!toolStarted.isCompleted) toolStarted.complete();
                  return toolHang.future;
                },
              ),
              serviceFactory: ({required settings, required history}) {
                return _ScriptedAiService(
                  settings: settings,
                  history: history,
                  onAsk: (runTool) async {
                    asks++;
                    if (asks == 1) {
                      unawaited(runTool?.call('uptime'));
                      if (!toolStarted.isCompleted) {
                        await toolStarted.future;
                      }
                      await toolHang.future;
                      await runTool?.call('whoami');
                      return const AiReply('r1-done', null);
                    }
                    return r2Hang.future;
                  },
                );
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'R1');
    await tester.tap(find.byIcon(Icons.send));
    await tester.pump();
    await toolStarted.future;
    await tester.pump();
    expect(toolCalls, 1);
    await tester.tap(find.byIcon(Icons.stop));
    await tester.pump();
    expect(tester.widget<TextField>(find.byType(TextField)).enabled, isTrue);
    await tester.enterText(find.byType(TextField), 'R2');
    await tester.tap(find.byIcon(Icons.send));
    await tester.pump();
    expect(find.byIcon(Icons.stop), findsOneWidget);
    toolHang.complete('late-r1');
    await tester.pump();
    expect(toolCalls, 1);
    expect(find.textContaining('late-r1'), findsNothing);
    expect(find.byIcon(Icons.stop), findsOneWidget);
    r2Hang.complete(const AiReply('R2-OK', null));
    await tester.pumpAndSettle();
    expect(find.textContaining('R2-OK'), findsOneWidget);
    expect(find.textContaining('r1-done'), findsNothing);
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    await tester.pump(const Duration(milliseconds: 20));
  });

  testWidgets('T07 ended session does not claim a command was sent', (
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
              permission: AiPermission.full,
            ).toJson(),
          },
        ],
      }),
    });
    tester.view.physicalSize = const Size(420, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final live = TerminalSession.inMemory(
      host: 'a.example',
      username: 'root',
      hostId: 'a',
      onEnded: () {},
    );
    final ended = TerminalSession.offline(
      host: 'a.example',
      username: 'root',
      hostId: 'a',
      onEnded: () {},
    );
    Widget panel(TerminalSession session) => MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 420,
          height: 720,
          child: AiAssistantPanel(
            session: session,
            serviceFactory: ({required settings, required history}) {
              return _FixedAiService(
                settings: settings,
                history: history,
                reply: const AiReply('```bash\nuptime\n```', 'uptime'),
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpWidget(panel(live));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '给命令');
    await tester.tap(find.byIcon(Icons.send));
    await tester.pumpAndSettle();
    expect(find.text('在当前终端执行'), findsOneWidget);
    await tester.pumpWidget(panel(ended));
    await tester.pumpAndSettle();
    if (find.text('在当前终端执行').evaluate().isNotEmpty) {
      await tester.tap(find.text('在当前终端执行'));
      await tester.pumpAndSettle();
    }
    expect(find.text('命令已提交到当前终端'), findsNothing);
    expect(find.textContaining('已发送'), findsNothing);
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    await tester.pump(const Duration(milliseconds: 20));
  });

  testWidgets('T11 none context does not include terminal output', (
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
            'settings': const AiSettings(apiKey: 'fixture').toJson(),
          },
        ],
      }),
    });
    tester.view.physicalSize = const Size(480, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final session = TerminalSession.inMemory(
      host: 'a.example',
      username: 'root',
      hostId: 'a',
      onEnded: () {},
    );
    session.terminal.write('SECRET_TERM\r\n');
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 480,
            height: 760,
            child: AiAssistantPanel(
              session: session,
              serviceFactory: ({required settings, required history}) {
                return _FixedAiService(
                  settings: settings,
                  history: history,
                  reply: const AiReply('ok', null),
                );
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('ai-toggle-full-context')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('ai-toggle-full-context')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('ai-toggle-full-context')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '不带终端');
    await tester.tap(find.byTooltip('更多操作'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('预览发送上下文'));
    await tester.pumpAndSettle();
    expect(find.text('发送上下文预览'), findsOneWidget);
    expect(find.textContaining('不附带'), findsWidgets);
    expect(find.textContaining('SECRET_TERM'), findsNothing);
    await tester.tap(find.text('关闭'));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    await tester.pump(const Duration(milliseconds: 20));
  });

  testWidgets('T17 Shift+Enter inserts a newline instead of sending', (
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
            'settings': const AiSettings(apiKey: 'fixture').toJson(),
          },
        ],
      }),
    });
    tester.view.physicalSize = const Size(420, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var asks = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 420,
            height: 720,
            child: AiAssistantPanel(
              session: TerminalSession.inMemory(
                host: 'a.example',
                username: 'root',
                hostId: 'a',
                onEnded: () {},
              ),
              serviceFactory: ({required settings, required history}) {
                return _FixedAiService(
                  settings: settings,
                  history: history,
                  reply: const AiReply('should-not-send', null),
                  onAsk: () => asks++,
                );
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(TextField));
    await tester.enterText(find.byType(TextField), '第一行');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expect(asks, 0);
    expect(find.byIcon(Icons.send), findsOneWidget);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      '第一行\n',
    );
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    await tester.pump(const Duration(milliseconds: 20));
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

class _FixedAiService extends AiService {
  final AiReply reply;
  final VoidCallback? onAsk;
  _FixedAiService({
    required super.settings,
    required super.history,
    required this.reply,
    this.onAsk,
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
    onAsk?.call();
    onDelta?.call(reply.text);
    return reply;
  }
}

class _HangAiService extends AiService {
  final Completer<AiReply> hang;
  _HangAiService({
    required super.settings,
    required super.history,
    required this.hang,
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
    if (request == null) return hang.future;
    return request.race(hang.future);
  }
}

class _TwoToolAiService extends AiService {
  _TwoToolAiService({required super.settings, required super.history});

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
    await runTool?.call('uptime');
    await runTool?.call('whoami');
    onDelta?.call('两项诊断完成');
    return const AiReply('两项诊断完成', null);
  }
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

class _RepeatToolAiService extends AiService {
  _RepeatToolAiService({required super.settings, required super.history});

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
    await runTool?.call('uptime');
    await runTool?.call('uptime');
    return const AiReply('已处理', null);
  }
}
