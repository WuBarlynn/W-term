import 'package:flutter_test/flutter_test.dart';
import 'package:wterm/app/command_completion.dart';
import 'package:wterm/app/command_history.dart';

void main() {
  historySuggestionTests();
  dynamicCompletionTests();
  test('subcommand suggestions filter by the token being typed', () {
    final suggestions = commandSuggestions('git ch');
    expect(suggestions.map((entry) => entry.value), [
      'checkout',
      'cherry-pick',
    ]);
    expect(suggestions.every((entry) => entry.group == 'git'), isTrue);
    expect(commandInsertionFor('git ch', suggestions.first), 'eckout ');
  });

  test('group suggestions need a separator when the command is complete', () {
    final suggestions = commandSuggestions('git');
    expect(suggestions, isNotEmpty);
    expect(commandInsertionFor('git', suggestions.first), ' add ');
    expect(commandInsertionFor('git ', suggestions.first), 'add ');
  });

  test('top-level command names complete by prefix', () {
    final suggestions = commandSuggestions('doc');
    expect(suggestions.first.value, 'docker');
    expect(suggestions.first.group, isEmpty);
    expect(commandInsertionFor('doc', suggestions.first), 'ker ');
  });

  test('second-level docker compose arguments are supported', () {
    expect(commandSuggestions('docker compose u').map((entry) => entry.value), [
      'up',
    ]);
    expect(commandSuggestions('docker compose ').first.value, 'up');
  });

  test('unrelated arguments do not produce plugin suggestions', () {
    expect(commandSuggestions('git add src/'), isEmpty);
    expect(commandSuggestions('echo hello'), isEmpty);
    expect(commandSuggestions(''), isEmpty);
  });

  test('input tracker handles editing and hides after cursor movement', () {
    final tracker = TerminalInputTracker();
    tracker.feed('git ');
    tracker.feed('sta');
    expect(tracker.current, 'git sta');
    tracker.feed('\x7f');
    expect(tracker.current, 'git st');
    tracker.feed('\x1b[D');
    expect(tracker.current, isEmpty);
    tracker.feed('x');
    expect(tracker.current, isEmpty);
    tracker.feed('\r');
    tracker.feed('ls');
    expect(tracker.current, 'ls');
  });

  test('input tracker clears on Ctrl+U and Ctrl+C', () {
    final tracker = TerminalInputTracker();
    tracker.feed('echo hello');
    tracker.feed('\x15');
    expect(tracker.current, isEmpty);
    tracker.feed('git status');
    tracker.feed('\x03');
    expect(tracker.current, isEmpty);
  });
}

String commandInsertionFor(String input, CommandCompletion completion) =>
    completionInsertion(input, completion);

void historySuggestionTests() {
  CommandHistoryEntry entry(
    String command, {
    String host = 'web.example',
    String user = 'alice',
    int minute = 0,
  }) => CommandHistoryEntry(
    command: command,
    host: host,
    username: user,
    at: DateTime(2026, 12, 9, 10, minute),
  );

  test('history suggestions filter host and user, newest first', () {
    final entries = [
      entry('git status', minute: 3),
      entry('git status', minute: 2),
      entry('git stash list', minute: 1),
      entry('git status', host: 'db.example', minute: 4),
      entry('git show HEAD', user: 'bob', minute: 5),
    ];
    final suggestions = historyCommandSuggestions(
      'git s',
      entries,
      host: 'web.example',
      username: 'alice',
    );
    expect(suggestions.map((entry) => entry.value), [
      'git status',
      'git stash list',
    ]);
    expect(suggestions.first.group, '历史');
    expect(commandInsertionFor('git s', suggestions.first), 'tatus');
    final longer = historyCommandSuggestions(
      'git st',
      entries,
      host: 'web.example',
      username: 'alice',
    );
    expect(commandInsertionFor('git st', longer.last), 'ash list');
    expect(suggestions.first.insertionText, isNot(contains('\n')));
  });

  test('sensitive history is excluded from suggestions', () {
    final entries = [
      entry('export API_TOKEN=abcd1234'),
      entry('curl -u alice:secret https://example.test'),
      entry('mysql --password=hunter2'),
      entry('echo -----BEGIN OPENSSH PRIVATE KEY-----'),
      entry('git status\nnpm publish'),
      entry('git status'),
    ];
    final suggestions = historyCommandSuggestions(
      'e',
      entries,
      host: 'web.example',
      username: 'alice',
    );
    expect(suggestions, isEmpty);
    expect(isSensitiveHistoryCommand('export API_TOKEN=abcd1234'), isTrue);
    expect(isSensitiveHistoryCommand('git status'), isFalse);
  });

  test('history suggestions dedupe and require a real prefix', () {
    final entries = [
      entry('docker ps', minute: 2),
      entry('docker ps', minute: 1),
      entry('docker images', minute: 0),
    ];
    final suggestions = historyCommandSuggestions(
      'docker p',
      entries,
      host: 'web.example',
      username: 'alice',
    );
    expect(suggestions.map((entry) => entry.value), ['docker ps']);
    expect(
      historyCommandSuggestions(
        'dock',
        entries,
        host: 'web.example',
        username: 'alice',
      ).length,
      2,
    );
    expect(
      historyCommandSuggestions(
        '',
        entries,
        host: 'web.example',
        username: 'alice',
      ),
      isEmpty,
    );
  });
}

void dynamicCompletionTests() {
  test('dynamic queries cover narrow git and docker arguments', () {
    final git = dynamicCompletionQuery('git checkout fea');
    expect(git, isNotNull);
    expect(git!.kind, 'git-branches');
    expect(git.prefix, 'fea');
    expect(git.command, contains('for-each-ref'));
    expect(dynamicCompletionQuery('git merge ')!.prefix, isEmpty);
    expect(dynamicCompletionQuery('git switch origin/'), isNotNull);
    expect(dynamicCompletionQuery('docker exec web'), isNotNull);
    expect(
      dynamicCompletionQuery('docker exec web')!.kind,
      'docker-containers',
    );
  });
  test('dynamic queries reject chains, flags and extra arguments', () {
    expect(dynamicCompletionQuery(''), isNull);
    expect(dynamicCompletionQuery('git checkout main\nrm -rf x'), isNull);
    expect(dynamicCompletionQuery('git checkout main; rm x'), isNull);
    expect(dynamicCompletionQuery('git checkout -b new'), isNull);
    expect(dynamicCompletionQuery('git checkout main extra'), isNull);
    expect(dynamicCompletionQuery('git checkout main '), isNull);
    expect(dynamicCompletionQuery('docker exec -it web'), isNull);
    expect(dynamicCompletionQuery('kubectl exec web'), isNull);
  });
  test('dynamic values are trimmed, deduplicated and prefix filtered', () {
    final values = dynamicCompletionValues(' main \nfeature/x\nmain\n\n');
    expect(values, ['main', 'feature/x']);
    final query = DynamicCompletionQuery('fixed', 'git-branches', 'fea');
    final suggestions = dynamicCommandSuggestions(query, values);
    expect(suggestions.map((entry) => entry.value), ['feature/x']);
    expect(suggestions.single.description, '远端分支');
    expect(suggestions.single.insertionText, isNull);
  });
  test('git queries use the reported directory with safe quoting', () {
    final query = dynamicCompletionQuery('git checkout ')!;
    expect(
      dynamicCompletionCommand(query, cwd: '/srv/my repo'),
      startsWith("git -C '/srv/my repo' for-each-ref"),
    );
    expect(
      dynamicCompletionCommand(query, cwd: "/srv/it's"),
      contains("'/srv/it'\\''s'"),
    );
    expect(dynamicCompletionCommand(query), isNull);
    expect(dynamicCompletionCommand(query, cwd: 'relative'), isNull);
    final docker = dynamicCompletionQuery('docker exec ')!;
    expect(dynamicCompletionCommand(docker), docker.command);
  });
}
