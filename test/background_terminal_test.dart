import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wterm/app/background_terminal.dart';
import 'package:wterm/features/background_terminal_panel.dart';

void main() {
  test('background terminal records AI and manual command output', () async {
    final calls = <String>[];
    final terminal = BackgroundTerminal(
      executor: (connectionId, command) async {
        calls.add('$connectionId:$command');
        if (command == 'fail') throw StateError('remote failed');
        return 'output of $command';
      },
    );
    expect(terminal.entriesFor('c1'), isEmpty);

    final output = await terminal.run('c1', 'uptime', source: 'AI');
    expect(output, 'output of uptime');
    expect(terminal.countFor('c1'), 1);
    expect(terminal.unreadFor('c1'), 1);
    expect(terminal.entriesFor('c1').single.running, isFalse);
    expect(terminal.entriesFor('c1').single.output, 'output of uptime');
    expect(terminal.entriesFor('c1').single.source, 'AI');

    await expectLater(
      terminal.run('c1', 'fail', source: '手动'),
      throwsStateError,
    );
    expect(terminal.entriesFor('c1').last.error, contains('remote failed'));
    expect(terminal.entriesFor('c1').last.running, isFalse);
    expect(terminal.entriesFor('c2'), isEmpty);
    expect(terminal.unreadFor('c1'), 2);
    terminal.markSeen('c1');
    expect(terminal.unreadFor('c1'), 0);

    terminal.clear('c1');
    expect(terminal.entriesFor('c1'), isEmpty);
    expect(terminal.unreadFor('c1'), 0);
    expect(calls, ['c1:uptime', 'c1:fail']);
  });

  testWidgets('background terminal panel shows log and runs a command', (
    tester,
  ) async {
    final terminal = BackgroundTerminal(
      executor: (connectionId, command) async => 'ran $command',
    );
    await terminal.run('c1', 'uname -a', source: 'AI');
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 360,
            height: 600,
            child: BackgroundTerminalPanel(
              connectionId: 'c1',
              terminal: terminal,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('后台终端'), findsOneWidget);
    expect(find.textContaining('\$ uname -a'), findsOneWidget);
    expect(find.textContaining('ran uname -a'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'whoami');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.textContaining('ran whoami'), findsOneWidget);
    expect(terminal.countFor('c1'), 2);
  });

  testWidgets(
    'background terminal unread badge clears only when panel is active',
    (tester) async {
      final terminal = BackgroundTerminal(
        executor: (connectionId, command) async => 'ok',
      );
      await terminal.run('c1', 'uptime');
      expect(terminal.unreadFor('c1'), 1);
      Widget panel(bool active) => MaterialApp(
        home: Scaffold(
          body: BackgroundTerminalPanel(
            connectionId: 'c1',
            terminal: terminal,
            active: active,
          ),
        ),
      );
      await tester.pumpWidget(panel(false));
      await tester.pump();
      expect(terminal.unreadFor('c1'), 1);
      await terminal.run('c1', 'df -h');
      await tester.pump();
      expect(terminal.unreadFor('c1'), 2);
      await tester.pumpWidget(panel(true));
      await tester.pump();
      await tester.pump();
      expect(terminal.unreadFor('c1'), 0);
      await terminal.run('c1', 'whoami');
      await tester.pump();
      await tester.pump();
      expect(terminal.unreadFor('c1'), 0);
    },
  );
}
