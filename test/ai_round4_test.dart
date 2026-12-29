import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wterm/app/ai_assistant.dart';
import 'package:wterm/app/ai_history.dart';
import 'package:wterm/app/ai_history_repository.dart';
import 'package:wterm/app/background_terminal.dart';
import 'package:wterm/app/terminal_session.dart';
import 'package:wterm/features/ai_assistant_dialog.dart';

class _MemoryHistory implements AiHistoryStorage {
  List<AiConversation> items;
  _MemoryHistory(this.items);

  @override
  Future<List<AiConversation>> readConversations() async =>
      List.unmodifiable(items);

  @override
  Future<void> writeConversations(List<AiConversation> conversations) async {
    items = List.of(conversations);
  }
}

class _CasHistory implements AiHistoryStorage, AiHistoryCasStorage {
  List<AiConversation> items;
  int writes = 0;
  bool conflictOnce = false;
  _CasHistory(this.items);

  @override
  Future<List<AiConversation>> readConversations() async =>
      List.unmodifiable(items);

  @override
  Future<void> writeConversations(List<AiConversation> conversations) async {
    writes++;
    items = List.of(conversations);
  }

  @override
  Future<String> conversationsFingerprint() async =>
      aiHistoryFingerprint(items);

  @override
  Future<bool> tryWriteConversations({
    required String expectedFingerprint,
    required List<AiConversation> conversations,
  }) async {
    if (conflictOnce) {
      conflictOnce = false;
      items = [...items, _conversation('c-other', 'id:b')];
      return false;
    }
    if (aiHistoryFingerprint(items) != expectedFingerprint) return false;
    await writeConversations(conversations);
    return true;
  }
}

AiConversation _conversation(String id, String host) => AiConversation(
  id: id,
  title: id,
  createdAt: DateTime.fromMillisecondsSinceEpoch(1),
  updatedAt: DateTime.fromMillisecondsSinceEpoch(2),
  host: host,
  messages: const [AiConversationMessage(role: 'user', content: 'q')],
);

void main() {
  test('T02 missing active profile is reported instead of silent fallback', () {
    const set = AiProfileSet(
      profiles: [AiProfile(id: 'one', name: '环境一', settings: AiSettings())],
      activeId: 'missing',
    );
    expect(set.activeMissing, isTrue);
    expect(set.active?.name, '环境一');
  });

  test('T11 user-attached file is redacted and kept with the snapshot', () {
    final snapshot = attachAiFileToSnapshot(
      buildAiContextSnapshot(
        lines: const [],
        mode: AiContextMode.none,
        contextLines: 0,
        connectionId: 'c1',
      ),
      fileName: 'notes.txt',
      fileText: 'password=FIXTURE_ONLY_42\nkeep-this',
    );
    expect(snapshot.attachedFileName, 'notes.txt');
    expect(snapshot.text, contains('用户附加文件 notes.txt'));
    expect(snapshot.text, contains('keep-this'));
    expect(snapshot.text, isNot(contains('FIXTURE_ONLY_42')));
    expect(
      () => prepareAiAttachedFile(name: 'bin', content: 'a\u0000b'),
      throwsStateError,
    );
  });

  test('T10 shared repository serializes two panels on one store', () async {
    final store = _MemoryHistory([_conversation('c-a', 'id:a')]);
    final first = sharedAiHistoryRepository(store);
    final second = sharedAiHistoryRepository(store);
    expect(identical(first, second), isTrue);
    await first.load();
    await Future.wait([
      first.upsert(_conversation('c-b', 'id:a')),
      second.upsert(_conversation('c-c', 'id:a')),
    ]);
    expect(
      store.items.map((item) => item.id),
      containsAll(['c-a', 'c-b', 'c-c']),
    );
  });

  test('T10 compare-and-swap retries after another window writes', () async {
    final store = _CasHistory([_conversation('c-a', 'id:a')])
      ..conflictOnce = true;
    final repo = AiHistoryRepository(store);
    await repo.load();
    await repo.upsert(_conversation('c-b', 'id:a'));
    expect(
      store.items.map((item) => item.id),
      containsAll(['c-a', 'c-b', 'c-other']),
    );
  });

  test('T16 unknown exit is not labeled successful', () {
    final entry =
        BackgroundCommandEntry(
            id: 'bg-1',
            connectionId: 'c1',
            command: 'uptime',
            source: 'AI',
            startedAt: DateTime.fromMillisecondsSinceEpoch(1),
          )
          ..unknownExit = true
          ..running = false;
    expect(entry.statusLabel, '已结束，退出状态未知');
    entry
      ..unknownExit = false
      ..exitCode = 0;
    expect(entry.statusLabel, '已结束 · 退出码 0');
  });

  testWidgets('T02 title shows the active environment and expands', (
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
    expect(find.byKey(const ValueKey('ai-title-meta')), findsOneWidget);
    expect(find.textContaining('默认环境'), findsOneWidget);
    expect(find.textContaining('每次询问'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('ai-title-meta')));
    await tester.pump();
    final title = tester.widget<Text>(
      find.descendant(
        of: find.byKey(const ValueKey('ai-title-meta')),
        matching: find.byType(Text),
      ),
    );
    expect(title.maxLines, 4);
    await tester.tap(find.byTooltip('更多操作'));
    await tester.pumpAndSettle();
    expect(find.text('附加本地文本文件'), findsOneWidget);
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('T13 settings expose a connection probe', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: AiSettingsDialog(settings: AiSettings())),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ai-test-connection')), findsOneWidget);
    expect(find.text('测试连接'), findsOneWidget);
  });
}
