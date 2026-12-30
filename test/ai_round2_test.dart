import 'package:flutter_test/flutter_test.dart';
import 'package:wterm/app/ai_assistant.dart';

void main() {
  test('T08 follow-up request ends with the current question', () {
    final messages = buildAiChatMessages(
      systemPrompt: 'sys',
      question: 'Q2',
      context: 'term',
      history: const [
        AiHistoryEntry('user', 'Q1'),
        AiHistoryEntry('assistant', 'A1'),
      ],
    );
    expect(messages.map((item) => item['role']).toList(), [
      'system',
      'user',
      'assistant',
      'user',
    ]);
    expect(messages.last['content'], contains('Q2'));
    expect(
      messages.where((item) => '${item['content']}'.contains('Q2')),
      hasLength(1),
    );
  });

  test('T11 recent context uses a positive line count', () {
    final lines = [for (var i = 1; i <= 30; i++) 'L$i'];
    final recent = buildAiContextSnapshot(
      lines: lines,
      mode: AiContextMode.recent,
      contextLines: 5,
      connectionId: 'c1',
    );
    expect(recent.text, contains('L26'));
    expect(recent.text, isNot(contains('L1\n')));
    final none = buildAiContextSnapshot(
      lines: lines,
      mode: AiContextMode.none,
      contextLines: 5,
      connectionId: 'c1',
    );
    expect(none.text, isEmpty);
  });

  test('T12 secrets are redacted before tool output is truncated', () {
    final secret = 'password=FIXTURE_ONLY_42';
    final output = '${'x' * 7990}$secret-tail';
    final redacted = redactAiSensitive(output);
    expect(redacted, isNot(contains('FIXTURE_ONLY_42')));
    final prepared = prepareAiOutboundText(output, maxChars: 8000);
    expect(prepared, isNot(contains('FIXTURE_ONLY_42')));
    expect(prepared.length, lessThanOrEqualTo(8000));
  });

  test(
    'T08 history budget drops oldest turns and keeps the latest question',
    () {
      final messages = buildAiChatMessages(
        systemPrompt: 'sys',
        question: 'latest',
        context: '',
        history: [
          AiHistoryEntry('user', 'old-${'a' * 40}'),
          AiHistoryEntry('assistant', 'mid-${'b' * 40}'),
          AiHistoryEntry('user', 'keep-me'),
        ],
        historyBudget: 20,
      );
      final contents = messages.map((item) => '${item['content']}').join('\n');
      expect(contents, contains('keep-me'));
      expect(contents, contains('latest'));
      expect(contents, isNot(contains('old-')));
    },
  );
}
