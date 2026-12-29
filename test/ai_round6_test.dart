import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wterm/app/ai_assistant.dart';
import 'package:wterm/app/background_terminal.dart';
import 'package:wterm/app/sync_automation.dart';
import 'package:wterm/app/terminal_session.dart';
import 'package:wterm/features/ai_assistant_dialog.dart';
import 'package:wterm/features/background_terminal_panel.dart';
import 'package:wterm/features/tmux_dialog.dart';

void main() {
  testWidgets('T04 stop during approval closes the dialog and restores input', (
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
    final asked = Completer<void>();
    final hang = Completer<AiReply>();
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
    await tester.pump();
    await asked.future;
    await tester.pumpAndSettle();
    expect(find.text('执行 AI 生成的命令？'), findsOneWidget);
    await tester.tap(find.text('停止本轮'));
    await tester.pumpAndSettle();
    expect(find.text('执行 AI 生成的命令？'), findsNothing);
    expect(toolCalls, 0);
    expect(tester.widget<TextField>(find.byType(TextField)).enabled, isTrue);
    hang.complete(const AiReply('should-not-land', null));
    await tester.pump();
    expect(find.textContaining('should-not-land'), findsNothing);
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('T06 hanging manual background does not lock chat input', (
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
    final hang = Completer<String>();
    final background = BackgroundTerminal(
      executor: (connectionId, command) => hang.future,
    );
    final session = TerminalSession.inMemory(
      host: 'a.example',
      username: 'root',
      hostId: 'a',
      onEnded: () {},
    );
    var asks = 0;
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
                    asks++;
                    if (asks == 1) {
                      return const AiReply('```bash\nuptime\n```', 'uptime');
                    }
                    return const AiReply('第二问完成', null);
                  },
                );
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '给一条命令');
    await tester.tap(find.byIcon(Icons.send));
    await tester.pumpAndSettle();
    await tester.tap(find.text('后台终端执行'));
    await tester.pump();
    expect(find.textContaining('手动后台执行中'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '只问不执行');
    await tester.tap(find.byIcon(Icons.send));
    await tester.pumpAndSettle();
    expect(find.textContaining('第二问完成'), findsOneWidget);
    hang.complete('late');
    await tester.pump();
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets(
    'T18 tmux and background drafts stay with the original connection',
    (tester) async {
      final first = Completer<String>();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 360,
              height: 600,
              child: TmuxDialog(
                connectionId: 'c1',
                title: 'a',
                embedded: true,
                executor: (connectionId, command) => first.future,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 360,
              height: 600,
              child: TmuxDialog(
                connectionId: 'c2',
                title: 'b',
                embedded: true,
                executor: (connectionId, command) async => 'only-b\t1\t0\n',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      first.complete('only-a\t1\t0\n');
      await tester.pump();
      expect(find.text('only-a'), findsNothing);
      expect(find.text('only-b'), findsOneWidget);

      final terminal = BackgroundTerminal(
        executor: (connectionId, command) async => 'ok',
      );
      Widget panel(String id) => MaterialApp(
        home: Scaffold(
          body: BackgroundTerminalPanel(connectionId: id, terminal: terminal),
        ),
      );
      await tester.pumpWidget(panel('c1'));
      await tester.pump();
      await tester.enterText(find.byType(TextField), 'draft-a');
      await tester.pumpWidget(panel('c2'));
      await tester.pump();
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        isEmpty,
      );
      await tester.pumpWidget(panel('c1'));
      await tester.pump();
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'draft-a',
      );
    },
  );

  test(
    'T19 close failure and rapid toggles keep disk and memory aligned',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'wterm-autosync-',
      );
      final file = File('${directory.path}/sync.json');
      try {
        var failNext = false;
        final settings = SyncAutomation(
          file: () async {
            if (failNext) {
              failNext = false;
              throw const FileSystemException('denied');
            }
            return file;
          },
        );
        await settings.setEnabled(true);
        failNext = true;
        await expectLater(
          settings.setEnabled(false),
          throwsA(isA<FileSystemException>()),
        );
        expect(settings.enabled, isTrue);
        final restored = SyncAutomation(file: () async => file);
        await restored.load();
        expect(restored.enabled, isTrue);

        await Future.wait([
          settings.setEnabled(false),
          settings.setEnabled(true),
          settings.setEnabled(false),
        ]);
        expect(settings.enabled, isFalse);
        await restored.load();
        expect(restored.enabled, isFalse);
      } finally {
        await directory.delete(recursive: true);
      }
    },
  );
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
