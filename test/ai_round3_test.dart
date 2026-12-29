import 'package:flutter_test/flutter_test.dart';
import 'package:wterm/app/ai_assistant.dart';
import 'package:wterm/app/ai_history.dart';
import 'package:wterm/app/ai_history_repository.dart';

class _MemoryHistory implements AiHistoryStorage {
  List<AiConversation> items;
  bool failRead = false;
  bool failWrite = false;
  _MemoryHistory(this.items);

  @override
  Future<List<AiConversation>> readConversations() async {
    if (failRead) throw StateError('read failed');
    return List.unmodifiable(items);
  }

  @override
  Future<void> writeConversations(List<AiConversation> conversations) async {
    if (failWrite) throw StateError('write failed');
    items = List.of(conversations);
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
  test(
    'T10 repository serializes writes and refuses overwrite after read failure',
    () async {
      final store = _MemoryHistory([_conversation('c-a', 'id:a')]);
      final repo = AiHistoryRepository(store);
      await repo.load();
      await repo.upsert(_conversation('c-b', 'id:a'));
      expect(store.items.map((item) => item.id), containsAll(['c-a', 'c-b']));
      await repo.delete('c-b');
      expect(store.items.map((item) => item.id), ['c-a']);
      store.failRead = true;
      await expectLater(repo.load(), throwsStateError);
      await expectLater(
        repo.upsert(_conversation('c-c', 'id:a')),
        throwsStateError,
      );
      expect(store.items.any((item) => item.id == 'c-c'), isFalse);
    },
  );

  test('T09 merge does not overwrite another host with the same id', () {
    final local = _conversation('same', 'id:a');
    final imported = AiConversation(
      id: 'same',
      title: 'other',
      createdAt: DateTime.fromMillisecondsSinceEpoch(1),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(9),
      host: 'id:b',
      messages: const [AiConversationMessage(role: 'user', content: 'other')],
    );
    final merged = mergeAiConversations([local], [imported]);
    expect(merged.single.host, 'id:a');
  });

  test('T14 incomplete tool frames are not executable', () {
    final accumulator = AiStreamAccumulator();
    accumulator.addEvent({
      'choices': [
        {
          'delta': {
            'tool_calls': [
              {
                'index': 0,
                'function': {
                  'name': 'run_command',
                  'arguments': '{"command":"uptime"}',
                },
              },
            ],
          },
        },
      ],
    });
    expect(accumulator.toolsExecutable, isFalse);
    accumulator.sawDone = true;
    expect(accumulator.toolsExecutable, isFalse);
    accumulator.toolCalls.single.id = 'call-1';
    expect(accumulator.complete, isTrue);
    expect(accumulator.toolsExecutable, isTrue);
  });

  test('T15 extracts every fenced command instead of only the first', () {
    expect(
      extractAiCommands('先看\n```bash\nuptime\n```\n再看\n```bash\ndf -h /\n```'),
      ['uptime', 'df -h /'],
    );
  });

  test('T11 selection context uses only the provided selection lines', () {
    final snapshot = buildAiContextSnapshot(
      lines: const ['SELECTED_ONLY'],
      mode: AiContextMode.selection,
      contextLines: 5,
      connectionId: 'c1',
    );
    expect(snapshot.text, 'SELECTED_ONLY');
    expect(snapshot.mode, AiContextMode.selection);
  });

  test(
    'T09 import plan separates current host, unbound, other and invalid',
    () {
      final now = DateTime.fromMillisecondsSinceEpoch(1700000000000);
      AiConversation item(String id, String host) => AiConversation(
        id: id,
        title: id,
        createdAt: now,
        updatedAt: now,
        messages: const [AiConversationMessage(role: 'user', content: 'q')],
        host: host,
      );
      final plan = planAiHistoryImport(
        imported: [
          item('a1', 'id:host-a'),
          item('b1', 'id:host-b'),
          item('u1', ''),
          item('bad', 'not-a-key'),
        ],
        existing: [item('a1', 'id:host-a')],
        currentHost: 'id:host-a',
      );
      expect(plan.matched.map((item) => item.id), ['a1']);
      expect(plan.otherHost.map((item) => item.id), ['b1']);
      expect(plan.unbound.map((item) => item.id), ['u1']);
      expect(plan.invalid.map((item) => item.id), ['bad']);
      expect(plan.conflicts, 1);
    },
  );

  test('T13 401 and 429 stay short and do not include response bodies', () {
    expect(aiHttpStatusMessage(401), contains('API Key'));
    expect(aiHttpStatusMessage(429), contains('稍后再试'));
    expect(aiHttpStatusMessage(500), 'AI 接口返回 500');
  });
}
