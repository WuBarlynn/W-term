import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wterm/app/ai_history.dart';
import 'package:wterm/app/background_terminal.dart';
import 'package:wterm/app/terminal_session.dart';
import 'package:wterm/features/ai_assistant_dialog.dart';

void main() {
  testWidgets(
    'AI sidebar panel fits and exposes full context/background tools',
    (tester) async {
      FlutterSecureStorage.setMockInitialValues({});
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final session = TerminalSession.offline(
        host: 'example.com',
        username: 'alice',
        onEnded: () {},
      );
      final background = BackgroundTerminal(
        executor: (connectionId, command) async => 'ok',
      );
      var openedBackground = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 360,
              height: 600,
              child: AiAssistantPanel(
                session: session,
                backgroundTerminal: background,
                onOpenBackground: () => openedBackground++,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('ai-assistant-panel')), findsOneWidget);
      expect(find.text('AI 助手'), findsOneWidget);
      expect(find.byTooltip('AI 设置'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('ai-toggle-full-context')),
        findsOneWidget,
      );
      await tester.tap(find.byTooltip('更多操作'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('打开后台终端'));
      await tester.pumpAndSettle();
      expect(openedBackground, 1);
      await tester.tap(find.byKey(const ValueKey('ai-toggle-full-context')));
      await tester.pump();
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const MaterialApp(home: SizedBox()));
      await tester.pump(const Duration(seconds: 1));
    },
  );

  testWidgets('AI input sends on Enter instead of inserting a newline', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({});
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final session = TerminalSession.offline(
      host: 'example.com',
      username: 'alice',
      onEnded: () {},
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 360,
            height: 600,
            child: AiAssistantPanel(session: session),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final field = find.byType(TextField);
    await tester.tap(field);
    await tester.enterText(field, '查看状态');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text('AI 助手设置'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('AI panel renders Markdown and persists conversation history', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({});
    tester.view.physicalSize = const Size(420, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final now = DateTime.now();
    final store = _MemoryAiHistory([
      AiConversation(
        id: 'c-1',
        title: '排查状态',
        createdAt: now.subtract(const Duration(minutes: 2)),
        updatedAt: now.subtract(const Duration(minutes: 1)),
        messages: const [
          AiConversationMessage(role: 'user', content: '检查状态'),
          AiConversationMessage(
            role: 'assistant',
            content: '**运行正常**\n\n- CPU 正常',
            command: 'uptime',
          ),
        ],
      ),
    ]);
    final session = TerminalSession.offline(
      host: 'example.com',
      username: 'alice',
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
    expect(find.byType(MarkdownBody), findsOneWidget);
    expect(find.text('uptime'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('ai-history-button')));
    await tester.pumpAndSettle();
    expect(find.text('历史对话'), findsOneWidget);
    expect(find.text('排查状态'), findsOneWidget);
    expect(find.textContaining('2 条消息'), findsOneWidget);
    await tester.tap(find.text('关闭'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('ai-new-chat')));
    await tester.pumpAndSettle();
    expect(find.text('暂无对话'), findsOneWidget);
    expect(store.items, hasLength(1));
    await tester.tap(find.byKey(const ValueKey('ai-history-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('ai-history-c-1')));
    await tester.pumpAndSettle();
    expect(find.byType(MarkdownBody), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('ai-history-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('删除对话'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();
    expect(store.items, isEmpty);
    expect(find.text('暂无历史对话'), findsOneWidget);
    await tester.tap(find.text('关闭'));
    await tester.pumpAndSettle();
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
