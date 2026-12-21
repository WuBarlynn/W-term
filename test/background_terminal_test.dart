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

    terminal.clear('c1');
    expect(terminal.entriesFor('c1'), isEmpty);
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
    expect(find.text('后台终端 · 不占用标签页'), findsOneWidget);
    expect(find.textContaining('\$ uname -a'), findsOneWidget);
    expect(find.textContaining('ran uname -a'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'whoami');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.textContaining('ran whoami'), findsOneWidget);
    expect(terminal.countFor('c1'), 2);
  });
}
