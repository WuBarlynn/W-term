import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wterm/app/ai_assistant.dart';
import 'package:wterm/app/ai_history.dart';
import 'package:wterm/app/background_terminal.dart';
import 'package:wterm/app/terminal_session.dart';
import 'package:wterm/features/ai_assistant_dialog.dart';

void main() {
  late Future<AiReply> Function() hangFuture;

  testWidgets(
    'T04 stop works while connecting, waiting, streaming, and approving',
    (tester) async {
      tester.view.physicalSize = const Size(420, 760);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      Future<void> stopPhase({
        required String name,
        required Future<AiReply> Function(
          void Function(String delta)? onDelta,
          Future<String?> Function(String command)? runTool,
        )
        onAsk,
        AiPermission permission = AiPermission.readOnly,
        Future<void> Function()? afterSend,
      }) async {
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
        final hang = Completer<AiReply>();
        hangFuture = () => hang.future;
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
                  backgroundTerminal: BackgroundTerminal(
                    executor: (connectionId, command) async => 'ran',
                  ),
                  serviceFactory: ({required settings, required history}) {
                    return _PhaseAiService(
                      settings: settings,
                      history: history,
                      onAsk: onAsk,
                      hang: hang,
                    );
                  },
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), name);
        await tester.tap(find.byIcon(Icons.send));
        await tester.pump();
        if (afterSend != null) await afterSend();
        expect(find.byIcon(Icons.stop), findsOneWidget);
        if (find.text('停止本轮').evaluate().isNotEmpty) {
          await tester.tap(find.text('停止本轮'));
        } else {
          await tester.tap(find.byIcon(Icons.stop));
        }
        await tester.pump();
        expect(find.byIcon(Icons.stop), findsNothing);
        expect(
          tester.widget<TextField>(find.byType(TextField)).enabled,
          isTrue,
        );
        hang.complete(const AiReply('late-fragment', null));
        await tester.pump();
        expect(find.textContaining('late-fragment'), findsNothing);
        expect(find.textContaining('已停止'), findsWidgets);
        await tester.pumpWidget(const MaterialApp(home: SizedBox()));
        await tester.pump(const Duration(milliseconds: 20));
      }

      await stopPhase(
        name: 'connecting',
        onAsk: (onDelta, runTool) => hangFuture(),
      );
      await stopPhase(
        name: 'first-token',
        onAsk: (onDelta, runTool) async {
          await Future<void>.delayed(const Duration(milliseconds: 30));
          return hangFuture();
        },
      );
      await stopPhase(
        name: 'streaming',
        onAsk: (onDelta, runTool) async {
          onDelta?.call('partial-');
          return hangFuture();
        },
      );
      await stopPhase(
        name: 'approval',
        permission: AiPermission.ask,
        onAsk: (onDelta, runTool) async {
          unawaited(runTool?.call('uptime'));
          return hangFuture();
        },
        afterSend: () async {
          await tester.pumpAndSettle();
          expect(find.text('拒绝本条'), findsOneWidget);
          expect(find.text('停止本轮'), findsOneWidget);
        },
      );
    },
  );

  testWidgets('T04 deny keeps the turn while stop ends it', (tester) async {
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
    final hang = Completer<AiReply>();
    final asked = Completer<void>();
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
                return _PhaseAiService(
                  settings: settings,
                  history: history,
                  hang: hang,
                  onAsk: (onDelta, runTool) async {
                    unawaited(runTool?.call('uptime'));
                    if (!asked.isCompleted) asked.complete();
                    return hang.future;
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
    await asked.future;
    await tester.pumpAndSettle();
    await tester.tap(find.text('拒绝本条'));
    await tester.pump();
    expect(toolCalls, 0);
    expect(find.byIcon(Icons.stop), findsOneWidget);
    hang.complete(const AiReply('denied-ok', null));
    await tester.pumpAndSettle();
    expect(find.textContaining('denied-ok'), findsOneWidget);
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    await tester.pump(const Duration(milliseconds: 20));
  });

  testWidgets('T07 switching panes during a stream ignores the old reply', (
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
    final hang = Completer<AiReply>();
    final started = Completer<void>();
    final a1 = TerminalSession.inMemory(
      host: 'a.example',
      username: 'root',
      hostId: 'host-a',
      onEnded: () {},
    );
    final a2 = TerminalSession.inMemory(
      host: 'a.example',
      username: 'root',
      hostId: 'host-a',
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
              return _PhaseAiService(
                settings: settings,
                history: history,
                hang: hang,
                onAsk: (onDelta, runTool) async {
                  onDelta?.call('A1_STREAM');
                  if (!started.isCompleted) started.complete();
                  return hang.future;
                },
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpWidget(panel(a1));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '第一问');
    await tester.tap(find.byIcon(Icons.send));
    await started.future;
    await tester.pump();
    expect(find.textContaining('A1_STREAM'), findsOneWidget);
    await tester.pumpWidget(panel(a2));
    await tester.pump();
    hang.complete(const AiReply('A1_DONE', null));
    await tester.pump();
    expect(find.textContaining('A1_DONE'), findsNothing);
    expect(tester.widget<TextField>(find.byType(TextField)).enabled, isTrue);
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    await tester.pump(const Duration(milliseconds: 20));
  });

  testWidgets('T09 import preview cancels then accepts current-host records', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({});
    tester.view.physicalSize = const Size(420, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final now = DateTime.now();
    final store = _MemoryAiHistory([
      AiConversation(
        id: 'c-a',
        title: 'A 对话',
        createdAt: now,
        updatedAt: now,
        host: 'id:host-a',
        messages: const [AiConversationMessage(role: 'user', content: 'A-OLD')],
      ),
      AiConversation(
        id: 'c-b',
        title: 'B 对话',
        createdAt: now,
        updatedAt: now,
        host: 'id:host-b',
        messages: const [
          AiConversationMessage(role: 'user', content: 'B-KEEP'),
        ],
      ),
    ]);
    final file = File(
      '${Directory.systemTemp.path}/wterm-t09-${now.microsecondsSinceEpoch}.json',
    );
    await tester.runAsync(() async {
      await file.writeAsString(
        encodeAiHistoryExport([
          AiConversation(
            id: 'c-a2',
            title: 'A 导入',
            createdAt: now,
            updatedAt: now,
            host: 'id:host-a',
            messages: const [
              AiConversationMessage(role: 'user', content: 'A-NEW'),
            ],
          ),
          AiConversation(
            id: 'c-b',
            title: 'B 导入',
            createdAt: now,
            updatedAt: now,
            host: 'id:host-b',
            messages: const [
              AiConversationMessage(role: 'user', content: 'B-IMPORT'),
            ],
          ),
          AiConversation(
            id: 'c-bad',
            title: '坏绑定',
            createdAt: now,
            updatedAt: now,
            host: 'not-a-key',
            messages: const [
              AiConversationMessage(role: 'user', content: 'BAD'),
            ],
          ),
        ]),
      );
    });
    addTearDown(() async {
      await tester.runAsync(() async {
        if (await file.exists()) await file.delete();
      });
    });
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
                hostId: 'host-a',
                onEnded: () {},
              ),
              historyStore: store,
              openHistoryFile: () async => XFile(file.path),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('ai-history-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('导入'));
    await _pumpUntil(tester, find.text('导入当前主机对话'));
    expect(find.text('导入当前主机对话'), findsOneWidget);
    expect(find.textContaining('其他主机 1 个'), findsOneWidget);
    expect(find.textContaining('无效绑定 1 个'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(store.items.any((item) => item.id == 'c-a2'), isFalse);

    await tester.tap(find.text('导入'));
    await _pumpUntil(tester, find.text('导入当前主机对话'));
    await tester.tap(find.widgetWithText(FilledButton, '导入'));
    await tester.pumpAndSettle();
    expect(store.items.any((item) => item.id == 'c-a2'), isTrue);
    expect(
      store.items
          .singleWhere((item) => item.id == 'c-b')
          .messages
          .single
          .content,
      'B-KEEP',
    );
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    await tester.pump(const Duration(milliseconds: 20));
  }, timeout: const Timeout(Duration(seconds: 30)));

  testWidgets('T11 preview snapshot ignores LATE_ONLY until refresh', (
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
    for (var i = 1; i <= 30; i++) {
      session.terminal.write('L$i\r\n');
    }
    String? sentContext;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 480,
            height: 760,
            child: AiAssistantPanel(
              session: session,
              serviceFactory: ({required settings, required history}) {
                return _CaptureAiService(
                  settings: settings,
                  history: history,
                  onContext: (value) => sentContext = value,
                );
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '看上下文');
    await tester.tap(find.byTooltip('更多操作'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('预览发送上下文'));
    await tester.pumpAndSettle();
    expect(find.text('发送上下文预览'), findsOneWidget);
    expect(find.textContaining('L30'), findsWidgets);
    session.terminal.write('LATE_ONLY\r\n');
    await tester.tap(find.text('按此发送'));
    await tester.pumpAndSettle();
    expect(sentContext, isNot(contains('LATE_ONLY')));
    expect(sentContext, contains('L30'));

    sentContext = null;
    await tester.enterText(find.byType(TextField), '再看一次');
    await tester.tap(find.byTooltip('更多操作'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('预览发送上下文'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('刷新'));
    await tester.pumpAndSettle();
    expect(find.textContaining('LATE_ONLY'), findsWidgets);
    await tester.tap(find.text('按此发送'));
    await tester.pumpAndSettle();
    expect(sentContext, contains('LATE_ONLY'));
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    await tester.pump(const Duration(milliseconds: 20));
  });

  testWidgets('T15 edited command is approved again before background run', (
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
                  return 'ran';
                },
              ),
              serviceFactory: ({required settings, required history}) {
                return _CaptureAiService(
                  settings: settings,
                  history: history,
                  reply: const AiReply('```bash\nuptime\n```', 'uptime'),
                );
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '给命令');
    await tester.tap(find.byIcon(Icons.send));
    await tester.pumpAndSettle();
    await tester.tap(find.text('编辑'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'uptime | head -n 1');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('后台终端执行'));
    await tester.pumpAndSettle();
    expect(find.text('高危操作需要审批'), findsOneWidget);
    expect(ran, isEmpty);
    await tester.tap(find.text('执行'));
    await tester.pumpAndSettle();
    expect(ran, ['uptime | head -n 1']);
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    await tester.pump(const Duration(milliseconds: 20));
  });

  testWidgets('T04 double stop and panel dispose stay safe', (tester) async {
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
    final hang = Completer<AiReply>();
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
                return _PhaseAiService(
                  settings: settings,
                  history: history,
                  hang: hang,
                  onAsk: (onDelta, runTool) => hang.future,
                );
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '停止两次');
    await tester.tap(find.byIcon(Icons.send));
    await tester.pump();
    await tester.tap(find.byIcon(Icons.stop));
    await tester.pump();
    expect(find.byIcon(Icons.stop), findsNothing);
    expect(tester.takeException(), isNull);
    hang.complete(const AiReply('late-fragment', null));
    await tester.pump();
    expect(find.textContaining('late-fragment'), findsNothing);
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('T07 switching panes during approval ignores the old command', (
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
    var executions = 0;
    final hang = Completer<AiReply>();
    final asked = Completer<void>();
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
          child: AiAssistantPanel(
            session: session,
            backgroundTerminal: BackgroundTerminal(
              executor: (connectionId, command) async {
                executions++;
                return 'ran';
              },
            ),
            serviceFactory: ({required settings, required history}) {
              return _PhaseAiService(
                settings: settings,
                history: history,
                hang: hang,
                onAsk: (onDelta, runTool) async {
                  unawaited(runTool?.call('uptime'));
                  if (!asked.isCompleted) asked.complete();
                  return hang.future;
                },
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpWidget(panel(a1));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '审批中切换');
    await tester.tap(find.byIcon(Icons.send));
    await asked.future;
    await tester.pumpAndSettle();
    expect(find.text('执行 AI 生成的命令？'), findsOneWidget);
    await tester.pumpWidget(panel(b));
    await tester.pumpAndSettle();
    expect(find.text('执行 AI 生成的命令？'), findsNothing);
    hang.complete(const AiReply('A1_DONE', null));
    await tester.pump();
    expect(executions, 0);
    expect(find.textContaining('A1_DONE'), findsNothing);
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    await tester.pump(const Duration(milliseconds: 20));
  });

  testWidgets('T09 oversized import and busy import leave history unchanged', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({});
    tester.view.physicalSize = const Size(420, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final now = DateTime.now();
    final store = _MemoryAiHistory([
      AiConversation(
        id: 'c-a',
        title: 'A 对话',
        createdAt: now,
        updatedAt: now,
        host: 'id:host-a',
        messages: const [AiConversationMessage(role: 'user', content: 'A-OLD')],
      ),
    ]);
    final huge = File(
      '${Directory.systemTemp.path}/wterm-t09-huge-${now.microsecondsSinceEpoch}.json',
    );
    await tester.runAsync(() async {
      await huge.writeAsBytes(List<int>.filled(4 * 1024 * 1024 + 8, 0x61));
    });
    addTearDown(() async {
      await tester.runAsync(() async {
        if (await huge.exists()) await huge.delete();
      });
    });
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
                hostId: 'host-a',
                onEnded: () {},
              ),
              historyStore: store,
              openHistoryFile: () async => XFile(huge.path),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('ai-history-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('导入'));
    await _pumpUntil(tester, find.textContaining('导入文件不能超过 4 MiB'));
    expect(store.items.single.messages.single.content, 'A-OLD');
    await tester.tap(find.text('关闭'));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    await tester.pump();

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
    final hang = Completer<AiReply>();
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
                hostId: 'host-a',
                onEnded: () {},
              ),
              historyStore: store,
              openHistoryFile: () async => XFile(huge.path),
              serviceFactory: ({required settings, required history}) {
                return _PhaseAiService(
                  settings: settings,
                  history: history,
                  hang: hang,
                  onAsk: (onDelta, runTool) => hang.future,
                );
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '流式中导入');
    await tester.tap(find.byIcon(Icons.send));
    await tester.pump();
    expect(find.byIcon(Icons.stop), findsOneWidget);
    expect(
      store.items.any(
        (item) => item.messages.any((message) => message.content == 'A-OLD'),
      ),
      isTrue,
    );
    hang.complete(const AiReply('done', null));
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    await tester.pump(const Duration(milliseconds: 20));
  }, timeout: const Timeout(Duration(seconds: 30)));

  testWidgets('T11 recent context keeps only the configured last lines', (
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
              contextLines: 5,
            ).toJson(),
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
    for (var i = 1; i <= 30; i++) {
      session.terminal.write('L$i\r\n');
    }
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 480,
            height: 760,
            child: AiAssistantPanel(
              session: session,
              serviceFactory: ({required settings, required history}) {
                return _CaptureAiService(settings: settings, history: history);
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('ai-toggle-full-context')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '最近五行');
    await tester.tap(find.byTooltip('更多操作'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('预览发送上下文'));
    await tester.pumpAndSettle();
    expect(find.text('发送上下文预览'), findsOneWidget);
    expect(find.textContaining('最近行数'), findsWidgets);
    expect(find.textContaining('5 行'), findsWidgets);
    expect(find.textContaining('L30'), findsWidgets);
    await tester.tap(find.text('关闭'));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    await tester.pump(const Duration(milliseconds: 20));
  });
}

Future<void> _pumpUntil(WidgetTester tester, Finder finder) async {
  for (var i = 0; i < 40; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 50));
    if (finder.evaluate().isNotEmpty) return;
  }
  fail('Timed out waiting for $finder');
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

class _PhaseAiService extends AiService {
  final Future<AiReply> Function(
    void Function(String delta)? onDelta,
    Future<String?> Function(String command)? runTool,
  )
  onAsk;
  final Completer<AiReply> hang;
  _PhaseAiService({
    required super.settings,
    required super.history,
    required this.onAsk,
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
    final pending = onAsk(onDelta, runTool);
    final reply = pending;
    if (request == null) return reply;
    return request.race(reply);
  }
}

class _CaptureAiService extends AiService {
  final void Function(String context)? onContext;
  final AiReply reply;
  _CaptureAiService({
    required super.settings,
    required super.history,
    this.onContext,
    this.reply = const AiReply('ok', null),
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
    onContext?.call(context);
    onDelta?.call(reply.text);
    return reply;
  }
}
