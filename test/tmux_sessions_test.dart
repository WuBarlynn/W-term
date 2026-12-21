import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wterm/features/tmux_dialog.dart';

void main() {
  test('tmux session output parses tabs and ignores connection errors', () {
    final sessions = parseTmuxSessions(
      'work\t2\t1\nlogs\t1\t0\n\nno server running on /tmp/tmux-501/default\n',
    );
    expect(sessions, hasLength(2));
    expect(sessions.first.$1, 'work');
    expect(sessions.first.$2, 2);
    expect(sessions.first.$3, isTrue);
    expect(sessions.last.$1, 'logs');
    expect(sessions.last.$3, isFalse);
    expect(
      parseTmuxSessions('no server running on /tmp/tmux-501/default'),
      isEmpty,
    );
    expect(parseTmuxSessions(r'alpha\t3\t1'), [('alpha', 3, true)]);
  });

  testWidgets('embedded tmux panel lists sessions and refreshes after create', (
    tester,
  ) async {
    final sessions = ['work'];
    final commands = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 360,
            height: 600,
            child: TmuxDialog(
              connectionId: 'c1',
              title: 'host',
              embedded: true,
              executor: (connectionId, command) async {
                commands.add(command);
                if (command.startsWith('tmux list-sessions')) {
                  return sessions.map((name) => '$name\t2\t0').join('\n');
                }
                if (command.startsWith('tmux new-session')) {
                  sessions.add('new');
                  return '';
                }
                return '';
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('tmux-panel')), findsOneWidget);
    expect(find.text('work'), findsOneWidget);
    expect(find.text('2 个窗口'), findsOneWidget);
    expect(find.text('每 5 秒刷新'), findsOneWidget);
    await tester.tap(find.text('新建'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'new');
    await tester.tap(find.text('创建'));
    await tester.pumpAndSettle();
    expect(find.text('new'), findsOneWidget);
    expect(commands.any((command) => command.contains('new-session')), isTrue);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}
